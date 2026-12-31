#!/usr/bin/env bash
# ExecuTorch's runtime for the browser: single-thread and threaded for the CPU, and one that takes the GPU too. See docs/web-ai-runtimes.md § ExecuTorch
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
install_warn_trap
# shellcheck source=../web/emscripten-env.sh
source "${SCRIPT_DIR}/../web/emscripten-env.sh"

: "${EXECUTORCH_REPO:=https://github.com/pytorch/executorch.git}"
: "${PYTORCH_REPO:=https://github.com/pytorch/pytorch.git}"
: "${EXECUTORCH_WEB_OUTPUT_DIR:=/usr/local/lib/executorch-web}"
: "${EXECUTORCH_WEB_WORK_DIR:=/var/tmp/executorch-web}"
EXECUTORCH_WEB_MODULES=(backends/vulkan/third-party/{Vulkan-Headers,VulkanMemoryAllocator,volk} backends/xnnpack/third-party/{FP16,FXdiv,XNNPACK,cpuinfo,pthreadpool} kernels/optimized/third-party/eigen
  third-party/{flatbuffers,flatcc,gflags,json,pocketfft})

# <dir>: a torch package without its libraries: the headers and the operator lists that ExecuTorch's own build reads from an installed one.
executorch_web_torch_sources() {
  local src="$1/src" package="$1/python"
  git init -q "${src}" || return $?
  git -C "${src}" sparse-checkout set aten/src/ATen c10 torch/headeronly torchgen || return $?
  retry 3 10 "pytorch git fetch" git -C "${src}" fetch -q --depth 1 --filter=blob:none "${PYTORCH_REPO}" "${EXECUTORCH_TORCH_COMMIT}" || return $?
  retry 3 10 "pytorch git checkout" git -C "${src}" -c remote.origin.url="${PYTORCH_REPO}" checkout -q FETCH_HEAD || return $?
  mkdir -p "${package}/torch/include/torch" "${src}/torchgen/packaged" || return $?
  : > "${package}/torch/__init__.py"
  ln -s "${src}/torchgen" "${package}/torchgen" || return $?
  ln -s "${src}/aten/src/ATen" "${src}/torchgen/packaged/ATen" || return $?
  ln -s "${src}/aten/src/ATen" "${src}/c10" "${package}/torch/include/" || return $?
  ln -s "${src}/torch/headeronly" "${package}/torch/include/torch/headeronly" || return $?
  # PyTorch's own configure step writes this header; no library it names is linked here.
  sed 's/@[A-Z0-9_]*@/0/' "${src}/aten/src/ATen/Config.h.in" > "${src}/aten/src/ATen/Config.h"
}

# ExecuTorch and PyTorch's sources at their pinned commits, the WebGPU bindings, Emscripten, and the Python its code generators run in. ExecuTorch builds only in a folder of its own name.
executorch_web_fetch() {
  web_fetch_source executorch "${EXECUTORCH_REPO}" "${EXECUTORCH_COMMIT}" "${EXECUTORCH_WEB_WORK_DIR}/executorch" -- "${EXECUTORCH_WEB_MODULES[@]}" || return 1
  executorch_web_torch_sources "${EXECUTORCH_WEB_WORK_DIR}/torch" || return 1
  uv venv -q --python "$(host_python_bin)" "${EXECUTORCH_WEB_WORK_DIR}/venv" || return 1
  retry 3 10 "code generator packages" uv pip install -q --python "${EXECUTORCH_WEB_WORK_DIR}/venv/bin/python" "pyyaml==${PY_PYYAML_VERSION}" "typing_extensions==${PY_TYPING_EXTENSIONS_VERSION}" || return 1
  web_fetch_emdawn "${EXECUTORCH_WEB_WORK_DIR}/emdawn" || return 1
  web_fetch_emsdk "${EXECUTORCH_WEB_WORK_DIR}/emsdk"
}

