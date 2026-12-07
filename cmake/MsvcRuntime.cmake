# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

include_guard(GLOBAL)

# One MSVC runtime per build: a dependency sets its own in its directory scope, and lld-link refuses the mix.

# Resolves the Debug generator expression, so the two spellings of the Debug runtime compare equal.
function(kataglyphis_resolve_msvc_runtime value out_var)
  if(CMAKE_BUILD_TYPE STREQUAL "Debug")
    set(_debug "Debug")
  else()
    set(_debug "")
  endif()
  string(
    REPLACE "$<$<CONFIG:Debug>:Debug>"
            "${_debug}"
            _resolved
            "${value}")
  set(${out_var}
      "${_resolved}"
      PARENT_SCOPE)
endfunction()

# Every compiled target under <dir>, recursively: only these record a RuntimeLibrary.
function(kataglyphis_collect_compiled_targets dir out_var)
  set(_found "")
  get_property(
    _targets
    DIRECTORY "${dir}"
    PROPERTY BUILDSYSTEM_TARGETS)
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
    kataglyphis_collect_compiled_targets("${_subdir}" _sub_found)
    list(APPEND _found ${_sub_found})
  endforeach()
  set(${out_var}
      "${_found}"
      PARENT_SCOPE)
endfunction()

# Pins every compiled target under <dir> to the project's runtime; a no-op outside MSVC.
function(kataglyphis_force_msvc_runtime dir)
  if(NOT MSVC OR NOT DEFINED CMAKE_MSVC_RUNTIME_LIBRARY)
    return()
  endif()
  kataglyphis_collect_compiled_targets("${dir}" _targets)
  foreach(_target IN LISTS _targets)
    set_property(TARGET "${_target}" PROPERTY MSVC_RUNTIME_LIBRARY "${CMAKE_MSVC_RUNTIME_LIBRARY}")
  endforeach()
endfunction()

# FATAL_ERROR naming every compiled target under <dir> that would link another runtime than the project's.
function(kataglyphis_check_msvc_runtime dir)
  if(NOT MSVC OR NOT DEFINED CMAKE_MSVC_RUNTIME_LIBRARY)
    return()
  endif()
  kataglyphis_resolve_msvc_runtime("${CMAKE_MSVC_RUNTIME_LIBRARY}" _want)
  kataglyphis_collect_compiled_targets("${dir}" _targets)
  set(_bad "")
  foreach(_target IN LISTS _targets)
    get_target_property(_runtime "${_target}" MSVC_RUNTIME_LIBRARY)
    if(NOT _runtime)
      # Unset means CMake's default, which is the Debug CRT in a Debug build.
      set(_runtime "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
    endif()
    kataglyphis_resolve_msvc_runtime("${_runtime}" _have)
    if(NOT
       "${_have}"
       STREQUAL
       "${_want}")
      list(APPEND _bad "${_target} (${_have})")
    endif()
  endforeach()
  if(_bad)
    list(
      JOIN
      _bad
      "\n  "
      _bad_text)
    message(
      FATAL_ERROR
        "These targets would link another MSVC runtime than ${_want}, and lld-link would stop on "
        "/failifmismatch 'RuntimeLibrary':\n  ${_bad_text}\n"
        "Pin them with kataglyphis_force_msvc_runtime() (the hub's cmake/MsvcRuntime.cmake).")
  endif()
endfunction()
