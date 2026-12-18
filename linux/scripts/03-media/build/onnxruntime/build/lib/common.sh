#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

_ONNX_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Keep the caller's SCRIPT_DIR: build-onnxruntime.sh dispatches its steps through it.
ONNX_SCRIPT_DIR="${_ONNX_LIB_DIR}"
: "${SCRIPT_DIR:=${ONNX_SCRIPT_DIR}}"

if [ -f /opt/scripts/03-media/core/common.sh ]; then
  # shellcheck disable=SC1091
  source /opt/scripts/03-media/core/common.sh
  media_common_init "${_ONNX_LIB_DIR}"
elif [ -f "${_ONNX_LIB_DIR}/../../../../core/common.sh" ]; then
  # shellcheck disable=SC1091
  source "${_ONNX_LIB_DIR}/../../../../core/common.sh"
  media_common_init "${_ONNX_LIB_DIR}"
fi

# The CUDA cross target's helpers (cross-cuda.sh), opt-in: 30-build-native-nvidia.sh and 60-build-genai.sh read them under cross_build_is_active.
source_module cross-cuda.sh
# shellcheck source=dnnl-runtime.sh
source "${_ONNX_LIB_DIR}/dnnl-runtime.sh"

# A broken 01-core bootstrap must fail here, not later as a confusing "command not found".
for _req_fn in info warn err arch_oci cross_build_enabled host_python_bin host_python_major_minor resolve_qnn_sdk stage_qnn_runtime apply_shared_library_action cmake_assert_configured_entries; do
  if ! command -v "${_req_fn}" >/dev/null 2>&1; then
    printf '[ERROR] onnxruntime lib/common.sh: required helper %s is undefined after media_common_init (01-core framework not loaded)\n' "${_req_fn}" >&2
    exit 1
  fi
done
unset _req_fn

# 01-core has no is_amd64_arch, and the ONNX step scripts need one.
is_amd64_arch() { [ "$(arch_oci)" = "amd64" ]; }

# amd64 builds ORT Web, so there it is mandatory and no ORT_WEB_REQUIRED=0 may opt out: docs/onnxruntime-single-source.md#build-plugin-and-webgpu-invariants
ort_web_require_on_amd64() {
  is_amd64_arch || return 0
  case "${ORT_WEB_REQUIRED:-}" in
    ''|1) export ORT_WEB_REQUIRED=1 ;;
    *) err "ORT_WEB_REQUIRED=${ORT_WEB_REQUIRED}: ORT Web is mandatory on amd64" ;;
  esac
}

# No local compute_jobs_with_mem_cap fallback: it would lose parallelism.sh's cgroup awareness.

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || err "Required command not found in PATH: $1"
}

usage_common() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --ort-version <tag>           ONNX Runtime git tag/branch to checkout (default: ${ORT_VERSION})
  --build-type <cfg>            Native CPU build type: Release|RelWithDebInfo|Debug|MinSizeRel (default: ${NATIVE_CPU_CONFIG})
  --wasm-config <cfg>           WASM build type: Release|RelWithDebInfo|Debug|MinSizeRel (default: ${WASM_CONFIG})
  --genai-version <tag>          ONNX Runtime GenAI git tag/branch to checkout (default: ${GENAI_VERSION})
  --genai-config <cfg>           GenAI build type: Release|RelWithDebInfo|Debug|MinSizeRel (default: ${GENAI_CONFIG})
  --skip-genai                   Skip GenAI build (default: enabled)
  -h, --help                    Show this help

Notes:
  - CLI args override environment variables.
  - GenAI is built by default. Use --skip-genai or BUILD_GENAI=false to disable.
  - You can also set ORT_VERSION, NATIVE_CPU_CONFIG, WASM_CONFIG, GENAI_VERSION, GENAI_CONFIG via env.
EOF
}

# A separated nvcc standard value is another input to the pinned sccache parser.
ort_cuda_standard_options_ok() {
  [ "$(grep -cF 'SHELL:-std=c++20>' "$1")" = 2 ] || return 1
  ! grep -F 'SHELL:--std' "$1" >/dev/null || return 1
  return 0
}

# Usage: <patch dir> <applier> <patch>...; a missing or stale patch fails the build.
_apply_ort_source_patches() {
  local dir="$1" applier="$2" patch
  shift 2
  for patch in "$@"; do
    [ -f "${dir}/${patch}" ] || err "ORT patch ${dir}/${patch} not found -- is it bind-mounted into this RUN (Dockerfile.media)?"
    bash "${applier}" "${dir}/${patch}" "${ORT_SRC_DIR}" "ORT ${patch}" \
      || err "ORT patch ${patch} does not apply to ${ORT_SRC_DIR}"
  done
}

# ORT's CUDA source fixes; the MIGraphX patches left with the in-tree EP (docs/upstreamable-patches.md entries 24 and 25).
apply_ort_gpu_source_patches() {
  _apply_ort_source_patches "${1:-/opt/scripts/patches/onnxruntime}" "${2:-/opt/scripts/core/apply-patch.sh}" \
    002-cuda-dynamic-sparse-attention-cstdint.patch 003-cuda-standard-sccache.patch
  ort_cuda_standard_options_ok "${ORT_SRC_DIR}/cmake/onnxruntime_providers_cuda_plugin.cmake" \
    || err "ORT CUDA plugin standard options are not verified"
}

