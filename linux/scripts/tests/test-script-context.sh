#!/usr/bin/env bash
# Host staging and dispatch controls do not prove BuildKit reuse or final image acceptance.
set -euo pipefail
# test-deps: linux/scripts/01-core/*.sh linux/scripts/script-closures/core-common.txt linux/scripts/script-closures/sdk-core.txt
python3 "$(dirname "${BASH_SOURCE[0]}")/script_context_tests.py" "$@"
