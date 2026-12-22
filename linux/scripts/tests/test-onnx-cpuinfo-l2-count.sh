#!/usr/bin/env bash
# The pinned cpuinfo dies on cores whose L2 only sysfs knows; the patch must reach every build and stop that. No ARM build is proved here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/ort-cpu-patch-fixture.sh"
for _tool in cc patch; do t_skip_unless "${_tool}" command -v "${_tool}"; done

# cpuinfo_tree <dir>: the pinned cache pass at its source path.
cpuinfo_tree() {
  mkdir -p "$1/src/arm/linux" || return 1
  cp "${TESTS_DIR}/fixtures/cpuinfo-arm-linux-caches.c.txt" "$1/src/arm/linux/init.c"
}
# cache_pass <cpuinfo tree> <own|shared>: runs that pass and prints how many L2 caches it counted and filled.
cache_pass() {
  cc -std=gnu11 "-DCACHE_PASS=\"$1/src/arm/linux/init.c\"" -o "$1/probe" "${TESTS_DIR}/fixtures/cpuinfo-l2-count-probe.c" || return 1
  "$1/probe" "$2"
}
# patched_branches <cmake file>: the branches of ONNX Runtime's cpuinfo fetch that end with the L2 patch.
patched_branches() { awk '/^    (if |elseif|else)\(?/ {branch = $1} /l2_cache_count\.patch$/ {print branch}' "$1" | paste -sd' '; }

t_case 'the pinned cache pass writes through a null pointer'
cpuinfo_tree "${WORK}/pinned" || exit 1
for l2 in own shared; do t_assert_eq 139 "$(t_rc cache_pass "${WORK}/pinned" "${l2}")" "the fixture must carry the bug (${l2} L2)"; done

for backend in plain git; do
  tree="${WORK}/${backend}"
  t_case "${backend}: Linux and Android fetch a cpuinfo that fills what it counted, and a repeat is byte-stable"
  ort_cpu_tree "${tree}" "${backend}" || exit 1
  out="$(ort_cpu_apply "${tree}" 2>&1)"; rc=$?
  t_assert_eq 0 "${rc}" "${out}"
  t_assert_eq 'elseif(CMAKE_SYSTEM_NAME else()' "$(patched_branches "${tree}/${ORT_DEPS_REL}")"
  cpuinfo_tree "${tree}/cpuinfo" || exit 1
  # The flags are those of ONNX Runtime's own patch step.
  t_assert_ok patch -d "${tree}/cpuinfo" --binary --ignore-whitespace -p1 -i "${tree}/cmake/patches/cpuinfo/l2_cache_count.patch"
  t_assert_eq '4 counted, 4 filled' "$(cache_pass "${tree}/cpuinfo" own 2>&1)"
  t_assert_eq '1 counted, 1 filled' "$(cache_pass "${tree}/cpuinfo" shared 2>&1)"
  before="$(cat "${tree}/${ORT_DEPS_REL}" "${tree}"/cmake/patches/cpuinfo/* | sha256sum)"
  t_assert_eq 0 "$(t_rc ort_cpu_apply "${tree}")"
  t_assert_eq "${before}" "$(cat "${tree}/${ORT_DEPS_REL}" "${tree}"/cmake/patches/cpuinfo/* | sha256sum)"
done

t_case 'a cpuinfo fetch that drifted under the hunk fails the build'
ort_cpu_drift "${WORK}/drift" "${ORT_DEPS_REL}" 's/enable_deinit_refcounting/deinit_refcounting/' 005-cpuinfo-l2-count.patch

t_case 'the CPU step mounts the patch, and the Android build applies it to the source it builds'
t_assert_ok ort_cpu_mount 005-cpuinfo-l2-count.patch
t_assert_contains "$(cat "${SCRIPTS}/03-media/build/onnxruntime/android/build-android.sh")" \
  $'\nandroid_apply_patch \\\n  "onnxruntime/005-cpuinfo-l2-count.patch" \\\n  "$(pwd)" \\\n'

t_summary
