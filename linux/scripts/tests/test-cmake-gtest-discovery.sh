#!/usr/bin/env bash
# kataglyphis_register_gtest_target's clang-cl fallback: the test's PATH must keep every DLL folder and the host's own.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"

# _registered <platform lines>: configures a compiler-less project and prints the registered test's environment.
_registered() {
  cmake_fixture_output "$1
enable_testing()
include(\"${HUB_CMAKE}/GTestDiscovery.cmake\")
add_executable(suite IMPORTED)
set_target_properties(suite PROPERTIES IMPORTED_LOCATION /fake/out/suite.exe)
kataglyphis_register_gtest_target(suite)
get_test_property(suite ENVIRONMENT _e)
get_test_property(suite ENVIRONMENT_MODIFICATION _m)
string(REPLACE \";\" \"|\" _m \"\${_m}\")
message(STATUS \"ENV=[\${_e}] MOD=[\${_m}]\")" | sed -n 's/^-- \(ENV=.*\)$/\1/p'
}

t_case "cmake is here: the cases below configure a real project"
t_assert_ok cmake --version

t_case "clang-cl's fallback prepends each DLL folder and keeps the host PATH"
_out="$(_registered 'set(WIN32 TRUE)
set(MSVC TRUE)
set(CMAKE_CXX_COMPILER_ID Clang)
set(CMAKE_CXX_COMPILER /llvm/bin/clang-cl.exe)')"
t_assert_contains "${_out}" "ENV=[NOTFOUND]" "no PATH=a;b entry, which CTest splits into PATH=a and stray words"
t_assert_contains "${_out}" "PATH=path_list_prepend:/llvm/bin|" "the ASan runtime beside clang-cl"
t_assert_contains "${_out}" "/bin|PATH=path_list_prepend:\$<TARGET_FILE_DIR:suite>]" "the suite's own folder comes first"
t_assert_contains "${_out}" "/lib|PATH=path_list_prepend:" "the build tree's lib folder"

t_case "Linux registers no PATH at all"
_out="$(_registered '')"
t_assert_contains "${_out}" "ENV=[NOTFOUND] MOD=[NOTFOUND]" "a Linux suite finds its libraries through RPATH"

t_summary
