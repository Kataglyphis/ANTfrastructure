#!/usr/bin/env bash
# The row-table contract of the profile images (slim, gates): one OK or FAIL line per row; see docs/gates-image.md#the-contract
SMOKE_ROWS_OK=0
SMOKE_ROWS_BAD=0
smoke_row() {
  local name="$1"; shift
  if "$@"; then
    printf 'OK %s\n' "${name}"
    SMOKE_ROWS_OK=$((SMOKE_ROWS_OK + 1))
  else
    printf 'FAIL %s\n' "${name}" >&2
    SMOKE_ROWS_BAD=$((SMOKE_ROWS_BAD + 1))
  fi
  return 0
}

# smoke_is <actual> <expected>: the row passes when they are equal.
smoke_is() {
  if [ "$1" = "$2" ]; then return 0; fi
  printf '  got %s, want %s\n' "$1" "$2" >&2
  return 1
}

# A profile is a subset of :latest: a compiler on PATH means the toolchain leaked in.
smoke_no_toolchain() {
  local tool found=0
  for tool in gcc cc c++ clang rustc cargo nvcc; do
    if command -v "${tool}" >/dev/null 2>&1; then
      printf '  %s is on PATH: %s\n' "${tool}" "$(command -v "${tool}")" >&2
      found=1
    fi
  done
  smoke_is "${found}" 0
}

# smoke_rows_verdict <label>: red on any failed row, and on a table that asserted nothing.
smoke_rows_verdict() {
  printf '%s: %d ok, %d failed\n' "$1" "${SMOKE_ROWS_OK}" "${SMOKE_ROWS_BAD}"
  [ "${SMOKE_ROWS_OK}" -gt 0 ] || { printf '%s: asserted nothing\n' "$1" >&2; return 1; }
  if [ "${SMOKE_ROWS_BAD}" -ne 0 ]; then return 1; fi
  return 0
}
