#!/usr/bin/env bash
# lint-gates.yml's inputs and report upload as parsed YAML, and its gate step run over a stub aggregator; it does not run GitHub Actions.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=workflow-lane-fixture.sh
source "${TESTS_DIR}/workflow-lane-fixture.sh"
workflow_lane_fixture_init .github/workflows/lint-gates.yml lint-gates lint-gates python3 || exit 1

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

t_case "the reusable workflow measures duplication by default and exposes a separate strict switch"
workflow_assert_input_fields code-dupes type 'boolean' default 'false'
workflow_assert_input_fields code-dupes-report type 'boolean' default 'true'
workflow_assert_input_fields allow-empty-shell type 'boolean' default 'false'
workflow_assert_input_fields agents-drift type 'boolean' default 'false'
workflow_assert_input_fields script-suites type 'boolean' default 'false'
workflow_assert_input_fields workflow-conventions type 'string' default ''
t_assert_eq "\${{ inputs.workflow-conventions }}" "$(_q "V.value(V.value(job, 'env'), 'WORKFLOW_CONVENTIONS_GATE')")" \
  "a caller's armed conventions must reach the gate's environment"

_q "step_block('Lint gates')" | tr -d '\r' > "${_work}/step.sh"
mkdir -p "${_work}/caller"
# <hub dir>: an aggregator that prints the flags it gets, in a hub that can read the table.
_stub_hub() {
  mkdir -p "$1/linux/scripts"
  printf 'shift; echo "flags: $*"\n' > "$1/linux/scripts/run-lint-gates.sh"
  : > "$1/linux/scripts/lint_gates_table.py"
}
_stub_hub "${_work}/caller/third_party/ANTfrastructure"
# [NAME=value]...: the step in the caller's checkout, with the inputs' defaults and then these.
_step() {
  (cd "${_work}/caller" && env GITHUB_WORKSPACE="${PWD}" LINT_EXCLUDE=third_party LINT_HUB_CHECKOUT=false LINT_RATCHETS=false \
    LINT_CODE_DUPES=false LINT_CODE_DUPES_REPORT=true LINT_ALLOW_EMPTY_SHELL=false LINT_AGENTS_DRIFT=false \
    WORKFLOW_CONVENTIONS_GATE= "$@" bash "${_work}/step.sh" 2>&1)
}

t_case "each input reaches the aggregator as its flag, and a default as none"
t_assert_eq "flags: --code-dupes-report" "$(_step)"
t_assert_eq "flags: " "$(_step LINT_CODE_DUPES_REPORT=false)"
t_assert_eq "flags: --exclude vendor --ratchets --code-dupes --allow-empty-shell --agents-drift --code-dupes-report" \
  "$(_step LINT_EXCLUDE=vendor LINT_RATCHETS=true LINT_CODE_DUPES=true LINT_ALLOW_EMPTY_SHELL=true LINT_AGENTS_DRIFT=true)"

t_case "a caller with a [lint-gates] table hands over no flag that would replace it"
printf '[lint-gates]\nratchets = true\n' > "${_work}/caller/quality-report.toml"
t_assert_eq "flags: --code-dupes-report" "$(_step)"

t_case "a flag beside the table fails the lane, or CI and the hooks would run different gates"
for _input in LINT_EXCLUDE=vendor LINT_RATCHETS=true LINT_CODE_DUPES=true LINT_ALLOW_EMPTY_SHELL=true LINT_AGENTS_DRIFT=true \
  WORKFLOW_CONVENTIONS_GATE=sha-pin; do
  t_assert_rc 1 _step "${_input}"
  t_assert_contains "$(_step "${_input}")" "::error file=quality-report.toml::[lint-gates] holds the flags of this lane" "${_input}"
done

t_case "a pinned hub that cannot read the table fails the lane instead of running without the ratchets"
_stub_hub "${_work}/caller/antfrastructure-tools"
rm "${_work}/caller/third_party/ANTfrastructure/linux/scripts/lint_gates_table.py"
t_assert_rc 1 _step
t_assert_contains "$(_step)" "cannot read [lint-gates] yet; move the submodule first"
t_assert_eq "flags: --code-dupes-report" "$(_step LINT_HUB_CHECKOUT=true)" "a caller without the submodule gets develop's hub, which can"

t_case "the lane and the aggregator find the table by one pattern"
_table_pattern() { sed -n "s/.*grep -qsiE '\([^']*\)' .*/\1/p" "$1"; }
t_assert_contains "$(_table_pattern "${LANE}")" "lint"
t_assert_eq "$(_table_pattern "${LANE}")" "$(_table_pattern "${ROOT}/linux/scripts/run-lint-gates.sh")"

