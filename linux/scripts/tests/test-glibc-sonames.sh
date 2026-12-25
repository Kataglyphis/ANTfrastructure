#!/usr/bin/env bash
# glibc-sonames.txt and what reads it: the Bash reader, CMake, elf-closure.sh and patchelf-keep-glibc.sh on synthetic ELFs; bundle-loader.sh's copies are test-bundle-loader.sh's.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/synthetic-elf-fixture.sh"
PACKAGING="$(cd "${TESTS_DIR}/../06-packaging" && pwd)"
LIST="${PACKAGING}/glibc-sonames.txt"
source "${PACKAGING}/glibc-sonames.sh"
_work="$(t_mktemp -d)"

t_case "the reader takes every name and no comment"
_names=()
t_assert_ok glibc_sonames _names
t_assert_eq "$(grep -v '^#' "${LIST}")" "$(printf '%s\n' "${_names[@]}")"

t_case "a list without the C library, or no list, fails"
_reader() { bash -c 'source "$1/glibc-sonames.sh" && glibc_sonames names && printf "%s " "${names[@]}"' _ "$1" 2>&1; }
mkdir -p "${_work}/reader"
cp "${PACKAGING}/glibc-sonames.sh" "${_work}/reader/"
t_assert_fails _reader "${_work}/reader"
printf '# libc.so.6\nlibm.so.6\n' > "${_work}/reader/glibc-sonames.txt"
t_assert_fails _reader "${_work}/reader"
t_assert_contains "$(_reader "${_work}/reader")" "names no libc.so.6"
printf '# a comment\nlibm.so.6\n\nlibc.so.6' > "${_work}/reader/glibc-sonames.txt"
t_assert_eq "libm.so.6 libc.so.6 " "$(_reader "${_work}/reader")" "a last line without a newline counts"

t_case "CMake's file(STRINGS) reads the same names"
t_needs "cmake" command -v cmake
cat > "${_work}/read.cmake" <<'CMAKE'
file(STRINGS "${LIST}" names REGEX "^[^#]")
foreach(name IN LISTS names)
  message(NOTICE "${name}")
endforeach()
CMAKE
t_assert_eq "$(printf '%s\n' "${_names[@]}")" "$(cmake -DLIST="${LIST}" -P "${_work}/read.cmake" 2>&1 | tr -d '\r')"

# What glibc 2.43 installs, gconv's modules aside; the second row are the libraries no program is linked with.
_sonames=(ld-linux-x86-64.so.2 libanl.so.1 libc.so.6 libdl.so.2 libm.so.6 libmvec.so.1 libnsl.so.1 libnss_compat.so.2 libnss_db.so.2
  libnss_dns.so.2 libnss_files.so.2 libnss_hesiod.so.2 libpthread.so.0 libresolv.so.2 librt.so.1 libutil.so.1)
_unlinked=(libBrokenLocale.so.1 libc_malloc_debug.so.0 libmemusage.so libpcprofile.so libthread_db.so.1)
# _is_listed <file name>: a name of the list, or its pattern, matches.
_is_listed() {
  local name
  for name in "${_names[@]}"; do
    # shellcheck disable=SC2254  # the glob is the point: ld-linux*.so*
    case "$1" in ${name}) return 0 ;; esac
  done
  return 1
}

t_case "each library of glibc is listed once, or is one that no program is linked with"
for _name in "${_sonames[@]}" ld-linux-aarch64.so.1 ld-linux-riscv64-lp64d.so.1; do t_assert_ok _is_listed "${_name}"; done
for _name in "${_unlinked[@]}"; do t_assert_fails _is_listed "${_name}"; done
t_assert_eq "${#_sonames[@]}" "$(printf '%s\n' "${_names[@]}" | sort -u | wc -l | tr -d ' ')"
t_assert_eq "${#_sonames[@]}" "${#_names[@]}"

t_case "this host's glibc installs no library the list has not decided on"
_libc6="libc6:$(dpkg --print-architecture 2>/dev/null)"
t_needs "a Debian libc6" dpkg -L "${_libc6}"
_unknown=""
while IFS= read -r _name; do
  _is_listed "${_name}" || [[ " ld.so ${_unlinked[*]} " == *" ${_name} "* ]] || _unknown+="${_name} "
