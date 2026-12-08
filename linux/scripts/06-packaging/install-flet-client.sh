#!/usr/bin/env bash
set -euo pipefail

# Flet's desktop and web client from its client/ sources on the image's Flutter, core controls only: docs/consumer-image-contract.md#flets-desktop-and-web-client

FC_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The image passes /opt/scripts/core; a checkout finds it beside this directory.
: "${TR_CORE_DIR:=${FC_HERE%/*}/01-core}"
: "${VERSIONS_ENV:=${TR_CORE_DIR}/versions.env}"
: "${FLUTTER_ROOT:=/opt/flutter}"
: "${FLET_CLIENT_DIR:=/opt/flet-client}"
: "${FC_LOCK:=${FC_HERE}/flet-client.pubspec.lock}"
: "${TEST_RUNTIMES_CACHE_DIR:=}"
: "${RUNTIME_UID:=1001}"
# The riscv64 engine store the flutter stage publishes; Google hosts no riscv64 artifacts (CON70).
: "${FLET_ENGINE_STORE_ROOT:=/opt/flutter-engine}"

# The pinned riscv64 engine's archives, under the store's flutter_infra_release/flutter/<pin>.
fc_engine_store() { printf '%s' "${FLET_ENGINE_STORE_ROOT}/flutter_infra_release/flutter/${FLUTTER_RISCV64_MAIN_COMMIT:-}"; }

# <arch>: why this image gets no client, or nothing when it gets one.
fc_off_reason() {
  if [ "$1" = riscv64 ] && [ ! -f "$(fc_engine_store)/dart-sdk-linux-riscv64.zip" ]; then
    echo "no riscv64 Flutter engine at $(fc_engine_store) (CON70)"
  elif [ ! -x "${FLUTTER_ROOT}/bin/flutter" ]; then
    echo "this image ships no Flutter at ${FLUTTER_ROOT}"
  fi
}

# <url>: succeeds once the mirror answers; the server binds a moment after it starts.
fc_wait_http() {
  local _
  for _ in $(seq 1 50); do
    python3 -I -c 'import sys, urllib.request; urllib.request.urlopen(sys.argv[1], timeout=2).read()' "$1" >/dev/null 2>&1 && return 0
    sleep 0.2
  done
  return 1
}

# <cmd...>: runs cmd with the riscv64 store served on loopback as the flutter tool's storage mirror at the pin.
fc_with_engine() {
  local port url pid rc=0
  [ -n "${FLUTTER_RISCV64_MAIN_COMMIT:-}" ] || { echo "ERROR: no riscv64 engine pin" >&2; return 1; }
  port="$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
  url="http://127.0.0.1:${port}"
  python3 -I -m http.server --bind 127.0.0.1 --directory "${FLET_ENGINE_STORE_ROOT}" "${port}" >/dev/null 2>&1 &
  pid=$!
  if ! fc_wait_http "${url}"; then
    kill "${pid}" 2>/dev/null || true
    echo "ERROR: no engine mirror answered on ${url}" >&2
    return 1
  fi
  ( export FLUTTER_STORAGE_BASE_URL="${url}" FLUTTER_PREBUILT_ENGINE_VERSION="${FLUTTER_RISCV64_MAIN_COMMIT}"; "$@" ) || rc=$?
  kill "${pid}" 2>/dev/null || true
  wait "${pid}" 2>/dev/null || true
  return "${rc}"
}

# Both trees exist on every arch, so the image ENV never names a missing path.
fc_record_off() {
  mkdir -p "${FLET_CLIENT_DIR}/linux" "${FLET_CLIENT_DIR}/web"
  printf 'reason=%s\narch=%s\n' "$1" "$2" > "${FLET_CLIENT_DIR}/.flet-client-off"
}

# <work>: Flet's client/ and packages/ at FLET_BUILD_VERSION, trimmed to core controls.
fc_source() {
  local work="$1" top="flet-${FLET_BUILD_VERSION}"
  download_verified_cached "https://github.com/flet-dev/flet/archive/refs/tags/v${FLET_BUILD_VERSION}.tar.gz" \
    "${FLET_CLIENT_SOURCE_SHA256}" "${work}/flet.tar.gz" "${TEST_RUNTIMES_CACHE_DIR}"
  tar -xzf "${work}/flet.tar.gz" -C "${work}" --strip-components=1 "${top}/client" "${top}/packages"
  rm -f "${work}/flet.tar.gz"
  python3 -I "${FC_HERE}/flet-client-trim.py" --client "${work}/client"
}