# The CPU fixes every arch compiles (docs/upstreamable-patches.md entry 27).
apply_ort_cpu_source_patches() {
  _apply_ort_source_patches "${1:-/opt/scripts/patches/onnxruntime}" "${2:-/opt/scripts/core/apply-patch.sh}" \
    004-mlas-shared-prepack-scales-guard.patch
}

init_defaults() {
  ORT_VERSION="${ORT_VERSION:-${ONNXRUNTIME_VERSION:?onnxruntime lib/common.sh: ONNXRUNTIME_VERSION unset}}"
  ORT_REPO="${ORT_REPO:-https://github.com/microsoft/onnxruntime.git}"
  ORT_SRC_DIR="${ORT_SRC_DIR:-/opt/onnxruntime}"

  WASM_OUTPUT_DIR="${WASM_OUTPUT_DIR:-/usr/local/lib/onnxruntime-web}"
  WASM_CONFIG="${WASM_CONFIG:-Release}"
  BUILD_DIR="${BUILD_DIR:-${ORT_SRC_DIR}/build_wasm_output}"

  NATIVE_CPU_BUILD_DIR="${NATIVE_CPU_BUILD_DIR:-${ORT_SRC_DIR}/build_native_cpu}"
  NATIVE_CPU_OUTPUT_DIR="${NATIVE_CPU_OUTPUT_DIR:-/usr/local/lib/onnxruntime-cpu}"
  NATIVE_GPU_OUTPUT_DIR="${NATIVE_GPU_OUTPUT_DIR:-/usr/local/lib/onnxruntime-gpu}"
  NATIVE_CPU_CONFIG="${NATIVE_CPU_CONFIG:-Release}"

  BUILD_NATIVE_CPU="${BUILD_NATIVE_CPU:-true}"
  BUILD_DNNL_EP="${BUILD_DNNL_EP:-true}"
  BUILD_XNNPACK_EP="${BUILD_XNNPACK_EP:-true}"

  BUILD_GENAI="${BUILD_GENAI:-true}"
  GENAI_VERSION="${GENAI_VERSION:-${ONNXRUNTIME_GENAI_VERSION:?onnxruntime lib/common.sh: ONNXRUNTIME_GENAI_VERSION unset}}"
  GENAI_REPO="${GENAI_REPO:-https://github.com/microsoft/onnxruntime-genai.git}"
  GENAI_SRC_DIR="${GENAI_SRC_DIR:-${ORT_SRC_DIR}-genai}"
  GENAI_BUILD_DIR="${GENAI_BUILD_DIR:-${GENAI_SRC_DIR}/build}"
  GENAI_OUTPUT_DIR="${GENAI_OUTPUT_DIR:-/usr/local/lib/onnxruntime-genai}"
  GENAI_CONFIG="${GENAI_CONFIG:-Release}"

  USE_UV_VENV="${USE_UV_VENV:-true}"
  UV_VENV_DIR="${UV_VENV_DIR:-${ORT_SRC_DIR}/.venv}"

  CMAKE_POLICY_VERSION_MINIMUM="${CMAKE_POLICY_VERSION_MINIMUM:-3.5}"

  SKIP_DEP_INSTALL="${SKIP_DEP_INSTALL:-false}"
  # false sheds the WebGPU wasm flavors, and the js step then trims the ort.webgpu*/ort.jspi* bundles.
  ORT_WASM_WEBGPU_FLAVORS="${ORT_WASM_WEBGPU_FLAVORS:-true}"
}

parse_common_args() {
  init_defaults

  while [ $# -gt 0 ]; do
    case "$1" in
      --ort-version|--build-type|--native-cpu-config|--native-config|--wasm-config|--genai-version|--genai-config)
        [ $# -ge 2 ] || err "$1 requires a value" ;;
    esac
    case "$1" in
      --ort-version)
        ORT_VERSION="$2"
        shift 2
        ;;
      --build-type|--native-cpu-config|--native-config)
        NATIVE_CPU_CONFIG="$2"
        shift 2
        ;;
      --wasm-config)
        WASM_CONFIG="$2"
        shift 2
        ;;
      --genai-version)
        GENAI_VERSION="$2"
        shift 2
        ;;
      --genai-config)
        GENAI_CONFIG="$2"
        shift 2
        ;;
      --build-genai)
        BUILD_GENAI="true"
        shift
        ;;
      --skip-genai)
        BUILD_GENAI="false"
        shift
        ;;
      -h|--help)
        usage_common
        exit 0
        ;;
      *)
        err "Unknown argument: $1 (use --help)"
        ;;
    esac
  done

  validate_build_type "${NATIVE_CPU_CONFIG}" "--build-type"
  validate_build_type "${WASM_CONFIG}" "--wasm-config"
  validate_build_type "${GENAI_CONFIG}" "--genai-config"

  export ORT_VERSION ORT_REPO ORT_SRC_DIR
  export WASM_OUTPUT_DIR WASM_CONFIG BUILD_DIR
  export NATIVE_CPU_BUILD_DIR NATIVE_CPU_OUTPUT_DIR NATIVE_GPU_OUTPUT_DIR NATIVE_CPU_CONFIG
  export BUILD_NATIVE_CPU BUILD_DNNL_EP BUILD_XNNPACK_EP
  export BUILD_GENAI GENAI_VERSION GENAI_REPO GENAI_SRC_DIR GENAI_BUILD_DIR GENAI_OUTPUT_DIR GENAI_CONFIG
  export USE_UV_VENV UV_VENV_DIR
  export CMAKE_POLICY_VERSION_MINIMUM
  export SKIP_DEP_INSTALL ORT_WASM_WEBGPU_FLAVORS
}

