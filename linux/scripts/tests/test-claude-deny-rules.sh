#!/usr/bin/env bash
# The tracked rm deny rules against a wildcard model; Claude Code's own matcher is not run.
set -euo pipefail
python3 "$(dirname "${BASH_SOURCE[0]}")/claude_deny_rules_tests.py" "$@"
