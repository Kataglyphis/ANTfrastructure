#!/usr/bin/env bash
set -euo pipefail

# The CPU build needs only the image's base libraries; the NPU/GPU build needs the host's QCOM drivers. docs/geniex-local-ai-setup.md#in-the-linux-arm64-image

: "${TR_CORE_DIR:=/opt/scripts/core}"
GENIEX_PREFIX=/usr/local/lib/geniex
GENIEX_BIN=/usr/local/bin/geniex
GENIEX_DOC_DIR=/usr/local/share/doc/geniex

# The binary's RUNPATH does not name the prefix, and libgeniex.so dlopens its plugin by name from llama_cpp/.
geniex_write_launcher() {
  mkdir -p "$(dirname "${GENIEX_BIN}")"
  cat > "${GENIEX_BIN}" <<EOF
#!/bin/sh
GENIEX_PREFIX="${GENIEX_PREFIX}"
LD_LIBRARY_PATH="\${GENIEX_PREFIX}:\${GENIEX_PREFIX}/llama_cpp\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export LD_LIBRARY_PATH
exec "\${GENIEX_PREFIX}/geniex" "\$@"
EOF
  chmod 0755 "${GENIEX_BIN}"
}

geniex_install() {
  local version="$1" sha="$2" tmp asset url
  asset="geniex-cli-linux-arm64-cpu-v${version}.tar.gz"
  url="https://github.com/qualcomm/GenieX/releases/download/v${version}/${asset}"
  tmp="$(mktemp -d)"
  if ! download_verified_file "${url}" "${sha}" "${tmp}/${asset}"; then
    rm -rf "${tmp}"
    return 1
  fi
  mkdir -p "${tmp}/extract"
  tar -xzf "${tmp}/${asset}" -C "${tmp}/extract" --strip-components=1
  if [ ! -x "${tmp}/extract/geniex" ] || [ ! -f "${tmp}/extract/libgeniex.so" ]; then
    echo "ERROR: ${asset} holds no geniex binary and libgeniex.so" >&2
    rm -rf "${tmp}"
    return 1
  fi
  rm -rf "${GENIEX_PREFIX}"
  mkdir -p "$(dirname "${GENIEX_PREFIX}")"
  mv "${tmp}/extract" "${GENIEX_PREFIX}"
  rm -rf "${tmp}"
  geniex_write_launcher
}

# BSD-3-Clause asks the distributor to reproduce LICENSE and NOTICE, and no release artifact carries them.
geniex_install_notices() {
  local version="$1" license_sha="$2" notice_sha="$3" tmp name pin
  tmp="$(mktemp -d)"
  for name in LICENSE NOTICE; do
    pin="${license_sha}"
    [ "${name}" = NOTICE ] && pin="${notice_sha}"
    if ! download_verified_file "https://raw.githubusercontent.com/qualcomm/GenieX/v${version}/${name}" "${pin}" "${tmp}/${name}"; then
      rm -rf "${tmp}"
      return 1
    fi
  done
  install -d -m 0755 "${GENIEX_DOC_DIR}"
  install -m 0644 "${tmp}/LICENSE" "${tmp}/NOTICE" "${GENIEX_DOC_DIR}/"
  install -m 0644 "${tmp}/LICENSE" "${tmp}/NOTICE" "${GENIEX_PREFIX}/"
  rm -rf "${tmp}"
}

# Every shared object resolves inside the prefix, and the CLI reports the pinned release.
geniex_verify() {
  local version="$1" f so missing="" got
  while IFS= read -r f; do
    [ "$(od -An -tx1 -N4 "${f}" 2>/dev/null | tr -d ' \n')" = 7f454c46 ] || continue
    while IFS= read -r so; do
      missing+=" ${f#"${GENIEX_PREFIX}"/}:${so}"
    done < <(elf_unresolved_needed --transitive "${f}" "${GENIEX_PREFIX}" "${GENIEX_PREFIX}/llama_cpp")
  done < <(find "${GENIEX_PREFIX}" -type f)
  if [ -n "${missing}" ]; then
    echo "ERROR: unresolved libraries:${missing}" >&2
    return 1
  fi
  got="$(timeout 120 "${GENIEX_BIN}" --version 2>&1 || true)"
  if ! grep -Eq "^GenieX CLI Version: +v${version//./\\.}\$" <<< "${got}"; then
    echo "ERROR: geniex reports '${got}', pin is v${version}" >&2
    return 1
  fi
  echo "OK: GenieX CLI v${version} (CPU build) runs as ${GENIEX_BIN}"
}

main() {
  local arch
  for lib in downloads.sh load-versions-env.sh platform.sh; do
    # shellcheck source=/dev/null
    source "${TR_CORE_DIR}/${lib}"
  done
  installer_pin_defaults
  load_versions_env "${VERSIONS_ENV}"
  arch="$(dpkg --print-architecture)"
  if [ "${arch}" != arm64 ]; then
    echo "NOTE: GenieX publishes a Linux arm64 CLI only; the ${arch} image ships none"
    return 0
  fi
  pin_format_ok GENIEX_VERSION '^[0-9]+\.[0-9]+\.[0-9]+$' 'a plain X.Y.Z version'
  pin_format_ok GENIEX_LINUX_ARM64_CPU_SHA256 '^[0-9a-f]{64}$' 'a lowercase sha256'
  pin_format_ok GENIEX_LICENSE_SHA256 '^[0-9a-f]{64}$' 'a lowercase sha256'
  pin_format_ok GENIEX_NOTICE_SHA256 '^[0-9a-f]{64}$' 'a lowercase sha256'
  geniex_install "${GENIEX_VERSION}" "${GENIEX_LINUX_ARM64_CPU_SHA256}"
  geniex_install_notices "${GENIEX_VERSION}" "${GENIEX_LICENSE_SHA256}" "${GENIEX_NOTICE_SHA256}"
  geniex_verify "${GENIEX_VERSION}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