done < <(dpkg -L "${_libc6}" 2>/dev/null | grep -v '/gconv/' | sed -n 's#.*/\([^/]*\.so\(\.[0-9.]*\)\{0,1\}\)$#\1#p' | sort -u)
t_assert_eq "" "${_unknown}"

# image/ holds glibc's libraries, a GL dispatch library and the package's own; libapp.so needs all of them.
mkdir -p "${_work}/image"
t_write_synthetic_elf python3 --strsz "${_work}/libany.so" "" ""
for _name in "${_sonames[@]}" libGL.so.1 libown.so.1; do cp "${_work}/libany.so" "${_work}/image/${_name}"; done
t_write_synthetic_elf python3 --strsz "${_work}/libapp.so" "$(printf '%s\n' "${_sonames[@]}" libGL.so.1 libown.so.1 | paste -sd, -)" ""
# _copied <options>: the names elf-closure.sh copies into a fresh bundle's lib dir.
_copied() {
  local bundle
  bundle="$(mktemp -d "${_work}/bundle.XXXXXX")"
  cp "${_work}/libapp.so" "${bundle}/"
  bash "${PACKAGING}/elf-closure.sh" --bundle "${bundle}" --lib-dir "${bundle}/lib" --search "${_work}/image" --no-runpath "$@" > "${_work}/log" 2>&1 ||
    { cat "${_work}/log"; return 1; }
  ls "${bundle}/lib"
}

t_case "elf-closure.sh leaves glibc and the GL dispatch libraries to the system by default"
t_needs "readelf" command -v readelf
t_assert_eq "libown.so.1" "$(_copied)"

t_case "--glibc-system leaves glibc alone to the system, whichever side of --no-default-system it stands on"
t_needs "readelf" command -v readelf
_want=$'libGL.so.1\nlibown.so.1'
t_assert_eq "${_want}" "$(_copied --glibc-system)"
t_assert_eq "${_want}" "$(_copied --no-default-system --glibc-system)"
t_assert_eq "${_want}" "$(_copied --glibc-system --no-default-system)"

t_case "--no-default-system still carries glibc too"
t_needs "readelf" command -v readelf
t_assert_eq "$(printf '%s\n' "${_sonames[@]}" "${_want}" | LC_ALL=C sort)" "$(_copied --no-default-system | LC_ALL=C sort)"

t_case "CPack's patchelf leaves every listed library as built and patches its look-alikes"
printf '#!/bin/sh\necho patched\n' > "${_work}/patchelf"
chmod +x "${_work}/patchelf"
_patch() { KATAGLYPHIS_PATCHELF="${_work}/patchelf" bash "${PACKAGING}/patchelf-keep-glibc.sh" --set-rpath x "/a/lib/$1"; }
for _name in "${_sonames[@]}"; do t_assert_eq "" "$(_patch "${_name}")" "${_name} is kept"; done
for _name in libnss3.so libnss_systemd.so.2 libm.so libnsl.so.2; do t_assert_eq "patched" "$(_patch "${_name}")" "${_name} is not glibc's"; done

t_case "without the list the closure, the loader step and CPack's patchelf stop"
mkdir -p "${_work}/listless/01-core" "${_work}/listless/06-packaging" "${_work}/untouched"
cp "${PACKAGING}/../01-core/logging.sh" "${_work}/listless/01-core/"
cp "${PACKAGING}"/*.sh "${_work}/listless/06-packaging/"
cp "${_work}/libapp.so" "${_work}/untouched/app"
_listless() { bash "${_work}/listless/06-packaging/$1" "${@:2}" 2>&1; }
_unread="the names of glibc's libraries cannot be read"
t_assert_contains "$(_listless elf-closure.sh --bundle "${_work}/untouched" --lib-dir "${_work}/untouched/lib" --search "${_work}/image" --no-runpath)" "${_unread}"
t_assert_contains "$(_listless bundle-loader.sh --beside "${_work}/untouched" "${_work}/untouched/lib" app)" "${_unread}"
t_assert_eq "" "$(ls "${_work}/untouched/lib")"
KATAGLYPHIS_PATCHELF="${_work}/patchelf" t_assert_rc 1 _listless patchelf-keep-glibc.sh --set-rpath x /a/lib/libapp.so

t_summary
