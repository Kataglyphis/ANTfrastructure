#!/usr/bin/env bash
# code-quality.sh's whole gates and scan-build-cxx.sh over stub tools: what each grades, refuses and leaves behind; no real analyzer runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LIB_DIR="$(cd "${TESTS_DIR}/../lib" && pwd)"

w="$(t_mktemp -d)"
t_private_tmpdir
mkdir -p "${w}/bin"
# stub <tool>: an executable from stdin that logs its call to $STUB_LOG first.
stub() {
  { printf '#!/usr/bin/env bash\necho "%s $*" >> "${STUB_LOG}"\n' "$1"; cat; } > "${w}/bin/$1"
  chmod +x "${w}/bin/$1"
}
stub clang-format <<'SH'
[[ "$1" == --version ]] && { echo "clang-format version 23.1.3 (stub)"; exit 0; }
case "$*" in *drifted*) exit 1 ;; esac
SH
stub cmake-format <<'SH'
exit "${STUB_CMAKE_DRIFT:-0}"
SH
# The locked release, so no case reaches uv; it writes a cache, as the real one does.
stub gersemi <<SH
[[ "\$1" == --version ]] && { echo "$(sed -n 's/^dependencies = \["gersemi==\([0-9.]*\)"\].*/gersemi \1/p' "${LIB_DIR}/../../../quality/gersemi/pyproject.toml")"; exit 0; }
[[ "\$1" != --cache-dir ]] || touch "\$2/cache.db"
exit "\${STUB_CMAKE_DRIFT:-0}"
SH
stub clang-tidy <<'SH'
echo "warning: suspicious division [bugprone-integer-division]"
echo "1 warning generated." >&2
exit "${STUB_TIDY_STATUS:-0}"
SH
stub clang++ <<'SH'
echo /stub/resource
SH
stub iwyu_tool <<'SH'
for unit in "$@"; do case "${unit}" in *.cpp) echo "(${unit} has correct #includes/fwd-decls)" ;; esac; done
[[ -z "${STUB_IWYU_ERROR:-}" ]] || echo "x.cpp:1:1: error: PCH file uses a newer PCH format"
SH
stub cmake <<'SH'
[[ "$1" != --preset || ! -e "$4" ]] || { echo "stale scan tree $4" >&2; exit 1; }
SH
stub scan-build <<'SH'
out='' bugs=0
while [[ "$1" == -* ]]; do
  case "$1" in
    -o) out="$2"; shift ;;
    --exclude) shift ;;
    --status-bugs) bugs=1 ;;
  esac
  shift
done
CC=/stub/ccc-analyzer CXX=/stub/c++-analyzer "$@" || exit
[[ -n "${out}" ]] || exit 0
mkdir -p "${out}/run"
for ((i = 0; i < ${STUB_SCAN_UNITS:-2}; i++)); do : > "${out}/run/report-${i}.plist"; done
[[ -z "${STUB_SCAN_FAILURES:-}" ]] || mkdir -p "${out}/run/failures"
[[ -z "${STUB_SCAN_BUG:-}" || "${bugs}" == 0 ]] || exit 1
SH

tree() {
  rm -rf -- "${w}/tree"
  mkdir -p "${w}/tree/Src" "${w}/tree/Test" "${w}/tree/build" "${w}/tree/scan"
  printf 'int engine() { return 1; }\n' > "${w}/tree/Src/engine.cpp"
  printf 'module;\nmodule kataglyphis.engine;\n' > "${w}/tree/Src/unit.cpp"
  printf 'int test();\n' > "${w}/tree/Test/test.hpp"
  printf 'project(p)\n' > "${w}/tree/CMakeLists.txt"
  printf '[{"command": "-I/workspace/Src"}]\n' > "${w}/tree/build/compile_commands.json"
  : > "${w}/tree/scan/CMakeCache.txt"
}
# gate <function> [args]: one gate in a strict shell in the tree; its output in ${w}/out, its calls in ${w}/calls.
gate() {
  : > "${w}/calls"
  (cd "${w}/tree" && env PATH="${w}/bin:${PATH}" STUB_LOG="${w}/calls" LLVM_RELEASE=23.1.3 \
    CODE_QUALITY_CLANG_FORMAT_CANDIDATES="${w}/bin/clang-format" \
    bash -c 'set -euo pipefail; source "$1"; shift; "$@"' _ "${LIB_DIR}/code-quality.sh" "$@") > "${w}/out" 2>&1
}
tree

