#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"

source_build_acceleration_helpers

parse_common_args "$@"
detect_jobs

[[ "${BUILD_NATIVE_CPU}" != "true" ]] && {
  info "Skipping native CPU build"
  exit 0
}

install_onnx_native_dependencies cpu

if command -v setup_linux_cross_env >/dev/null 2>&1; then
  setup_linux_cross_env
fi

: "${ORT_PYTHON_VERSION:=$(host_python_major_minor)}"
setup_host_python_environment
HOST_PYTHON="${HOST_PYTHON_BIN}"
info "Using existing Python virtual environment (expected at /opt/python/.venv)"

info "Installing Python build dependencies (numpy, wheel, setuptools)"
ensure_uv_python_packages "${HOST_PYTHON}" numpy wheel setuptools

BUILD_SH="${ORT_SRC_DIR}/build.sh"
[[ -x "${BUILD_SH}" ]] || err "build.sh not found at ${BUILD_SH}"
apply_ort_cpu_source_patches

info ">>> Native CPU build: ${NATIVE_CPU_CONFIG} (${JOBS} parallel jobs)"
info "Using Python: ${HOST_PYTHON}"
info "NumPy version: $(${HOST_PYTHON} -c 'import numpy; print(numpy.__version__)')"

ensure_onnx_output_tree "${NATIVE_CPU_OUTPUT_DIR}"

BUILD_ARGS=()
append_onnx_native_base_build_args BUILD_ARGS "${NATIVE_CPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" "${JOBS}"
BUILD_ARGS+=(--use_xnnpack)
append_onnx_rocm_isolation_args BUILD_ARGS
# ORT defaults telemetry on, and its vendored sqlite fails GCC 16's -Werror, which --compile_no_warning_as_error cannot reach.
BUILD_ARGS+=(--no_telemetry)

BUILD_ARGS+=(
  --cmake_extra_defines
  "CMAKE_POLICY_VERSION_MINIMUM=${CMAKE_POLICY_VERSION_MINIMUM}"
)

append_onnx_optional_lto_webgpu_args BUILD_ARGS

# oneDNN's kernels are x86-tuned, so the DNNL EP is built on x86_64 only.
if [ "${BUILD_DNNL_EP:-true}" = "true" ]; then
  case "${TARGET_ARCH:-${TARGETARCH:-}}" in
    amd64|x86_64)
      info "oneDNN (DNNL) execution provider enabled"
      BUILD_ARGS+=(--use_dnnl)
      ;;
    *)
      info "Skipping oneDNN EP (x86_64-only; arch=${TARGET_ARCH:-${TARGETARCH:-unknown}})"
      ;;
  esac
fi

# No Arm NN EP: ORT removed it and build.py rejects --use_armnn; Arm NN ships for direct use only.

# No in-tree QNN EP: Qualcomm's plugin EP is built by 36-build-qnn-plugin-ep.sh (docs/qnn-linux.md#the-plugin-ep).

append_onnx_wheel_mode_args BUILD_ARGS

append_onnx_lld_build_args BUILD_ARGS
append_onnx_ccache_build_args BUILD_ARGS

# Ensure the venv Python is used for the ORT build (numpy is installed there, not in system python)
BUILD_ARGS+=(
  --cmake_extra_defines
  "Python_EXECUTABLE=${HOST_PYTHON_BIN}"
)
export PATH="${HOST_PYTHON_BIN%/*}:${PATH}"

# See docs/failure-modes.md § A half-fetched dependency that every retry inherits
_ort_drop_partial_deps() {
  local d dep="${NATIVE_CPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}/_deps"
  [ -d "${dep}" ] || return 0
  for d in "${dep}"/*-src/third_party/*/src "${dep}"/*-src/third_party/*/*/src; do
    [ -d "${d}" ] || continue
    [ -e "${d}/CMakeLists.txt" ] && continue
    warn "ONNX Runtime: dropping half-fetched dependency ${d}"
    rm -rf "${d:?}"
  done
}

_ort_build_attempt() {
  _ort_drop_partial_deps
  "${BUILD_SH}" "${BUILD_ARGS[@]}"
}

run_onnx_native_build "${NATIVE_CPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" 'ONNX Runtime build failed' \
  retry 3 10 "ONNX Runtime CPU build" _ort_build_attempt

add_onnx_dnnl_runtime_to_wheels "${NATIVE_CPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}/dist" "${NATIVE_CPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" "${HOST_PYTHON}" || err "ONNX Runtime: the DNNL wheel lacks its libdnnl.so.3 (see above)"
collect_onnx_native_wheels "${NATIVE_CPU_BUILD_DIR}" "${NATIVE_CPU_OUTPUT_DIR}" "${HOST_PYTHON}" 'ONNX Runtime wheel' 'ONNX Runtime'

copy_onnx_headers_to_output "${NATIVE_CPU_OUTPUT_DIR}" "${ORT_SRC_DIR}" "${NATIVE_CPU_BUILD_DIR}"
info "Listing copied headers:"
ls -la "${NATIVE_CPU_OUTPUT_DIR}/include/"*.h 2>/dev/null || warn "No .h files found in include directory"

finalize_onnx_native_output "${NATIVE_CPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" "${NATIVE_CPU_OUTPUT_DIR}" "${ORT_SRC_DIR}"

# ${STRIP} is the target's strip on cross builds, since the host strip skips foreign ELFs.
if [ "${MEDIA_STRIP:-1}" = "1" ]; then
  apply_shared_library_action "${NATIVE_CPU_OUTPUT_DIR}/lib" 2 2 \
    '*.so' '*.so.*' "${STRIP:-strip}" --strip-all
fi

report_onnx_build_output "Build complete" "${NATIVE_CPU_OUTPUT_DIR}"

lib_dir="${NATIVE_CPU_OUTPUT_DIR}/lib"
if [ ! -d "${lib_dir}" ]; then
    echo "ERROR: ONNX Runtime lib directory not found: ${lib_dir}"
    exit 1
fi
shopt -s nullglob
libs_found=("${lib_dir}"/*.so*)
shopt -u nullglob
if [ "${#libs_found[@]}" -eq 0 ]; then
    echo "ERROR: No .so files found in ${lib_dir}"
    ls -la "${lib_dir}" || true
    exit 1
fi
echo "ONNX Runtime native build verified:"
ls -la "${lib_dir}"

build_onnx_webgpu_factory_probe "${NATIVE_CPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}" "${NATIVE_CPU_OUTPUT_DIR}" \
  || err "ONNX Runtime: the target-native WebGPU factory probe build failed"

record_onnx_webgpu_build_products "${NATIVE_CPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}" "${NATIVE_CPU_OUTPUT_DIR}" gil BUILD_ARGS \
  || err "ONNX Runtime: the native/GIL WebGPU build proof failed"

# Last, so every GIL output above is final before the tree is reconfigured.
onnx_build_free_threaded_wheel "${NATIVE_CPU_BUILD_DIR}" "${NATIVE_CPU_CONFIG}" "${NATIVE_CPU_OUTPUT_DIR}" BUILD_ARGS
