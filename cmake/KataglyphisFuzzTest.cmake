# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# FuzzTest for a consumer, one ctest-registered suite; call order and trees: cmake/README.md § Fuzzing.

include_guard(GLOBAL)

include(GTestDiscovery)
include(Sanitizers)

option(KATAGLYPHIS_FUZZING_MODE
       "Coverage-guided FuzzTest: its ASan and coverage on every target, the project's sanitizers off" OFF)
option(KATAGLYPHIS_RELEASE_TESTS
       "Also build the test suites, fuzz included in unit mode, in Release (the arm64 cross lane)" OFF)

# A macro: FuzzTest's flag setup writes CMAKE_<LANG>_FLAGS, which must reach the caller's directory scope.
macro(kataglyphis_fuzztest_setup_flags fuzztest_source_dir)
  if(KATAGLYPHIS_FUZZING_MODE)
    if(NOT
       CMAKE_CXX_COMPILER_ID
       MATCHES
       ".*Clang"
       OR MSVC)
      message(
        FATAL_ERROR "KATAGLYPHIS_FUZZING_MODE needs clang with the GNU driver; FuzzTest has no clang-cl fuzzing engine")
    endif()
    if(myproject_ENABLE_SANITIZER_ADDRESS
       OR myproject_ENABLE_SANITIZER_UNDEFINED
       OR myproject_ENABLE_SANITIZER_THREAD)
      message(FATAL_ERROR "KATAGLYPHIS_FUZZING_MODE brings FuzzTest's own ASan; turn myproject's sanitizers off")
    endif()
    set(FUZZTEST_FUZZING_MODE ON)
    include("${fuzztest_source_dir}/cmake/FuzzTestFlagSetup.cmake")
    fuzztest_setup_fuzzing_flags()
    # At -O0 the trace-cmp hook recurses through an uninlined, itself instrumented std::atomic load.
    string(APPEND CMAKE_CXX_FLAGS_DEBUG " -O1")
    string(APPEND CMAKE_C_FLAGS_DEBUG " -O1")
  endif()
endmacro()

# Whether this tree builds FuzzTest and the suite: clang or clang-cl, Debug or a Release test tree, never under TSan.
function(kataglyphis_fuzztest_enabled out_var)
  set(_enabled OFF)
  if(BUILD_TESTING
     AND CMAKE_CXX_COMPILER_ID MATCHES ".*Clang"
     AND (CMAKE_SYSTEM_NAME STREQUAL "Linux" OR WIN32)
     AND NOT myproject_ENABLE_SANITIZER_THREAD
     AND (CMAKE_BUILD_TYPE STREQUAL "Debug" OR (CMAKE_BUILD_TYPE STREQUAL "Release" AND KATAGLYPHIS_RELEASE_TESTS)))
    set(_enabled ON)
  endif()
  set(${out_var}
      ${_enabled}
      PARENT_SCOPE)
endfunction()

# Adds Test/<suite> for each suite listed under the build type; Release needs KATAGLYPHIS_RELEASE_TESTS, fuzz a tree that builds it.
function(kataglyphis_add_test_suites)
  cmake_parse_arguments(
    PARSE_ARGV
    0
    _suites
    ""
    ""
    "DEBUG;RELWITHDEBINFO;RELEASE")
  if(_suites_UNPARSED_ARGUMENTS)
    message(FATAL_ERROR "kataglyphis_add_test_suites: '${_suites_UNPARSED_ARGUMENTS}' names no build type")
  endif()
  string(TOUPPER "${CMAKE_BUILD_TYPE}" _build_type)
  set(_chosen ${_suites_${_build_type}})
  if(_build_type STREQUAL "RELEASE" AND NOT KATAGLYPHIS_RELEASE_TESTS)
    set(_chosen "")
  endif()
  kataglyphis_fuzztest_enabled(_fuzz)
  if(NOT _fuzz)
    list(REMOVE_ITEM _chosen fuzz)
  endif()
  foreach(_suite IN LISTS _chosen)
    add_subdirectory("Test/${_suite}")
  endforeach()
  list(
    JOIN
    _chosen
    ", "
    _names)
  message(STATUS "Test suites for CMAKE_BUILD_TYPE='${CMAKE_BUILD_TYPE}': ${_names}")
endfunction()

function(_kataglyphis_fuzztest_compiled_targets dir out_var)
  get_property(
    _targets
    DIRECTORY "${dir}"
    PROPERTY BUILDSYSTEM_TARGETS)
  set(_found "")
  foreach(_target IN LISTS _targets)
    get_target_property(_type "${_target}" TYPE)
    if(_type MATCHES "^(STATIC_LIBRARY|SHARED_LIBRARY|MODULE_LIBRARY|OBJECT_LIBRARY|EXECUTABLE)$")
      list(APPEND _found "${_target}")
    endif()
  endforeach()
  get_property(
    _subdirs
    DIRECTORY "${dir}"
    PROPERTY SUBDIRECTORIES)
  foreach(_subdir IN LISTS _subdirs)
    _kataglyphis_fuzztest_compiled_targets("${_subdir}" _sub_found)
    list(APPEND _found ${_sub_found})
  endforeach()
  set(${out_var}
      "${_found}"
      PARENT_SCOPE)
