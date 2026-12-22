#!/usr/bin/env bash
# The C++ products' shared policy: exception flags, the modules requirement and clang-cl's ASan runtime. Compiler-less fixtures.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"

# options_body <compiler id> <compiler version> <MSVC> <cmake body>: the body in a project that seems to use that compiler.
options_body() {
  printf '%s\n' "set(CMAKE_CXX_COMPILER_ID \"$1\")" "set(CMAKE_CXX_COMPILER_VERSION \"$2\")" "set(MSVC $3)" "set(MSVC_VERSION 1933)" \
    "include(\"${HUB_CMAKE}/ProjectOptionsCommon.cmake\")" "include(\"${HUB_CMAKE}/CompilerBuildFlags.cmake\")" "$4"
}

# exceptions <compiler id> <MSVC> <enabled>: the compile options the target hands on, then any warning's first words.
exceptions() {
  cmake_fixture_output "$(options_body "$1" 20 "$2" "add_library(t INTERFACE)
myproject_set_exceptions(t $3)
get_target_property(_o t INTERFACE_COMPILE_OPTIONS)
message(STATUS \"OPT=[\${_o}]\")")" | sed -n 's/^-- \(OPT=.*\)$/\1/p; s/^ *\(myproject_set_exceptions: no exception flag\).*/\1/p' | paste -sd' ' -
}

t_case "exceptions off and on, in each compiler's spelling"
t_assert_eq 'OPT=[-fno-exceptions]' "$(exceptions GNU FALSE OFF)" "GCC, off"
t_assert_eq 'OPT=[-fexceptions]' "$(exceptions GNU FALSE ON)" "GCC, on"
t_assert_eq 'OPT=[-fno-exceptions]' "$(exceptions Clang FALSE OFF)" "Clang, off"
t_assert_eq 'OPT=[/EHs-]' "$(exceptions Clang TRUE OFF)" "clang-cl takes MSVC's spelling, off"
t_assert_eq 'OPT=[/EHs]' "$(exceptions Clang TRUE ON)" "clang-cl, on"

t_case "a compiler without a known flag warns and adds nothing"
t_assert_eq 'myproject_set_exceptions: no exception flag OPT=[_o-NOTFOUND]' "$(exceptions NVHPC FALSE OFF)" "the caller must hear that the policy did not apply"

# modules <compiler id> <compiler version> [MSVC]: what a project that requires C++ modules says for that compiler.
modules() { options_body "$1" "$2" "${3:-FALSE}" 'myproject_require_cpp_modules()'; }

t_case "a compiler with C++ modules passes, and the configure names it"
t_assert_contains "$(cmake_fixture_output "$(modules Clang 17.0.0)")" "C++ modules are enabled for compiler 'Clang 17.0.0'" "Clang 17"
t_assert_contains "$(cmake_fixture_output "$(modules GNU 14.1.0)")" "C++ modules are enabled for compiler 'GNU 14.1.0'" "GCC 14"

t_case "a compiler without them stops the configure"
cmake_fixture_refused "$(modules Clang 16.0.6)" 'configured for C++ modules only'
cmake_fixture_refused "$(modules GNU 13.3.0)" 'Clang >= 17, GCC >= 14'
cmake_fixture_refused "$(modules MSVC 19.33 TRUE)" 'MSVC >= 19.34'

# runtime <compiler id> <MSVC> <asan> <build type>: the project's MSVC runtime and Debug flags after the build flags were applied.
runtime() {
  cmake_fixture_output "$(options_body "$1" 20 "$2" "set(CMAKE_BUILD_TYPE $4)
set(CMAKE_CXX_FLAGS_DEBUG \"/MDd /Zi\")
myproject_apply_compiler_build_flags($3)
string(FIND \"\${CMAKE_CXX_FLAGS_DEBUG}\" \"/MDd\" _mdd)
message(STATUS \"CRT=[\${CMAKE_MSVC_RUNTIME_LIBRARY}] MDD=[\${_mdd}]\")")" | sed -n 's/^-- \(CRT=.*\)$/\1/p'
}

t_case "ASan under clang-cl moves the flags and the runtime to the release CRT together"
t_assert_eq 'CRT=[MultiThreadedDLL] MDD=[-1]' "$(runtime Clang TRUE ON Debug)" "a leftover /MDd or debug runtime links both CRTs"

t_case "without ASan a Debug build names the debug CRT; elsewhere the runtime stays CMake's own"
t_assert_eq 'CRT=[MultiThreadedDebugDLL] MDD=[0]' "$(runtime Clang TRUE OFF Debug)" "MsvcRuntime checks the targets against a named runtime only"
t_assert_eq 'CRT=[] MDD=[0]' "$(runtime Clang TRUE OFF Release)" "a Release build keeps CMake's default"
t_assert_eq 'CRT=[] MDD=[0]' "$(runtime Clang FALSE ON Debug)" "Clang on Linux has no MSVC runtime"

t_summary
