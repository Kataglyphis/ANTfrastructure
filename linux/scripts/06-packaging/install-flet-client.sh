#!/usr/bin/env bash
set -euo pipefail

# Flet's desktop and web client from its client/ sources on the image's Flutter, core controls and ANThology's: docs/consumer-image-contract.md#flets-desktop-and-web-client

FC_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The image passes /opt/scripts/core; a checkout finds it beside this directory.
: "${TR_CORE_DIR:=${FC_HERE%/*}/01-core}"
: "${VERSIONS_ENV:=${TR_CORE_DIR}/versions.env}"
: "${FLUTTER_ROOT:=/opt/flutter}"
: "${FLET_CLIENT_DIR:=/opt/flet-client}"
: "${TEST_RUNTIMES_CACHE_DIR:=}"
: "${RUNTIME_UID:=1001}"

# <arch>: the committed lock; riscv64's Flutter is newer and pins other SDK packages.
fc_lock() {
  case "$1" in
    riscv64) printf '%s' "${FC_HERE}/flet-client.riscv64.pubspec.lock" ;;
    *)       printf '%s' "${FC_HERE}/flet-client.pubspec.lock" ;;
  esac
}

# <work>: ANThology, whose packages/anthology_flet is the client's one extension: an app's own checkout, else the pinned commit.
fc_anthology() {
  local work="$1"
  if [ -n "${FC_ANTHOLOGY_TREE}" ]; then
    mkdir -p "${work}/ANThology"
    tar -C "${FC_ANTHOLOGY_TREE}" --exclude=./.git --exclude=./third_party --exclude=.dart_tool --exclude=./build -cf - . | tar -xf - -C "${work}/ANThology"
    return
  fi
  download_verified_cached "https://github.com/Kataglyphis/ANThology/archive/${ANTHOLOGY_COMMIT}.tar.gz" \
    "${ANTHOLOGY_SOURCE_SHA256}" "${work}/anthology.tar.gz" "${TEST_RUNTIMES_CACHE_DIR}"
  mkdir -p "${work}/ANThology"
  tar -xzf "${work}/anthology.tar.gz" -C "${work}/ANThology" --strip-components=1
  rm -f "${work}/anthology.tar.gz"
}

# <work>: Flet's client/, packages/ and LICENSE at FLET_BUILD_VERSION, the client trimmed to core controls and ANThology's, an app's under its own name and icon.
fc_source() {
  local work="$1" top="flet-${FLET_BUILD_VERSION}"
  download_verified_cached "https://github.com/flet-dev/flet/archive/refs/tags/v${FLET_BUILD_VERSION}.tar.gz" \
    "${FLET_CLIENT_SOURCE_SHA256}" "${work}/flet.tar.gz" "${TEST_RUNTIMES_CACHE_DIR}"
  tar -xzf "${work}/flet.tar.gz" -C "${work}" --strip-components=1 "${top}/client" "${top}/packages" "${top}/LICENSE"
  rm -f "${work}/flet.tar.gz"
  fc_anthology "${work}"
  python3 -I "${FC_HERE}/flet-client-trim.py" --client "${work}/client" ${FC_APP_CONFIG:+--app "${FC_APP_CONFIG}"}
}

# <work> <args...>: flutter in the trimmed client.
fc_flutter() {
  local work="$1"
  shift
  # Flutter extracts its artifact tarballs as root; their owner ids do not map in rootless BuildKit: docs/linux-cross-failures.md#flutter-cannot-extract-the-gradle-wrapper-in-the-package-stage
  (cd "${work}/client" && TAR_OPTIONS="--no-same-owner${TAR_OPTIONS:+ ${TAR_OPTIONS}}" "${FLUTTER_ROOT}/bin/flutter" --suppress-analytics "$@")
}

