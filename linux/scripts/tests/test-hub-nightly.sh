#!/usr/bin/env bash
# The hub's own triggers under the nightly model, read from the workflow files; not covered: GitHub running them.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
WF=".github/workflows"

# _w <workflow file> <python expression over lane, on, jobs, V>: the expression's value.
_w() {
  (cd "${TESTS_DIR}/../../.." && "${PREFLIGHT_PYTHON:-python3}" -I - "$1" "$2" <<'PY'
import importlib
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path("linux/scripts").resolve()))
V = importlib.import_module("verify_workflow_conventions")
lane = V.load_yaml(pathlib.Path(sys.argv[1]))
on = V.value(lane, "on") or {}
jobs = V.value(lane, "jobs") or {}
def job(name, key):
    return V.value(V.value(jobs, name), key)
def plain(node):
    if isinstance(node, dict):
        return {k: plain(v[0]) for k, v in node.items()}
    return [plain(v) for v in node] if isinstance(node, list) else node
print(eval(sys.argv[2]))
PY
  ) 2>&1
}

# _verdict_job <workflow> <job> <check> <if> <which other jobs k it needs> <uses|run> <with|env> <input> <command>: a never-skipped verdict.
_verdict_job() {
  t_assert_eq "$3" "$(_w "$1" "job('$2', 'name')")" "a ruleset or branch protection requires the check by this name"
  t_assert_eq "$4" "$(_w "$1" "job('$2', 'if')")" "a skipped required check counts as passed"
  t_assert_eq "True" "$(_w "$1" "sorted(job('$2', 'needs')) == sorted(k for k in jobs if k != '$2' and ($5))")" \
    "a job the verdict does not need can fail unseen"
  t_assert_eq "$9 \${{ toJSON(needs) }}" \
    "$(_w "$1" "' '.join(str(V.value(s, '$6')) + ' ' + str(V.value(V.value(s, '$7'), '$8')) for s in job('$2', 'steps') if '$9' == str(V.value(s, '$6')))")"
}

