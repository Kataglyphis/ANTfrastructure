#!/usr/bin/env bash
# --print-scope over real git ranges: selected, prose, core, unknown and a failed diff; not covered: GitHub reading the outputs. See docs/mutation-gate.md#the-pull-request-check
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
REPO="${TESTS_DIR%/linux/scripts/tests}"

_r="$(t_mktemp -d)"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_CONFIG_GLOBAL=/dev/null
# The hub's gate against the fixture's history and manifest, as a consumer's CI calls it.
_scope() {
  python3 "${REPO}/docs/scripts/verify_mutations.py" --root "${_r}" --manifest "${_r}/docs/scripts/mutations.json" \
    --push-range "${1:-HEAD~1...HEAD}" --print-scope 2>&1
}

# _put <path> <line> [>>]: write, or with >> append, one line under the fixture root.
_put() {
  mkdir -p "$(dirname "${_r}/$1")"
  if [ "${3:-}" = ">>" ]; then printf '%s\n' "$2" >> "${_r}/$1"; else printf '%s\n' "$2" > "${_r}/$1"; fi
}
# _change <path> <line>: one commit that appends the line to the path.
_change() {
  _put "$1" "$2" ">>"
  git -C "${_r}" add -A
  git -C "${_r}" commit -qm "$1"
}

git -C "${_r}" init -q -b develop
_put plain.sh 'GUARD=on'
mkdir -p "${_r}/docs/scripts"
_put windows/scripts/tests/Lane.Tests.ps1 'Describe x {}'
# Two recipes on one target: a plain suite, and a Windows suite the command passes to -Only.
python3 -c 'import json, sys
cmds = {"probe.plain": "bash plain-test.sh", "probe.lane": "pwsh windows/scripts/tests/Invoke-Tests.ps1 -Only Lane.Tests.ps1"}
rows = [dict(id=k, target="plain.sh", find="GUARD=on", replace=k, test=v, why="probe") for k, v in cmds.items()]
open(sys.argv[1], "w").write(json.dumps(rows))' "${_r}/docs/scripts/mutations.json"
_change base.txt 'base'

t_case "a target change selects its entries and leaves the shards out"
_change plain.sh '# edit'
_out="$(_scope)"
t_assert_contains "${_out}" "scope=selected"
t_assert_contains "${_out}" "selected=2"
t_assert_contains "${_out}" "selection_sha256=$(printf 'probe.lane\nprobe.plain' | sha256sum | cut -d' ' -f1)" "a proof receipt binds its run to the sorted ids"

t_case "a Windows suite passed to -Only is part of the test command"
_change windows/scripts/tests/Lane.Tests.ps1 '# edit'
_out="$(_scope)"
t_assert_contains "${_out}" "scope=selected" "the -Only name maps the suite to its entry"
t_assert_contains "${_out}" "selected=1"
t_assert_contains "${_out}" "selection_sha256=$(printf 'probe.lane' | sha256sum | cut -d' ' -f1)"

t_case "prose selects nothing and stays selected"
_change docs/img/flow.svg '<svg/>'
_change README.md 'text'
_out="$(_scope HEAD~2...HEAD)"
t_assert_contains "${_out}" "scope=selected"
t_assert_contains "${_out}" "selected=0"
t_assert_contains "${_out}" "reason=every changed path maps to its entries" "prose is no unknown path"

_members=(.github/workflows/ci.yml linux/scripts/tests/fixtures/case/data.json windows/scripts/tests/Other.Tests.ps1 deploy/compose.yaml)
t_case "a workflow, fixture, Pester suite or compose file no recipe reads selects nothing"
for _m in "${_members[@]}"; do _change "${_m}" 'v1'; done
_out="$(_scope HEAD~4...HEAD)"
t_assert_contains "${_out}" "scope=selected" "${_out}"
t_assert_contains "${_out}" "selected=0"
t_assert_contains "${_out}" "reason=every changed path maps to its entries"

