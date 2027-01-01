#!/usr/bin/env bash
# The app venv carries OrchestrANT's frontend extra (CON106) and both venv gates hold it per arch; recorded inputs only.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/06-packaging/*.py linux/scripts/06-packaging/*.sh
ASSEMBLE="${TESTS_DIR}/../03-media/runtime/assemble-torch-app.sh"
STV="${TESTS_DIR}/../06-packaging/smoke-torch-venv.sh"

_SB="$(t_rt_sandbox)"; _WORK="$(mktemp -d)"; trap 'rm -rf "${_SB}" "${_WORK}"' EXIT
_rt() { t_rt_call "${_SB}" "$1"; }

t_case "build_uv_sync_args asks uv for ml-ai, docs and frontend"
_bua="$(t_fn_src "${ASSEMBLE}" build_uv_sync_args)" || exit 1
_args="$(bash -c "uv() { :; }"$'\n'"${_bua//\/opt\/wheels/${_WORK}}"$'\n''declare -a a=() s=(); PYTORCH_EXTRA=none build_uv_sync_args a s; printf "%s\n" "${a[@]}"' 2>&1)"
for _e in ml-ai docs frontend; do
  t_assert_contains "${_args}" $'--extra\n'"${_e}" "extra ${_e}"
done

t_case "a chain torch drops the riscv64 backend extra, but an amd64 extra stays with torch held out of it"
# _sync <extra> <uname -m>
_sync() { bash -c 'uv() { :; }; _U="$2"; uname() { printf "%s\n" "${_U}"; }'$'\n'"${_bua//\/opt\/wheels/${_WORK}}"$'\n''declare -a a=() s=(torch torchvision); PYTORCH_EXTRA="$1" build_uv_sync_args a s; printf "%s\n" "${a[@]}"' _ "$1" "$2" 2>&1; }
t_assert_eq 0 "$(_sync pytorch-cpu riscv64 | grep -c -e '^pytorch-cpu$')" "riscv64's chain torch: no backend extra"
for _x in pytorch-rocm10 pytorch-cpu; do
  _args="$(_sync "${_x}" x86_64)"
  t_assert_contains "${_args}" $'--extra\n'"${_x}" "the ${_x} extra brings its other packages"
  t_assert_contains "${_args}" $'--no-install-package\ntorch\n--no-install-package\ntorchvision' "and never its own torch"
done

t_case "a rocm venv leaves the CUDA stack of the lock's own torch out, and no other venv does"
mkdir "${_WORK}/app"
printf '[[package]]\nname = "%s"\n' captum cuda-toolkit nvidia-cublas nvidia-ml-py triton tritonclient > "${_WORK}/app/uv.lock"
_hold="$(t_fn_src "${ASSEMBLE}" hold_out_cuda_stack)" || exit 1
_held() { (cd "${_WORK}/$2" && bash -c "${_hold}"$'\n''declare -a a=(); PYTORCH_EXTRA="$1" hold_out_cuda_stack a; printf "%s " "${a[@]}"' _ "$1"); }
t_assert_eq "--no-install-package cuda-toolkit --no-install-package nvidia-cublas --no-install-package triton " "$(_held pytorch-rocm10 app)"
t_assert_eq " " "$(_held pytorch-cu134 app)" "the nvidia image keeps it"
t_assert_eq " " "$(_held pytorch-rocm10 .)" "no lock, nothing to hold out"
t_assert_contains "$(t_fn_src "${ASSEMBLE}" install_project_environment)" $'build_uv_sync_args sync_args locked_skip_packages\n  hold_out_cuda_stack sync_args\n  run_uv_sync' "it runs before the sync"

t_case "PyGObject builds with a named compiler, so Meson puts no cache before it"
_gi="$(t_fn_src "${ASSEMBLE}" install_pygobject)" || exit 1
# _pygobject <status of import gi> [VAR=value...]
_pygobject() { local have="$1"; shift; env -u CC -u CXX "$@" HAVE="${have}" bash -c 'python3() { return "${HAVE}"; }; uv() { echo "CC=${CC:-} CXX=${CXX:-} uv $*"; }'$'\n'"${_gi}"$'\n''install_pygobject' 2>&1; }
t_assert_eq "CC=cc CXX=c++ uv pip install PyGObject" "$(_pygobject 1)"
t_assert_eq "CC=/opt/gcc/bin/gcc CXX=/opt/gcc/bin/g++ uv pip install PyGObject" "$(_pygobject 1 CC=/opt/gcc/bin/gcc CXX=/opt/gcc/bin/g++)" "a foreign arch keeps its own"
t_assert_eq "PyGObject already installed (system package), skipping pip install" "$(_pygobject 0)"
t_assert_contains "$(t_fn_src "${ASSEMBLE}" install_project_environment)" $'\n  install_pygobject\n' "the environment installs it"

t_case "VENV-SET's contract holds frontend on amd64 and arm64, and leaves it out on riscv64"
t_assert_eq "ml-ai docs frontend" "$(_rt '_venv_contract_extras amd64')" "amd64"
t_assert_eq "ml-ai docs frontend" "$(_rt '_venv_contract_extras arm64')" "arm64"
t_assert_eq "ml-ai docs" "$(_rt '_venv_contract_extras riscv64')" "riscv64"

# _venvset <arch> <REQ lines> <installed packages>: the verdict lines for a recorded probe.
_venvset() {
  REQS="$2" PKGS="$3" _rt "p=\"\$(printf 'ADV PYTORCH_EXTRA none\n%s\n' \"\${REQS}\"; printf 'PKG %s\n' \${PKGS})\"; _venv_set_verdicts $1 \"\${p}\""
}
_REQS=$'REQ ml-ai pandas\nREQ docs sphinx\nREQ frontend flet\nREQ frontend flet-web'

t_case "VENV-SET: a declared frontend package missing from an amd64 venv is a MISS"
_out="$(_venvset amd64 "${_REQS}" 'pandas sphinx flet')"
t_assert_contains "${_out}" "MISS frontend flet-web" "flet-web absent"
t_assert_contains "$(_venvset amd64 "${_REQS}" 'pandas sphinx flet flet-web')" "ASSERTED 4" "all present"

t_case "VENV-SET: an amd64 app with no frontend edge at all fails as NOREQ, not as a pass"
t_assert_contains "$(_venvset amd64 $'REQ ml-ai pandas\nREQ docs sphinx' 'pandas sphinx')" "NOREQ frontend" "extra renamed or truncated"

t_case "VENV-SET: riscv64, where the markers drop every frontend edge, raises no NOREQ"
_out="$(_venvset riscv64 $'REQ ml-ai pandas\nREQ docs sphinx' 'sphinx')"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e '^NOREQ' || true)" "no NOREQ on riscv64"

