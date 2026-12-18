#!/usr/bin/env bash
# 06-packaging/install-playwright-browsers.sh offline, with a fake wheel and zip; see docs/consumer-image-contract.md#playwright-runs-chromium-and-firefox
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
printf 'ort core' > "${_work}/zip/firefox/libonnxruntime.so"
printf 'xul OrtGetApiBase' > "${_work}/zip/firefox/libxul.so"
printf 'no ort here' > "${_work}/zip/firefox/libmozgtk.so"
(cd "${_work}/zip" && zip -qr "${_work}/firefox.zip" firefox)

# <arch> <revision the fake wheel names>: main() with the zip served from disk and apt skipped.
_main() {
  rm -rf "${_work}/msp"
  FAKE_ZIP="${_work}/firefox.zip" PWB_ARCH="$1" FAKE_REV="$2" \
    BUILD_MODE=native PWB_SKIP_APT=1 PWB_VENV="${_work}/venv" PLAYWRIGHT_BROWSERS_PATH="${_work}/msp" \
    PLAYWRIGHT_FIREFOX_REVISION=1572 PLAYWRIGHT_FIREFOX_LINUX_X64_SHA256=a PLAYWRIGHT_FIREFOX_LINUX_ARM64_SHA256=b \
    bash -c 'source "$1"
      pwb_wheel_revision() { printf "%s\n" "${FAKE_REV}"; }
      download_verified_cached() { cp "${FAKE_ZIP}" "$3"; }
      load_versions_env() { :; }
      TR_CORE_DIR="$2/nocore"; mkdir -p "${TR_CORE_DIR}"; : > "${TR_CORE_DIR}/downloads.sh"; : > "${TR_CORE_DIR}/load-versions-env.sh"
      main; echo "rc=$?"' _ "${SUBJECT}" "${_work}" 2>&1
}

t_case "amd64 and arm64 unpack Firefox where the driver looks, with its INSTALLATION_COMPLETE marker"
for _a in amd64 arm64; do
  _out="$(_main "${_a}" 1572)"
  t_assert_contains "${_out}" "OK: Firefox 1572 in ${_work}/msp/firefox-1572" "${_a}"
  t_assert_ok test -x "${_work}/msp/firefox-1572/firefox/firefox"
  t_assert_ok test -f "${_work}/msp/firefox-1572/INSTALLATION_COMPLETE"
done

t_case "the ORT census's manifest pins Firefox's private ORT and its user, from the verified zip (mutation)"
_m="${_work}/msp/ort-foreign.sha256"
_main amd64 1572 >/dev/null
t_assert_eq "# revision=1572 zip=a" "$(head -1 "${_m}")" "the header names the pinned revision and the verified zip's sha"
_ff="${_work}/msp/firefox-1572/firefox"
t_assert_contains "$(cat "${_m}")" "$(sha256sum "${_ff}/libonnxruntime.so")" "the ORT by its name"
t_assert_contains "$(cat "${_m}")" "$(sha256sum "${_ff}/libxul.so")" "its user by the ORT ABI it names"
t_assert_eq 3 "$(wc -l < "${_m}" | tr -d ' ')" "nothing else: a Firefox file without the ABI is no ORT user"
t_assert_eq "# revision=1572 zip=b" "$(_main arm64 1572 >/dev/null; head -1 "${_m}")" "arm64 names its own zip"

t_case "a wheel that wants another Firefox revision stops the build before any download (mutation)"
_out="$(_main amd64 1573)"
t_assert_contains "${_out}" "wants Firefox 1573, PLAYWRIGHT_FIREFOX_REVISION pins 1572"
t_assert_fails test -e "${_work}/msp/firefox-1572"

t_case "riscv64 records why it ships no browser"
_out="$(_main riscv64 1572)"
t_assert_contains "${_out}" "NOTE: no Playwright browsers for riscv64"
t_assert_ok grep -qx 'arch=riscv64' "${_work}/msp/.playwright-off"

t_summary
