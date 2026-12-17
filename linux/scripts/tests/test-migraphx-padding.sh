#!/usr/bin/env bash
# Real pinned-source slices check pooling policy; typed doubles do not establish SDK or GPU numerics.
set -euo pipefail
# test-deps: linux/scripts/tests/fixtures/migraphx-padding/eliminate_pad.cpp.txt linux/scripts/tests/fixtures/migraphx-padding/eliminate_pad_test.cpp.txt
python3 "$(dirname "${BASH_SOURCE[0]}")/migraphx_padding_tests.py"
python3 "$(dirname "${BASH_SOURCE[0]}")/migraphx_padding_preparation_tests.py"
