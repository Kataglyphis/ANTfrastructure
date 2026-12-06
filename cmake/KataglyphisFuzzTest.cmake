# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# FuzzTest for a consumer: one ctest-registered suite, unit mode in its test trees, coverage-guided in a fuzzing tree.
# Order: kataglyphis_fuzztest_setup_flags after the project's options, kataglyphis_add_fuzztest after abseil,
# kataglyphis_add_fuzz_suite in the suite's directory.

include_guard(GLOBAL)

include(GTestDiscovery)
include(Sanitizers)

option(KATAGLYPHIS_FUZZING_MODE "Coverage-guided FuzzTest: its ASan and coverage on every target, the project's sanitizers off" OFF)
option(KATAGLYPHIS_RELEASE_TESTS "Also build the test suites, fuzz included in unit mode, in Release (the arm64 cross lane)" OFF)

# A macro: FuzzTest's flag setup writes CMAKE_<LANG>_FLAGS, which must reach the caller's directory scope.
macro(kataglyphis_fuzztest_setup_flags fuzztest_source_dir)
  if(KATAGLYPHIS_FUZZING_MODE)
    if(NOT CMAKE_CXX_COMPILER_ID MATCHES ".*Clang" OR MSVC)
      message(FATAL_ERROR "KATAGLYPHIS_FUZZING_MODE needs clang with the GNU driver; FuzzTest has no clang-cl fuzzing engine")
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
    myproject_enable_sanitizers(kataglyphis_fuzztest_asan ON OFF OFF OFF OFF)
  endif()
  _kataglyphis_fuzztest_compiled_targets("${fuzztest_binary_dir}" _targets)
  FetchContent_GetProperties(abseil-cpp BINARY_DIR _abseil_binary_dir)
  if(_abseil_binary_dir)
    _kataglyphis_fuzztest_compiled_targets("${_abseil_binary_dir}" _abseil_targets)
    list(APPEND _targets ${_abseil_targets})
  endif()
  foreach(_target IN LISTS _targets)
    get_target_property(_libraries "${_target}" LINK_LIBRARIES)
    if(NOT "kataglyphis_fuzztest_asan" IN_LIST _libraries)
      set_property(
        TARGET "${_target}"
        APPEND
        PROPERTY LINK_LIBRARIES kataglyphis_fuzztest_asan)
    endif()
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
  add_subdirectory("${fuzztest_source_dir}" "${_binary_dir}" EXCLUDE_FROM_ALL SYSTEM)

  # json_grammar runs a target-arch generator at build time, which a cross build cannot; no suite uses grammars.
  foreach(_grammar_target json_grammar antlr4_static antlr4_shared grammar_domain_code_generator)
    if(TARGET ${_grammar_target})
      set_target_properties(${_grammar_target} PROPERTIES EXCLUDE_FROM_ALL TRUE)
    endif()
  endforeach()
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
