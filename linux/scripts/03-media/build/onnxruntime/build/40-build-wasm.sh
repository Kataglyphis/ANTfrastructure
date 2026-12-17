#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib/common.sh"

parse_common_args "$@"
detect_jobs

# The CMake launcher caches each em++ compile; this wrapper caches the clang calls emcc makes itself, its system libraries: docs/build-cache-tiers.md#emcc-and-em-behind-the-launcher
compiler_cache_launcher_env || exit $?
EM_COMPILER_WRAPPER="$(compiler_cache_launcher)" || exit $?
export EM_COMPILER_WRAPPER
info "EM_COMPILER_WRAPPER=${EM_COMPILER_WRAPPER} (emcc's clang calls go through the compiler cache)"

# wasm32 output ignores the target arch, so whichever arch finds the shared cache empty builds it for all.

cd "${ORT_SRC_DIR}"

# build.py runs `emsdk install` before every pass; only the SDK 20-fetch.sh installed from verified archives makes that a no-op.
# shellcheck source=lib/emsdk-pin.sh
source "${SCRIPT_DIR}/lib/emsdk-pin.sh"
EMSDK_DIR="${ORT_SRC_DIR}/cmake/external/emsdk"
ort_emsdk_ready "${EMSDK_DIR}" || err "the pinned emsdk is not installed at ${EMSDK_DIR}; the fetch step installs it"
# shellcheck disable=SC1091
source "${EMSDK_DIR}/emsdk_env.sh" || err "sourcing ${EMSDK_DIR}/emsdk_env.sh failed"

BUILD_SH="${ORT_SRC_DIR}/build.sh"
[ -x "${BUILD_SH}" ] || err "build.sh not found or not executable at ${BUILD_SH}"

COMMON_ARGS=(
  "--build_dir" "${BUILD_DIR}"
  "--config" "${WASM_CONFIG}"
  "--build_wasm"
  "--emsdk_version" "${ORT_EMSDK_VERSION}"
  "--parallel" "${JOBS}"
  "--cmake_extra_defines" "CMAKE_POLICY_VERSION_MINIMUM=${CMAKE_POLICY_VERSION_MINIMUM}"
  "--skip_tests"
  "--disable_wasm_exception_catching"
  "--disable_rtti"
  "--allow_running_as_root"
)

# The WebGPU flavors mirror upstream's size-trimmed CPU fallback, so they match the official onnxruntime-web dist.
REDUCED_SIZE_ARGS=(
  "--disable_ml_ops"
  "--disable_generation_ops"
  "--disable_types" "string" "float4" "float8" "optional" "sparsetensor"
  "--include_ops_by_config" "${ORT_SRC_DIR}/onnxruntime/wasm/reduced_types.config"
  "--enable_reduced_operator_type_support"
)

# build.py refuses JSPI with any wasm exception-catching flag, so the JSPI pass drops that one.
JSPI_COMMON_ARGS=()
for _arg in "${COMMON_ARGS[@]}"; do
  [ "${_arg}" = "--disable_wasm_exception_catching" ] || JSPI_COMMON_ARGS+=("${_arg}")
done
unset _arg

# A failed WebGPU flavor must not discard the core passes; 50-build-js.sh trims its bundles instead.
run_optional_flavor_pass() {
  local label="$1"
  shift
  info ">>> ${label}"
  rm -rf "${BUILD_DIR}" || return $?
  if "$@" && assert_onnx_webgpu_static_plugin "${BUILD_DIR}/${WASM_CONFIG}" ON OFF; then
    return 0
  fi
  if [ "${ORT_WEB_REQUIRED:-0}" = "1" ]; then
    err "${label} failed and ORT_WEB_REQUIRED=1"
  fi
  warn "${label} failed — shipping onnxruntime-web WITHOUT this flavor (50-build-js.sh will trim its JS bundles)"
  return 1
}

# Both flavors share the plugin ABI and reduced operators; only JSPI drops the common exception flag.
run_webgpu_flavor_pass() {
  local _wgp_label="$1" _wgp_flavor="$2" _wgp_status=0
  local -n _wgp_base_args="$3"
  shift 3
  if run_optional_flavor_pass "${_wgp_label}" \
      "${BUILD_SH}" "${_wgp_base_args[@]}" --enable_wasm_simd --enable_wasm_threads \
      --use_webgpu static_plugin --use_webnn "$@" --target onnxruntime_webassembly \
      --cmake_extra_defines "CMAKE_PROJECT_TOP_LEVEL_INCLUDES=${CMAKE_PROJECT_TOP_LEVEL_INCLUDES:+${CMAKE_PROJECT_TOP_LEVEL_INCLUDES};}${SCRIPT_DIR}/lib/webgpu-factory-probe/wasm.cmake" \
      "${REDUCED_SIZE_ARGS[@]}"; then
    collect_wasm_artifacts "ort-wasm-simd-threaded.${_wgp_flavor}.*" || return $?
    record_wasm_receipt "${_wgp_label}" "${_wgp_flavor}" || return $?
  else
    _wgp_status=$?
    if [ "${ORT_WEB_REQUIRED:-0}" = 1 ]; then return "${_wgp_status}"; fi
    warn "${_wgp_label} failed before its proof; no flavor receipt was published"
  fi
  return 0
}