# <arch>: what flutter itself reports, for the stamp the contract row compares with the pin; riscv64 pins a commit, not a release.
fc_flutter_version() {
  local key=frameworkVersion
  [ "$1" != riscv64 ] || key=frameworkRevision
  python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' \
    "${FLUTTER_ROOT}/bin/cache/flutter.version.json" "${key}"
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

# <work> <arch>: the committed lock carries every hosted package's sha256, and pub refuses a download that differs.
fc_pub_get() {
  local work="$1" lock
  lock="$(fc_lock "$2")"
  cp "${lock}" "${work}/client/pubspec.lock"
  if [ -z "${FC_ANTHOLOGY_TREE}" ]; then
    fc_flutter "${work}" pub get --enforce-lockfile
    return
  fi
  # An app's ANThology may have a version the lock does not name, which --enforce-lockfile refuses.
  fc_flutter "${work}" pub get
  python3 -I "${FC_HERE}/flet-client-trim.py" --client "${work}/client" --lock "${lock}"
}

# <work> <arch>: the clients built and installed, the desktop one checked against the image arch; an app takes the desktop one alone.
fc_build() {
  local work="$1" arch="$2" bundle version
  fc_pub_get "${work}" "${arch}"
  version="$(fc_flutter_version "${arch}")" || return 1
  fc_flutter "${work}" build linux --release
  [ -n "${FC_ANTHOLOGY_TREE}" ] || fc_flutter "${work}" build web --wasm --release
  bundle="$(find "${work}/client/build/linux" -path '*/release/bundle' -type d | head -1)"
  [ -n "${bundle}" ] && [ -x "${bundle}/flet" ] || { echo "ERROR: flutter build linux left no bundle/flet" >&2; return 1; }
  [ -n "${FC_ANTHOLOGY_TREE}" ] || fc_require_file "${work}/client/build/web/main.dart.wasm" "flutter build web left no main.dart.wasm" || return 1
  assert_elf_arch "${bundle}/flet" "${arch}"
  rm -rf "${FLET_CLIENT_DIR:?}"
  mkdir -p "${FLET_CLIENT_DIR}"
  cp -a "${bundle}" "${FLET_CLIENT_DIR}/linux"
  fc_record_licenses "${work}" "${FLET_CLIENT_DIR}/linux"
  [ -n "${FC_ANTHOLOGY_TREE}" ] || cp -a "${work}/client/build/web" "${FLET_CLIENT_DIR}/web"
  cp "${work}/client/pubspec.lock" "${FLET_CLIENT_DIR}/pubspec.lock"
  printf 'flet=%s flutter=%s extensions=anthology_flet@%s\n' "${FLET_BUILD_VERSION}" "${version}" "${ANTHOLOGY_COMMIT:0:12}" > "${FLET_CLIENT_DIR}/BUILD"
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

# <out> <arch>: a fresh lock for FLET_BUILD_VERSION on this Flutter, for a reviewer to commit as that arch's lock.
fc_relock() {
  local work out="$1" arch="$2"
  work="$(mktemp -d)"
  fc_source "${work}"
  fc_flutter "${work}" pub get
  cp "${work}/client/pubspec.lock" "${out}"
  rm -rf "${work:?}"
  echo "OK: wrote ${out} for Flet ${FLET_BUILD_VERSION} on Flutter $(fc_flutter_version "${arch}"); commit it as $(basename "$(fc_lock "${arch}")")"
}

fc_load() {
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/downloads.sh"
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/platform.sh"
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/load-versions-env.sh"
  load_versions_env "${VERSIONS_ENV}"
  : "${FLET_BUILD_VERSION:?}" "${FLET_CLIENT_SOURCE_SHA256:?}" "${ANTHOLOGY_COMMIT:?}" "${ANTHOLOGY_SOURCE_SHA256:?}"
}

# <ANThology checkout>: the commit the stamp names; the checkout belongs to another user in CI's container.
fc_tree_commit() {
  [ -f "$1/packages/anthology_flet/pubspec.yaml" ] || { echo "ERROR: no packages/anthology_flet in $1; is ANThology checked out there?" >&2; return 1; }
  git -c safe.directory='*' -C "$1" rev-parse --verify HEAD
}

main() {
  local arch work
  FC_ANTHOLOGY_TREE=""
  FC_APP_CONFIG=""
  fc_load
  arch="${FC_ARCH:-$(dpkg --print-architecture)}"
  if [ "${1:-}" = app ]; then
    FLET_CLIENT_DIR="${2:?app needs an output directory}"
    FC_ANTHOLOGY_TREE="${3:?app needs an ANThology checkout}"
    FC_APP_CONFIG="${4:?app needs its app.json}"
    ANTHOLOGY_COMMIT="$(fc_tree_commit "${FC_ANTHOLOGY_TREE}")"
  fi
  if [ "${1:-}" = relock ]; then
    fc_relock "${2:?relock needs an output path}" "${arch}"
    return 0
  fi
  work="$(mktemp -d)"
  fc_source "${work}"
  fc_build "${work}" "${arch}"
  rm -rf "${work:?}"
  if [ -n "${FC_ANTHOLOGY_TREE}" ]; then
    echo "OK: Flet client $(cat "${FLET_CLIENT_DIR}/BUILD") on ${arch} for one app"
    return 0
  fi
  fc_own_arch_frontend_server "${arch}"
  # flutter fetched the Linux and web engine artifacts as root into the tree uid 1001 must own.
  find "${FLUTTER_ROOT}" ! -user "${RUNTIME_UID}" -exec chown -h "${RUNTIME_UID}:${RUNTIME_UID}" {} +
  echo "OK: Flet client $(cat "${FLET_CLIENT_DIR}/BUILD") on ${arch}, $(du -sh "${FLET_CLIENT_DIR}/linux" | cut -f1) desktop"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
