#!/usr/bin/env bash
# force pins each compiled target to the project's runtime, check refuses one that would link another (CMake copies the variable at creation).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"

# msvc_body <cmake body>: the module, an MSVC project with a subdirectory holding one OBJECT target, then the body.
msvc_body() {
  cat <<CMAKE
include("${HUB_CMAKE}/MsvcRuntime.cmake")
set(MSVC TRUE)
file(WRITE "\${CMAKE_CURRENT_SOURCE_DIR}/dummy.h" "")
file(MAKE_DIRECTORY "\${CMAKE_CURRENT_SOURCE_DIR}/sub")
file(WRITE "\${CMAKE_CURRENT_SOURCE_DIR}/sub/CMakeLists.txt" "add_library(s OBJECT \"\${CMAKE_CURRENT_SOURCE_DIR}/dummy.h\")\n")
$1
CMAKE
}

# args_of <cmake body>: the ARG<...> values the body prints, space-separated.
args_of() {
  cmake_fixture_output "$(msvc_body "$1")" | sed -n 's/.*ARG<\(.*\)>$/\1/p' | paste -sd' ' -
}

# runs <cmake body>: exits 0 when the configure passes.
runs() {
  cmake_fixture_output "$(msvc_body "$1")" >/dev/null 2>&1
}

# refused <cmake body> <text>: the msvc body refuses with the text.
refused() {
  cmake_fixture_refused "$(msvc_body "$1")" "$2"
}

# probe_body <lines...>: the lines, then a's runtime as ARG<...> after force has run.
probe_body() {
  printf '%s\n' "$@"
  printf '%s\n' 'kataglyphis_force_msvc_runtime("${CMAKE_CURRENT_SOURCE_DIR}")' \
    'get_target_property(_a a MSVC_RUNTIME_LIBRARY)' 'message(STATUS "ARG<${_a}>")'
}

# check_body <build type> <runtime> [property]: a, made before the runtime is set, then the check; the property is set when given.
check_body() {
  printf '%s\n' "set(CMAKE_BUILD_TYPE $1)" 'add_library(a OBJECT dummy.h)' "set(CMAKE_MSVC_RUNTIME_LIBRARY \"$2\")"
  if [ -n "${3:-}" ]; then printf '%s\n' "set_property(TARGET a PROPERTY MSVC_RUNTIME_LIBRARY \"$3\")"; fi
  printf '%s\n' 'kataglyphis_check_msvc_runtime("${CMAKE_CURRENT_SOURCE_DIR}")'
}

t_case "the resolver turns the Debug generator expression into the Debug CRT only in a Debug build"
t_assert_eq 'MultiThreadedDLL' "$(args_of '
set(CMAKE_BUILD_TYPE Release)
kataglyphis_resolve_msvc_runtime("MultiThreaded$<$<CONFIG:Debug>:Debug>DLL" _r)
message(STATUS "ARG<${_r}>")')" "a Release build drops the generator expression"
t_assert_eq 'MultiThreadedDebugDLL' "$(args_of '
set(CMAKE_BUILD_TYPE Debug)
kataglyphis_resolve_msvc_runtime("MultiThreaded$<$<CONFIG:Debug>:Debug>DLL" _r)
message(STATUS "ARG<${_r}>")')" "a Debug build resolves it to the Debug CRT"

t_case "force pins every compiled target under the directory, a subdirectory's included"
t_assert_eq 'MultiThreadedDLL MultiThreadedDLL' "$(args_of '
add_library(a OBJECT dummy.h)
add_subdirectory(sub)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreadedDLL")
kataglyphis_force_msvc_runtime("${CMAKE_CURRENT_SOURCE_DIR}")
get_target_property(_a a MSVC_RUNTIME_LIBRARY)
get_target_property(_s s MSVC_RUNTIME_LIBRARY)
message(STATUS "ARG<${_a}>")
message(STATUS "ARG<${_s}>")')" "both targets, made before the variable was set, take the project's runtime"

t_case "the collector lists every kind of target that compiles, and no interface library or custom target"
t_assert_eq 'st;sh;mo;ob;ex' "$(args_of '
add_library(st STATIC dummy.h)
add_library(sh SHARED dummy.h)
add_library(mo MODULE dummy.h)
add_library(ob OBJECT dummy.h)
add_executable(ex dummy.h)
add_library(in INTERFACE)
add_custom_target(cu)
kataglyphis_collect_compiled_targets("${CMAKE_CURRENT_SOURCE_DIR}" _targets)
message(STATUS "ARG<${_targets}>")')" "Abseil and FuzzTest are static libraries, and every test is an executable"

t_case "force leaves the targets alone outside MSVC, and when the project sets no runtime"
t_assert_eq '_a-NOTFOUND' "$(args_of "$(probe_body 'set(MSVC FALSE)' 'add_library(a OBJECT dummy.h)' 'set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreadedDLL")')")" "not MSVC: nothing is pinned"
t_assert_eq '_a-NOTFOUND' "$(args_of "$(probe_body 'add_library(a OBJECT dummy.h)')")" "no runtime set: nothing is pinned"

t_case "check passes once force has pinned every target, the subdirectory's included"
t_assert_ok runs '
set(CMAKE_BUILD_TYPE Release)
add_library(a OBJECT dummy.h)
add_subdirectory(sub)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreadedDLL")
kataglyphis_force_msvc_runtime("${CMAKE_CURRENT_SOURCE_DIR}")
kataglyphis_check_msvc_runtime("${CMAKE_CURRENT_SOURCE_DIR}")'

t_case "check passes when the Debug generator expression and its resolved spelling name the same runtime"
t_assert_ok runs "$(check_body Debug 'MultiThreaded$<$<CONFIG:Debug>:Debug>DLL' MultiThreadedDebugDLL)"

t_case "check fails naming the target that would link another runtime, and the fix"
mismatch="$(check_body Release MultiThreadedDLL MultiThreadedDebugDLL)"
refused "${mismatch}" 'a (MultiThreadedDebugDLL)'
refused "${mismatch}" 'Pin them with kataglyphis_force_msvc_runtime()'

t_case "an unset runtime is CMake's default, the Debug CRT in a Debug build"
refused "$(check_body Debug MultiThreadedDLL)" 'a (MultiThreadedDebugDLL)'

t_summary
