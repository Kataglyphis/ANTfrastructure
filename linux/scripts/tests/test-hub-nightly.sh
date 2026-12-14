#!/usr/bin/env bash
# The hub's own triggers under the nightly model, read from the workflow files; not covered: GitHub running them.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"
WF=".github/workflows"

# _w <workflow file> <python expression over lane, on, jobs, V>: the expression's value.
_w() {
  (cd "${ROOT}" && "${PREFLIGHT_PYTHON:-python3}" -I - "$1" "$2" <<'PY'
import importlib, pathlib, sys
sys.path.insert(0, str(pathlib.Path("linux/scripts").resolve()))
V = importlib.import_module("verify_workflow_conventions")
lane = V.load_yaml(pathlib.Path(sys.argv[1]))
on = V.value(lane, "on") or {}
jobs = V.value(lane, "jobs") or {}
def job(name, key):
    return V.value(V.value(jobs, name), key)
print(eval(sys.argv[2]))
PY
  ) 2>&1
}

t_case "linux-x64.yml: develop runs it nightly, a pull request only its cheap job"
t_assert_eq "True" "$(_w "${WF}/linux-x64.yml" "'workflow_call' in on and 'workflow_dispatch' in on")" \
  "nightly.yml calls the lane, so it needs workflow_call"
t_assert_eq "False" "$(_w "${WF}/linux-x64.yml" "'push' in on")" \
  "a push to develop or main would run the heavy jobs again on a commit the nightly run grades"
t_assert_eq "['main', 'develop']" "$(_w "${WF}/linux-x64.yml" "V.value(V.value(on, 'pull_request'), 'branches')")"
for name in preflight mutations; do
  t_assert_eq "github.event_name != 'pull_request'" "$(_w "${WF}/linux-x64.yml" "job('${name}', 'if')")" \
    "${name} is heavy and belongs to the nightly run"
done
t_assert_eq "None" "$(_w "${WF}/linux-x64.yml" "job('submodule-cycles', 'if')")" \
  "submodule-cycles is a required check on develop and must run on the pull request"

t_case "docs.yml: the site builds nightly and publishes there, the type check stays on the pull request"
t_assert_eq "True" "$(_w "${WF}/docs.yml" "'workflow_call' in on and 'workflow_dispatch' in on")"
t_assert_eq "['main']" "$(_w "${WF}/docs.yml" "V.value(V.value(on, 'push'), 'branches')")"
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
t_assert_eq "Nightly verdict" "$(_w "${N}" "job('verdict', 'name')")" "the main ruleset requires this name"
t_assert_eq "always()" "$(_w "${N}" "job('verdict', 'if')")" "a skipped required check counts as passed"
t_assert_eq "True" "$(_w "${N}" "sorted(job('verdict', 'needs')) == sorted(k for k in jobs if k != 'verdict')")" \
  "a lane the verdict does not need can fail unseen"
t_assert_eq "./.github/actions/nightly-verdict \${{ toJSON(needs) }}" \
  "$(_w "${N}" "' '.join(str(V.value(s, 'uses')) + ' ' + str(V.value(V.value(s, 'with'), 'needs')) for s in job('verdict', 'steps') if 'nightly-verdict' in str(V.value(s, 'uses')))")"

t_case "retry-disk-refusal.yml retries the nightly run"
name="$(_w "${N}" "V.value(lane, 'name')")"
t_assert_eq "True" "$(_w "${WF}/retry-disk-refusal.yml" "'${name}' in V.value(V.value(on, 'workflow_run'), 'workflows')")" \
  "the nightly run pulls the image in its docs lane like the docs workflow does"

t_summary
