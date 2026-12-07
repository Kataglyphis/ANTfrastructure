#!/usr/bin/env bash
# verify-media-artifacts.sh torch-chain-wheels over hand-made rocm and openblas wheels: names, requirements and bundled libraries, not an import or a GPU.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
VERIFIER="${1:-${TESTS_DIR}/../03-media/runtime/verify-media-artifacts.sh}"
W="$(t_mktemp -d)"

# <dir> <file name> [Requires-Dist]... [+lib/<member>]: a wheel with a METADATA and, for each +lib, that member.
_wheel() {
  python3 -I - "$@" <<'PY'
import sys
import zipfile

dist_dir, name, *rest = sys.argv[1:]
dist, version = name.split("-")[:2]
meta = f"Metadata-Version: 2.1\nName: {dist}\nVersion: {version}\n" + "".join(f"Requires-Dist: {r}\n" for r in rest if not r.startswith("+"))
with zipfile.ZipFile(f"{dist_dir}/{name}", "w") as z:
    z.writestr(f"{dist}-{version}.dist-info/METADATA", meta)
    z.writestr(f"{dist}/__init__.py", "")
    for member in (r[1:] for r in rest if r.startswith("+")):
        z.writestr(f"{dist}/{member}", "")
PY
}
_tree() {
  local d
  d="$(mktemp -d -p "${W}")"
  _wheel "${d}" torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl "filelock" "sympy>=1.13.3" "+lib/libtorch_hip.so" "+lib/libc10_hip.so"
  _wheel "${d}" torchvision-0.29.2+rocm10.2-cp315-cp315-linux_x86_64.whl "numpy" "torch==2.15.0+rocm10.2"
  printf '%s\n' "${d}"
}
_verify() { env -u ROCM_VERSION bash "${VERIFIER}" torch-chain-wheels "$1" "${TAG:-rocm10.2}" 2>&1; }

t_case "the chain's two +rocm wheels, with torch's own HIP libraries, pass"
_d="$(_tree)"
_out="$(_verify "${_d}")"; _rc=$?
t_assert_eq 0 "${_rc}" "${_out}"
t_assert_contains "${_out}" "torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl: no ROCm and no MKL of its own"

t_case "CON263: the CPU image's two +openblas wheels pass, and MKL fails by name"
_cpu() {
  local d; d="$(mktemp -d -p "${W}")"
  _wheel "${d}" torch-2.15.0+openblas-cp315-cp315-linux_x86_64.whl "filelock" "$@"
  _wheel "${d}" torchvision-0.29.2+openblas-cp315-cp315-linux_x86_64.whl "numpy" "torch==2.15.0+openblas"
  printf '%s\n' "${d}"
}
_out="$(TAG=openblas _verify "$(_cpu)")"; _rc=$?
t_assert_eq 0 "${_rc}" "${_out}"
t_assert_contains "${_out}" "torch-2.15.0+openblas-cp315-cp315-linux_x86_64.whl: no ROCm and no MKL of its own"
t_assert_contains "$(TAG=openblas _verify "$(_tree)")" "want one torch-<v>+openblas-*.whl" "a ROCm torch is not the CPU image's"
t_assert_contains "$(TAG=openblas _verify "$(_cpu "mkl==2024.2")")" "requires mkl==2024.2: MKL, which ignores AVX-512 on AMD"
t_assert_contains "$(TAG=openblas _verify "$(_cpu "intel-openmp==2024.2")")" "requires intel-openmp==2024.2"
_out="$(TAG=openblas _verify "$(_cpu "+lib/libmkl_core.so.2")")"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "bundles MKL, which ignores AVX-512 on AMD"

