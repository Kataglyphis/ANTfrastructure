#!/usr/bin/env bash
# Verifies declared archive texts, not all dependency obligations; see docs/third-party-licenses.md § Checking delivered package licences.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPT="${TESTS_DIR}/../verify_package_license.py"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

printf 'Copyright Example\nPermission is granted.\n' > "$work/LICENSE"
mkdir -p "$work/tree/share/doc/app" "$work/tree/DEBIAN"
cp "$work/LICENSE" "$work/tree/share/doc/app/LICENSE"
printf 'Package: app\nVersion: 1.0\nArchitecture: all\nMaintainer: Test <test@example.invalid>\nDescription: test\n' > "$work/tree/DEBIAN/control"
python3 "$TESTS_DIR/package_license_archive_fixture.py" "$work"

t_case 'the complete project license is present in directory, tar and zip payloads'
t_assert_ok python3 "$SCRIPT" "$work/tree" --require "share/doc/app/LICENSE=$work/LICENSE"
t_assert_ok python3 "$SCRIPT" "$work/app.tar.gz" --require "app/LICENSE=$work/LICENSE"
t_assert_ok python3 "$SCRIPT" "$work/app.zip" --require "share/doc/*/LICENSE=$work/LICENSE"

t_case 'a folder stands for every text below it, and an empty one for a mistake'
mkdir -p "$work/texts/a [x]" "$work/none/below" "$work/crates/licenses"
printf 'First crate\n' > "$work/texts/a [x]/LICENSE"
printf 'Second crate\n' > "$work/texts/NOTICE"
cp -a "$work/texts/." "$work/crates/licenses/"
t_assert_contains "$(python3 "$SCRIPT" "$work/crates" --require "licenses/=$work/texts")" '2 declared license text(s)'
t_assert_ok python3 "$SCRIPT" "$work/crates" --require "*licenses=$work/texts"
printf 'Another crate\n' > "$work/crates/licenses/a [x]/LICENSE"
t_assert_contains "$(python3 "$SCRIPT" "$work/crates" --require "licenses=$work/texts" 2>&1)" 'missing or incorrect license text: licenses/a [[]x]/LICENSE'
t_assert_contains "$(python3 "$SCRIPT" "$work/crates" --require "licenses=$work/none" 2>&1)" "no license text in folder: $work/none"

t_case 'an MSIX lists its names percent-encoded, a ZIP as they are'
printf 'Third crate\n' > "$work/texts/one@1.0"
t_assert_ok python3 "$SCRIPT" "$work/app.msix" --require "licenses=$work/texts"
t_assert_contains "$(python3 "$SCRIPT" "$work/encoded.zip" --require "licenses=$work/texts" 2>&1)" 'missing or incorrect license text: licenses/one@1.0'

t_case 'rules can come from standard input, and no rule at all is a mistake'
stdin_rules() { printf '%b' "$1" | python3 "$SCRIPT" "$work/app.zip" --require - 2>&1; }
t_assert_contains "$(stdin_rules "share/doc/app/LICENSE=$work/LICENSE\\r\\nassets/NOTICES.Z=$work/LICENSE\\r\\n")" '2 declared license text(s)'
t_assert_contains "$(stdin_rules "missing/LICENSE=$work/LICENSE\\n")" 'missing or incorrect license text: missing/LICENSE'
t_assert_contains "$(stdin_rules '')" 'FAIL: no license rule given'

t_case 'a compressed Flutter notice contains the entire expected text'
t_assert_ok python3 "$SCRIPT" "$work/app.zip" --require "assets/NOTICES.Z=$work/LICENSE"

