#!/usr/bin/env bash
# Playwright's Firefox at the wheel's own revision, SHA-verified: docs/consumer-image-contract.md#playwright-runs-chromium-and-firefox
set -euo pipefail

PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-/opt/ms-playwright}"
PWB_VENV="${PWB_VENV:-/opt/venv}" PWB_SKIP_APT="${PWB_SKIP_APT:-0}" TEST_RUNTIMES_CACHE_DIR="${TEST_RUNTIMES_CACHE_DIR:-}"
TR_CORE_DIR="${TR_CORE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../01-core" 2>/dev/null && pwd || echo /opt/scripts/core)}"
TOOL_PINS_ENV="${TOOL_PINS_ENV:-${TR_CORE_DIR}/tool-pins.env}"
PWB_CDN=https://cdn.playwright.dev/builds

pwb_die() { printf 'install-playwright-browsers: ERROR: %s\n' "$*" >&2; exit 1; }

# <dpkg arch>: "<zip name> <sha key>"; Playwright serves Ubuntu 26.04 its 24.04 Firefox build.
pwb_firefox_asset() {
  [[ "$1" == amd64 || "$1" == arm64 ]] || return 1
  local suffix="-$1" key="${1/#amd64/x64}"
  printf 'firefox-ubuntu-24.04%s.zip PLAYWRIGHT_FIREFOX_LINUX_%s_SHA256\n' "${suffix/#-amd64/}" "${key^^}"
}

# The revision the installed wheel's driver expects, so a pin that drifted from it fails here, not at launch.
pwb_wheel_revision() {
  "${PWB_VENV}/bin/python" -I -c 'import json, sys, pathlib, playwright
p = pathlib.Path(playwright.__file__).parent / "driver" / "package" / "browsers.json"
print(next(b["revision"] for b in json.loads(p.read_text())["browsers"] if b["name"] == sys.argv[1]))' "$1"
}

# <dir> <revision> <zip sha>: the ORT census's pins for Firefox's private ORT, from the verified zip: docs/browser-private-ort.md
pwb_ort_manifest() {
  local f
  printf '# revision=%s zip=%s\n' "$2" "$3"
  while IFS= read -r -d '' f; do
    case "${f##*/}" in
      libonnxruntime*) ;;
      *) grep -qaE -e 'OrtGetApiBase|CreateEpFactories|RegisterCustomOps' "${f}" || continue ;;
    esac
    sha256sum "${f}"
  done < <(find "$1" -type f -print0 | LC_ALL=C sort -z)
}

# <revision> <arch>: unpacked where the driver looks, with the marker it reads as installed.
pwb_install_firefox() {
  local revision="$1" zip key sha tmp dir="${PLAYWRIGHT_BROWSERS_PATH}/firefox-$1"
  read -r zip key < <(pwb_firefox_asset "$2") || pwb_die "no Firefox build is pinned for $2"
  sha="${!key:?${key} is not pinned in tool-pins.env}"
  tmp="$(mktemp -d)"
  download_verified_cached "${PWB_CDN}/firefox/${revision}/${zip}" "${sha}" "${tmp}/${zip}" "${TEST_RUNTIMES_CACHE_DIR}" \
    || pwb_die "the verified Firefox ${revision} download failed"
  rm -rf "${dir}"
  mkdir -p "${dir}"
  unzip -q "${tmp}/${zip}" -d "${dir}"
  rm -rf "${tmp}"
  [ -x "${dir}/firefox/firefox" ] || pwb_die "${zip} holds no firefox/firefox"
  pwb_ort_manifest "${dir}" "${revision}" "${sha}" > "${PLAYWRIGHT_BROWSERS_PATH}/ort-foreign.sha256"
  : > "${dir}/INSTALLATION_COMPLETE"
  echo "OK: Firefox ${revision} in ${dir}"
}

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
  chmod -R a+rX "${PLAYWRIGHT_BROWSERS_PATH}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
