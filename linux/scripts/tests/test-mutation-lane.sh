#!/usr/bin/env bash
# The Windows mutation lane: which recipes the Linux shards hand to windows-x64.yml, and that --windows-lane takes only those. Does not run the Windows job. See docs/mutation-gate.md#the-windows-lane
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
REPO="${TESTS_DIR%/linux/scripts/tests}"
PY="${PREFLIGHT_PYTHON:-python3}"

_work="$(t_mktemp -d)"
mkdir -p "${_work}/windows/scripts/tests"
# The marker is split so this suite is not read as one itself.
_marker="# mutation-gate: runs on the Windows ""lane"
printf '#requires -Version 7.0\n%s\n\nDescribe x { BeforeAll { } }\n' "${_marker}" > "${_work}/windows/scripts/tests/Lane.Tests.ps1"
printf '#requires -Version 7.0\nDescribe x { It y { } }\n' > "${_work}/windows/scripts/tests/Harness.Tests.ps1"
printf '#requires -Version 7.0\n  %s\n' "${_marker}" > "${_work}/windows/scripts/tests/Indented.Tests.ps1"

# _select <windows_lane> <on_windows> <suite...>: "here: ids | windows: ids" plus the lines the selection said.
_select() {
  "${PY}" - "${REPO}/docs/scripts" "${_work}" "$@" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from mutation_push import lane_selection

root, lane_flag, on_win, suites = sys.argv[2], sys.argv[3] == "1", sys.argv[4] == "1", sys.argv[5:]
entries = [{"id": f"e.{s}", "test": f"pwsh -NoProfile -File windows/scripts/tests/Invoke-Tests.ps1 -Only {s} -ResultFile r.json"} for s in suites]
said = []
here, windows = lane_selection(entries, root, lane_flag, on_win, said.append)
print("here: " + ",".join(e["id"] for e in here) + " | windows: " + ",".join(e["id"] for e in windows))
print("\n".join(said))
PY
}

t_case "off Windows, a marked suite's recipe goes to the Windows job and the rest stay, with the count"
out="$(_select 0 0 Lane.Tests.ps1 Harness.Tests.ps1)"
t_assert_contains "${out}" "here: e.Harness.Tests.ps1 | windows: e.Lane.Tests.ps1"
t_assert_contains "${out}" "delegated 1 entr(ies) to the Windows job, runs on the Windows lane:"

t_case "on Windows every recipe runs here, marked or not"
t_assert_contains "$(_select 0 1 Lane.Tests.ps1 Harness.Tests.ps1)" "here: e.Lane.Tests.ps1,e.Harness.Tests.ps1 | windows: "

t_case "--windows-lane takes only the marked recipes"
t_assert_contains "$(_select 1 1 Lane.Tests.ps1 Harness.Tests.ps1)" "here: e.Lane.Tests.ps1 | windows: "

t_case "a marked suite inside a comma-separated -Only list sends its recipe to the lane"
t_assert_contains "$(_select 0 0 Harness.Tests.ps1,Lane.Tests.ps1)" "here:  | windows: e.Harness.Tests.ps1,Lane.Tests.ps1"

t_case "an indented marker is not the marker"
t_assert_contains "$(_select 0 0 Indented.Tests.ps1)" "here: e.Indented.Tests.ps1 | windows: "

t_case "verify_mutations refuses --windows-lane off Windows, before it selects anything"
t_needs "a POSIX Python, where --windows-lane is refused" t_posix_python
out="$(cd "${REPO}" && "${PY}" docs/scripts/verify_mutations.py --windows-lane 2>&1)"; rc=$?
t_assert_eq "2" "${rc}"
t_assert_contains "${out}" "--windows-lane runs Pester and Win32 suites, which need a Windows host"

t_case "on Linux the real gate hands a marked recipe to the Windows job: its red suite never runs, and the count is named"
t_needs "a POSIX Python, which delegates the lane" t_posix_python
mkdir -p "${_work}/docs/scripts"
echo 'GUARD=on' > "${_work}/guard.sh"
# The suite is red unmutated, so a run of it here would fail the gate.
printf '%s\nexit 1\n' "${_marker}" > "${_work}/windows/scripts/tests/Red.Tests.ps1"
printf '[{"id":"lane.red","target":"guard.sh","find":"GUARD=on","replace":"GUARD=off","test":"pwsh -NoProfile -File windows/scripts/tests/Invoke-Tests.ps1 -Only Red.Tests.ps1 -ResultFile r.json","why":"probe"}]\n' > "${_work}/docs/scripts/mutations.json"
out="$("${PY}" "${REPO}/docs/scripts/verify_mutations.py" --root "${_work}" --manifest "${_work}/docs/scripts/mutations.json" --in-place 2>&1)"; rc=$?
t_assert_eq "0" "${rc}" "${out}"
t_assert_contains "${out}" "delegated 1 entr(ies) to the Windows job, runs on the Windows lane:"
t_assert_contains "${out}" "1 delegated to CI"

t_summary
