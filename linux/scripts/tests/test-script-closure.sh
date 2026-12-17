#!/usr/bin/env bash
# Deterministic selected-file staging does not establish BuildKit hits, builds or runtime acceptance.
set -euo pipefail
# test-deps: linux/scripts/script-closures/migraphx-image.txt linux/scripts/script-closures/sdk-core.txt
python3 "$(dirname "${BASH_SOURCE[0]}")/script_closure_tests.py" "$@"
