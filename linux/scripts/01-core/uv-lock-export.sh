#!/usr/bin/env bash
# uv-lock-export.sh [--locked] [--python <interpreter>] <project-dir> <output>: the hashed requirements file of a uv.lock, made where it is read; docs/dependency-pins-and-lockfiles.md#uv-exports-are-made-not-committed
[ -n "${_UV_LOCK_EXPORT_LOADED:-}" ] && [ "${BASH_SOURCE[0]}" != "$0" ] && return 0
_UV_LOCK_EXPORT_LOADED=1
_UV_LOCK_EXPORT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The uv on PATH; none at all installs the versions.env pin, as every other hub uv user does.
_uv_lock_export_uv() {
  local want=""
  [ ! -f "${_UV_LOCK_EXPORT_DIR}/versions.env" ] || want="$(sed -n 's/^UV_VERSION=//p' "${_UV_LOCK_EXPORT_DIR}/versions.env" | head -n 1)"
  if ! command -v uv >/dev/null 2>&1; then
    [ -f "${_UV_LOCK_EXPORT_DIR}/python_uv.sh" ] || { printf 'ERROR: uv-lock-export: no uv on PATH and no python_uv.sh beside me\n' >&2; return 1; }
    # Not followed: python_uv.sh sources this file, and following it back would analyse python_uv.sh twice.
    # shellcheck source=/dev/null
    source "${_UV_LOCK_EXPORT_DIR}/python_uv.sh" && uv_ensure_installed >&2 || return 1
  fi
  # --frozen reads the lock as written, so another uv yields the same pins and hashes; a lock it cannot read fails loudly.
  if [ -n "${want}" ] && [ "$(uv --version | awk '{print $2}')" != "${want}" ]; then
    printf 'NOTE: uv-lock-export: %s, not the pinned uv %s\n' "$(uv --version)" "${want}" >&2
  fi
  return 0
}

# uv_lock_export [--locked] [--python <interpreter>] <project-dir> <output>: --frozen reads the lock as written; --locked also refuses one its manifest moved past; --python resolves the lock's markers for that interpreter.
uv_lock_export() {
  local mode=--frozen status=0
  local -a python=()
  while [ "$#" -gt 2 ]; do
    case "$1" in
      --locked) mode=--locked; shift ;;
      --python) [ -n "${2:-}" ] || break; python=(--python "$2"); shift 2 ;;
      *) break ;;
    esac
  done
  if [ "$#" -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
    printf 'usage: uv_lock_export [--locked] [--python <interpreter>] <project-dir> <output>\n' >&2
    return 2
  fi
  local project="$1" output="$2"
  if [ ! -f "${project}/pyproject.toml" ] || [ ! -f "${project}/uv.lock" ]; then
    printf 'ERROR: uv-lock-export: %s holds no pyproject.toml and uv.lock\n' "${project}" >&2
    return 1
  fi
  _uv_lock_export_uv || return 1
  # Group and directory overrides from the caller would change what the lock yields.
  env -u UV_NO_GROUP -u UV_NO_DEFAULT_GROUPS -u UV_NO_DEV -u UV_WORKING_DIR -u UV_PROJECT -u UV_PYTHON -u UV_PROJECT_ENVIRONMENT \
    uv export --project "${project}" "${python[@]}" "${mode}" --no-dev --no-default-groups --no-emit-project --no-header --no-annotate \
    --format requirements-txt --output-file "${output}" >/dev/null || status=$?
  if [ "${status}" -ne 0 ]; then
    printf 'ERROR: uv-lock-export: uv export failed for %s (exit %s)\n' "${project}" "${status}" >&2
    return "${status}"
  fi
  _uv_lock_export_hashed "${project}" "${output}"
}

# pip's --require-hashes holds only if every pin carries a hash.
_uv_lock_export_hashed() {
  if ! grep -qE '^[[:space:]]*[[:alnum:]][[:alnum:]_.-]*(\[[^]]+\])?==' "$2" || ! grep -q -- '--hash=sha256:' "$2"; then
    printf 'ERROR: uv-lock-export: %s exported no hash-pinned packages\n' "$1" >&2
    return 1
  fi
  return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  uv_lock_export "$@"
  exit $?
fi
