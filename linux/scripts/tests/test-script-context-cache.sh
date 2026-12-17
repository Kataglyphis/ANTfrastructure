#!/usr/bin/env bash
# Fixture controls do not establish real BuildKit or compiler/image acceptance.
set -euo pipefail
# test-deps: linux/Dockerfile.amd linux/scripts/*.cmake linux/scripts/*.cpp linux/scripts/*.env linux/scripts/*.hip linux/scripts/*.patch linux/scripts/*.py linux/scripts/*.sh linux/scripts/*.sha256 linux/scripts/*.txt
python3 "$(dirname "${BASH_SOURCE[0]}")/script_context_cache_tests.py"
