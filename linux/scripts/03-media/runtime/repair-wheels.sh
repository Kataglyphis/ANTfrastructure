#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

if [ -f /opt/scripts/core/cross-env.sh ]; then
  # shellcheck disable=SC1091
  source /opt/scripts/core/cross-env.sh   # defines cross_build_is_active
fi

# retag_directory_wheels lives in 01-core/common.sh: the image's bind mount, else the repo.
_SCRIPT_DIR_EARLY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for _common in \
  "/opt/scripts/core/common.sh" \
  "${_SCRIPT_DIR_EARLY}/../../01-core/common.sh"; do
  if [ -f "${_common}" ]; then
    # shellcheck disable=SC1090,SC1091
    source "${_common}"
    break
  fi
done
unset _common

# WHEELS_DIR comes from the canonical media-env.sh (sibling of this script).
_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${_SCRIPT_DIR}/media-env.sh"

# --free-threaded repairs the free-threaded store, against its own ORT manifest; the GIL run is the default.
FREE_THREADED=0
case "${1:-}" in
  --free-threaded) FREE_THREADED=1; WHEELS_DIR="${FT_WHEELS_DIR}" ;;
  "") ;;
  *) echo "Usage: $0 [--free-threaded]" >&2; exit 2 ;;
esac

# <check|follow> <wheels-dir> <manifest>...: check proves the census rows before the rewrite, follow re-points them after.
ort_manifest_rows() {
  PYTHONPATH="${_SCRIPT_DIR:?}${PYTHONPATH:+:${PYTHONPATH}}" python3 - "$@" <<'PY'
import hashlib
import os
import re
import sys
import zipfile
from pathlib import Path

from ort_webgpu_delivery import prepare_delivery, publish_deliveries

mode, wheels = sys.argv[1], sys.argv[2]
present = sorted(n for n in os.listdir(wheels) if n.endswith(".whl"))
cache = {}


def members(name):
    if name not in cache:
        with zipfile.ZipFile(os.path.join(wheels, name)) as zf:
            cache[name] = {i.filename: hashlib.sha256(zf.read(i)).hexdigest()
                           for i in zf.infolist() if re.search(r"\.so(?:\.[0-9]+)*$", i.filename)}
    return cache[name]


def stem(name):  # a retag or an auditwheel repair rewrites only the platform tag
    return name[:-4].rsplit("-", 1)[0].lower()


def check(sha, wheel, member):  # a twin of the chain wheel's name could land on it in the retag or repair
    twins = [n for n in present if n != wheel and stem(n) == stem(wheel)]
    if twins:
        return None, f"{wheel}!{member}: other wheels share its name, platform tag aside ({', '.join(twins)})"
    if wheel not in present or members(wheel).get(member) != sha:
        return None, f"{wheel}!{member}: no wheel in {wheels} holds these bytes any more"
    return f"{sha}  {wheel}!{member}\n", None


def follow(sha, wheel, member):
    hits = [n for n in present if stem(n) == stem(wheel)]
    got = members(hits[0]).get(member) if len(hits) == 1 else None
    if got is None:
        return None, f"{wheel}!{member}: not exactly one rewritten wheel of that name carries it ({', '.join(hits) or 'none'})"
    return f"{got}  {hits[0]}!{member}\n", None


out, bad, proof_updates = {}, [], {}
for manifest in (m for m in sys.argv[3:] if os.path.isfile(m)):
    with open(manifest, encoding="utf-8") as fh:
        rows = [ln.split(None, 1) for ln in fh if ln.strip()]
    out[manifest] = []
    for sha, label in rows:
        wheel, _, member = label.strip().partition("!")
        try:
            line, err = {"check": check, "follow": follow}[mode](sha, wheel, member)
        except (OSError, zipfile.BadZipFile) as exc:
            line, err = None, f"{wheel}: {exc}"
        if err:
            bad.append(f"{manifest}: {err}")
        else:
            out[manifest].append(line)
    try:
        prepare_delivery(mode, Path(manifest), rows, out[manifest], Path(wheels), stem, proof_updates)
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile) as exc:
        bad.append(f"{manifest}: WebGPU delivery: {exc}")
