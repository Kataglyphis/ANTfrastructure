#!/usr/bin/env bash
# OpenCV.js from the pinned OpenCV source: a SIMD build, and one with threads for isolated pages. See docs/web-ai-runtimes.md § OpenCV.js
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
install_warn_trap
# shellcheck source=../web/emscripten-env.sh
source "${SCRIPT_DIR}/../web/emscripten-env.sh"

: "${OPENCV_REPO:=https://github.com/opencv/opencv.git}"
: "${OPENCV_WEB_OUTPUT_DIR:=/usr/local/lib/opencv-web}"
: "${OPENCV_WEB_WORK_DIR:=/var/tmp/opencv-web}"

# The pinned OpenCV source, and Emscripten at the pin ONNX Runtime Web is built with.
opencv_web_fetch() {
  local ref="${OPENCV_COMMIT:-${OPENCV_VERSION}}"
  retry 3 10 "opencv git clone" clone_or_update_repo "${OPENCV_REPO}" "${OPENCV_WEB_WORK_DIR}/src" "${ref}" || return 1
  web_fetch_emsdk "${OPENCV_WEB_WORK_DIR}/emsdk"
}

# <folder name> [build_js.py flag]...: builds it, installs its two files and runs them in node.
opencv_web_build() {
  local build="${OPENCV_WEB_WORK_DIR}/$1" out="${OPENCV_WEB_OUTPUT_DIR}/$1"
  shift
  python3 "${OPENCV_WEB_WORK_DIR}/src/platforms/js/build_js.py" "${build}" --build_wasm --simd "$@" --disable_single_file \
    --config_only --emscripten_dir "${OPENCV_WEB_WORK_DIR}/emsdk/upstream/emscripten" --cmake_option=-DENABLE_CCACHE=OFF || return $?
  web_build_install "${build}" opencv.js "${out}" bin/opencv.js bin/opencv_js.wasm || return $?
  node "${SCRIPT_DIR}/opencv-web-check.js" "${out}"
}

# The version, OpenCV's own licence and the text of every library it linked in, by its own list.
opencv_web_notices() {
  local work="${OPENCV_WEB_WORK_DIR}" out="${OPENCV_WEB_OUTPUT_DIR}"
  web_install_version "${OPENCV_VERSION}" "${work}/src/LICENSE" "${out}" || return $?
  cmake --install "${work}/simd" --component licenses --prefix "${work}/notices" || return $?
  install -D -m 644 -t "${out}/licenses" "${work}"/notices/share/licenses/opencv5/*
}

main() {
  web_build_wanted "OpenCV.js" "${OPENCV_WEB_OUTPUT_DIR}" "${OPENCV_WEB_WORK_DIR}" || return 0
  ort_emsdk_load_pins || err "the emsdk pins could not be read"
  opencv_web_fetch || err "fetching OpenCV or the pinned emsdk failed"
  web_emscripten_env "${OPENCV_WEB_WORK_DIR}/emsdk" || err "the Emscripten environment could not be set up"
  opencv_web_build simd || err "the SIMD build of OpenCV.js failed"
  opencv_web_build threads --threads || err "the threaded build of OpenCV.js failed"
  opencv_web_notices || err "OpenCV's licence texts could not be installed"
  rm -rf "${OPENCV_WEB_WORK_DIR}"
  info "OpenCV.js ${OPENCV_VERSION} ready: ${OPENCV_WEB_OUTPUT_DIR}"
}

main "$@"
