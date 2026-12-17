#!/usr/bin/env bash
# No GPU execution, receipt authentication or GitHub artifact service is exercised.
set -euo pipefail
# test-deps: .github/actions/clean-host-package-check/action.yml .github/actions/stage-gpu-artifact/action.yml
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
python3 "$root/shared/python/tests/test_stage_gpu_artifact.py"
python3 "$root/shared/python/tests/test_clean_host_gpu_receipt.py"
