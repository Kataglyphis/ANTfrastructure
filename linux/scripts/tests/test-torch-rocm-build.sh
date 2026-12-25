#!/usr/bin/env bash
# build-torch-rocm-wheels.sh's settings for both flavors with every tool stubbed: what setup.py and CMake are given, not a compile.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
DRIVER="${1:-${TESTS_DIR}/../05-frameworks/torch/build-torch-rocm-wheels.sh}"
t_source_functions "${DRIVER}" torch_source_flavor torch_local_tag _torch_cmake_args _torch_flavor_env _torch_run_setup_py \
  _torch_assert_openblas_omp _torch_install_build_deps rocm_header_keeps_noinline build_torch main || exit 1
t_source_functions "${TESTS_DIR}/../01-core/common.sh" compiler_cache_gpu_launcher || exit 1
W="$(t_mktemp -d)"
info() { :; }; log() { printf 'LOG %s\n' "$*"; }; err() { printf 'ERR %s\n' "$*"; exit 1; }; warn() { echo "$*"; }
torch_append_compiler_cache_args() { local -n _r="$1"; _r+=(-DCMAKE_CXX_COMPILER_LAUNCHER=sccache); }
compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { echo /usr/bin/sccache; }
_wheelhouse_build_pip_wheel() { env | grep -E '^(USE_|PYTORCH_|BUILD_TEST|BLAS|ROCM_PATH|MAX_JOBS|CMAKE_|OpenBLAS_HOME|SKBUILD_)' | LC_ALL=C sort; }

t_case "CMake gets the image's HIP clang, and sccache as its HIP launcher while ENABLE_SCCACHE_HIP is on"
_args() { local -a a=(); _torch_cmake_args a; printf '%s\n' "${a[@]}"; }
export ROCM_PATH=/opt/rocm flavor=rocm
_out="$(ENABLE_SCCACHE_HIP=1 _args)"
t_assert_contains "${_out}" "-DCMAKE_HIP_COMPILER=/opt/rocm/lib/llvm/bin/clang++"
t_assert_contains "${_out}" "-DCMAKE_HIP_COMPILER_LAUNCHER=/usr/bin/sccache"
t_assert_contains "${_out}" "-DCMAKE_CXX_COMPILER_LAUNCHER=sccache" "the C++ pin rides along"
t_assert_eq 0 "$(ENABLE_SCCACHE_HIP=0 _args | grep -c -e HIP_COMPILER_LAUNCHER)" "off: no HIP launcher"
t_assert_eq 0 "$(compiler_cache_launcher() { echo ccache; }; ENABLE_SCCACHE_HIP=1 _args | grep -c -e HIP_COMPILER_LAUNCHER)" "ccache never wraps HIP"
t_assert_eq "-DCMAKE_CXX_COMPILER_LAUNCHER=sccache" "$(flavor=openblas ENABLE_SCCACHE_HIP=1 _args)" "the CPU torch: the C++ cache pin and no HIP"

t_case "setup.py builds a ROCm torch at the pins, lean, versioned +rocm<ROCM_VERSION>"
export src_dir="${W}" APP_WHEELHOUSE_BUILD_ROOT="${W}" cmake_args_string="-DX=1" MAX_JOBS=6
_env="$(PYTORCH_VERSION=2.15.0 ROCM_VERSION=10.2 ROCM_GFX_TARGETS='gfx1200;gfx1201;gfx1036' _torch_run_setup_py)"
for _kv in USE_ROCM=1 USE_CUDA=0 PYTORCH_ROCM_ARCH='gfx1200;gfx1201;gfx1036' PYTORCH_BUILD_VERSION=2.15.0+rocm10.2 PYTORCH_BUILD_NUMBER=0 \
    USE_MAGMA=0 USE_KINETO=0 USE_FLASH_ATTENTION=0 USE_MEM_EFF_ATTENTION=0 BUILD_TEST=0 USE_RCCL=1 ROCM_PATH=/opt/rocm MAX_JOBS=6 CMAKE_ARGS=-DX=1 SKBUILD_BUILD_TOOL_ARGS=-k0; do
  t_assert_eq 1 "$(grep -c -x -e "${_kv}" <<<"${_env}")" "${_kv}"
done
t_assert_contains "$( (PYTORCH_VERSION=2.15.0 ROCM_VERSION='' ROCM_GFX_TARGETS=gfx1201 _torch_run_setup_py) 2>&1)" "versions.env pins ROCm" "no ROCm pin, no build"
t_assert_eq 0 "$( (PYTORCH_VERSION=2.15.0 ROCM_VERSION='' ROCM_GFX_TARGETS=gfx1201 _torch_run_setup_py) 2>/dev/null | grep -c -e '^USE_')" "and setup.py never runs"

