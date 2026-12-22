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

# <work> <arch>: fc_build with the riscv64 store served on loopback as the flutter tool's storage mirror, for that one build.
fc_with_engine() {
  local port
  [ -n "${FLUTTER_RISCV64_MAIN_COMMIT:-}" ] || { echo "ERROR: no riscv64 engine pin" >&2; return 1; }
  # Picked here, so the export can name the URL before the mirror binds it.
  port="$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
  (
    export FLUTTER_STORAGE_BASE_URL="http://127.0.0.1:${port}" FLUTTER_PREBUILT_ENGINE_VERSION="${FLUTTER_RISCV64_MAIN_COMMIT}"
    python3 -I "${FC_HERE}/flet-engine-mirror.py" "${port}" "${FLET_ENGINE_STORE_ROOT}" -- bash "${FC_HERE}/install-flet-client.sh" build "$@"
  )
}

# Both trees exist on every arch, so the image ENV never names a missing path.
fc_record_off() {
  mkdir -p "${FLET_CLIENT_DIR}/linux" "${FLET_CLIENT_DIR}/web"
  printf 'reason=%s\narch=%s\n' "$1" "$2" > "${FLET_CLIENT_DIR}/.flet-client-off"
}

# <work>: Flet's client/, packages/ and LICENSE at FLET_BUILD_VERSION, the client trimmed to core controls.
fc_source() {
  local work="$1" top="flet-${FLET_BUILD_VERSION}"
  download_verified_cached "https://github.com/flet-dev/flet/archive/refs/tags/v${FLET_BUILD_VERSION}.tar.gz" \
    "${FLET_CLIENT_SOURCE_SHA256}" "${work}/flet.tar.gz" "${TEST_RUNTIMES_CACHE_DIR}"
  tar -xzf "${work}/flet.tar.gz" -C "${work}" --strip-components=1 "${top}/client" "${top}/packages" "${top}/LICENSE"
  rm -f "${work}/flet.tar.gz"
  python3 -I "${FC_HERE}/flet-client-trim.py" --client "${work}/client"
}

# <work> <args...>: flutter in the trimmed client.
fc_flutter() {
  local work="$1"
  shift
  # Flutter extracts its artifact tarballs as root; their owner ids do not map in rootless BuildKit: docs/linux-cross-failures.md#flutter-cannot-extract-the-gradle-wrapper-in-the-package-stage
  (cd "${work}/client" && TAR_OPTIONS="--no-same-owner${TAR_OPTIONS:+ ${TAR_OPTIONS}}" "${FLUTTER_ROOT}/bin/flutter" --suppress-analytics "$@")
}

# The framework version flutter itself reports, which the stamp carries for the contract row.
fc_flutter_version() {
  python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["frameworkVersion"])' \
    "${FLUTTER_ROOT}/bin/cache/flutter.version.json"
}

# <file> <what>: non-empty or fail; callers "|| return 1", since errexit is off in some call contexts.
fc_require_file() {
  [ -s "$1" ] || { echo "ERROR: $2" >&2; return 1; }
}

# <work> <client>: Flet's LICENSE and Flutter's NOTICES.Z beside the client, each with a sha256 row the bundle re-checks.
fc_record_licenses() {
  local work="$1" client="$2" lic notices
  lic="${client}/licenses"
  notices="${client}/data/flutter_assets/NOTICES.Z"
  fc_require_file "${work}/LICENSE" "the Flet source archive has no LICENSE" || return 1
  fc_require_file "${notices}" "flutter build linux left no flutter_assets/NOTICES.Z" || return 1
  mkdir -p "${lic}"
  cp "${work}/LICENSE" "${lic}/flet-LICENSE"
  cp "${notices}" "${lic}/flutter-NOTICES.Z"
  {
    printf 'sha256\tpackage\tpath\tstored\n'
    printf '%s\tflet\tLICENSE\tflet-LICENSE\n' "$(sha256sum < "${lic}/flet-LICENSE" | cut -d' ' -f1)"
    printf '%s\tflutter\tdata/flutter_assets/NOTICES.Z\tflutter-NOTICES.Z\n' "$(sha256sum < "${lic}/flutter-NOTICES.Z" | cut -d' ' -f1)"
  } > "${lic}/notices.tsv"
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
  fc_require_file "${work}/client/build/web/main.dart.wasm" "flutter build web left no main.dart.wasm" || return 1
  assert_elf_arch "${bundle}/flet" "${arch}"
  rm -rf "${FLET_CLIENT_DIR:?}"
  mkdir -p "${FLET_CLIENT_DIR}"
  cp -a "${bundle}" "${FLET_CLIENT_DIR}/linux"
  fc_record_licenses "${work}" "${FLET_CLIENT_DIR}/linux"
  cp -a "${work}/client/build/web" "${FLET_CLIENT_DIR}/web"
  cp "${work}/client/pubspec.lock" "${FLET_CLIENT_DIR}/pubspec.lock"
  printf 'flet=%s flutter=%s extensions=none\n' "${FLET_BUILD_VERSION}" "$(fc_flutter_version)" > "${FLET_CLIENT_DIR}/BUILD"
}

# <arch>: the engine archive's frontend server is the Dart SDK's own; Google's arm64 archive holds the x86-64 one. docs/artifact-copy-completeness.md#flutters-arm64-engine-archive-holds-an-x86-64-file
fc_own_arch_frontend_server() {
  local name=frontend_server_aot.dart.snapshot sdk copy
  sdk="${FLUTTER_ROOT}/bin/cache/dart-sdk/bin/snapshots/${name}"
  for copy in "${FLUTTER_ROOT}"/bin/cache/artifacts/engine/linux-*/"${name}"; do
    [ -f "${copy}" ] || continue
    cmp -s "${sdk}" "${copy}" || cp "${sdk}" "${copy}"
    assert_elf_arch "${copy}" "$1"
  done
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
  if [ "${1:-}" = build ]; then
    fc_build "${2:?build needs a work dir}" "${3:?build needs an arch}"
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
    fc_with_engine "${work}" "${arch}"
  else
    fc_build "${work}" "${arch}"
  fi
  rm -rf "${work:?}"
  fc_own_arch_frontend_server "${arch}"
  # flutter fetched the Linux and web engine artifacts as root into the tree uid 1001 must own.
  find "${FLUTTER_ROOT}" ! -user "${RUNTIME_UID}" -exec chown -h "${RUNTIME_UID}:${RUNTIME_UID}" {} +
  echo "OK: Flet client $(cat "${FLET_CLIENT_DIR}/BUILD") on ${arch}, $(du -sh "${FLET_CLIENT_DIR}/linux" | cut -f1) desktop"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
