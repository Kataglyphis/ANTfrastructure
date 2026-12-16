#!/usr/bin/env bash
set -euo pipefail
# test-deps: linux/scripts/01-core/*.sh
python3 "$(dirname "${BASH_SOURCE[0]}")/torch_rocm_mounts_tests.py"
