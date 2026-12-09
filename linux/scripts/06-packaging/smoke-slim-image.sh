#!/usr/bin/env bash
# The slim image's contract, row by row; a row that cannot run is a failure: docs/slim-image.md#the-contract
set -euo pipefail

_SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=linux/scripts/06-packaging/smoke-common.sh
source "${_SCRIPT_DIR}/smoke-common.sh"

: "${PYTHON_VERSION:?PYTHON_VERSION (versions.env) is required}"
: "${UV_VERSION:?UV_VERSION (versions.env) is required}"
PY_ROOT="${1:-/opt/python}"
WORKSPACE="${2:-/workspace}"
RUNTIME_UID="${RUNTIME_UID:-1001}"

_slim_ok=0
_slim_bad=0
_row() {
  local name="$1"; shift
  if "$@"; then
    printf 'OK %s\n' "${name}"
    _slim_ok=$((_slim_ok + 1))
  else
    printf 'FAIL %s\n' "${name}" >&2
    _slim_bad=$((_slim_bad + 1))
  fi
  return 0
}

# _is <actual> <expected>: the row passes when they are equal.
_is() {
  if [ "$1" = "$2" ]; then return 0; fi
  printf '  got %s, want %s\n' "$1" "$2" >&2
  return 1
}
_uid() { _is "$(id -u)" "${RUNTIME_UID}"; }
_python_pin() { _is "$(python3 -c 'import platform; print(platform.python_version())')" "${PYTHON_VERSION}"; }
_python_prefix() { _is "$(python3 -c 'import sys; print(sys.base_prefix)')" "${PY_ROOT}"; }
_python_modules() {
  python3 -I -c 'import bz2, ctypes, decimal, hashlib, lzma, sqlite3, ssl, uuid, venv, zlib
assert ssl.create_default_context().cert_store_stats()["x509_ca"] > 0, "no CA certificates"'
}
_uv_pin() { _is "$(uv --version | awk '{print $2}')" "${UV_VERSION}"; }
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
  _is "${missing}" 0
}
_workspace_writable() {
  local probe="${WORKSPACE}/.slim-smoke-$$"
  : > "${probe}" || return 1
  rm -f "${probe}"
}
# The subset promise: a compiler on PATH means the toolchain leaked in.
_no_toolchain() {
  local tool found=0
  for tool in gcc cc c++ clang rustc cargo nvcc; do
    if command -v "${tool}" >/dev/null 2>&1; then
      printf '  %s is on PATH: %s\n' "${tool}" "$(command -v "${tool}")" >&2
      found=1
    fi
  done
  _is "${found}" 0
}
_git() { git --version >/dev/null; }

_row runtime-user _uid
_row python-pin _python_pin
_row python-prefix _python_prefix
_row python-modules _python_modules
_row uv-pin _uv_pin
_row uv-venv _uv_venv
_row ldd-closure _ldd_closure
_row workspace-writable _workspace_writable
_row no-toolchain _no_toolchain
_row git _git

printf 'slim-smoke: %d ok, %d failed\n' "${_slim_ok}" "${_slim_bad}"
[ "${_slim_ok}" -gt 0 ] || { printf 'slim-smoke: asserted nothing\n' >&2; exit 1; }
[ "${_slim_bad}" -eq 0 ]
