#!/usr/bin/env bash
# CON263's runtime half over stand-ins: the smoke's verdicts, the wrapper's OpenBLAS choice and the alternatives helper; no real torch or OpenBLAS.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/torch-smoke-fixture.sh"
STP="${TESTS_DIR}/../06-packaging/setup-torch-venv.sh"
PLATFORM="${TESTS_DIR}/../01-core/platform.sh"

mkdir -p "${W}/openblas-openmp" "${W}/openblas-pthread"
cp "${STANDIN_SO}" "${W}/openblas-openmp/libopenblas.so.0"
cp "${STANDIN_SO}" "${W}/openblas-pthread/libopenblas.so.0"

# _site <torch version> <vision version> <libopenblas> <config line>: the stand-in venv's site-packages.
_site() {
  _torch_standin "$3" '__config__ = types.SimpleNamespace(show=lambda: "  - Build settings: '"$4"', USE_OPENMP=ON,")
backends = types.SimpleNamespace(openmp=types.SimpleNamespace(is_available=lambda: True))'
  _dists "torch=$1" "torchvision=$2"
}
_run() { _stv_run assert_openblas_torch assert_openblas_torch _stv_probe_openblas_torch; }
_CFG="BLAS_INFO=open, LAPACK_INFO=open, USE_MKL=OFF, USE_MKLDNN=ON"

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
_site 2.15.0+openblas 0.29.2+openblas "${W}/openblas-openmp/libopenblas.so.0" "BLAS_INFO=mkl, USE_MKL=ON, USE_MKLDNN=ON"
_out="$(_run)"
t_assert_contains "${_out}" "XX  torch's BLAS is OpenBLAS (BLAS_INFO=open)"
t_assert_contains "${_out}" "XX  torch links no MKL"
_site 2.15.0+openblas 0.29.2+openblas "${W}/openblas-openmp/libopenblas.so.0" "BLAS_INFO=open, USE_MKLDNN=OFF"
t_assert_contains "$(_run)" "XX  oneDNN serves the convolutions (USE_MKLDNN=ON)"
_site 2.15.0+openblas 0.29.2+cpu "${W}/openblas-openmp/libopenblas.so.0" "${_CFG}"
t_assert_contains "$(_run)" "XX  torchvision 0.29.2+cpu is the chain's +openblas build"

t_case "CON263: both smoke paths run the assert"
t_assert_eq 2 "$(grep -c -x -e '  *assert_openblas_torch' "${STV}")" "the full smoke and STV_ASSERT_ONLY"

t_case "CON263: the wrapper installs and selects the OpenMP OpenBLAS only beside a +openblas chain torch"
_rt() {
  LOCAL_WHEELS_DIR="$1" SELECT_RC="$2" bash -c "$(t_fn_src "${STP}" install_openblas_torch_runtime)"$'\n''apt-get() { echo "APT $*"; }; openblas_select_openmp() { echo SELECT; return "${SELECT_RC}"; }; install_openblas_torch_runtime; echo "rc=$?"' 2>&1
}
mkdir -p "${W}/wheels" "${W}/none"
: > "${W}/wheels/torch-2.15.0+openblas-cp315-cp315-linux_x86_64.whl"
_out="$(_rt "${W}/wheels" 0)"
t_assert_contains "${_out}" "APT install -y --no-install-recommends libopenblas0-openmp"
t_assert_contains "${_out}" "SELECT"$'\n'"rc=0"
t_assert_eq "rc=0" "$(_rt "${W}/none" 0)" "no chain torch: nothing installed, nothing selected"
t_assert_contains "$(_rt "${W}/wheels" 1)" "ERROR: the +openblas torch would load the pthread OpenBLAS"
t_assert_contains "$(t_fn_src "${STP}" setup_torch_deps)" "install_openblas_torch_runtime" "the deps step runs it"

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
