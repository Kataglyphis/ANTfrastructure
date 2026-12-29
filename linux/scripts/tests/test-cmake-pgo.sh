#!/usr/bin/env bash
# KATAGLYPHIS_PGO on one INTERFACE target: the flags each mode adds, the profile runtime clang-cl links, and every refusal.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"
{ read -r _HUB; read -r WORK; } < <(t_suite_init)

# A fake clang-cl whose resource dir holds both profile runtimes; the fixture project has no compiler of its own.
RES="${WORK}/clang-res"
mkdir -p "${RES}/lib/windows"
: > "${RES}/lib/windows/clang_rt.profile-x86_64.lib"
: > "${RES}/lib/windows/clang_rt.profile-aarch64.lib"
printf '#!/bin/sh\necho "%s"\n' "${RES}" > "${WORK}/clang-cl"
printf '#!/bin/sh\necho "%s"\n' "${WORK}/empty-res" > "${WORK}/clang-cl-bare"
chmod +x "${WORK}/clang-cl" "${WORK}/clang-cl-bare"
PROFILE="${WORK}/merged.profdata"
: > "${PROFILE}"

# pgo_body <compiler id> <msvc> <processor> <compiler> <cmake lines...>: the module on t after the lines, then t's usage requirements.
pgo_body() {
  printf '%s\n' "set(CMAKE_CXX_COMPILER_ID $1)" "set(MSVC $2)" "set(CMAKE_SYSTEM_PROCESSOR $3)" "set(CMAKE_CXX_COMPILER \"$4\")"
  shift 4
  printf '%s\n' "$@"
  printf '%s\n' "include(\"${HUB_CMAKE}/ProfileGuidedOptimization.cmake\")" 'add_library(t INTERFACE)' 'kataglyphis_enable_pgo(t)'
  printf '%s\n' 'foreach(_p INTERFACE_COMPILE_OPTIONS INTERFACE_LINK_OPTIONS INTERFACE_LINK_LIBRARIES INTERFACE_LINK_DIRECTORIES)' \
    '  get_target_property(_v t ${_p})' '  message(STATUS "${_p}<${_v}>")' 'endforeach()'
}

# prop <property> <cmake body>: the property's value as the body printed it.
prop() {
  cmake_fixture_output "$2" 2>&1 | sed -n "s/^-- $1<\(.*\)>\$/\1/p"
}

CLANG_CL=(Clang TRUE AMD64 "${WORK}/clang-cl")
CLANG=(Clang FALSE x86_64 /usr/bin/clang++)

t_case "OFF, the default, leaves the target alone"
body="$(pgo_body "${CLANG_CL[@]}")"
t_assert_eq '_v-NOTFOUND' "$(prop INTERFACE_COMPILE_OPTIONS "${body}")" "no compile option"
t_assert_eq '_v-NOTFOUND' "$(prop INTERFACE_LINK_LIBRARIES "${body}")" "no link library"

t_case "GENERATE on clang-cl instruments through /clang: and links the x64 profile runtime from the resource dir"
body="$(pgo_body "${CLANG_CL[@]}" 'set(KATAGLYPHIS_PGO GENERATE CACHE STRING "" FORCE)')"
t_assert_eq '/clang:-fprofile-generate' "$(prop INTERFACE_COMPILE_OPTIONS "${body}")" "the instrumenting flag"
t_assert_eq 'clang_rt.profile-x86_64' "$(prop INTERFACE_LINK_LIBRARIES "${body}")" "the x64 runtime"
t_assert_eq "${RES}/lib/windows" "$(prop INTERFACE_LINK_DIRECTORIES "${body}")" "the runtime's directory"

t_case "GENERATE on an arm64 clang-cl links the aarch64 runtime"
body="$(pgo_body Clang TRUE ARM64 "${WORK}/clang-cl" 'set(KATAGLYPHIS_PGO GENERATE CACHE STRING "" FORCE)')"
t_assert_eq 'clang_rt.profile-aarch64' "$(prop INTERFACE_LINK_LIBRARIES "${body}")" "the arm64 runtime"

t_case "GENERATE on clang instruments both the compile and the link"
body="$(pgo_body "${CLANG[@]}" 'set(KATAGLYPHIS_PGO GENERATE CACHE STRING "" FORCE)')"
t_assert_eq '-fprofile-generate' "$(prop INTERFACE_COMPILE_OPTIONS "${body}")" "the compile flag"
t_assert_eq '-fprofile-generate' "$(prop INTERFACE_LINK_OPTIONS "${body}")" "the link flag"

