# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# Proves that the ONNX Runtime and GenAI a build found are the family's own: docs/chain-onnxruntime-in-cmake.md

include_guard(GLOBAL)

# The build compiles its source paths in through __FILE__; a bare directory proves nothing, since importers name it as data.
function(
  _kataglyphis_assert_chain_library
  what
  library
  linux_sources
  windows_sources)
  if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    set(_sources "${linux_sources}")
  elseif(CMAKE_SYSTEM_NAME STREQUAL "Windows")
    set(_sources "${windows_sources}")
  else()
    message(FATAL_ERROR "${what}: no chain build is known for '${CMAKE_SYSTEM_NAME}'.")
  endif()
  if(NOT EXISTS "${library}")
    message(FATAL_ERROR "${what}: ${library} is missing. Build inside the family image, or name its chain build.")
  endif()
  string(
    REPLACE "/"
            "[/\\\\]"
            _directory
            "${_sources}")
  file(
    STRINGS "${library}" _source_path
    LIMIT_COUNT 1
    REGEX "${_directory}[^ ]*\\.(cc|cpp|cxx|c|h|hpp|inc|cu|cuh)$")
  if(NOT _source_path)
    message(FATAL_ERROR "${what}: ${library} is not the family's chain build (no source path under ${_sources} in it). "
                        "A downloaded, distro or vendor build is not allowed.")
  endif()
endfunction()

# Refuses an ONNX Runtime that the chain did not build; it cannot tell two chain builds apart.
function(kataglyphis_assert_chain_onnxruntime library)
  _kataglyphis_assert_chain_library(
    "ONNX Runtime"
    "${library}"
    "/opt/onnxruntime/onnxruntime/core/"
    "C:/temp/onnx-src/onnxruntime/core/")
endfunction()

# The same for GenAI, over its whole checkout: on Linux its one source path is a dependency's, below build/.
function(kataglyphis_assert_chain_genai library)
  _kataglyphis_assert_chain_library(
    "ONNX Runtime GenAI"
    "${library}"
    "/opt/onnxruntime-genai/"
    "C:/temp/onnx-genai-src/")
endfunction()

# AMD's plugin MIGraphX module in the rocm image; the staging helper owns its name and its folder.
function(kataglyphis_amdgpu_ep_module out_module)
  # Found on PATH first: Windows starts WSL for a bare `bash`.
  find_program(
    _kataglyphis_bash
    bash
    NO_CACHE
    REQUIRED)
  execute_process(
    COMMAND
      "${_kataglyphis_bash}" -c
      [=[set -e; source "$1"; printf '%s/%s' "$(ort_amdgpu_ep_dir)" "${ORT_AMDGPU_EP_MODULE:?}"]=] _
      "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../linux/scripts/06-packaging/ort-runtime-bundle.sh"
    RESULT_VARIABLE _status
    OUTPUT_VARIABLE _module)
  if(NOT
     _status
     STREQUAL
     "0"
     OR NOT EXISTS "${_module}"
     OR IS_DIRECTORY "${_module}")
    message(FATAL_ERROR "AMD's plugin MIGraphX module is not at '${_module}'. Build inside the family's rocm image.")
  endif()
  set(${out_module}
      "${_module}"
      PARENT_SCOPE)
endfunction()
