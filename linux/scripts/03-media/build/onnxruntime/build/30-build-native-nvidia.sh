#!/usr/bin/env bash
set -euo pipefail
# Build ONNX Runtime with the CUDA EP as a plugin EP (onnxruntime_BUILD_CUDA_EP_AS_PLUGIN); the TensorRT EP is the standalone plugin of 37-build-tensorrt-plugin-ep.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"

source_build_acceleration_helpers

# NVIDIA defaults
init_nvidia_defaults() {
  NATIVE_GPU_OUTPUT_DIR="${NATIVE_GPU_OUTPUT_DIR:-/usr/local/lib/onnxruntime-gpu}"

  CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}"

  # cuDNN: usually ships as part of CUDA or in /usr/lib/x86_64-linux-gnu
  CUDNN_HOME="${CUDNN_HOME:-${CUDA_HOME}}"

  NATIVE_GPU_BUILD_DIR="${NATIVE_GPU_BUILD_DIR:-${ORT_SRC_DIR}/build_native_gpu}"
}

# A CUDA cross target (gpu stage, CROSS_NVIDIA_SBSA=1): the target's cuDNN root, nvcc's -ccbin and -target-dir.
enter_nvidia_cross_env() {
  cross_build_is_active || return 0
  setup_linux_cross_env
  cuda_cross_active || err "cross build with ENABLE_NVIDIA=true, but the base image has no CUDA cross target ($(cuda_cross_env_file)); build the gpu stage with CROSS_NVIDIA_SBSA=1"
  cuda_cross_load || err "cuda_cross_load failed"
  CUDNN_HOME="${CUDA_CROSS_CUDNN_HOME}"
  # ORT's cuDNN.cmake takes HINTS from CUDNN_PATH; the host's /usr/include/x86_64-linux-gnu must never win the probe.
  export CUDNN_PATH="${CUDA_CROSS_CUDNN_HOME}"
}

parse_nvidia_args() {
  parse_common_args "$@"
  enter_nvidia_cross_env
  init_nvidia_defaults
}

# <output dir>: the shipped CUDA module is the plugin (both entry points, no GetProvider bridge) and no in-tree TensorRT EP came with it.
assert_onnx_cuda_plugin_ep() {
  local so="$1/lib/libonnxruntime_providers_cuda.so" syms
  [ -f "${so}" ] || err "the GPU build produced no ${so}"
  syms="$(readelf --dyn-syms -W "${so}" 2>/dev/null | awk '{print $NF}' | grep -xE 'CreateEpFactories|ReleaseEpFactory|GetProvider' | sort -u | tr '\n' ' ')"
  [ "${syms}" = "CreateEpFactories ReleaseEpFactory " ] || err "${so} exports '${syms}', not the plugin EP's two entry points (onnxruntime_BUILD_CUDA_EP_AS_PLUGIN=ON did not take)"
  ! compgen -G "$1/lib/libonnxruntime_providers_tensorrt.so*" >/dev/null \
    || err "the GPU build still produced an in-tree TensorRT EP; the TensorRT EP is the plugin of 37-build-tensorrt-plugin-ep.sh"
  info "CUDA EP is the plugin EP: ${so} exports CreateEpFactories and ReleaseEpFactory"
}
parse_nvidia_args "$@"

# <nvcc threads>: files compiled at once, for at most 8 cicc together. docs/build-resource-monitoring.md#the-cuda-steps-job-count
onnx_cuda_jobs() {
  local threads="$1" jobs max
  max=$(( 8 / threads ))
  [ "${max}" -ge 2 ] || max=2
  jobs="$(mem_capped_jobs "$(( threads * ${CUDA_MB_PER_CICC:-3500} ))")"
  # Floor of 2: one job takes hours, and the staggered peak rarely hits the cap.
  [ "${jobs}" -ge 2 ] 2>/dev/null || jobs=2
  # An explicit PARALLEL_JOBS is the caller's decision, so the ceiling leaves it alone.
  if [ -z "${PARALLEL_JOBS:-}" ] && [ "${jobs}" -gt "${max}" ]; then jobs="${max}"; fi
  printf '%s' "${jobs}"
}

ONNX_NVCC_THREADS="${ONNX_NVCC_THREADS:-1}"
if [ -z "${JOBS:-}" ] && declare -F mem_capped_jobs >/dev/null 2>&1; then
  JOBS="$(onnx_cuda_jobs "${ONNX_NVCC_THREADS}")"
  export JOBS
  info "CUDA build: JOBS=${JOBS} x ${ONNX_NVCC_THREADS} nvcc thread(s), ${CUDA_MB_PER_CICC:-3500} MB per cicc (~$(( JOBS * ONNX_NVCC_THREADS )) concurrent cicc)"
fi
detect_jobs

# Toolchain checks
if [ ! -x "${CUDA_HOME}/bin/nvcc" ]; then
  err "nvcc not found at ${CUDA_HOME}/bin/nvcc. Ensure CUDA is installed and CUDA_HOME is correct."
fi
CUDA_VERSION_FULL="$("${CUDA_HOME}/bin/nvcc" --version | awk '/release/ {gsub(/,/,""); print $5; exit}')"
info "CUDA version: ${CUDA_VERSION_FULL}"