t_case "each way back to a second ROCm fails by name"
_d="$(_tree)"; rm "${_d}"/torchvision-*
t_assert_contains "$(_verify "${_d}"; echo "rc=$?")" "want one torchvision-<v>+rocm10.2-*.whl" "no torchvision"
_d="$(_tree)"; _wheel "${_d}" torch-2.15.0+rocm7.14-cp315-cp315-linux_x86_64.whl
t_assert_contains "$(_verify "${_d}")" "found ['torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl', 'torch-2.15.0+rocm7.14-" "a second torch"
_d="$(mktemp -d -p "${W}")"; _wheel "${_d}" torch-2.15.0+rocm7.14-cp315-cp315-linux_x86_64.whl; _wheel "${_d}" torchvision-0.29.2+rocm10.2-py3-none-linux_x86_64.whl
t_assert_contains "$(_verify "${_d}")" "want one torch-<v>+rocm10.2-*.whl" "download.pytorch.org's ROCm line"
_d="$(_tree)"; rm "${_d}"/torch-*; _wheel "${_d}" torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl "rocm[libraries]==10.2.0"
t_assert_contains "$(_verify "${_d}")" "requires rocm[libraries]==10.2.0: a second ROCm at install time"
_d="$(_tree)"; rm "${_d}"/torch-*; _wheel "${_d}" torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl "pytorch-triton-rocm==3.6.0"
t_assert_contains "$(_verify "${_d}")" "requires pytorch-triton-rocm==3.6.0"
_d="$(_tree)"; rm "${_d}"/torch-*; _wheel "${_d}" torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl "+lib/libamdhip64.so.7" "+lib/libMIOpen.so.1"
_out="$(_verify "${_d}")"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "bundles torch/lib/libMIOpen.so.1, torch/lib/libamdhip64.so.7: the image's ROCm must serve them"

t_case "repair-wheels.sh ships a +rocm wheel as built: auditwheel would graft a second ROCm into it"
_LOOP="$(awk '/^for wheel in "\$\{WHEELS_DIR\}"\/\*\.whl; do$/ {p = 1} p {print} p && /^done$/ {exit}' "${TESTS_DIR}/../03-media/runtime/repair-wheels.sh")"
t_assert_contains "${_LOOP}" 'auditwheel repair' "the loop was found"
_r="$(mktemp -d -p "${W}")"; mkdir -p "${_r}/repaired"
: > "${_r}/torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl"; : > "${_r}/av-19.0.2-cp315-cp315-linux_x86_64.whl"
: > "${_r}/torch-2.15.0+openblas-cp314-cp314-linux_x86_64.whl"
_calls="$(WHEELS_DIR="${_r}" REPAIRED_WHEELS_DIR="${_r}/repaired" _aw_err="${_r}/err" \
  bash -c 'auditwheel() { echo "auditwheel $*"; }; _aw_retag_skipped=()'$'\n'"${_LOOP}")"
t_assert_eq 0 "$(grep -c -e '+rocm' -e '+openblas' <<<"${_calls}")" "no auditwheel call names a chain torch: ${_calls}"
t_assert_contains "${_calls}" "auditwheel repair ${_r}/av-19.0.2" "every other wheel is still repaired"
t_assert_ok test -f "${_r}/repaired/torch-2.15.0+rocm10.2-cp315-cp315-linux_x86_64.whl"
t_assert_ok test -f "${_r}/repaired/torch-2.15.0+openblas-cp314-cp314-linux_x86_64.whl"

t_case "the verifier takes the wheels' tag from its caller, never from a default"
_d="$(_tree)"
_out="$(env -u ROCM_VERSION bash "${VERIFIER}" torch-chain-wheels "${_d}" 2>&1; echo "rc=$?")"
t_assert_contains "${_out}" "usage: torch-chain-wheels <prefix> <local tag>"
t_assert_contains "${_out}" "rc=1"
_drv="$(t_fn_src "${TESTS_DIR}/../05-frameworks/torch/build-torch-rocm-wheels.sh" main)"
t_assert_contains "${_drv}" 'verify-media-artifacts.sh" torch-chain-wheels "${APP_WHEELHOUSE_DIR}" "${tag}"' "the driver verifies what it built, with its loaded tag"

t_summary
