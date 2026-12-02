#!/usr/bin/env bash
# Moves garage.service to the tool-pins.env release; a dry run unless GARAGE_INSTALL_CONFIRM=1 (linux/sccache-s3/README.md#updating-garage).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/01-core/load-versions-env.sh
source "${HERE}/../scripts/01-core/load-versions-env.sh"

PIN_FILE="${GARAGE_TOOL_PINS:-${HERE}/../scripts/01-core/tool-pins.env}"
BIN="${GARAGE_BIN:-/usr/local/bin/garage}"
CONFIG="${GARAGE_CONFIG:-/etc/garage/garage.toml}"
UNIT="${GARAGE_UNIT:-garage.service}"
BACKUP_DIR="${GARAGE_BACKUP_DIR:-/var/backups/garage}"
S3_PORT="${GARAGE_S3_PORT:-3900}"
CONFIRM="${GARAGE_INSTALL_CONFIRM:-0}"
RESTART=0
ROLLBACK=0

log() { printf '[garage] %s\n' "$*"; }
err() { printf '[garage] ERROR: %s\n' "$*" >&2; exit 1; }

for arg in "$@"; do
  case "${arg}" in
    --restart) RESTART=1 ;;
    --rollback) ROLLBACK=1 ;;
    *) err "unknown argument ${arg}; the flags are --restart and --rollback" ;;
  esac
done

load_versions_env "${PIN_FILE}"
: "${GARAGE_VERSION:?no GARAGE_VERSION in ${PIN_FILE}}"
: "${GARAGE_DOWNLOAD_BASE:?no GARAGE_DOWNLOAD_BASE in ${PIN_FILE}}"
: "${GARAGE_LINUX_X86_64_SHA256:?no GARAGE_LINUX_X86_64_SHA256 in ${PIN_FILE}}"
TARGET="v${GARAGE_VERSION}"
[ "$(uname -m)" = x86_64 ] || err "the pin covers x86_64 only; this host is $(uname -m)"

# "v2.6.0" from the first line of `garage --version`, or "none".
_version_of() {
  local out=""
  if [ -x "$1" ]; then out="$("$1" --version 2>/dev/null | awk 'NR == 1 { print $2 }' || true)"; fi
  printf '%s\n' "${out:-none}"
}

_sha_of() {
  if [ -f "$1" ]; then sha256sum "$1" | cut -d' ' -f1; else printf 'none\n'; fi
}

# Due when the binary is newer than the unit's start, or the unit is not up.
_restart_due() {
  local started
  [ -f "${BIN}" ] || return 0
  started="$(systemctl show -p ActiveEnterTimestamp --value "${UNIT}" 2>/dev/null || true)"
  [ -n "${started}" ] || return 0
  started="$(date -d "${started}" +%s 2>/dev/null)" || return 0
  if [ "$(stat -c %Y "${BIN}")" -gt "${started}" ]; then return 0; fi
  return 1
}

# Established client connections on the S3 port; "unknown" when ss cannot say, which counts as busy.
_s3_connections() {
  local out
  command -v ss >/dev/null 2>&1 || { printf 'unknown\n'; return 0; }
  if out="$(ss -Htn state established "( sport = :${S3_PORT} )" 2>/dev/null)"; then
    printf '%s' "${out}" | grep -c . || true
  else
    printf 'unknown\n'
  fi
}

# Prints why a restart must wait and returns 0; returns 1 when the S3 server is idle.
_busy_reason() {
  local n
  n="$(_s3_connections)"
  if [ "${n}" != 0 ]; then printf 'S3 connections on :%s: %s\n' "${S3_PORT}" "${n}"; return 0; fi
  if systemctl is-active --quiet sccache-evict.service 2>/dev/null; then printf 'sccache-evict.service is running\n'; return 0; fi
  return 1
}

