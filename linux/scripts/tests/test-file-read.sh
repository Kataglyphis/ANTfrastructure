#!/usr/bin/env bash
# shared/native/file_read.hpp: Windows device names, regular files only, and exact bytes, compiled with fatal warnings.
set -u
# test-deps: shared/native/file_read.hpp
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
# shellcheck source=linux/scripts/tests/native-driver-fixture.sh
source "${TESTS_DIR}/native-driver-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

reader="${work}/file-read-driver"
t_native_driver_compile c++17 "${ROOT}/shared/native/tests/file_read_test.cpp" "${reader}"

t_case 'every form of a Windows device name, and no ordinary name'
t_assert_rc 0 t_native_scenario "${reader}" devices
t_case 'a missing file gives nothing and does not exist'
t_assert_rc 0 t_native_scenario "${reader}" missing
t_case 'a directory exists but is not read'
t_assert_rc 0 t_native_scenario "${reader}" directory
t_case 'a character device is refused instead of blocking the read'
t_assert_rc 0 timeout 30 "${reader}" device "${work}"
t_case 'text and bytes come back exactly, and an empty file is empty'
t_assert_rc 0 t_native_scenario "${reader}" exact

t_summary
