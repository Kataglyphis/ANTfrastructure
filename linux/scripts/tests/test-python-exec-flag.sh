#!/usr/bin/env bash
# verify_python_exec_flag.py: git's executable flag against the #! line, on every host. See docs/gate-operations.md#proving-a-gate-can-go-red
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare WORK
t_fixture_workspace_init WORK REPO_ROOT || exit 1
SCRIPTS="${REPO_ROOT}/linux/scripts"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="${WORK}"
PLAIN=100644 EXECUTABLE=100755
SHEBANG='#!/usr/bin/env python3'

REPO="" OUT="" rc=0
_repo() { REPO="${WORK}/$1"; git init -q -b develop "${REPO}"; }
# <mode> <path> <first line>: into the index alone, so no file system can answer for it.
_track() {
  local blob
  blob="$(printf '%s\nprint("ok")\n' "$3" | git -C "${REPO}" hash-object -w --stdin)"
  git -C "${REPO}" update-index --add --cacheinfo "$1,${blob},$2"
}
_grade() {
  # shellcheck disable=SC2086  # PREFLIGHT_PYTHON may be a command line
  t_capture_command OUT rc ${PREFLIGHT_PYTHON:-python3} "${SCRIPTS}/verify_python_exec_flag.py" --root "${REPO}"
}

t_case "a #! line without the flag fails and names the file and the repair"
_repo missing
_track "${PLAIN}" tools/run.py "${SHEBANG}"
_grade
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "tools/run.py has a #! line but no executable flag"
t_assert_contains "${OUT}" "git update-index --chmod=+x tools/run.py"

t_case "a file name with a space is quoted, and the printed command repairs it"
_repo space
printf '%s\n' "${SHEBANG}" > "${REPO}/run me.py"
_track "${PLAIN}" "run me.py" "${SHEBANG}"
_grade
t_assert_eq "1" "${rc}" "${OUT}"
_fix="$(printf '%s\n' "${OUT}" | sed -n 's/^    git /git /p')"
t_assert_eq "git update-index --chmod=+x 'run me.py'" "${_fix}"
(cd "${REPO}" && eval "${_fix}")
_grade
t_assert_eq "0" "${rc}" "${OUT}"

t_case "a name outside the output's code page is printed as git holds it"
_repo code-page
_name="$(printf '\346\227\245.py')"
_track "${PLAIN}" "${_name}" "${SHEBANG}"
PYTHONIOENCODING=cp1252 _grade
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "git update-index --chmod=+x '${_name}'"

t_case "the flag without a #! line fails too"
_repo reverse
_track "${EXECUTABLE}" module.py 'import os'
_grade
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "git update-index --chmod=-x module.py"

t_case "a right flag, a file without a #! line and a file that is no Python pass"
_repo right
_track "${EXECUTABLE}" run.py "${SHEBANG}"
_track "${PLAIN}" module.py 'import os'
_track "${PLAIN}" late.py $'import os\n#!/usr/bin/env python3'
_track "${PLAIN}" run.sh '#!/usr/bin/env bash'
_grade
t_assert_eq "0" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "3 Python file(s) graded" "a count of zero would be green over nothing"

t_case "a root without Python files passes, and a symlink is a path, not a program"
_repo empty
_track "${PLAIN}" README.md 'text'
_grade
t_assert_eq "0" "${rc}" "${OUT}"
_track 120000 link.py '#!target'
_grade
t_assert_eq "0" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "0 Python file(s) graded"

t_case "a file staged as deleted is not read, though it is still on disk"
_repo deleted
printf '%s\n' "${SHEBANG}" > "${REPO}/gone.py"
_track "${PLAIN}" gone.py "${SHEBANG}"
_grade
t_assert_eq "1" "${rc}" "${OUT}"
git -C "${REPO}" rm -qf --cached gone.py
t_assert_ok test -f "${REPO}/gone.py"
_grade
t_assert_eq "0" "${rc}" "${OUT}"

t_case "git add -N holds no content to judge, and the real add is graded"
_repo pending
# git apply -N takes the mode from the patch, so Windows holds the flag here too.
printf '%s\n' 'diff --git a/tools/new.py b/tools/new.py' 'new file mode 100755' '--- /dev/null' '+++ b/tools/new.py' \
  '@@ -0,0 +1 @@' '+import os' | git -C "${REPO}" apply -N
t_assert_eq "${EXECUTABLE}" "$(git -C "${REPO}" ls-files -s | cut -d' ' -f1)" "the fixture's entry holds the flag"
_grade
t_assert_eq "0" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "0 Python file(s) graded"
REPO="${REPO}/tools"
_grade
t_assert_eq "0" "${rc}" "a root below the checkout's top: ${OUT}"
git -C "${REPO}" add new.py
git -C "${REPO}" update-index --chmod=+x new.py
_grade
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "new.py has the executable flag but no #! line"

t_case "a root that is no git checkout exits 2, never green, and so does one that is missing"
REPO="${WORK}/plain"; mkdir -p "${REPO}"
_grade
t_assert_eq "2" "${rc}" "${OUT}"
REPO="${WORK}/missing-root"
_grade
t_assert_eq "2" "${rc}" "${OUT}"

# The aggregator's ruff gate with a lint-python.sh of a chosen verdict, so a red here can only be the flag's.
_hub="${WORK}/hub/linux/scripts"
mkdir -p "${_hub}"
cp "${SCRIPTS}/verify_python_exec_flag.py" "${SCRIPTS}/verify_blob_eol.py" "${_hub}/"
printf 'exit 0\n' > "${_hub}/lint-python.sh"
# shellcheck source=../run-lint-gates.sh
source "${SCRIPTS}/run-lint-gates.sh"
_LINT_GATES_DIR="${_hub}"
# <excluded directory>...
_ruff_gate() {
  _LINT_GATES_ROOT="${REPO}" _LINT_GATES_EXCLUDE=("$@")
  t_capture_command OUT rc _lint_gates_python
}

t_case "the consumer ruff gate fails on a wrong flag that Ruff itself did not report"
_repo consumer
_track "${PLAIN}" app.py "${SHEBANG}"
_ruff_gate third_party
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "app.py has a #! line but no executable flag"

t_case "an excluded directory stays out of it, as for Ruff"
_repo vendored
_track "${EXECUTABLE}" app.py "${SHEBANG}"
_track "${PLAIN}" third_party/lib/tool.py "${SHEBANG}"
_track "${PLAIN}" vendor/tool.py "${SHEBANG}"
_ruff_gate third_party vendor
t_assert_eq "0" "${rc}" "${OUT}"
_ruff_gate third_party
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "vendor/tool.py has a #! line"

t_case "a consumer with only shell scripts passes"
_repo shell-only
_track "${EXECUTABLE}" run.sh '#!/usr/bin/env bash'
_ruff_gate third_party
t_assert_eq "0" "${rc}" "${OUT}"

t_case "right flags do not clear a finding of lint-python.sh"
printf 'exit 1\n' > "${_hub}/lint-python.sh"
_repo ruff-red
_track "${EXECUTABLE}" app.py "${SHEBANG}"
_ruff_gate third_party
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "1 Python file(s) graded"

t_summary
