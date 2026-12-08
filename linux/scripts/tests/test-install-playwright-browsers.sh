#!/usr/bin/env bash
# 06-packaging/install-playwright-browsers.sh offline, with a fake wheel and zip; see docs/consumer-image-contract.md#playwright-runs-chromium-firefox-and-webkit
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/install-playwright-browsers.sh"
t_skip_unless "unzip and zip" command -v unzip zip

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
mkdir -p "${_work}/zip/firefox"
printf '#!/bin/sh\n' > "${_work}/zip/firefox/firefox"
chmod +x "${_work}/zip/firefox/firefox"
(cd "${_work}/zip" && zip -qr "${_work}/firefox.zip" firefox)
# WebKit's zip holds its launcher at the top, as Playwright's does.
mkdir -p "${_work}/wzip"
printf '#!/bin/sh\n' > "${_work}/wzip/pw_run.sh"
chmod +x "${_work}/wzip/pw_run.sh"
(cd "${_work}/wzip" && zip -qr "${_work}/webkit.zip" pw_run.sh)

# <arch> <revision the fake wheel names>: main() with the zip served from disk and apt skipped.
_main() {
  rm -rf "${_work}/msp"
  FAKE_ZIP="${_work}/firefox.zip" FAKE_WEBKIT_ZIP="${_work}/webkit.zip" PWB_ARCH="$1" FAKE_REV="$2" FAKE_WEBKIT_REV="${3:-2388}" \
    BUILD_MODE=native PWB_SKIP_APT=1 PWB_VENV="${_work}/venv" PLAYWRIGHT_BROWSERS_PATH="${_work}/msp" \
    PLAYWRIGHT_FIREFOX_REVISION=1572 PLAYWRIGHT_FIREFOX_LINUX_X64_SHA256=a PLAYWRIGHT_FIREFOX_LINUX_ARM64_SHA256=b \
    PLAYWRIGHT_WEBKIT_REVISION=2388 PLAYWRIGHT_WEBKIT_LINUX_X64_SHA256=c PLAYWRIGHT_WEBKIT_LINUX_ARM64_SHA256=d \
    bash -c 'source "$1"
      pwb_wheel_revision() { case "$1" in webkit) printf "%s\n" "${FAKE_WEBKIT_REV}" ;; *) printf "%s\n" "${FAKE_REV}" ;; esac; }
      download_verified_cached() { case "$1" in *webkit*) cp "${FAKE_WEBKIT_ZIP}" "$3" ;; *) cp "${FAKE_ZIP}" "$3" ;; esac; }
      load_versions_env() { :; }
      TR_CORE_DIR="$2/nocore"; mkdir -p "${TR_CORE_DIR}"; : > "${TR_CORE_DIR}/downloads.sh"; : > "${TR_CORE_DIR}/load-versions-env.sh"
      main; echo "rc=$?"' _ "${SUBJECT}" "${_work}" 2>&1
}

# _unpack_case <label> <dir> <launcher> <revision>: both arches unpack the build where the driver looks, with its marker.
_unpack_case() {
  local label="$1" dir="$2" launcher="$3" rev="$4" _a _out
  for _a in amd64 arm64; do
    _out="$(_main "${_a}" 1572)"
    t_assert_contains "${_out}" "OK: ${label} ${rev} in ${_work}/msp/${dir}" "${_a}"
    t_assert_ok test -x "${_work}/msp/${dir}/${launcher}"
    t_assert_ok test -f "${_work}/msp/${dir}/INSTALLATION_COMPLETE"
  done
}

t_case "amd64 and arm64 unpack Firefox where the driver looks, with its INSTALLATION_COMPLETE marker"
_unpack_case Firefox firefox-1572 firefox/firefox 1572

t_case "a wheel that wants another Firefox revision stops the build before any download (mutation)"
_out="$(_main amd64 1573)"
t_assert_contains "${_out}" "wants Firefox 1573, PLAYWRIGHT_FIREFOX_REVISION pins 1572"
t_assert_fails test -e "${_work}/msp/firefox-1572"

t_case "amd64 and arm64 unpack WebKit beside Firefox, with its launcher and marker"
_unpack_case WebKit webkit-2388 pw_run.sh 2388

t_case "a wheel that wants another WebKit revision stops before the download (mutation)"
_out="$(_main amd64 1572 2389)"
t_assert_contains "${_out}" "wants WebKit 2389, PLAYWRIGHT_WEBKIT_REVISION pins 2388"
t_assert_fails test -e "${_work}/msp/webkit-2388"

t_case "WebKit names Ubuntu 26.04's own zip for each arch"
t_assert_eq "webkit-ubuntu-26.04.zip PLAYWRIGHT_WEBKIT_LINUX_X64_SHA256" "$(bash -c 'source "$1"; pwb_webkit_asset amd64' _ "${SUBJECT}")"
t_assert_eq "webkit-ubuntu-26.04-arm64.zip PLAYWRIGHT_WEBKIT_LINUX_ARM64_SHA256" "$(bash -c 'source "$1"; pwb_webkit_asset arm64' _ "${SUBJECT}")"

t_case "riscv64 records why it ships no browser"
_out="$(_main riscv64 1572)"
t_assert_contains "${_out}" "NOTE: no Playwright browsers for riscv64"
t_assert_ok grep -qx 'arch=riscv64' "${_work}/msp/.playwright-off"

t_summary
