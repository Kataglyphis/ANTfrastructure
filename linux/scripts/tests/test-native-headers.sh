#!/usr/bin/env bash
# cmake/NativeHeaders.cmake: a program links one target for the headers of shared/native, and the hub's own rule binds them.
set -u
# test-deps: shared/native/*.hpp
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"
HUB="${HUB_CMAKE%/cmake}"
INCLUDE_IT="include(\"${HUB_CMAKE}/NativeHeaders.cmake\")"
_work="$(t_mktemp -d)"

t_case "cmake is here: the cases below configure a real project"
t_assert_ok cmake --version

t_case "the target names the headers' folder as a system include folder"
_out="$(cmake_fixture_output "${INCLUDE_IT}
get_target_property(_dirs kataglyphis_native_headers INTERFACE_SYSTEM_INCLUDE_DIRECTORIES)
message(STATUS \"SYSTEM=[\${_dirs}]\")")"
t_assert_contains "${_out}" "SYSTEM=[${HUB}/shared/native]" "a consumer's -Werror and clang-tidy leave the hub's headers alone"

t_case "two directories of one build may both include the module"
t_assert_rc 0 cmake_fixture_siblings '' "${INCLUDE_IT}"

t_case "a program built without exceptions includes every shared header by its bare name"
for _header in "${HUB}"/shared/native/*.hpp; do
  # The first two need a vendor's SDK, and the third throws by design; no consumer uses them.
  case "${_header##*/}" in hip_copy.hpp | ort_probe_session.hpp | ort_tensor_io.hpp) continue ;; esac
  printf '#include "%s"\n' "${_header##*/}"
done > "${_work}/main.cpp"
t_assert_contains "$(cat "${_work}/main.cpp")" '#include "install_paths.hpp"' "the program names the headers"
printf 'int main() { return antfrastructure::install_paths::executable_path().has_value() ? 0 : 1; }\n' >> "${_work}/main.cpp"
printf '%s\n' 'cmake_minimum_required(VERSION 3.20)' 'project(p LANGUAGES CXX)' "${INCLUDE_IT}" \
  'add_executable(program main.cpp)' 'target_compile_features(program PRIVATE cxx_std_17)' \
  'target_compile_options(program PRIVATE -fno-exceptions -Wall -Wextra -Werror)' \
  'target_link_libraries(program PRIVATE kataglyphis_native_headers)' > "${_work}/CMakeLists.txt"
# Without a Visual Studio, CMake's own choice on Windows is nmake.
if command -v ninja > /dev/null; then export CMAKE_GENERATOR=Ninja; fi
_built() { cmake -S "${_work}" -B "${_work}/b" || return; cmake --build "${_work}/b"; }
t_assert_rc 0 _built
t_assert_rc 0 "${_work}/b/program"

# The gate reads tracked files, so it grades the headers in a checkout of their own.
_tree="${_work}/tree"
mkdir -p "${_tree}/shared"
cp -R "${HUB}/shared/native" "${_tree}/shared/"
cp "${HUB}/quality-report.toml" "${_tree}/"
git -C "${_tree}" init -q
t_git_commit "${_tree}"
_bound() { "${PREFLIGHT_PYTHON:-python3}" "${HUB}/linux/scripts/verify_pattern_limits.py" --root "${_tree}"; }

t_case "no header makes a throwing filesystem call: the hub's quality-report.toml binds them"
t_assert_contains "$(t_out _bound)" "OK: throwing_filesystem_calls: 0 match(es), at most 0"

t_case "a header that is new is bound too"
printf 'inline bool here(const std::filesystem::path &p) { return std::filesystem::exists(p); }\n' > "${_tree}/shared/native/new.hpp"
t_git_commit "${_tree}"
t_assert_rc 1 _bound
t_assert_contains "$(t_out _bound)" "shared/native/new.hpp:1:" "the finding names file and line"

t_summary