t_case "once a recipe reads a member, by file name or a longer path, it is an unknown path again"
_put plain-test.sh 'grep -q v1 fixtures/case/data.json .github/workflows/ci.yml compose.yaml'
_put windows/scripts/tests/Lane.Tests.ps1 '. "$PSScriptRoot/Other.Tests.ps1"'
git -C "${_r}" add -A
git -C "${_r}" commit -qm readers
for _m in "${_members[@]}"; do _change "${_m}" 'v2'; done
_out="$(_scope HEAD~4...HEAD)"
t_assert_contains "${_out}" "scope=selected"
t_assert_contains "${_out}" "unknown path .github/workflows/ci.yml: a recipe reads this workflow" "named whole by a suite a command names"
t_assert_contains "${_out}" "unknown path linux/scripts/tests/fixtures/case/data.json: a recipe reads this test fixture" "named by its trailing parts"
t_assert_contains "${_out}" "unknown path windows/scripts/tests/Other.Tests.ps1: a recipe reads this Pester suite" "read by a suite passed to -Only"
t_assert_contains "${_out}" "unknown path deploy/compose.yaml: a recipe reads this compose file"

t_case "a fixture that only a helper beside the suite names is read too"
_put plain-test.sh 'source "${TESTS_DIR}/plain-fixture.sh"'
_put plain-fixture.sh 'grep -q v1 fixtures/case/helper.json'
git -C "${_r}" add -A
git -C "${_r}" commit -qm helper
_change linux/scripts/tests/fixtures/case/helper.json 'v1'
t_assert_contains "$(_scope)" "unknown path linux/scripts/tests/fixtures/case/helper.json: a recipe reads this test fixture"

t_case "a path no entry names waits for the nightly run, and CI says which"
_change config/settings.toml 'x'
_out="$(_scope)"
t_assert_contains "${_out}" "scope=selected"
t_assert_contains "${_out}" "selected=0"
t_assert_contains "${_out}" "reason=unknown path config/settings.toml: no entry's target or test command names it"

t_case "docs/scripts holds code and data, so a file there is not prose"
_change docs/scripts/table.json '{}'
t_assert_contains "$(_scope)" "unknown path docs/scripts/table.json"

t_case "a core file fails open, though it also selects nothing by name"
_change docs/scripts/mutation_push.py '# edit'
_out="$(_scope)"
t_assert_contains "${_out}" "scope=full"
t_assert_contains "${_out}" "selected=2" "full means every entry"
t_assert_contains "${_out}" "selection_sha256=$(printf '' | sha256sum | cut -d' ' -f1)" "the digest names what --push-range runs, not the shards"
t_assert_contains "${_out}" "reason=core file docs/scripts/mutation_push.py"
_change linux/scripts/tests/test-harness.sh '# edit'
t_assert_contains "$(_scope)" "reason=core file linux/scripts/tests/test-harness.sh"

t_case "a recipe edit is a selection, not an unknown path"
sed -i 's/"replace": "probe.plain"/"replace": "gone"/' "${_r}/docs/scripts/mutations.json"
git -C "${_r}" commit -qam recipe
_out="$(_scope)"
t_assert_contains "${_out}" "scope=selected"
t_assert_contains "${_out}" "selected=1"
t_assert_contains "${_out}" "reason=every changed path maps to its entries"

t_case "a failed diff prints scope=full in CI, while the hook's run still refuses it"
_out="$(_scope nosuchref...HEAD)"; _rc=$?
t_assert_eq "0" "${_rc}" "${_out}"
t_assert_contains "${_out}" "scope=full"
t_assert_contains "${_out}" "reason=selection failed: git diff"
t_assert_eq "2" "$(t_rc python3 "${REPO}/docs/scripts/verify_mutations.py" --root "${_r}" --manifest "${_r}/docs/scripts/mutations.json" \
  --push-range nosuchref...HEAD)" "a failed diff is not an empty push"
t_assert_eq "2" "$(t_rc python3 "${REPO}/docs/scripts/verify_mutations.py" --print-scope)" "--print-scope without a range has nothing to scope"

t_summary
