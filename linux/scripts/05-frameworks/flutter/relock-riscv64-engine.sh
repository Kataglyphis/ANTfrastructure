#!/usr/bin/env bash
# relock-riscv64-engine.sh <commit> <version>: prints riscv64-engine.lock for that Flutter commit; <version> is X.Y.0-(N+1).0.pre for the newest X.Y.0-N.M.pre tag whose candidate branch left main before it.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=riscv64-engine-lib.sh
. "${HERE}/riscv64-engine-lib.sh"
# shellcheck source=../../01-core/downloads.sh
. "${HERE}/../../01-core/downloads.sh"

main() {
  local commit="${1:?a full Flutter commit}" version="${2:?the version tag}" work files path
  work="$(mktemp -d)"
  re_checkout "${commit}" "${work}/flutter"
  files="$(re_hosted_files "${work}/flutter")"
  grep -e '^#' "${HERE}/riscv64-engine.lock"
  printf 'commit %s\nversion %s\n' "${commit}" "${version}"
  while read -r path _; do
    download_file "${RE_STORAGE}/${path}" "${work}/file"
    printf '%s %s\n' "$(sha256sum < "${work}/file" | cut -d' ' -f1)" "${path}"
  done <<< "${files}"
  rm -rf -- "${work:?}"
}

main "$@"
