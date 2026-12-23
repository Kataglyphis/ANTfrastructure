#!/usr/bin/env bash
# code-quality.sh's whole gates and scan-build-cxx.sh over stub tools: what each grades, refuses and leaves behind; no real analyzer runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/analysis-tools-fixture.sh"
LIB_DIR="$(cd "${TESTS_DIR}/../lib" && pwd)"
w="${ANALYSIS_FIXTURE}"
t_private_tmpdir

tree() {
  analysis_tree Src/engine.cpp Test/test.hpp CMakeLists.txt scan/CMakeCache.txt
  printf 'module;\nmodule kataglyphis.engine;\n' > "${w}/tree/Src/unit.cpp"
}
# gate <function> [args]: one gate in a strict shell in the tree.
gate() { analysis_run bash -c 'set -euo pipefail; source "$1"; shift; "$@"' _ "${LIB_DIR}/code-quality.sh" "$@"; }
tree

t_case "clang-format: clean roots pass, a drifted file fails with the command that rewrites it"
t_assert_ok gate code_quality_gate_clang_format Src Test
t_assert_eq "Src/engine.cpp Src/unit.cpp Test/test.hpp" "$(analysis_files clang-format)"
: > "${w}/tree/Test/drifted.cpp"
t_assert_fails gate code_quality_gate_clang_format Src Test
t_assert_contains "$(cat "${w}/out")" "1 file(s) deviate from .clang-format; rewrite them with ${w}/bin/clang-format -i."
rm "${w}/tree/Test/drifted.cpp"

t_case "clang-format: roots without a C or C++ file fail, as nothing was graded"
t_assert_fails gate code_quality_gate_clang_format build
t_assert_contains "$(cat "${w}/out")" "No C/C++ file under build"

t_case "cmake-format: it checks and never rewrites; drift and an empty walk fail"
t_assert_ok gate code_quality_gate_cmake_format
t_assert_eq "cmake-format --check ./CMakeLists.txt" "$(cat "${w}/calls")"
STUB_CMAKE_DRIFT=1 t_assert_fails gate code_quality_gate_cmake_format
t_assert_contains "$(cat "${w}/out")" "CMake file(s) deviate from .cmake-format.yaml"
CODE_QUALITY_CMAKE_SEARCH_ROOT=Src t_assert_fails gate code_quality_gate_cmake_format
t_assert_contains "$(cat "${w}/out")" "No CMake file under Src"

t_case "clang-tidy: every unit by its absolute path, the findings in the log and on stdout"
t_assert_ok gate code_quality_gate_clang_tidy build logs/tidy.txt Src Test
t_assert_eq "Src/engine.cpp Src/unit.cpp" "$(analysis_files clang-tidy)"
t_assert_contains "$(cat "${w}/calls")" "${w}/tree/Src/engine.cpp"
t_assert_contains "$(cat "${w}/tree/logs/tidy.txt")" "bugprone-integer-division"
t_assert_contains "$(cat "${w}/tree/logs/tidy.txt")" "1 warning generated."
t_assert_contains "$(cat "${w}/out")" "bugprone-integer-division"
t_assert_eq "" "$(ls -A "${TMPDIR}")" "the remapped compile DB must not stay behind"

t_case "clang-tidy: its own failure, a missing compile DB and roots without a unit fail"
STUB_TIDY_STATUS=1 t_assert_fails gate code_quality_gate_clang_tidy build logs/tidy.txt Src
t_assert_eq "" "$(ls -A "${TMPDIR}")" "a failing run must clean its compile DB up too"
t_assert_fails gate code_quality_gate_clang_tidy Src logs/tidy.txt Src
t_assert_fails gate code_quality_gate_clang_tidy build logs/tidy.txt Test
t_assert_contains "$(cat "${w}/out")" "No C++ unit under Test"

t_case "IWYU: the plain unit by its absolute path, never the module unit; a suggestion passes, an unread unit fails"
STUB_IWYU_SUGGESTS=Src/engine.cpp t_assert_ok gate code_quality_gate_iwyu build logs/iwyu.txt Src Test
t_assert_eq "Src/engine.cpp" "$(analysis_files iwyu_tool)"
t_assert_contains "$(cat "${w}/out")" "IWYU: 1 file(s) with include suggestions from 1 of 1 unit(s) read"
t_assert_contains "$(cat "${w}/calls")" "${w}/tree/Src/engine.cpp"
t_assert_contains "$(cat "${w}/tree/logs/iwyu.txt")" "has correct #includes"
STUB_IWYU_ERROR=1 t_assert_fails gate code_quality_gate_iwyu build logs/iwyu.txt Src
t_assert_eq "" "$(ls -A "${TMPDIR}")" "the remapped compile DB must not stay behind"

scan() { tree; gate code_quality_gate_scan_build linux-debug engine scan reports; }
t_case "scan-build: a fresh, uncached tree with the analyzer's own wrappers, and only the target"
t_assert_ok scan
t_assert_contains "$(cat "${w}/calls")" "cmake --preset linux-debug -B scan -D COMPILER_CACHE= -D CMAKE_C_COMPILER=/stub/ccc-analyzer -D CMAKE_CXX_COMPILER=${LIB_DIR%/*}/scan-build-cxx.sh"
t_assert_contains "$(cat "${w}/calls")" "cmake --build scan --target engine"
t_assert_eq "2" "$(grep -c '^scan-build --use-cc=clang --use-c++=clang++ ' "${w}/calls")" "each call must name clang, or ccc-analyzer takes gcc"
t_assert_contains "$(cat "${w}/out")" "scan-build: 2 translation unit(s) analysed"

t_case "scan-build: a finding, an unparsed unit and an analysis of nothing fail"
STUB_SCAN_BUG=1 t_assert_fails scan
STUB_SCAN_FAILURES=1 t_assert_fails scan
t_assert_contains "$(cat "${w}/out")" "could not analyse some units"
STUB_SCAN_UNITS=0 t_assert_fails scan
t_assert_contains "$(cat "${w}/out")" "it graded nothing"

t_case "scan-build: without a tree to delete it stops before it deletes anything"
t_assert_fails gate code_quality_gate_scan_build linux-debug engine
t_assert_contains "$(cat "${w}/out")" "scan tree required"

t_case "scan-build-cxx.sh hands the analyzer the module map's flags and -pthread for the analysis too"
mkdir -p "${w}/libexec" "${w}/unit"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@"\n' > "${w}/libexec/c++-analyzer"
chmod +x "${w}/libexec/c++-analyzer"
printf '%s\n' '-x c++-module' '-fmodule-file="kataglyphis.log=Src/My Dir/log.pcm"' > "${w}/unit/log.modmap"
t_assert_eq "$(printf '%s\n' -c log.cpp -x c++-module '-fmodule-file=kataglyphis.log=Src/My Dir/log.pcm' -pthread -Xclang -pthread -o log.o)" \
  "$(cd "${w}/unit" && PATH="${w}/bin:${PATH}" bash "${LIB_DIR%/*}/scan-build-cxx.sh" -c log.cpp @log.modmap -pthread -o log.o 2>&1)"
rm "${w}/libexec/c++-analyzer"
t_assert_eq "2" "$(t_rc env PATH="${w}/bin:${PATH}" bash "${LIB_DIR%/*}/scan-build-cxx.sh" -c log.cpp)" "a missing analyzer must not pass as an analysis"

t_summary