t_case 'missing, incomplete and misdirected licenses fail'
t_assert_fails python3 "$SCRIPT" "$work/wrong.zip" --require "share/doc/app/LICENSE=$work/LICENSE"
t_assert_fails python3 "$SCRIPT" "$work/bad-gzip.zip" --require "assets/NOTICES.Z=$work/LICENSE"
t_assert_fails python3 "$SCRIPT" "$work/link.zip" --require "LICENSE=$work/LICENSE"
t_assert_fails python3 "$SCRIPT" "$work/app.zip" --require "missing/LICENSE=$work/LICENSE"
t_assert_fails python3 "$SCRIPT" "$work/app.zip" --require "assets/NOTICES.Z=$work/LICENSE" --require "missing/LICENSE=$work/LICENSE"
printf '' > "$work/empty"
t_assert_fails python3 "$SCRIPT" "$work/app.zip" --require "share/doc/app/LICENSE=$work/empty"
t_assert_fails python3 "$SCRIPT" "$work/app.zip" --require "invalid-rule"

t_case 'a real deb payload is checked without extraction'
t_needs 'dpkg-deb' command -v dpkg-deb
dpkg-deb --build "$work/tree" "$work/app.deb" >/dev/null
t_assert_ok python3 "$SCRIPT" "$work/app.deb" --require "share/doc/app/LICENSE=$work/LICENSE"
rm "$work/tree/share/doc/app/LICENSE"
dpkg-deb --build "$work/tree" "$work/mutant.deb" >/dev/null
t_assert_fails python3 "$SCRIPT" "$work/mutant.deb" --require "share/doc/app/LICENSE=$work/LICENSE"

t_case 'Flatpak import and checkout are required and the delivered text is checked'
mkdir -p "$work/tools"
for name in flatpak ostree; do
  cp "$TESTS_DIR/fixtures/flatpak-package-tool.sh" "$work/tools/$name"
  chmod +x "$work/tools/$name"
done
touch "$work/fixture.flatpak"
export FAKE_LICENSE="$work/LICENSE"
PATH="$work/tools:$PATH" t_assert_ok python3 "$SCRIPT" "$work/fixture.flatpak" --require "files/lib/demo/LICENSE=$work/LICENSE"
printf 'wrong terms\n' > "$work/wrong-license"
FAKE_LICENSE="$work/wrong-license" PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/fixture.flatpak" --require "files/lib/demo/LICENSE=$work/LICENSE"
out="$(FAKE_FLATPAK_RC=7 PATH="$work/tools:$PATH" python3 "$SCRIPT" "$work/fixture.flatpak" --require "files/lib/demo/LICENSE=$work/LICENSE" 2>&1)"
t_assert_eq 1 "$?" 'a refused import fails the package'
t_assert_contains "$out" 'error: the fake flatpak refused the bundle' 'the FAIL line carries the tool'"'"'s own reason'
FAKE_REF=$'app/org.example.Demo/x86_64/stable\napp/org.example.Other/x86_64/stable' PATH="$work/tools:$PATH" \
  t_assert_fails python3 "$SCRIPT" "$work/fixture.flatpak" --require "files/lib/demo/LICENSE=$work/LICENSE"
unset FAKE_LICENSE

if command -v flatpak >/dev/null 2>&1 && command -v ostree >/dev/null 2>&1; then
  t_case 'a real Flatpak carries the original project license'
  _arch="$(flatpak --default-arch)"
  mkdir -p "$work/flatpak-app/files/lib/demo" "$work/flatpak-app/files/bin"
  printf '[Application]\nname=org.example.Demo\nruntime=org.freedesktop.Platform/%s/25.08\nsdk=org.freedesktop.Sdk/%s/25.08\ncommand=demo\n' "$_arch" "$_arch" > "$work/flatpak-app/metadata"
  cp "$work/LICENSE" "$work/flatpak-app/files/lib/demo/LICENSE"
  printf '#!/bin/sh\n' > "$work/flatpak-app/files/bin/demo"
  chmod +x "$work/flatpak-app/files/bin/demo"
  t_assert_ok flatpak build-finish "$work/flatpak-app"
  t_assert_ok flatpak build-export --arch="$_arch" "$work/flatpak-repo" "$work/flatpak-app" stable
  t_assert_ok flatpak build-bundle --arch="$_arch" "$work/flatpak-repo" "$work/real.flatpak" org.example.Demo stable
  t_assert_ok python3 "$SCRIPT" "$work/real.flatpak" --require "files/lib/demo/LICENSE=$work/LICENSE"
  t_assert_fails python3 "$SCRIPT" "$work/real.flatpak" --require "files/lib/demo/missing=$work/LICENSE"
  t_assert_ok python3 "$TESTS_DIR/../verify_package_binary.py" "$work/real.flatpak" --require "files/lib/demo/LICENSE=$work/LICENSE"
  t_assert_fails python3 "$TESTS_DIR/../verify_package_binary.py" "$work/real.flatpak" --require "files/lib/demo/missing=$work/LICENSE"
