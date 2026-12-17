#!/usr/bin/env bash
# Git merge driver for append-only files, and --install [repo] to register it; see docs/parallel-branch-merges.md#setup
set -euo pipefail

_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_self=linux/host-config/merge-append-only.sh

if [ "${1:-}" = --install ]; then
  _repo="${2:-.}"
  git -C "${_repo}" config merge.append-only.name "both sides' appended text, ours first"
  # A checkout from before this script existed must still get git's own conflict, never ours unmarked.
  git -C "${_repo}" config merge.append-only.driver \
    "if [ -f ${_self} ]; then bash ${_self} %O %A %B %P %L; else git merge-file --marker-size=%L %A %O %B; fi"
  echo "merge.append-only -> ${_self} (CHANGELOG.md, docs/scripts/mutations.d/*.json, docs/mutation-gate.md)"
  exit 0
fi

# shellcheck source=../scripts/01-core/python-probe.sh
. "${_dir}/../scripts/01-core/python-probe.sh"
if ! preflight_python_require merge-append-only; then
  exec git merge-file --marker-size="$5" "$2" "$1" "$3"
fi
# shellcheck disable=SC2086  # a multi-word PREFLIGHT_PYTHON is a command line
exec ${PREFLIGHT_PYTHON} "${_dir}/../../docs/scripts/merge_append_only.py" "$@"
