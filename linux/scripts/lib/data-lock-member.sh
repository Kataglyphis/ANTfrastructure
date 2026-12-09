#!/usr/bin/env bash
# data-lock-member.sh: one file out of one archive of a data lock, the archive checked by fetch-data-lock.py. See docs/docs-sites.md#detector-parity-of-the-ort-web-builds

[ -n "${_DATA_LOCK_MEMBER_SH_LOADED:-}" ] && return 0
_DATA_LOCK_MEMBER_SH_LOADED=1

# shellcheck source=./log-bootstrap.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/log-bootstrap.sh"

# data_lock_member <lock> <archive> <member> <dir>: <dir>/<member>, its path on stdout; the fetch log goes to stderr.
data_lock_member() {
  local lib
  lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  python3 -I "${lib}/fetch-data-lock.py" --lock "$1" --dest "$4" --cache "$4/cache" --only "$2" >&2 || return 1
  tar -xzf "$4/$2" -C "$4" "$3" || return 1
  printf '%s\n' "$4/$3"
}
