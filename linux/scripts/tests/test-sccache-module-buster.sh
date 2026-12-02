#!/usr/bin/env bash
# The module-interface cache key (CON336): it follows the *.ixx files and nothing else; sccache needs sccache on PATH.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${_T_SCRIPTS}/01-core/sccache-module-buster.sh"

root="$(t_mktemp -d)" || exit 1
mkdir -p "${root}/src/lib" "${root}/build-clangcl-debug" "${root}/.git"
printf 'export module a;\n' > "${root}/src/lib/a.ixx"
printf 'int main() { return 0; }\n' > "${root}/src/main.cpp"
printf 'export module generated;\n' > "${root}/build-clangcl-debug/gen.ixx"
base="$(sccache_module_buster "${root}")"

t_case "the buster is the same on every call for an unchanged tree"
t_assert_eq "${base}" "$(sccache_module_buster "${root}")" "a second call returns the same key"

t_case "editing an interface changes the buster, and restoring its bytes restores it"
printf 'export module a;\nexport int x = 1;\n' > "${root}/src/lib/a.ixx"
edited="$(sccache_module_buster "${root}")"
t_assert_eq 1 "$([ "${edited}" != "${base}" ] && echo 1 || echo 0)" "the edited interface changes the key"
printf 'export module a;\n' > "${root}/src/lib/a.ixx"
t_assert_eq "${base}" "$(sccache_module_buster "${root}")" "the original bytes give the original key"

t_case "a new interface changes the buster"
printf 'export module c;\n' > "${root}/src/lib/c.ixx"
t_assert_eq 1 "$([ "$(sccache_module_buster "${root}")" != "${base}" ] && echo 1 || echo 0)" "the added interface changes the key"
rm -f "${root}/src/lib/c.ixx"

t_case "touching an interface without changing its bytes keeps the buster"
touch "${root}/src/lib/a.ixx"
t_assert_eq "${base}" "$(sccache_module_buster "${root}")" "the key depends on contents, not modification times"

t_case "other sources do not change the buster"
printf 'int main() { return 1; }\n' > "${root}/src/main.cpp"
t_assert_eq "${base}" "$(sccache_module_buster "${root}")" "a .cpp edit leaves the key alone"

t_case "build directories and .git do not change the buster"
printf 'export module generated; int y;\n' > "${root}/build-clangcl-debug/gen.ixx"
printf 'export module hidden;\n' > "${root}/.git/hidden.ixx"
t_assert_eq "${base}" "$(sccache_module_buster "${root}")" "build* and .git interfaces are skipped"

t_case "a tree without module interfaces hashes nothing, stably"
empty="$(t_mktemp -d)" || exit 1
t_assert_eq "$(printf '' | sha256sum | cut -c1-64)" "$(sccache_module_buster "${empty}")" "no interfaces, the hash of empty input"

t_case "a buster change makes an identical compile a cache miss; the same buster hits"
if command -v sccache >/dev/null 2>&1; then
  work="$(t_mktemp -d)" || exit 1
  export SCCACHE_DIR="${work}/cache" SCCACHE_CACHE_SIZE=1G
  printf 'int f(void) { return 1; }\n' > "${work}/a.c"
  sccache --stop-server >/dev/null 2>&1 || true
  _hits() { sccache --show-stats 2>/dev/null | awk '$1=="Cache" && $2=="hits" && $3 ~ /^[0-9]+$/ {print $3}'; }
  _misses() { sccache --show-stats 2>/dev/null | awk '$1=="Cache" && $2=="misses" && $3 ~ /^[0-9]+$/ {print $3}'; }
  _compile() { SCCACHE_C_CUSTOM_CACHE_BUSTER="$1" sccache cc -c "${work}/a.c" -o "${work}/a.o" >/dev/null 2>&1; }
  h0="$(_hits)"; m0="$(_misses)"
  _compile AAAA
  _compile AAAA
  _compile BBBB
  t_assert_eq "1 2" "$(( $(_hits) - h0 )) $(( $(_misses) - m0 ))" "A misses, A hits, B misses: one hit, two misses"
  sccache --stop-server >/dev/null 2>&1 || true
  unset SCCACHE_DIR SCCACHE_CACHE_SIZE
else
  t_skip_unless 'sccache on PATH (the CI image has it)' command -v sccache
fi

t_summary
