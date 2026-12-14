#!/usr/bin/env bash
# nightly-verdict.sh over hand-written toJSON(needs) objects; not covered: GitHub's needs context itself.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
VERDICT="${TESTS_DIR}/../nightly-verdict.sh"
declare out rc
_verdict() {
  out="$(NEEDS="$1" GATE="${GATE:-changed}" timeout 30 bash "${VERDICT}" 2>&1)"
  rc=$?
}
# <gate result> <run> <previous conclusion> [<lane>=<result>]...: a needs object.
_needs() {
  local gate="$1" run="$2" prev="$3" lane json
  shift 3
  json="{\"changed\":{\"result\":\"${gate}\",\"outputs\":{\"run\":\"${run}\",\"previous-sha\":\"abc\",\"previous-conclusion\":\"${prev}\"}}"
  for lane in "$@"; do json+=",\"${lane%%=*}\":{\"result\":\"${lane#*=}\",\"outputs\":{}}"; done
  printf '%s}' "${json}"
}

t_case "every lane green passes"
_verdict "$(_needs success true "" linux-x64=success docs=success)"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "every lane passed"

t_case "a lane its if: left out is skipped and passes"
_verdict "$(_needs success true "" linux-x64=success windows-x64=skipped)"
t_assert_eq 0 "${rc}"

t_case "develop moved but every lane was skipped, or there is no lane: red"
_verdict "$(_needs success true "" linux-x64=skipped docs=skipped)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "nightly-verdict: nothing ran"
_verdict "$(_needs success true "")"
t_assert_eq 1 "${rc}"

t_case "a failed lane, and a cancelled one, are red and named"
_verdict "$(_needs success true "" linux-x64=failure docs=skipped)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "::error title=nightly-verdict: red lane::linux-x64: failure"
_verdict "$(_needs success true "" linux-x64=success mutations=cancelled)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "mutations: cancelled"

t_case "an unmoved develop copies a green earlier verdict"
_verdict "$(_needs success false success linux-x64=skipped docs=skipped)"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "develop did not move; the earlier run of abc was green"

t_case "an unmoved develop copies a red earlier verdict, though every lane was skipped"
for prev in failure timed_out startup_failure ""; do
  _verdict "$(_needs success false "${prev}" linux-x64=skipped)"
  t_assert_eq 1 "${rc}"
  t_assert_contains "${out}" "nightly-verdict: unchanged and red"
done

t_case "a gate that did not succeed is red, even with every lane skipped"
for result in failure cancelled skipped; do
  _verdict "$(_needs "${result}" "" "" linux-x64=skipped)"
  t_assert_eq 1 "${rc}"
  t_assert_contains "${out}" "nightly-verdict: gate ${result}"
done

t_case "a gate output that is neither true nor false is red"
_verdict "$(_needs success "" success linux-x64=skipped)"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "nightly-verdict: bad gate output"

t_case "needs without the gate job, or not a JSON object, is refused"
_verdict '{"linux-x64":{"result":"success","outputs":{}}}'
t_assert_eq 2 "${rc}"
t_assert_contains "${out}" "the verdict job needs the changed job"
_verdict 'not json'
t_assert_eq 2 "${rc}"
_verdict '[]'
t_assert_eq 2 "${rc}"

t_case "GATE names another job id for the gate"
needs="$(_needs success true "" linux-x64=success)"
GATE=gate _verdict "${needs/\"changed\"/\"gate\"}"
t_assert_eq 0 "${rc}"
GATE=gate _verdict "$(_needs success true "" linux-x64=success)"
t_assert_eq 2 "${rc}"

t_summary
