#!/usr/bin/env bash
# gtk-runtime.py on fixtures and on the host's GTK 3 schemas: the texts staged, the notices naming them, each refusal; not covered: a built image's closure, and GTK under a display.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/gtk-runtime.py"
TAB=$'\t'

# add_owner <fixture> <path> <package>: the dpkg owner the fake dpkg-query reports.
add_owner() { printf '%s\t%s\n' "$2" "$3" >> "$1/owners.tsv"; }
# add_copyright <fixture> <package> <text>: the package's copyright file under the doc root.
add_copyright() { mkdir -p "$1/doc/$2"; printf '%s\n' "$3" > "$1/doc/$2/copyright"; }
# add_lib <fixture> <soname> <package> <copyright>: a bundled library with its owner and copyright.
add_lib() {
  printf '%s\n' "$2" > "$1/bundle/runtime/lib/$2"
  add_owner "$1" "/fake/usr/lib/$2" "$3"
  printf '%s\t%s\n' "$2" "/fake/usr/lib/$2" >> "$1/copies.tsv"
  add_copyright "$1" "$3" "$4"
}
# fixture <dir>: the roots gtk-runtime.py reads, a fake dpkg-query, two licence texts and the GTK schema.
fixture() {
  local f="$1"
  mkdir -p "${f}/doc" "${f}/common" "${f}/schemas" "${f}/bundle/runtime/lib"
  printf 'LGPL-2 text\n' > "${f}/common/LGPL-2"
  printf 'LGPL-2.1 text\n' > "${f}/common/LGPL-2.1"
  printf 'GPL-2 text\n' > "${f}/common/GPL-2"
  printf 'GPL-3 text\n' > "${f}/common/GPL-3"
  printf 'LGPL-3 text\n' > "${f}/common/LGPL-3"
  : > "${f}/owners.tsv"
  : > "${f}/copies.tsv"
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<schemalist>' \
    '  <schema id="org.gtk.Settings.Test" path="/org/gtk/settings/test/">' \
    "    <key name=\"mode\" type=\"s\"><default>'a'</default></key>" \
    '  </schema>' '</schemalist>' > "${f}/schemas/org.gtk.Settings.Test.gschema.xml"
  cat > "${f}/dpkg-query" <<'SH'
#!/usr/bin/env bash
# Stands in for dpkg-query -S: the owner listed in owners.tsv beside this script, or a miss.
owner="$(awk -F '\t' -v p="$2" '$1 == p { print $2; exit }' "$(dirname "$0")/owners.tsv")"
[ -n "${owner}" ] || exit 1
printf '%s:amd64: %s\n' "${owner}" "$2"
SH
  chmod +x "${f}/dpkg-query"
  add_copyright "${f}" libgtk-3-common 'License: LGPL-2+'
  add_owner "${f}" "${f}/schemas/org.gtk.Settings.Test.gschema.xml" libgtk-3-common
}
# runtime_cli <fixture> <command>: gtk-runtime.py against the fixture's roots.
runtime_cli() {
  python3 -I "${SUBJECT}" "$2" --bundle "$1/bundle" --copies "$1/copies.tsv" --doc-root "$1/doc" \
    --common-root "$1/common" --schema-source "$1/schemas" --dpkg-query "$1/dpkg-query" --readelf "$1/readelf" "${@:3}"
}
# needs <fixture> <bundle path> <soname>...: an ELF by its magic, and what the fake readelf lists for it.
needs() {
  local f="$1" path="$2"; shift 2
  mkdir -p "$(dirname "${f}/bundle/${path}")" && printf '\177ELF fixture\n' > "${f}/bundle/${path}"
  printf ' 0x1 (NEEDED) Shared library: [%s]\n' "$@" > "${f}/bundle/${path}.needed"
  printf '#!/bin/sh\ncat "$2.needed"\n' > "${f}/readelf"
  chmod +x "${f}/readelf"
}
# staged <fixture>: stage the bundle, which must succeed, and set L and N to its licence dir and notices.
staged() { t_assert_rc 0 runtime_cli "$1" stage; L="$1/bundle/licenses/gtk-runtime"; N="${L}/notices.tsv"; }
# missing_text_refused <text> <copyright> <soname> <package>: the host lacks <text>, so staging fails naming it and no notices.
missing_text_refused() {
  local F msg
  F="$(t_mktemp -d)"; fixture "${F}"
  rm -f "${F}/common/$1"
  add_lib "${F}" "$3" "$4" "$2"
  t_assert_rc 1 runtime_cli "${F}" stage
  msg="$(runtime_cli "${F}" stage 2>&1)"
  t_assert_contains "${msg}" "no $1 text"
  t_assert_contains "${msg}" "runtime/lib/$3"
  t_assert_fails test -e "${F}/bundle/licenses/gtk-runtime/notices.tsv"
}

