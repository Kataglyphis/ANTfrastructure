#!/usr/bin/env bash
# LiteRT fetches the cpuinfo that writes past its L2 list; its CMake module must patch that source on both lanes. What the change does to the walks is test-onnx-cpuinfo-l2-count.sh's.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/git-fixture-env.sh"
for _tool in cmake make git patch; do t_skip_unless "${_tool}" command -v "${_tool}"; done
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
LITERT="${SCRIPTS}/03-media/build/litert"
PATCH="${SCRIPTS}/patches/litert/003-cpuinfo-l2-count.patch"
MODULES=tflite/tools/cmake/modules
WORK="$(t_mktemp -d)"

# git_tree <dir>: commits what is there, as a clone would have it.
git_tree() {
  git -C "$1" init -q
  git -C "$1" config core.autocrlf false
  t_git_commit "$1"
}
# litert_tree <dir>: the pinned module at its source path.
litert_tree() {
  mkdir -p "$1/${MODULES}" || return 1
  cp "${TESTS_DIR}/fixtures/litert-cpuinfo.cmake.txt" "$1/${MODULES}/cpuinfo.cmake"
  git_tree "$1"
}
apply() { bash "${SCRIPTS}/01-core/apply-patch.sh" "${PATCH}" "$1" "LiteRT cpuinfo L2 count"; }
# added_file <patch> <path>: the content of the file that a patch adds.
added_file() { awk -v file="+++ b/$2" '$0 == file {on = 1; next} on && /^diff --git/ {exit} on && /^\+/ {print substr($0, 2)}' "$1"; }
# stub_fetch <tree>: LiteRT's wrapper hands what it does not know to FetchContent; only the source is swapped here.
stub_fetch() {
  cat > "$1/${MODULES}/OverridableFetchContent.cmake" <<'EOF'
include(FetchContent)
function(OverridableFetchContent_Declare)
  set(ARGS ${ARGV})
  list(TRANSFORM ARGS REPLACE "^https://github.com/pytorch/cpuinfo$" "${CPUINFO_LOCAL}")
  list(TRANSFORM ARGS REPLACE "^783a616b2197d7e48d6507210d1d0009fbf1f590$" "${CPUINFO_HEAD}")
  FetchContent_Declare(${ARGS})
endfunction()
macro(OverridableFetchContent_GetProperties)
  FetchContent_GetProperties(${ARGV})
endmacro()
macro(OverridableFetchContent_Populate)
  FetchContent_Populate(${ARGV})
endmacro()
EOF
}
# configure <tree> <build dir>: runs the module against the local cpuinfo.
configure() {
  cmake -S "${WORK}/project" -B "$2" -G 'Unix Makefiles' -DCMAKE_MODULE_PATH="$1/${MODULES}" \
    -DCPUINFO_LOCAL="${WORK}/cpuinfo" -DCPUINFO_HEAD="$(git -C "${WORK}/cpuinfo" rev-parse HEAD)" 2>&1
}
# assert_source <tree> <build dir> <0|1> <when>: the configure passes, and its cpuinfo has the change or not.
assert_source() {
  local out rc
  out="$(configure "$1" "$2")"; rc=$?
  t_assert_eq 0 "${rc}" "$4: ${out}"
  t_assert_eq "$3" "$(grep -c 'both passes must agree' "$2/cpuinfo/src/arm/linux/init.c")" "$4"
}

mkdir -p "${WORK}/cpuinfo/src/arm/linux" "${WORK}/project"
cp "${TESTS_DIR}/fixtures/cpuinfo-arm-linux-caches.c.txt" "${WORK}/cpuinfo/src/arm/linux/init.c"
cp "${TESTS_DIR}/fixtures/cpuinfo-arm-linux-texts.c.txt" "${WORK}/cpuinfo/src/arm/linux/cpuinfo.c"
: > "${WORK}/cpuinfo/CMakeLists.txt"
git_tree "${WORK}/cpuinfo"
printf '%s\n' 'cmake_minimum_required(VERSION 3.16)' 'project(probe NONE)' 'include(cpuinfo)' > "${WORK}/project/CMakeLists.txt"

t_case 'the pinned module fetches the source with the bug'
litert_tree "${WORK}/pinned" || exit 1
stub_fetch "${WORK}/pinned"
assert_source "${WORK}/pinned" "${WORK}/b-pinned" 0 'pinned'

t_case 'the patched module changes that source, and a second apply and a second configure are harmless'
litert_tree "${WORK}/tree" || exit 1
t_assert_ok apply "${WORK}/tree"
t_assert_contains "$(apply "${WORK}/tree")" 'already applied'
stub_fetch "${WORK}/tree"
assert_source "${WORK}/tree" "${WORK}/b" 1 'first configure'
assert_source "${WORK}/tree" "${WORK}/b" 1 'second configure'

t_case 'the Android retry drops _deps but not the source, and still ends with a patched one'
mkdir "${WORK}/old"
mv "${WORK}/b/_deps" "${WORK}/b/CMakeCache.txt" "${WORK}/b/CMakeFiles" "${WORK}/old/"
assert_source "${WORK}/tree" "${WORK}/b" 1 'retry'

t_case 'LiteRT and ONNX Runtime carry the same change to cpuinfo'
_ours="$(added_file "${PATCH}" "${MODULES}/cpuinfo_l2_cache_count.patch")"
t_assert_contains "${_ours}" 'both passes must agree'
t_assert_eq "$(added_file "${SCRIPTS}/patches/onnxruntime/005-cpuinfo-l2-count.patch" cmake/patches/cpuinfo/l2_cache_count.patch)" "${_ours}"

t_case 'a module that drifted under the hunk fails the build'
litert_tree "${WORK}/drift" || exit 1
sed -i 's/GIT_PROGRESS TRUE/GIT_SHALLOW TRUE/' "${WORK}/drift/${MODULES}/cpuinfo.cmake"
t_assert_fails apply "${WORK}/drift"

t_case 'both lanes apply it before they configure'
t_assert_contains "$(sed -n '/^configure_litert() {/,/cmake_args=(/p' "${LITERT}/build-litert.sh")" \
  $'\n        /opt/scripts/patches/litert/003-cpuinfo-l2-count.patch \\\n        "${LITERT_SRC}" \\\n'
t_assert_contains "$(sed '/^configure_litert_android() {/,$d' "${LITERT}/android/build-android.sh")" \
  $'\nandroid_apply_patch \\\n  "litert/003-cpuinfo-l2-count.patch" \\\n  "${PWD}" \\\n'

t_summary
