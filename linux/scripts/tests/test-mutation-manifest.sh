#!/usr/bin/env bash
# The mutation manifest as fragments: load order, placement, refusals, revisions and push selection; not covered: the merge driver, see test-merge-append-only.sh.
set -euo pipefail
"${PREFLIGHT_PYTHON:-python3}" "$(dirname "${BASH_SOURCE[0]}")/mutation_manifest_tests.py" "$@"