# record_wasm_receipt <label> <build>: binds the pass's configured flags and bytes; a build without one is never accepted.
record_wasm_receipt() {
  local status=0
  python3 "${SCRIPT_DIR}/lib/ort-webgpu-wasm-proof.py" record --prefix "${WASM_OUTPUT_DIR}" \
    --source-ref "${ORT_VERSION}" --source-revision "${_wasm_revision}" --config "${WASM_CONFIG}" \
    --flavor "$2" --cmake-dir "${BUILD_DIR}/${WASM_CONFIG}" || status=$?
  if [ "${status}" -ne 0 ]; then
    if [ "${ORT_WEB_REQUIRED:-0}" = 1 ]; then return "${status}"; fi
    warn "$1: no valid compiled-product receipt; shared cache remains unaccepted"
  fi
  return 0
}

collect_wasm_artifacts() {
  local pattern="$1"
  shift
  local names=(-name "$pattern")
  for pattern in "$@"; do names+=(-o -name "$pattern"); done
  local status=0
  # The build leaves each loader's pre-rewrite copy as *.mjs.bak; it must never reach a site.
  find "${BUILD_DIR}/${WASM_CONFIG}" -type f ! -name '*.bak' '(' "${names[@]}" ')' -print0 | xargs -0 cp -t "${WASM_OUTPUT_DIR}/" 2>/dev/null || status=$?
  if [ "${status}" -ne 0 ] && [ "${ORT_WEB_REQUIRED:-0}" = 1 ]; then return "${status}"; fi
  return 0
}

mkdir -p "${WASM_OUTPUT_DIR}"
_wasm_revision="$(git -C "${ORT_SRC_DIR}" rev-parse --verify HEAD)"
python3 "${SCRIPT_DIR}/lib/ort-webgpu-wasm-proof.py" reset --prefix "${WASM_OUTPUT_DIR}" \
  --source-ref "${ORT_VERSION}" --source-revision "${_wasm_revision}" --config "${WASM_CONFIG}"
rm -rf "${BUILD_DIR}" || true

info ">>> Pass 1: SIMD + Threads"
rm -rf "${BUILD_DIR}"
"${BUILD_SH}" "${COMMON_ARGS[@]}" --enable_wasm_simd --enable_wasm_threads
collect_wasm_artifacts "ort-wasm-simd-threaded.*"
record_wasm_receipt "Pass 1: SIMD + Threads" cpu

info ">>> Pass 2: JSEP (WebGPU/WebNN)"
rm -rf "${BUILD_DIR}"
"${BUILD_SH}" "${COMMON_ARGS[@]}" --enable_wasm_simd --enable_wasm_threads --use_jsep --use_webnn
collect_wasm_artifacts "ort-wasm-simd-threaded.jsep.*" "ort-wasm-simd-threaded.webnn.*"
record_wasm_receipt "Pass 2: JSEP (WebGPU/WebNN)" jsep

# No training pass: upstream deprecated on-device training and removed it from onnxruntime-web (CON94, dropped 2026-10-13).

# ORT's CMake names the WebGPU outputs .asyncify/.jspi itself; the ort.webgpu*/ort.jspi* bundles load them.
if [ "${ORT_WASM_WEBGPU_FLAVORS}" = "true" ]; then
  run_webgpu_flavor_pass "Pass 3: WebGPU (asyncify)" asyncify COMMON_ARGS
  run_webgpu_flavor_pass "Pass 4: WebGPU (JSPI)" jspi JSPI_COMMON_ARGS --enable_wasm_jspi
else
  info "Skipping WebGPU wasm flavor passes (ORT_WASM_WEBGPU_FLAVORS=${ORT_WASM_WEBGPU_FLAVORS})"
fi

# A site ships the web output without the wheel, the only other copy of ORT's license texts.
if compgen -G "${WASM_OUTPUT_DIR}/*.wasm" >/dev/null; then
  cp "${ORT_SRC_DIR}/LICENSE" "${ORT_SRC_DIR}/ThirdPartyNotices.txt" "${WASM_OUTPUT_DIR}/"
fi

info "WASM artifacts in ${WASM_OUTPUT_DIR}"
ls -alh "${WASM_OUTPUT_DIR}" || true
