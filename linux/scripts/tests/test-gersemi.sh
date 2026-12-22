#!/usr/bin/env bash
# Tests for check_gersemi, the inline preflight gate over the repo's own CMake files, and the rewrite it asks for.
set -u
# test-deps: .gersemirc quality/gersemi/*
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/preflight-gate-fixture.sh
source "${TESTS_DIR}/preflight-gate-fixture.sh"
declare WORK
preflight_gate_fixture_init WORK check_gersemi || exit 1
t_skip_unless "a gersemi wheel for this CPU" test "$(uname -m)" != riscv64

# One tree, one venv: the first run provisions gersemi via uv, later ones reuse it.
TREE="${WORK}/tree"
VENV="${TREE}/logs/tools/gersemi-linux"
FIXTURE="${TREE}/cmake/Fixture.cmake"
preflight_gate_fixture_formatter "${TREE}" gersemi || exit 1
cp "${REPO_ROOT}/.gersemirc" "${TREE}/.gersemirc"

# Two lines in the body: gersemi keeps an empty line between them, and drops one at either end.
CLEAN=$'function(fixture_fn)\n  message(STATUS "ok")\n  return()\nendfunction()\n'
_clean() { printf '%s' "${CLEAN}" > "${FIXTURE}"; }
_drift() { _clean; printf 'set(_drift    "badly"     "spaced")\n' >> "${FIXTURE}"; }

OUT=""; rc=0
_guard() { preflight_gate_fixture_run OUT rc "${TREE}"; }
# <folder> <argument>...: the runner the gate's error names, from that folder.
_run() {
  bash -c 'cd "$1" && source "$2/linux/scripts/lib/code-quality.sh" && CODE_QUALITY_VENV_DIR="$3" && code_quality_ensure_gersemi && code_quality_run_gersemi "${@:4}"' \
    _ "$1" "${TREE}" "${VENV}" "${@:2}"
}
# <dir> <command> <script body>: a stub first on PATH.
_stub() {
  mkdir -p "$1"
  printf '#!/usr/bin/env bash\n%s\n' "$3" > "$1/$2"
  chmod +x "$1/$2"
}
# The locked gersemi a host may have would answer before the bootstrap does.
_stub "${WORK}/none" gersemi 'exit 1'
PATH="${WORK}/none:${PATH}"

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

# <name>|<line end>|<file start>: gersemi alone passes each. printf makes the bytes, as Git Bash drops a CR from an array literal.
printf '%s' "${CLEAN}" > "${WORK}/clean"
for odd in 'CR LF|\r\n|' 'CR CR LF|\r\r\n|' 'a lone CR|\r|' 'a BOM|\n|\xef\xbb\xbf'; do
  IFS='|' read -r name end start <<< "${odd}"
  t_case "${name} is drift, the rewrite repairs it, and the gate then passes"
  printf '%bfunction(fixture_fn)%b  message(STATUS "ok")%b  return()%bendfunction()\n' "${start}" "${end}" "${end}" "${end}" > "${FIXTURE}"
  _guard
  t_assert_eq "1" "${rc}" "output was: ${OUT}"
  t_assert_contains "${OUT}" "CR line endings or a BOM: ./cmake/Fixture.cmake"
  t_assert_ok _run "${TREE}" cmake/Fixture.cmake
  t_assert_ok cmp "${WORK}/clean" "${FIXTURE}"
  _guard
  t_assert_eq "0" "${rc}" "output was: ${OUT}"
done

t_case "the rewrite formats a CR LF file too"
printf 'set(_drift    "badly"     "spaced")\r\n' > "${FIXTURE}"
t_assert_ok _run "${TREE}" cmake/Fixture.cmake
t_assert_eq 'set(_drift "badly" "spaced")' "$(cat "${FIXTURE}")"

t_case "an earlier green gives no verdict: a drifted file with its old size and time is red"
_clean
_guard
t_assert_eq "0" "${rc}" "output was: ${OUT}"
touch -r "${FIXTURE}" "${WORK}/time"
printf '%s' "${CLEAN/  message(/message(  }" > "${FIXTURE}"
touch -r "${WORK}/time" "${FIXTURE}"
t_assert_eq "${#CLEAN}" "$(wc -c < "${FIXTURE}" | tr -d ' ')" "the drift must keep the size"
_guard
t_assert_eq "1" "${rc}" "output was: ${OUT}"

t_case "a run from a subfolder finds no .gersemirc there and gives no verdict"
_clean
t_assert_fails _run "${TREE}/cmake" --check Fixture.cmake
t_assert_contains "$(_run "${TREE}/cmake" --check Fixture.cmake 2>&1)" ".gersemirc"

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
t_assert_contains "${OUT}" " --check --warnings-as-errors --config .gersemirc -- ./cmake/Fixture.cmake"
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
