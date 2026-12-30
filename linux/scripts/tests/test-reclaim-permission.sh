#!/usr/bin/env bash
# The owner's command that lets agents free disk space, on settings in a temporary home; Claude Code itself is not run.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
"${PREFLIGHT_PYTHON:-python3}" -I "${root}/shared/python/tests/test_grant_reclaim_permission.py"
