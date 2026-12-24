#!/usr/bin/env bash
# Stub tools prove what each optional setting writes and passes on; a real AppImage, flatpak or store is a consumer's package test.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/lib-contract-fixture.sh
source "${TESTS_DIR}/lib-contract-fixture.sh"
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work out rc
t_fixture_workspace_init _work || exit 1
lc_init "${_work}" || exit 1
LIB="${TESTS_DIR}/../lib/app-packaging.sh"
# 2026-01-02 in UTC, so the dates below never depend on the day of the run.
EPOCH=1767312000
SETTINGS="unset \${!APP_PACKAGING_*}; export SOURCE_DATE_EPOCH=${EPOCH}"
lc_stub appstreamcli
cat > "${_work}/metainfo.xml" <<'XML'
<component><id>@APP_ID@</id><launchable type="desktop-id">@DESKTOP_ID@</launchable>
<releases><release version="@VERSION@" date="@DATE@"/></releases></component>
XML
METAINFO="export APP_PACKAGING_METAINFO_FILE='${_work}/metainfo.xml'"
STAGE='app_packaging_stage_metainfo share/metainfo/org.example.demo.metainfo.xml org.example.demo demo.desktop 1.2.3'

t_case "without the setting no AppStream file is written and no tool is asked"
lc_call out rc "${LIB}" "${SETTINGS}; ${STAGE}"
t_assert_eq 0 "${rc}" "${out}"
t_assert_fails test -e "${_work}/share"
t_assert_eq "" "$(lc_argv)"

t_case "the AppStream file gets the package's ids, version and date, and is validated without the network"
lc_call out rc "${LIB}" "${SETTINGS}; ${METAINFO}; ${STAGE}"
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq '<component><id>org.example.demo</id><launchable type="desktop-id">demo.desktop</launchable>
<releases><release version="1.2.3" date="2026-01-02"/></releases></component>' "$(cat "${_work}/share/metainfo/org.example.demo.metainfo.xml")"
t_assert_eq "appstreamcli validate --no-net share/metainfo/org.example.demo.metainfo.xml" "$(lc_argv)"

t_case "a refused, missing or versionless AppStream file and a missing validator each stop the packager"
lc_fail appstreamcli 3
lc_expect 1 'appstreamcli refuses the AppStream file made from' "${LIB}" "${SETTINGS}; ${METAINFO}; ${STAGE}"
lc_pass appstreamcli
lc_expect 1 'AppStream file not found: nowhere.xml' "${LIB}" "${SETTINGS}; export APP_PACKAGING_METAINFO_FILE=nowhere.xml; ${STAGE}"
sed 's/@VERSION@/1.0.0/' "${_work}/metainfo.xml" > "${_work}/versionless.xml"
lc_expect 1 'has no release entry with @VERSION@' "${LIB}" "${SETTINGS}; export APP_PACKAGING_METAINFO_FILE='${_work}/versionless.xml'; ${STAGE}"
lc_expect 1 "Install 'appstream'" "${LIB}" "${SETTINGS}; ${METAINFO}; command() { [ \"\$2\" != appstreamcli ] && builtin command \"\$@\"; }; ${STAGE}"

# _deb <settings>: the optional .deb data on a fresh staging tree whose control file holds one line.
_deb() {
  rm -rf "${_work}/deb" && mkdir -p "${_work}/deb/DEBIAN" "${_work}/deb/opt/demo"
  printf 'Package: demo\n' > "${_work}/deb/DEBIAN/control"
  head -c 300000 /dev/zero > "${_work}/deb/opt/demo/payload"
  head -c 900000 /dev/zero > "${_work}/deb/DEBIAN/not-installed"
  lc_call out rc "${LIB}" "${SETTINGS}; $1; app_packaging_stage_deb_metadata deb demo 1.2.3 org.example.demo 'A Person <person@example.invalid>'"
}

t_case "without a setting the .deb stays as it was"
_deb :
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq 'Package: demo' "$(cat "${_work}/deb/DEBIAN/control")"
t_assert_fails test -e "${_work}/deb/usr"