genai_extensions_src_dir() { printf '%s/.pinned-deps/onnxruntime-extensions\n' "${GENAI_SRC_DIR}"; }
genai_llguidance_src_dir() { printf '%s/.pinned-deps/llguidance\n' "${GENAI_SRC_DIR}"; }

validate_build_type() {
  local v="$1"
  local flag="$2"
  case "${v}" in
    Release|RelWithDebInfo|Debug|MinSizeRel) ;;
    *) err "Invalid ${flag} '${v}'" ;;
  esac
}

detect_jobs() {
  if [ -n "${JOBS:-}" ]; then
    export JOBS
    info "Using JOBS=${JOBS}"
    return 0
  fi

  JOBS="$(compute_jobs_with_mem_cap "" 2000)"
  export JOBS
  info "Using JOBS=${JOBS}"
}

source_build_acceleration_helpers() {
  local include_sccache="${1:-false}"
  local helper

  for helper in \
    "/opt/scripts/core/compiler-cache.sh" \
    "${_ONNX_LIB_DIR}/../../../../01-core/compiler-cache.sh"; do
    if [ -f "${helper}" ]; then
      # shellcheck disable=SC1090
      source "${helper}"
      setup_ccache || return 1
      if [ "${include_sccache}" = "true" ] && command -v setup_sccache >/dev/null 2>&1; then
        setup_sccache || return 1
      fi
      setup_lld_linker
      return 0
    fi
  done

  return 0
}

if ! declare -F setup_host_python_environment >/dev/null 2>&1; then
  setup_host_python_environment() {
    HOST_PYTHON_BIN="$(host_python_bin)"
    HOST_PYTHON="${HOST_PYTHON_BIN}"
    export HOST_PYTHON_BIN HOST_PYTHON
    export PYTHON_EXECUTABLE="${HOST_PYTHON_BIN}" \
           Python_EXECUTABLE="${HOST_PYTHON_BIN}" \
           Python3_EXECUTABLE="${HOST_PYTHON_BIN}"
  }
fi

ensure_uv_python_packages() {
  local python_bin="${1:-}"
  shift || true

  [ "$#" -gt 0 ] || return 0
  require_cmd uv

  if [ -z "${python_bin}" ]; then
    python_bin="$(host_python_bin)"
  fi

  uv pip install --python "${python_bin}" "$@"
}

ensure_onnx_output_tree() {
  local output_dir="${1:?output dir required}"

  mkdir -p "${output_dir}" "${output_dir}/lib" "${output_dir}/include" "${output_dir}/wheels"
}

ensure_onnx_gpu_placeholder_output_dir() {
  ensure_onnx_output_tree "${NATIVE_GPU_OUTPUT_DIR}"
}

collect_wheels_from_tree() {
  local search_root="${1:?search root required}"
  local output_dir="${2:?output dir required}"
  local wheel_label="${3:-wheel}"
  local wheel_path

  [ -d "${search_root}" ] || return 0
  mkdir -p "${output_dir}/wheels"

  local _wheels_found=0
  # A cp3XYt twin is never a GIL wheel; onnx_build_free_threaded_wheel stores its own.
  while read -r wheel_path; do
    _wheels_found=1
    info "Copying ${wheel_label}: ${wheel_path}"
    cp "${wheel_path}" "${output_dir}/wheels/"
    ls -lh "${output_dir}/wheels/$(basename "${wheel_path}")"
  done < <(find "${search_root}" -name "*.whl" ! -name "*-cp3[0-9]*t-*.whl" -type f 2>/dev/null || true)
  [ "${_wheels_found}" -eq 1 ] || info "No wheels found in ${search_root}"
}

