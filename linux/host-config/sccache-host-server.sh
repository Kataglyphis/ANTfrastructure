#!/usr/bin/env bash
# Keeps this user's native sccache server on disk -> S3, and on disk alone while the bucket is away: docs/sccache-standard.md#native-builds-on-the-host
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The installed copy keeps both libraries beside it, so a branch switch in the checkout cannot break the timer.
CORE="${HERE}/../scripts/01-core"
[ -f "${CORE}/sccache-s3-level.sh" ] || CORE="${HERE}"
# shellcheck source=linux/scripts/01-core/logging.sh
source "${CORE}/logging.sh"
# shellcheck source=linux/scripts/01-core/sccache-s3-level.sh
source "${CORE}/sccache-s3-level.sh"

UNIT=kataglyphis-sccache
LIB_DIR="${HOME}/.local/lib/kataglyphis/sccache"
UNIT_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/systemd/user"
CONFIG="${XDG_CONFIG_HOME:-${HOME}/.config}/sccache/config"
MARK="# written by sccache-host-server.sh"
: "${SCCACHE_HOST_CACHE_GIB:=30}"

usage() {
  cat >&2 <<'USAGE'
usage: sccache-host-server.sh [--install | --uninstall | --status]
  (no flag)    starts the server, or moves it to the levels that answer now
  --install    writes the disk-only config and runs the check at login and every 5 minutes
  --uninstall  removes the timer, the installed copy and the config this script wrote
USAGE
}

# Prints the port the plain `sccache` client talks to.
server_port() { printf '%s\n' "${SCCACHE_SERVER_PORT:-4226}"; }

# 0 when a server listens; asking sccache itself would start one.
server_listens() {
  # shellcheck disable=SC2016 # the inner bash expands $1
  timeout 2 bash -c ': >"/dev/tcp/127.0.0.1/$1"' _ "$(server_port)" 2>/dev/null
}

# Prints none, disk or s3: what the running server uses now.
server_level() {
  server_listens || { echo none; return 0; }
  # Not a pipe: grep -q ends early, and under pipefail the writer's SIGPIPE would report an S3 server as disk.
  if grep -q '"name":"L[0-9]* (s3)"' <<< "$(sccache --show-stats --stats-format json 2>/dev/null)"; then echo s3; else echo disk; fi
}

server_requests() {
  sccache --show-stats --stats-format json 2>/dev/null | sed -n 's/.*"compile_requests":\([0-9]*\).*/\1/p' | head -n 1
}

# 0 when no compile arrived for 2 s, so a restart interrupts nobody.
server_idle() {
  local before
  before="$(server_requests)"
  sleep 2
  if [ "${before}" = "$(server_requests)" ]; then return 0; fi
  return 1
}

# <NAME=value>...: a fresh server; the key reaches this process alone.
start_server() {
  sccache --stop-server >/dev/null 2>&1 || true
  env -u SCCACHE_WEBDAV_ENDPOINT "$@" SCCACHE_IDLE_TIMEOUT=0 sccache --start-server >/dev/null 2>&1
}

# <NAME=value>...: start_server, again when a compile's own disk-only server took the port first; 1 when the bucket is the cause.
claim_server() {
  local _
  for _ in 1 2 3; do
    if start_server "$@"; then return 0; fi
    server_listens || return 1
  done
  return 1
}

ensure() {
  local have want=disk why=""
  local -a s3=()
  command -v sccache >/dev/null 2>&1 || die "sccache is not on PATH: run install-sccache.sh first"
  case "${KATAGLYPHIS_SCCACHE_S3:-on}" in
    0|off|false|no) ;;
    # The library words its messages for a container RUN, so the reason is reported here.
    *) sccache_s3_env s3 why 2>/dev/null ;;
  esac
  [ -z "${why}" ] || warn "no S3 level: ${why#degraded }; the server runs on disk alone"
  [ "${#s3[@]}" -eq 0 ] || want=s3
  have="$(server_level)"
  if [ "${have}" = "${want}" ]; then
    info "sccache server: ${have}, unchanged"
    return 0
  fi
  # Gaining S3 can wait for a quiet moment; losing it cannot, since every miss then waits about 30 s for the bucket.
  if [ "${have}" = disk ] && ! server_idle; then
    info "sccache server: disk, busy; S3 joins at the next check"
    return 0
  fi
  if ! claim_server "${s3[@]}"; then
    [ "${want}" = s3 ] || die "the sccache server did not start"
    warn "the server did not start with the S3 level; starting it on disk alone"
    want=disk
    start_server || die "the sccache server did not start"
  fi
  info "sccache server: ${have} -> ${want}"
}

