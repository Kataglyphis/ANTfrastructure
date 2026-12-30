#!/usr/bin/env bash
# OpenCV.js from the pinned OpenCV source: a SIMD build, and one with threads for isolated pages. See docs/web-ai-runtimes.md § OpenCV.js
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
install_warn_trap
# shellcheck source=../onnxruntime/build/lib/emsdk-pin.sh
source "${SCRIPT_DIR}/../onnxruntime/build/lib/emsdk-pin.sh"

: "${OPENCV_REPO:=https://github.com/opencv/opencv.git}"
: "${EMSDK_REPO:=https://github.com/emscripten-core/emsdk.git}"
: "${OPENCV_WEB_OUTPUT_DIR:=/usr/local/lib/opencv-web}"
: "${OPENCV_WEB_WORK_DIR:=/var/tmp/opencv-web}"

# The pinned OpenCV source, and Emscripten at the pin ONNX Runtime Web is built with.
opencv_web_fetch() {
  local ref="${OPENCV_COMMIT:-${OPENCV_VERSION}}"
  retry 3 10 "opencv git clone" clone_or_update_repo "${OPENCV_REPO}" "${OPENCV_WEB_WORK_DIR}/src" "${ref}" || return 1
  retry 3 10 "emsdk git clone" clone_or_update_repo "${EMSDK_REPO}" "${OPENCV_WEB_WORK_DIR}/emsdk" "${ORT_EMSDK_COMMIT}" || return 1
  ort_emsdk_install "${OPENCV_WEB_WORK_DIR}/emsdk"
}

# The image's own toolchain settings, a foreign arch's above all, would reach Emscripten through CMake.
opencv_web_clear_native_env() {
  local name
  for name in $(compgen -e); do
    case "${name}" in
      CC|CXX|CPP|AR|AS|LD|NM|RANLIB|STRIP|OBJCOPY|CFLAGS|CXXFLAGS|CPPFLAGS|LDFLAGS|PKG_CONFIG*|CMAKE_*) unset "${name}" ;;
    esac
  done
}

opencv_web_env() {
  opencv_web_clear_native_env
  compiler_cache_launcher_env || return $?
  EM_COMPILER_WRAPPER="$(compiler_cache_launcher)" || return $?
  export EM_COMPILER_WRAPPER CMAKE_GENERATOR=Ninja
  export CMAKE_C_COMPILER_LAUNCHER="${EM_COMPILER_WRAPPER}" CMAKE_CXX_COMPILER_LAUNCHER="${EM_COMPILER_WRAPPER}"
  set +u
  # shellcheck disable=SC1091
  source "${OPENCV_WEB_WORK_DIR}/emsdk/emsdk_env.sh" || return $?
  set -u
}

# <folder name> [build_js.py flag]...: builds it, installs its two files and runs them in node.
opencv_web_build() {
  local build="${OPENCV_WEB_WORK_DIR}/$1" out="${OPENCV_WEB_OUTPUT_DIR}/$1"
  shift
  python3 "${OPENCV_WEB_WORK_DIR}/src/platforms/js/build_js.py" "${build}" --build_wasm --simd "$@" --disable_single_file \
    --config_only --emscripten_dir "${OPENCV_WEB_WORK_DIR}/emsdk/upstream/emscripten" --cmake_option=-DENABLE_CCACHE=OFF || return $?
  cmake --build "${build}" --target opencv.js --parallel "$(media_jobs)" || return $?
  install -D -m 644 -t "${out}" "${build}/bin/opencv.js" "${build}/bin/opencv_js.wasm" || return $?
  node "${SCRIPT_DIR}/opencv-web-check.js" "${out}"
}

# The version, OpenCV's own licence and the text of every library it linked in, by its own list.
opencv_web_notices() {
  local work="${OPENCV_WEB_WORK_DIR}" out="${OPENCV_WEB_OUTPUT_DIR}"
  printf '%s\n' "${OPENCV_VERSION}" > "${out}/VERSION" || return $?
  install -m 644 "${work}/src/LICENSE" "${out}/LICENSE" || return $?
  cmake --install "${work}/simd" --component licenses --prefix "${work}/notices" || return $?
  install -D -m 644 -t "${out}/licenses" "${work}"/notices/share/licenses/opencv5/*
}

main() {
  # The final stage's COPY fails on a missing folder, so it exists even where nothing is built.
  mkdir -p "${OPENCV_WEB_OUTPUT_DIR}" "${OPENCV_WEB_WORK_DIR}"
  if [ "$(uname -m)" != x86_64 ]; then
    info "No OpenCV.js here: the pinned Emscripten is for x86_64, and the files are the same on every arch"
    return 0
  fi
  ort_emsdk_load_pins || err "the emsdk pins could not be read"
  opencv_web_fetch || err "fetching OpenCV or the pinned emsdk failed"
  opencv_web_env || err "the Emscripten environment could not be set up"
  opencv_web_build simd || err "the SIMD build of OpenCV.js failed"
  opencv_web_build threads --threads || err "the threaded build of OpenCV.js failed"
  opencv_web_notices || err "OpenCV's licence texts could not be installed"
  rm -rf "${OPENCV_WEB_WORK_DIR}"
  info "OpenCV.js ${OPENCV_VERSION} ready: ${OPENCV_WEB_OUTPUT_DIR}"
}

main "$@"
