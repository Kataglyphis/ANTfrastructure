#!/usr/bin/env bash
# Tests for check_cmake_format, the inline preflight gate over the repo's own CMake files.
set -u
# test-deps: .cmake-format.yaml
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/preflight-gate-fixture.sh
source "${TESTS_DIR}/preflight-gate-fixture.sh"
declare WORK
preflight_gate_fixture_init WORK check_cmake_format || exit 1

# One tree, one venv: the first run provisions cmake-format via uv, later ones reuse it.
TREE="${WORK}/tree"
mkdir -p "${TREE}/cmake"
# Every file code-quality.sh sources, or each case below reads "No such file" instead.
for _m in lib/code-quality.sh lib/log-bootstrap.sh lib/cli-value-options.sh lib/cmakelang-py315.py 01-core/python_uv.sh 01-core/python-probe.sh 01-core/verified-script-install.sh 01-core/uv-image-overlay.sh 01-core/uv-lock-export.sh \
          01-core/logging.sh 01-core/tool-checks.sh; do
  install -D -m 0644 "${REPO_ROOT}/linux/scripts/${_m}" "${TREE}/linux/scripts/${_m}"
done
for _f in pyproject.toml uv.lock; do
  install -D -m 0644 "${REPO_ROOT}/quality/cmake-format/${_f}" "${TREE}/quality/cmake-format/${_f}"
done
cp "${REPO_ROOT}/.cmake-format.yaml" "${TREE}/.cmake-format.yaml"

_clean_corpus() {
  printf 'function(fixture_fn)\n  message(STATUS "ok")\nendfunction()\n' \
    > "${TREE}/cmake/Fixture.cmake"
}
_clean_corpus

OUT=""; rc=0
_guard() { preflight_gate_fixture_run OUT rc "${TREE}"; }


t_case "a well-formatted corpus passes (cmake-format bootstrapped via uv)"
_guard
t_assert_eq "0" "${rc}" "clean fixture corpus must pass; output was: ${OUT}"
t_assert_contains "${OUT}" "checking 1 CMake file(s)" "the walk must report what it checked"
t_assert_contains "${OUT}" "cmakelang-py315: " "the bootstrap runs the Python 3.15 lexer fix after the install"

t_case "a locked tool install preserves other content in the existing venv"
_vpy="${TREE}/logs/tools/cmake-format-linux/bin/python"; [ -x "${_vpy}" ] || _vpy="${TREE}/logs/tools/cmake-format-linux/Scripts/python.exe"
_site="$("${_vpy}" -I -c 'import sysconfig; print(sysconfig.get_path("purelib"))' | tr -d '\r')"
printf 'value = 1\n' > "${_site}/unrelated_fixture.py"
t_assert_ok bash -c 'source "$1/linux/scripts/01-core/python_uv.sh"; uv_pip_install_locked_project "$1/logs/tools/cmake-format-linux" "$1/quality/cmake-format"' _ "${TREE}"
t_assert_ok test -f "${_site}/unrelated_fixture.py"

t_case "a stale lock cannot install even when cmake-format was previously installed"
cp "${TREE}/quality/cmake-format/pyproject.toml" "${WORK}/project.orig"
sed -i 's/pyyaml==[^" ]*/pyyaml==0.0.0/' "${TREE}/quality/cmake-format/pyproject.toml"
t_assert_fails bash -c 'source "$1/linux/scripts/01-core/python_uv.sh"; uv_pip_install_locked_project "$1/logs/tools/cmake-format-linux" "$1/quality/cmake-format"' _ "${TREE}"
cp "${WORK}/project.orig" "${TREE}/quality/cmake-format/pyproject.toml"

# --force patches below 3.15 too, so every case after this one grades with the 3.15 lexer.
t_case "cmakelang-py315.py patches cmake-format's lexer once, and the verdicts stay those of re.Scanner"
_first_force="cmakelang-py315: patched "
if "${_vpy}" -I -c 'import sys; sys.exit(sys.version_info < (3, 15))'; then
  t_assert_contains "${OUT}" "cmakelang-py315: patched " "Python 3.15 bootstrap already applied the fix"
  _first_force="already patched"
