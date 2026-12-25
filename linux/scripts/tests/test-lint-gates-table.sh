#!/usr/bin/env bash
# The [lint-gates] table of quality-report.toml, from the file to the switches of run-lint-gates.sh; no gate runs here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
{ read -r ROOT; read -r _repo; } < <(t_suite_init)
unset WORKFLOW_CONVENTIONS_GATE
git -C "${_repo}" init -q

# <toml line>...: the repository's quality-report.toml holds these lines and no others.
_config() { printf '%s\n' "$@" > "${_repo}/quality-report.toml"; }

# [flag]...: what a call of the aggregator holds that repository to, without running a gate.
_held() {
  bash -c 'source "$1"; shift; _lint_gates_parse_args "$@"
    echo "held: ratchets=${_LINT_GATES_RATCHETS} agents-drift=${_LINT_GATES_AGENTS_DRIFT} code-dupes=${_LINT_GATES_CODE_DUPES} allow-empty-shell=${_LINT_GATES_ALLOW_EMPTY_SHELL} exclude=${_LINT_GATES_EXCLUDE[*]} conventions=${WORKFLOW_CONVENTIONS_GATE:-}"' \
    _ "${ROOT}/linux/scripts/run-lint-gates.sh" "${_repo}" "$@" 2>&1
}
_BARE="held: ratchets=0 agents-drift=0 code-dupes=0 allow-empty-shell=0 exclude=third_party conventions="
_FULL="held: ratchets=1 agents-drift=1 code-dupes=1 allow-empty-shell=1 exclude=third_party vendor conventions=sha-pin,permissions"
_full_table() {
  _config 'schema_version = 1' '[lint-gates]' 'ratchets = true' 'agents-drift = true' 'code-dupes = true' \
    'allow-empty-shell = true' 'exclude = ["third_party", "vendor"]' 'workflow-conventions = ["sha-pin", "permissions"]'
}
_full_table

t_case "a call without flags is held to every key of the table, and says so"
_out="$(_held)"
t_assert_contains "${_out}" "${_FULL}"
t_assert_contains "${_out}" "quality-report.toml [lint-gates]: --ratchets --agents-drift --code-dupes --allow-empty-shell exclude=third_party exclude=vendor workflow-conventions=sha-pin,permissions"

t_case "--staged, --index and --code-dupes-report choose a run and leave the table in force"
t_assert_contains "$(_held --staged --index .git/index --code-dupes-report)" "${_FULL}" \
  "the commit hook passes the first two, and the reusable lane the third"

t_case "a flag of the call's own replaces the table whole, as before there was one"
for _row in "--ratchets|ratchets=0|ratchets=1" "--agents-drift|agents-drift=0|agents-drift=1" "--code-dupes|code-dupes=0|code-dupes=1" \
  "--allow-empty-shell|allow-empty-shell=0|allow-empty-shell=1" "--exclude vendor|third_party|vendor"; do
  IFS='|' read -r _flag _from _to <<< "${_row}"
  # shellcheck disable=SC2086  # --exclude carries its value in the same row
  _out="$(_held ${_flag})"
  t_assert_contains "${_out}" "${_BARE/"${_from}"/"${_to}"}" "${_flag}"
  t_assert_contains "${_out}" "[lint-gates] is not read" "a table that counts for nothing must not go unsaid"
done

t_case "a WORKFLOW_CONVENTIONS_GATE from outside stays, and an empty one does not hide the table's"
t_assert_contains "$(WORKFLOW_CONVENTIONS_GATE=0 _held)" "conventions=0"
t_assert_contains "$(WORKFLOW_CONVENTIONS_GATE="" _held)" "conventions=sha-pin,permissions" \
  "the reusable lane always sets the variable, empty for most callers"

t_case "with a table a dead interpreter stops the run; without one no Python is asked for"
t_assert_eq 2 "$(PREFLIGHT_PYTHON=/nonexistent/python t_rc _held)"
t_assert_contains "$(PREFLIGHT_PYTHON=/nonexistent/python _held)" "Set PREFLIGHT_PYTHON"
_config '# [lint-gates]' 'linter = "ruff"' 'pages = [' '  "lint.md",' ']' '[[metric]]' 'name = "lint-gates"'
t_assert_eq "${_BARE}" "$(PREFLIGHT_PYTHON=/nonexistent/python _held)" \
  "a commit hook on a host without Python passed before there was a table, and no other line may read as one"

# <want in the message> <toml line>...: a table the aggregator could only misread stops the run before a gate.
_refused() {
  local want="$1"
  shift
  _config "$@"
  t_assert_rc 2 _held
  t_assert_contains "$(_held)" "${want}" "$*"
}

t_case "a misspelled key or a value of the wrong kind stops the run, since it would switch a gate off in silence"
_refused "cannot take rachets = True; it knows ratchets, agents-drift, code-dupes, allow-empty-shell" '[lint-gates]' 'rachets = true'
_refused "cannot take ratchets = 'yes'" '[lint-gates]' 'ratchets = "yes"'
_refused "cannot take ratchets = 1" '[lint-gates]' 'ratchets = 1'
_refused "cannot take exclude = 'vendor'" '[lint-gates]' 'exclude = "vendor"'
_refused "cannot take exclude = []" '[lint-gates]' 'exclude = []'
_refused "cannot take exclude = ['third_party/Vendored']" '[lint-gates]' 'exclude = ["third_party/Vendored"]'
_refused "cannot take workflow-conventions = ['sha-pin,permissions']" '[lint-gates]' 'workflow-conventions = ["sha-pin,permissions"]'
_refused "cannot take workflow-conventions = [1]" '[lint-gates]' 'workflow-conventions = [1]'

t_case "a table by another name or shape stops the run too"
_refused "the table is [lint-gates], not [lint_gates]" '[lint_gates]' 'ratchets = true'
_refused "the table is [lint-gates], not [Lint-Gates]" '[Lint-Gates]' 'ratchets = true'
_refused "the table is [lint-gates], not [lintgates]" 'lintgates = { ratchets = true }'
_refused "the table is [lint-gates], not [lint-gate]" "['lint-gate']" 'ratchets = true'
_refused "the table is [lint-gates], not [lint]" '[lint.gates]' 'ratchets = true'
_refused "lint-gates must be one table" '[[lint-gates]]' 'ratchets = true'
_refused "quality-report.toml is malformed" '[lint-gates' 'ratchets = true'
_refused "schema_version must be 1" 'schema_version = 2' '[lint-gates]' 'ratchets = true'

t_case "every way TOML can write the table is the table, and one that turns nothing on leaves the defaults"
for _table in '  ["lint-gates"]' "[ 'lint-gates' ]"; do
  _config 'linter = "ruff"' "${_table}" 'ratchets = true'
  t_assert_contains "$(_held)" "ratchets=1 agents-drift=0" "${_table}"
done
for _table in 'lint-gates.ratchets = true' "'lint-gates'.ratchets = true" "'lint-gates' = { ratchets = true }"; do
  _config "${_table}"
  t_assert_contains "$(_held)" "ratchets=1 agents-drift=0" "${_table}"
done
_config '[lint-gates]' 'ratchets = false'
t_assert_eq "${_BARE}" "$(_held)"

t_summary
