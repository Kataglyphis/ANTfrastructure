#!/usr/bin/env bash
# The amd64 images' chain torch and torchvision: ROCm on the rocm image, OpenMP OpenBLAS on the CPU one. docs/linux-accelerator-images.md#the-amd64-cpu-torch-runs-on-openmp-openblas
set -euo pipefail

# shellcheck source=torch-build-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/torch-build-lib.sh"
# shellcheck source=torch-source-pins.sh
source "$(dirname "${BASH_SOURCE[0]}")/torch-source-pins.sh"
resolve_torch_source_refs

: "${APP_WHEELHOUSE_DIR:=/opt/torch-rocm-wheels}"
: "${APP_WHEELHOUSE_FT_DIR:=/opt/torch-rocm-wheels-free-threaded}"
# Off /tmp: the torch tree with three gfx targets outgrows a tmpfs.
: "${APP_WHEELHOUSE_BUILD_ROOT:=/var/tmp/torch-rocm}"
: "${ROCM_PATH:=/opt/rocm}"

# shellcheck source=../../lib/log-bootstrap.sh
_LOG_BOOTSTRAP_REGISTRAR_ONLY=1 source "$(dirname "${BASH_SOURCE[0]}")/../../lib/log-bootstrap.sh"
log_bootstrap_fallbacks command plain log warn

wheel_platform=linux_x86_64
src_dir="${APP_WHEELHOUSE_BUILD_ROOT}/pytorch"
BUILD_PYTHON="${APP_WHEELHOUSE_BUILD_ROOT}/venv/bin/python"

# rocm on the amd64 rocm image, openblas on the amd64 image without a GPU stack, empty elsewhere.
torch_source_flavor() {
    [ "${TARGET_ARCH:-${TARGETARCH:-}}" = amd64 ] || return 0
    if [ "${ENABLE_AMD:-false}" = true ]; then
        printf rocm
    elif [ "${ENABLE_NVIDIA:-false}" != true ]; then
        printf openblas
    fi
    return 0
}

# The local version label the wheel gate, the wrapper and the smoke read.
torch_local_tag() {
    case "${flavor:?}" in
        rocm) printf 'rocm%s' "${ROCM_VERSION:?versions.env pins ROCm}" ;;
        *) printf '%s' "${flavor}" ;;
    esac
}

# <targets>: ROCM_GFX_TARGETS as a ';'-list of distinct case-sensitive gfx names, the rule Get-RocmGpuTargetList holds on Windows.
rocm_gfx_targets_valid() {
    local -a list=()
    [[ "$1" =~ ^gfx[0-9a-f]+(\;gfx[0-9a-f]+)*$ ]] || return 1
    IFS=';' read -r -a list <<< "$1"
    [ "$(printf '%s\n' "${list[@]}" | LC_ALL=C sort -u | wc -l)" -eq "${#list[@]}" ] || return 1
    return 0
}

# <array name>: the C/C++ cache pin plus, on ROCm, the HIP launcher, so the device passes for every gfx target hit sccache too.
_torch_cmake_args() {
    local -n _trca_ref="$1"
    local hip_launcher=''
    torch_append_compiler_cache_args _trca_ref || return $?
    [ "${flavor}" = rocm ] || return 0
    compiler_cache_gpu_launcher hip_launcher HIP || return $?
    _trca_ref+=("-DCMAKE_HIP_COMPILER=${ROCM_PATH}/lib/llvm/bin/clang++")
    [ -z "${hip_launcher}" ] || _trca_ref+=("-DCMAKE_HIP_COMPILER_LAUNCHER=${hip_launcher}")
}

# ROCm lean first (flash, mem-efficient attention, kineto, MAGMA, triton off); the CPU build keeps upstream's defaults bar MKL.
_torch_flavor_env() {
    case "${flavor}" in
        rocm)
            export USE_ROCM=1 ROCM_PATH="${ROCM_PATH}" PYTORCH_ROCM_ARCH="${ROCM_GFX_TARGETS:?versions.env pins the gfx targets}"
            export USE_MAGMA=0 USE_KINETO=0 BUILD_TEST=0 USE_FLASH_ATTENTION=0 USE_MEM_EFF_ATTENTION=0
            export USE_RCCL=1 ;;
        openblas)
            # FindOpenBLAS searches no multiarch include dir; the OpenMP build's headers are named here.
            export USE_ROCM=0 USE_XPU=0 USE_MKLDNN=1 USE_OPENMP=1 OpenBLAS_HOME=/usr/include/x86_64-linux-gnu/openblas-openmp ;;
        *) return 1 ;;
    esac
}

