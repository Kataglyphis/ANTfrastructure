#!/usr/bin/env bash
# build-torch-rocm-wheels.sh's settings with every tool stubbed: what setup.py and CMake are given, not a compile.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
DRIVER="${1:-${TESTS_DIR}/../05-frameworks/torch/build-torch-rocm-wheels.sh}"
for _f in _torch_cmake_args _torch_run_setup_py main; do
  eval "$(t_fn_src "${DRIVER}" "${_f}")" || exit 1
done
eval "$(t_fn_src "${TESTS_DIR}/../01-core/common.sh" compiler_cache_gpu_launcher)" || exit 1
W="$(t_mktemp -d)"
info() { :; }; warn() { :; }; log() { printf 'LOG %s\n' "$*"; }; err() { printf 'ERR %s\n' "$*"; exit 1; }
torch_append_compiler_cache_args() { local -n _r="$1"; _r+=(-DCMAKE_CXX_COMPILER_LAUNCHER=sccache); }
compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { echo /usr/bin/sccache; }
_wheelhouse_build_pip_wheel() { env | grep -E '^(USE_|PYTORCH_|BUILD_TEST|BLAS|ROCM_PATH|MAX_JOBS|CMAKE_)' | LC_ALL=C sort; }

t_case "CMake gets the image's HIP clang, and sccache as its HIP launcher while ENABLE_SCCACHE_HIP is on"
_args() { local -a a=(); _torch_cmake_args a; printf '%s\n' "${a[@]}"; }
export ROCM_PATH=/opt/rocm
_out="$(ENABLE_SCCACHE_HIP=1 _args)"
t_assert_contains "${_out}" "-DCMAKE_HIP_COMPILER=/opt/rocm/lib/llvm/bin/clang++"
t_assert_contains "${_out}" "-DCMAKE_HIP_COMPILER_LAUNCHER=/usr/bin/sccache"
t_assert_contains "${_out}" "-DCMAKE_CXX_COMPILER_LAUNCHER=sccache" "the C++ pin rides along"
t_assert_eq 0 "$(ENABLE_SCCACHE_HIP=0 _args | grep -c -e HIP_COMPILER_LAUNCHER)" "off: no HIP launcher"
t_assert_eq 0 "$(compiler_cache_launcher() { echo ccache; }; ENABLE_SCCACHE_HIP=1 _args | grep -c -e HIP_COMPILER_LAUNCHER)" "ccache never wraps HIP"

t_case "setup.py builds a ROCm torch at the pins, lean, versioned +rocm<ROCM_VERSION>"
export src_dir="${W}" APP_WHEELHOUSE_BUILD_ROOT="${W}" cmake_args_string="-DX=1" MAX_JOBS=6
_env="$(PYTORCH_VERSION=2.15.0 ROCM_VERSION=10.2 ROCM_GFX_TARGETS='gfx1200;gfx1201;gfx1036' _torch_run_setup_py)"
for _kv in USE_ROCM=1 USE_CUDA=0 PYTORCH_ROCM_ARCH='gfx1200;gfx1201;gfx1036' PYTORCH_BUILD_VERSION=2.15.0+rocm10.2 PYTORCH_BUILD_NUMBER=0 \
    USE_MAGMA=0 USE_KINETO=0 USE_FLASH_ATTENTION=0 USE_MEM_EFF_ATTENTION=0 BUILD_TEST=0 USE_RCCL=1 ROCM_PATH=/opt/rocm MAX_JOBS=6 CMAKE_ARGS=-DX=1; do
  t_assert_eq 1 "$(grep -c -x -e "${_kv}" <<<"${_env}")" "${_kv}"
done
t_assert_contains "$( (PYTORCH_VERSION=2.15.0 ROCM_VERSION='' ROCM_GFX_TARGETS=gfx1201 _torch_run_setup_py) 2>&1)" "versions.env pins ROCm" "no ROCm pin, no build"

t_case "only the amd64 rocm image builds; every other one leaves the two dirs empty"
_main() { APP_WHEELHOUSE_DIR="${W}/$1/w" APP_WHEELHOUSE_FT_DIR="${W}/$1/ft" ENABLE_AMD="$2" TARGET_ARCH="$3" main; }
apt_install() { echo APT; }; _rocm_build_venv() { echo VENV; }; build_torch() { echo TORCH; }; build_torchvision() { echo VISION; }
_torch_select_max_jobs() { echo 4; }; rocm_gfx_targets_valid() { return 0; }
t_assert_eq "LOG Skipping the ROCm torch build: only the amd64 rocm image builds it" "$(_main cpu false amd64)"
t_assert_contains "$(_main arm true arm64)" "Skipping"
t_assert_ok test -d "${W}/cpu/w"
t_assert_ok test -d "${W}/arm/ft"
_rc="$(bash() { echo "VERIFY ${*:2}"; }; APP_WHEELHOUSE_BUILD_ROOT="${W}/root" ROCM_VERSION=10.2 _main rocm true amd64 | tr '\n' ' ' | sed 's/ $//'; echo " rc=${PIPESTATUS[0]}")"
t_assert_eq "APT VENV TORCH VISION VERIFY torch-rocm-wheels ${W}/rocm/w 10.2 rc=0" "${_rc}" "the build ends in the wheel gate, with the pin"
t_assert_contains "$(rocm_gfx_targets_valid() { return 1; }; ROCM_GFX_TARGETS=gfx120X-all _main bad true amd64)" "ERR ROCM_GFX_TARGETS 'gfx120X-all'"

t_case "the wheels reach /opt/wheels: final copies the stage's dir and collect-artifacts drains it"
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.media")" "COPY --link --from=torch-rocm-wheelhouse /opt/torch-rocm-wheels /opt/torch-rocm-wheels"
t_assert_contains "$(sed -n '/^wheel_source_dirs=(/,/^)/p' "${TESTS_DIR}/../03-media/runtime/collect-artifacts.sh")" "/opt/torch-rocm-wheels"
t_assert_contains "$(sed -n '/kataglyphis.step=torch-rocm-wheelhouse$/,/drain$/p' "${TESTS_DIR}/../../Dockerfile.media")" "build-torch-rocm-wheels.sh" "the stage runs the driver, which gates its own wheels (test-torch-rocm-wheel-gate.sh)"

t_summary