CUDNN_H=""
for candidate in \
    "${CUDNN_HOME}/include/cudnn.h" \
    "${CUDNN_HOME}/include/cudnn_version.h" \
    /usr/include/cudnn.h \
    /usr/local/include/cudnn.h \
    /usr/include/x86_64-linux-gnu/cudnn.h \
    /usr/include/x86_64-linux-gnu/cudnn_version.h \
    /usr/include/aarch64-linux-gnu/cudnn.h \
    /usr/include/aarch64-linux-gnu/cudnn_version.h; do
  if [ -f "${candidate}" ]; then
    CUDNN_H="${candidate}"
    if [[ "${candidate}" == "/usr/include/"* ]]; then
      CUDNN_HOME="/usr"
    elif [[ "${candidate}" == "/usr/local/include/"* ]]; then
      CUDNN_HOME="/usr/local"
    fi
    break
  fi
done
if [ -z "${CUDNN_H}" ]; then
  err "cuDNN headers not found. Ensure cuDNN is installed and CUDNN_HOME is correct."
fi
info "cuDNN header: ${CUDNN_H}"

# Build dependencies
install_onnx_native_dependencies gpu

info "Using existing Python virtual environment (expected at /opt/python/.venv)"
setup_host_python_environment
HOST_PYTHON="${HOST_PYTHON_BIN}"
ensure_uv_python_packages "${HOST_PYTHON}" numpy wheel setuptools

BUILD_SH="${ORT_SRC_DIR}/build.sh"
[[ -x "${BUILD_SH}" ]] || err "build.sh not found at ${BUILD_SH}"
apply_ort_gpu_source_patches

info ">>> Native GPU build (CUDA plugin EP + cuDNN): ${NATIVE_CPU_CONFIG} (${JOBS} parallel jobs)"
info "Using Python: ${HOST_PYTHON}"
info "NumPy version: $(${HOST_PYTHON} -c 'import numpy; print(numpy.__version__)')"

ensure_onnx_output_tree "${NATIVE_GPU_OUTPUT_DIR}"

# ORT normalises every arch entry to sm_<cc>a-real itself, so the list passes through unchanged.
ONNX_CUDA_ARCHS="${CUDA_ARCHITECTURES:-75;86;87;89;120}"

BUILD_ARGS=()
_ort_cuda_cross_defines=()
append_onnx_native_base_build_args BUILD_ARGS "${NATIVE_GPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" "${JOBS}"
# The plugin build writes the same libonnxruntime_providers_cuda.so name; only its exports (CreateEpFactories, no GetProvider) tell them apart: docs/linux-accelerator-images.md#the-cuda-plugin-ep
BUILD_ARGS+=(
  --use_cuda
  --cuda_home          "${CUDA_HOME}"
  --cudnn_home         "${CUDNN_HOME}"
  --nvcc_threads       "${ONNX_NVCC_THREADS}"
  --cmake_extra_defines "CMAKE_CUDA_ARCHITECTURES=${ONNX_CUDA_ARCHS}"
  --cmake_extra_defines onnxruntime_BUILD_CUDA_EP_AS_PLUGIN=ON
)
# The GPU wheel follows the CPU build's rule (cross only with the target's Python dev files), plus nvcc's cross defines.
append_onnx_wheel_mode_args BUILD_ARGS
if cuda_cross_active; then
  append_cmake_cuda_cross_args _ort_cuda_cross_defines
  BUILD_ARGS+=(--cmake_extra_defines "${_ort_cuda_cross_defines[@]#-D}")
fi
BUILD_ARGS+=(--use_xnnpack)

# Telemetry stays off by local policy; any vendored sqlite failure needs a current-pin repro.
BUILD_ARGS+=(--no_telemetry)

append_onnx_optional_lto_webgpu_args BUILD_ARGS

# ccache cannot wrap nvcc, so CUDA takes only an sccache-class launcher.
append_onnx_gpu_cache_args BUILD_ARGS CUDA

append_onnx_lld_build_args BUILD_ARGS
append_onnx_ccache_build_args BUILD_ARGS

"${BUILD_SH}" "${BUILD_ARGS[@]}"
assert_onnx_webgpu_static_plugin "${NATIVE_GPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}" || exit 1

collect_wheels_from_tree "${NATIVE_GPU_BUILD_DIR}" "${NATIVE_GPU_OUTPUT_DIR}" "GPU wheel"
copy_onnx_headers_to_output "${NATIVE_GPU_OUTPUT_DIR}" "${ORT_SRC_DIR}" "${NATIVE_GPU_BUILD_DIR}"
finalize_onnx_native_output "${NATIVE_GPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" "${NATIVE_GPU_OUTPUT_DIR}" "${ORT_SRC_DIR}"

assert_onnx_cuda_plugin_ep "${NATIVE_GPU_OUTPUT_DIR}"
report_onnx_build_output "GPU build complete" "${NATIVE_GPU_OUTPUT_DIR}"

build_onnx_webgpu_factory_probe "${NATIVE_GPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}" "${NATIVE_GPU_OUTPUT_DIR}" \
  || err "ONNX Runtime: the target-native WebGPU factory probe build failed"

record_onnx_webgpu_build_products "${NATIVE_GPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}" "${NATIVE_GPU_OUTPUT_DIR}" gil BUILD_ARGS \
  || err "ONNX Runtime: the native/GIL WebGPU build proof failed"

# Last, so every GIL output above is final before the tree is reconfigured.
onnx_build_free_threaded_wheel "${NATIVE_GPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" "${NATIVE_GPU_OUTPUT_DIR}" BUILD_ARGS
