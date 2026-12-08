#!/usr/bin/env bash
# [PREFIX [CORE_DIR [BIN_DIR [DOC_DIR]]]]: the pinned GenieX CLI (CPU build) on arm64, SHA-verified, with the repository's LICENSE and NOTICE; other arches skip. docs/geniex-local-ai-setup.md § Shipped in the ARM64 images
set -euo pipefail

PREFIX="${1:-/opt/geniex}"
CORE_DIR="${2:-/opt/scripts/core}"
BIN_DIR="${3:-/usr/local/bin}"
DOC_DIR="${4:-/usr/local/share/doc/geniex}"

die() { printf 'install-geniex: ERROR: %s\n' "$*" >&2; exit 1; }

# shellcheck source=../01-core/load-versions-env.sh
source "${CORE_DIR}/load-versions-env.sh"
load_versions_env "${CORE_DIR}/tool-pins.env"
# shellcheck source=../01-core/downloads.sh
source "${CORE_DIR}/downloads.sh"

arch="$(uname -m)"
case "${arch}" in
  aarch64|arm64) ;;
  *) printf 'install-geniex: NOTE: GenieX publishes no %s CLI; none is installed\n' "${arch}"; exit 0 ;;
esac

: "${GENIEX_VERSION:?GENIEX_VERSION missing from tool-pins.env}"
pin_format_ok GENIEX_VERSION '^v[0-9]+\.[0-9]+\.[0-9]+$' "a release tag such as v0.12.2" || die "malformed GENIEX_VERSION"
for key in GENIEX_LINUX_ARM64_CPU_SHA256 GENIEX_LICENSE_SHA256 GENIEX_NOTICE_SHA256; do
  pin_format_ok "${key}" '^[0-9a-f]{64}$' "a lowercase SHA-256 digest" || die "malformed ${key}"
done

ver="${GENIEX_VERSION}"
release="https://github.com/qualcomm/GenieX/releases/download/${ver}"
raw="https://raw.githubusercontent.com/qualcomm/GenieX/${ver}"
asset="geniex-cli-linux-arm64-cpu-${ver}.tar.gz"
stage="$(mktemp -d)"
trap 'rm -rf "${stage}"' EXIT

download_verified_file "${release}/${asset}" "${GENIEX_LINUX_ARM64_CPU_SHA256}" "${stage}/${asset}" \
  || die "the verified GenieX ${ver} CLI download failed"
download_verified_file "${raw}/LICENSE" "${GENIEX_LICENSE_SHA256}" "${stage}/LICENSE" \
  || die "the verified GenieX ${ver} LICENSE download failed"
download_verified_file "${raw}/NOTICE" "${GENIEX_NOTICE_SHA256}" "${stage}/NOTICE" \
  || die "the verified GenieX ${ver} NOTICE download failed"

# The tarball's top directory is the versioned stem; --strip-components=1 lands the tree on a stable path, as the release's install.sh does.
tree="${PREFIX}/${ver}"
rm -rf "${tree}"
mkdir -p "${tree}"
tar -xzf "${stage}/${asset}" -C "${tree}" --strip-components=1
[ -x "${tree}/geniex" ] || die "${asset} holds no executable geniex"
[ -f "${tree}/libgeniex.so" ] || die "${asset} holds no libgeniex.so"
install -m 0644 "${stage}/LICENSE" "${stage}/NOTICE" "${tree}/"
install -d -m 0755 "${DOC_DIR}"
install -m 0644 "${stage}/LICENSE" "${stage}/NOTICE" "${DOC_DIR}/"

# A launcher, not a symlink: the binary's RUNPATH has no $ORIGIN entry, so it finds libgeniex.so only through LD_LIBRARY_PATH.
mkdir -p "${BIN_DIR}"
cat > "${BIN_DIR}/geniex" <<LAUNCHER
#!/bin/sh
GENIEX_PREFIX="${tree}"
LD_LIBRARY_PATH="\${GENIEX_PREFIX}\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}" \\
    exec "\${GENIEX_PREFIX}/geniex" "\$@"
LAUNCHER
chmod 0755 "${BIN_DIR}/geniex"

# The smoke that can run without a device: the installed launcher must report the pinned release.
report="$("${BIN_DIR}/geniex" --version 2>&1)" || die "geniex --version failed: ${report}"
case "${report}" in
  *"${ver}"*) ;;
  *) die "geniex --version reports '${report}', the pin is ${ver}" ;;
esac
printf 'install-geniex: GenieX CLI %s (CPU build) at %s, launcher %s, notices in %s (%s)\n' \
  "${ver}" "${tree}" "${BIN_DIR}/geniex" "${DOC_DIR}" "${arch}"
