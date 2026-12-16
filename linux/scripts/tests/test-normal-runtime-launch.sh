#!/usr/bin/env bash
# Command and native fixtures exercise refusals, not actual runtime builds, registry availability, licences or GPU acceptance.
set -euo pipefail
# test-deps: linux/scripts/local-proof/launch-normal-android.py linux/scripts/local-proof/launch-normal-media.py
python3 "$(dirname "${BASH_SOURCE[0]}")/runtime_launch_tests.py" "$@"
