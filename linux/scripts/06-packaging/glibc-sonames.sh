#!/usr/bin/env bash
# Reads glibc-sonames.txt for the scripts that keep glibc apart from a bundle's other libraries; sourced, never run.

# glibc_sonames ARRAY: fills ARRAY. A list without libc.so.6 fails, or a package would ship without its C library.
glibc_sonames() {
  local -n _glibc_names="${1:?array name required}"
  local _glibc_list _glibc_line _glibc_libc=false
  _glibc_list="$(dirname -- "${BASH_SOURCE[0]}")/glibc-sonames.txt"
  _glibc_names=()
  while IFS= read -r _glibc_line || [ -n "${_glibc_line}" ]; do
    case "${_glibc_line}" in
      '' | '#'*) continue ;;
      libc.so.6) _glibc_libc=true ;;
    esac
    _glibc_names+=("${_glibc_line}")
  done < "${_glibc_list}" || return 1
  if [ "${_glibc_libc}" = false ]; then
    printf 'ERROR: %s names no libc.so.6\n' "${_glibc_list}" >&2
    return 1
  fi
}