for msg in bad:
    print("ERROR: ORT wheel manifest " + msg, file=sys.stderr)
if bad:
    sys.exit(1)
publish_deliveries(proof_updates)
for manifest, lines in out.items():
    if mode == "follow":
        with open(manifest + ".tmp", "w", encoding="utf-8") as fh:
            fh.writelines(lines)
        os.replace(manifest + ".tmp", manifest)
    print(f"ORT wheel manifest {manifest}: {len(lines)} chain wheel member(s) {mode}")
PY
}
_ORT_MANIFESTS=(/usr/local/lib/onnxruntime-*/ort-provenance.sha256)
if [ "${FREE_THREADED}" = 1 ]; then
  _ORT_MANIFESTS=(/usr/local/lib/onnxruntime-*/ort-provenance-free-threaded.sha256)
fi
ort_manifest_rows check "${WHEELS_DIR}" "${_ORT_MANIFESTS[@]}"

# Literal uv aliases bind when this caller is loaded, before transport passes through a command argument.
_repair_wheel_uv() {
  local -a _rwuv_exec_argv=("$@")
  set --
  uv "${_rwuv_exec_argv[@]}"
}

# The host strip is a no-op on foreign ELFs; unpack and `wheel pack` so RECORD is recomputed, never edit in place.
strip_cross_wheels() {
  [ "${MEDIA_STRIP:-1}" = "1" ] || return 0
  command -v uv >/dev/null 2>&1 || return 0
  declare -F _resolve_media_strip_bin >/dev/null 2>&1 || return 0
  local strip_bin; strip_bin="$(_resolve_media_strip_bin 2>/dev/null || printf 'strip')"
  local whl tmp unpacked packed first_so
  for whl in "${WHEELS_DIR}"/*.whl; do
    [ -f "${whl}" ] || continue
    case "${whl}" in *-none-any.whl) continue ;; esac
    tmp="$(mktemp -d)"
    if wheel_archive_run unpack "${whl}" "${tmp}/u" _repair_wheel_uv run python \
       && first_so="$(find "${tmp}/u" -type f \( -name '*.so' -o -name '*.so.*' \) -print -quit 2>/dev/null)" \
       && [ -n "${first_so}" ]; then
      apply_shared_library_action "${tmp}/u" "" 2 '*.so' '*.so.*' "${strip_bin}" --strip-all
      unpacked="$(first_match "${tmp}/u" -mindepth 1 -maxdepth 1 -type d)"
      mkdir -p "${tmp}/p"   # `wheel pack -d` does NOT create its dest dir
      if [ -n "${unpacked}" ] && wheel_archive_run pack "${unpacked}" "${tmp}/p" _repair_wheel_uv run python; then
        packed="$(first_match "${tmp}/p" -maxdepth 1 -name '*.whl')"
        if [ -n "${packed}" ]; then
          rm -f "${whl}"
          mv -f "${packed}" "${WHEELS_DIR}/$(basename "${packed}")"
          echo "  AP1: stripped + repacked $(basename "${packed}")"
        fi
      fi
    fi
    rm -rf "${tmp}"
  done
}

if cross_build_is_active; then
  # Strip before retagging, so the retag normalizes the repacked wheels' tags.
  strip_cross_wheels
  target_arch="$(cross_target_arch 2>/dev/null || true)"
  [ -n "${target_arch}" ] || target_arch="${TARGET_ARCH:-}"
  if [ -n "${target_arch}" ] && command -v arch_linux_platform_tag_for >/dev/null 2>&1 \
      && command -v retag_directory_wheels >/dev/null 2>&1; then
    platform_tag="$(arch_linux_platform_tag_for "${target_arch}")"
    if [ -n "${platform_tag}" ]; then
      echo "Retagging cross-built wheels for platform: ${platform_tag}"
      # Skips *-none-any.whl and already-tagged wheels.
      retag_directory_wheels "${WHEELS_DIR}" "*" "${platform_tag}" uv run python
    fi
  fi
  echo "Cross-build wheel retagging complete"
  ort_manifest_rows follow "${WHEELS_DIR}" "${_ORT_MANIFESTS[@]}"
  exit 0
fi

# Native build: run auditwheel repair, skip if auditwheel fails
echo "Running auditwheel repair on native wheels..."
REPAIRED_WHEELS_DIR="${WHEELS_DIR}/repaired"

# Pinned: auditwheel rewrites the shipped ELF headers, so one commit must graft the same RPATHs.
uv pip install "auditwheel==${PY_AUDITWHEEL_VERSION:?repair-wheels.sh: PY_AUDITWHEEL_VERSION unset}" "patchelf==${PY_PATCHELF_VERSION:?repair-wheels.sh: PY_PATCHELF_VERSION unset}"
runtime_ld_path="$(find /opt /usr/local -type d \( -name 'lib*' -o -name '*linux-gnu*' \) 2>/dev/null | sort -u | paste -sd ':' - || true)"
export LD_LIBRARY_PATH="${runtime_ld_path}:${LD_LIBRARY_PATH:-}"

mkdir -p "${REPAIRED_WHEELS_DIR}"
_aw_err="$(mktemp)"
trap 'rm -f "${_aw_err}"' EXIT
# The expected manylinux-retag failure is summarised once; an unexpected one prints per wheel.
_aw_retag_skipped=()
shopt -s nullglob
for wheel in "${WHEELS_DIR}"/*.whl; do
  case "$(basename "${wheel}")" in
    *none-any.whl)
      cp "${wheel}" "${REPAIRED_WHEELS_DIR}/"
      ;;
    # A repair would graft the image's ROCm, or this stage's pthread OpenBLAS, into the wheel: docs/linux-accelerator-images.md#the-amd64-cpu-torch-runs-on-openmp-openblas
    *+rocm* | *+openblas*)
      cp "${wheel}" "${REPAIRED_WHEELS_DIR}/"
      ;;
    *)
      # resolute's glibc is newer than any manylinux profile; the tag is cosmetic for in-image wheels.
      if ! auditwheel repair "${wheel}" -w "${REPAIRED_WHEELS_DIR}/" 2>"${_aw_err}"; then
        if grep -q 'too-recent versioned symbols' "${_aw_err}"; then
          _aw_retag_skipped+=("$(basename "${wheel}")")
        else
          echo "WARN: auditwheel repair failed unexpectedly for $(basename "${wheel}"); shipping unrepaired wheel. auditwheel said:" >&2
          sed 's/^/    /' "${_aw_err}" >&2
        fi
        cp "${wheel}" "${REPAIRED_WHEELS_DIR}/"
      fi
      ;;
  esac
done
shopt -u nullglob
if [ "${#_aw_retag_skipped[@]}" -gt 0 ]; then
  echo "NOTE: auditwheel cannot retag ${#_aw_retag_skipped[@]} local wheel(s) to manylinux (host glibc newer than the profile); shipping them unrepaired (expected; tag is cosmetic for in-image use): ${_aw_retag_skipped[*]}"
fi

rm -f "${WHEELS_DIR}"/*.whl
# Under nullglob a zero-match mv aborts the script right after the originals were deleted.
if compgen -G "${REPAIRED_WHEELS_DIR}/*.whl" > /dev/null; then
  shopt -s nullglob
  mv "${REPAIRED_WHEELS_DIR}"/*.whl "${WHEELS_DIR}/"
  shopt -u nullglob
else
  echo "WARNING: no repaired wheels produced in ${REPAIRED_WHEELS_DIR}" >&2
fi
rmdir "${REPAIRED_WHEELS_DIR}" 2>/dev/null || true
ort_manifest_rows follow "${WHEELS_DIR}" "${_ORT_MANIFESTS[@]}"
