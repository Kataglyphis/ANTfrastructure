#!/usr/bin/env bash
# shellcheck shell=bash
# See docs/onnxruntime-single-source.md § The emsdk pin

_ORT_EMSDK_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORT_EMSDK_ARCHIVE_BASE="https://storage.googleapis.com/webassembly/emscripten-releases-builds"
# A refused proxy turns any download emsdk tries on its own into a loud failure.
ORT_EMSDK_NO_NETWORK="http://127.0.0.1:9"

_ort_emsdk_say() { printf '[ort-emsdk] %s\n' "$*" >&2; }

# Loads versions.env and the verified downloader from 01-core: the image's mount, else this checkout's.
ort_emsdk_load_pins() {
  local core=/opt/scripts/core
  [ -d "${core}" ] || core="${_ORT_EMSDK_LIB_DIR}/../../../../../01-core"
  # shellcheck source=../../../../../01-core/load-versions-env.sh
  source "${core}/load-versions-env.sh" || return 1
  load_versions_env "${core}/versions.env"
  command -v download_verified_file >/dev/null 2>&1 || source "${core}/downloads.sh" || return 1
  pin_format_ok ORT_EMSDK_VERSION '^[0-9]+\.[0-9]+\.[0-9]+$' 'an emsdk release' \
    && pin_format_ok ORT_EMSDK_COMMIT '^[0-9a-f]{40}$' 'a full emsdk commit' \
    && pin_format_ok ORT_EMSDK_RELEASE '^[0-9a-f]{40}$' 'a full emscripten-releases hash' \
    && pin_format_ok ORT_EMSDK_NODE_VERSION '^[0-9]+\.[0-9]+\.[0-9]+$' 'a node release' \
    && pin_format_ok ORT_EMSDK_NODE_LINUX_X64_SHA256 '^[0-9a-f]{64}$' 'a sha256' \
    && pin_format_ok ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256 '^[0-9a-f]{64}$' 'a sha256' \
    || return 1
  return 0
}

# Prints "<url> <sha256> <name in downloads/>" for each archive the pinned SDK installs on this host.
ort_emsdk_archives() {
  local machine
  machine="$(uname -m)"
  if [ "${machine}" != x86_64 ]; then
    _ort_emsdk_say "no pinned emsdk archives for ${machine}; only x86_64 builds ORT Web"
    return 1
  fi
  printf '%s %s %s\n' \
    "${ORT_EMSDK_ARCHIVE_BASE}/deps/node-v${ORT_EMSDK_NODE_VERSION}-linux-x64.tar.xz" \
    "${ORT_EMSDK_NODE_LINUX_X64_SHA256}" "node-v${ORT_EMSDK_NODE_VERSION}-linux-x64.tar.xz" \
    "${ORT_EMSDK_ARCHIVE_BASE}/linux/${ORT_EMSDK_RELEASE}/wasm-binaries.tar.xz" \
    "${ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256}" "${ORT_EMSDK_RELEASE}-wasm-binaries.tar.xz"
}

# <emsdk dir>: the submodule sits at the pinned commit, which maps the version to the pinned release and node.
ort_emsdk_checkout_ok() {
  local dir="$1" head
  head="$(git -C "${dir}" rev-parse HEAD 2>/dev/null || true)"
  if [ "${head}" != "${ORT_EMSDK_COMMIT}" ]; then
    _ort_emsdk_say "${dir} is at ${head:-<unreadable>}, not the pinned ${ORT_EMSDK_COMMIT}"
    return 1
  fi
  python3 -I - "${dir}" "${ORT_EMSDK_VERSION}" "${ORT_EMSDK_RELEASE}" "${ORT_EMSDK_NODE_VERSION}" <<'PY'
import json
import sys
from pathlib import Path

root, version, release, node = Path(sys.argv[1]), *sys.argv[2:]
found = json.loads((root / "emscripten-releases-tags.json").read_text())["releases"].get(version)
uses = [u for s in json.loads((root / "emsdk_manifest.json").read_text())["sdks"]
        if s.get("version") == "releases-%releases-tag%" and s.get("os") == "linux" for u in s["uses"]]
problems = []
if found != release:
    problems.append(f"emsdk maps {version} to {found}, not the pinned {release}")
if f"node-{node}-64bit" not in uses:
    problems.append(f"emsdk's linux SDK uses {uses}, not node-{node}-64bit")
for p in problems:
    print(f"[ort-emsdk] {p}", file=sys.stderr)
sys.exit(1 if problems else 0)
PY
}

# <emsdk dir>: the pinned SDK's release and node are what emsdk recorded as installed.
ort_emsdk_installed_ok() {
  local dir="$1" got
  got="$(cat "${dir}/upstream/.emsdk_version" 2>/dev/null || true)"
  if [ "${got}" != "releases-${ORT_EMSDK_RELEASE}-64bit" ]; then
    _ort_emsdk_say "${dir}/upstream holds ${got:-nothing}, not releases-${ORT_EMSDK_RELEASE}-64bit"
    return 1
  fi
  got="$(cat "${dir}/node/${ORT_EMSDK_NODE_VERSION}_64bit/.emsdk_version" 2>/dev/null || true)"
  if [ "${got}" != "node-${ORT_EMSDK_NODE_VERSION}-64bit" ]; then
    _ort_emsdk_say "${dir}/node holds ${got:-nothing}, not node-${ORT_EMSDK_NODE_VERSION}-64bit"
    return 1
  fi
}

# <emsdk dir>: true once the pinned SDK is installed there, so build.py's own `emsdk install` fetches nothing.
ort_emsdk_ready() {
  ort_emsdk_load_pins && ort_emsdk_checkout_ok "$1" && ort_emsdk_installed_ok "$1" || return 1
  return 0
}

# <emsdk dir>: installs and activates the pinned SDK from archives verified first, with emsdk itself kept offline.
ort_emsdk_install() {
  local dir="$1" archives url sha name
  ort_emsdk_load_pins && ort_emsdk_checkout_ok "${dir}" || return 1
  archives="$(ort_emsdk_archives)" || return 1
  mkdir -p "${dir}/downloads" || return 1
  while IFS=' ' read -r url sha name; do
    download_verified_file "${url}" "${sha}" "${dir}/downloads/${name}" || return 1
  done <<< "${archives}"
  (
    cd "${dir}" || exit 1
    export EMSDK_KEEP_DOWNLOADS=1 http_proxy="${ORT_EMSDK_NO_NETWORK}" https_proxy="${ORT_EMSDK_NO_NETWORK}" \
      HTTP_PROXY="${ORT_EMSDK_NO_NETWORK}" HTTPS_PROXY="${ORT_EMSDK_NO_NETWORK}"
    unset no_proxy NO_PROXY
    ./emsdk install "${ORT_EMSDK_VERSION}" && ./emsdk activate "${ORT_EMSDK_VERSION}"
  ) || { _ort_emsdk_say "emsdk install ${ORT_EMSDK_VERSION} failed offline from the verified archives"; return 1; }
  while IFS=' ' read -r url sha name; do rm -f "${dir}/downloads/${name}"; done <<< "${archives}"
  ort_emsdk_installed_ok "${dir}"
}