endfunction()

# Abseil's containers change layout under ASan, so abseil, FuzzTest and its fetches take the suite's ASan.
function(_kataglyphis_fuzztest_match_address_sanitizer fuzztest_binary_dir)
  if(KATAGLYPHIS_FUZZING_MODE OR NOT myproject_ENABLE_SANITIZER_ADDRESS)
    return()
  endif()
  if(NOT TARGET kataglyphis_fuzztest_asan)
    add_library(kataglyphis_fuzztest_asan INTERFACE)
    myproject_enable_sanitizers(
      kataglyphis_fuzztest_asan
      ON
      OFF
      OFF
      OFF
      OFF)
  endif()
  _kataglyphis_fuzztest_compiled_targets("${fuzztest_binary_dir}" _targets)
  FetchContent_GetProperties(abseil-cpp BINARY_DIR _abseil_binary_dir)
  if(_abseil_binary_dir)
    _kataglyphis_fuzztest_compiled_targets("${_abseil_binary_dir}" _abseil_targets)
    list(APPEND _targets ${_abseil_targets})
  endif()
  foreach(_target IN LISTS _targets)
    get_target_property(_libraries "${_target}" LINK_LIBRARIES)
    if(NOT
       "kataglyphis_fuzztest_asan"
       IN_LIST
       _libraries)
      set_property(
        TARGET "${_target}"
        APPEND
        PROPERTY LINK_LIBRARIES kataglyphis_fuzztest_asan)
    endif()
  endforeach()
endfunction()

# The first abseil-cpp declaration wins over FuzzTest's own, and an older Abseil only fails later as a missing absl:: target.
function(_kataglyphis_fuzztest_check_abseil_floor fuzztest_source_dir abseil_source_dir)
  set(_tag_regex "^set\\(absl_TAG[ \t]+([0-9]+\\.[0-9]+)[ \t]*\\)")
  set(_dependencies "${fuzztest_source_dir}/cmake/BuildDependencies.cmake")
  set(_tag_lines "")
  if(EXISTS "${_dependencies}")
    file(STRINGS "${_dependencies}" _tag_lines REGEX "${_tag_regex}")
  endif()
  if(NOT
     _tag_lines
     MATCHES
     "${_tag_regex}")
    message(FATAL_ERROR "${_dependencies} sets no absl_TAG: FuzzTest no longer pins an Abseil LTS; "
                        "check its Abseil before moving the pin")
  endif()
  set(_wanted "${CMAKE_MATCH_1}")

  set(_config "${abseil_source_dir}/absl/base/config.h")
  if(NOT abseil_source_dir OR NOT EXISTS "${_config}")
    message(FATAL_ERROR "No populated FetchContent abseil-cpp (no ${_config}); "
                        "declare and populate Abseil before kataglyphis_add_fuzztest")
  endif()
  file(STRINGS "${_config}" _lts_lines REGEX "^#define[ \t]+ABSL_LTS_RELEASE_(VERSION|PATCH_LEVEL)[ \t]+[0-9]+")
  set(_version "")
  set(_patch "")
  foreach(_line IN LISTS _lts_lines)
    if(_line MATCHES "^#define[ \t]+ABSL_LTS_RELEASE_VERSION[ \t]+([0-9]+)")
      set(_version "${CMAKE_MATCH_1}")
    elseif(_line MATCHES "^#define[ \t]+ABSL_LTS_RELEASE_PATCH_LEVEL[ \t]+([0-9]+)")
      set(_patch "${CMAKE_MATCH_1}")
    endif()
  endforeach()
  if(_version STREQUAL "" OR _patch STREQUAL "")
    message(FATAL_ERROR "Abseil at ${abseil_source_dir} is not an LTS release; FuzzTest pins ${_wanted}")
  endif()
  set(_have "${_version}.${_patch}")
  if(_have VERSION_LESS _wanted)
    message(FATAL_ERROR "Abseil ${_have} is older than the ${_wanted} FuzzTest pins in ${_dependencies}; "
                        "the first abseil-cpp declaration wins, so raise the consumer's tag")
  endif()
  message(STATUS "Abseil ${_have} meets FuzzTest's absl_TAG ${_wanted}")
endfunction()

# A FuzzTest source includes windows.h before std::min; PRIVATE keeps the define off the consumer's own code.
function(_kataglyphis_fuzztest_define_nominmax fuzztest_binary_dir)
  if(NOT WIN32)
    return()
  endif()
  _kataglyphis_fuzztest_compiled_targets("${fuzztest_binary_dir}" _targets)
  foreach(_target IN LISTS _targets)
    target_compile_definitions("${_target}" PRIVATE NOMINMAX)
  endforeach()
endfunction()