maybe_build_source_wheel() {
  local source_dir="${1:?source dir required}"
  local output_dir="${2:?output dir required}"
  local python_bin="${3:?python binary required}"
  local package_label="${4:-package}"

  if [ -n "$(ls -A "${output_dir}/wheels" 2>/dev/null || true)" ]; then
    return 0
  fi

  if [ -f "${source_dir}/pyproject.toml" ] || [ -f "${source_dir}/setup.py" ]; then
    info "No ${package_label} wheels found; attempting pip wheel build from source"
    mkdir -p "${output_dir}/wheels"
    "${python_bin}" -m pip wheel -w "${output_dir}/wheels" "${source_dir}" || info "pip wheel failed for ${package_label} source"
    ls -lh "${output_dir}/wheels"/*.whl 2>/dev/null || true
  else
    info "${package_label} python packaging not detected; skipping pip wheel"
  fi
}

run_onnx_native_build() {
  local build_dir="$1" config="$2" failure="$3"
  shift 3
  if ! "$@"; then
    if cross_build_is_active; then
      warn "${failure}; rerunning single-threaded verbose build for diagnostics"
      cmake --build "${build_dir}/${config}" --config "${config}" --parallel 1 --verbose || true
    fi
    exit 1
  fi
  cmake_assert_compiler_cache_pin "${build_dir}/${config}" "${_ort_launcher:-}" || exit 1
  assert_onnx_webgpu_static_plugin "${build_dir}/${config}" || exit 1
}

collect_onnx_native_wheels() {
  local build_dir="$1" output_dir="$2" python="$3" wheel_label="$4" source_label="$5"
  collect_wheels_from_tree "${build_dir}" "${output_dir}" "${wheel_label}"
  if [ -z "$(ls -A "${output_dir}/wheels" 2>/dev/null || true)" ] && { ! cross_build_is_active; }; then
    maybe_build_source_wheel "${ORT_SRC_DIR}" "${output_dir}" "${python}" "${source_label}"
  fi
}

copy_onnx_headers_to_output() {
  local output_dir="${1:?output dir required}"
  local search_dir header_path

  shift
  mkdir -p "${output_dir}/include"

  for search_dir in "$@"; do
    [ -d "${search_dir}/include" ] || continue
    cp -a "${search_dir}/include/." "${output_dir}/include/" 2>/dev/null || true
    info "Copied headers from ${search_dir}/include"
  done

  for search_dir in "$@"; do
    [ -d "${search_dir}/include" ] || continue
    while read -r header_path; do
      cp "${header_path}" "${output_dir}/include/" 2>/dev/null || true
    done < <(find "${search_dir}/include" \( -name "onnxruntime*.h" -o -name "onnxruntime*.inc" \) -type f 2>/dev/null || true)
    # .inc too: onnxruntime_experimental_c_api.h includes its .inc by relative path.
  done
}

verify_onnxruntime_core_header() {
  local output_dir="${1:?output dir required}"
  shift || true

  if [ -f "${output_dir}/include/onnxruntime_c_api.h" ]; then
    info "Found onnxruntime_c_api.h in ${output_dir}/include"
    return 0
  fi

  warn "onnxruntime_c_api.h not found in ${output_dir}/include"
  for search_dir in "$@"; do
    [ -d "${search_dir}" ] || continue
    find "${search_dir}" -name "onnxruntime_c_api.h" 2>/dev/null | head -5 || true
  done
}

copy_onnx_libraries_to_output() {
  local build_dir="${1:?build dir required}"
  local build_config="${2:?build config required}"
  local output_dir="${3:?output dir required}"

  mkdir -p "${output_dir}/lib"
  apply_shared_library_action "${build_dir}/${build_config}" 1 2 \
    'libonnxruntime*.so*' 'libonnxruntime_providers_*.so*' cp -t "${output_dir}/lib/"
}

ensure_onnxruntime_symlink() {
  local output_dir="${1:?output dir required}"
  local onnx_lib="" onnx_base="" onnx_soname=""

  # The GPU call site passes an unchecked dir, so a missing lib dir must not trip set -e.
  onnx_lib="$(find "${output_dir}/lib" -maxdepth 1 -name 'libonnxruntime.so.*' -type f 2>/dev/null | head -1 || true)"
  if [ -n "${onnx_lib}" ]; then
    onnx_base="$(basename "${onnx_lib}")"
    if [ ! -e "${output_dir}/lib/libonnxruntime.so" ]; then
      ln -sf "${onnx_base}" "${output_dir}/lib/libonnxruntime.so"
      info "Created symlink: libonnxruntime.so -> ${onnx_base}"
    fi

    # Consumers NEED the SONAME link, which the host ldconfig never creates for a foreign-arch ELF.
    if command -v objdump >/dev/null 2>&1; then
      onnx_soname="$({ objdump -p "${onnx_lib}" 2>/dev/null || true; } | awk '/^[[:space:]]*SONAME/ { print $2; exit }')"
    elif command -v readelf >/dev/null 2>&1; then
      onnx_soname="$({ LC_ALL=C readelf -d "${onnx_lib}" 2>/dev/null || true; } | sed -n 's/.*(SONAME)[^[]*\[\(.*\)\].*/\1/p' | head -1)"
    fi
    # A path-bearing SONAME would link into another directory, so it counts as unreadable.
    case "${onnx_soname}" in ""|*/*) onnx_soname="" ;; esac

    if [ -z "${onnx_soname}" ]; then
      warn "No DT_SONAME readable from ${onnx_base}; SONAME symlink not created"
    elif [ "${onnx_soname}" != "${onnx_base}" ] && [ ! -e "${output_dir}/lib/${onnx_soname}" ]; then
      ln -sf "${onnx_base}" "${output_dir}/lib/${onnx_soname}"
      info "Created SONAME symlink: ${onnx_soname} -> ${onnx_base}"
    fi
  fi
}

symlink_output_libraries_into_usr_local() {
  local output_dir="${1:?output dir required}"

  find "${output_dir}/lib" -type f -name "lib*.so*" -print0 2>/dev/null | \
    xargs -0 -r ln -sf -t /usr/local/lib/ 2>/dev/null || true

  ldconfig 2>/dev/null || true
}

# append_onnx_native_base_build_args <array> <build_dir> <config> <jobs>: the build.sh flags every native build shares.
append_onnx_native_base_build_args() {
  local build_args_name="$1"
  # shellcheck disable=SC2178
  local -n build_args_ref="${build_args_name}"
  local build_dir="$2" config="$3" jobs="$4"

  build_args_ref+=(
    --build_dir "${build_dir}"
    --config "${config}"
    --build_shared_lib
    --parallel "${jobs}"
    --compile_no_warning_as_error
    --skip_submodule_sync
    --skip_tests
    # --skip_tests still compiles the test binaries, and onnxruntime_test_all fails to link on the CUDA lane.
    --cmake_extra_defines onnxruntime_BUILD_UNIT_TESTS=OFF
    --allow_running_as_root
    --use_mimalloc
    --use_lock_free_queue
    # ort.fbs.h asserts flatbuffers 23; ROCm 10.1 puts its 25 on CMake's PATH-derived /opt/rocm prefix, so only the pinned fetch may serve it.
    --cmake_extra_defines CMAKE_DISABLE_FIND_PACKAGE_flatbuffers=TRUE
  )
}

# append_onnx_rocm_isolation_args <array>: hide a ROCm root from a non-ROCm ORT build. See docs/linux-accelerator-images.md#where-rocm-101-puts-migraphx
append_onnx_rocm_isolation_args() {
  # shellcheck disable=SC2178
  local -n rocm_iso_ref="$1"
  local root="${ROCM_HOME:-/opt/rocm}"
  [ -d "${root}" ] || return 0
  # /opt/rocm/bin on PATH makes /opt/rocm a CMake search prefix; since 10.1 it serves flatbuffers and nlohmann_json.
  rocm_iso_ref+=(--cmake_extra_defines "CMAKE_IGNORE_PREFIX_PATH=${root}")
}

# The checkout disappears after installation; preserve its own notices, not a possibly different release's files.
stage_onnx_native_licenses() {
  local src_dir="${1:?source dir required}" output_dir="${2:?output dir required}" file
  for file in LICENSE ThirdPartyNotices.txt; do
    if [[ ! -f "${src_dir}/${file}" || -L "${src_dir}/${file}" || ! -s "${src_dir}/${file}" || ! -r "${src_dir}/${file}" ]]; then
      printf 'ERROR: ONNX Runtime source license missing, empty, unreadable or not a regular file: %s\n' "${src_dir}/${file}" >&2
      return 1
    fi
  done
  if [[ -L "${output_dir}/licenses" ]]; then
    printf 'ERROR: ONNX Runtime license output must not be a symlink: %s\n' "${output_dir}/licenses" >&2
    return 1
  fi
  mkdir -p "${output_dir}/licenses" || return $?
  for file in LICENSE ThirdPartyNotices.txt; do
    if [[ -L "${output_dir}/licenses/${file}" ]]; then
      printf 'ERROR: ONNX Runtime license output must not be a symlink: %s\n' "${output_dir}/licenses/${file}" >&2
      return 1
    fi
  done
  for file in LICENSE ThirdPartyNotices.txt; do
    install -m 0644 "${src_dir}/${file}" "${output_dir}/licenses/${file}" || return $?
  done
}

# finalize_onnx_native_output <build_dir> <config> <output_dir> <src_dir>: the install tail every native build shares.
finalize_onnx_native_output() {
  local build_dir="${1:?build dir required}"
  local build_config="${2:?build config required}"
  local output_dir="${3:?output dir required}"
  local src_dir="${4:?source dir required}"

  verify_onnxruntime_core_header "${output_dir}" "${src_dir}" "${build_dir}"
  copy_onnx_libraries_to_output "${build_dir}" "${build_config}" "${output_dir}"
  stage_onnx_dnnl_runtime "${build_dir}" "${build_config}" "${output_dir}" || return $?
  onnx_final_run_paths "$(onnx_dnnl_prefix "${build_dir}" "${build_config}")" "${output_dir}/lib" || return $?
  assert_onnx_final_run_paths "${build_dir}" "${output_dir}/lib" || return $?
  stage_onnx_native_licenses "${src_dir}" "${output_dir}" || return $?
  ensure_onnxruntime_symlink "${output_dir}"
  symlink_output_libraries_into_usr_local "${output_dir}"
}

# <build_dir> <config> <output_dir> <build-args array name>: build.sh again on a free-threaded venv in the warm tree, so only what sees Python rebuilds.
onnx_build_free_threaded_wheel() {
  local build_dir="$1" config="$2" output_dir="$3" ftpy="${TMPDIR:-/tmp}/onnxruntime-ft-venv/bin/python" started
  local -n _oft_args="$4"
  local a has_wheel=0
  for a in "${_oft_args[@]}"; do [ "${a}" != --build_wheel ] || has_wheel=1; done
  # A cross build without the target's Python dev files builds no GIL wheel, so there is nothing to twin.
  [ "${has_wheel}" = 1 ] || { info "ONNX Runtime: no GIL wheel in this build, so no free-threaded twin"; return 0; }
  # The repo path is also the RUN's per-file mount: lib/ sits four levels below 03-media in both.
  # shellcheck source=../../../../free-threaded-wheels.sh
  source "${_ONNX_LIB_DIR}/../../../../free-threaded-wheels.sh" || err "ONNX Runtime: free-threaded-wheels.sh is not mounted; its RUN needs the per-file mount"
  ft_twin_start onnxruntime "${ftpy%/bin/python}" "$(host_python_bin)" numpy packaging setuptools wheel \
    || { [ $? -eq 1 ] && return 0; err "ONNX Runtime: the free-threaded twin cannot be built (see above)"; }
  started="${SECONDS}"
  local -a ft_defines=("Python_EXECUTABLE=${ftpy}")
  # A cross twin compiles against the target's X.Yt headers; native leaves FindPython to the venv.
  [ -z "${FT_TARGET_INCLUDE:-}" ] || ft_defines+=("Python_INCLUDE_DIR=${FT_TARGET_INCLUDE}")
  (
    eval "$(ft_target_env)"
    export PATH="${ftpy%/python}:${PATH}" Python_EXECUTABLE="${ftpy}" Python3_EXECUTABLE="${ftpy}" PYTHON_EXECUTABLE="${ftpy}"
    "${ORT_SRC_DIR}/build.sh" "${_oft_args[@]}" --cmake_extra_defines "${ft_defines[@]}" || exit $?
    assert_onnx_webgpu_static_plugin "${build_dir}/${config}"
  ) || err "ONNX Runtime: the free-threaded pass over ${build_dir} failed"
  info "ONNX Runtime: ${build_dir} rebuilt for ${ftpy} in $(( SECONDS - started ))s"
  if [ -n "${FT_TARGET_PLATFORM_TAG:-}" ]; then
    retag_directory_wheels "${build_dir}/${config}/dist" "*-cp3*t" "${FT_TARGET_PLATFORM_TAG}" "${ftpy}"
  fi
  add_onnx_dnnl_runtime_to_wheels "${build_dir}/${config}/dist" "${build_dir}" "${config}" "${ftpy}" || err "ONNX Runtime: the free-threaded DNNL wheel lacks its libdnnl.so.3 (see above)"
  ft_twin_store_built "${build_dir}/${config}/dist" "${output_dir}/wheels-free-threaded" || err "ONNX Runtime: no proved free-threaded twin (see above)"
  record_onnx_webgpu_build_products "${build_dir}/${config}" "${output_dir}" free-threaded "$4" \
    || err "ONNX Runtime: the free-threaded WebGPU build proof failed"
  rm -rf "${ftpy%/bin/python}"
}

# Build once against the native headers before the warm ORT tree becomes free-threaded.
build_onnx_webgpu_factory_probe() {
  local config_dir="${1:?configured ORT build required}" output_dir="${2:?ORT output prefix required}" required CMAKE_COMPILER_CACHE_PIN=''
  local probe_build="${config_dir}/webgpu-factory-probe"
  local -a probe_args=(-S "${_ONNX_LIB_DIR}/webgpu-factory-probe" -B "${probe_build}"
    "-DORT_CONFIG_DIR=${config_dir}" "-DORT_INCLUDE_DIR=${output_dir}/include")
  for required in append_cmake_cache_linker_args cmake_assert_compiler_cache_pin run_cmake_build_with_fallback; do
    if ! declare -F "${required}" >/dev/null; then
      printf 'ERROR: native WebGPU probe requires %s\n' "${required}" >&2
      return 1
    fi
  done
  append_cmake_cache_linker_args probe_args || return $?
  cmake "${probe_args[@]}" || return $?
  cmake_assert_compiler_cache_pin "${probe_build}" "${CMAKE_COMPILER_CACHE_PIN}" || return $?
  run_cmake_build_with_fallback "${probe_build}" 1 || return $?
  cmake --install "${probe_build}" --prefix "${output_dir}" || return $?
}

# Wheel repair changes bytes later; this receipt preserves each product at its checked build boundary.
record_onnx_webgpu_build_products() {
  local config_dir="$1" output_dir="$2" phase="$3" expected=OFF revision option has_wheel=0
  local -n _owbp_args="$4"
  local -a _owbp_options=()
  if onnx_webgpu_enabled_for_target; then expected=ON; fi
  assert_onnx_webgpu_static_plugin "${config_dir}" || return $?
  for option in "${_owbp_args[@]}"; do if [ "${option}" = --build_wheel ]; then has_wheel=1; fi; done
  if [ "${phase}:${has_wheel}" = gil:0 ]; then _owbp_options+=(--without-wheel); fi
  revision="$(git -C "${ORT_SRC_DIR}" rev-parse --verify HEAD)" || return $?
  python3 "${_ONNX_LIB_DIR}/ort-webgpu-build-proof.py" --prefix "${output_dir}" --cmake-dir "${config_dir}" \
    --phase "${phase}" --expected "${expected}" --source-ref "${ORT_VERSION}" --source-revision "${revision}" \
    "${_owbp_options[@]}"
}

# report_onnx_build_output <headline> <output_dir>: advisory only, since a stage may never fill its wheels dir.
report_onnx_build_output() {
  local headline="${1:?headline required}"
  local output_dir="${2:?output dir required}"

  info "${headline}. Artifacts in ${output_dir}"
  info "Wheels in ${output_dir}/wheels"
  ls -lh "${output_dir}/wheels"/*.whl 2>/dev/null || true
  find "${output_dir}/lib" -maxdepth 1 -type f -name "*.so*" -printf '%f\n' 2>/dev/null | head -20 || true
}

append_onnx_cross_toolchain_args() {
  local -n onnx_cross_args="$1"
  # CMAKE_LIBRARY_ARCHITECTURE would break ORT's FindPython and GenAI's root-only target lookup.
  onnx_cross_args+=(
    --cmake_extra_defines
    CMAKE_SYSTEM_NAME=Linux
    CMAKE_SYSTEM_PROCESSOR="${CROSS_TARGET_PROCESSOR}"
    CMAKE_C_COMPILER="${CC}"
    CMAKE_CXX_COMPILER="${CXX}"
    CMAKE_ASM_COMPILER="${CC}"
    CMAKE_SYSROOT=/
    CMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
    CMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY
    CMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY
    CMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY
  )
}

# <array>: a cross build takes the toolchain defines and builds the wheel only with the target's Python dev files; native always builds it.
append_onnx_wheel_mode_args() {
  local -n _aowma_out="$1"
  if cross_build_is_active; then
    append_onnx_cross_cmake_build_args "$1"
    if command -v cross_target_python_dev_ready >/dev/null 2>&1 && cross_target_python_dev_ready; then
      info "Target Python dev files available; enabling ONNX Runtime wheel build in cross mode"
      _aowma_out+=(--build_wheel)
    else
      info "Skipping ONNX Runtime wheel build in cross mode; target Python headers/wheels are not safely buildable in the amd64 host container"
    fi
  else
    _aowma_out+=(--build_wheel)
  fi
}

append_onnx_cross_cmake_build_args() {
  local build_args_name="$1"
  # shellcheck disable=SC2178
  local -n build_args_ref="${build_args_name}"

  local enable_python="OFF"
  if command -v cross_target_python_dev_ready >/dev/null 2>&1 && cross_target_python_dev_ready; then
    enable_python="ON"
    info "Target Python dev files available; enabling ONNX Runtime Python in cross mode"
  fi

  append_onnx_cross_toolchain_args "${build_args_name}"
  build_args_ref+=(
    "onnxruntime_ENABLE_PYTHON=${enable_python}"
    onnxruntime_BUILD_UNIT_TESTS=OFF
    onnxruntime_GENERATE_TEST_REPORTS=OFF
  )
  # RVV kernels are gated on ORT's own define, not on -march; see docs/riscv64-rva23-baseline.md § Where it is set
  if [ "$(cross_target_arch)" = "riscv64" ]; then
    build_args_ref+=(--cmake_extra_defines onnxruntime_USE_RVV=ON)
  fi
}

# Configured booleans distinguish the static plugin from the old in-tree EP; they do not prove registration or inference.
assert_onnx_webgpu_static_plugin() {
  local dir="$1" want="${2:-}" dawn="${3:-}"
  if [ -z "${want}" ]; then
    want=OFF
    if onnx_webgpu_enabled_for_target; then want=ON; fi
  fi
  dawn="${dawn:-${want}}"
  case "${want}:${dawn}" in ON:ON|ON:OFF|OFF:OFF) ;; *) return 2 ;; esac
  cmake_assert_configured_entries "${dir}" bool \
    "onnxruntime_USE_WEBGPU=${want}" "onnxruntime_USE_EP_API_ADAPTERS=${want}" \
    "onnxruntime_WEBGPU_STATIC_PLUGIN=${want}" "onnxruntime_USE_EXTERNAL_DAWN=${dawn}" || return $?
  printf '[WebGPU] %s: static_plugin=%s, EP adapters=%s, external Dawn=%s\n' "${dir}/CMakeCache.txt" "${want}" "${want}" "${dawn}" >&2
}

# LTO and WebGPU stay off unless their ORT_ENABLE_* toggles say otherwise.
append_onnx_optional_lto_webgpu_args() {
  local build_args_name="$1"
  # shellcheck disable=SC2178
  local -n build_args_ref="${build_args_name}"

  if [ "${ORT_ENABLE_LTO:-false}" = "true" ]; then
    build_args_ref+=(--enable_lto)
  fi
  if onnx_webgpu_enabled_for_target; then
    build_args_ref+=(--use_webgpu static_plugin --use_external_dawn)
    # GCC 16 errors on the constexpr matchers Dawn's tint generates; Dawn only silences them with clang flags.
    build_args_ref+=(--cmake_extra_defines "CMAKE_CXX_FLAGS=-Wno-error=invalid-constexpr -Wno-invalid-constexpr")
  fi
}

# Cross-compiled Dawn is unproven, so non-amd64 targets also need ORT_WEBGPU_ALLOW_CROSS=true.
onnx_webgpu_enabled_for_target() {
  [ "${ORT_ENABLE_WEBGPU:-false}" = "true" ] || return 1
  local arch="${TARGET_ARCH:-${TARGETARCH:-amd64}}"
  case "${arch}" in
    amd64|x86_64) return 0 ;;
    *) [ "${ORT_WEBGPU_ALLOW_CROSS:-false}" = "true" ] ;;
  esac
}

append_onnx_lld_build_args() {
  local build_args_name="$1"
  # shellcheck disable=SC2178
  local -n build_args_ref="${build_args_name}"

  if compiler_tool_enabled ld.lld "${USE_LLD:-true}" literal-false; then
    build_args_ref+=(
      --cmake_extra_defines
      CMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld
      CMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld
      CMAKE_MODULE_LINKER_FLAGS=-fuse-ld=lld
    )
    info "Using lld linker for faster linking"
  fi
}

# Keep CPU apt flags distinct while preserving update and install failure behavior.
install_onnx_native_dependencies() {
  [ "${SKIP_DEP_INSTALL:-false}" != true ] || return 0
  local -a apt=(apt-get) update=() install=(-y)
  if [ "$1" = gpu ]; then update=(-qq); install+=(--no-install-recommends); fi
  if command -v sudo >/dev/null 2>&1; then apt=(sudo apt-get); fi
  if "${apt[@]}" update "${update[@]}"; then
    "${apt[@]}" install "${install[@]}" libgcc-s1 || return "$?"
  fi
  return 0
}

# Cache setup exports must remain in the caller, outside the launcher's command substitution.
_onnx_compiler_cache_launcher() {
  local -n _onnx_launcher_result="$1"
  compiler_cache_launcher_env || return $?
  _onnx_launcher_result="$(compiler_cache_launcher)" || return $?
}

# The GPU launcher as build.py's define; compiler_cache_gpu_launcher (01-core/common.sh) decides it.
append_onnx_gpu_cache_args() {
  local -n _onnx_gpu_cache_result="$1"
  local launcher=''
  compiler_cache_gpu_launcher launcher "$2" || return $?
  [ -z "${launcher}" ] || _onnx_gpu_cache_result+=(--cmake_extra_defines "CMAKE_$2_COMPILER_LAUNCHER=${launcher}")
}

append_onnx_ccache_build_args() {
  local build_args_name="$1"
  # shellcheck disable=SC2178
  local -n build_args_ref="${build_args_name}"

  # The switch alone decides: a missing ccache binary once kept sccache off this build.
  if ! _flag_disabled "${USE_CCACHE:-true}" tool; then
    if [ -z "${CMAKE_C_COMPILER_LAUNCHER:-}" ]; then
      _ort_launcher=""
      _onnx_compiler_cache_launcher _ort_launcher || return $?
      info "Using ${_ort_launcher} for faster compilation (via cmake_extra_defines)"
    else
      _ort_launcher="${CMAKE_CXX_COMPILER_LAUNCHER:-${CMAKE_C_COMPILER_LAUNCHER}}"
      info "compiler cache already configured via environment (CMAKE_C_COMPILER_LAUNCHER=${CMAKE_C_COMPILER_LAUNCHER})"
    fi
    # The environment alone loses to pthreadpool's FORCEd cache entry, so the launcher always travels as a define.
    build_args_ref+=(--cmake_extra_defines)
    append_cmake_compiler_cache_pin build_args_ref "${_ort_launcher}" ""
  fi
}

pc_numeric_version_from_ort_version() {
  local v="$1"
  local out
  
  if [ "${v}" = "main" ] || [ "${v}" = "master" ]; then
    out="$(curl -sL --connect-timeout 10 --max-time 30 https://raw.githubusercontent.com/microsoft/onnxruntime/main/VERSION_NUMBER | tr -d '\n\r' | sed -E 's/[^0-9.].*//')"
    if [ -z "${out}" ]; then
      printf '%s' "0.0.0"
    else
      printf '%s' "${out}"
    fi
  else
    out="$(printf '%s' "${v}" | sed -E 's/^v//' | sed -E 's/[^0-9.].*$//')"
    if [ -z "${out}" ]; then
      printf '%s' "0.0.0"
    else
      printf '%s' "${out}"
    fi
  fi
}

detect_target_arch() { arch_oci; }