t_case "an LGPL library gets the text its copyright names, a bare LGPL beside a version adds nothing, and a MIT library gets its own notice only"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libcairo.so.2 libcairo2 'Lesser General Public License (LGPL) version 2.1. The Mozilla Public License (MPL) version 1.1 is the other option.'
add_lib "${F}" libmixed.so.1 libmixed1 "$(printf 'License: LGPL\nLicense: LGPL-2.1+')"
add_lib "${F}" libmit.so.1 libmit1 'License: MIT'
staged "${F}"
t_assert_ok cmp -s "${F}/common/LGPL-2" "${L}/LGPL-2"
t_assert_ok cmp -s "${F}/common/LGPL-2.1" "${L}/LGPL-2.1"
t_assert_grep "${N}" "${TAB}libcairo2${TAB}runtime/lib/libcairo.so.2${TAB}LGPL-2\.1\$"
t_assert_grep "${N}" "${TAB}libmixed1${TAB}runtime/lib/libmixed.so.1${TAB}LGPL-2\.1\$"
t_assert_eq "copyright/libmit1" "$(awk -F '\t' '$2 == "libmit1" { print $4 }' "${N}")"
t_assert_ok cmp -s "${F}/doc/libmit1/copyright" "${L}/copyright/libmit1"
t_assert_grep "${N}" "${TAB}libgtk-3-common${TAB}runtime/share/glib-2.0/schemas/gschemas.compiled${TAB}LGPL-2\$"
t_assert_rc 0 runtime_cli "${F}" verify

t_case "the compiled schema is in the bundle: gsettings finds it through GSETTINGS_SCHEMA_DIR and not without it"
t_needs "gsettings on PATH" command -v gsettings
F="$(t_mktemp -d)"; fixture "${F}"
t_assert_rc 0 runtime_cli "${F}" stage
S="${F}/bundle/runtime/share/glib-2.0/schemas"
t_assert_eq "'a'" "$(XDG_DATA_HOME=/nonexistent XDG_DATA_DIRS=/nonexistent GSETTINGS_SCHEMA_DIR="${S}" gsettings get org.gtk.Settings.Test mode 2>/dev/null)"
t_assert_fails env XDG_DATA_HOME=/nonexistent XDG_DATA_DIRS=/nonexistent gsettings get org.gtk.Settings.Test mode

t_case "an LGPL library whose text the host lacks fails loudly, names the library, and writes no notices"
missing_text_refused LGPL-3 'License: LGPL-3+' libqux.so.1 libqux1

t_case "a copyright that names the LGPL without a version is refused, by package and library"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libbare.so.1 libbare1 'License: LGPL'
t_assert_rc 1 runtime_cli "${F}" stage
t_assert_contains "$(runtime_cli "${F}" stage 2>&1)" "libbare1 names the LGPL without a version"

t_case "a library that no package owns is refused by name, since its licence cannot be read"
F="$(t_mktemp -d)"; fixture "${F}"
printf '%s\n' libnoown.so.1 > "${F}/bundle/runtime/lib/libnoown.so.1"
printf '%s\t%s\n' libnoown.so.1 /fake/usr/lib/libnoown.so.1 >> "${F}/copies.tsv"
t_assert_rc 1 runtime_cli "${F}" stage
t_assert_contains "$(runtime_cli "${F}" stage 2>&1)" "libnoown.so.1 (/fake/usr/lib/libnoown.so.1) belongs to no package"

t_case "verify refuses a staged text that was edited after staging"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libfoo.so.1 libfoo1 'License: LGPL-2+'
t_assert_rc 0 runtime_cli "${F}" stage
printf 'edited\n' >> "${F}/bundle/licenses/gtk-runtime/LGPL-2"
t_assert_rc 1 runtime_cli "${F}" verify
t_assert_contains "$(runtime_cli "${F}" verify 2>&1)" "does not match its notices.tsv row"

