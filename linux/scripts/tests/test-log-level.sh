#!/usr/bin/env bash
# shared/native/log_level.hpp: level names, the environment override and the build default, compiled with fatal warnings.
set -u
# test-deps: shared/native/log_level.hpp
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
# shellcheck source=linux/scripts/tests/native-driver-fixture.sh
source "${TESTS_DIR}/native-driver-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

driver="${work}/log-level-driver"
t_native_driver_compile c++17 "${ROOT}/shared/native/tests/log_level_test.cpp" "${driver}"

t_case 'names, the case-insensitive parse, the release default and the environment override'
t_assert_rc 0 "${driver}"

t_summary
