# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

include_guard(GLOBAL)

# Routes GNU module compiles through the header-unit launcher; call after enable_language(CXX), before the first target.
function(kataglyphis_enable_gcc_header_units)
  # Unset until a language is enabled; skipping then would leave the launcher off without a word.
  if(NOT CMAKE_CXX_COMPILER_ID)
    message(
      FATAL_ERROR
        "kataglyphis_enable_gcc_header_units: call it after enable_language(CXX), the compiler is not known yet")
  endif()
  if(NOT
     CMAKE_CXX_COMPILER_ID
     STREQUAL
     "GNU")
    return()
  endif()

  cmake_parse_arguments(
    ARG
    ""
    "HEADER_MAP"
    "DROP_DEFINE_PREFIXES;DROP_FLAG_PREFIXES;DROP_INCLUDE_PREFIXES;CANONICAL_FLAGS"
    ${ARGN})
  if(ARG_UNPARSED_ARGUMENTS OR NOT ARG_HEADER_MAP)
    message(
      FATAL_ERROR
        "kataglyphis_enable_gcc_header_units needs HEADER_MAP <file.json>, with optional DROP_DEFINE_PREFIXES, DROP_FLAG_PREFIXES, DROP_INCLUDE_PREFIXES and CANONICAL_FLAGS"
    )
  endif()

  get_filename_component(
    _map
    "${ARG_HEADER_MAP}"
    ABSOLUTE
    BASE_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}")
  if(NOT EXISTS "${_map}")
    message(FATAL_ERROR "kataglyphis_enable_gcc_header_units: header map not found: ${_map}")
  endif()

  get_filename_component(_script "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../linux/scripts/gcc_header_unit_launcher.py"
                         ABSOLUTE)
  if(Python3_EXECUTABLE)
    set(_python "${Python3_EXECUTABLE}")
  else()
    set(_python python3)
  endif()

  # A launcher already in place (the guarded sccache script, say) stays in front of the compiler.
  set(_prefix ${CMAKE_CXX_COMPILER_LAUNCHER})
  if("${_prefix}" MATCHES "gcc_header_unit_launcher")
    return()
  endif()

  set(_root "${CMAKE_BINARY_DIR}/header-units")
  set(_launcher
      ${_python}
      "${_script}"
      --root
      "${_root}"
      --map
      "${_map}")
  foreach(_name IN LISTS ARG_DROP_DEFINE_PREFIXES)
    if(_name MATCHES "^-")
      message(
        FATAL_ERROR "kataglyphis_enable_gcc_header_units: DROP_DEFINE_PREFIXES takes macro names, not -D: ${_name}")
    endif()
    list(
      APPEND
      _launcher
      --drop-define-prefix
      "${_name}")
  endforeach()
  foreach(_flag IN LISTS ARG_DROP_FLAG_PREFIXES)
    if(NOT
       _flag
       MATCHES
       "^-")
      message(
        FATAL_ERROR "kataglyphis_enable_gcc_header_units: DROP_FLAG_PREFIXES takes flags that start with -: ${_flag}")
    endif()
    # The = form: argparse would read a value that starts with - as a flag of its own.
    list(APPEND _launcher "--drop-flag-prefix=${_flag}")
  endforeach()
  foreach(_dir IN LISTS ARG_DROP_INCLUDE_PREFIXES)
    if(NOT
       _dir
       MATCHES
       "^/")
      message(
        FATAL_ERROR "kataglyphis_enable_gcc_header_units: DROP_INCLUDE_PREFIXES takes absolute directories: ${_dir}")
    endif()
    list(
      APPEND
      _launcher
      --drop-include-prefix
      "${_dir}")
  endforeach()
  foreach(_pair IN LISTS ARG_CANONICAL_FLAGS)
    if(NOT
       _pair
       MATCHES
       "^-[^=]+=-")
      message(FATAL_ERROR "kataglyphis_enable_gcc_header_units: CANONICAL_FLAGS takes FROM=TO flags: ${_pair}")
    endif()
    list(APPEND _launcher "--canonical-flag=${_pair}")
  endforeach()
  list(APPEND _launcher --)

  set(CMAKE_CXX_COMPILER_LAUNCHER
      ${_launcher} ${_prefix}
      PARENT_SCOPE)
  message(STATUS "GCC header units: ${_root}")
endfunction()
