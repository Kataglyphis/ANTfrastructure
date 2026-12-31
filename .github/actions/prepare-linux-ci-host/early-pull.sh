#!/usr/bin/env bash
# early-pull.sh <pull-first> <cleanup mode> <min-free-gb> [path]: prints true when the pull may run beside the cleanup, else false; in doubt the old order stays.
set -euo pipefail
# shellcheck source=disk-floor-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/disk-floor-lib.sh"

pull_first="${1:?pull-first required}" mode="${2:?cleanup mode required}" min_free="${3:?minimum free required}" path="${4:-/}"
whole_number_or_die min-free-gb "${min_free}"
# GB each cleanup frees at least on x64, and what the image takes packed and unpacked: docs/windows-container-build-performance.md#the-prologue-on-hosted-runners.
case "${mode}" in true) freed=30 ;; fast) freed=9 ;; *) freed=0 ;; esac
image=50
free_gb="$(free_gb_of "${path}")"
if [ "${pull_first}" = true ] && [ "${freed}" -gt 0 ] && [ "${free_gb}" -ge "${image}" ] && [ "$((free_gb + freed))" -ge "${min_free}" ]; then
  printf '%sG free, and the cleanup frees about %sG more: the pull runs beside it.\n' "${free_gb}" "${freed}" >&2
  echo true
else
  printf '%sG free before the cleanup: the pull waits for the cleanup and the check against %sG.\n' "${free_gb}" "${min_free}" >&2
  echo false
fi
