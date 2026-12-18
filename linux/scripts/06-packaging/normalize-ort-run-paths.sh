#!/usr/bin/env bash
# An empty run path entry makes ld.so search the working directory; the media build leaves the chain core clean, and this pass fixes the rest (CON307).

_ORT_RUN_PATH_PASS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The gate's roots: the pass and check_ort_run_paths read the same libraries.
source "${_ORT_RUN_PATH_PASS_HERE}/check-ort-runtime.sh"

ort_run_path_die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# <run path>: the value without its empty entries.
ort_run_path_clean() {
  local value=":$1:"
  while [[ "${value}" == *::* ]]; do value="${value//::/:}"; done
  value="${value#:}"
  printf '%s\n' "${value%:}"
}

# <ELF file>: its run path as readelf prints it, "RUNPATH value" or "RPATH value"; nothing when it has none.
ort_run_path_read() {
  LC_ALL=C readelf -dW "$1" 2>/dev/null | sed -n 's/^.*(\(RUNPATH\|RPATH\)).*: \[\(.*\)\]$/\1 \2/p'
}

# <ELF file>: drops the empty entries with patchelf and keeps the RPATH or RUNPATH kind; returns 1 when there is nothing to drop.
ort_run_path_fix() {
  local file="$1" rows tag value clean want got
  rows="$(ort_run_path_read "${file}")" || ort_run_path_die "readelf cannot read ${file}"
  case "${rows}" in *$'\n'*) ort_run_path_die "${file} has more than one run path row" ;; esac
  [ -n "${rows}" ] || return 1
  tag="${rows%% *}"
  value="${rows#* }"
  clean="$(ort_run_path_clean "${value}")"
  [ "${clean}" != "${value}" ] || return 1
  if [ -z "${clean}" ]; then
    patchelf --remove-rpath "${file}" || ort_run_path_die "patchelf cannot remove the run path of ${file}"
    want=""
  else
    if [ "${tag}" = RPATH ]; then
      patchelf --force-rpath --set-rpath "${clean}" "${file}" || ort_run_path_die "patchelf cannot set the run path of ${file}"
    else
      patchelf --set-rpath "${clean}" "${file}" || ort_run_path_die "patchelf cannot set the run path of ${file}"
    fi
    want="${tag} ${clean}"
  fi
  got="$(ort_run_path_read "${file}")" || ort_run_path_die "readelf cannot read ${file} after patchelf"
  [ "${got}" = "${want}" ] || ort_run_path_die "${file}: run path reads '${got}' after patchelf, not '${want}'"
  echo "ORT run path of ${file##*/}: '${value}' -> '${clean}'"
}

# <ELF file>: true when its run path has an empty entry, the one thing the pass would change.
ort_run_path_has_empty() {
  local rows
  rows="$(ort_run_path_read "$1")" || ort_run_path_die "readelf cannot read $1"
  if [ -z "${rows}" ]; then return 1; fi
  if [ "$(ort_run_path_clean "${rows#* }")" = "${rows#* }" ]; then return 1; fi
  return 0
}

# <ELF file>: true when it sits beside a chain core, so the WebGPU proof or the ort-provenance manifests name its bytes.
ort_run_path_proven() {
  if [ -z "$(find "${1%/*}" -maxdepth 1 -name 'libonnxruntime.so*' -print -quit 2>/dev/null)" ]; then return 1; fi
  return 0
}

# <root>...: every ORT ELF library under the roots, GenAI's left to its own producer; each with an empty entry is fixed, and a proven one is refused.
ort_run_path_pass() {
  local file n=0 fixed=0
  local -a files=()
  while IFS= read -r -d '' file; do files+=("${file}"); done < <(ort_run_path_libs "$@")
  for file in ${files[@]+"${files[@]}"}; do
    case "${file}" in *genai* | *GenAI*) continue ;; esac
    [ "$(head -c 4 "${file}" 2>/dev/null | tail -c 3)" = ELF ] || continue
    n=$((n + 1))
    if ort_run_path_proven "${file}" && ort_run_path_has_empty "${file}"; then
      ort_run_path_die "${file} beside the chain core still has an empty run path entry; the media build must leave it final (docs/ort-run-paths.md#the-core-leaves-the-build-with-its-final-run-path)"
    fi
    if ort_run_path_fix "${file}"; then fixed=$((fixed + 1)); fi
  done
  [ "${n}" -gt 0 ] || ort_run_path_die "no ORT library under: $*"
  echo "ORT run paths: ${fixed} of ${n} ORT libraries had an empty entry and were rewritten"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  command -v patchelf >/dev/null 2>&1 || ort_run_path_die "patchelf is required"
  command -v readelf >/dev/null 2>&1 || ort_run_path_die "readelf is required"
  if [ "$#" -gt 0 ]; then ort_run_path_pass "$@"; else ort_run_path_pass "${_ORT_RUN_PATH_ROOTS[@]}"; fi
fi