_torch_run_setup_py() {
    (
        local tag
        tag="$(torch_local_tag)" || exit 1
        cd "${src_dir}"
        export PATH="${APP_WHEELHOUSE_BUILD_ROOT}/venv/bin:${PATH}" CMAKE_GENERATOR=Ninja CMAKE_ARGS="${cmake_args_string}"
        export MAX_JOBS="${MAX_JOBS}" USE_CUDA=0 PYTORCH_BUILD_VERSION="${PYTORCH_VERSION}+${tag}" PYTORCH_BUILD_NUMBER=0
        export BUILD_TEST=0 USE_DISTRIBUTED=1 USE_GLOO=1 USE_MPI=0 BLAS=OpenBLAS USE_NUMPY=1
        # One red run names every broken file and leaves the rest in the compiler cache.
        export SKBUILD_BUILD_TOOL_ARGS=-k0
        _torch_flavor_env || exit 1
        _wheelhouse_build_pip_wheel
    )
}

# torch only reports what FindOpenBLAS saw; without libgomp in the OpenBLAS it linked, two thread pools share the cores.
_torch_assert_openblas_omp() {
    local cache="${src_dir}/build/CMakeCache.txt" line
    for line in 'BLAS:STRING=OpenBLAS' 'OPENBLAS_USES_LIBGOMP:BOOL=TRUE'; do
        grep -qx -e "${line}" "${cache}" 2>/dev/null || { warn "torch: ${cache} lacks ${line}"; return 1; }
    done
    # The cache keeps a forwarded USE_ as a STRING, stale once its dependent option drops; torch records the value it built with.
    grep -qix -E 'USE_MKLDNN=(ON|1|TRUE|YES|Y)' "${src_dir}/build/env_forwarded.txt" 2>/dev/null && return 0
    warn "torch: ${src_dir}/build/env_forwarded.txt does not show oneDNN on"
    return 1
}

_rocm_build_venv() {
    local host_python
    host_python="$(host_python_bin)" || err "no host Python for the chain torch build venv"
    uv venv --clear --quiet --seed --python "${host_python}" "${APP_WHEELHOUSE_BUILD_ROOT}/venv"
    # Build executors are pinned to versions.env; data-only deps float, as in the riscv64 build.
    uv pip install --quiet --python "${BUILD_PYTHON}" \
        "setuptools==${PY_SETUPTOOLS_LT82_VERSION:?}" "wheel==${PY_WHEEL_VERSION:?}" "ninja==${PY_NINJA_VERSION:?}" \
        "cmake==${PY_CMAKE_VERSION:?}" "scikit-build-core==${PY_SCIKIT_BUILD_CORE_VERSION:?}" \
        "numpy==${PY_NUMPY_VERSION:?}" "packaging==${PY_PACKAGING_VERSION:?}" "typing-extensions==${PY_TYPING_EXTENSIONS_VERSION:?}" \
        "requests==${PY_REQUESTS_VERSION:?}" pyyaml six sympy filelock networkx jinja2 fsspec pillow
}

# AMD's header blanks __noinline__ for GCC, and libstdc++'s <format> does not parse after it: docs/upstream-patches-ml.md#142-pytorch-amds-header-blanks-__noinline__
rocm_header_keeps_noinline() {
    local header="${ROCM_PATH}/include/hip/amd_detail/host_defines.h"
    [ "$(grep -cx '#define __noinline__' "${header}")" = 1 ] || return 1
    # One line for one line: the compiler cache keys of every other file stay.
    sed -i 's|^#define __noinline__$|// __noinline__ stays an attribute name|' "${header}"
}

build_torch() {
    local dist_dir="${APP_WHEELHOUSE_BUILD_ROOT}/dist-torch" cmake_args_string
    local -a cmake_args=() built=()
    torch_fetch_source torch "${src_dir}" || err "cannot fetch the pinned torch ${PYTORCH_REF} source"
    # The HIP sources exist only after hipify; setup.py does not run it.
    if [ "${flavor}" = rocm ]; then
        rocm_header_keeps_noinline || err "ROCm ${ROCM_VERSION}: host_defines.h no longer blanks __noinline__ on one line; drop patch row 142 if AMD fixed it"
        (cd "${src_dir}" && "${BUILD_PYTHON}" tools/amd_build/build_amd.py >/dev/null) || err "hipify of torch ${PYTORCH_REF} failed"
    fi
    _torch_cmake_args cmake_args
    cmake_args_string="$(shell_quote_args "${cmake_args[@]}")"
    rm -rf "${dist_dir}" && mkdir -p "${dist_dir}"
    _torch_run_setup_py || err "the ${flavor} torch build failed"
    [ "${flavor}" != openblas ] || _torch_assert_openblas_omp || err "the CPU torch did not configure on the OpenMP OpenBLAS with oneDNN"
    _torch_require_c_extension "${dist_dir}" || return 1
    shopt -s nullglob
    built=("${dist_dir}"/torch-*-"${wheel_platform}".whl)
    shopt -u nullglob
    [ "${#built[@]}" -eq 1 ] || err "the ${flavor} torch build left ${#built[@]} wheels in ${dist_dir}"
    cp -a "${built[0]}" "${APP_WHEELHOUSE_DIR}/"
    log "Built $(basename "${built[0]}")"
    _torch_build_free_threaded_wheel || err "the free-threaded ${flavor} torch twin failed"
}