t_case "AMD's header no longer blanks __noinline__ for GCC, and a header without that line stops the build"
_hd="${W}/rocm/include/hip/amd_detail/host_defines.h"
mkdir -p "$(dirname "${_hd}")"
printf '%s\n' '#define __noinline__ __attribute__((noinline))' '#else' '#define __noinline__' '#define __forceinline__ inline' > "${_hd}"
_keep() { ROCM_PATH="${W}/rocm" rocm_header_keeps_noinline; }
t_assert_ok _keep
t_assert_eq '#define __noinline__ __attribute__((noinline))|#else|// __noinline__ stays an attribute name|#define __forceinline__ inline|' "$(tr '\n' '|' < "${_hd}")" "the HIP branch and the line count stay"
t_assert_fails _keep
_bt() { (torch_fetch_source() { :; }; rocm_header_keeps_noinline() { echo HEADER; return "${_rc}"; }; _rc="$2" BUILD_PYTHON=false PYTORCH_REF=v2 ROCM_VERSION=10.2 flavor="$1" build_torch 2>&1); }
t_assert_eq $'HEADER\nERR ROCm 10.2: host_defines.h no longer blanks __noinline__ on one line; drop patch row 142 if AMD fixed it' "$(_bt rocm 1)" "the build stops before hipify"
t_assert_contains "$(_bt rocm 0)" $'HEADER\nERR hipify of torch v2 failed'

t_case "CON263: the CPU torch builds on the OpenMP OpenBLAS with oneDNN, versioned +openblas, and no GPU"
_env="$(flavor=openblas PYTORCH_VERSION=2.15.0 _torch_run_setup_py)"
for _kv in USE_CUDA=0 USE_ROCM=0 USE_XPU=0 USE_MKLDNN=1 USE_OPENMP=1 BLAS=OpenBLAS PYTORCH_BUILD_VERSION=2.15.0+openblas \
    OpenBLAS_HOME=/usr/include/x86_64-linux-gnu/openblas-openmp BUILD_TEST=0 USE_GLOO=1 MAX_JOBS=6; do
  t_assert_eq 1 "$(grep -c -x -e "${_kv}" <<<"${_env}")" "${_kv}"
done
t_assert_eq 0 "$(grep -c -e '^USE_KINETO=' -e '^USE_FLASH_ATTENTION=' -e '^PYTORCH_ROCM_ARCH=' <<<"${_env}")" "upstream's CPU defaults stay, and nothing of ROCm leaks in"

t_case "CON263: the configure must have seen BLAS=OpenBLAS, an OpenBLAS on libgomp and oneDNN"
_cache() { mkdir -p "${W}/build"; printf '%s\n' "$@" > "${W}/build/CMakeCache.txt"; }
_fwd() { printf '%s\n' USE_DISTRIBUTED=1 "$@" > "${W}/build/env_forwarded.txt"; }
_cache 'BLAS:STRING=OpenBLAS' 'OPENBLAS_USES_LIBGOMP:BOOL=TRUE' 'USE_MKLDNN:STRING=1'
_fwd USE_MKLDNN=1
t_assert_ok _torch_assert_openblas_omp
_cache 'BLAS:STRING=OpenBLAS' 'OPENBLAS_USES_LIBGOMP:BOOL=FALSE' 'USE_MKLDNN:STRING=1'
t_assert_contains "$(_torch_assert_openblas_omp; echo "rc=$?")" "lacks OPENBLAS_USES_LIBGOMP:BOOL=TRUE"
_cache 'BLAS:STRING=MKL' 'OPENBLAS_USES_LIBGOMP:BOOL=TRUE' 'USE_MKLDNN:STRING=1'
t_assert_contains "$(_torch_assert_openblas_omp; echo "rc=$?")" "rc=1"

t_case "oneDNN is graded on the value torch built with, not the cache's forwarded string (mutation)"
_cache 'BLAS:STRING=OpenBLAS' 'OPENBLAS_USES_LIBGOMP:BOOL=TRUE' 'USE_MKLDNN:STRING=1'
_fwd USE_MKLDNN=OFF
t_assert_contains "$(_torch_assert_openblas_omp; echo "rc=$?")" "does not show oneDNN on"$'\n'"rc=1" "a dropped dependent option stays 1 in the cache"
_fwd USE_MKLDNN=ON
t_assert_ok _torch_assert_openblas_omp
rm -f "${W}/build/env_forwarded.txt"
t_assert_contains "$(_torch_assert_openblas_omp; echo "rc=$?")" "rc=1" "no record of the build is no proof"

