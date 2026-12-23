#!/usr/bin/env bash
# shared/native/environment.hpp: unset, empty and set variables and the scoped value, compiled with fatal warnings.
set -u
# test-deps: shared/native/environment.hpp
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
# shellcheck source=linux/scripts/tests/native-driver-fixture.sh
source "${TESTS_DIR}/native-driver-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

driver="${work}/environment-driver"
t_native_driver_compile c++17 "${ROOT}/shared/native/tests/environment_test.cpp" "${driver}"

t_case 'reads, flags, writes and the value of a scope'
t_assert_rc 0 env -u ANT_ENVIRONMENT_TEST "${driver}"

t_summary
