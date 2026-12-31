#!/usr/bin/env bash
# llama.cpp for the browser, as wllama: WebGPU, SIMD, and threads where the page allows them, in one build. See docs/web-ai-runtimes.md § llama.cpp
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
install_warn_trap
# shellcheck source=../web/emscripten-env.sh
source "${SCRIPT_DIR}/../web/emscripten-env.sh"

: "${WLLAMA_REPO:=https://github.com/ngxson/wllama.git}"
: "${WLLAMA_NPM_BASE:=https://registry.npmjs.org/@wllama/wllama/-}"
: "${BINARYEN_REPO:=https://github.com/WebAssembly/binaryen.git}"
: "${BINARYEN_GCC16_PATCH:=${SCRIPT_DIR}/../../../patches/binaryen/001-gcc16-directory-iterator-stub.patch}"
: "${LLAMA_WEB_OUTPUT_DIR:=/usr/local/lib/llama-web}"
: "${LLAMA_WEB_WORK_DIR:=/var/tmp/llama-web}"

# wllama with the llama.cpp commit it names, its npm package, Dawn's bindings and Emscripten, each at its pin.
llama_web_fetch() {
  local src="${LLAMA_WEB_WORK_DIR}/src" package="${LLAMA_WEB_WORK_DIR}/package"
  web_fetch_source wllama "${WLLAMA_REPO}" "${WLLAMA_COMMIT}" "${src}" -- llama.cpp || return 1
  mkdir -p "${package}" || return 1
  download_verified_file "${WLLAMA_NPM_BASE}/wllama-${WLLAMA_VERSION}.tgz" "${WLLAMA_NPM_SHA256}" "${package}.tgz" || return 1
  tar -xzf "${package}.tgz" -C "${package}" --strip-components=1 || return 1
  web_fetch_emdawn "${LLAMA_WEB_WORK_DIR}/emdawn" || return 1
  web_fetch_emsdk "${LLAMA_WEB_WORK_DIR}/emsdk"
}

# <build dir> <packed file> [cmake argument]...: one wllama build, with the generated JavaScript its script reads out of the module itself.
llama_web_compile() {
  local src="${LLAMA_WEB_WORK_DIR}/src" build="$1"
  emcmake cmake -G Ninja -S "${src}" -B "${build}" -DCMAKE_BUILD_TYPE=Release -DEMSCRIPTEN_SYSTEM_PROCESSOR=wasm -DLLAMA_WASM_MEM64=OFF -DGGML_RPC=ON \
    -DGGML_CCACHE=OFF -DGGML_WEBGPU=ON -DEMDAWNWEBGPU_DIR="${LLAMA_WEB_WORK_DIR}/emdawn/emdawnwebgpu_pkg" "${@:3}" || return $?
  cmake --build "${build}" --target wllama --parallel "$(media_jobs)" || return $?
  node "${src}/scripts/pack_wasm.js" "${build}/wllama.wasm" "$2"
}

# The pinned Emscripten's wasm-opt with wllama's patch: upstream's cannot combine Asyncify with WebAssembly exceptions.
llama_web_wasm_opt() {
  local src="${LLAMA_WEB_WORK_DIR}/binaryen" patch
  web_fetch_source binaryen "${BINARYEN_REPO}" "${ORT_EMSDK_BINARYEN_COMMIT}" "${src}" || return $?
  for patch in "${BINARYEN_GCC16_PATCH}" "${LLAMA_WEB_WORK_DIR}/src/scripts/binaryen-asyncify-try.patch"; do
    bash "$(_media_find_core_dir "${SCRIPT_DIR}")/apply-patch.sh" "${patch}" "${src}" || return $?
  done
  cmake -S "${src}" -B "${src}/build" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DBUILD_STATIC_LIB=ON -DENABLE_WERROR=OFF || return $?
  cmake --build "${src}/build" --target wasm-opt --parallel "$(media_jobs)" || return $?
  install -m 755 "${src}/build/bin/wasm-opt" "${LLAMA_WEB_WORK_DIR}/emsdk/upstream/bin/wasm-opt"
}

# One module for browsers with JSPI and relaxed SIMD, and one for the rest, Safari above all. Each takes threads and the GPU where the page has them.
llama_web_build() {
  local work="${LLAMA_WEB_WORK_DIR}"
  llama_web_compile "${work}/build" "${work}/packed.wasm" -DGGML_WEBGPU_JSPI=ON || return $?
  llama_web_wasm_opt || return $?
  llama_web_compile "${work}/build-compat" "${work}/packed-compat.wasm" -DGGML_WEBGPU_JSPI=OFF -DWLLAMA_COMPAT=ON
}

# The script side of the same release, its types, and the texts of what is linked in.
llama_web_install() {
  local work="${LLAMA_WEB_WORK_DIR}"
  web_install_files "${LLAMA_WEB_OUTPUT_DIR}" "wllama.wasm:${work}/packed.wasm" "wllama-compat.wasm:${work}/packed-compat.wasm" "wllama.js:${work}/package/esm/index.js" "wllama.d.ts:${work}/package/esm/index.d.cts" || return $?
  web_install_version "${WLLAMA_VERSION}" "${work}/src/LICENCE" "${LLAMA_WEB_OUTPUT_DIR}" || return $?
  web_install_licences "${LLAMA_WEB_OUTPUT_DIR}" "${work}/emsdk" "llama.cpp-LICENSE:${work}/src/llama.cpp/LICENSE" \
    "dawn-LICENSE:${work}/emdawn/emdawnwebgpu_pkg/webgpu_cpp/LICENSE"
}

main() {
  web_build_wanted "llama.cpp for the browser" "${LLAMA_WEB_OUTPUT_DIR}" "${LLAMA_WEB_WORK_DIR}" || return 0
  ort_emsdk_load_pins || err "the emsdk pins could not be read"
  llama_web_fetch || err "fetching wllama, llama.cpp or the pinned emsdk failed"
  web_emscripten_env "${LLAMA_WEB_WORK_DIR}/emsdk" || err "the Emscripten environment could not be set up"
  llama_web_build || err "llama.cpp for the browser did not build"
  llama_web_install || err "llama.cpp's browser files could not be installed"
  rm -rf "${LLAMA_WEB_WORK_DIR}"
  info "llama.cpp for the browser (wllama ${WLLAMA_VERSION}) ready: ${LLAMA_WEB_OUTPUT_DIR}"
}

main "$@"