t_case "each .deb setting writes its own field or file"
printf 'The licence\n' > "${_work}/LICENSE"
_deb "${METAINFO}; export APP_PACKAGING_HOMEPAGE=https://example.invalid/demo APP_PACKAGING_DEB_RECOMMENDS='curl, ca-certificates' \
  APP_PACKAGING_DEB_INSTALLED_SIZE=1 APP_PACKAGING_DEB_COPYRIGHT_FILE='${_work}/LICENSE' APP_PACKAGING_DEB_CHANGELOG='@PACKAGE@: https://example.invalid/v@VERSION@'"
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "$(cat "${_work}/deb/DEBIAN/control")" 'Homepage: https://example.invalid/demo
Recommends: curl, ca-certificates
Installed-Size: '
size="$(sed -n 's/^Installed-Size: //p' "${_work}/deb/DEBIAN/control")"
t_assert_ok test "${size}" -ge 293
t_assert_ok test "${size}" -lt 800
t_assert_ok cmp "${_work}/LICENSE" "${_work}/deb/usr/share/doc/demo/copyright"
t_assert_eq 'demo (1.2.3) stable; urgency=medium

  * demo: https://example.invalid/v1.2.3

 -- A Person <person@example.invalid>  Fri, 02 Jan 2026 00:00:00 +0000' "$(gzip -dc "${_work}/deb/usr/share/doc/demo/changelog.gz")"
t_assert_contains "$(cat "${_work}/deb/usr/share/metainfo/org.example.demo.metainfo.xml")" '>demo.desktop<'

t_case "an empty copyright file stops the packager"
: > "${_work}/empty"
_deb "export APP_PACKAGING_DEB_COPYRIGHT_FILE='${_work}/empty'"
t_assert_eq 1 "${rc}" "${out}"

# The real tool writes the AppImage where it is told and the .zsync into its current directory.
# shellcheck disable=SC2016 # expands in the stub.
lc_stub appimagetool 'for last in "$@"; do :; done
printf image > "$last"
case " $* " in *" --updateinformation "*) printf zsync > "$(basename "$last").zsync" ;; esac'
mkdir -p "${_work}/appdir" "${_work}/images"
IMAGE='export HOME=/nowhere APP_PACKAGING_SKEL_DIR=/nowhere; app_packaging_build_appimage appdir images/demo-1.2.3-x86_64.AppImage demo x86_64'

t_case "without a setting appimagetool gets the folder and the file alone"
lc_reset
lc_call out rc "${LIB}" "${SETTINGS}; ${IMAGE}"
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq "appimagetool ${_work}/appdir ${_work}/images/demo-1.2.3-x86_64.AppImage" "$(lc_argv)"
t_assert_fails test -e "${_work}/images/demo-1.2.3-x86_64.AppImage.zsync"

t_case "the update information names the package and machine, and the .zsync lands beside the AppImage"
lc_reset
UPDATE="export APP_PACKAGING_APPIMAGE_UPDATE_INFO='gh-releases-zsync|o|r|latest|@PACKAGE@-[0-9]*-@ARCH@.AppImage.zsync'"
lc_call out rc "${LIB}" "${SETTINGS}; ${METAINFO}; ${UPDATE}; ${IMAGE}"
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq "appimagetool --no-appstream --updateinformation gh-releases-zsync|o|r|latest|demo-[0-9]*-x86_64.AppImage.zsync ${_work}/appdir ${_work}/images/demo-1.2.3-x86_64.AppImage" "$(lc_argv)"
t_assert_eq zsync "$(cat "${_work}/images/demo-1.2.3-x86_64.AppImage.zsync")"
t_assert_fails test -e "${_work}/demo-1.2.3-x86_64.AppImage.zsync"

