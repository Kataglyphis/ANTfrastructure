#!/usr/bin/env bash
# Characterisation of reconcile_local_wheels' uv calls; LOCAL_WHEELS_DIR stands in for the root-owned /opt/wheels.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_export_pins PY_SETUPTOOLS_VERSION PY_PROTOBUF_VERSION
SUBJECT="${TESTS_DIR}/../03-media/runtime/assemble-torch-app.sh"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT

# Extracted: sourcing the top-level assemble-torch-app.sh would run the whole assembly.
_lib="${_work}/lib.sh"
for _fn in wheel_family _ort_purge_names _purge_shadowing_pypi_builds _wheel_families_present \
          _partition_wheels_by_install_group _install_wheel_groups \
          _backfill_torch_runtime_deps reconcile_local_wheels; do
  awk -v f="${_fn}" '$0 ~ "^"f"\\(\\) \\{" {p=1} p {print} p && /^\}/ {exit}' "${SUBJECT}" >> "${_lib}"
done

# _uv_calls_env <uname -m> <importable modules> <wheel>...: every uv call, one per line.
_uv_calls_env() {
  local arch="$1" importable="$2"; shift 2
  local d="${_work}/wheels2"; rm -rf "${d}"; mkdir -p "${d}"
  local w; for w in "$@"; do : > "${d}/${w}"; done
  local venv="${_work}/venv"; rm -rf "${venv}"; mkdir -p "${venv}/bin"
  # A python3 that succeeds only for the named modules, so the backfill list is ours.
  { printf '#!/usr/bin/env bash\n'
    printf 'for m in %s; do [ "$2" = "import ${m}" ] && exit 0; done\n' "${importable}"
    printf 'exit 1\n'; } > "${venv}/bin/python3"
  chmod +x "${venv}/bin/python3"
  LOCAL_WHEELS_DIR="${d}" VIRTUAL_ENV="${venv}" _T_ARCH="${arch}" bash -c '
    set -eu
    log() { :; }; warn() { :; }; echo() { :; }
    uname() { printf "%s\n" "${_T_ARCH}"; }
    uv() { printf "uv %s\n" "$*"; }
    run_ort_census() { printf "%s\n" "${_T_CENSUS_OUT-}"; return "${_T_CENSUS_RC:-0}"; }
    uv_uninstall_pip_opencv() { printf "uninstall-pip-opencv\n"; }
    staged_opencv_python_available() { return 1; }
    source "'"${_lib}"'"
    reconcile_local_wheels
  ' 2>/dev/null
}

# The original harness is this one with the defaults the first four cases used.
_uv_calls() { _uv_calls_env x86_64 "" "$@"; }

# _torch_calls <importable modules>: the uv calls for one torch wheel, with the named modules importable.
_torch_calls() { _uv_calls_env x86_64 "$1" "torch-2.13.0-cp314-cp314-linux_x86_64.whl"; }

t_case "no local wheels means uv sync's result is kept untouched"
# Weak by construction: it cannot tell an early return from nothing to do.
t_assert_eq "" "$(_uv_calls)" "an empty wheel dir must produce no uv call at all"

t_case "ordinary wheels are force-reinstalled with --no-deps"
_out="$(_uv_calls "numpy-2.5.2-cp314-cp314-linux_x86_64.whl")"
t_assert_contains "${_out}" "--no-deps --force-reinstall" \
  "--no-deps is what stops uv re-resolving the lock (numpy/protobuf MAJOR float)"

t_case "the ORT runtime deps ride along with a local ORT wheel"
_out="$(_uv_calls "onnxruntime-1.29.0-cp314-cp314-linux_x86_64.whl")"
t_assert_ok test -n "${PY_PROTOBUF_VERSION}"
t_assert_contains "${_out}" "uv pip install protobuf==${PY_PROTOBUF_VERSION} flatbuffers" "the wheel declares protobuf, --no-deps skips it, and the pin keeps it on the app lock"
t_assert_contains "${_out}" "flatbuffers" "same for the second dangling edge"

t_case "setup-torch-venv hands assemble-torch-app.sh the tool-pins.env protobuf pin, or stops"
t_source_functions "${TESTS_DIR}/../06-packaging/setup-torch-venv.sh" apply_torch_app_env_defaults _stv_pin
mkdir -p "${_work}/core"
printf 'PY_PROTOBUF_VERSION=9.8.7\n' > "${_work}/core/tool-pins.env"
# The child shell reads it, so the pin must be exported, not merely set.
t_assert_eq "9.8.7" "$(unset PY_PROTOBUF_VERSION; STV_CORE_DIR="${_work}/core" apply_torch_app_env_defaults; bash -c 'printf "%s" "${PY_PROTOBUF_VERSION-unset}"')"
: > "${_work}/core/tool-pins.env"
_rc=0; (STV_CORE_DIR="${_work}/core" apply_torch_app_env_defaults) 2>/dev/null || _rc=$?
t_assert_eq 1 "${_rc}" "a package image without the pin must stop the venv, not install an unpinned protobuf"

t_case "IREE and TVM are partitioned out, not force-reinstalled with the rest"
_out="$(_uv_calls "iree_base_runtime-3.11.0-cp312-abi3-linux_riscv64.whl" "tvm-0.26.0-cp314-cp314-linux_x86_64.whl")"
t_assert_contains "${_out}" "tvm" "TVM is optional and installed on its own"
t_assert_contains "${_out}" "iree" "IREE likewise"


