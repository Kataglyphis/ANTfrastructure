#!/usr/bin/env bash
# preflight-ci.sh's two halves over stub pr_risk.py, preflight.sh and run-tests.sh; not covered: the real selection, which test-test-impact.sh owns.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir

W="$(mktemp -d)"
cp "${TESTS_DIR}/../preflight-ci.sh" "${W}/"
printf 'import os, sys\nprint("classify", *sys.argv[2:])\nsys.exit(int(os.environ["CI_TEST_RISK_RC"]))\n' > "${W}/pr_risk.py"
printf 'echo "gates skip=${PREFLIGHT_SKIP:-}"\nexit "${CI_TEST_PREFLIGHT_RC:-0}"\n' > "${W}/preflight.sh"
mkdir "${W}/tests"
printf 'echo "range=${RUN_TESTS_RANGE:-} tier=${RUN_TESTS_TIER:-} share=${RUN_TESTS_SHARD:-}"\nexit "${CI_TEST_SUITES_RC:-0}"\n' > "${W}/tests/run-tests.sh"

_ci() {  # <event> <risk rc> [base ref]: share 1 of 2's output, then rc=<n>
  local o rc=0
  o="$(env -u RUN_TESTS_RANGE -u RUN_TESTS_TIER -u PREFLIGHT_SKIP -u GITHUB_BASE_REF RUN_TESTS_SHARD=1/2 GITHUB_EVENT_NAME="$1" CI_TEST_RISK_RC="$2" \
    ${3:+GITHUB_BASE_REF="$3"} bash "${W}/preflight-ci.sh" 2>&1)" || rc=$?
  printf '%s\nrc=%s\n' "${o}" "${rc}"
}

_gates() { env -u RUN_TESTS_SHARD -u PREFLIGHT_SKIP -u GITHUB_EVENT_NAME bash "${W}/preflight-ci.sh" 2>&1; echo "rc=$?"; }

t_case "without a share it runs every gate but the mutation gate and the suites, which have their own jobs"
out="$(_gates)"
t_assert_eq "gates skip=mutations,script-tests rc=0" "$(tr '\n' ' ' <<< "${out}" | sed 's/ $//')"
out="$(CI_TEST_PREFLIGHT_RC=1 _gates)"
t_assert_contains "${out}" "rc=1" "preflight's verdict is the script's verdict"

t_case "a pull request pr_risk.py calls safe runs its selected unit suites"
out="$(_ci pull_request 1 develop)"
t_assert_contains "${out}" "classify --range origin/develop...HEAD" "the risk is read over the pull request's own range"
t_assert_contains "${out}" "range=origin/develop...HEAD tier=unit share=1/2"
t_assert_contains "${out}" "rc=0"

t_case "a risky pull request, or one pr_risk.py cannot read, keeps every suite of both tiers"
for rc in 0 2; do
  out="$(_ci pull_request "${rc}" develop)"
  t_assert_contains "${out}" "range= tier= share=1/2" "pr_risk.py rc ${rc} must not narrow the run"
done

t_case "any other event runs every unit suite and leaves the rest to the integration job"
for ev in schedule workflow_dispatch push; do
  out="$(_ci "${ev}" 1)"
  t_assert_contains "${out}" "range= tier=unit share=1/2" "${ev}"
  t_assert_eq "0" "$(grep -c classify <<< "${out}")" "${ev} has no base to classify against"
done

t_case "a share's verdict is the script's verdict"
out="$(CI_TEST_SUITES_RC=1 _ci pull_request 1 develop)"
t_assert_contains "${out}" "rc=1"

t_case "a share without its event, or a pull request without its base, refuses"
t_assert_contains "$(env -u GITHUB_EVENT_NAME RUN_TESTS_SHARD=0/2 bash "${W}/preflight-ci.sh" 2>&1; echo "rc=$?")" "rc=1"
out="$(env -u GITHUB_BASE_REF RUN_TESTS_SHARD=0/2 GITHUB_EVENT_NAME=pull_request CI_TEST_RISK_RC=1 bash "${W}/preflight-ci.sh" 2>&1; echo "rc=$?")"
t_assert_contains "${out}" "a pull request names its base"
t_assert_eq "0" "$(grep -c 'range=' <<< "${out}")" "no suite runs on a guess"

rm -rf "${W}"
t_summary
