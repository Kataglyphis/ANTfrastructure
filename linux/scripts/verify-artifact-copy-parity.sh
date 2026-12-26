#!/usr/bin/env bash
set -euo pipefail
# Artifact COPY src/dst parity in Dockerfile.package; regex-based, so multi-line COPY and heredocs are not seen.

usage() {
  cat <<'EOF'
Usage: verify-artifact-copy-parity.sh [DOCKERFILE] [options]

Verify that the artifact-source stage exists and that artifact COPY
source/destination paths are consistent in the package-image stage.

Arguments:
  DOCKERFILE                 Path to Dockerfile (default: linux/Dockerfile.package)

Options:
  -h, --help                 Show this help text
EOF
}

DOCKERFILE="${1:-linux/Dockerfile.package}"
case "${DOCKERFILE}" in
  -h|--help) usage; exit 0 ;;
esac

_NL=$'\n'

# Documented intentional src != dst relocations, one "SRC DST" pair per entry.
ALLOWED_RELOCATIONS=(
  "/opt/llvm-target /usr/local/llvm-target"
  # Escaped: the pair is the COPY line's text, ${...} included.
  "/opt/python-cross-ft/\${TARGET_ARCH:-\${TARGETARCH}}/opt/python-freethreaded /opt/python-freethreaded"
)

# The stage that holds an artifact on every arch, where that is not artifact-source: riscv64's artifact has an empty /opt/flutter.
declare -A OTHER_SOURCE=([/opt/flutter]=flutter-engine-src)

# "SRC DST STAGE" per single-line COPY from artifact-source, or from the stage that picks its flutter image, in the package-image stage.
extract_artifact_copy_pairs() {
  # Strip CR first: on an autocrlf checkout the last token would carry an invisible \r and never equal its twin.
  awk '
    { sub(/\r$/, "") }
    /^[[:space:]]*FROM[[:space:]]/ {
      in_stage = ($0 ~ /[[:space:]]AS[[:space:]]+package-image([[:space:]]|$)/)
      next
    }
    in_stage && $1 == "COPY" && $0 ~ /[[:space:]]--from=(artifact-source|flutter-engine-src)([[:space:]]|$)/ {
      n = 0
      for (i = 2; i <= NF; i++) {
        if ($i ~ /^--from=/) stage = substr($i, 8)
        if ($i ~ /^--/) continue
        tok[++n] = $i
      }
      if (n >= 2) print tok[n-1], tok[n], stage
    }
  ' "${DOCKERFILE}"
}

_require_file() { [ -f "$1" ] || { echo "ERROR: $2 not found: $1"; exit 1; }; }

main() {
  _require_file "${DOCKERFILE}" "Dockerfile"

  if ! grep -qE '^[[:space:]]*FROM[[:space:]].*[[:space:]]AS[[:space:]]+artifact-source([[:space:]]|$)' "${DOCKERFILE}"; then
    echo "ERROR: no 'AS artifact-source' stage in ${DOCKERFILE}; COPY --from=artifact-source cannot resolve."
    echo "       If the stage was renamed, update this check AND the COPY lines together."
    exit 1
  fi

  local pairs
  pairs="$(extract_artifact_copy_pairs)"
  if [ -z "${pairs}" ]; then
    echo "ERROR: no 'COPY ... --from=artifact-source' lines found in the package-image stage of ${DOCKERFILE}."
    echo "       Check the stage names still exist (artifact-source / package-image)."
    exit 1
  fi

  echo "artifact COPY pairs (src dst stage) in package-image stage:"
  printf '%s\n' "${pairs}" | sed 's/^/  /'
  echo

  local failures=0 src dst stage pair allowed a
  while read -r src dst stage; do
    [ -n "${src}" ] || continue
    if [ "${stage}" != "${OTHER_SOURCE[${src}]:-artifact-source}" ]; then
      echo "MISMATCH: ${src} is copied from ${stage}, not from ${OTHER_SOURCE[${src}]:-artifact-source}"
      failures=$((failures + 1))
    fi
    if [ "${src}" = "${dst}" ]; then
      continue
    fi
    pair="${src} ${dst}"
    allowed=0
    for a in "${ALLOWED_RELOCATIONS[@]}"; do
      if [ "${pair}" = "${a}" ]; then
        allowed=1
        break
      fi
    done
    if [ "${allowed}" -eq 1 ]; then
      echo "OK (documented relocation): ${src} -> ${dst}"
    else
      echo "MISMATCH: ${src} -> ${dst}"
      echo "  Artifact COPY relocates a canonical path. If intentional, add the"
      echo "  pair to ALLOWED_RELOCATIONS in this script."
      failures=$((failures + 1))
    fi
  done <<< "${pairs}"

  if [ "${failures}" -gt 0 ]; then
    echo
    echo "FAIL: ${failures} artifact COPY(s) with an undocumented relocation or the wrong stage."
    exit 1
  fi
  echo "OK: artifact COPY source/destination paths are consistent"

  check_completeness "${pairs}"
}

# _report_absent <counter nameref> <needles> <haystack> <head> <hint>: reports each needle missing from the set, '@P@' -> path, '@S@' -> its stage.
_report_absent() {
  local -n _cnt="$1"
  local needles="$2" haystack="$3" head="$4" hint="$5" p text
  local _hay_padded="${_NL}${haystack}${_NL}"
  while IFS= read -r p; do
    [ -n "${p}" ] || continue
    # See docs/artifact-copy-completeness.md#the-membership-test-must-not-shell-out
    case ${_hay_padded} in
      *"${_NL}${p}${_NL}"*) ;;
      *)
        text="${head}${_NL}      ${hint}"
        text="${text//@S@/${OTHER_SOURCE[${p}]:-artifact-source}}"
        echo "${text//@P@/${p}}"
        _cnt=$((_cnt + 1))
        ;;
    esac
  done <<< "${needles}"
}

# Manifest and COPY lines must match both ways, or a built artifact can be dropped; see docs/artifact-copy-completeness.md#the-gate
check_completeness() {
  local pairs="$1"
  local manifest
  manifest="$(dirname "$0")/runtime-artifacts.manifest"
  _require_file "${manifest}" "manifest"

  local copied want fails=0
  copied="$(printf '%s\n' "${pairs}" | awk 'NF{print $1}' | sort -u)"
  want="$(grep -vE '^[[:space:]]*(#|$)' "${manifest}" | sed 's/[[:space:]]*|.*//' | sort -u)"

  _report_absent fails "${want}" "${copied}" \
    "FAIL: @P@ is in runtime-artifacts.manifest but NOT COPY'd from @S@" \
    "-> built and expected in the runtime image but dropped; add: COPY --link --from=@S@ @P@ @P@"
  _report_absent fails "${copied}" "${want}" \
    "FAIL: @P@ is COPY'd from @S@ but NOT in runtime-artifacts.manifest" \
    "-> add a line '@P@ | <reason>' to the manifest, or remove the COPY"

  if [ "${fails}" -gt 0 ]; then
    echo
    echo "FAIL: ${fails} artifact-copy completeness error(s)."
    exit 1
  fi
  echo "OK: every built runtime artifact is copied, and every copy is declared ($(printf '%s\n' "${want}" | grep -c .) artifacts)"
}
main "$@"