t_case "clang-format: clean roots pass, a drifted file fails with the command that rewrites it"
t_assert_ok gate code_quality_gate_clang_format Src Test
t_assert_contains "$(cat "${w}/calls")" "Test/test.hpp"
: > "${w}/tree/Test/drifted.cpp"
t_assert_fails gate code_quality_gate_clang_format Src Test
t_assert_contains "$(cat "${w}/out")" "1 file(s) deviate from .clang-format; rewrite them with ${w}/bin/clang-format -i."
rm "${w}/tree/Test/drifted.cpp"

t_case "clang-format: roots without a C or C++ file fail, as nothing was graded"
t_assert_fails gate code_quality_gate_clang_format build
t_assert_contains "$(cat "${w}/out")" "No C/C++ file under build"

# cmake_gate [config]...: the CMake gate in a tree that has only these formatter configs.
cmake_gate() {
  local config
  rm -f "${w}/tree/.gersemirc" "${w}/tree/.cmake-format.yaml"
  for config in "$@"; do : > "${w}/tree/${config}"; done
  gate code_quality_gate_cmake_format
}
t_case "CMake files: gersemi checks them and never rewrites, also beside the old config or without any"
for configs in '.gersemirc' '.gersemirc .cmake-format.yaml' ''; do
  # shellcheck disable=SC2086
  t_assert_ok cmake_gate ${configs}
  t_assert_contains "$(cat "${w}/calls")" " --check --warnings-as-errors --config .gersemirc -- ./CMakeLists.txt" "configs: ${configs}"
  t_assert_no_grep "${w}/calls" "^cmake-format"
done

t_case "CMake files: a consumer with only .cmake-format.yaml keeps cmake-format"
t_assert_ok cmake_gate .cmake-format.yaml
t_assert_eq "cmake-format -c .cmake-format.yaml --check ./CMakeLists.txt" "$(cat "${w}/calls")"

t_case "CMake files: drift names the config and the rewrite, and an empty walk fails"
STUB_CMAKE_DRIFT=1 t_assert_fails cmake_gate .gersemirc
t_assert_contains "$(cat "${w}/out")" "CMake file(s) deviate from .gersemirc; rewrite them with code_quality_run_gersemi from ${LIB_DIR}/code-quality.sh."
t_assert_eq "" "$(ls -A "${TMPDIR}")" "gersemi's cache must not stay behind, whatever the verdict"
STUB_CMAKE_DRIFT=1 t_assert_fails cmake_gate .cmake-format.yaml
t_assert_contains "$(cat "${w}/out")" "CMake file(s) deviate from .cmake-format.yaml; rewrite them with code_quality_run_cmake_format from "
CODE_QUALITY_CMAKE_SEARCH_ROOT=Src t_assert_fails cmake_gate .gersemirc
t_assert_contains "$(cat "${w}/out")" "No CMake file under Src: the CMake format gate would grade nothing."

t_case "clang-tidy: every unit by its absolute path, the findings in the log and on stdout"
t_assert_ok gate code_quality_gate_clang_tidy build logs/tidy.txt Src Test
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

t_case "IWYU: the plain unit by its absolute path, never the module unit; an unread unit fails"
t_assert_ok gate code_quality_gate_iwyu build logs/iwyu.txt Src Test
t_assert_contains "$(cat "${w}/calls")" "${w}/tree/Src/engine.cpp"
t_assert_no_grep "${w}/calls" "unit.cpp"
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