# <work> <args...>: flutter in the trimmed client.
fc_flutter() {
  local work="$1"
  shift
  (cd "${work}/client" && "${FLUTTER_ROOT}/bin/flutter" --suppress-analytics "$@")
}

# The framework version flutter itself reports, which the stamp carries for the contract row.
fc_flutter_version() {
  python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["frameworkVersion"])' \
    "${FLUTTER_ROOT}/bin/cache/flutter.version.json"
}

# <work> <arch>: both clients built and installed, the desktop one checked against the image arch.
fc_build() {
  local work="$1" arch="$2" bundle
  # The committed lock carries every hosted package's sha256; pub refuses a download that differs.
  cp "${FC_LOCK}" "${work}/client/pubspec.lock"
  fc_flutter "${work}" pub get --enforce-lockfile
  fc_flutter "${work}" build linux --release
  fc_flutter "${work}" build web --wasm --release
  bundle="$(find "${work}/client/build/linux" -path '*/release/bundle' -type d | head -1)"
  [ -n "${bundle}" ] && [ -x "${bundle}/flet" ] || { echo "ERROR: flutter build linux left no bundle/flet" >&2; return 1; }
  [ -s "${work}/client/build/web/main.dart.wasm" ] || { echo "ERROR: flutter build web left no main.dart.wasm" >&2; return 1; }
  assert_elf_arch "${bundle}/flet" "${arch}"
  rm -rf "${FLET_CLIENT_DIR:?}"
  mkdir -p "${FLET_CLIENT_DIR}"
  cp -a "${bundle}" "${FLET_CLIENT_DIR}/linux"
  cp -a "${work}/client/build/web" "${FLET_CLIENT_DIR}/web"
  cp "${work}/client/pubspec.lock" "${FLET_CLIENT_DIR}/pubspec.lock"
  printf 'flet=%s flutter=%s extensions=none\n' "${FLET_BUILD_VERSION}" "$(fc_flutter_version)" > "${FLET_CLIENT_DIR}/BUILD"
}

# <out>: a fresh lock for FLET_BUILD_VERSION on this Flutter, for a reviewer to commit as flet-client.pubspec.lock.
fc_relock() {
  local work out="$1"
  work="$(mktemp -d)"
  fc_source "${work}"
  fc_flutter "${work}" pub get
  cp "${work}/client/pubspec.lock" "${out}"
  rm -rf "${work:?}"
  echo "OK: wrote ${out} for Flet ${FLET_BUILD_VERSION} on Flutter $(fc_flutter_version)"
}

fc_load() {
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/downloads.sh"
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/platform.sh"
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/load-versions-env.sh"
  load_versions_env "${VERSIONS_ENV}"
  : "${FLET_BUILD_VERSION:?}" "${FLET_CLIENT_SOURCE_SHA256:?}"
}

main() {
  local arch off work
  fc_load
  if [ "${1:-}" = relock ]; then
    fc_relock "${2:?relock needs an output path}"
    return 0
  fi
  arch="${FC_ARCH:-$(dpkg --print-architecture)}"
  off="$(fc_off_reason "${arch}")"
  if [ -n "${off}" ]; then
    fc_record_off "${off}" "${arch}"
    echo "NOTE: no Flet client on ${arch}: ${off}"
    return 0
  fi
  work="$(mktemp -d)"
  fc_source "${work}"
  if [ "${arch}" = riscv64 ]; then
    fc_with_engine fc_build "${work}" "${arch}"
  else
    fc_build "${work}" "${arch}"
  fi
  rm -rf "${work:?}"
  # flutter fetched the Linux and web engine artifacts as root into the tree uid 1001 must own.
  find "${FLUTTER_ROOT}" ! -user "${RUNTIME_UID}" -exec chown -h "${RUNTIME_UID}:${RUNTIME_UID}" {} +
  echo "OK: Flet client $(cat "${FLET_CLIENT_DIR}/BUILD") on ${arch}, $(du -sh "${FLET_CLIENT_DIR}/linux" | cut -f1) desktop"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
