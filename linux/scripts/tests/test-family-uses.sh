#!/usr/bin/env bash
# family_uses.py on fixture checkouts; not covered: whether the real page is current, which the weekly inventory checks.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"${PREFLIGHT_PYTHON:-python3}" "${TESTS_DIR}/family_uses_tests.py" "$@"
