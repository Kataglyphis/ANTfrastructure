#!/usr/bin/env bash
# Live Pages pushes and GitHub's own needs and default-branch contexts stay on the hosted runner.
set -u
# test-deps: .github/actions/publish-lane-badges/*.py .github/actions/publish-lane-badges/action.yml .github/workflows/publish-lane-badges.yml
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
PY="${PREFLIGHT_PYTHON:-python3}"
SCRIPT="${TESTS_DIR}/../../../.github/actions/publish-lane-badges/publish-lane-badges.sh"

t_case "JSON results, skipped lanes, invalid inputs and workflow guards"
_out="$("${PY}" "${TESTS_DIR}/publish_lane_badges_tests.py" 2>&1)"
t_assert_eq 0 "$?" "${_out}"

t_case "the Bash entry point writes Shields JSON and exports the write count"
work="$(t_mktemp -d)"
_out="$(
  LABELS='{"linux-arm64":"Linux arm64","windows-x64":"Windows x64"}' \
  RESULTS='{"linux-arm64":{"result":"success"},"windows-x64":{"result":"skipped"}}' \
  PAGES_DIR="${work}/pages" GITHUB_OUTPUT="${work}/output" \
    bash "${SCRIPT}" 2>&1
)"
t_assert_eq 0 "$?" "${_out}"
t_assert_eq 1 "$(sed -n 's/^written=//p' "${work}/output")"
t_assert_grep "${work}/pages/badges/linux-arm64.json" \
  '^\{"schemaVersion":1,"label":"Linux arm64","message":"passed [0-9]{4}-[0-9]{2}-[0-9]{2}","color":"brightgreen"\}$'
t_assert_fails test -e "${work}/pages/badges/windows-x64.json"

t_summary
