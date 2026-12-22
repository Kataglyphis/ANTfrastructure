#!/usr/bin/env bash
# Tests for check_gersemi, the inline preflight gate over the repo's own CMake files, and the rewrite it asks for.
set -u
# test-deps: .gersemirc quality/gersemi/*
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/preflight-gate-fixture.sh
source "${TESTS_DIR}/preflight-gate-fixture.sh"
declare WORK
preflight_gate_fixture_init WORK check_gersemi || exit 1

# One tree, one venv: the first run provisions gersemi via uv, later ones reuse it.
TREE="${WORK}/tree"
VENV="${TREE}/logs/tools/gersemi-linux"
FIXTURE="${TREE}/cmake/Fixture.cmake"
preflight_gate_fixture_formatter "${TREE}" gersemi || exit 1
cp "${REPO_ROOT}/.gersemirc" "${TREE}/.gersemirc"

_clean() { printf 'function(fixture_fn)\n  message(STATUS "ok")\nendfunction()\n' > "${FIXTURE}"; }
_drift() { _clean; printf 'set(_drift    "badly"     "spaced")\n' >> "${FIXTURE}"; }
_crlf() { printf 'function(fixture_fn)\r\n  message(STATUS "ok")\r\nendfunction()\r\n' > "${FIXTURE}"; }

OUT=""; rc=0
_guard() { preflight_gate_fixture_run OUT rc "${TREE}"; }
# <dir> <command> <script body>: a stub first on PATH.
_stub() {
  mkdir -p "$1"
  printf '#!/usr/bin/env bash\n%s\n' "$3" > "$1/$2"
  chmod +x "$1/$2"
}

t_case "a well-formatted corpus passes, with gersemi from the locked project"
_clean
_guard
t_assert_eq "0" "${rc}" "clean fixture corpus must pass; output was: ${OUT}"
t_assert_contains "${OUT}" "checking 1 CMake file(s)" "the walk must report what it checked"
t_assert_contains "${OUT}" "gersemi not found. Preparing Python environment..." "the first run provisions the tool"

t_case "a mis-formatted file is red, named and left as it is"
_drift
_before="$(cat "${FIXTURE}")"
_guard
t_assert_eq "1" "${rc}" "printing is not enough; formatting drift must fail"
t_assert_contains "${OUT}" "Fixture.cmake would be reformatted" "the offender must be named"
t_assert_eq "${_before}" "$(cat "${FIXTURE}")" "--check must not rewrite"

t_case "CR line endings are drift, which gersemi alone passes"
_crlf
_guard
t_assert_eq "1" "${rc}" "output was: ${OUT}"
t_assert_contains "${OUT}" "CR line endings: ./cmake/Fixture.cmake"

t_case "the rewrite formats the file and gives it LF, and the gate then passes"
printf 'set(_drift    "badly"     "spaced")\r\n' >> "${FIXTURE}"
t_assert_ok bash -c 'cd "$1" && source linux/scripts/lib/code-quality.sh && CODE_QUALITY_VENV_DIR="$2" && code_quality_ensure_gersemi && code_quality_run_gersemi cmake/Fixture.cmake' _ "${TREE}" "${VENV}"
t_assert_eq 'set(_drift "badly" "spaced")' "$(tail -n 1 "${FIXTURE}")"
_guard
t_assert_eq "0" "${rc}" "output was: ${OUT}"

t_case "a missing .gersemirc is an error, never gersemi's own 80 columns"
mv "${TREE}/.gersemirc" "${WORK}/gersemirc.off"
_guard
t_assert_eq "1" "${rc}"
t_assert_eq "" "$(printf '%s\n' "${OUT}" | grep -F 'would be reformatted')" "no verdict without the config; output was: ${OUT}"

t_case "a misspelt key in .gersemirc is an error, not a warning over a green"
_clean
{ cat "${WORK}/gersemirc.off"; echo 'line_lenght: 90'; } > "${TREE}/.gersemirc"
_guard
t_assert_eq "1" "${rc}" "output was: ${OUT}"
t_assert_contains "${OUT}" "line_lenght"
mv "${WORK}/gersemirc.off" "${TREE}/.gersemirc"

t_case "another release on PATH gives no verdict: the locked one replaces it"
_stub "${WORK}/other" gersemi 'echo "gersemi 0.0.1"'
_drift
PATH="${WORK}/other:${PATH}" _guard
t_assert_eq "1" "${rc}" "output was: ${OUT}"
t_assert_contains "${OUT}" "would be reformatted"

t_case "the locked release on PATH is used as it is, without uv"
_pin="$(grep -o '[0-9][0-9.]*[0-9]"\]' "${TREE}/quality/gersemi/pyproject.toml" | tr -d '"]')"
_stub "${WORK}/locked" gersemi "echo 'gersemi ${_pin}'; echo \"ran \$*\""
_stub "${WORK}/locked" uv 'echo "uv was called"; exit 97'
PATH="${WORK}/locked:${PATH}" _guard
t_assert_eq "0" "${rc}" "output was: ${OUT}"
t_assert_contains "${OUT}" "ran --check --warnings-as-errors --config .gersemirc -- ./cmake/Fixture.cmake"
t_assert_eq "" "$(printf '%s\n' "${OUT}" | grep -F 'uv was called')"

t_case "a platform without a wheel is refused, never built from source"
# musl has no gersemi wheel; the shim asks the real uv for that platform and installs nothing.
_stub "${WORK}/musl" uv "[ \"\$1 \$2\" != 'pip install' ] || { shift 2; set -- pip install --dry-run --python-platform x86_64-unknown-linux-musl \"\$@\"; }
exec '$(command -v uv)' \"\$@\""
mv "${VENV}" "${WORK}/venv.off"
PATH="${WORK}/musl:${PATH}" _guard
t_assert_eq "1" "${rc}"
t_assert_contains "${OUT}" 'building from source is disabled for `gersemi`' "output was: ${OUT}"
rm -rf "${VENV}"
mv "${WORK}/venv.off" "${VENV}"

t_case "restoring the corpus goes green again"
_clean
_guard
t_assert_eq "0" "${rc}" "restored corpus must pass again; output was: ${OUT}"

t_case "an empty walk is a refusal, not a green"
rm "${FIXTURE}"
_guard
t_assert_eq "1" "${rc}" "zero files found must fail loud, not report green over nothing"
t_assert_contains "${OUT}" "would grade nothing" "the refusal must say the walk came back empty"

t_summary