# ExecuTorch asks for Emscripten's own WebGPU bindings by name, which emcc would download unpinned.
executorch_web_pin_bindings() {
  local file="${EXECUTORCH_WEB_WORK_DIR}/executorch/backends/webgpu/CMakeLists.txt" port="${EXECUTORCH_WEB_WORK_DIR}/emdawn/emdawnwebgpu_pkg/emdawnwebgpu.port.py"
  [ "$(grep -c -e '--use-port=emdawnwebgpu"' "${file}")" = 2 ] || { warn "${file} no longer names the emdawnwebgpu port twice"; return 1; }
  sed -i "s|--use-port=emdawnwebgpu\"|--use-port=${port}\"|" "${file}"
}

# <folder name> <cmake option>...: builds it, installs its two files and runs a model in node.
executorch_web_build() {
  local build="${EXECUTORCH_WEB_WORK_DIR}/$1"
  PYTHONPATH="${EXECUTORCH_WEB_WORK_DIR}/torch/python" emcmake cmake -G Ninja -S "${SCRIPT_DIR}" -B "${build}" -DCMAKE_BUILD_TYPE=Release \
    -DEXECUTORCH_SOURCE="${EXECUTORCH_WEB_WORK_DIR}/executorch" -DPYTHON_EXECUTABLE="${EXECUTORCH_WEB_WORK_DIR}/venv/bin/python" -DCCACHE_PROGRAM=OFF \
    -DEXECUTORCH_BUILD_WASM=ON -DEXECUTORCH_BUILD_XNNPACK=ON -DEXECUTORCH_BUILD_KERNELS_QUANTIZED=ON -DEXECUTORCH_BUILD_KERNELS_OPTIMIZED=ON \
    -DEXECUTORCH_THREADPOOL_USE_ALL_LOGICAL_CORES=ON -DEXECUTORCH_BUILD_EXTENSION_DATA_LOADER=ON -DEXECUTORCH_BUILD_EXTENSION_FLAT_TENSOR=ON \
    -DEXECUTORCH_BUILD_EXTENSION_MODULE=ON -DEXECUTORCH_BUILD_EXTENSION_NAMED_DATA_MAP=ON -DEXECUTORCH_BUILD_EXTENSION_TENSOR=ON \
    -DEXECUTORCH_BUILD_EXTENSION_RUNNER_UTIL=ON "${@:2}" || return $?
  PYTHONPATH="${EXECUTORCH_WEB_WORK_DIR}/torch/python" web_build_install "${build}" executorch-web "${EXECUTORCH_WEB_OUTPUT_DIR}/$1" executorch-web.js executorch-web.wasm || return $?
  node "${SCRIPT_DIR}/executorch-web-check.mjs" "${EXECUTORCH_WEB_OUTPUT_DIR}/$1"
}

# <folder suffix> <ON|OFF>: both CPU builds, with or without relaxed SIMD. A browser that lacks it refuses the whole module, not only the kernels that use it.
executorch_web_build_cpu() {
  executorch_web_build "simd$1" -DXNNPACK_ENABLE_WASMRELAXEDSIMD="$2" || err "the single-thread build of ExecuTorch for the browser failed"
  executorch_web_build "threads$1" -DXNNPACK_ENABLE_WASMRELAXEDSIMD="$2" -DEXECUTORCH_WEB_THREADS=ON || err "the threaded build of ExecuTorch for the browser failed"
}

# The texts of everything that is linked in.
executorch_web_install_shared() {
  local src="${EXECUTORCH_WEB_WORK_DIR}/executorch" name
  local parts="${src}/backends/xnnpack/third-party"
  local -a texts=()
  web_install_version "${EXECUTORCH_VERSION#v}" "${src}/LICENSE" "${EXECUTORCH_WEB_OUTPUT_DIR}" || return $?
  for name in XNNPACK cpuinfo pthreadpool FP16 FXdiv; do texts+=("${name}-LICENSE:${parts}/${name}/LICENSE"); done
  web_install_licences "${EXECUTORCH_WEB_OUTPUT_DIR}" "${EXECUTORCH_WEB_WORK_DIR}/emsdk" "${texts[@]}" "flatbuffers-LICENSE:${src}/third-party/flatbuffers/LICENSE" \
    "eigen-LICENSE:${src}/kernels/optimized/third-party/eigen/COPYING.MPL2" "pocketfft-LICENSE:${src}/third-party/pocketfft/LICENSE.md" \
    "pytorch-LICENSE:${EXECUTORCH_WEB_WORK_DIR}/torch/src/LICENSE" "dawn-LICENSE:${EXECUTORCH_WEB_WORK_DIR}/emdawn/emdawnwebgpu_pkg/webgpu_cpp/LICENSE"
}

main() {
  web_build_wanted "ExecuTorch for the browser" "${EXECUTORCH_WEB_OUTPUT_DIR}" "${EXECUTORCH_WEB_WORK_DIR}" || return 0
  ort_emsdk_load_pins || err "the emsdk pins could not be read"
  executorch_web_fetch || err "fetching ExecuTorch, PyTorch's headers or the pinned emsdk failed"
  executorch_web_pin_bindings || err "ExecuTorch's WebGPU bindings could not be pinned"
  web_emscripten_env "${EXECUTORCH_WEB_WORK_DIR}/emsdk" || err "the Emscripten environment could not be set up"
  executorch_web_install_shared || err "ExecuTorch's licence texts could not be installed"
  executorch_web_build_cpu "" OFF
  executorch_web_build_cpu -relaxed ON
  executorch_web_build webgpu -DXNNPACK_ENABLE_WASMRELAXEDSIMD=OFF -DEXECUTORCH_BUILD_WEBGPU=ON -DEXECUTORCH_BUILD_WASM_WEBGPU=ON || err "the WebGPU build of ExecuTorch for the browser failed"
  rm -rf "${EXECUTORCH_WEB_WORK_DIR}"
  info "ExecuTorch ${EXECUTORCH_VERSION} for the browser ready: ${EXECUTORCH_WEB_OUTPUT_DIR}"
}

main "$@"