write_config() {
  if [ -f "${CONFIG}" ] && ! grep -qF "${MARK}" "${CONFIG}"; then
    warn "${CONFIG} is not this script's, so it stays as it is"
    return 0
  fi
  mkdir -p "$(dirname "${CONFIG}")"
  # Disk only: a client starts a server from this file, and an absent bucket fails every compile. 30 s: a busy host's start passes the 10 s default.
  printf '%s\nserver_startup_timeout_ms = 30000\n\n[cache.multilevel]\nchain = ["disk"]\n\n[cache.disk]\ndir = "%s"\nsize = %d\n' \
    "${MARK}" "${SCCACHE_DIR:-${HOME}/.cache/sccache}" "$((SCCACHE_HOST_CACHE_GIB * 1024 * 1024 * 1024))" > "${CONFIG}"
}

install_units() {
  mkdir -p "${LIB_DIR}" "${UNIT_DIR}"
  install -m 755 "${HERE}/sccache-host-server.sh" "${LIB_DIR}/sccache-host-server.sh"
  install -m 644 "${CORE}/logging.sh" "${CORE}/sccache-s3-level.sh" "${LIB_DIR}/"
  # KillMode=process: the server is this unit's child and must outlive it.
  printf '%s\n' '[Unit]' 'Description=sccache server on disk and S3 (docs/sccache-standard.md)' '' '[Service]' 'Type=oneshot' 'KillMode=process' \
    'Environment=PATH=%h/.local/bin:%h/.cargo/bin:/usr/local/bin:/usr/bin:/bin' \
    'ExecStart=%h/.local/lib/kataglyphis/sccache/sccache-host-server.sh' '' '[Install]' 'WantedBy=default.target' > "${UNIT_DIR}/${UNIT}.service"
  printf '%s\n' '[Unit]' 'Description=Checks the sccache server levels' '' '[Timer]' 'OnStartupSec=5s' 'OnUnitInactiveSec=5min' 'AccuracySec=10s' '' \
    '[Install]' 'WantedBy=timers.target' > "${UNIT_DIR}/${UNIT}.timer"
  systemctl --user daemon-reload
  # The service too: a build in a cold WSL's first seconds would start a disk-only server before the timer does.
  systemctl --user enable "${UNIT}.service" "${UNIT}.timer" >/dev/null 2>&1
  systemctl --user restart "${UNIT}.timer"
  systemctl --user start "${UNIT}.service"
}

uninstall_units() {
  systemctl --user disable --now "${UNIT}.timer" "${UNIT}.service" >/dev/null 2>&1 || true
  rm -f "${UNIT_DIR}/${UNIT}.service" "${UNIT_DIR}/${UNIT}.timer"
  systemctl --user daemon-reload || true
  rm -rf "${LIB_DIR}"
  if [ -f "${CONFIG}" ] && grep -qF "${MARK}" "${CONFIG}"; then rm -f "${CONFIG}"; fi
  sccache --stop-server >/dev/null 2>&1 || true
}

case "${1:-}" in
  '')          ensure ;;
  --install)   write_config; install_units; info "installed; the server runs on: $(server_level)" ;;
  --uninstall) uninstall_units; info "removed; the cache directory stays" ;;
  --status)    printf 'server: %s\n' "$(server_level)" ;;
  -h|--help)   usage ;;
  *)           warn "unknown argument $1"; usage; exit 2 ;;
esac