t_case "verify refuses an LGPL library whose notice row is gone, so it has no staged text"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libfoo.so.1 libfoo1 'License: LGPL-2+'
t_assert_rc 0 runtime_cli "${F}" stage
N="${F}/bundle/licenses/gtk-runtime/notices.tsv"
grep -v "${TAB}libfoo1${TAB}" "${N}" > "${F}/notices.kept" && mv "${F}/notices.kept" "${N}"
t_assert_rc 1 runtime_cli "${F}" verify
t_assert_contains "$(runtime_cli "${F}" verify 2>&1)" "runtime/lib/libfoo.so.1 is LGPL (libfoo1) and has no staged text LGPL-2"

t_case "the four GTK 3 schemas compile with the host's glib-compile-schemas, and gsettings reads one from the bundle"
t_needs "glib-compile-schemas, dpkg-query and the GTK 3 schemas on the host" sh -c 'command -v glib-compile-schemas >/dev/null && command -v dpkg-query >/dev/null && test -f /usr/share/glib-2.0/schemas/org.gtk.Settings.FileChooser.gschema.xml'
F="$(t_mktemp -d)"; : > "${F}/copies.tsv"
t_assert_rc 0 python3 -I "${SUBJECT}" stage --bundle "${F}/bundle" --copies "${F}/copies.tsv"
t_assert_ok test -s "${F}/bundle/runtime/share/glib-2.0/schemas/gschemas.compiled"
t_assert_grep "${F}/bundle/licenses/gtk-runtime/notices.tsv" "${TAB}libgtk-3-common${TAB}runtime/share/glib-2.0/schemas/gschemas.compiled${TAB}LGPL-"
t_assert_ok env XDG_DATA_HOME=/nonexistent XDG_DATA_DIRS=/nonexistent GSETTINGS_SCHEMA_DIR="${F}/bundle/runtime/share/glib-2.0/schemas" gsettings get org.gtk.Settings.FileChooser clock-format

t_case "a GPL library gets the GPL texts its copyright names and the GCC exception cut from it"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libgccish.so.1 libgccish1 "$(printf 'License: GPL-3+ with GCC Runtime Library Exception\nLicense: GPL-2+\n\nGCC RUNTIME LIBRARY EXCEPTION\n\nVersion 3.1\n\nrequirements of the license of GCC.\n\nlibgccish/\n')"
staged "${F}"
t_assert_ok cmp -s "${F}/common/GPL-2" "${L}/GPL-2"
t_assert_ok cmp -s "${F}/common/GPL-3" "${L}/GPL-3"
printf 'GCC RUNTIME LIBRARY EXCEPTION\n\nVersion 3.1\n\nrequirements of the license of GCC.\n' > "${F}/exception.expected"
t_assert_ok cmp -s "${F}/exception.expected" "${L}/GCC-RLE-3.1"
t_assert_grep "${N}" "${TAB}libgccish1${TAB}runtime/lib/libgccish.so.1${TAB}GPL-3\$"
t_assert_grep "${N}" "${TAB}libgccish1${TAB}runtime/lib/libgccish.so.1${TAB}GCC-RLE-3\.1\$"
t_assert_rc 0 runtime_cli "${F}" verify

t_case "a copyright that names the GCC runtime exception without its text is refused by package"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libnoblock.so.1 libnoblock1 'License: GPL-3+ with GCC Runtime Library Exception'
t_assert_rc 1 runtime_cli "${F}" stage
t_assert_contains "$(runtime_cli "${F}" stage 2>&1)" "libnoblock1 names the GCC Runtime Library Exception without its text"

t_case "a GPL library whose GPL text the host lacks fails loudly, names the library, and writes no notices"
missing_text_refused GPL-3 'License: GPL-3+' libgplx.so.1 libgplx1

t_case "a copyright that names the GPL without a version is refused, by package and library"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libgplbare.so.1 libgplbare1 'License: GPL'
t_assert_rc 1 runtime_cli "${F}" stage
t_assert_contains "$(runtime_cli "${F}" stage 2>&1)" "libgplbare1 names the GPL without a version"

t_case "an LGPL-only library gets no GPL text: LGPL-2.1 is not read as GPL-2"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" liblgplonly.so.1 liblgplonly1 'Lesser General Public License version 2.1 (LGPL-2.1+) and LGPL-3+'
t_assert_rc 0 runtime_cli "${F}" stage
N="${F}/bundle/licenses/gtk-runtime/notices.tsv"
t_assert_fails sh -c "grep liblgplonly1 '${N}' | grep -q '${TAB}GPL-'"
t_assert_grep "${N}" "${TAB}liblgplonly1${TAB}runtime/lib/liblgplonly.so.1${TAB}LGPL-2\.1\$"
t_assert_grep "${N}" "${TAB}liblgplonly1${TAB}runtime/lib/liblgplonly.so.1${TAB}LGPL-3\$"