# Downloads the pinned release into $1 and checks its digest before anything runs or is installed.
_fetch_verified() {
  local dir="$1" url="${GARAGE_DOWNLOAD_BASE}${GARAGE_VERSION}/x86_64-unknown-linux-musl/garage"
  local want="${GARAGE_LINUX_X86_64_SHA256}" got
  curl -fsSL --max-time 900 -o "${dir}/garage" "${url}" || err "download failed: ${url}"
  got="$(sha256sum "${dir}/garage" | cut -d' ' -f1)"
  [ "${got}" = "${want}" ] || err "checksum mismatch for ${url}: got ${got}; nothing was installed"
  chmod 755 "${dir}/garage"
  [ "$(_version_of "${dir}/garage")" = "${TARGET}" ] || err "the download does not report ${TARGET}"
}

# Keeps the binary about to be replaced, so --rollback can restore it.
_backup_current() {
  [ -f "${BIN}" ] || return 0
  install -d -m 755 "${BACKUP_DIR}"
  cp -p "${BIN}" "${BACKUP_DIR}/garage-$1-${2:0:12}"
  log "kept the previous binary in ${BACKUP_DIR}"
}

# Stages beside the target and renames in, so a failed copy never leaves a partial binary at BIN.
_place_binary() {
  install -m 755 "$1" "${BIN}.new" || err "could not stage ${BIN}.new"
  mv -f "${BIN}.new" "${BIN}" || err "could not move ${BIN}.new into place"
}

# Restarts the unit only when no S3 client is connected, then waits up to 30 s for it to answer.
_restart_when_idle() {
  local why i
  if why="$(_busy_reason)"; then
    log "restart pending: ${why}; run with --restart when idle"
    return 0
  fi
  systemctl restart "${UNIT}" || err "systemctl restart ${UNIT} failed; see --rollback"
  for ((i = 0; i < 30; i++)); do
    if systemctl is-active --quiet "${UNIT}" && "${BIN}" -c "${CONFIG}" status >/dev/null 2>&1; then
      log "restarted ${UNIT}; it answers"
      return 0
    fi
    sleep 1
  done
  err "${UNIT} did not answer within 30 s; see --rollback"
}

CUR="$(_version_of "${BIN}")"
CUR_SHA="$(_sha_of "${BIN}")"
NEED_INSTALL=0
if [ "${CUR}" != "${TARGET}" ] || [ "${CUR_SHA}" != "${GARAGE_LINUX_X86_64_SHA256}" ]; then NEED_INSTALL=1; fi

if [ "${ROLLBACK}" = 1 ]; then
  BACKUP="$(find "${BACKUP_DIR}" -maxdepth 1 -name 'garage-*' -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -n 1 | cut -d' ' -f2- || true)"
  [ -n "${BACKUP}" ] || err "no backup in ${BACKUP_DIR}"
  log "plan: restore ${BACKUP} over ${BIN} (${CUR} now)"
elif [ "${NEED_INSTALL}" = 1 ]; then
  log "plan: install ${TARGET} over ${CUR} (digest ${CUR_SHA:0:12} -> pin ${GARAGE_LINUX_X86_64_SHA256:0:12})"
elif ! _restart_due; then
  log "up to date: ${TARGET} at ${BIN}; the unit runs it"
  exit 0
else
  log "nothing to install: ${CUR} matches the pin, but the unit is not running it"
fi

if [ "${CONFIRM}" != 1 ]; then
  log "dry run: nothing changed; set GARAGE_INSTALL_CONFIRM=1 to apply"
  exit 0
fi
if [ "$(id -u)" != 0 ] && [ ! -w "$(dirname "${BIN}")" ]; then err "run as root (sudo) to write ${BIN}"; fi

if [ "${ROLLBACK}" = 1 ]; then
  _backup_current "${CUR}" "${CUR_SHA}"
  _place_binary "${BACKUP}"
  log "restored ${BACKUP}; the pin still says ${TARGET}, so the next install moves forward again"
elif [ "${NEED_INSTALL}" = 1 ]; then
  TMP="$(mktemp -d)"
  trap 'rm -rf -- "${TMP}"' EXIT
  _fetch_verified "${TMP}"
  _backup_current "${CUR}" "${CUR_SHA}"
  _place_binary "${TMP}/garage"
  log "installed ${TARGET} at ${BIN}"
fi

if ! _restart_due; then exit 0; fi
if [ "${RESTART}" = 1 ]; then
  _restart_when_idle
else
  log "restart pending: ${UNIT} does not run ${TARGET} yet; add --restart when idle"
fi
