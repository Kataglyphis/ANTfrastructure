#!/usr/bin/env bash
# quality-report's grading, queue and not-collected rules on fixture checkouts; arguments select tests (-k Grading).
set -euo pipefail
# test-deps: docs/scripts/verify_hub_reuse.py linux/scripts/verify_agents_drift.py quality/uv.lock quality/pyproject.toml shared/templates/AGENTS.md.template
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"${PREFLIGHT_PYTHON:-python3}" "${TESTS_DIR}/quality_report_tests.py" "$@"
