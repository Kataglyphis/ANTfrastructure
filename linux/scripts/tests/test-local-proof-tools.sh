#!/usr/bin/env bash
# Host doubles and receipt fixtures do not build images, reclaim real storage or prove hardware acceptance.
set -euo pipefail
# test-deps: docs/scripts/generate_require_mutations.py linux/scripts/*.c linux/scripts/*.cc linux/scripts/*.py linux/scripts/*.sh
python3 "$(dirname "${BASH_SOURCE[0]}")/local_proof_tool_tests.py" "$@"
