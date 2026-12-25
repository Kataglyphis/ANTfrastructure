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

_q "run_blocks('lint-gates')" | tr -d '\r' > "${_work}/step.sh"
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

t_case "the workflow uploads the caller duplication report even after findings"
workflow_assert_artifact_step 'Save duplication report' 'logs/code-quality/code-dupes.txt' 'inputs.code-dupes-report'
_faulted_workflow="${_work}/lint-gates-no-report.yml"
sed '/- name: Save duplication report/,+6d' "${LANE}" > "${_faulted_workflow}"
t_assert_eq "False" "$(LANE="${_faulted_workflow}" _q "any(V.value(s,'name') == 'Save duplication report' for s in steps)")" \
  "the upload assertion must fail if the step is deleted"

t_summary