t_case "an AppImage whose .zsync was not made, and a failing appimagetool, stop the packager"
rm -f "${_work}"/images/*
# shellcheck disable=SC2016 # expands in the stub.
lc_stub appimagetool 'for last in "$@"; do :; done; printf image > "$last"'
lc_expect 1 'appimagetool failed for' "${LIB}" "${SETTINGS}; ${UPDATE}; ${IMAGE}"
lc_stub appimagetool
lc_fail appimagetool 9
lc_expect 1 'appimagetool failed for' "${LIB}" "${SETTINGS}; ${IMAGE}"

t_case "a flatpak names its runtime's remote only when the setting does"
lc_stub flatpak
lc_reset
lc_call out rc "${LIB}" "${SETTINGS}; app_packaging_flatpak_build_bundle repo file.flatpak org.example.demo stable
export APP_PACKAGING_FLATPAK_RUNTIME_REPO=https://example.invalid/flathub.flatpakrepo; app_packaging_flatpak_build_bundle repo file.flatpak org.example.demo"
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq 'flatpak build-bundle repo file.flatpak org.example.demo stable
flatpak build-bundle repo file.flatpak org.example.demo --runtime-repo=https://example.invalid/flathub.flatpakrepo' "$(lc_argv)"

t_case "both flatpak packagers build their bundle through it"
t_assert_eq 1 "$(grep -c 'flatpak build-bundle "\$@"' "${LIB}")"
t_assert_eq 2 "$(grep -c '! app_packaging_flatpak_build_bundle ' "${LIB}")"

t_case "each format carries the AppStream file under its own desktop id"
mkdir -p "${_work}/bundle"
printf '#!/bin/sh\n' > "${_work}/bundle/runner"
chmod +x "${_work}/bundle/runner"
t_write_png "${_work}/icon.png" 2 2
# shellcheck disable=SC2016 # each expands in its stub.
{
  lc_stub appimagetool 'for last in "$@"; do :; done; printf image > "$last"'
  lc_stub dpkg-deb 'for last in "$@"; do :; done; printf deb > "$last"'
  lc_stub flatpak-builder :
  lc_stub ostree 'printf "app/org.example.demo/x86_64/master\n"'
  lc_stub flatpak 'printf bundle > "$3"'
}
PACK="export APP_PACKAGING_BUNDLE_DIR='${_work}/bundle' APP_PACKAGING_ICON_FILE='${_work}/icon.png' APP_PACKAGING_APP_ID=org.example.demo \
  APP_PACKAGING_VERSION=1.2.3 KATAGLYPHIS_PACKAGING_WORKDIR='${_work}/staging' KATAGLYPHIS_FLATPAK_WORKDIR='${_work}/flatpak'"
for format in deb appimage flatpak; do
  lc_call out rc "${LIB}" "set -e; ${SETTINGS}; ${METAINFO}; ${PACK}; app_packaging_package_linux_bundle_${format} x64 demo"
  t_assert_eq 0 "${rc}" "${out}"
done
t_assert_contains "$(cat "${_work}/staging/deb/usr/share/metainfo/org.example.demo.metainfo.xml")" '>demo.desktop<'
t_assert_contains "$(cat "${_work}/staging/demo.AppDir/usr/share/metainfo/org.example.demo.metainfo.xml")" '>org.example.demo.desktop<'
t_assert_contains "$(cat "${_work}/flatpak/manifest/files/org.example.demo.metainfo.xml")" '>org.example.demo.desktop<'
manifest="${_work}/flatpak/manifest/org.example.demo.yml"
t_assert_contains "$(cat "${manifest}")" '
      - install -Dm644 org.example.demo.metainfo.xml /app/share/metainfo/org.example.demo.metainfo.xml
    sources:'

t_case "without the setting the flatpak manifest has no AppStream step"
lc_call out rc "${LIB}" "set -e; ${SETTINGS}; ${PACK}; app_packaging_package_linux_bundle_flatpak x64 demo"
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq 0 "$(grep -c metainfo "${manifest}")"
t_assert_contains "$(cat "${manifest}")" 'apps/org.example.demo.png
    sources:'

t_summary
