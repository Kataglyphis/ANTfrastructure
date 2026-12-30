#!/usr/bin/env bash
# IREE's runtime for the browser: a single-thread build with WebGPU, and one with threads for isolated pages. See docs/web-ai-runtimes.md § IREE
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
install_warn_trap
# shellcheck source=../web/emscripten-env.sh
source "${SCRIPT_DIR}/../web/emscripten-env.sh"

: "${IREE_REPO:=https://github.com/iree-org/iree.git}"
: "${IREE_WEB_OUTPUT_DIR:=/usr/local/lib/iree-web}"
: "${IREE_WEB_WORK_DIR:=/var/tmp/iree-web}"
: "${IREE_PATCHES_DIR:=/opt/scripts/patches/iree}"

# The pinned IREE with the submodules its runtime builds from, patched, and Emscripten.
iree_web_fetch() {
  local src="${IREE_WEB_WORK_DIR}/src"
  local -a modules=()
  retry 3 10 "iree git clone" clone_or_update_repo "${IREE_REPO}" "${src}" "${IREE_VERSION}" || return 1
  mapfile -t modules < "${src}/build_tools/scripts/git/runtime_submodules.txt" || return 1
  retry 3 10 "iree submodules" git -C "${src}" submodule update --init --depth 1 -- "${modules[@]}" || return 1
  bash "${IREE_PATCHES_DIR}/apply-iree-patches.sh" runtime "${src}" || return 1
  web_fetch_emsdk "${IREE_WEB_WORK_DIR}/emsdk"
}

# Two code generators run on the build host, in a subshell, as Emscripten's environment comes later.
iree_web_host_tools() {
  (
    web_clear_native_env
    compiler_cache_launcher_env || exit $?
    launcher="$(compiler_cache_launcher)" || exit $?
    cmake -G Ninja -S "${IREE_WEB_WORK_DIR}/src" -B "${IREE_WEB_WORK_DIR}/host" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_C_COMPILER=/usr/bin/gcc -DCMAKE_CXX_COMPILER=/usr/bin/g++ -DCMAKE_C_COMPILER_LAUNCHER="${launcher}" -DCMAKE_CXX_COMPILER_LAUNCHER="${launcher}" \
      -DIREE_BUILD_COMPILER=OFF -DIREE_BUILD_TESTS=OFF -DIREE_BUILD_SAMPLES=OFF -DIREE_ENABLE_WERROR_FLAG=OFF \
      -DIREE_HAL_DRIVER_DEFAULTS=OFF -DIREE_HAL_DRIVER_LOCAL_SYNC=ON || exit $?
    cmake --build "${IREE_WEB_WORK_DIR}/host" --target iree-flatcc-cli iree-c-embed-data --parallel "$(media_jobs)"
  )
}

# <folder name> <ON|OFF threads>: builds it, installs its two files and opens the CPU in node.
iree_web_build() {
  local build="${IREE_WEB_WORK_DIR}/$1"
  emcmake cmake -G Ninja -S "${SCRIPT_DIR}" -B "${build}" -DCMAKE_BUILD_TYPE=Release -DIREE_ENABLE_THREADING="$2" \
    -DIREE_SOURCE="${IREE_WEB_WORK_DIR}/src" -DIREE_WEB_JS_LIBRARY="${IREE_WEB_WORK_DIR}/library.js" -DIREE_HOST_BIN_DIR="${IREE_WEB_WORK_DIR}/host/tools" || return $?
  web_build_install "${build}" iree-web "${IREE_WEB_OUTPUT_DIR}/$1" iree-web.js iree-web.wasm || return $?
  node "${SCRIPT_DIR}/iree-web-check.mjs" "${IREE_WEB_OUTPUT_DIR}" "$1"
}

# The interface, upstream's WebGPU calls, the object a threaded kernel links, and the texts of what is linked in.
iree_web_install_shared() {
  local src="${IREE_WEB_WORK_DIR}/src" out="${IREE_WEB_OUTPUT_DIR}"
  python3 -I "${SCRIPT_DIR}/js-library.py" "${src}" "${IREE_WEB_WORK_DIR}/library.js" || return $?
  install -m 644 "${SCRIPT_DIR}/iree-web.mjs" "${src}/runtime/src/iree/hal/drivers/webgpu/webgpu_imports.mjs" "${out}/" || return $?
  # The compiler cache writes its objects without a read bit for others.
  emcc -O2 -fPIC -pthread -c "${SCRIPT_DIR}/kernel-tls.c" -o "${IREE_WEB_WORK_DIR}/kernel-tls.o" || return $?
  install -m 644 "${IREE_WEB_WORK_DIR}/kernel-tls.o" "${out}/kernel-tls.o" || return $?
  web_install_version "${IREE_VERSION#v}" "${src}/LICENSE" "${out}" || return $?
  install -D -m 644 "${src}/third_party/flatcc/LICENSE" "${out}/licenses/flatcc-LICENSE" || return $?
  install -D -m 644 "${IREE_WEB_WORK_DIR}/emsdk/upstream/emscripten/LICENSE" "${out}/licenses/emscripten-LICENSE" || return $?
  install -D -m 644 "${IREE_WEB_WORK_DIR}/emsdk/upstream/emscripten/system/lib/libc/musl/COPYRIGHT" "${out}/licenses/musl-COPYRIGHT"
}

main() {
  web_build_wanted "IREE for the browser" "${IREE_WEB_OUTPUT_DIR}" "${IREE_WEB_WORK_DIR}" || return 0
  ort_emsdk_load_pins || err "the emsdk pins could not be read"
  iree_web_fetch || err "fetching IREE, its patches or the pinned emsdk failed"
  iree_web_host_tools || err "IREE's host tools did not build"
  web_emscripten_env "${IREE_WEB_WORK_DIR}/emsdk" || err "the Emscripten environment could not be set up"
  iree_web_install_shared || err "IREE's shared browser files could not be installed"
  iree_web_build simd OFF || err "the single-thread build of IREE for the browser failed"
  iree_web_build threads ON || err "the threaded build of IREE for the browser failed"
  rm -rf "${IREE_WEB_WORK_DIR}"
  info "IREE ${IREE_VERSION} for the browser ready: ${IREE_WEB_OUTPUT_DIR}"
}

main "$@"
