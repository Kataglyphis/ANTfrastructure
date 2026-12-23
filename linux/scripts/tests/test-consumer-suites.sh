#!/usr/bin/env bash
# run-tests.sh --root over fixture repositories: which script suites of a consumer run, and what fails the run.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/lib/suite-inventory.sh linux/scripts/lib-ordered-jobs.sh
t_private_tmpdir

repo="$(t_mktemp -d)"
git -C "${repo}" init -q

# _track <path> <line>...: a tracked file of the fixture repository.
_track() {
  mkdir -p "$(dirname "${repo}/$1")"
  printf '%s\n' "${@:2}" > "${repo}/$1"
  git -C "${repo}" add -- "$1"
}
_drop() { git -C "${repo}" rm -q -f -- "$1"; }

# _run [VAR=VALUE...] -- [flag...]: out and rc of a run over the fixture, started elsewhere.
_run() {
  local -a vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  out="$(cd "${TMPDIR}" && env -u RUN_TESTS_TIER -u RUN_TESTS_ONLY "${vars[@]}" bash "${TESTS_DIR}/run-tests.sh" --root "${repo}" "${@:2}" 2>&1)"
  rc=$?
}

t_case "a repository without a script suite fails"
_track scripts/linux/tests/helper.sh 'echo helper'
_run --
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "No linux script test suites ran successfully (discovered: 0, skipped: 0)"

_track scripts/linux/tests/test-shell.sh 'echo "shell in ${PWD##*/}"; [ "${PWD}" = "'"${repo}"'" ]'
_track scripts/linux/tests/test-dash.py 'import sys; print("python isolated", sys.flags.isolated)'
_track scripts/windows/tests/test_underscore.py 'print("underscore")'
_track scripts/tests/test-shallow.sh 'echo shallow'
_track scripts/linux/test-tool.sh 'echo "a tool, no suite"'
_track scripts/linux/ci/web.sh 'bash scripts/linux/tests/test-web.sh'
_track scripts/linux/tests/test-web.sh '# suite-runner: scripts/linux/ci/web.sh' 'echo web'
_track scripts/linux/tests/test-image.sh '# suite-lane-only: a tool only the image has' 'echo image'
printf 'echo untracked\n' > "${repo}/scripts/linux/tests/test-untracked.sh"

t_case "every tracked suite runs from the repository's root, by its interpreter; a tool, an untracked file and another runner's suite do not"
_run --
t_assert_eq 0 "${rc}" "${out}"
for _said in "shell in ${repo##*/}" "python isolated 1" underscore shallow; do t_assert_contains "${out}" "${_said}"; done
t_assert_eq "" "$(printf '%s\n' "${out}" | grep -xE 'a tool, no suite|untracked|web|image')"
t_assert_contains "${out}" "scripts/linux/tests/test-web.sh runs in scripts/linux/ci/web.sh"
t_assert_contains "${out}" "suite inventory: 4 run here, 1 elsewhere, 0 nowhere"

t_case "a suite that needs the image is left out by name, and --lane runs it"
t_assert_contains "${out}" "SKIPPED scripts/linux/tests/test-image.sh (the lane runs it: it needs a tool only the image has)"
_run -- --lane
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq image "$(printf '%s\n' "${out}" | grep -x image)"
t_assert_contains "${out}" "suite inventory: 5 run here, 1 elsewhere, 0 nowhere"

t_case "RUN_TESTS_ONLY picks here too, and the hub's range selector stays out of it"
_run RUN_TESTS_ONLY=test-shallow.sh RUN_TESTS_RANGE=no...range --
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "${out}" "All linux script test suites passed (1 suites"
t_assert_eq "" "$(printf '%s\n' "${out}" | grep selector)"

t_case "a red suite fails the run after the others ran"
_track scripts/linux/tests/test-a-red.sh 'exit 3'
_run --
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "1 suite(s) failed: test-a-red.sh"
t_assert_contains "${out}" shallow
_drop scripts/linux/tests/test-a-red.sh

t_case "a Python suite that never starts its tests fails the run, and with a __main__ block it runs"
for _def in 'def test_one(): pass' 'class T(unittest.TestCase):
    async def test_one(self): pass'; do
  _track scripts/linux/tests/test-idle.py 'import unittest' "${_def}"
  _run --
  t_assert_eq 1 "${rc}"
  t_assert_contains "${out}" "RUNS NO TEST scripts/linux/tests/test-idle.py"
done
_track scripts/linux/tests/test-idle.py 'def test_one(): print("one ran")' 'if __name__ == "__main__": test_one()'
_run --
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "${out}" "one ran"
_drop scripts/linux/tests/test-idle.py

t_case "a runner that does not name its suite back, or does not exist, fails the run after the suites ran"
for _runner in 'bash scripts/linux/tests/test-renamed.sh' ''; do
  _drop scripts/linux/ci/web.sh
  [ -z "${_runner}" ] || _track scripts/linux/ci/web.sh "${_runner}"
  _run --
  t_assert_eq 1 "${rc}"
  t_assert_contains "${out}" "UNREFERENCED scripts/linux/tests/test-web.sh (its runner scripts/linux/ci/web.sh does not name it)"
  t_assert_contains "${out}" "1 suite(s) failed: suite inventory"
  t_assert_contains "${out}" shallow
done

t_case "a folder without a git repository fails, never passes over nothing"
_plain="$(t_mktemp -d)"
out="$(GIT_CEILING_DIRECTORIES="$(dirname "${_plain}")" bash "${TESTS_DIR}/run-tests.sh" --root "${_plain}" 2>&1)"
t_assert_eq 1 "$?"
t_assert_contains "${out}" "1 suite(s) failed: suite inventory"

t_case "Git Bash hands the run to the CI image, with paths from the repository's root"
_track scripts/linux/run-in-container.sh 'printf "container: %s\n" "$*"'
mkdir -p "${repo}/hub/tests" "${TMPDIR}/bin"
cp "${TESTS_DIR}/run-tests.sh" "${TESTS_DIR}/meet.sh" "${repo}/hub/tests/"
cp "${TESTS_DIR}/../lib-ordered-jobs.sh" "${repo}/hub/"
printf '#!/usr/bin/env bash\necho MINGW64_NT\n' > "${TMPDIR}/bin/uname"
chmod +x "${TMPDIR}/bin/uname"
for _flag in '' ' --lane'; do
  # shellcheck disable=SC2086 # no flag is no argument
  t_assert_eq "container: bash hub/tests/run-tests.sh --root .${_flag}" \
    "$(PATH="${TMPDIR}/bin:${PATH}" bash "${repo}/hub/tests/run-tests.sh" --root "${repo}"${_flag} 2>&1)"
done

t_case "a missing repository and an unknown flag are usage errors"
t_assert_rc 2 bash "${TESTS_DIR}/run-tests.sh" --root "${repo}/gone"
t_assert_rc 2 bash "${TESTS_DIR}/run-tests.sh" --root
t_assert_rc 2 bash "${TESTS_DIR}/run-tests.sh" --root "${repo}" --all

t_summary
