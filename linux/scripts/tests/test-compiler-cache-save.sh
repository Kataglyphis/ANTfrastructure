#!/usr/bin/env bash
# compiler-cache-save's Decide step, its run block cut from action.yml and run, and the Windows lane's save condition; not covered: the save and the prune.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
ACTION="${TESTS_DIR}/../../../.github/actions/compiler-cache-save/action.yml"
# The Decide step's run: | body, its 8-space indent removed.
awk '/^    - name: Decide$/ { step = 1 } step && /^      run: \|$/ { body = 1; next }
  body && /^    - name:/ { exit } body { sub(/^        /, ""); print }' "${ACTION}" > "${_work}/decide.sh"
declare out rc
# <event> <ref> [<enabled> [<job status>]]: Decide on the default branch develop; out, rc and the output file hold what it did.
_run_decide() {
  : > "${_work}/output"
  out="$(SAVE_ENABLED="${3:-auto}" EVENT_NAME="$1" GITHUB_REF="$2" DEFAULT_BRANCH=develop SAVE_PATH=/c \
    JOB_STATUS="${4:-success}" GITHUB_OUTPUT="${_work}/output" bash "${_work}/decide.sh" 2>&1)"
  rc=$?
}
# The saved= value Decide writes.
_decide() { _run_decide "$@"; sed -n 's/^saved=//p' "${_work}/output"; }

t_case "the run block was found"
t_assert_contains "$(cat "${_work}/decide.sh")" "on_default=false"

t_case "auto saves a push, a scheduled run and a dispatch on the default branch"
t_assert_eq true "$(_decide push refs/heads/develop)"
t_assert_eq true "$(_decide schedule refs/heads/develop)"
t_assert_eq true "$(_decide workflow_dispatch refs/heads/develop)"

t_case "auto never saves a pull request or another branch"
t_assert_eq false "$(_decide pull_request refs/pull/1/merge)"
t_assert_eq false "$(_decide workflow_dispatch refs/heads/feat/x)"
t_assert_eq false "$(_decide push refs/heads/main)"
t_assert_eq false "$(_decide schedule refs/heads/main)"

t_case "true and false override the event; any other value fails"
t_assert_eq true "$(_decide pull_request refs/pull/1/merge true)"
t_assert_eq false "$(_decide push refs/heads/develop false)"
_run_decide push refs/heads/develop maybe
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "enabled must be auto, true or false"

t_case "a cancelled job keeps the stored entry, a failed one saves what it compiled"
t_assert_eq false "$(_decide push refs/heads/develop auto cancelled)"
t_assert_eq false "$(_decide push refs/heads/develop true cancelled)"
_run_decide push refs/heads/develop auto cancelled
t_assert_contains "${out}" "the stored compiler cache stays"
t_assert_eq true "$(_decide push refs/heads/develop auto failure)"
t_assert_contains "$(cat "${ACTION}")" 'JOB_STATUS: ${{ job.status }}'

t_case "container-ci-windows.yml saves pushes and scheduled runs; a dispatch's caller would not prune"
lane="${ACTION%/actions/*}/workflows/container-ci-windows.yml"
windows="$(sed -n '/- name: Pack the compiler cache$/,/uses:/p' "${lane}")"
t_assert_contains "${windows}" "&& (github.event_name == 'push' || github.event_name == 'schedule')"
t_assert_contains "${windows}" "github.ref == format('refs/heads/{0}', github.event.repository.default_branch)"
t_assert_contains "$(sed -n '/- name: Save the compiler cache$/,/uses:/p' "${lane}")" "steps.pack.outcome == 'success'"

t_summary