# hipcc never runs under a launcher here: cpp_extension drops ccache and sccache for a HIP torch, and vision's kernels are few.
build_torchvision() {
    local dist_dir="${APP_WHEELHOUSE_BUILD_ROOT}/dist-vision" vsrc="${APP_WHEELHOUSE_BUILD_ROOT}/vision" torch_wheel tag
    tag="$(torch_local_tag)" || return 1
    torch_wheel="$(compgen -G "${APP_WHEELHOUSE_DIR}/torch-*+${tag}-*.whl" | head -1 || true)"
    [ -n "${torch_wheel}" ] || err "torchvision needs the ${tag} torch wheel in ${APP_WHEELHOUSE_DIR}; run the torch build first"
    uv pip install --quiet --python "${BUILD_PYTHON}" "${torch_wheel}"
    torch_fetch_source torchvision "${vsrc}" || err "cannot fetch the pinned torchvision ${TORCHVISION_REF} source"
    rm -rf "${dist_dir}" && mkdir -p "${dist_dir}"
    # WEBP off: the runtime image carries libjpeg and libpng, not libwebp.
    (
        cd "${vsrc}"
        if [ "${flavor}" = rocm ]; then
            export FORCE_CUDA=1 ROCM_HOME="${ROCM_PATH}" PYTORCH_ROCM_ARCH="${ROCM_GFX_TARGETS:?}"
        fi
        export MAX_JOBS="${MAX_JOBS}" BUILD_VERSION="${TORCHVISION_VERSION#v}+${tag}"
        export TORCHVISION_USE_NVJPEG=0 TORCHVISION_USE_VIDEO_CODEC=0 TORCHVISION_USE_WEBP=0
        "${BUILD_PYTHON}" -m pip wheel --no-build-isolation --no-deps --wheel-dir "${dist_dir}" .
    ) || err "the ${flavor} torchvision build failed"
    cp -a "${dist_dir}"/torchvision-*.whl "${APP_WHEELHOUSE_DIR}/"
    uv pip install --quiet --python "${BUILD_PYTHON}" "${dist_dir}"/torchvision-*.whl
    "${BUILD_PYTHON}" -I -c 'import torch, torchvision; print("chain torch", torch.__version__, "hip", torch.version.hip, "torchvision", torchvision.__version__); print(torch.__config__.show())'
}

# <flavor>: its build packages; the CPU torch links the OpenMP OpenBLAS, selected so the import check runs it.
_torch_install_build_deps() {
    case "$1" in
        rocm) apt_install libopenblas-dev liblapack-dev libjpeg-dev libpng-dev ;;
        openblas)
            apt_install libopenblas-openmp-dev liblapack-dev libjpeg-dev libpng-dev
            openblas_select_openmp || err "the build image cannot select the OpenMP OpenBLAS" ;;
    esac
}

main() {
    local tag
    mkdir -p "${APP_WHEELHOUSE_DIR}" "${APP_WHEELHOUSE_FT_DIR}"
    flavor="$(torch_source_flavor)"
    if [ -z "${flavor}" ]; then
        log "Skipping the chain torch build: only the amd64 rocm and CPU images build it"
        return 0
    fi
    if [ "${flavor}" = rocm ]; then
        rocm_gfx_targets_valid "${ROCM_GFX_TARGETS:-}" || err "ROCM_GFX_TARGETS '${ROCM_GFX_TARGETS:-}' is not a ';'-list of distinct gfx targets"
    fi
    tag="$(torch_local_tag)"
    _torch_install_build_deps "${flavor}"
    MAX_JOBS="$(_torch_select_max_jobs)"
    _rocm_build_venv
    build_torch
    build_torchvision
    rm -rf "${APP_WHEELHOUSE_BUILD_ROOT}"
    # The driver holds the loaded pin, so the shared verifier takes the wheels' tag as an argument and reads no env pin of its own.
    bash "$(dirname "${BASH_SOURCE[0]}")/../../03-media/runtime/verify-media-artifacts.sh" torch-chain-wheels "${APP_WHEELHOUSE_DIR}" "${tag}"
}

main "$@"