# _base_diff_job <job>: the job diffs origin/<base>...HEAD, so it needs the base branch's name and full history.
_base_diff_job() {
  t_assert_eq "\${{ github.base_ref }}" "$(_w "${WF}/linux-x64.yml" "V.value(V.value(job('$1', 'steps')[-1], 'env'), 'BASE_REF')")" \
    "$1: the range starts at the branch the pull request merges into"
  _full_history "$1"
}
# _full_history <job>: a shallow merge commit has no merge base with the base branch, and the diff fails.
_full_history() {
  t_assert_eq "0" "$(_w "${WF}/linux-x64.yml" "V.value(V.value(job('$1', 'steps')[0], 'with'), 'fetch-depth')")" \
    "$1: a shallow merge commit has no merge base with the base branch, and the diff fails"
}
# _shard_setup <job>: the job sets the runner up as the mutation shards do, its receipt check and guards aside.
_shard_setup() {
  t_assert_eq "True" "$(_w "${WF}/linux-x64.yml" "[{k: v for k, v in s.items() if k != 'if' or not v.endswith(\"steps.receipt.outputs.proved != 'true'\")} for s in plain(job('$1', 'steps'))[1:-1] if s.get('id') not in ('receipt', 'scope')] == plain(job('mutations', 'steps'))[1:-1]")" \
    "$1: without the shards' setup a suite fails on the runner, not on its subject"
}

t_case "linux-x64.yml: develop runs it nightly; a pull request runs preflight, the suites and its own mutants"
t_assert_eq "True" "$(_w "${WF}/linux-x64.yml" "'workflow_call' in on and 'workflow_dispatch' in on")" \
  "nightly.yml calls the lane, so it needs workflow_call"
t_assert_eq "False" "$(_w "${WF}/linux-x64.yml" "'push' in on")" \
  "a push to develop or main would run the heavy jobs again on a commit the nightly run grades"
t_assert_eq "['main', 'develop']" "$(_w "${WF}/linux-x64.yml" "V.value(V.value(on, 'pull_request'), 'branches')")"
t_assert_eq "None" "$(_w "${WF}/linux-x64.yml" "job('preflight', 'if')")" \
  "preflight grades the pull request before it merges, and the nightly run too"
t_assert_eq "\${{ !cancelled() && (github.event_name != 'pull_request' || needs.pr-mutations.outputs.scope == 'full') }}" \
  "$(_w "${WF}/linux-x64.yml" "job('mutations', 'if')")" \
  "the shards belong to the nightly run, and to a pull request only when its scope fails open"
t_assert_eq "['pr-mutations']" "$(_w "${WF}/linux-x64.yml" "job('mutations', 'needs')")" "the shards read the scope pr-mutations decided"
t_assert_eq "github.event_name != 'pull_request'" "$(_w "${WF}/linux-x64.yml" "job('integration', 'if')")" \
  "a real browser or engine suite runs nightly, never on a pull request"
t_assert_eq "github.event_name == 'pull_request'" "$(_w "${WF}/linux-x64.yml" "job('pr-mutations', 'if')")" \
  "the scoped gate is the pull request's; the nightly run proves every entry"
t_assert_eq "None" "$(_w "${WF}/linux-x64.yml" "job('submodule-cycles', 'if')")" \
  "submodule-cycles is a required check on develop and must run on the pull request"
t_assert_eq "bash linux/scripts/preflight-ci.sh|RUN_TESTS_TIER=integration bash linux/scripts/tests/run-tests.sh" \
  "$(_w "${WF}/linux-x64.yml" "V.value(job('preflight', 'steps')[-2], 'run') + '|' + V.value(job('integration', 'steps')[-1], 'run')")" \
  "preflight-ci.sh runs the gates; the integration job runs the tier the shares leave"
t_assert_eq "None" "$(_w "${WF}/linux-x64.yml" "job('script-tests', 'if')")" "a pull request whose suites never ran merges a red one"
t_assert_eq "RUN_TESTS_SHARD=\"\${{ matrix.part }}/$(_w "${WF}/linux-x64.yml" "len(V.value(V.value(job('script-tests', 'strategy'), 'matrix'), 'part'))")\" bash linux/scripts/preflight-ci.sh" \
  "$(_w "${WF}/linux-x64.yml" "V.value(job('script-tests', 'steps')[-1], 'run')")" "a matrix shorter than N leaves a share of the suites to nobody"
t_assert_eq "True" "$(_w "${WF}/linux-x64.yml" "(lambda p: p == [str(i) for i in range(len(p))])([str(v) for v in V.value(V.value(job('script-tests', 'strategy'), 'matrix'), 'part')])")" "the shares are K = 0..N-1"
_shard_setup script-tests
_full_history preflight
_full_history script-tests
_shard_setup integration

L="${WF}/linux-x64.yml"
_range='python3 docs/scripts/verify_mutations.py --push-range "origin/${BASE_REF}...HEAD"'
# _last <key>: that key of pr-mutations' last step, the proof itself.
_last() { _w "${L}" "V.value(job('pr-mutations', 'steps')[-1], '$1')"; }
t_assert_eq "${_range}" "$(_last run)" "a range the hook already selects with, and no --delegate-webgpu: CI has the adapter"
_base_diff_job pr-mutations
_shard_setup pr-mutations

# _scope_step <key>: that key of the step whose id is scope.
_scope_step() { _w "${L}" "next(V.value(s, '$1') for s in job('pr-mutations', 'steps') if V.value(s, 'id') == 'scope')"; }
t_assert_eq "${_range} --print-scope | tee -a \"\${GITHUB_OUTPUT}\"" "$(_scope_step run)" "the hook's range, so local and CI select alike, and the scope reaches the job's outputs"
t_assert_eq "bash" "$(_scope_step shell)" "an explicit bash shell sets pipefail, so a crashed scope reddens the step instead of tee's exit 0"
t_assert_eq "steps.scope.outputs.scope == 'selected' && steps.receipt.outputs.proved != 'true'" "$(_last if)" "a full scope leaves the proof to the shards"
t_assert_eq "\${{ steps.receipt.outputs.proved == 'true' && 'receipt' || steps.scope.outputs.scope }}" "$(_w "${L}" "V.value(job('pr-mutations', 'outputs'), 'scope')")" \
  "a proved receipt reads receipt, so the verdict tells it from a crashed scope step"
t_assert_eq "30" "$(_w "${L}" "job('pr-mutations', 'timeout-minutes')")"

t_case "preflight, script-tests and pr-mutations: the base branch's receipt check, on a pull request only, guards every later step"
for j in preflight script-tests pr-mutations; do
  t_assert_eq "receipt github.event_name == 'pull_request'" "$(_w "${L}" "V.value(job('${j}', 'steps')[1], 'id') + ' ' + V.value(job('${j}', 'steps')[1], 'if')")" \
    "${j}: a push or nightly run must never read a receipt"
  t_assert_contains "$(_w "${L}" "V.value(job('${j}', 'steps')[1], 'run')")" "git show 'HEAD^1:linux/scripts/ci-proof-receipt.sh'" \
    "${j}: the pull request's own copy of the check could wave itself through"
  t_assert_eq "True" "$(_w "${L}" "all(str(V.value(s, 'if')).endswith(\"steps.receipt.outputs.proved != 'true'\") for s in job('${j}', 'steps')[2:])")" \
    "${j}: a guard that tests for 'false' skips every step when no receipt step ran"
done

t_case "PR verdict: never skipped on a pull request, needs every job a pull request runs"
_verdict_job "${L}" pr-verdict "PR verdict" "always() && github.event_name == 'pull_request'" \
  "job(k, 'if') != \"github.event_name != 'pull_request'\"" run env NEEDS "bash linux/scripts/pr-verdict.sh"
_base_diff_job pr-verdict

t_case "release.yml: a push to main checks the version, then the site, then tags a release without files"
t_assert_eq "['main']" "$(_w "${WF}/release.yml" "V.value(V.value(on, 'push'), 'branches')")"
t_assert_eq "github.ref == 'refs/heads/main' || inputs.dry-run" "$(_w "${WF}/release.yml" "job('version', 'if')")"
t_assert_eq "version docs" "$(_w "${WF}/release.yml" "job('docs', 'needs') + ' ' + job('release', 'needs')")"
t_assert_eq "check publish true" \
  "$(_w "${WF}/release.yml" "' '.join([V.value(job('version', 'with'), 'stage'), V.value(job('release', 'with'), 'stage'), V.value(job('release', 'with'), 'source-only')])")"

t_case "docs.yml: the site builds nightly and publishes there, the type check stays on the pull request"
t_assert_eq "True" "$(_w "${WF}/docs.yml" "'workflow_call' in on and 'workflow_dispatch' in on")"
t_assert_eq "False" "$(_w "${WF}/docs.yml" "'push' in on")" "release.yml calls it on main; a second trigger would publish twice"
t_assert_eq "github.event_name != 'pull_request'" "$(_w "${WF}/docs.yml" "job('docs', 'if')")"
t_assert_eq "None" "$(_w "${WF}/docs.yml" "job('docs-types', 'if')")"
t_assert_eq "true" "$(_w "${WF}/docs.yml" "V.value(job('docs', 'with'), 'publish-on-schedule')")" \
  "without develop pushes only the nightly run publishes develop's site"

t_case "windows-x64.yml runs only nightly and by hand"
t_assert_eq "['workflow_dispatch', 'workflow_call']" "$(_w "${WF}/windows-x64.yml" "list(on)")" \
  "a push or pull request would take a windows-2025 runner per merge again"

t_case "nightly.yml: schedule, force, the local gate, three lanes, the verdict"
N="${WF}/nightly.yml"
t_assert_eq "['7 1 * * *']" "$(_w "${N}" "[V.value(c, 'cron') for c in V.value(on, 'schedule')]")" \
  "01:07 UTC, before every consumer's nightly run"
t_assert_eq "boolean" "$(_w "${N}" "V.value(V.value(V.value(V.value(on, 'workflow_dispatch'), 'inputs'), 'force'), 'type')")"
t_assert_eq "./.github/workflows/nightly-gate.yml" "$(_w "${N}" "job('changed', 'uses')")" \
  "the hub grades its own commit's gate"
t_assert_eq "\${{ inputs.force == true }}" "$(_w "${N}" "V.value(job('changed', 'with'), 'force')")"
t_assert_eq "./.github/workflows/linux-x64.yml ./.github/workflows/docs.yml ./.github/workflows/windows-x64.yml" \
  "$(_w "${N}" "job('linux-x64', 'uses') + ' ' + job('docs', 'uses') + ' ' + job('windows-x64', 'uses')")"
for lane in linux-x64 docs windows-x64; do
  t_assert_eq "needs.changed.outputs.run == 'true'" "$(_w "${N}" "job('${lane}', 'if')")"
done
t_assert_eq "['changed', 'linux-x64']" "$(_w "${N}" "job('docs', 'needs')")" \
  "the site publishes only after the Linux lane is green"
_verdict_job "${N}" verdict "Nightly verdict" "always()" "True" uses with needs "./.github/actions/nightly-verdict"

t_case "retry-disk-refusal.yml retries the nightly run"
name="$(_w "${N}" "V.value(lane, 'name')")"
t_assert_eq "True" "$(_w "${WF}/retry-disk-refusal.yml" "'${name}' in V.value(V.value(on, 'workflow_run'), 'workflows')")" \
  "the nightly run pulls the image in its docs lane like the docs workflow does"

t_summary
