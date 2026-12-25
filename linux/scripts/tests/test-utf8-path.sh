#!/usr/bin/env bash
# shared/native/utf8_path.hpp as C++17 and C++23 with fatal warnings; NativeHeaders.Drivers.Tests.ps1 has the Windows code page.
set -u
# test-deps: shared/native/utf8_path.hpp
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
# shellcheck source=linux/scripts/tests/native-driver-fixture.sh
source "${TESTS_DIR}/native-driver-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

# The consumers build as C++23, where u8string() is std::u8string; C++17 keeps it std::string.
for standard in c++17 c++23; do
  t_native_driver_compile "${standard}" "${ROOT}/shared/native/tests/utf8_path_test.cpp" "${work}/utf8-${standard}"
  t_assert_rc 0 "${work}/utf8-${standard}"
done

t_summary
