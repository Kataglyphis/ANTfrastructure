#!/usr/bin/env bash
# shared/native/install_paths.hpp's layouts, search order and per-user directories, compiled with fatal warnings.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

t_case 'the driver compiles as C++17 with the consumers warning set'
t_assert_rc 0 "${CXX:-c++}" -std=c++17 -Wall -Wextra -Wpedantic -Wshadow -Wconversion -Wsign-conversion \
  -Wold-style-cast -Werror -I"${ROOT}/shared/native" -o "${work}/install-paths-driver" \
  "${ROOT}/shared/native/tests/install_paths_test.cpp"
[ -x "${work}/install-paths-driver" ] || { t_summary; exit 1; }

# Usage: scenario NAME; the driver's verdict in a fresh scratch tree.
scenario() {
  local tree="${work}/$1"
  mkdir -p "${tree}"
  env -u ANT_INSTALL_PATHS_UNSET_VARIABLE ANT_INSTALL_PATHS_EMPTY_VARIABLE= "${work}/install-paths-driver" "$1" "${tree}"
}

t_case 'the packages: bin/.. holds Resources'
t_assert_rc 0 scenario bin
t_case 'a flat copy: the program beside Resources'
t_assert_rc 0 scenario flat
t_case 'a Linux bundle: the program or its loader in lib/<name>/'
t_assert_rc 0 scenario bundle
t_case 'bin/.. is tried before bin/ itself'
t_assert_rc 0 scenario precedence
t_case 'the consumer names the marker folder'
t_assert_rc 0 scenario marker
t_case 'the executable tree first, the working directory after it'
t_assert_rc 0 scenario order
t_case 'per-user cache and log directories'
t_assert_rc 0 scenario user-dirs
t_case 'the running program and the environment'
t_assert_rc 0 scenario self

t_summary
