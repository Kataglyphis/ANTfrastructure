#!/usr/bin/env bash
# select-disk-cleanup.sh <true|fast|false> <fast-floor-gb> [path]: prints the cleanup to run before the pull. It never refuses: check-disk-floor.sh does, after the cleanup.
set -euo pipefail
# shellcheck source=disk-floor-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/disk-floor-lib.sh"

mode="${1:?mode required}" floor="${2:?fast floor required}" path="${3:-/}"
whole_number_or_die fast-floor-gb "${floor}"
free_gb="$(free_gb_of "${path}")"
if [ "${mode}" != fast ]; then
  printf '%s\n' "${mode}"
elif [ "${free_gb}" -lt "${floor}" ]; then
  printf '%sG free before the cleanup, under the %sG floor: running the full cleanup.\n' "${free_gb}" "${floor}" >&2
  printf 'true\n'
else
  printf '%sG free before the cleanup, floor %sG: the fast cleanup is enough.\n' "${free_gb}" "${floor}" >&2
  printf 'fast\n'
fi
