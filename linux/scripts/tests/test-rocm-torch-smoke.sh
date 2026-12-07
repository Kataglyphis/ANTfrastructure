#!/usr/bin/env bash
# assert_rocm_torch over a stand-in torch and ROCm tree: the verdicts, not a real HIP load, GPU or image.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
STV="${TESTS_DIR}/../06-packaging/smoke-torch-venv.sh"
W="$(t_mktemp -d)"
ELF="$(python3 -c 'import ctypes.util, sys; print(ctypes.util.find_library("z") or "")')"
case "${ELF}" in /*) ;; *) ELF="$(ldconfig -p 2>/dev/null | sed -n 's/.*libz\.so\.1 .*=> //p' | head -1)" ;; esac
[ -f "${ELF}" ] || { echo "SKIP: no libz to stand in for libamdhip64"; exit 0; }

mkdir -p "${W}/rocm/bin" "${W}/rocm/lib" "${W}/venv/bin" "${W}/core" "${W}/other"
printf '#!/usr/bin/env bash\necho 7.17.26434-0a1b2c3\n' > "${W}/rocm/bin/hipconfig"
cp "${ELF}" "${W}/rocm/lib/libamdhip64.so.7"
cp "${ELF}" "${W}/other/libamdhip64.so.7"
printf 'ROCM_VERSION=10.2\nROCM_GFX_TARGETS="gfx1200;gfx1201;gfx1036"\n' > "${W}/core/versions.env"
printf '#!/usr/bin/env bash\nexec python3 -I -c "import sys; sys.path.insert(0, sys.argv.pop(1)); exec(compile(sys.stdin.read(), \\"-\\", \\"exec\\"))" %q "$@"\n' "${W}/site" > "${W}/venv/bin/python"
chmod +x "${W}/rocm/bin/hipconfig" "${W}/venv/bin/python"

# _site <torch version> <vision version> <arch flags> <hip lib> [extra dist]: the stand-in venv's site-packages.
_site() {
  rm -rf "${W}/site"; mkdir -p "${W}/site/torch"
  cat > "${W}/site/torch/__init__.py" <<PY
import ctypes, types
ctypes.CDLL("$4")
version = types.SimpleNamespace(hip="7.17.26434", rocm="10.2.0")
_C = types.SimpleNamespace(_cuda_getArchFlags=lambda: "$3")
PY
  local dist ver
  for dist in "torch=$1" "torchvision=$2" ${5:+"$5"}; do
    ver="${dist#*=}"; dist="${dist%%=*}"
    mkdir -p "${W}/site/${dist}-${ver}.dist-info"
    printf 'Metadata-Version: 2.1\nName: %s\nVersion: %s\n' "${dist}" "${ver}" > "${W}/site/${dist}-${ver}.dist-info/METADATA"
  done
}
_run() {
  bash -c 'source "$1"; '"$(t_fn_src "${STV}" _stv_vpin)"$'\n'"$(t_fn_src "${STV}" assert_rocm_torch)"$'\n'"$(t_fn_src "${STV}" _stv_verdict)"$'\n'"$(t_fn_src "${STV}" _stv_probe_rocm_torch)"$'\n''pass() { echo "PASS $*"; }; fail() { echo "FAIL $*"; }; assert_rocm_torch' \
    _ "${TESTS_DIR}/test-harness.sh" 2>&1
}
export PY="${W}/venv/bin/python" VENV="${W}/venv" VERSIONS_ENV="${W}/core/versions.env" STV_ROCM_ROOT="${W}/rocm" STV_SCAN_ROOTS="${W}/venv"
export PYTORCH_EXTRA=pytorch-rocm10 _SCRIPT_DIR="${W}"
_GOOD=(2.15.0+rocm10.2 0.29.2+rocm10.2 "gfx1036 gfx1200 gfx1201" "${W}/rocm/lib/libamdhip64.so.7")

t_case "the chain's +rocm torch over the image's one ROCm passes"
_site "${_GOOD[@]}"
_out="$(_run)"
t_assert_contains "${_out}" "PASS rocm torch" "${_out}"
t_assert_eq "" "$(grep -e '^  XX' <<<"${_out}")"

t_case "a CPU or CUDA image skips, naming its extra"
t_assert_contains "$(PYTORCH_EXTRA=pytorch-cpu _run)" "SKIP rocm torch: PYTORCH_EXTRA=pytorch-cpu"

t_case "each foreign piece fails by name"
_site "${_GOOD[@]:0:3}" "${W}/other/libamdhip64.so.7"
t_assert_contains "$(_run)" "XX  every ROCm library torch maps is under" "a HIP runtime loaded from outside the image's ROCm"
_site 2.15.0+rocm7.14 "${_GOOD[@]:1}"
t_assert_contains "$(_run)" "XX  torch 2.15.0+rocm7.14 is the chain's +rocm10.2 build" "download.pytorch.org's rocm7.14 torch"
_site "${_GOOD[0]}" 0.29.2+cpu "${_GOOD[@]:2}"
t_assert_contains "$(_run)" "XX  torchvision 0.29.2+cpu is the chain's +rocm10.2 build"
_site "${_GOOD[@]:0:2}" "gfx1200 gfx1201" "${_GOOD[3]}"
t_assert_contains "$(_run)" "XX  torch's kernels cover ROCM_GFX_TARGETS" "an RDNA4-only build leaves the RDNA2 iGPU without kernels"
_site "${_GOOD[@]}" rocm-sdk-core=10.2.0
t_assert_contains "$(_run)" "XX  no AMD runtime distribution in the venv: ['rocm-sdk-core']"
_site "${_GOOD[@]}" triton-rocm=3.5.0
t_assert_contains "$(_run)" "triton-rocm" "pytorch-rocm's triton brings its own ROCm"
_site "${_GOOD[@]}"
mkdir -p "${W}/venv/lib/site/_rocm_sdk_core/lib"; cp "${ELF}" "${W}/venv/lib/site/_rocm_sdk_core/lib/libamdhip64.so.7"
t_assert_contains "$(_run)" "XX  no ROCm core library outside" "a second HIP on disk, even unloaded"
rm -rf "${W}/venv/lib"
printf '#!/usr/bin/env bash\necho 7.14.60850-x\n' > "${W}/rocm/bin/hipconfig"
_out="$(_run)"
t_assert_contains "${_out}" "XX  torch.version.hip 7.17.26434 is the image's HIP (7.14.60850-x)"
t_assert_contains "${_out}" "FAIL rocm torch"

t_case "no versions.env pins: no verdict over nothing"
printf 'ROCM_VERSION=\n' > "${W}/core/versions.env"
t_assert_contains "$(_run)" "FAIL rocm torch"

t_summary
