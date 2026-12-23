#!/usr/bin/env bash
# shared/native/temp_files.hpp: names, exact contents and removal of a test's files, compiled with fatal warnings.
set -u
# test-deps: shared/native/temp_files.hpp
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
# shellcheck source=linux/scripts/tests/native-driver-fixture.sh
source "${TESTS_DIR}/native-driver-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

driver="${work}/temp-files-driver"
t_native_driver_compile c++17 "${ROOT}/shared/native/tests/temp_files_test.cpp" "${driver}"

mkdir "${work}/tmp"
t_case 'files and folders have their own names, exact contents and go with their scope'
t_assert_rc 0 env TMPDIR="${work}/tmp" "${driver}"
t_assert_eq '' "$(ls -A "${work}/tmp")"

t_summary