t_case "a libsecret row beside the GTK libraries gets the LGPL-2.1 text its copyright names, and a bundle with no row gets none"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libsecret-1.so.0 libsecret-1-0 'License: LGPL-2.1+'
staged "${F}"
t_assert_grep "${N}" "${TAB}libsecret-1-0${TAB}runtime/lib/libsecret-1.so.0${TAB}LGPL-2\.1\$"
t_assert_ok cmp -s "${F}/common/LGPL-2.1" "${L}/LGPL-2.1"
t_assert_rc 0 runtime_cli "${F}" verify
G="$(t_mktemp -d)"; fixture "${G}"
printf 'libsecret-1.so.0\n' > "${G}/bundle/runtime/lib/libsecret-1.so.0"
add_owner "${G}" "/fake/usr/lib/libsecret-1.so.0" libsecret-1-0
add_copyright "${G}" libsecret-1-0 'License: LGPL-2.1+'
staged "${G}"
t_assert_no_grep "${G}/bundle/licenses/gtk-runtime/notices.tsv" "libsecret-1-0"

t_case "with roots only the copies they need count: a camera library that no package owns is the app's own notice"
F="$(t_mktemp -d)"; fixture "${F}"
add_lib "${F}" libgtk-3.so.0 libgtk-3-0 'License: LGPL-2+'
add_lib "${F}" libpango.so.0 libpango0 'License: LGPL-2.1+'
add_lib "${F}" libsecret-1.so.0 libsecret-1-0 'License: LGPL-2.1+'
needs "${F}" flet-client/linux/flet libgtk-3.so.0 libc.so.6
needs "${F}" flet-client/linux/lib/liba_plugin.so libgtk-3.so.0
needs "${F}" runtime/lib/libgtk-3.so.0 libpango.so.0
needs "${F}" runtime/lib/libpango.so.0 libgtk-3.so.0
needs "${F}" runtime/lib/libsecret-1.so.0 libc.so.6
printf 'camera\n' > "${F}/bundle/runtime/lib/libcamera.so.0"
printf 'libcamera.so.0\t/opt/libcamera/lib/libcamera.so.0\n' >> "${F}/copies.tsv"
ROOTS=(--root flet-client/linux --root runtime/lib/libsecret-1.so.0)
t_assert_rc 1 runtime_cli "${F}" stage
t_assert_rc 0 runtime_cli "${F}" stage "${ROOTS[@]}"
N="${F}/bundle/licenses/gtk-runtime/notices.tsv"
for soname in libgtk-3.so.0 libpango.so.0 libsecret-1.so.0; do t_assert_grep "${N}" "${TAB}runtime/lib/${soname}${TAB}LGPL-2"; done
t_assert_no_grep "${N}" libcamera
t_assert_rc 0 runtime_cli "${F}" verify "${ROOTS[@]}"
t_assert_contains "$(runtime_cli "${F}" stage --root flet-client/none 2>&1)" "need none of the copied libraries"
printf '\177ELF broken\n' > "${F}/bundle/flet-client/linux/lib/libbroken.so"
t_assert_contains "$(runtime_cli "${F}" stage "${ROOTS[@]}" 2>&1)" "cannot read what"

t_case "the image's own GCC, which no package owns, brings the exception's text and GPL 3"
F="$(t_mktemp -d)"; fixture "${F}"
mkdir -p "${F}/gcc-16/share/licenses/gcc-runtime"
printf '%s\n' 'GCC RUNTIME LIBRARY EXCEPTION' '' 'This GCC Runtime Library Exception is a permission under the GNU General Public License, version 3.' \
  'It meets the' 'requirements of the license of GCC.' > "${F}/gcc-16/share/licenses/gcc-runtime/COPYING.RUNTIME"
printf 'gcc\n' > "${F}/bundle/runtime/lib/libstdc++.so.6"
printf 'libstdc++.so.6\t%s\n' "${F}/gcc-16/lib64/libstdc++.so.6" >> "${F}/copies.tsv"
staged "${F}"
t_assert_ok cmp -s "${F}/gcc-16/share/licenses/gcc-runtime/COPYING.RUNTIME" "${L}/GCC-RLE-3.1"
t_assert_ok cmp -s "${F}/common/GPL-3" "${L}/GPL-3"
t_assert_contains "$(cat "${N}")" "gcc-16${TAB}runtime/lib/libstdc++.so.6${TAB}GPL-3"

t_summary
