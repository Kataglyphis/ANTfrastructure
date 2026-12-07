#!/usr/bin/env bash
# The stager's path and command as CMake builds them: the lists in the stager's flags, optional ones only when given.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"
STAGER="$(cd "${HUB_CMAKE}/.." && pwd)/linux/scripts/06-packaging/stage-cargo-licenses.py"

# stager_body: a project that prints the stager's path as an ARG<...> line.
stager_body() {
  cat <<CMAKE
include("${HUB_CMAKE}/CargoLicenseStager.cmake")
kataglyphis_cargo_license_stager(path)
message(STATUS "ARG<\${path}>")
CMAKE
}

# command_body <arguments>: a project that prints each element of the command as an ARG<...> line.
command_body() {
  cat <<CMAKE
include("${HUB_CMAKE}/CargoLicenseStager.cmake")
kataglyphis_cargo_license_command(cmd $1)
foreach(arg IN LISTS cmd)
  message(STATUS "ARG<\${arg}>")
endforeach()
CMAKE
}

# elements <arguments>: the command's elements, one per line, the interpreter first.
elements() {
  cmake_fixture_output "$(command_body "$1")" | sed -n 's/.*ARG<\(.*\)>$/\1/p'
}

# joined <text>: the text on one line, since CMake wraps its error blocks at its own width.
joined() {
  printf '%s\n' "$1" | tr '\n' ' ' | tr -s ' '
}

t_case 'the module names the hub stager beside it, and that file exists'
t_assert_eq "${STAGER}" "$(cmake_fixture_output "$(stager_body)" | sed -n 's/.*ARG<\(.*\)>$/\1/p')" \
  "the path is the hub's stager"
t_assert_ok test -f "${STAGER}"

t_case 'the interpreter runs the hub stager, then every list under its flag in the order the stager reads them'
full='WORKSPACE /work/oxid ROOT_PACKAGE kataglyphis_cxx_bridge TARGET x86_64-unknown-linux-gnu POLICY /work/oxid/policy.json OUTPUT_DIR /build/cargo-licenses FORBID "wgpu*" "ort-*" MAX_RUNTIME_PACKAGES 62'
t_assert_ok grep -q python <(elements "${full}" | head -n 1)
t_assert_eq "${STAGER} --workspace /work/oxid --root-package kataglyphis_cxx_bridge --target x86_64-unknown-linux-gnu --policy /work/oxid/policy.json --output-dir /build/cargo-licenses --forbid-package wgpu* --forbid-package ort-* --max-runtime-packages 62" \
  "$(elements "${full}" | tail -n +2 | paste -sd' ' -)" \
  "the stager's flags, forbidden globs and budget"

t_case 'FORBID and the budget add no flag when a consumer does not give them'
t_assert_eq "--workspace /w --root-package pkg --target t --policy /p --output-dir /o" \
  "$(elements 'WORKSPACE /w ROOT_PACKAGE pkg TARGET t POLICY /p OUTPUT_DIR /o' | tail -n +3 | paste -sd' ' -)" \
  "no forbidden packages and no budget"

# refused <arguments> <text>: the configure fails, and its output names the text once joined onto one line.
refused() {
  local out
  out="$(cmake_fixture_output "$(command_body "$1")" 2>&1)"
  t_assert_eq 1 "$?" "the configure fails for: $1"
  t_assert_ok grep -q "$2" <(joined "${out}")
}

t_case 'a missing required list fails the configure, with the names it needs'
refused 'WORKSPACE /w ROOT_PACKAGE pkg TARGET t POLICY /p' 'needs WORKSPACE, ROOT_PACKAGE, TARGET, POLICY and OUTPUT_DIR'

t_case 'an argument the module does not name fails the configure'
refused 'WORKSPACE /w ROOT_PACKAGE pkg TARGET t POLICY /p OUTPUT_DIR /o BOGUS 1' 'no other argument'

t_summary
