# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# A CPack pre-build script: makensis 3.13 cannot open a staged path of 260 characters, so name each one first.
if(NOT
   CPACK_GENERATOR
   STREQUAL
   "NSIS")
  return()
endif()
if(NOT IS_DIRECTORY "${CPACK_TEMPORARY_INSTALL_DIRECTORY}")
  message(FATAL_ERROR "CPackNsisPathCheck: no staged tree at '${CPACK_TEMPORARY_INSTALL_DIRECTORY}'")
endif()
file(
  GLOB_RECURSE _kg_nsis_paths
  LIST_DIRECTORIES true
  "${CPACK_TEMPORARY_INSTALL_DIRECTORY}/*")
set(_kg_nsis_too_long "")
foreach(_kg_nsis_path IN LISTS _kg_nsis_paths)
  string(LENGTH "${_kg_nsis_path}" _kg_nsis_length)
  if(_kg_nsis_length GREATER_EQUAL 260)
    list(APPEND _kg_nsis_too_long "${_kg_nsis_length} ${_kg_nsis_path}")
  endif()
endforeach()
if(_kg_nsis_too_long)
  list(
    JOIN
    _kg_nsis_too_long
    "\n  "
    _kg_nsis_lines)
  message(
    FATAL_ERROR
      "CPackNsisPathCheck: makensis cannot read these staged paths of 260 characters or more:\n  ${_kg_nsis_lines}\n"
      "Build from a shorter root or pass SHORT_WINDOWS_FILE_NAME (docs/adopting-in-a-new-project.md#nsis-setups).")
endif()
