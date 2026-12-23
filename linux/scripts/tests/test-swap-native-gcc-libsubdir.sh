#!/usr/bin/env bash
# riscv64's relocated GCC found its runtime in <prefix>/lib only through LIBRARY_PATH, so a scrubbed-env link failed on -lgcc_s_asneeded (OrchestrANT run 46169799489).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/module-map-fixture.sh"
SWAP="${TESTS_DIR}/../06-packaging/swap-native-gcc.sh"
PLATFORM="${TESTS_DIR}/../01-core/platform.sh"
GCCV=16.2.0
TRIP=riscv64-linux-gnu

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_P="${_work}/gcc"
_SUB="${_P}/lib/gcc/${TRIP}/${GCCV}"

# _tree: the shape the riscv64 image ships, runtime in lib/ beside libsubdir's own libgcc.a
_tree() {
  rm -rf "${_P}"
  mkdir -p "${_SUB}"
  : > "${_SUB}/libgcc.a"
  printf 'GROUP ( libgcc_s.so.1 -lgcc )\n' > "${_P}/lib/libgcc_s.so"
  : > "${_P}/lib/libgcc_s.so.1"
  printf 'INPUT ( AS_NEEDED ( -lgcc_s ) )\n' > "${_P}/lib/libgcc_s_asneeded.so"
  : > "${_P}/lib/libatomic.so.1.2.0"
  ln -s libatomic.so.1.2.0 "${_P}/lib/libatomic.so"
  : > "${_P}/lib/libatomic.a"
  ln -s libatomic.a "${_P}/lib/libatomic_asneeded.a"
  printf 'INPUT ( AS_NEEDED ( -latomic ) )\n' > "${_P}/lib/libatomic_asneeded.so"
  : > "${_P}/lib/libstdc++.so.6.0.36"
  : > "${_P}/lib/libasan_preinit.o"
  : > "${_P}/lib/libsanitizer.spec"
  module_map_tree "${_P}"
  : > "${_P}/lib/libstdc++.so.6.0.36-gdb.py"
  : > "${_P}/lib/libstdc++.la"
  return 0
}

eval "$(t_fn_src "${SWAP}" _link_runtime_into_libsubdir)"
_link() { SWAP_GCC_PREFIX="${_P}" GCC_VERSION="${GCCV}" _link_runtime_into_libsubdir "${TRIP}"; }
# _resolves <name>: the libsubdir entry reaches the prefix's lib/ file of that name
_resolves() {
  [ -e "${_SUB}/$1" ] || return 1
  [ "$(readlink -f "${_SUB}/$1")" = "$(readlink -f "${_P}/lib/$1")" ] || return 1
  return 0
}

t_case "the as-needed scripts GCC 16 links by default reach libsubdir, the dir the driver always searches"
_tree
_link
for _n in libgcc_s_asneeded.so libatomic_asneeded.so libatomic_asneeded.a; do
  t_assert_ok _resolves "${_n}"
done

t_case "what those scripts name resolves there too, so ld does not fall back to the distro's libgcc_s"
for _n in libgcc_s.so libgcc_s.so.1 libatomic.so libatomic.so.1.2.0 libatomic.a libstdc++.so.6.0.36; do
  t_assert_ok _resolves "${_n}"
done

t_case "the files the driver finds by %s follow: preinit objects and the sanitizer spec"
for _n in libasan_preinit.o libsanitizer.spec; do
  t_assert_ok _resolves "${_n}"
done

t_case "the std module map names its source from libsubdir, where -print-file-name finds it"
t_assert_ok test -f "$(module_map_source "${_SUB}")"
t_assert_ok test ! -L "${_SUB}/libstdc++.modules.json"
t_assert_eq "644" "$(stat -c %a "${_SUB}/libstdc++.modules.json")" "every user of the image reads the map"
t_assert_ok test -f "$(module_map_source "${_P}/lib")"

t_case "no gdb script, no libtool archive and no link to lib/gcc itself"
t_assert_ok test ! -e "${_SUB}/libstdc++.so.6.0.36-gdb.py"
t_assert_ok test ! -e "${_SUB}/libstdc++.la"
t_assert_ok test ! -e "${_SUB}/gcc"

t_case "libsubdir's own files are kept and a re-run changes nothing"
printf 'mine\n' > "${_P}/lib/libgcc.a"
_link
t_assert_eq "" "$(cat "${_SUB}/libgcc.a")" "libsubdir's libgcc.a must not become a link"
t_assert_ok test ! -L "${_SUB}/libgcc.a"
t_assert_ok _resolves libgcc_s_asneeded.so
t_assert_ok test -f "$(module_map_source "${_SUB}")"

t_case "a prefix whose runtime sits in lib64 (amd64, arm64) gets no links"
rm -rf "${_P}"; mkdir -p "${_SUB}" "${_P}/lib64"
: > "${_P}/lib64/libgcc_s_asneeded.so"
_link
t_assert_eq "0" "$(find "${_SUB}" -type l | wc -l)" "lib64 is on the driver's path already"
rm -rf "${_P}"
t_assert_ok _link

t_case "main() runs it on the relocated cross GCC"
_tree
_fns="$(t_fn_src "${SWAP}" _link_runtime_into_libsubdir; t_fn_src "${SWAP}" main)"
_main_out="$(env TARGET_ARCH=riscv64 BUILDARCH=amd64 BUILD_MODE=cross GCC_VERSION="${GCCV}" SWAP_GCC_PREFIX="${_P}" bash -c '
  set -euo pipefail; source "$1"
  for f in _assert_and_relocate_native_gcc _link_multiarch_dirs _link_target_binutils _write_native_gcc_profile_d \
           _wrap_native_gcc_drivers _assert_native_gcc_multiarch _assert_native_gcc_sanitizers _smoke_native_gcc; do
    eval "${f}() { :; }"; done
  eval "$2"; main' _ "${PLATFORM}" "${_fns}" 2>&1)" || true
t_assert_ok _resolves libgcc_s_asneeded.so
t_assert_ok _resolves libatomic_asneeded.so
t_assert_eq "" "${_main_out}" "main stays quiet with its other steps stubbed"

t_summary
