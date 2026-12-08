#!/usr/bin/env bash
# Stand-in runners cover the guards and the flow; numpy and torch are never imported here.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 -B "${TESTS_DIR}/bench_torch_cpu_guards_tests.py"