# _parity <arch> <dist...>: APP-PARITY's probe over fake dist-info trees for the given names.
_PROBE="${_WORK}/parity.py"
awk '/^_stv_probe_app_venv_parity\(\) \{$/ {f=1; next} f && /^PYEOF$/ {exit} f == 2 {print} f && /<<.PYEOF.$/ {f=2}' "${STV}" > "${_PROBE}"
t_case "the APP-PARITY probe was extracted"
t_assert_contains "$(cat "${_PROBE}")" 'print("APP-PARITY: PASS")' "probe body"
_parity() {
  local arch="$1" d; shift
  d="$(mktemp -d "${_WORK}/site.XXXXXX")"
  for _n in "$@"; do
    mkdir -p "${d}/${_n//-/_}-1.0.dist-info"
    printf 'Metadata-Version: 2.1\nName: %s\nVersion: 1.0\n' "${_n}" > "${d}/${_n//-/_}-1.0.dist-info/METADATA"
  done
  STV_ARCH="${arch}" PYTHONPATH="${d}" python3 -S "${_PROBE}" 2>&1; printf 'rc=%s\n' "$?"
}
_COMMON=(pandas scipy scikit-learn optuna mlflow boto3 iree-base-compiler sphinx sphinx-book-theme sphinx-design myst-parser)
_FRONT=(flet flet-desktop flet-web fastapi)

t_case "APP-PARITY: amd64 needs every frontend package"
t_assert_contains "$(_parity amd64 "${_COMMON[@]}" "${_FRONT[@]}")" "APP-PARITY: PASS" "all present"
_out="$(_parity amd64 "${_COMMON[@]}" flet flet-web fastapi)"
t_assert_contains "${_out}" "flet-desktop         MISSING" "flet-desktop absent"
t_assert_contains "${_out}" "rc=1" "and the gate fails"

t_case "APP-PARITY: riscv64 records the frontend absences, and a present one is stale"
_out="$(_parity riscv64 optuna sphinx sphinx-book-theme sphinx-design myst-parser)"
t_assert_contains "${_out}" "APP-PARITY: PASS" "documented exemptions"
t_assert_contains "${_out}" "flet-web             absent on riscv64 BY DECISION" "flet-web exempt"
t_assert_contains "$(_parity riscv64 optuna sphinx sphinx-book-theme sphinx-design myst-parser flet)" \
  "flet                 1.0 is INSTALLED but listed EXEMPT on riscv64" "stale exemption"

t_summary
