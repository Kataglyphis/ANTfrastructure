#!/usr/bin/env bash
# lint-dockerfiles.sh --staged, the pre-commit hook's call: which Dockerfiles a staged list lints. See docs/mutation-gate.md#the-pre-commit-hooks-cost-budget
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/Dockerfile* windows/Dockerfile*
LINTER="$(cd "${TESTS_DIR}/.." && pwd)/lint-dockerfiles.sh"
_work="$(t_mktemp -d)"
mkdir -p "${_work}/bin"
# A hadolint on PATH at the pin wins the bootstrap; this one logs the file it grades (its last argument) and exits HADOLINT_TEST_RC.
_pin="$(sed -n 's/^HADOLINT_VERSION=v//p' "${TESTS_DIR}/../01-core/tool-pins.env" | tr -d '\r')"
printf '%s\n' '#!/bin/sh' "case \"\$1\" in --version) echo 'Haskell Dockerfile Linter ${_pin}' ;;" '*) for f; do :; done; echo "$f" >> "$HADOLINT_TEST_LOG"; exit "${HADOLINT_TEST_RC:-0}" ;; esac' \
  > "${_work}/bin/hadolint"
chmod +x "${_work}/bin/hadolint"
_LOG="${_work}/hadolint.txt"

# _staged <path>...: lint-dockerfiles.sh --staged over a list of those paths; output in _out, status in _rc.
_staged() {
  printf '%s\n' "$@" > "${_work}/staged.txt"
  : > "${_LOG}"
  _out="$(PATH="${_work}/bin:${PATH}" HADOLINT_TEST_LOG="${_LOG}" LINT_DOCKERFILES_BUILD_CHECK=0 \
    bash "${LINTER}" --staged "${_work}/staged.txt" 2>&1)"
  _rc=$?
}
_linted() { grep -c . "${_LOG}"; }

_section_select() {
  t_case "no staged Dockerfile and no gate input: nothing is linted, and that passes"
  _staged README.md linux/scripts/preflight.sh
  t_assert_eq 0 "${_rc}" "a commit without a Dockerfile pays nothing"
  t_assert_eq 0 "$(_linted)" "hadolint is not run"
  t_assert_contains "${_out}" "no staged Dockerfile"

  t_case "a staged Dockerfile of the gate's set is linted, and only it"
  _staged README.md windows/Dockerfile.toolchain-builder
  t_assert_eq 0 "${_rc}"
  t_assert_eq "windows/Dockerfile.toolchain-builder" "$(cat "${_LOG}")" "one file, the staged one"

  t_case "a Dockerfile outside the gate's set is not linted here either"
  _staged linux/llm-stack/tests/Dockerfile.fixture
  t_assert_eq 0 "$(_linted)" "the hook lints what preflight lints, no more"
}

_section_inputs() {
  local input
  for input in .hadolint.yaml linux/scripts/01-core/tool-pins.env linux/scripts/lint-dockerfiles.sh; do
    t_case "a staged ${input} lints the whole set"
    _staged "${input}"
    t_assert_eq 0 "${_rc}"
    t_assert_ok test "$(_linted)" -ge 20
  done
}

_section_verdict() {
  t_case "a hadolint finding on a staged Dockerfile fails"
  HADOLINT_TEST_RC=1 _staged windows/Dockerfile.toolchain-builder
  t_assert_eq 1 "${_rc}" "the hook must be able to stop the commit"
  t_assert_contains "${_out}" "FAIL: windows/Dockerfile.toolchain-builder"

  t_case "--staged refuses a root and an unreadable list"
  git init -q "${_work}/root"
  t_assert_eq 1 "$(t_rc bash "${LINTER}" --root "${_work}/root" --staged "${_work}/staged.txt")" "the hook lints the hub only"
  t_assert_contains "$(t_out bash "${LINTER}" --root "${_work}/root" --staged "${_work}/staged.txt")" "no --root"
  t_assert_eq 1 "$(t_rc bash "${LINTER}" --staged "${_work}/missing.txt")" "a list that cannot be read is no empty commit"
}

_section_shell() {
  t_case "every Windows Dockerfile names PowerShell, since hadolint would read its RUN lines as sh"
  t_assert_eq "" "$(cd "${TESTS_DIR}/../../.." && grep -LxE '# hadolint shell=pwsh'$'\r''?' windows/Dockerfile windows/Dockerfile.*)" \
    "see docs/shell-and-container-gates.md"
}

t_sections _section_select _section_inputs _section_verdict _section_shell -- "$@"
t_summary
