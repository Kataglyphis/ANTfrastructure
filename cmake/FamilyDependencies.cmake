# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

include_guard(GLOBAL)
include(FetchContent)

# Declares the family's pin of each named package; the consumer sets its options and calls FetchContent_MakeAvailable.
function(kataglyphis_declare_dependencies)
  if(NOT ARGN)
    message(FATAL_ERROR "kataglyphis_declare_dependencies: name at least one package.")
  endif()
  foreach(_name IN LISTS ARGN)
    if(_name STREQUAL "abseil-cpp")
      # SYSTEM spares -Werror its headers' warnings; under it clang-cl misparses Abseil's function_ref.h.
      set(_system SYSTEM)
      if(CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC")
        set(_system "")
      endif()
      FetchContent_Declare(
        abseil-cpp
        GIT_REPOSITORY https://github.com/abseil/abseil-cpp.git
        # At least FuzzTest's absl_TAG, which kataglyphis_add_fuzztest checks.
        # renovate: datasource=github-tags depName=abseil/abseil-cpp versioning=loose
        GIT_TAG 20260817.0
        GIT_SHALLOW 1
        ${_system}
      )
    elseif(_name STREQUAL "googletest")
      # The release asset, whose digest GitHub publishes; Renovate skips a hashed archive, so URL and hash move by hand.
      FetchContent_Declare(
        googletest
        URL https://github.com/google/googletest/releases/download/v1.18.0/googletest-1.18.0.tar.gz
        URL_HASH SHA256=6e3191c1455468b3fc35a417fb565c1c5071aee1b7e7f85e30cf48a98d37d8b5
        EXCLUDE_FROM_ALL
        SYSTEM
      )
    elseif(_name STREQUAL "GSL")
      FetchContent_Declare(
        GSL
        GIT_REPOSITORY https://github.com/microsoft/GSL.git
        # renovate: datasource=github-tags depName=microsoft/GSL
        GIT_TAG v5.0.1
      )
    elseif(_name STREQUAL "Corrosion")
      # A commit, not v0.6.1: that tag lacks the CARGO_HOME and cxxbridge-cmd fixes; move to the first tag after it.
      FetchContent_Declare(
        Corrosion
        GIT_REPOSITORY https://github.com/corrosion-rs/corrosion.git
        GIT_TAG c4786e7ae2d5ade784aca29448df362c874ed04e
      )
    else()
      message(FATAL_ERROR "kataglyphis_declare_dependencies: the hub pins no '${_name}'.")
    endif()
  endforeach()
endfunction()
