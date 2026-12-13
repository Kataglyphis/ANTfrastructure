#!/usr/bin/env bash
# Sanitizers.cmake's GCC UBSan set: -fno-sanitize=alignment joins it in Debug, Clang keeps alignment. Compiler-less fixtures.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
# _sanitizers <compiler id> <address ON|OFF> <undefined ON|OFF>: the compile and link options cmake records for one INTERFACE target.
_sanitizers() {
  cmake_fixture_output "set(CMAKE_CXX_COMPILER_ID \"$1\")
include(\"$(cmake_fixture_module_root --native)/Sanitizers.cmake\")
add_library(t INTERFACE)
myproject_enable_sanitizers(t $2 OFF $3 OFF OFF)
get_target_property(_c t INTERFACE_COMPILE_OPTIONS)
get_target_property(_l t INTERFACE_LINK_OPTIONS)
message(STATUS \"COMPILE=[\${_c}] LINK=[\${_l}]\")" |
    sed -n 's/^-- \(COMPILE=.*\)$/\1/p'
}

t_case "cmake is here: the cases below configure a real project"
t_assert_ok cmake --version

t_case "GCC's UBSan set leaves alignment out, Debug only, and links the set as before"
t_assert_eq 'COMPILE=[$<$<CONFIG:Debug>:-fsanitize=undefined>;$<$<CONFIG:Debug>:-fno-sanitize=alignment>] LINK=[$<$<CONFIG:Debug>:-fsanitize=undefined>]' \
  "$(_sanitizers GNU OFF ON)" "a GNU target with UBSan must compile with -fno-sanitize=alignment"

t_case "GCC with address and UBSan keeps the joined set and still leaves alignment out"
t_assert_eq 'COMPILE=[$<$<CONFIG:Debug>:-fsanitize=address,undefined>;$<$<CONFIG:Debug>:-fno-sanitize=alignment>] LINK=[$<$<CONFIG:Debug>:-fsanitize=address,undefined>]' \
  "$(_sanitizers GNU ON ON)" "the alignment exclusion is added beside the joined list, not inside it"

t_case "GCC without UBSan adds nothing for alignment"
t_assert_eq 'COMPILE=[$<$<CONFIG:Debug>:-fsanitize=address>] LINK=[$<$<CONFIG:Debug>:-fsanitize=address>]' \
  "$(_sanitizers GNU ON OFF)" "address alone must not pick up the UBSan exclusion"

t_case "Clang keeps alignment in its UBSan set"
t_assert_eq 'COMPILE=[$<$<CONFIG:Debug>:-fsanitize=undefined>] LINK=[$<$<CONFIG:Debug>:-fsanitize=undefined>]' \
  "$(_sanitizers Clang OFF ON)" "the exclusion is for GCC only"

t_case "no sanitizer requested: the function emits no flags"
t_assert_eq 'COMPILE=[_c-NOTFOUND] LINK=[_l-NOTFOUND]' "$(_sanitizers GNU OFF OFF)" "an empty set must stay empty"

t_summary
