#!/usr/bin/env bash
# pr-verdict.sh over hand-written toJSON(needs) objects; not covered: GitHub's needs context itself.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
VERDICT="${TESTS_DIR}/../pr-verdict.sh"
declare out rc
# CI's pr-mutations step exports BASE_REF, which would turn on the risky rule and mask these plain cases.
_verdict() {
  out="$(env -u BASE_REF NEEDS="$1" timeout 30 bash "${VERDICT}" 2>&1)"
  rc=$?
}
# [<job>=<result>]...: a needs object.
_needs() {
  local job json="" sep=""
  for job in "$@"; do json+="${sep}\"${job%%=*}\":{\"result\":\"${job#*=}\",\"outputs\":{}}"; sep=","; done
  printf '{%s}' "${json}"
}

t_case "every needed job green passes"
_verdict "$(_needs preflight=success script-tests=success pr-mutations=success submodule-cycles=success)"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "every needed job succeeded: pr-mutations, preflight, script-tests, submodule-cycles"

t_case "a failed scoped mutation job is red and named, though preflight passed"
_verdict "$(_needs preflight=success script-tests=success pr-mutations=failure submodule-cycles=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "::error title=pr-verdict: not green::pr-mutations: failure"

t_case "a failed preflight is red"
_verdict "$(_needs preflight=failure script-tests=success pr-mutations=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "preflight: failure"

t_case "a red share of the script suites is red"
_verdict "$(_needs preflight=success script-tests=failure pr-mutations=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "script-tests: failure"

t_case "a skipped or cancelled job proved nothing, so it is red"
_verdict "$(_needs preflight=success script-tests=success pr-mutations=skipped)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "pr-mutations: skipped"
_verdict "$(_needs preflight=cancelled script-tests=success pr-mutations=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "preflight: cancelled"

t_case "every red job is named, not just the first"
_verdict "$(_needs preflight=failure script-tests=success pr-mutations=failure)"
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

# _scoped <scope> <shards result>: green preflight and pr-mutations at that scope, and the shards' result.
_scoped() {
  printf '{"preflight":{"result":"success","outputs":{}},"pr-mutations":{"result":"success","outputs":{"scope":"%s"}},"mutations":{"result":"%s","outputs":{}},"submodule-cycles":{"result":"success","outputs":{}}}' "$1" "$2"
}

t_case "a selected scope skips the shards and passes"
_verdict "$(_scoped selected skipped)"
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "${out}" "every needed job succeeded: pr-mutations, preflight, submodule-cycles"

t_case "a receipt that proved the tree skips the shards and passes"
_verdict "$(_scoped receipt skipped)"
t_assert_eq 0 "${rc}" "${out}"
_verdict "$(_scoped receipt success)"
t_assert_eq 1 "${rc}" "shards that ran beside a receipt are a wiring fault"
t_assert_contains "${out}" "receipt:success"

t_case "a scope that failed open passes only on green shards"
_verdict "$(_scoped full success)"
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "${out}" "mutations, pr-mutations, preflight, submodule-cycles"
_verdict "$(_scoped full failure)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "::error title=pr-verdict: mutation scope::scope:shards is full:failure"
_verdict "$(_scoped full skipped)"
t_assert_eq 1 "${rc}" "a full scope whose shards never ran proved nothing"
t_assert_contains "${out}" "full:skipped"

t_case "shards on a selected scope, or no scope at all, are a wiring fault"
_verdict "$(_scoped selected success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "selected:success"
_verdict '{"preflight":{"result":"success"},"pr-mutations":{"result":"failure","outputs":{}},"mutations":{"result":"skipped"}}'
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "none:skipped"
t_assert_contains "${out}" "pr-mutations: failure"

# _verdict_in <dir> <needs>: the verdict over a pull request into develop, run in that checkout.
_verdict_in() {
  out="$(cd "$1" && BASE_REF=develop NEEDS="$2" timeout 30 bash "${VERDICT}" 2>&1)"
  rc=$?
}

t_case "a risky pull request whose needs lack preflight is red, though every listed job passed"
risky="$(t_pr_checkout linux/Dockerfile.package)"
_verdict_in "${risky}" "$(_needs script-tests=success pr-mutations=success submodule-cycles=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "::error title=pr-verdict: risky pull request::"
t_assert_contains "${out}" '"preflight":null'

t_case "a risky pull request whose needs lack script-tests is red"
_verdict_in "${risky}" "$(_needs preflight=success pr-mutations=success submodule-cycles=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" '"script-tests":null'

t_case "a risky pull request whose needs lack pr-mutations is red"
_verdict_in "${risky}" "$(_needs preflight=success script-tests=success submodule-cycles=success)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" '"pr-mutations":null'

t_case "a risky pull request with preflight, script-tests and pr-mutations green passes"
_verdict_in "${risky}" "$(_needs preflight=success script-tests=success pr-mutations=success submodule-cycles=success)"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "risky: 1 of 1 changed path(s), e.g. linux/Dockerfile.package"

t_case "a docs-only pull request keeps the plain rule"
docs="$(t_pr_checkout guide/page.md)"
_verdict_in "${docs}" "$(_needs submodule-cycles=success)"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "not risky"

t_case "a base branch the checkout lacks is unknown scope, so the risky rule holds"
out="$(cd "${docs}" && BASE_REF=main NEEDS="$(_needs submodule-cycles=success)" timeout 30 bash "${VERDICT}" 2>&1)"; rc=$?
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "risky pull request"

t_summary
