#!/usr/bin/env bash
# verify-elf-hardening.sh on compiled fixtures: each property it requires, each one missing on its own, its specs and packages.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
GATE="${TESTS_DIR}/../06-packaging/verify-elf-hardening.sh"

for _tool in cc readelf dpkg-deb; do t_skip_unless "${_tool}" command -v "${_tool}"; done
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

cat > "${WORK}/fixture.c" <<'C'
#include <stdio.h>
#include <string.h>
int fixture(const char *text) {
  char buffer[32];
  strcpy(buffer, text);
  printf("%s\n", buffer);
  return (int)strlen(buffer);
}
#ifdef FIXTURE_MAIN
int main(int argc, char **argv) { return fixture(argc > 1 ? argv[1] : "fixture"); }
#endif
C

# Explicit on every side, so a distro compiler's defaults can neither add nor remove a property.
HARDENED=(-O2 -fstack-protector-all -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 '-Wl,-z,relro' '-Wl,-z,now')
# _build OUT executable|library [extra cc flags...]: the fixture, hardened unless the extra flags take a property away.
_build() {
  local out="$1" kind="$2"
  shift 2
  if [ "${kind}" = executable ]; then
    cc -DFIXTURE_MAIN -fPIE -pie "${HARDENED[@]}" "$@" -o "${WORK}/${out}" "${WORK}/fixture.c"
  else
    cc -shared -fPIC "${HARDENED[@]}" "$@" -o "${WORK}/${out}" "${WORK}/fixture.c"
  fi
}
_gate() { bash "${GATE}" "$@" 2>&1; }

_build app executable
_build libfixture.so library
_build app-no-pie executable -fno-PIE -no-pie
_build app-no-relro executable -Wl,-z,norelro
_build app-lazy executable -Wl,-z,lazy
_build app-no-ssp executable -fno-stack-protector
_build app-no-fortify executable -U_FORTIFY_SOURCE

t_case "a hardened executable and a hardened library pass, and the line says what was found"
out="$(_gate "${WORK}/app" "${WORK}/libfixture.so:library")"
t_assert_contains "${out}" "hardening ok: ${WORK}/app: PIE RELRO BIND_NOW __stack_chk_fail __"
t_assert_contains "${out}" "hardening ok: ${WORK}/libfixture.so: RELRO BIND_NOW __stack_chk_fail __"
t_assert_contains "${out}" "hardening: 2 ELF file(s) passed"

t_case "each property missing on its own fails, and the line names it"
t_assert_rc 1 bash "${GATE}" "${WORK}/app-no-pie"
t_assert_contains "$(_gate "${WORK}/app-no-pie")" "app-no-pie: not PIE"
t_assert_contains "$(_gate "${WORK}/app-no-relro")" "app-no-relro: no GNU_RELRO segment"
t_assert_contains "$(_gate "${WORK}/app-lazy")" "app-lazy: no BIND_NOW"
t_assert_contains "$(_gate "${WORK}/app-no-ssp")" "app-no-ssp: no __stack_chk_fail import"
t_assert_contains "$(_gate "${WORK}/app-no-fortify")" "app-no-fortify: no __*_chk import"

t_case "a no-fortify spec waives only _FORTIFY_SOURCE, and a library is never asked for PIE"
t_assert_rc 0 bash "${GATE}" "${WORK}/app-no-fortify:executable:no-fortify"
t_assert_rc 1 bash "${GATE}" "${WORK}/app-no-ssp:executable:no-fortify"
t_assert_rc 0 bash "${GATE}" "${WORK}/libfixture.so:library"

t_case "a missing file fails, while a spec the gate cannot read and no spec at all are usage errors"
t_assert_contains "$(_gate "${WORK}/gone")" "${WORK}/gone: no such file"
t_assert_rc 1 bash "${GATE}" "${WORK}/gone"
t_assert_rc 2 bash "${GATE}" "${WORK}/app:program"
t_assert_rc 2 bash "${GATE}" "${WORK}/app:executable:fortify:extra"
t_assert_rc 2 bash "${GATE}"

# _pack DIR EXECUTABLE: a DEB, a tarball and a stand-in AppImage; the program and its launcher script share one name.
_pack() {
  local dir="${WORK}/$1" tree="${WORK}/$1/tree"
  mkdir -p "${tree}/DEBIAN" "${tree}/usr/bin" "${tree}/usr/lib/app"
  printf '#!/bin/sh\n' > "${tree}/usr/bin/app"
  cp "${WORK}/$2" "${tree}/usr/lib/app/app"
  cp "${WORK}/libfixture.so" "${tree}/usr/lib/"
  printf 'Package: app\nVersion: 1\nArchitecture: all\nMaintainer: Test <test@example.invalid>\nDescription: test\n' > "${tree}/DEBIAN/control"
  dpkg-deb --root-owner-group --build "${tree}" "${dir}/app.deb" > /dev/null
  tar -C "${tree}" -czf "${dir}/app.tar.gz" usr
  printf '#!/bin/sh\n[ "$*" = --appimage-extract ] && cp -a "%s" squashfs-root\n' "${tree}" > "${dir}/app.AppImage"
  chmod +x "${dir}/app.AppImage"
}
_pack good app
_pack lazy app-lazy
mkdir "${WORK}/tmp"