fi
t_assert_contains "$("${_vpy}" -I "${TREE}/linux/scripts/lib/cmakelang-py315.py" --force 2>&1)" "${_first_force}"
t_assert_contains "$("${_vpy}" -I "${TREE}/linux/scripts/lib/cmakelang-py315.py" --force 2>&1)" "already patched"
_lex="$("${_vpy}" -I -c 'import cmakelang.lex as m; print(m.__file__)' | tr -d '\r')"
t_assert_eq "0" "$(grep -c 're\.Scanner(' "${_lex}")" "no call left that 3.15 refuses"
_guard
t_assert_eq "0" "${rc}" "the clean corpus still passes with the patched lexer; output was: ${OUT}"

t_case "a mis-formatted file is a red verdict naming the offender"
printf 'set(_drift    "badly"     "spaced")\n' >> "${TREE}/cmake/Fixture.cmake"
_guard
t_assert_eq "1" "${rc}" "printing is not enough; formatting drift must fail"
t_assert_contains "${OUT}" "Fixture.cmake" "the offender must be named"

t_case "CRLF line endings alone are drift (line_ending: unix is enforced)"
printf 'function(fixture_fn)\r\n  message(STATUS "ok")\r\nendfunction()\r\n' \
  > "${TREE}/cmake/Fixture.cmake"
_guard
t_assert_eq "1" "${rc}" "a CRLF-only deviation must fail --check, not slide through"

t_case "restoring the corpus goes green again"
_clean_corpus
_guard
t_assert_eq "0" "${rc}" "restored corpus must pass again; output was: ${OUT}"

t_case "an empty walk is a refusal, not a green"
rm "${TREE}/cmake/Fixture.cmake"
_guard
t_assert_eq "1" "${rc}" "zero files found must fail loud, not report green over nothing"
t_assert_contains "${OUT}" "would grade nothing" "the refusal must say the walk came back empty"

# Default exclusions: the hub's own prologue puts PUB_CACHE in the repo, so the hub must skip it.
source "${REPO_ROOT}/linux/scripts/lib/code-quality.sh"
_WALK="${WORK}/walk"
mkdir -p "${_WALK}/src" "${_WALK}/.pub-cache/hosted/fl_chart/example/linux" "${_WALK}/vendor"
: > "${_WALK}/src/CMakeLists.txt"
: > "${_WALK}/.pub-cache/hosted/fl_chart/example/linux/CMakeLists.txt"
: > "${_WALK}/vendor/Vendored.cmake"
_walk() (
  cd "${_WALK}" && CODE_QUALITY_CMAKE_SEARCH_ROOT=. code_quality_find_cmake_files | sort
)

t_case "the pub cache the hub's own prologue creates is excluded by default"
CODE_QUALITY_CMAKE_EXCLUDE_PATHS=()
_wout="$(_walk)"
t_assert_contains "${_wout}" "./src/CMakeLists.txt" "the repo's own file must still be walked"
t_assert_eq "" "$(printf '%s' "${_wout}" | grep -F '.pub-cache' || true)" \
  "a dependency's example/ CMake is not the consumer's code to format"

t_case "a consumer's own list is ADDED to the defaults, never replaces them"
CODE_QUALITY_CMAKE_EXCLUDE_PATHS=('*/vendor/*')
_wout="$(_walk)"
t_assert_contains "${_wout}" "./src/CMakeLists.txt" "the repo's own file survives both lists"
t_assert_eq "" "$(printf '%s' "${_wout}" | grep -F 'vendor' || true)" \
  "the consumer's own glob must still apply"
t_assert_eq "" "$(printf '%s' "${_wout}" | grep -F '.pub-cache' || true)" \
  "setting a list must not silently drop the directories the hub itself created"
CODE_QUALITY_CMAKE_EXCLUDE_PATHS=()

t_summary
