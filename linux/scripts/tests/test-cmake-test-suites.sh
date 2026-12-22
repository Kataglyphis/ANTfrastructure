#!/usr/bin/env bash
# kataglyphis_add_test_suites: which Test/<suite> each build type adds, in a project without a compiler.
set -u
# test-deps: cmake/*.cmake
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"

# suites_body <build type> [cmake line...]: a clang-like Linux project with four suites that name themselves, then the call.
suites_body() {
  printf '%s\n' "list(APPEND CMAKE_MODULE_PATH \"${HUB_CMAKE}\")" "set(CMAKE_BUILD_TYPE \"$1\")" 'set(BUILD_TESTING ON)' \
    'set(CMAKE_CXX_COMPILER_ID Clang)' 'set(CMAKE_SYSTEM_NAME Linux)' "${@:2}" 'include(KataglyphisFuzzTest)' \
    'foreach(_s commit compile fuzz perf)' '  file(WRITE "${CMAKE_CURRENT_SOURCE_DIR}/Test/${_s}/CMakeLists.txt" "message(STATUS ADDED-${_s})\n")' \
    'endforeach()' 'kataglyphis_add_test_suites(DEBUG commit compile fuzz RELWITHDEBINFO perf RELEASE commit fuzz)'
}
added() { cmake_fixture_output "$(suites_body "$@")" | sed -n 's/^-- ADDED-//p' | paste -sd' ' -; }

t_case "each build type adds its own suites, in the order given"
t_assert_eq 'commit compile fuzz' "$(added Debug)"
t_assert_eq 'perf' "$(added RelWithDebInfo)"
t_assert_eq '' "$(added MinSizeRel)" "a build type without a list adds none"

t_case "Release adds its suites only with KATAGLYPHIS_RELEASE_TESTS"
t_assert_eq '' "$(added Release)" "a packaged build carries no tests"
t_assert_eq 'commit fuzz' "$(added Release 'set(KATAGLYPHIS_RELEASE_TESTS ON)')"

t_case "fuzz is left out where FuzzTest does not build"
t_assert_eq 'commit compile' "$(added Debug 'set(CMAKE_CXX_COMPILER_ID GNU)')" "FuzzTest needs clang"
t_assert_eq 'commit compile' "$(added Debug 'set(myproject_ENABLE_SANITIZER_THREAD ON)')" "never under TSan"

t_case "a list without a build type stops the configure"
cmake_fixture_refused "$(suites_body Debug)
kataglyphis_add_test_suites(commit)" "'commit' names no build type"

t_summary
