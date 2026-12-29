#!/usr/bin/env bash
# The pinned cpuinfo writes past its L2 list where only sysfs knows a cache; the patch must reach every build and stop that. No ARM build is proved here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/ort-cpu-patch-fixture.sh"
for _tool in cc patch; do t_skip_unless "${_tool}" command -v "${_tool}"; done

# cpuinfo_tree <dir>: the pinned cache pass and text parser at their source paths.
cpuinfo_tree() {
  mkdir -p "$1/src/arm/linux" || return 1
  cp "${TESTS_DIR}/fixtures/cpuinfo-arm-linux-texts.c.txt" "$1/src/arm/linux/cpuinfo.c" || return 1
  cp "${TESTS_DIR}/fixtures/cpuinfo-arm-linux-caches.c.txt" "$1/src/arm/linux/init.c"
}
# built <program> <macro> <source file> <fixture>: compiles the fixture around that source, once.
built() {
  [ ! -x "$1" ] || return 0
  cc -std=gnu11 "-D$2=\"$3\"" -o "$1" "${TESTS_DIR}/fixtures/$4"
}
# text_end <cpuinfo tree> <Hardware|Revision> <length>: where the parser ends a value of that length.
text_end() {
  built "$1/texts" TEXT_PARSE "$1/src/arm/linux/cpuinfo.c" cpuinfo-text-probe.c || return 1
  "$1/texts" "$2" "$3"
}
# cache_pass <cpuinfo tree> <own|shared|none> <known> <late>: runs that pass and prints how many L2 caches it counted and filled.
cache_pass() {
  built "$1/probe" CACHE_PASS "$1/src/arm/linux/init.c" cpuinfo-l2-count-probe.c || return 1
  ( ulimit -c 0; exec "$1/probe" "${@:2}" )
}
# patched_branches <cmake file>: the branches of ONNX Runtime's cpuinfo fetch that chain the L2 patch after their own.
patched_branches() { awk '/^    (if |elseif|else)\(?/ {branch = $1} /enable_deinit_refcounting\.patch &&$/ {chained = 1}
    chained && /\/patches\/cpuinfo\/l2_cache_count\.patch$/ {print branch; chained = 0}' "$1" | paste -sd' '; }

t_case 'the pinned cache pass writes through a null pointer, or past the list when the table knows some of the cores'
cpuinfo_tree "${WORK}/pinned" || exit 1
for l2 in own shared; do t_assert_eq 139 "$(t_rc cache_pass "${WORK}/pinned" "${l2}" 0 0)" "the fixture must carry the bug (${l2} L2)"; done
t_assert_eq '3 counted, 4 filled' "$(cache_pass "${WORK}/pinned" own 3 0 2>&1)"
t_assert_eq '1 counted, 2 filled' "$(cache_pass "${WORK}/pinned" shared 2 0 2>&1)"
t_assert_eq 'past the buffer' "$(text_end "${WORK}/pinned" Hardware 64 2>&1)"
t_assert_eq 'past the buffer' "$(text_end "${WORK}/pinned" Revision 9 2>&1)"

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
  for known in 0 2 3 4; do
    t_assert_eq '4 counted, 4 filled' "$(cache_pass "${tree}/cpuinfo" own "${known}" 0 2>&1)" "the table knows ${known} cores"
    t_assert_eq '2 counted, 2 filled' "$(cache_pass "${tree}/cpuinfo" shared "${known}" 0 2>&1)" "the table knows ${known} cores"
  done
  t_assert_eq '2 counted, 2 filled' "$(cache_pass "${tree}/cpuinfo" none 4 0 2>&1)" 'only the table knows an L2'
  for text in 'Hardware 63' 'Hardware 64' 'Hardware 65' 'Revision 8' 'Revision 9' 'Revision 10'; do
    t_assert_eq 'inside' "$(text_end "${tree}/cpuinfo" "${text% *}" "${text#* }" 2>&1)" "${text} characters"
  done
  # Cores that come online between the two walks.
  for l2 in own shared; do t_assert_eq '0 counted, 0 filled' "$(cache_pass "${tree}/cpuinfo" "${l2}" 0 4 2>&1)" "${l2} L2"; done
  t_assert_eq '3 counted, 3 filled' "$(cache_pass "${tree}/cpuinfo" own 0 1 2>&1)"
  t_assert_eq '1 counted, 1 filled' "$(cache_pass "${tree}/cpuinfo" shared 0 2 2>&1)"
  before="$(cat "${tree}/${ORT_DEPS_REL}" "${tree}"/cmake/patches/cpuinfo/* | sha256sum)"
  t_assert_eq 0 "$(t_rc ort_cpu_apply "${tree}")"
  t_assert_eq "${before}" "$(cat "${tree}/${ORT_DEPS_REL}" "${tree}"/cmake/patches/cpuinfo/* | sha256sum)"
done

t_case 'a cpuinfo fetch that drifted under the hunk fails the build'
ort_cpu_drift "${WORK}/drift" "${ORT_DEPS_REL}" 's/enable_deinit_refcounting/deinit_refcounting/' 005-cpuinfo-l2-count.patch

t_case 'the CPU step mounts the patch, and the Android build applies it to the source it builds'
t_assert_ok ort_cpu_mount 005-cpuinfo-l2-count.patch
t_assert_contains "$(sed '/^\.\/build\.sh /,$d' "${SCRIPTS}/03-media/build/onnxruntime/android/build-android.sh")" \
  $'\nandroid_apply_patch \\\n  "onnxruntime/005-cpuinfo-l2-count.patch" \\\n  "$(pwd)" \\\n'

t_summary
