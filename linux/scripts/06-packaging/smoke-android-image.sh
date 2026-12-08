#!/usr/bin/env bash
# The Android add-on's tools, run as its runtime user (uid 1001, not root); see docs/addon-images.md#the-android-add-on-latest-android
set -euo pipefail

_SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=linux/scripts/06-packaging/smoke-common.sh
source "${_SCRIPT_DIR}/smoke-common.sh"

: "${ANDROID_HOME:?ANDROID_HOME names the SDK the image sets}"
: "${ANDROID_PAYLOAD_DIR:=/opt/android}"
_android_ok=0

_android_row() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then
    pass "${name}"
    _android_ok=$((_android_ok + 1))
  else
    fail "${name}"
  fi
}

# The SDK, NDK, build tools and platforms, as the chain's android-smoke checks them.
bash "${_SCRIPT_DIR}/smoke-android.sh"

_android_row "the emulator binary is present" test -x "${ANDROID_HOME}/emulator/emulator"
_android_row "one x86_64 system image is present" compgen -G "${ANDROID_HOME}/system-images/android-*/google_apis/x86_64"

# flet's Android Python, for the two ABIs flet-build targets; the same probe as runtime-consumer-contract.sh.
for _abi in arm64-v8a x86_64; do
  _android_row "flet's libpython for ${_abi}" compgen -G "${ANDROID_PAYLOAD_DIR}/python/${_abi}/lib/libpython3.*.so"
  _android_row "flet's pyo3-config for ${_abi}" test -s "${ANDROID_PAYLOAD_DIR}/python/${_abi}/pyo3-config.txt"
done

_android_row "the GStreamer tree is present" test -d "${GSTREAMER_ROOT_ANDROID:-/nonexistent}"
_android_row "the ONNX Runtime tree is present" test -d "${ONNXRUNTIME_ROOT_ANDROID:-/nonexistent}"
_android_row "the LiteRT tree is present" test -d "${LITERT_ROOT_ANDROID:-/nonexistent}"
_android_row "the OpenCV tree is present" test -d "${OPENCV_ROOT_ANDROID:-/nonexistent}"

[ "${_android_ok}" -gt 0 ] || { printf 'android-smoke: asserted nothing\n' >&2; exit 1; }
smoke_summary
