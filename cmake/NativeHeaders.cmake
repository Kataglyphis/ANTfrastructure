# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# SYSTEM, because the consumer's warning and lint policies are for its own code.

include_guard(GLOBAL)

# The C++ headers of shared/native, included by bare name; shared/native/README.md says how to link them.
get_filename_component(_kataglyphis_native_headers_dir "${CMAKE_CURRENT_LIST_DIR}/../shared/native" ABSOLUTE)
add_library(kataglyphis_native_headers INTERFACE)
target_include_directories(kataglyphis_native_headers SYSTEM INTERFACE "${_kataglyphis_native_headers_dir}")
unset(_kataglyphis_native_headers_dir)
