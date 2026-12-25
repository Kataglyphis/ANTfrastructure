#!/usr/bin/env bash
# kataglyphis_add_fuzztest's Abseil floor and Windows NOMINMAX over fake FuzzTest and Abseil trees; no FuzzTest build, compiler or network.
set -u
# test-deps: cmake/*.cmake
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"

# fuzz_body <BuildDependencies.cmake text> <config.h text> <populate ON|OFF> [lines...]: fake trees, the lines, then kataglyphis_add_fuzztest.
fuzz_body() {
  local deps="$1" config="$2" populate="$3"
  shift 3
  printf '%s\n' "list(APPEND CMAKE_MODULE_PATH \"${HUB_CMAKE}\")" 'include(KataglyphisFuzzTest)' \
    'set(_fz "${CMAKE_CURRENT_SOURCE_DIR}/fz")' 'set(_ab "${CMAKE_CURRENT_SOURCE_DIR}/ab")' \
    "file(WRITE \"\${_fz}/cmake/BuildDependencies.cmake\" \"${deps}\")" \
    'file(WRITE "${_fz}/dummy.h" "")' \
    'file(WRITE "${_fz}/CMakeLists.txt" "add_library(fz_a OBJECT dummy.h)\nadd_library(fz_i INTERFACE)\nadd_subdirectory(sub)\n")' \
    'file(WRITE "${_fz}/sub/CMakeLists.txt" "add_library(fz_b OBJECT ../dummy.h)\n")' \
    'file(WRITE "${_ab}/CMakeLists.txt" "add_library(ab OBJECT \"${_fz}/dummy.h\")\n")' \
    "file(WRITE \"\${_ab}/absl/base/config.h\" \"${config}\")"
  if [ "${populate}" = ON ]; then
    printf '%s\n' 'include(FetchContent)' 'FetchContent_Declare(abseil-cpp SOURCE_DIR "${_ab}")' \
      'FetchContent_MakeAvailable(abseil-cpp)'
  fi
  printf '%s\n' "$@" 'kataglyphis_add_fuzztest("${_fz}")'
}

# lts <version> <patch>: config.h text of an Abseil LTS release.
lts() {
  printf '%s' "// ABSL_LTS_RELEASE_VERSION == 20300401 in a comment\n#define ABSL_LTS_RELEASE_VERSION $1\n#define ABSL_LTS_RELEASE_PATCH_LEVEL $2\n"
}

TAG_0817='set(absl_TAG 20260817.0)'

# configures <rc> <body> <text>: the configure exits <rc>, and its output, joined onto one line, names the text.
configures() {
  local out status
  t_capture_command out status cmake_fixture_output "$2"
  t_assert_eq "$1" "${status}" "the configure's exit status for: $3"
  t_assert_contains "$(cmake_fixture_joined "${out}")" "$3"
}

# target_values <cmake line> <target:PROPERTY>...: the fake trees under that line, then each target's property as target=value.
target_values() {
  local line="$1" pair
  shift
  cmake_fixture_output "$(fuzz_body "${TAG_0817}" "$(lts 20260817 0)" ON "${line}"
    for pair in "$@"; do
      printf '%s\n' "get_target_property(_v ${pair%%:*} ${pair#*:})" "message(STATUS \"VALUE ${pair%%:*}=\${_v}\")"
    done)" 2>&1 | sed -n 's/^-- VALUE \(.*\)$/\1/p' | paste -sd' ' -
}

DEFINES=(fz_a:COMPILE_DEFINITIONS fz_b:COMPILE_DEFINITIONS fz_i:INTERFACE_COMPILE_DEFINITIONS)
LINKS=(fz_a:LINK_LIBRARIES fz_b:LINK_LIBRARIES ab:LINK_LIBRARIES)

t_case "cmake is here: the cases below configure a real project"
t_assert_ok cmake --version

t_case "an Abseil equal to FuzzTest's absl_TAG passes"
configures 0 "$(fuzz_body "${TAG_0817}" "$(lts 20260817 0)" ON)" "Abseil 20260817.0 meets FuzzTest's absl_TAG 20260817.0"

t_case "a newer Abseil passes"
configures 0 "$(fuzz_body "${TAG_0817}" "$(lts 20261201 0)" ON)" "Abseil 20261201.0 meets FuzzTest's absl_TAG 20260817.0"

t_case "an older Abseil fails the configure and names both releases"
configures 1 "$(fuzz_body "${TAG_0817}" "$(lts 20260526 0)" ON)" "Abseil 20260526.0 is older than the 20260817.0 FuzzTest pins"

t_case "a lower patch level of the same LTS is older too"
configures 1 "$(fuzz_body 'set(absl_TAG 20260817.1)' "$(lts 20260817 0)" ON)" "Abseil 20260817.0 is older than the 20260817.1 FuzzTest pins"

t_case "a FuzzTest without an absl_TAG line fails"
configures 1 "$(fuzz_body 'set(absl_TAG master)' "$(lts 20260817 0)" ON)" "sets no absl_TAG: FuzzTest no longer pins an Abseil LTS"

t_case "an Abseil that is not an LTS release fails"
configures 1 "$(fuzz_body "${TAG_0817}" '#undef ABSL_LTS_RELEASE_VERSION\n' ON)" "is not an LTS release; FuzzTest pins 20260817.0"

t_case "an Abseil nobody populated fails"
configures 1 "$(fuzz_body "${TAG_0817}" "$(lts 20260817 0)" OFF)" "No populated FetchContent abseil-cpp"

t_case "Windows: both compiled FuzzTest targets get NOMINMAX, the INTERFACE one nothing"
t_assert_eq 'fz_a=NOMINMAX fz_b=NOMINMAX fz_i=_v-NOTFOUND' "$(target_values 'set(WIN32 TRUE)' "${DEFINES[@]}")" \
  "a FuzzTest source includes windows.h before std::min"

t_case "Linux: no FuzzTest target gets NOMINMAX"
t_assert_eq 'fz_a=_v-NOTFOUND fz_b=_v-NOTFOUND fz_i=_v-NOTFOUND' "$(target_values 'set(WIN32 FALSE)' "${DEFINES[@]}")" \
  "the define is for Windows only"

t_case "an ASan tree: every compiled FuzzTest and Abseil target takes the suite's ASan, a subdirectory's included"
_asan=kataglyphis_fuzztest_asan
t_assert_eq "fz_a=${_asan} fz_b=${_asan} ab=${_asan}" \
  "$(target_values 'set(myproject_ENABLE_SANITIZER_ADDRESS ON)' "${LINKS[@]}")" "Abseil's containers change layout under ASan"

t_case "a tree without ASan: no target links it"
t_assert_eq 'fz_a=_v-NOTFOUND fz_b=_v-NOTFOUND ab=_v-NOTFOUND' "$(target_values '' "${LINKS[@]}")" \
  "ASan is only for a tree that asked for it"

t_summary
