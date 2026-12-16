#!/usr/bin/env bash
# Integration and child doubles do not prove an installed backend or image/GPU acceptance.
set -euo pipefail
# test-deps: linux/scripts/script-closures/core-common.txt linux/scripts/script-closures/migraphx-image.txt
python3 "$(dirname "${BASH_SOURCE[0]}")/migraphx_image_tests.py" "$@"
