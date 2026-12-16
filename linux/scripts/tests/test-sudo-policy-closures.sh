#!/usr/bin/env bash
set -euo pipefail
# test-deps: linux/scripts/script-closures/core-common.txt linux/scripts/script-closures/sdk-core.txt
python3 "$(dirname "${BASH_SOURCE[0]}")/sudo_policy_closure_tests.py"
