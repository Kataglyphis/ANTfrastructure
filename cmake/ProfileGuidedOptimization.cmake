# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# KATAGLYPHIS_PGO instruments or optimizes one target; see docs/cmake-product-build.md#pgo for the driver's side.
include_guard(GLOBAL)

set(KATAGLYPHIS_PGO
    "OFF"
    CACHE STRING "Profile-guided optimization: OFF, GENERATE (instrument) or USE (read KATAGLYPHIS_PGO_PROFILE)")
set_property(
  CACHE KATAGLYPHIS_PGO
  PROPERTY STRINGS
           OFF
           GENERATE
           USE)
set(KATAGLYPHIS_PGO_PROFILE
    ""
    CACHE FILEPATH "The merged .profdata that KATAGLYPHIS_PGO=USE reads")

# lld-link adds no profile runtime for /clang: flags, so clang-cl's own is linked by name; feature names the error's owner.
function(kataglyphis_link_clang_profile_runtime target feature)
  execute_process(
    COMMAND ${CMAKE_CXX_COMPILER} --print-resource-dir
    RESULT_VARIABLE _rc
    OUTPUT_VARIABLE _resource_dir
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(NOT
     _rc
     EQUAL
     0
     OR "${_resource_dir}" STREQUAL "")
    message(FATAL_ERROR "${feature} was requested, but '${CMAKE_CXX_COMPILER} --print-resource-dir' failed "
                        "(exit ${_rc}); cannot locate the clang profile runtime to link.")
  endif()
  set(_arch x86_64)
  if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(ARM64|arm64|aarch64)$")
    set(_arch aarch64)
  endif()
  set(_runtime "${_resource_dir}/lib/windows/clang_rt.profile-${_arch}.lib")
  if(NOT EXISTS "${_runtime}")
    message(FATAL_ERROR "${feature} was requested, but the clang-cl profile runtime is missing: ${_runtime}")
  endif()
  target_link_directories(${target} INTERFACE "${_resource_dir}/lib/windows")
  target_link_libraries(${target} INTERFACE clang_rt.profile-${_arch})
endfunction()

# Clang only: the driver merges with llvm-profdata, and GCC neither writes nor reads that format.
function(kataglyphis_enable_pgo target)
  if("${KATAGLYPHIS_PGO}" STREQUAL "OFF" OR "${KATAGLYPHIS_PGO}" STREQUAL "")
    return()
  endif()
  if(NOT
     KATAGLYPHIS_PGO
     MATCHES
     "^(GENERATE|USE)$")
    message(FATAL_ERROR "KATAGLYPHIS_PGO is OFF, GENERATE or USE, not '${KATAGLYPHIS_PGO}'")
  endif()
  if(NOT
     CMAKE_CXX_COMPILER_ID
     MATCHES
     "Clang")
    message(
      FATAL_ERROR "KATAGLYPHIS_PGO writes and reads LLVM profiles, so it needs Clang, not '${CMAKE_CXX_COMPILER_ID}'")
  endif()
  set(_driver "")
  if(MSVC)
    set(_driver "/clang:")
  endif()
  if(KATAGLYPHIS_PGO STREQUAL "GENERATE")
    message(STATUS "PGO: ${target} is instrumented; LLVM_PROFILE_FILE names the profiles its runs write")
    target_compile_options(${target} INTERFACE ${_driver}-fprofile-generate)
    if(MSVC)
      kataglyphis_link_clang_profile_runtime(${target} "KATAGLYPHIS_PGO=GENERATE")
    else()
      target_link_options(${target} INTERFACE -fprofile-generate)
    endif()
    return()
  endif()
  if(NOT IS_ABSOLUTE "${KATAGLYPHIS_PGO_PROFILE}" OR NOT EXISTS "${KATAGLYPHIS_PGO_PROFILE}")
    message(FATAL_ERROR "KATAGLYPHIS_PGO=USE reads KATAGLYPHIS_PGO_PROFILE, an absolute path to a .profdata, "
                        "not '${KATAGLYPHIS_PGO_PROFILE}'")
  endif()
  message(STATUS "PGO: ${target} reads ${KATAGLYPHIS_PGO_PROFILE}")
  # A profile trained on an older commit still helps; its stale functions would otherwise fail a warnings-as-errors build.
  target_compile_options(
    ${target}
    INTERFACE "${_driver}-fprofile-use=${KATAGLYPHIS_PGO_PROFILE}"
              ${_driver}-Wno-profile-instr-out-of-date
              ${_driver}-Wno-profile-instr-unprofiled
              ${_driver}-Wno-backend-plugin)
endfunction()
