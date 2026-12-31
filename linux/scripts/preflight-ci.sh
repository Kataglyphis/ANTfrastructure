#!/usr/bin/env bash
# CI's preflight: every gate but the suites, or with RUN_TESTS_SHARD one share of the suites. See docs/test-tiers.md#where-each-tier-runs
set -euo pipefail
_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -z "${RUN_TESTS_SHARD:-}" ]; then
  PREFLIGHT_SKIP=mutations,script-tests exec bash "${_DIR}/preflight.sh"
fi

: "${GITHUB_EVENT_NAME:?the Actions event name}"
if [ "${GITHUB_EVENT_NAME}" = pull_request ]; then
  : "${GITHUB_BASE_REF:?a pull request names its base}"
  rng="origin/${GITHUB_BASE_REF}...HEAD"
  rc=0
  python3 -I "${_DIR}/pr_risk.py" classify --range "${rng}" || rc=$?
  # Only a clear "not risky" (rc 1) narrows the run; risky and unknown keep every suite of both tiers.
  if [ "${rc}" = 1 ]; then
    echo "preflight-ci: T1, the unit suites test_impact.py selects over ${rng}"
    export RUN_TESTS_RANGE="${rng}" RUN_TESTS_TIER=unit
  else
    echo "preflight-ci: risky or unknown (pr_risk.py rc ${rc}), every suite of both tiers"
  fi
else
  echo "preflight-ci: every unit suite; the integration job runs the rest"
  export RUN_TESTS_TIER=unit
fi
exec bash "${_DIR}/tests/run-tests.sh"
