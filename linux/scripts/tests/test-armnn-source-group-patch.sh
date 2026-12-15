#!/usr/bin/env bash
# Not covered: the full Arm NN configure, which needs the clone and ACL; the media chain's armnn step runs it.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
REPO="$(cd "${TESTS_DIR}/../../.." && pwd)"
PATCH="${REPO}/linux/scripts/patches/armnn/001-quote-source-group-name.patch"
APPLY="${REPO}/linux/scripts/01-core/apply-patch.sh"
BUILD="${REPO}/linux/scripts/03-media/build/armnn/build-armnn.sh"

# _armnn_tree: a git checkout holding Arm NN v26.12's createSourceGroups, byte for byte.
_armnn_tree() {
  local d; d="$(t_mktemp -d)"
  mkdir -p "${d}/cmake"
  cat > "${d}/cmake/Utils.cmake" <<'CMAKE'
#
# Copyright © 2018 Arm Ltd and Contributors. All rights reserved.
# SPDX-License-Identifier: MIT
#

# Function which creates appropriate "source groups" (filter folders in Visual Studio) for the given list of source files
function(createSourceGroups source1)
    set(sources ${source1} ${ARGN})
    foreach(source ${sources})
        get_filename_component(source_path ${source} PATH)
        string(REPLACE "/" "\\" source_path_backslashes "${source_path}")
        source_group(${source_path_backslashes} FILES ${source})
    endforeach()
endfunction()

# Further processes a target and its list of source files adding extra touches useful for some generators
CMAKE
  git -C "${d}" init -q
  t_git_commit "${d}"
  printf '%s' "${d}"
}

t_case "the patch applies to v26.12 and quotes the group name"
tree="$(_armnn_tree)"
t_assert_contains "$(bash "${APPLY}" "${PATCH}" "${tree}" armnn 2>&1)" "APPLIED" "the pinned source must take the patch"
t_assert_grep "${tree}/cmake/Utils.cmake" 'source_group\("\$\{source_path_backslashes\}" FILES' \
  "an unquoted empty name expands to nothing, which CMake 4.5 rejects"
t_assert_contains "$(bash "${APPLY}" "${PATCH}" "${tree}" armnn 2>&1)" "SKIP" "a re-run on a kept source must not fail"

t_case "the patched function configures a bare file name"
t_needs cmake cmake --version
cp -R "${tree}/cmake" "${tree}/proj-cmake"
printf 'cmake_minimum_required(VERSION 3.22)\nproject(p NONE)\ninclude(proj-cmake/Utils.cmake)\ncreateSourceGroups(a.cpp)\n' \
  > "${tree}/CMakeLists.txt"
t_assert_eq "0" "$(cd "${tree}" && t_rc cmake -S . -B build)" \
  "profiling/common/src passes bare names like CommandHandlerFunctor.cpp"

t_case "build-armnn.sh patches between the clone and the configure"
main_src="$(t_fn_src "${BUILD}" main)" || exit 1
order="$(ARCH=arm64 bash -c "clone_armnn() { echo clone; }; patch_armnn_sources() { echo patch; }
build_armnn() { echo build; }; info() { :; }; ${main_src}
main" | tr '\n' ' ')"
t_assert_eq "clone patch build " "${order}" "a patch after the configure fixes nothing"

t_summary
