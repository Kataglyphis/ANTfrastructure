#!/usr/bin/env bash
# What kataglyphis_declare_dependencies hands to FetchContent_Declare; it downloads nothing, so a pin that no longer exists passes.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

cat >"${work}/declare.cmake" <<'CMAKE'
include("${MODULE}")
# Replaces the real one after the module included it, and prints one line per declaration.
function(FetchContent_Declare)
  message(NOTICE "declared ${ARGV}")
endfunction()
kataglyphis_declare_dependencies(${NAMES})
CMAKE

# Usage: declares FRONTEND NAME[;NAME...]; the declarations land in ${work}/out.
declares() {
  cmake "-DMODULE=${ROOT}/cmake/FamilyDependencies.cmake" "-DCMAKE_CXX_COMPILER_FRONTEND_VARIANT=$1" "-DNAMES=$2" \
    -P "${work}/declare.cmake" >"${work}/out" 2>&1
}

t_case 'cmake is here: the cases below run its script mode'
t_assert_ok cmake --version

t_case 'every pin names its origin, and only the named packages are declared'
t_assert_rc 0 declares GNU 'abseil-cpp;googletest;GSL;Corrosion'
t_assert_eq 4 "$(grep -c '^declared ' "${work}/out")"
t_assert_grep "${work}/out" '^declared abseil-cpp;GIT_REPOSITORY;https://github.com/abseil/abseil-cpp.git;GIT_TAG;[0-9.]*;GIT_SHALLOW;1;SYSTEM$'
t_assert_grep "${work}/out" '^declared GSL;GIT_REPOSITORY;https://github.com/microsoft/GSL.git;GIT_TAG;v[0-9.]*$'
t_assert_grep "${work}/out" '^declared Corrosion;GIT_REPOSITORY;https://github.com/corrosion-rs/corrosion.git;GIT_TAG;[0-9a-f]{40}$'
t_assert_rc 0 declares GNU GSL
t_assert_eq 1 "$(grep -c '^declared ' "${work}/out")"

t_case 'the googletest archive is checked against a SHA256'
t_assert_rc 0 declares GNU googletest
t_assert_grep "${work}/out" '^declared googletest;URL;https://github.com/google/googletest/releases/download/v[0-9.]+/googletest-[0-9.]+.tar.gz;URL_HASH;SHA256=[0-9a-f]{64};EXCLUDE_FROM_ALL;SYSTEM$'

t_case 'clang-cl gets Abseil without SYSTEM'
t_assert_rc 0 declares MSVC abseil-cpp
t_assert_grep "${work}/out" 'GIT_SHALLOW;1$'

t_case 'an unknown name or no name fails the configure'
t_assert_rc 1 declares GNU 'GSL;gls'
t_assert_grep "${work}/out" "pins no 'gls'"
t_assert_rc 1 declares GNU ''
t_assert_grep "${work}/out" 'name at least one package'

t_summary