t_case "CON263: the flavor follows the image: rocm, CPU on amd64 without a GPU stack, nothing elsewhere"
_fl() { TARGET_ARCH="$1" ENABLE_AMD="$2" ENABLE_NVIDIA="$3" torch_source_flavor; }
t_assert_eq rocm "$(_fl amd64 true false)"
t_assert_eq openblas "$(_fl amd64 false false)"
t_assert_eq "" "$(_fl amd64 false true)" "the nvidia image keeps download.pytorch.org's CUDA torch"
t_assert_eq "" "$(_fl arm64 false false)"
t_assert_eq "" "$(_fl riscv64 false false)" "riscv64's torch is build-app-wheelhouse.sh's"

t_case "the amd64 rocm and CPU images build; every other one leaves the two dirs empty"
_main() { APP_WHEELHOUSE_DIR="${W}/$1/w" APP_WHEELHOUSE_FT_DIR="${W}/$1/ft" ENABLE_AMD="$2" TARGET_ARCH="$3" ENABLE_NVIDIA="${4:-false}" ROCM_VERSION=10.2 main; }
apt_install() { echo "APT $*"; }; openblas_select_openmp() { echo OMP; }
_rocm_build_venv() { echo VENV; }; build_torch() { echo TORCH; }; build_torchvision() { echo VISION; }
_torch_select_max_jobs() { echo 4; }; rocm_gfx_targets_valid() { return 0; }
bash() { echo "VERIFY $*"; }
t_assert_eq "LOG Skipping the chain torch build: only the amd64 rocm and CPU images build it" "$(_main nv false amd64 true)"
t_assert_contains "$(_main arm true arm64)" "Skipping"
t_assert_ok test -d "${W}/nv/w"
t_assert_ok test -d "${W}/arm/ft"
_rc="$(bash() { echo "VERIFY ${*:2}"; }; APP_WHEELHOUSE_BUILD_ROOT="${W}/root" _main rocm true amd64 | tr '\n' ' ' | sed 's/ $//'; echo " rc=${PIPESTATUS[0]}")"
t_assert_eq "APT libopenblas-dev liblapack-dev libjpeg-dev libpng-dev VENV TORCH VISION VERIFY torch-chain-wheels ${W}/rocm/w rocm10.2 rc=0" "${_rc}" "the build ends in the wheel gate, with the tag"
_out="$(APP_WHEELHOUSE_BUILD_ROOT="${W}/root" _main rocm true amd64)"
t_assert_contains "${_out}" "APT libopenblas-dev liblapack-dev libjpeg-dev libpng-dev"
t_assert_contains "${_out}" "torch-chain-wheels ${W}/rocm/w rocm10.2" "the gate checks the +rocm<ROCM_VERSION> tag"
t_assert_eq 0 "$(grep -c -x OMP <<<"${_out}")" "the rocm image keeps its BLAS"
_out="$(APP_WHEELHOUSE_BUILD_ROOT="${W}/root" _main cpu false amd64)"
t_assert_contains "${_out}" "APT libopenblas-openmp-dev liblapack-dev libjpeg-dev libpng-dev"
t_assert_eq 1 "$(grep -c -x OMP <<<"${_out}")" "the CPU build selects the OpenMP OpenBLAS"
t_assert_contains "${_out}" "TORCH"$'\n'"VISION"
t_assert_contains "${_out}" "torch-chain-wheels ${W}/cpu/w openblas" "the gate checks the +openblas tag"
t_assert_contains "$(openblas_select_openmp() { return 1; }; APP_WHEELHOUSE_BUILD_ROOT="${W}/root" _main cpu2 false amd64)" "ERR the build image cannot select the OpenMP OpenBLAS"
t_assert_contains "$(rocm_gfx_targets_valid() { return 1; }; ROCM_GFX_TARGETS=gfx120X-all _main bad true amd64)" "ERR ROCM_GFX_TARGETS 'gfx120X-all'"
unset -f bash

t_case "the wheels reach /opt/wheels: final copies the stage's dir and collect-artifacts drains it"
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.media")" "COPY --link --from=torch-rocm-wheelhouse /opt/torch-rocm-wheels /opt/torch-rocm-wheels"
t_assert_contains "$(sed -n '/^wheel_source_dirs=(/,/^)/p' "${TESTS_DIR}/../03-media/runtime/collect-artifacts.sh")" "/opt/torch-rocm-wheels"
t_assert_contains "$(sed -n '/kataglyphis.step=torch-rocm-wheelhouse$/,/drain$/p' "${TESTS_DIR}/../../Dockerfile.media")" "build-torch-rocm-wheels.sh" "the stage runs the driver, which gates its own wheels (test-torch-rocm-wheel-gate.sh)"

t_summary