t_case "a torch wheel backfills exactly the deps that do NOT import"
_out="$(_torch_calls "sympy mpmath networkx jinja2 markupsafe filelock")"
# Match the uv call, not the unstubbed printf notice, which survives the install being deleted.
_bf="$(printf '%s\n' "${_out}" | grep -e '^uv pip install --no-deps ' | grep -v -e '\.whl')"
t_assert_contains "${_bf}" "fsspec" "fsspec does not import, so it must be backfilled"
t_assert_contains "${_bf}" "typing-extensions" "the PACKAGE name is installed, not the module name"
t_assert_contains "${_bf}" "setuptools==" "a missing torch runtime dependency must be backfilled at its pin"

t_case "nothing is backfilled when every torch dep already imports"
_out="$(_torch_calls "sympy mpmath networkx jinja2 markupsafe filelock fsspec typing_extensions setuptools")"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e '^uv pip install --no-deps ' | grep -v -e '\.whl' | grep -v -e 'ml_dtypes')"

t_case "setuptools is backfilled when the torch venv cannot import it (c8192781)"
_out="$(_torch_calls "sympy mpmath networkx jinja2 markupsafe filelock fsspec typing_extensions")"
t_assert_contains "${_out}" "uv pip install --no-deps setuptools==${PY_SETUPTOOLS_VERSION}" "torch declares setuptools unconditionally; riscv64's sync never installed it"

t_case "a non-torch wheel set never enters the backfill at all"
_out="$(_uv_calls_env x86_64 "" "numpy-2.5.2-cp314-cp314-linux_x86_64.whl")"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e '^uv pip install --no-deps ' | grep -v -e '\.whl' | grep -v -e 'ml_dtypes')"

t_case "a non-torch wheel set returns 0 under set -e (the amd64/arm64 path)"
# See docs/linux-cross-failures.md#a-trailing-conditional-fails-the-whole-script
_uv_calls_env x86_64 "" "numpy-2.5.2-cp314-cp314-linux_x86_64.whl" >/dev/null
t_assert_eq 0 "$?" "reconcile_local_wheels must exit 0 when there is nothing to backfill"

t_case "IREE on riscv64 builds ml_dtypes from source — WITH deps"
_out="$(_uv_calls_env riscv64 "" "iree_base_runtime-3.11.0-cp312-abi3-linux_riscv64.whl")"
t_assert_contains "${_out}" "uv pip install ml_dtypes" "riscv64 has no wheel, so deps must resolve"

t_case "IREE elsewhere takes the wheel and skips resolution"
_out="$(_uv_calls_env x86_64 "" "iree_base_runtime-3.11.0-cp312-abi3-linux_x86_64.whl")"
t_assert_contains "${_out}" "uv pip install --no-deps ml_dtypes" "--no-deps is the non-riscv64 path"

t_case "iree-base-core installs with IREE, and off riscv64 its two requirements come along"
_out="$(_uv_calls_env x86_64 "" "iree_base_core-3.15.0-py3-none-any.whl")"
t_assert_contains "${_out}" "iree_base_core"
t_assert_contains "${_out}" "dacite>=1.9.2"

t_case "install ORDER is other -> tvm -> iree, which the venv gate depends on"
_out="$(_uv_calls_env x86_64 "" "numpy-2.5.2-cp314-cp314-linux_x86_64.whl" \
        "tvm-0.26.0-cp314-cp314-linux_x86_64.whl" \
        "iree_base_runtime-3.11.0-cp312-abi3-linux_x86_64.whl")"
t_assert_eq "numpy tvm iree" "$(printf '%s\n' "${_out}" | grep -oE -e 'numpy|tvm|iree' | awk '!seen[$0]++' | tr '\n' ' ' | sed 's/ $//')"

t_case "an ORT wheel uninstalls exactly the distributions the census names"
_out="$(_T_CENSUS_OUT=$'ORT-CENSUS PURGE onnxruntime\nORT-CENSUS PURGE onnxruntime-ep-webgpu' \
        _uv_calls "onnxruntime_dnnl-1.30.0-cp314-cp314-linux_x86_64.whl")"
t_assert_contains "${_out}" "uv pip uninstall onnxruntime onnxruntime-ep-webgpu" \
  "a name no fixed list carried is purged (the census, not a list, decides)"
_out="$(_T_CENSUS_OUT='' _uv_calls "onnxruntime_dnnl-1.30.0-cp314-cp314-linux_x86_64.whl")"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e 'uv pip uninstall' || true)" "no ORT installed yet: nothing to uninstall"

t_case "a census that cannot list the venv stops the reconcile"
_rc=0; _T_CENSUS_RC=1 _uv_calls "onnxruntime_dnnl-1.30.0-cp314-cp314-linux_x86_64.whl" >/dev/null || _rc=$?
t_assert_eq 1 "${_rc}" "reconcile_local_wheels must fail, not install over an unknown venv"

t_case "a torch wheel triggers the shadowing purge"
_out="$(_torch_calls "sympy mpmath networkx jinja2 markupsafe filelock fsspec typing_extensions")"
t_assert_contains "${_out}" "torch" "the torch wheel itself is force-reinstalled"

t_summary
