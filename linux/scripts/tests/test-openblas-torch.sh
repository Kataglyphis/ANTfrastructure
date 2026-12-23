#!/usr/bin/env bash
# CON263's runtime half over stand-ins: the smoke's verdicts, the wrapper's OpenBLAS choice and the alternatives helper; no real torch or OpenBLAS.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/torch-smoke-fixture.sh"
STP="${TESTS_DIR}/../06-packaging/setup-torch-venv.sh"
PLATFORM="${TESTS_DIR}/../01-core/platform.sh"
MEDIA_DEPS="${TESTS_DIR}/../03-media/runtime/install-deps.sh"
FINALIZE="${TESTS_DIR}/../03-media/runtime/finalize-media.sh"

mkdir -p "${W}/openblas-openmp" "${W}/openblas-pthread"
cp "${STANDIN_SO}" "${W}/openblas-openmp/libopenblas.so.0"
cp "${STANDIN_SO}" "${W}/openblas-pthread/libopenblas.so.0"

# _site <torch version> <vision version> <libopenblas> <config line> [conv op] [MKL]: the stand-in venv's site-packages; a single image never reaches oneDNN.
_site() {
  _torch_standin "$3" 'import contextlib
__config__ = types.SimpleNamespace(show=lambda: "  - Build settings: '"$4"', USE_OPENMP=ON,")
backends = types.SimpleNamespace(openmp=types.SimpleNamespace(is_available=lambda: True), mkl=types.SimpleNamespace(is_available=lambda: '"${6:-False}"'))
inference_mode, zeros, ops = contextlib.nullcontext, lambda *shape: shape, set()
def conv2d(image, kernel):
    ops.add("'"${5:-aten::mkldnn_convolution}"'" if image[0] > 1 else "aten::_slow_conv2d_forward")
nn = types.SimpleNamespace(functional=types.SimpleNamespace(conv2d=conv2d))
@contextlib.contextmanager
def _profile(activities):
    yield types.SimpleNamespace(key_averages=lambda: [types.SimpleNamespace(key=op) for op in ops])
profiler = types.SimpleNamespace(profile=_profile, ProfilerActivity=types.SimpleNamespace(CPU="cpu"))'
  _dists "torch=$1" "torchvision=$2"
}
_run() { _stv_run assert_openblas_torch assert_openblas_torch _stv_probe_openblas_torch; }
# As the chain torch prints it: a forwarded USE_ keeps the spelling the build exported.
_CFG="BLAS_INFO=open, LAPACK_INFO=open, USE_MKLDNN=1"

t_case "CON263: the chain's +openblas torch on the OpenMP OpenBLAS with oneDNN passes"
_site 2.15.0+openblas 0.29.2+openblas "${W}/openblas-openmp/libopenblas.so.0" "${_CFG}"
_out="$(_run)"
t_assert_contains "${_out}" "PASS openblas torch" "${_out}"
t_assert_eq "" "$(grep -e '^  XX' <<<"${_out}")"

t_case "CON263: an index or ROCm torch skips, naming its version"
_site 2.15.0+cpu 0.29.2+cpu "${W}/openblas-openmp/libopenblas.so.0" "BLAS_INFO=mkl, USE_MKL=ON, USE_MKLDNN=ON"
t_assert_contains "$(_run)" "SKIP openblas torch: torch 2.15.0+cpu is no chain +openblas build"
_site 2.15.0+rocm10.2 0.29.2+rocm10.2 "${W}/openblas-openmp/libopenblas.so.0" "${_CFG}"
t_assert_contains "$(_run)" "torch 2.15.0+rocm10.2 is no chain"

t_case "CON263: the pthread OpenBLAS, MKL, no oneDNN or a foreign torchvision each fail by name"
_site 2.15.0+openblas 0.29.2+openblas "${W}/openblas-pthread/libopenblas.so.0" "${_CFG}"
_out="$(_run)"
t_assert_contains "${_out}" "FAIL openblas torch"
t_assert_contains "${_out}" "XX  the OpenBLAS torch maps is the OpenMP build: ['${W}/openblas-pthread/libopenblas.so.0']"
_site 2.15.0+openblas 0.29.2+openblas "${W}/openblas-openmp/libopenblas.so.0" "BLAS_INFO=mkl, USE_MKL=ON, USE_MKLDNN=1" aten::mkldnn_convolution True
_out="$(_run)"
t_assert_contains "${_out}" "XX  torch's BLAS is OpenBLAS (BLAS_INFO=open)"
t_assert_contains "${_out}" "XX  torch links no MKL"
_site 2.15.0+openblas 0.29.2+openblas "${W}/openblas-openmp/libopenblas.so.0" "${_CFG}" aten::_slow_conv2d_forward
t_assert_contains "$(_run)" "XX  oneDNN serves the convolutions (aten::mkldnn_convolution ran)" "a config that names oneDNN proves no convolution"
_site 2.15.0+openblas 0.29.2+cpu "${W}/openblas-openmp/libopenblas.so.0" "${_CFG}"
t_assert_contains "$(_run)" "XX  torchvision 0.29.2+cpu is the chain's +openblas build"

