#!/usr/bin/env bash
# quality-report --perf-host's guards, baseline and grading on fixture checkouts; arguments select tests (-k Grading).
set -euo pipefail
# test-deps: linux/scripts/ci-image-ref.sh
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
PY="${PREFLIGHT_PYTHON:-python3}"
t_skip_unless "a Linux python3 (the report pins its CPUs with sched_getaffinity)" "${PY}" -c 'import os; os.sched_getaffinity(0)'
"${PY}" "${TESTS_DIR}/quality_report_perf_tests.py" "$@"
