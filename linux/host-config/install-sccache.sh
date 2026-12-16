#!/usr/bin/env bash
# Installs the pinned sccache release, per user unless root, through base-image.sh's install_sccache_pinned (docs/sccache-standard.md#set-up-a-linux-host).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE="${HERE}/../scripts/01-core"
PIN_FILE="${CORE}/versions.env"
OWNER="${CORE}/base-image.sh"
# shellcheck source=linux/scripts/01-core/logging.sh
source "${CORE}/logging.sh"
# shellcheck source=linux/scripts/01-core/downloads.sh
source "${CORE}/downloads.sh"
# shellcheck source=linux/scripts/01-core/load-versions-env.sh
source "${CORE}/load-versions-env.sh"

# base-image.sh is not sourced: loading it runs its module bootstrap and its final `main "$@"`.
owner_src="$(awk -v fn="install_sccache_pinned" '$0 == fn "() {" {p = 1} p {print} p && /^}$/ {exit}' "${OWNER}")"
[ -n "${owner_src}" ] || { printf '[ERROR] install_sccache_pinned not found in %s\n' "${OWNER}" >&2; exit 1; }
eval "${owner_src}"

# The raw lookup fills only an empty variable, so each pin is read into a fresh local: the file's value wins.
load_pins() {
  local ver='' base='' sha_x86='' sha_arm='' sha_rv=''
  [ -f "${PIN_FILE}" ] || { printf '[ERROR] %s is missing\n' "${PIN_FILE}" >&2; return 1; }
  load_raw_pin_if_empty ver SCCACHE_LINUX_VERSION "${PIN_FILE}" || return 1
  load_raw_pin_if_empty base SCCACHE_LINUX_DOWNLOAD_BASE "${PIN_FILE}" || return 1
  load_raw_pin_if_empty sha_x86 SCCACHE_LINUX_X86_64_SHA256 "${PIN_FILE}" || return 1
  load_raw_pin_if_empty sha_arm SCCACHE_LINUX_AARCH64_SHA256 "${PIN_FILE}" || return 1
  load_raw_pin_if_empty sha_rv SCCACHE_LINUX_RISCV64_SHA256 "${PIN_FILE}" || return 1
  SCCACHE_LINUX_VERSION="${ver}" SCCACHE_LINUX_DOWNLOAD_BASE="${base}"
  SCCACHE_LINUX_X86_64_SHA256="${sha_x86}" SCCACHE_LINUX_AARCH64_SHA256="${sha_arm}" SCCACHE_LINUX_RISCV64_SHA256="${sha_rv}"
  export SCCACHE_LINUX_VERSION SCCACHE_LINUX_DOWNLOAD_BASE SCCACHE_LINUX_X86_64_SHA256 SCCACHE_LINUX_AARCH64_SHA256 SCCACHE_LINUX_RISCV64_SHA256
  pin_format_ok SCCACHE_LINUX_VERSION '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9a-f]{7}(-[a-z0-9]+)+)?$' "a dotted version, or a hub build id" || return 1
  pin_format_ok SCCACHE_LINUX_DOWNLOAD_BASE '^https://.+/(sccache-)?v$' "an https release base ending in /v or /sccache-v" || return 1
  pin_format_ok SCCACHE_LINUX_X86_64_SHA256 '^[0-9a-f]{64}$' "a sha256" || return 1
  pin_format_ok SCCACHE_LINUX_AARCH64_SHA256 '^[0-9a-f]{64}$' "a sha256" || return 1
  pin_format_ok SCCACHE_LINUX_RISCV64_SHA256 '^[0-9a-f]{64}$' "a sha256" || return 1
}

# Per user unless root: ~/.local/bin needs no sudo, and root keeps the owner's /usr/local/bin.
default_install_dir() {
  if [ "$(id -u)" = 0 ]; then
    printf '%s\n' /usr/local/bin
  else
    printf '%s\n' "${HOME}/.local/bin"
  fi
}

install_dir() { printf '%s\n' "${SCCACHE_INSTALL_DIR:-$(default_install_dir)}"; }

# Whole-token match, so 10.21.0 is not 0.21.0; separators fold, since the hub id 0.21.0-3d067ce-x prints as 0.21.0+3d067ce.x.
reports_pin() {
  local out
  [ -x "$1" ] || return 1
  out="$(timeout 10 "$1" --version 2>/dev/null | head -n 1 | tr '+-' '..' || true)"
  case " ${out} " in
    *" ${SCCACHE_LINUX_VERSION//-/.} "*) return 0 ;;
    *) return 1 ;;
  esac
}

# The owner warns and keeps the apt sccache on failure, so the result is read back here.
install_pinned_into() {
  local dest="$1"
  mkdir -p -- "${dest}" || return 1
  SCCACHE_INSTALL_DIR="${dest}" install_sccache_pinned
  reports_pin "${dest}/sccache"
}

main() {
  local dry_run=0 arg dest target
  for arg in "$@"; do
    case "${arg}" in
      --dry-run) dry_run=1 ;;
      *) warn "unknown argument ${arg}; the only flag is --dry-run"; return 2 ;;
    esac
  done
  load_pins || return 1
  dest="$(install_dir)"
  target="${dest}/sccache"
  if reports_pin "${target}"; then
    log "already at ${SCCACHE_LINUX_VERSION}"
    return 0
  fi
  if [ "${dry_run}" = 1 ]; then
    log "dry run: nothing changed"
    log "host arch: $(uname -m)"
    log "pinned: ${SCCACHE_LINUX_VERSION}"
    log "would install into ${dest} through install_sccache_pinned"
    return 0
  fi
  if install_pinned_into "${dest}"; then
    log "installed ${SCCACHE_LINUX_VERSION} at ${target}"
    return 0
  fi
  warn "sccache ${SCCACHE_LINUX_VERSION} is not at ${target}; the warning above says why"
  return 1
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@" || exit $?
fi
