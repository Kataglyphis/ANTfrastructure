#!/usr/bin/env bash
# nightly-changed.sh over a stubbed gh that answers the --jq lines; not covered: the jq filter against GitHub's real payload.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
CHANGED="${TESTS_DIR}/../nightly-changed.sh"
mkdir -p "${_work}/bin"
# The runs list answers ${FIX}/runs and exits with ${FIX}/runs.rc; every call is logged.
cat > "${_work}/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_LOG}"
cat "${FIX}/runs" 2>/dev/null
exit "$(cat "${FIX}/runs.rc" 2>/dev/null || echo 0)"
STUB
chmod +x "${_work}/bin/gh"
HEAD_SHA="$(printf 'a%.0s' {1..40})"
OLD_SHA="$(printf 'b%.0s' {1..40})"
declare out rc
_changed() {
  : > "${_work}/log"
  : > "${_work}/output"
  : > "${_work}/summary"
  out="$(PATH="${_work}/bin:${PATH}" GH_LOG="${_work}/log" FIX="${_work}" REPO=o/r RUN_ID=9 SHA="${HEAD_SHA}" \
    REF="${REF:-refs/heads/develop}" WORKFLOW_REF="${WREF:-o/r/.github/workflows/nightly.yml@refs/heads/develop}" \
    FORCE="${FORCE:-false}" GITHUB_OUTPUT="${_work}/output" GITHUB_STEP_SUMMARY="${_work}/summary" \
    timeout 30 bash "${CHANGED}" 2>&1)"
  rc=$?
}
# <id|sha|conclusion>...: the completed runs the API lists, newest first.
_plant() {
  local run id sha conclusion
  rm -f "${_work}/runs.rc"
  : > "${_work}/runs"
  for run in "$@"; do
    IFS="|" read -r id sha conclusion <<<"${run}"
    printf '%s\t%s\t%s\n' "${id}" "${sha}" "${conclusion}" >> "${_work}/runs"
  done
}
_output() { cat "${_work}/output"; }

t_case "no earlier run: run=true, no previous, and the query names the caller's file on develop"
_plant
_changed
t_assert_eq 0 "${rc}"
t_assert_eq $'run=true\nprevious-sha=\nprevious-conclusion=' "$(_output)"
t_assert_contains "$(cat "${_work}/log")" "api repos/o/r/actions/workflows/nightly.yml/runs?branch=develop&status=completed&per_page=20"
t_assert_contains "$(cat "${_work}/summary")" "Nightly gate: run=true"
t_assert_contains "${out}" "run=true: no earlier completed run of nightly.yml on develop"

t_case "the same commit as the newest earlier run: run=false, its conclusion copied"
_plant "8|${HEAD_SHA}|failure" "7|${OLD_SHA}|success"
_changed
t_assert_eq 0 "${rc}"
t_assert_eq $'run=false\nprevious-sha='"${HEAD_SHA}"$'\nprevious-conclusion=failure' "$(_output)"
t_assert_contains "${out}" "develop did not move; the earlier run concluded failure"

t_case "develop moved: run=true, the earlier commit and conclusion given for the range"
_plant "8|${OLD_SHA}|success" "7|${HEAD_SHA}|success"
_changed
t_assert_eq 0 "${rc}"
t_assert_eq $'run=true\nprevious-sha='"${OLD_SHA}"$'\nprevious-conclusion=success' "$(_output)"
t_assert_contains "$(cat "${_work}/summary")" "range ${OLD_SHA}..${HEAD_SHA}"

t_case "a cancelled run is passed over, so the run before it decides"
_plant "8|${OLD_SHA}|cancelled" "7|${HEAD_SHA}|success"
_changed
t_assert_eq 0 "${rc}"
t_assert_eq $'run=false\nprevious-sha='"${HEAD_SHA}"$'\nprevious-conclusion=success' "$(_output)"
_plant "8|${HEAD_SHA}|cancelled" "7|${OLD_SHA}|success"
_changed
t_assert_eq "run=true" "$(head -1 "${_work}/output")" "a cancelled run of this commit graded nothing"

t_case "only cancelled runs count as no earlier run"
_plant "8|${HEAD_SHA}|cancelled"
_changed
t_assert_eq $'run=true\nprevious-sha=\nprevious-conclusion=' "$(_output)"

t_case "this run is left out, whatever the list says of it"
_plant "9|${HEAD_SHA}|success" "7|${OLD_SHA}|success"
_changed
t_assert_eq 0 "${rc}"
t_assert_eq $'run=true\nprevious-sha='"${OLD_SHA}"$'\nprevious-conclusion=success' "$(_output)"

t_case "force runs an unmoved develop and still names the earlier run"
_plant "8|${HEAD_SHA}|success"
FORCE=true _changed
t_assert_eq 0 "${rc}"
t_assert_eq $'run=true\nprevious-sha='"${HEAD_SHA}"$'\nprevious-conclusion=success' "$(_output)"
t_assert_contains "${out}" "run=true: forced"

t_case "another branch always runs and reads no runs"
_plant "8|${HEAD_SHA}|success"
REF=refs/heads/feat/x _changed
t_assert_eq 0 "${rc}"
t_assert_eq $'run=true\nprevious-sha=\nprevious-conclusion=' "$(_output)"
t_assert_eq "" "$(cat "${_work}/log")"

t_case "an unreadable runs list fails closed, and writes no run=false"
_plant "8|${HEAD_SHA}|success"
printf '1' > "${_work}/runs.rc"
_changed
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "::error title=nightly-gate: runs unreadable::"
t_assert_eq "" "$(_output)"

t_case "a run line that is not <id> <sha> <conclusion> fails closed"
_plant "8|not-a-sha|success"
_changed
t_assert_eq 1 "${rc}"
t_assert_eq "" "$(_output)"
_plant "x|${HEAD_SHA}|success"
_changed
t_assert_eq 1 "${rc}"

t_case "a workflow_ref without a workflow file, and a force that is not a boolean, are refused"
_plant
WREF="o/r@refs/heads/develop" _changed
t_assert_eq 2 "${rc}"
t_assert_contains "${out}" "nightly-gate: bad workflow_ref"
WREF="o/r/.github/workflows/a;b.yml@refs/heads/develop" _changed
t_assert_eq 2 "${rc}"
FORCE=yes _changed
t_assert_eq 2 "${rc}"
t_assert_eq "" "$(cat "${_work}/log")"

t_case "a .yaml caller file is read by its own name"
_plant
WREF="o/r/.github/workflows/nightly.yaml@refs/heads/develop" _changed
t_assert_eq 0 "${rc}"
t_assert_contains "$(cat "${_work}/log")" "actions/workflows/nightly.yaml/runs?"

t_summary
