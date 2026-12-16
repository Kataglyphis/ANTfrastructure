#!/usr/bin/env bash
# Compiled pinned-source slices prove cleanup policy and callback adjustment, not SDK or GPU inference.
set -euo pipefail
# test-deps: linux/scripts/01-core/apply-patch.sh linux/scripts/03-media/*.patch linux/scripts/tests/*.txt
python3 "$(dirname "${BASH_SOURCE[0]}")/ort_migraphx_nodes_tests.py"