t_case "script-suites runs the caller's push checks as a lane, after red gates too"
_suites="next(s for s in steps if V.value(s, 'name') == 'Script suites')"
t_assert_eq "bash scripts/linux/pre-push-checks.sh --lane" "$(_q "V.value(${_suites}, 'run')")"
t_assert_eq "\${{ !cancelled() && inputs.script-suites }}" "$(_q "V.value(${_suites}, 'if')")"

# _step_of <name> <key>: that key of the named step.
_step_of() { _q "V.value(next(s for s in steps if V.value(s, 'name') == '$1'), '$2')"; }
t_case "each small check shares the job, off until its input switches it on, and runs after a red one too"
workflow_assert_input_fields python-static type 'string' default 'off'
workflow_assert_input_fields powershell-path type 'string' default ''
for _input in security-audit renovate-entrypoint submodule-pins; do workflow_assert_input_fields "${_input}" type 'boolean' default 'false'; done
for _input in powershell-strict powershell-analyzer-strict; do workflow_assert_input_fields "${_input}" type 'boolean' default 'true'; done
while IFS='|' read -r _name _cond; do
  t_assert_eq "\${{ !cancelled() && ${_cond} }}" "$(_step_of "${_name}" if)" "${_name}: one run names every finding"
done <<'CHECKS'
Python static analysis|inputs.python-static != 'off'
Security audit|inputs.security-audit
Renovate entrypoint|inputs.renovate-entrypoint
PowerShell lint and complexity|inputs.powershell-path != ''
Submodule pins sit at their recorded, restorable commits|inputs.submodule-pins
CHECKS
t_assert_eq "1" "$(_q "len(jobs)")" "a second job would take a second runner"
t_assert_eq "\${{ inputs.hub-checkout && 'antfrastructure-tools' || 'third_party/ANTfrastructure' }}" "$(_q "V.value(V.value(job, 'env'), 'LINT_HUB')")"

# _run_step <name> [NAME=value]...: that step over a hub whose scripts print what they get.
_run_step() {
  local name="$1"; shift
  _q "step_block('${name}')" | tr -d '\r' > "${_work}/one.sh"
  (cd "${_work}/caller" && env CAT_RC=0 LINT_HUB="${_work}/caller/hub" GITHUB_WORKSPACE=/caller PATH="${_work}/bin:${PATH}" "$@" bash "${_work}/one.sh" 2>&1)
}
mkdir -p "${_work}/caller/hub/linux/scripts" "${_work}/bin"
printf 'echo "python: $*"\n' > "${_work}/caller/hub/linux/scripts/python-static.sh"
printf 'echo "audit: $*"\n' > "${_work}/caller/hub/linux/scripts/security-audit.sh"
printf '#!/usr/bin/env bash\necho "git $*" >&2\n[ "$1" != cat-file ] || exit "${CAT_RC}"\n' > "${_work}/bin/git"
chmod +x "${_work}/bin/git"

t_case "python-static hands its mode over, and a mistyped one fails instead of reporting only"
t_assert_contains "$(_run_step 'Python static analysis' STATIC_MODE=strict)" "python: --root /caller --path . --strict"
t_assert_contains "$(_run_step 'Python static analysis' STATIC_MODE=report-only)" "--report-only"
t_assert_rc 1 _run_step 'Python static analysis' STATIC_MODE=true
t_assert_eq "0" "$(_run_step 'Python static analysis' STATIC_MODE=true | grep -c '^python:')"

t_case "the audit gates against the base commit, fetches one the shallow checkout lacks, and reports without a base"
t_assert_contains "$(_run_step 'Security audit' BASE=abc1)" "audit: --root . --mode gate --base abc1 --output logs/code-quality/security-audit.json"
t_assert_eq "0" "$(_run_step 'Security audit' BASE=abc1 | grep -c 'git fetch')"
t_assert_contains "$(_run_step 'Security audit' BASE=abc1 CAT_RC=1)" "git fetch --no-tags --depth=1 origin abc1"
for _base in '' 0000000000000000000000000000000000000000; do
  t_assert_contains "$(_run_step 'Security audit' BASE="${_base}")" "audit: --root . --mode report --output" "base '${_base}'"
done
t_assert_eq "\${{ github.event.pull_request.base.sha || github.event.before }}" "$(_q "V.value(V.value(next(s for s in steps if V.value(s, 'name') == 'Security audit'), 'env'), 'BASE')")"

t_case "the workflow uploads the caller duplication report even after findings"
workflow_assert_artifact_step 'Save duplication report' 'logs/code-quality/code-dupes.txt' 'inputs.code-dupes-report'
_faulted_workflow="${_work}/lint-gates-no-report.yml"
sed '/- name: Save duplication report/,+6d' "${LANE}" > "${_faulted_workflow}"
t_assert_eq "False" "$(LANE="${_faulted_workflow}" _q "any(V.value(s,'name') == 'Save duplication report' for s in steps)")" \
  "the upload assertion must fail if the step is deleted"

t_summary