fi

if command -v 7z >/dev/null 2>&1; then
  t_case '7-Zip archive members are read without extracting them to disk'
  (cd "$work" && 7z a -t7z fixture.appimage LICENSE >/dev/null)
  t_assert_ok python3 "$SCRIPT" "$work/fixture.appimage" --require "LICENSE=$work/LICENSE"
  t_assert_fails python3 "$SCRIPT" "$work/fixture.appimage" --require "absent=$work/LICENSE"
fi

t_case 'an NSIS setup is read as NSIS, by installed path, and rejects internals, case aliases and a wrong extraction'
t_assert_ok python3 "$TESTS_DIR/test_package_nsis_setup.py"

t_case 'MSI media mappings select the right embedded cabinet and reject ambiguity'
t_assert_ok python3 "$TESTS_DIR/test_package_license_msi_batch.py"
cp "$TESTS_DIR/package-msi-7z-fixture.sh" "$work/tools/7z"
chmod +x "$work/tools/7z"
touch "$work/multi.msi"
export FAKE_LICENSE="$work/LICENSE"
PATH="$work/tools:$PATH" t_assert_ok python3 "$SCRIPT" "$work/multi.msi" --require "cab2.cab::f9179=$work/LICENSE"
PATH="$work/tools:$PATH" FAKE_COUNT_FILE="$work/count" t_assert_ok python3 "$SCRIPT" "$work/multi.msi" \
  --require "cab2.cab::f9179=$work/LICENSE" --require "cab2.cab::f9180=$work/LICENSE"
t_assert_ok test "$(grep -c '^x$' "$work/count" 2>/dev/null || :)" = 1
FAKE_BOTH_CONTAIN=1 PATH="$work/tools:$PATH" t_assert_ok python3 "$SCRIPT" "$work/multi.msi" \
  --require "cab1.cab::f9179=$work/LICENSE" --require "cab2.cab::f9180=$work/LICENSE"
FAKE_LICENSE="$work/wrong-license" PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" \
  --require "cab2.cab::f9179=$work/LICENSE" --require "cab2.cab::f9180=$work/LICENSE"
PATH="$work/tools:$PATH" t_assert_ok python3 "$SCRIPT" "$work/multi.msi" --require "cab2.cab::f91*=$work/LICENSE"
PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" \
  --require "cab2.cab::f9179=$work/LICENSE" --require "cab2.cab::absent=$work/LICENSE"
PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" --require "cab1.cab::f9179=$work/LICENSE"
PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" --require "f9179=$work/LICENSE"
FAKE_BOTH_CONTAIN=1 PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" --require "f9179=$work/LICENSE"
FAKE_ACCEPT_EXTERNAL=1 PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" --require "external.cab::f9179=$work/LICENSE"
FAKE_MSI_SINGLE=1 PATH="$work/tools:$PATH" t_assert_ok python3 "$SCRIPT" "$work/multi.msi" --require "f9179=$work/LICENSE"
FAKE_MSI_SINGLE=1 PATH="$work/tools:$PATH" t_assert_ok python3 "$SCRIPT" "$work/multi.msi" --require "cab1.cab::f9179=$work/LICENSE"
FAKE_DUPLICATE=1 PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" --require "cab2.cab::f9179=$work/LICENSE"
FAKE_ALIASED=1 PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" --require "cab2.cab::f9179=$work/LICENSE"
FAKE_EXTRACT_FAIL=1 PATH="$work/tools:$PATH" t_assert_fails python3 "$SCRIPT" "$work/multi.msi" --require "cab2.cab::f9179=$work/LICENSE"
unset FAKE_LICENSE

t_summary
