#!/usr/bin/env bash
# Cache.cmake hands sccache to CMake through the guarded launcher off Windows, so a dead server compiles directly.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root)"
GUARDED="$(cd "${TESTS_DIR}/../01-core" && pwd)/sccache-launcher.sh"

t_skip_unless "a Linux cmake (WIN32 keeps the bare sccache)" sh -c '[ "$(uname -s)" = Linux ] && command -v cmake'

_w="$(mktemp -d)"
trap 'rm -rf "${_w}"' EXIT
mkdir -p "${_w}/bin"
for _t in sccache ccache; do
  printf '#!/bin/sh\nexec "$@"\n' > "${_w}/bin/${_t}"
  chmod +x "${_w}/bin/${_t}"
done

# _launcher <COMPILER_CACHE> [preamble]: the CXX launcher a project ends up with; the preamble is CMake that runs before Cache.cmake.
_launcher() {
  PATH="${_w}/bin:${PATH}" cmake_fixture_output "${2:-}include(\"${HUB_CMAKE}/Cache.cmake\")
myproject_enable_cache()
message(STATUS \"LAUNCHER=[\${CMAKE_CXX_COMPILER_LAUNCHER}]\")" -DCOMPILER_CACHE="$1" | sed -n 's/^-- LAUNCHER=\[\(.*\)\]$/\1/p'
}

t_case "sccache goes through the hub's guarded launcher"
t_assert_eq "${GUARDED}" "$(_launcher sccache)"

t_case "the guarded launcher is executable, since CMake runs it directly"
t_assert_ok test -x "${GUARDED}"

t_case "ccache keeps its own binary"
t_assert_eq "${_w}/bin/ccache" "$(_launcher ccache)"

t_case "no cache, no launcher"
t_assert_eq "" "$(_launcher "")"

# _launcher_gnu <COMPILER_CACHE>: the same launcher for a project whose compiler CMake reports as GNU.
_launcher_gnu() {
  _launcher "$1" 'set(CMAKE_CXX_COMPILER_ID GNU)'$'\n'
}

t_case "GNU compilers keep sccache, through the guarded launcher"
t_assert_eq "${GUARDED}" "$(_launcher_gnu sccache)"

t_case "an explicit ccache still wins for GNU compilers"
t_assert_eq "${_w}/bin/ccache" "$(_launcher_gnu ccache)"

t_summary
