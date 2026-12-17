#!/usr/bin/env bash
# The slim image's contract, row by row; a row that cannot run is a failure: docs/slim-image.md#the-contract
set -euo pipefail

_SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=linux/scripts/06-packaging/smoke-common.sh
source "${_SCRIPT_DIR}/smoke-common.sh"
# shellcheck source=linux/scripts/06-packaging/smoke-rows.sh
source "${_SCRIPT_DIR}/smoke-rows.sh"

: "${PYTHON_VERSION:?PYTHON_VERSION (versions.env) is required}"
: "${UV_VERSION:?UV_VERSION (versions.env) is required}"
PY_ROOT="${1:-/opt/python}"
WORKSPACE="${2:-/workspace}"
RUNTIME_UID="${RUNTIME_UID:-1001}"

_uid() { smoke_is "$(id -u)" "${RUNTIME_UID}"; }
_python_pin() { smoke_is "$(python3 -c 'import platform; print(platform.python_version())')" "${PYTHON_VERSION}"; }
_python_prefix() { smoke_is "$(python3 -c 'import sys; print(sys.base_prefix)')" "${PY_ROOT}"; }
_python_modules() {
  python3 -I -c 'import bz2, ctypes, decimal, hashlib, lzma, sqlite3, ssl, uuid, venv, zlib
assert ssl.create_default_context().cert_store_stats()["x509_ca"] > 0, "no CA certificates"'
}
_uv_pin() { smoke_is "$(uv --version | awk '{print $2}')" "${UV_VERSION}"; }
_uv_venv() {
  local dir rc=0
  dir="$(mktemp -d)"
  UV_OFFLINE=1 uv venv --quiet --python "${PY_ROOT}/bin/python3" "${dir}/venv" || rc=1
  [ "${rc}" -ne 0 ] || "${dir}/venv/bin/python" -c 'import sys; assert sys.prefix != sys.base_prefix' || rc=1
  rm -rf "${dir}"
  return "${rc}"
}
# Every ELF resolves; ldd prints "not found" for a library the image lacks.
_ldd_closure() {
  local f missing=0
  while IFS= read -r -d '' f; do
    smoke_is_elf "${f}" || continue
    if ldd "${f}" 2>/dev/null | grep -e 'not found'; then
      printf '  in %s\n' "${f}" >&2
      missing=1
    fi
  done < <(find "${PY_ROOT}" "$(command -v uv)" -type f -print0)
  smoke_is "${missing}" 0
}
_workspace_writable() {
  local probe="${WORKSPACE}/.slim-smoke-$$"
  : > "${probe}" || return 1
  rm -f "${probe}"
}
_git() { git --version >/dev/null; }

smoke_row runtime-user _uid
smoke_row python-pin _python_pin
smoke_row python-prefix _python_prefix
smoke_row python-modules _python_modules
smoke_row uv-pin _uv_pin
smoke_row uv-venv _uv_venv
smoke_row ldd-closure _ldd_closure
smoke_row workspace-writable _workspace_writable
smoke_row no-toolchain smoke_no_toolchain
smoke_row git _git

smoke_rows_verdict slim-smoke
