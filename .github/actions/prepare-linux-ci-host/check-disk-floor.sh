#!/usr/bin/env bash
# check-disk-floor.sh <min-free-gb> [path]: after the cleanup, refuses a runner still below min-free-gb, before the image pull.
set -euo pipefail
# shellcheck source=disk-floor-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/disk-floor-lib.sh"

min_free="${1:?minimum free required}" path="${2:-/}"
whole_number_or_die min-free-gb "${min_free}"
free_gb="$(free_gb_of "${path}")"
# retry-disk-refusal reads this exact title; a job that failed any other way never re-runs.
if [ "${free_gb}" -lt "${min_free}" ]; then
  printf '::error title=runner-disk-refusal::%sG free on this runner after the cleanup, floor %sG (min-free-gb): refusing before the image pull\n' "${free_gb}" "${min_free}" >&2
  exit 3
fi
printf '%sG free after the cleanup, floor %sG (min-free-gb): the image pull may start.\n' "${free_gb}" "${min_free}"
