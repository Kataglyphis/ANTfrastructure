# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# For an MSI that CPack does not build: cmake -DLICENSE_INPUT=LICENSE -DLICENSE_OUTPUT=License.rtf -P WriteLicenseRtf.cmake
cmake_minimum_required(VERSION 3.20)
if(NOT DEFINED LICENSE_INPUT OR NOT DEFINED LICENSE_OUTPUT)
  message(FATAL_ERROR "LICENSE_INPUT and LICENSE_OUTPUT are required")
endif()
include("${CMAKE_CURRENT_LIST_DIR}/CPackCommon.cmake")
kataglyphis_write_license_rtf("${LICENSE_INPUT}" "${LICENSE_OUTPUT}")
