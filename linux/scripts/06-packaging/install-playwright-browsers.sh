#!/usr/bin/env bash
# Playwright's Firefox at the wheel's own revision, SHA-verified: docs/consumer-image-contract.md#playwright-runs-chromium-firefox-and-webkit
set -euo pipefail

PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-/opt/ms-playwright}"
PWB_VENV="${PWB_VENV:-/opt/venv}" PWB_SKIP_APT="${PWB_SKIP_APT:-0}" TEST_RUNTIMES_CACHE_DIR="${TEST_RUNTIMES_CACHE_DIR:-}"
TR_CORE_DIR="${TR_CORE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../01-core" 2>/dev/null && pwd || echo /opt/scripts/core)}"
TOOL_PINS_ENV="${TOOL_PINS_ENV:-${TR_CORE_DIR}/tool-pins.env}"
PWB_CDN=https://cdn.playwright.dev/builds

pwb_die() { printf 'install-playwright-browsers: ERROR: %s\n' "$*" >&2; exit 1; }

# <zip stem> <key stem> <dpkg arch>: "<zip name> <sha key>" for one Playwright build; the stem is the file name without its arch.
pwb_asset() {
  [[ "$3" == amd64 || "$3" == arm64 ]] || return 1
  local suffix="-$3" key="${3/#amd64/x64}"
  printf '%s%s.zip %s_%s_SHA256\n' "$1" "${suffix/#-amd64/}" "$2" "${key^^}"
}

# <dpkg arch>: Firefox's 24.04 build (Playwright serves it to Ubuntu 26.04).
pwb_firefox_asset() { pwb_asset firefox-ubuntu-24.04 PLAYWRIGHT_FIREFOX_LINUX "$1"; }

# <dpkg arch>: WebKit's build for Ubuntu 26.04 itself, so it needs no 24.04 libraries (CON312).
pwb_webkit_asset() { pwb_asset webkit-ubuntu-26.04 PLAYWRIGHT_WEBKIT_LINUX "$1"; }

# The revision the installed wheel's driver expects, so a pin that drifted from it fails here, not at launch.
pwb_wheel_revision() {
  "${PWB_VENV}/bin/python" -I -c 'import json, sys, pathlib, playwright
p = pathlib.Path(playwright.__file__).parent / "driver" / "package" / "browsers.json"
print(next(b["revision"] for b in json.loads(p.read_text())["browsers"] if b["name"] == sys.argv[1]))' "$1"
}

# <engine> <revision> <arch> <asset> <launcher> <label>: one Playwright browser build, unpacked where the driver looks,
# with the marker it reads as installed. <asset> names the function that pins the zip for an arch.
pwb_install_build() {
  local engine="$1" revision="$2" arch="$3" asset="$4" launcher="$5" label="$6"
  local zip key sha tmp dir="${PLAYWRIGHT_BROWSERS_PATH}/${engine}-${revision}"
  read -r zip key < <("${asset}" "${arch}") || pwb_die "no ${label} build is pinned for ${arch}"
  sha="${!key:?${key} is not pinned in tool-pins.env}"
  tmp="$(mktemp -d)"
  download_verified_cached "${PWB_CDN}/${engine}/${revision}/${zip}" "${sha}" "${tmp}/${zip}" "${TEST_RUNTIMES_CACHE_DIR}" \
    || pwb_die "the verified ${label} ${revision} download failed"
  rm -rf "${dir}"
  mkdir -p "${dir}"
  unzip -q "${tmp}/${zip}" -d "${dir}"
  rm -rf "${tmp}"
  [ -x "${dir}/${launcher}" ] || pwb_die "${zip} holds no ${launcher}"
  : > "${dir}/INSTALLATION_COMPLETE"
  echo "OK: ${label} ${revision} in ${dir}"
}

# <revision> <arch>: WebKit's build (CON312); pw_run.sh is its launcher.
pwb_install_webkit() { pwb_install_build webkit "$1" "$2" pwb_webkit_asset pw_run.sh WebKit; }

# <revision> <arch>: Firefox's build, unpacked with the marker it reads as installed.
pwb_install_firefox() { pwb_install_build firefox "$1" "$2" pwb_firefox_asset firefox/firefox Firefox; }

main() {
  local arch want got lib
  for lib in downloads.sh load-versions-env.sh; do
    # shellcheck source=/dev/null
    source "${TR_CORE_DIR}/${lib}"
  done
  load_versions_env "${TOOL_PINS_ENV}"
  arch="${PWB_ARCH:-$(dpkg --print-architecture)}"
  mkdir -p "${PLAYWRIGHT_BROWSERS_PATH}"
  if [ "${BUILD_MODE:-native}" = cross ]; then
    echo "NOTE: pure cross artifact mode builds no venv, so no Playwright browser either"
    return 0
  fi
  if ! pwb_firefox_asset "${arch}" >/dev/null; then
    printf 'reason=%s\narch=%s\n' "Playwright publishes no ${arch} wheel or browser build" "${arch}" > "${PLAYWRIGHT_BROWSERS_PATH}/.playwright-off"
    echo "NOTE: no Playwright browsers for ${arch}"
    return 0
  fi
  rm -f "${PLAYWRIGHT_BROWSERS_PATH}/.playwright-off"
  want="${PLAYWRIGHT_FIREFOX_REVISION:?PLAYWRIGHT_FIREFOX_REVISION is not pinned in tool-pins.env}"
  got="$(pwb_wheel_revision firefox)" || pwb_die "the ${PWB_VENV} playwright wheel has no browsers.json entry for firefox"
  [ "${got}" = "${want}" ] || pwb_die "playwright ${PY_PLAYWRIGHT_VERSION:-?} wants Firefox ${got}, PLAYWRIGHT_FIREFOX_REVISION pins ${want}; re-pin it and both sha256s"
  # Playwright's own Ubuntu 26.04 list for Firefox; apt verifies what it installs.
  [ "${PWB_SKIP_APT}" = 1 ] || "${PWB_VENV}/bin/playwright" install-deps firefox
  pwb_install_firefox "${want}" "${arch}"
  want_webkit="${PLAYWRIGHT_WEBKIT_REVISION:?PLAYWRIGHT_WEBKIT_REVISION is not pinned in tool-pins.env}"
  got_webkit="$(pwb_wheel_revision webkit)" || pwb_die "the ${PWB_VENV} playwright wheel has no browsers.json entry for webkit"
  [ "${got_webkit}" = "${want_webkit}" ] || pwb_die "playwright ${PY_PLAYWRIGHT_VERSION:-?} wants WebKit ${got_webkit}, PLAYWRIGHT_WEBKIT_REVISION pins ${want_webkit}; re-pin it and both sha256s"
  # WebKit's libraries and GStreamer from Ubuntu's archive, beside the image's own GStreamer in /opt/gstreamer (CON312, owner 2026-12-08).
  [ "${PWB_SKIP_APT}" = 1 ] || "${PWB_VENV}/bin/playwright" install-deps webkit
  pwb_install_webkit "${want_webkit}" "${arch}"
  chmod -R a+rX "${PLAYWRIGHT_BROWSERS_PATH}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