# Adds FuzzTest (and its ANTLR, RE2 and grammar fetches) out of the default and install graphs; needs abseil declared first.
function(kataglyphis_add_fuzztest fuzztest_source_dir)
  include(FetchContent)
  set(FUZZTEST_FUZZING_MODE
      ${KATAGLYPHIS_FUZZING_MODE}
      CACHE BOOL "Set from KATAGLYPHIS_FUZZING_MODE (KataglyphisFuzzTest.cmake)" FORCE)
  set(RE2_INSTALL
      OFF
      CACHE BOOL "No install rules for FuzzTest's RE2" FORCE)
  set(ANTLR_BUILD_CPP_TESTS
      OFF
      CACHE BOOL "Skip the ANTLR runtime's own tests" FORCE)
  if(WIN32)
    # ANTLR's static-CRT default would put its objects on another runtime than the project's /MD.
    set(WITH_STATIC_CRT
        OFF
        CACHE BOOL "The ANTLR runtime on the dynamic CRT" FORCE)
    set(ANTLR_BUILD_SHARED
        OFF
        CACHE BOOL "Static-only ANTLR runtime" FORCE)
  endif()

  set(_binary_dir "${CMAKE_CURRENT_BINARY_DIR}/FUZZTEST")
  add_subdirectory(
    "${fuzztest_source_dir}"
    "${_binary_dir}"
    EXCLUDE_FROM_ALL
    SYSTEM)
  # Fails the configure below FuzzTest's absl_TAG, before generate reports it as a missing absl:: target.
  FetchContent_GetProperties(abseil-cpp SOURCE_DIR _abseil_source_dir)
  _kataglyphis_fuzztest_check_abseil_floor("${fuzztest_source_dir}" "${_abseil_source_dir}")

  # json_grammar runs a target-arch generator at build time, which a cross build cannot; no suite uses grammars.
  foreach(
    _grammar_target
    json_grammar
    antlr4_static
    antlr4_shared
    grammar_domain_code_generator)
    if(TARGET ${_grammar_target})
      set_target_properties(${_grammar_target} PROPERTIES EXCLUDE_FROM_ALL TRUE)
    endif()
  endforeach()
  _kataglyphis_fuzztest_define_nominmax("${_binary_dir}")
  if(MSVC)
    foreach(_antlr_target antlr4_static antlr4_shared)
      if(TARGET ${_antlr_target})
        # ANTLR 4.13.2's ProfilingATNSimulator.cpp uses <chrono> without including it.
        target_compile_options(${_antlr_target} PRIVATE /FIchrono)
        if(CMAKE_MSVC_RUNTIME_LIBRARY)
          set_property(TARGET ${_antlr_target} PROPERTY MSVC_RUNTIME_LIBRARY "${CMAKE_MSVC_RUNTIME_LIBRARY}")
        else()
          set_property(TARGET ${_antlr_target} PROPERTY MSVC_RUNTIME_LIBRARY MultiThreadedDLL)
        endif()
      endif()
    endforeach()
  endif()

  # ANTLR's install rule reads LICENSE.txt two levels above its source, which is the build root when fetched.
  if(EXISTS "${CMAKE_BINARY_DIR}/_deps/antlr_cpp-src/LICENSE.txt" AND NOT EXISTS "${CMAKE_BINARY_DIR}/LICENSE.txt")
    file(COPY_FILE "${CMAKE_BINARY_DIR}/_deps/antlr_cpp-src/LICENSE.txt" "${CMAKE_BINARY_DIR}/LICENSE.txt")
  endif()

  _kataglyphis_fuzztest_match_address_sanitizer("${_binary_dir}")
endfunction()

# kataglyphis_add_fuzz_suite(<target> SOURCES <src>... [LINK <lib>...] [WORKING_DIRECTORY <dir>]): one suite, ctest-registered.
function(kataglyphis_add_fuzz_suite target)
  cmake_parse_arguments(
    _FUZZ
    ""
    "WORKING_DIRECTORY"
    "SOURCES;LINK"
    ${ARGN})
  if(_FUZZ_UNPARSED_ARGUMENTS)
    message(FATAL_ERROR "kataglyphis_add_fuzz_suite(${target}): unexpected argument(s) '${_FUZZ_UNPARSED_ARGUMENTS}'")
  endif()
  if(NOT _FUZZ_SOURCES)
    message(FATAL_ERROR "kataglyphis_add_fuzz_suite(${target}): SOURCES is empty")
  endif()
  if(NOT COMMAND link_fuzztest)
    message(FATAL_ERROR "kataglyphis_add_fuzz_suite(${target}): call kataglyphis_add_fuzztest first "
                        "(and only where kataglyphis_fuzztest_enabled says ON)")
  endif()

  add_executable(${target} ${_FUZZ_SOURCES})
  target_link_libraries(${target} PRIVATE ${_FUZZ_LINK})
  if(MSVC AND CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
    # /MD has no UBSan runtime without ASan, so UBSan traps.
    target_compile_options(${target} PRIVATE -fsanitize-trap=undefined)
  endif()
  link_fuzztest(${target})

  if(_FUZZ_WORKING_DIRECTORY)
    kataglyphis_register_gtest_target(${target} WORKING_DIRECTORY "${_FUZZ_WORKING_DIRECTORY}")
  else()
    kataglyphis_register_gtest_target(${target})
  endif()
endfunction()