t_case "--in grades the one ELF of each name in every package and leaves nothing behind"
out="$(TMPDIR="${WORK}/tmp" _gate --in "${WORK}/good"/app.* -- app libfixture.so:library)"
for package in app.AppImage app.deb app.tar.gz; do
  t_assert_contains "${out}" "hardening ok: ${package}/app: PIE RELRO BIND_NOW __stack_chk_fail __"
  t_assert_contains "${out}" "hardening ok: ${package}/libfixture.so: RELRO BIND_NOW __stack_chk_fail __"
done
t_assert_contains "${out}" "hardening: 6 ELF file(s) passed"
t_assert_eq "" "$(ls "${WORK}/tmp")"

t_case "a weak ELF in any one package fails, and the other packages are still graded"
for package in app.AppImage app.deb app.tar.gz; do
  t_assert_rc 1 bash "${GATE}" --in "${WORK}/lazy/${package}" "${WORK}/good/app.deb" -- app
  out="$(_gate --in "${WORK}/lazy/${package}" "${WORK}/good/app.deb" -- app libfixture.so:library)"
  t_assert_contains "${out}" "hardening FAIL: ${package}/app: no BIND_NOW"
  t_assert_contains "${out}" "hardening ok: app.deb/libfixture.so:"
  t_assert_contains "${out}" "hardening: 1 check(s) failed"
done

t_case "a name that a package holds twice, or only as a script, fails"
_pack twice app
cp "${WORK}/app" "${WORK}/twice/tree/usr/bin/app"
t_assert_contains "$(_gate --in "${WORK}/twice/app.AppImage" -- app)" "app.AppImage: not exactly one ELF named app"
printf '#!/bin/sh\n' > "${WORK}/twice/tree/usr/bin/app"
cp "${WORK}/twice/tree/usr/bin/app" "${WORK}/twice/tree/usr/lib/app/app"
t_assert_contains "$(_gate --in "${WORK}/twice/app.AppImage" -- app)" "app.AppImage: not exactly one ELF named app"
t_assert_rc 1 bash "${GATE}" --in "${WORK}/twice/app.AppImage" -- app

t_case "a path pattern grades every ELF on it, and fails where a package has none"
_pack modules app
modules="${WORK}/modules/tree/usr/lib/app/modules"
mkdir -p "${modules}/sub"
cp "${WORK}/libfixture.so" "${modules}/a.so"
cp "${WORK}/libfixture.so" "${modules}/sub/b.so"
printf 'no ELF\n' > "${modules}/c.so"
out="$(_gate --in "${WORK}/modules/app.AppImage" -- app 'app/modules/*.so:library')"
t_assert_contains "${out}" "hardening ok: app.AppImage/usr/lib/app/modules/a.so: RELRO BIND_NOW __stack_chk_fail __"
t_assert_contains "${out}" "hardening ok: app.AppImage/usr/lib/app/modules/sub/b.so: RELRO BIND_NOW __stack_chk_fail __"
t_assert_contains "${out}" "hardening: 3 ELF file(s) passed"
_build weak.so library -Wl,-z,lazy
for weak in a.so sub/b.so; do
  cp "${WORK}/libfixture.so" "${modules}/a.so"
  cp "${WORK}/libfixture.so" "${modules}/sub/b.so"
  cp "${WORK}/weak.so" "${modules}/${weak}"
  t_assert_contains "$(_gate --in "${WORK}/modules/app.AppImage" -- 'app/modules/*.so:library')" "hardening FAIL: app.AppImage/usr/lib/app/modules/${weak}: no BIND_NOW"
done
t_assert_contains "$(_gate --in "${WORK}/modules/app.AppImage" "${WORK}/good/app.deb" -- 'app/modules/*.so:library')" "hardening FAIL: app.deb: no ELF on app/modules/*.so"
t_assert_rc 1 bash "${GATE}" --in "${WORK}/good/app.deb" -- 'app/modules/*.so:library'

t_case "a package that is missing, broken or of another kind fails, so a pattern that matches nothing cannot pass"
printf 'broken\n' > "${WORK}/broken.deb"
out="$(_gate --in "${WORK}"/none/*.tar.gz "${WORK}/broken.deb" "${WORK}/app" "${WORK}/good/app.deb" -- app)"
t_assert_contains "${out}" "none/*.tar.gz: no such package"
t_assert_contains "${out}" "broken.deb: cannot be unpacked"
t_assert_contains "${out}" "${WORK}/app: neither a .deb, a .tar.gz nor an .AppImage"
t_assert_contains "${out}" "hardening ok: app.deb/app:"
t_assert_contains "${out}" "hardening: 3 check(s) failed"

t_case "--in without a package, without its -- or without a spec is a usage error"
t_assert_rc 2 bash "${GATE}" --in -- app
t_assert_rc 2 bash "${GATE}" --in "${WORK}/good/app.deb" app
t_assert_rc 2 bash "${GATE}" --in "${WORK}/good/app.deb" --

t_summary
