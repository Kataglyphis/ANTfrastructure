# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

include_guard(GLOBAL)

# The absolute path of the hub's Cargo licence stager, for a consumer whose own wrapper runs it.
function(kataglyphis_cargo_license_stager out_var)
  get_filename_component(
    _stager
    "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../linux/scripts/06-packaging/stage-cargo-licenses.py"
    ABSOLUTE)
  set(${out_var}
      "${_stager}"
      PARENT_SCOPE)
endfunction()

# The stager's command as a list for add_custom_command; FORBID takes package globs, the budget caps the runtime tree.
function(kataglyphis_cargo_license_command out_var)
  cmake_parse_arguments(
    ARG
    ""
    "WORKSPACE;ROOT_PACKAGE;TARGET;POLICY;OUTPUT_DIR;MAX_RUNTIME_PACKAGES"
    "FORBID"
    ${ARGN})
  if(ARG_UNPARSED_ARGUMENTS
     OR NOT ARG_WORKSPACE
     OR NOT ARG_ROOT_PACKAGE
     OR NOT ARG_TARGET
     OR NOT ARG_POLICY
     OR NOT ARG_OUTPUT_DIR)
    message(
      FATAL_ERROR
        "kataglyphis_cargo_license_command needs WORKSPACE, ROOT_PACKAGE, TARGET, POLICY and OUTPUT_DIR, and no other argument.")
  endif()
  kataglyphis_cargo_license_stager(_stager)
  find_package(
    Python3
    COMPONENTS Interpreter
    REQUIRED)
  set(_command
      "${Python3_EXECUTABLE}"
      "${_stager}"
      --workspace
      "${ARG_WORKSPACE}"
      --root-package
      "${ARG_ROOT_PACKAGE}"
      --target
      "${ARG_TARGET}"
      --policy
      "${ARG_POLICY}"
      --output-dir
      "${ARG_OUTPUT_DIR}")
  foreach(_package IN LISTS ARG_FORBID)
    list(APPEND _command --forbid-package "${_package}")
  endforeach()
  if(DEFINED ARG_MAX_RUNTIME_PACKAGES)
    list(APPEND _command --max-runtime-packages "${ARG_MAX_RUNTIME_PACKAGES}")
  endif()
  set(${out_var}
      "${_command}"
      PARENT_SCOPE)
endfunction()
