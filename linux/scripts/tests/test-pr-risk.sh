#!/usr/bin/env bash
# pr_risk.py's risky set and its required-check reading; not covered: GitHub's own check names or gh's output format changing.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
RISK="${TESTS_DIR}/../pr_risk.py"
declare out rc
# _classify <path>...: classify the paths as one pull request's change.
_classify() {
  out="$(printf '%s\n' "$@" | timeout 30 python3 -I "${RISK}" classify 2>&1)"
  rc=$?
}
# _checks <name=state>...: grade a `gh pr checks` tab listing.
_checks() {
  local c listing=""
  for c in "$@"; do listing+="${c%%=*}"$'\t'"${c#*=}"$'\t0\thttps://example.invalid/job\t\n'; done
  out="$(printf '%s' "${listing}" | timeout 30 python3 -I "${RISK}" checks 2>&1)"
  rc=$?
}

t_case "a Dockerfile anywhere is risky"
for p in linux/Dockerfile.package linux/Dockerfile.slim windows/Dockerfile.base linux/webserver/Dockerfile linux/llm-stack/Dockerfile; do
  _classify guide/x.md "${p}"
  t_assert_eq 0 "${rc}" "${p}"
  t_assert_contains "${out}" "${p}"
done

t_case "hooks, gates, the test harness and workflows are risky"
for p in linux/host-config/git-hooks/pre-push .githooks/pre-commit shared/linux/templates/git-hooks/pre-commit \
  linux/scripts/preflight.sh docs/scripts/verify_mutations.py docs/scripts/mutation_parse.py \
  linux/scripts/verify_comment_size.py linux/scripts/verify-shell-eol.sh linux/scripts/lint-shell.sh \
  linux/scripts/lib/code-quality.sh linux/scripts/tests/run-tests.sh linux/scripts/tests/test-harness.sh \
  linux/scripts/test_impact.py \
  .github/workflows/linux-x64.yml .github/actions/native-worker-test-tools/action.yml linux/.dockerignore; do
  _classify "${p}"
  t_assert_eq 0 "${rc}" "${p}"
done

t_case "a suite, a fixture, a recipe or a quality list is not risky"
for p in linux/scripts/tests/test-asset-mirror.sh linux/scripts/tests/fixtures/a/b.json \
  linux/scripts/tests/test-verify-x.sh docs/scripts/mutations.json docs/scripts/mutations.d/linux-lane.json \
  docs/scripts/code-dupes.allow readme-badges.allow linux/scripts/lint-env-knobs.allow \
  docs/scripts/doc-prose.census docs/scripts/doc-prose/ci-build-triggers.census; do
  _classify "${p}"
  t_assert_eq 1 "${rc}" "${p}"
done

t_case "docs, a backlog line or a consumer-only script is not risky"
_classify docs/ci-build-triggers.md CHANGELOG.md BACKLOG.md linux/scripts/03-media/build/x.sh linux/scripts/01-core/verify-gcc.sh
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "not risky: none of 5"

t_case "case matters: a page about dockerfiles is not a Dockerfile"
_classify guide/dockerfile-notes.md
t_assert_eq 1 "${rc}"

t_case "no changed paths is unknown scope, never not-risky"
out="$(timeout 30 python3 -I "${RISK}" classify </dev/null 2>&1)"; rc=$?
t_assert_eq 2 "${rc}"
t_assert_contains "${out}" "treat the pull request as risky"

t_case "a range git cannot diff is unknown scope, never not-risky"
d="$(t_mktemp -d)"
out="$(cd "${d}" && timeout 30 python3 -I "${RISK}" classify --range origin/develop...HEAD 2>&1)"; rc=$?
t_assert_eq 2 "${rc}"
t_assert_contains "${out}" "git diff origin/develop...HEAD failed"

t_case "--range reads the base branch's diff"
d="$(t_pr_checkout linux/Dockerfile.slim)"
out="$(cd "${d}" && timeout 30 python3 -I "${RISK}" classify --range origin/develop...HEAD 2>&1)"; rc=$?
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "linux/Dockerfile.slim"

t_case "every required check passed: ready"
_checks verify=pass preflight=pass pr-mutations=pass "PR verdict=pass" mutations=skipping
t_assert_eq 0 "${rc}"

t_case "a skipped preflight is not green"
_checks preflight=skipping pr-mutations=pass "PR verdict=pass"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "required check not green: preflight: skipping"

t_case "an absent or pending required check is not green, and each one is named"
_checks preflight=pass pr-mutations=pending
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "pr-mutations: pending"
t_assert_contains "${out}" "PR verdict: absent"

t_case "a second run of a check that failed is not hidden by one that passed"
_checks preflight=pass preflight=fail pr-mutations=pass "PR verdict=pass"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "preflight: pass,fail"

t_summary
