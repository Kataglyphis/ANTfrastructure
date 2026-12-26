#!/usr/bin/env bash
# green-tree.sh over a stubbed gh that answers the --jq lines; not covered: the jq filters against GitHub's real payload.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
mkdir -p "${_work}/bin"
# A path's answer is the file named like its last part, before any query; a missing file is a failed call.
cat > "${_work}/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$2" >> "${FIX}/calls"
name="${2%%\?*}"
cat "${FIX}/${name##*/}" 2>/dev/null
STUB
chmod +x "${_work}/bin/gh"
declare out rc
_gate() {
  rm -f "${_work}/calls" "${_work}/output" "${_work}/summary"
  touch "${_work}/calls"
  out="$(
    export PATH="${_work}/bin:${PATH}" FIX="${_work}" REPO=o/r SHA=merge
    export REF="${REF:-refs/heads/develop}" EVENT="${EVENT:-push}"
    export WORKFLOW_REF="${WREF:-o/r/.github/workflows/linux-x64.yml@refs/heads/develop}"
    export GITHUB_STEP_SUMMARY="${_work}/summary" GITHUB_OUTPUT="${_work}/output"
    timeout 30 bash "${TESTS_DIR}/../green-tree.sh" 2>&1
  )"
  rc=$?
}
# A merge of an up-to-date head, and one line per run, newest first: id|status|conclusion|repository.
_plant() {
  local run
  printf 'tree1 base head\n' > "${_work}/merge"
  printf 'tree1 base\n' > "${_work}/head"
  : > "${_work}/runs"
  for run in "$@"; do printf '%s\n' "${run//|/$'\t'}" >> "${_work}/runs"; done
}
# <run> <part of the reason>
_expect() {
  t_assert_eq 0 "${rc}"
  t_assert_eq "run=$1" "$(cat "${_work}/output")"
  t_assert_contains "${out}" "$2"
  t_assert_contains "$(cat "${_work}/summary")" "Green tree: run=$1"
}
GREEN="7|completed|success|o/r"

t_case "the pull request was green on the same files: nothing to build"
_plant "${GREEN}"
_gate
_expect false "run 7 of the pull request was green"
t_assert_contains "$(cat "${_work}/calls")" "repos/o/r/actions/workflows/linux-x64.yml/runs?event=pull_request&head_sha=head&"

t_case "a cancelled run is passed over"
_plant "8|completed|cancelled|o/r" "${GREEN}"
_gate
_expect false "run 7"

t_case "a newer red run counts, not the older green one"
_plant "8|completed|failure|o/r" "${GREEN}"
_gate
_expect true "run 8 is completed, failure"

t_case "a run that is still going proves nothing"
_plant "8|in_progress|none|o/r"
_gate
_expect true "run 8 is in_progress"

t_case "a fork's run does not count"
_plant "7|completed|success|x/r"
_gate
_expect true "run 7 is completed, success"

t_case "no run at all builds"
_plant
_gate
_expect true "no finished run of linux-x64.yml"

t_case "develop had moved on: other files"
_plant "${GREEN}"
printf 'tree2 base\n' > "${_work}/head"
_gate
_expect true "develop had moved on"

t_case "a commit pushed without a merge, and a merge of three"
_plant "${GREEN}"
printf 'tree1 base\n' > "${_work}/merge"
_gate
_expect true "no merge of one pull request"
printf 'tree1 base head third\n' > "${_work}/merge"
_gate
_expect true "no merge of one pull request"

t_case "every other event and branch builds, without a question to GitHub"
_plant "${GREEN}"
EVENT=schedule _gate
_expect true "not a push to develop"
REF=refs/heads/main _gate
_expect true "not a push to develop"
t_assert_eq "" "$(cat "${_work}/calls")"

t_case "an answer that cannot be read builds"
for lost in merge head runs; do
  _plant "${GREEN}"
  rm -f "${_work}/${lost}"
  _gate
  _expect true "could not be read"
done
_plant "${GREEN}"
WREF=nonsense _gate
_expect true "no workflow file"

t_summary
