#!/usr/bin/env bash
# Stages and verifies the wheel notices of bundled native ORT, not other dependencies.
_ORT_WHEEL_LICENSE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ort_library_without_wheel NAME: GenAI's (its GPU flavours too), extensions' and a plugin EP's own libraries share ORT's prefix but ship in no ORT wheel.
ort_library_without_wheel() {
  case "$1" in libonnxruntime-genai.so* | libonnxruntime-genai-*.so* | libonnxruntime[-_]extensions.so* | libonnxruntime_ep_*.so*) return 0 ;; esac
  return 1
}

stage_ort_wheel_licenses() {
  local bundle="${1:?bundle required}" library
  local -a libraries=()
  for library in "$bundle"/lib/libonnxruntime*.so*; do
    [ -f "$library" ] || continue
    ! ort_library_without_wheel "${library##*/}" || continue
    libraries+=(--library "$library")
  done
  if [ "${#libraries[@]}" -eq 0 ]; then
    printf 'No bundled ONNX Runtime libraries at %s/lib\n' "$bundle" >&2
    return 1
  fi
  python3 "${_ORT_WHEEL_LICENSE_DIR}/stage-ort-wheel-licenses.py" \
    --wheel-dir "${ORT_CHAIN_WHEEL_DIR:-/opt/onnxruntime-wheels}" --destination "$bundle" \
    --strip "${STRIP:-strip}" "${libraries[@]}" "${@:2}"
}

# Only byte-proved originals may replace native-prefix copies in a disposable package bundle.
stage_ort_wheel_originals() { stage_ort_wheel_licenses "$1" --restore-unstripped; }

# verify_ort_wheel_package_licenses PACKAGE BUNDLE PREFIX: PREFIX is the bundle's folder inside the package, . at its root.
verify_ort_wheel_package_licenses() {
  local package="${1:?package required}" bundle="${2:?bundle required}" prefix="${3:?package prefix required}" name
  local -a rules=()
  for name in LICENSE ThirdPartyNotices.txt; do
    rules+=("${prefix%/}/licenses/onnxruntime/${name}=${bundle}/licenses/onnxruntime/${name}")
  done
  bash "${_ORT_WHEEL_LICENSE_DIR}/verify-package-licenses.sh" "$package" "${rules[@]}"
}