t_case "CON263: both smoke paths run the assert"
t_assert_eq 2 "$(grep -c -x -e '  *assert_openblas_torch' "${STV}")" "the full smoke and STV_ASSERT_ONLY"

t_case "CON263: the shared helper installs and selects the OpenMP OpenBLAS only beside a +openblas chain torch"
_rt() {
  SELECT_RC="$1" bash -c "$(t_fn_src "${PLATFORM}" openblas_torch_runtime_install)"$'\n''apt-get() { echo "APT $*"; }; openblas_select_openmp() { echo SELECT; return "${SELECT_RC}"; }; openblas_torch_runtime_install "$@"; echo "rc=$?"' _ "${@:2}" 2>&1
}
mkdir -p "${W}/wheels" "${W}/ft" "${W}/none" "${W}/rocm"
: > "${W}/wheels/torch-2.15.0+openblas-cp315-cp315-linux_x86_64.whl"
: > "${W}/ft/torch-2.15.0+openblas-cp315-cp315t-linux_x86_64.whl"
: > "${W}/rocm/torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl"
_out="$(_rt 0 "${W}/wheels")"
t_assert_contains "${_out}" "APT install -y --no-install-recommends libopenblas0-openmp"
t_assert_contains "${_out}" "SELECT"$'\n'"rc=0"
t_assert_contains "$(_rt 0 "${W}/none" "${W}/ft")" "SELECT"$'\n'"rc=0" "a free-threaded twin alone needs it too"
t_assert_eq "rc=0" "$(_rt 0 "${W}/none" "${W}/rocm")" "ROCm or no chain torch: nothing installed, nothing selected"
t_assert_eq "rc=0" "$(_rt 0)" "no directory named: nothing installed"
_out="$(SELECT_RC=0 bash -c "$(t_fn_src "${PLATFORM}" openblas_torch_runtime_install)"$'\n''apt-get() { echo "APT $*"; return 100; }; openblas_select_openmp() { echo SELECT; }; openblas_torch_runtime_install "$1"; echo "rc=$?"' _ "${W}/wheels" 2>&1)"
t_assert_contains "${_out}" "rc=1" "a failed apt install fails the helper"
t_assert_eq "" "$(grep -x -e SELECT <<<"${_out}")" "nothing is selected after a failed install"
_out="$(_rt 1 "${W}/wheels")"
t_assert_contains "${_out}" "ERROR: the +openblas torch would load the pthread OpenBLAS"
t_assert_contains "${_out}" "rc=1"

t_case "CON263: the wrapper's deps step and media final both call the one helper"
t_assert_contains "$(t_fn_src "${STP}" setup_torch_deps)" "openblas_torch_runtime_install \"\${LOCAL_WHEELS_DIR:-/opt/wheels}\" || exit 1"
t_assert_eq "" "$(grep -e 'libopenblas0-openmp' "${STP}" "${MEDIA_DEPS}")" "no second copy of the install"

t_case "media final installs the OpenMP OpenBLAS for both wheel stores before the free-threaded proof"
_deps="$(cat "${MEDIA_DEPS}")"
t_assert_contains "${_deps}" "openblas_torch_runtime_install /opt/wheels /opt/wheels-free-threaded"
_fin="$(cat "${FINALIZE}")"
_d="${_fin%%install-deps.sh*}"; _v="${_fin%%verify-wheels.sh --free-threaded*}"
t_assert_eq 1 "$(( ${#_d} < ${#_v} ))" "install-deps.sh runs before the free-threaded verify"
_mh() {
  OB_RC="$1" bash -c 'openblas_torch_runtime_install() { echo "HELPER $*"; return "${OB_RC}"; }
'"$(sed -n '/openblas_torch_runtime_install \/opt\/wheels/,/exit 1; }/p' "${MEDIA_DEPS}")"'
echo "after"' 2>&1
}
_out="$(_mh 0)"
t_assert_contains "${_out}" "HELPER /opt/wheels /opt/wheels-free-threaded"$'\n'"after"
_out="$(_mh 1)"
t_assert_contains "${_out}" "FATAL: the OpenMP OpenBLAS the chain's +openblas torch loads is not installed"
t_assert_eq "" "$(grep -x -e after <<<"${_out}")" "a failed install stops media final"

t_case "CON263: openblas_select_openmp sets the alternative and fails when the link stays on another build"
_sel() {
  RESOLVED="$1" bash -c "$(t_fn_src "${PLATFORM}" openblas_select_openmp)"$'\n''dpkg-architecture() { echo fake-linux-gnu; }; update-alternatives() { echo "ALT $*"; }
readlink() { case "$2" in */openblas-openmp/*) echo /omp/libopenblas.so.0 ;; *) echo "${RESOLVED}" ;; esac; }
openblas_select_openmp; echo "rc=$?"' 2>&1
}
t_assert_eq "rc=0" "$(_sel /omp/libopenblas.so.0)" "already the OpenMP build"
_out="$(_sel /pthread/libopenblas.so.0)"
t_assert_contains "${_out}" "ERROR: /usr/lib/fake-linux-gnu/libopenblas.so.0 does not resolve to the OpenMP OpenBLAS"
t_assert_contains "${_out}" "rc=1"

t_summary