t_case "USE reads the profile and keeps a stale profile's warnings out of a warnings-as-errors build"
body="$(pgo_body "${CLANG_CL[@]}" 'set(KATAGLYPHIS_PGO USE CACHE STRING "" FORCE)' "set(KATAGLYPHIS_PGO_PROFILE \"${PROFILE}\" CACHE FILEPATH \"\" FORCE)")"
t_assert_eq "/clang:-fprofile-use=${PROFILE};/clang:-Wno-profile-instr-out-of-date;/clang:-Wno-profile-instr-unprofiled;/clang:-Wno-backend-plugin" \
  "$(prop INTERFACE_COMPILE_OPTIONS "${body}")" "the reading flag and the three silenced warnings"
t_assert_eq '_v-NOTFOUND' "$(prop INTERFACE_LINK_LIBRARIES "${body}")" "no runtime, since nothing is instrumented"
t_assert_ok grep -q -F "PGO: t reads ${PROFILE}" <(cmake_fixture_output "${body}" 2>&1)

t_case "USE refuses a profile that is missing or not absolute"
cmake_fixture_refused "$(pgo_body "${CLANG_CL[@]}" 'set(KATAGLYPHIS_PGO USE CACHE STRING "" FORCE)' "set(KATAGLYPHIS_PGO_PROFILE \"${WORK}/absent.profdata\" CACHE FILEPATH \"\" FORCE)")" \
  "KATAGLYPHIS_PGO=USE reads KATAGLYPHIS_PGO_PROFILE, an absolute path to a .profdata, not '${WORK}/absent.profdata'"
cmake_fixture_refused "$(pgo_body "${CLANG_CL[@]}" 'set(KATAGLYPHIS_PGO USE CACHE STRING "" FORCE)' 'set(KATAGLYPHIS_PGO_PROFILE "pgo/merged.profdata" CACHE FILEPATH "" FORCE)')" \
  "not 'pgo/merged.profdata'"

t_case "GCC, an unknown mode and a clang-cl without the runtime are refused"
cmake_fixture_refused "$(pgo_body GNU FALSE x86_64 /usr/bin/g++ 'set(KATAGLYPHIS_PGO GENERATE CACHE STRING "" FORCE)')" \
  "KATAGLYPHIS_PGO writes and reads LLVM profiles, so it needs Clang, not 'GNU'"
cmake_fixture_refused "$(pgo_body "${CLANG_CL[@]}" 'set(KATAGLYPHIS_PGO ON CACHE STRING "" FORCE)')" "KATAGLYPHIS_PGO is OFF, GENERATE or USE, not 'ON'"
cmake_fixture_refused "$(pgo_body Clang TRUE AMD64 "${WORK}/clang-cl-bare" 'set(KATAGLYPHIS_PGO GENERATE CACHE STRING "" FORCE)')" \
  "KATAGLYPHIS_PGO=GENERATE was requested, but the clang-cl profile runtime is missing"

t_case "coverage links the same runtime through the shared lookup"
cov="$(printf '%s\n' 'set(CMAKE_CXX_COMPILER_ID Clang)' 'set(MSVC TRUE)' 'set(CMAKE_SYSTEM_PROCESSOR AMD64)' \
  "set(CMAKE_CXX_COMPILER \"${WORK}/clang-cl\")" 'set(CMAKE_BUILD_TYPE Debug)' "include(\"${HUB_CMAKE}/Tests.cmake\")" \
  'add_library(t INTERFACE)' 'myproject_enable_coverage(t)' 'get_target_property(_v t INTERFACE_LINK_LIBRARIES)' 'message(STATUS "LIBS<${_v}>")')"
t_assert_eq 'clang_rt.profile-x86_64' "$(prop LIBS "${cov}")" "coverage's runtime"

t_case "GCC's coverage counts are atomic, for tests that run threads"
gnu="$(printf '%s\n' 'set(CMAKE_CXX_COMPILER_ID GNU)' 'set(CMAKE_BUILD_TYPE Debug)' "include(\"${HUB_CMAKE}/Tests.cmake\")" \
  'add_library(t INTERFACE)' 'myproject_enable_coverage(t)' 'get_target_property(_v t INTERFACE_COMPILE_OPTIONS)' 'message(STATUS "OPTS<${_v}>")')"
t_assert_eq '--coverage;-fprofile-update=atomic;-O0;-g' "$(prop OPTS "${gnu}")" "GCC's coverage flags"

t_summary
