#!/usr/bin/env bash
# Stand-ins for the C++ analysis tools, for the suites of code-quality.sh's gates, here and in the repositories that call them. See docs/cpp-and-python-tooling.md#test-your-analysis-script
# shellcheck source=linux/scripts/tests/test-harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
ANALYSIS_FIXTURE="$(realpath -e -- "$(t_mktemp -d)")"
ANALYSIS_TREE="${ANALYSIS_FIXTURE}/tree"
mkdir "${ANALYSIS_FIXTURE}/bin"

# analysis_stub TOOL: an executable from stdin that logs its call first; a second call replaces it.
analysis_stub() {
  { printf '#!/usr/bin/env bash\necho "%s $*" >> "${STUB_LOG}"\n' "$1"; cat; } > "${ANALYSIS_FIXTURE}/bin/$1"
  chmod +x "${ANALYSIS_FIXTURE}/bin/$1"
}

analysis_stub clang-format <<'SH'
[[ "$1" == --version ]] && { echo "clang-format version 23.1.3 (stub)"; exit 0; }
case "$*" in *--dry-run*drifted*) exit 1 ;; esac
SH
analysis_stub cmake-format <<'SH'
exit "${STUB_CMAKE_DRIFT:-0}"
SH
# The locked release, so no case reaches uv; it writes a cache, as the real one does.
analysis_stub gersemi <<SH
[[ "\$1" == --version ]] && { echo "$(sed -n 's/^dependencies = \["gersemi==\([0-9.]*\)"\].*/gersemi \1/p' "$(dirname "${BASH_SOURCE[0]}")/../../../quality/gersemi/pyproject.toml")"; exit 0; }
[[ "\$1" != --cache-dir ]] || touch "\$2/cache.db"
exit "\${STUB_CMAKE_DRIFT:-0}"
SH
analysis_stub clang-tidy <<'SH'
echo "${!#}:3:5: warning: suspicious division [bugprone-integer-division]"
echo "1 warning generated." >&2
exit "${STUB_TIDY_STATUS:-0}"
SH
analysis_stub clang++ <<'SH'
echo /stub/resource
SH
analysis_stub iwyu_tool <<'SH'
for unit in "$@"; do case "${unit}" in *.cpp) echo "(${unit} has correct #includes/fwd-decls)" ;; esac; done
[[ -z "${STUB_IWYU_SUGGESTS:-}" ]] || printf '%s should remove these lines:\nThe full include-list for %s:\n' "${STUB_IWYU_SUGGESTS}"{,}
[[ -z "${STUB_IWYU_ERROR:-}" ]] || echo "x.cpp:1:1: error: PCH file uses a newer PCH format"
SH
analysis_stub cmake <<'SH'
[[ "$1" != --preset || ! -e "$4" ]] || { echo "stale scan tree $4" >&2; exit 1; }
SH
analysis_stub scan-build <<'SH'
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

# analysis_tree FILE...: a new ANALYSIS_TREE of these files, with a compile database in build.
analysis_tree() {
  local file
  rm -rf -- "${ANALYSIS_TREE}"
  mkdir -p "${ANALYSIS_TREE}/build"
  printf '[{"command": "-I/workspace/Src"}]\n' > "${ANALYSIS_TREE}/build/compile_commands.json"
  for file in "$@"; do
    mkdir -p "$(dirname "${ANALYSIS_TREE}/${file}")"
    printf 'int unit();\n' > "${ANALYSIS_TREE}/${file}"
  done
}

# analysis_run COMMAND...: the command in the tree with the stand-ins; its output is in ${ANALYSIS_FIXTURE}/out, the tools' calls in calls.
analysis_run() {
  : > "${ANALYSIS_FIXTURE}/calls"
  (cd "${ANALYSIS_TREE}" && env PATH="${ANALYSIS_FIXTURE}/bin:${PATH}" STUB_LOG="${ANALYSIS_FIXTURE}/calls" LLVM_RELEASE=23.1.3 \
    CODE_QUALITY_CLANG_FORMAT_CANDIDATES="${ANALYSIS_FIXTURE}/bin/clang-format" KATAGLYPHIS_IN_CONTAINER=1 "$@") > "${ANALYSIS_FIXTURE}/out" 2>&1
}

# analysis_files TOOL: the tree's files the last run handed to TOOL, sorted, on one line.
analysis_files() {
  local word
  sed -n "s/^$1 //p" "${ANALYSIS_FIXTURE}/calls" | tr ' ' '\n' | while read -r word; do
    word="${word#"${ANALYSIS_TREE}/"}"
    [[ ! -f "${ANALYSIS_TREE}/${word}" ]] || printf '%s\n' "${word#./}"
  done | LC_ALL=C sort -u | paste -sd' '
}
