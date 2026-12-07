#!/usr/bin/env bash
# shared/native/utf8_path.hpp as C++17 and C++23 with fatal warnings; the Windows code-page branch is not run here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

# The consumers build as C++23, where u8string() is std::u8string; C++17 keeps it std::string.
for standard in c++17 c++23; do
  t_case "the driver compiles as ${standard} and every case holds"
  t_assert_rc 0 "${CXX:-c++}" -std="${standard}" -Wall -Wextra -Wpedantic -Wshadow -Wconversion -Wsign-conversion \
    -Wold-style-cast -Wno-deprecated-declarations -Werror -I"${ROOT}/shared/native" -o "${work}/utf8-${standard}" \
    "${ROOT}/shared/native/tests/utf8_path_test.cpp"
  t_assert_rc 0 "${work}/utf8-${standard}"
done

t_summary
