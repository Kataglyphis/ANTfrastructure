#!/usr/bin/env bash
# pr-verdict.sh over hand-written toJSON(needs) objects; not covered: GitHub's needs context itself.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
VERDICT="${TESTS_DIR}/../pr-verdict.sh"
declare out rc
_verdict() {
  out="$(NEEDS="$1" timeout 30 bash "${VERDICT}" 2>&1)"
  rc=$?
}
# [<job>=<result>]...: a needs object.
_needs() {
  local job json="" sep=""
  for job in "$@"; do json+="${sep}\"${job%%=*}\":{\"result\":\"${job#*=}\",\"outputs\":{}}"; sep=","; done
  printf '{%s}' "${json}"
}

t_case "every needed job green passes"
_verdict "$(_needs preflight=success pr-mutations=success submodule-cycles=success)"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "every needed job succeeded: pr-mutations, preflight, submodule-cycles"

t_case "a failed scoped mutation job is red and named, though preflight passed"
_verdict "$(_needs preflight=success pr-mutations=failure submodule-cycles=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "::error title=pr-verdict: not green::pr-mutations: failure"

t_case "a failed preflight is red"
_verdict "$(_needs preflight=failure pr-mutations=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "preflight: failure"

t_case "a skipped or cancelled job proved nothing, so it is red"
_verdict "$(_needs preflight=success pr-mutations=skipped)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "pr-mutations: skipped"
_verdict "$(_needs preflight=cancelled pr-mutations=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "preflight: cancelled"

t_case "every red job is named, not just the first"
_verdict "$(_needs preflight=failure pr-mutations=failure)"
t_assert_contains "${out}" "preflight: failure"
t_assert_contains "${out}" "pr-mutations: failure"

t_case "no needs, or not JSON, is a usage error, never a pass"
_verdict '{}'
t_assert_eq 2 "${rc}"
_verdict 'not json'
t_assert_eq 2 "${rc}"
t_assert_contains "${out}" "pr-verdict: bad needs"
_verdict '[]'
t_assert_eq 2 "${rc}"

t_summary
