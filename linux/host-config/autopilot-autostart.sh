#!/usr/bin/env bash
# Keeps the chain autopilot as an enabled user unit that survives a reboot (--install | --uninstall | --status): docs/linux-host-setup.md#b12-chain-autopilot-autostart
set -euo pipefail

AS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AS_SELF="${AS_HERE}/$(basename "${BASH_SOURCE[0]}")"
# shellcheck source=linux/scripts/01-core/artifact-common.sh
source "${AS_HERE}/../scripts/01-core/artifact-common.sh"

AS_MODE=status
AS_UNIT=chain-autopilot
AS_ARCHES=""
AS_RUNNER="${HOME}/ap-runner"
AS_STATE=""
AS_REMOTE=origin
AS_BRANCH=develop
AS_UNIT_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/systemd/user"

as_usage() {
  cat <<'EOF'
Usage: autopilot-autostart.sh [--install | --uninstall | --status] [options]

  --install          Write, enable and start the user unit; turns on linger
  --uninstall        Disable and remove the unit; a running loop keeps running
  --status           Print the unit, linger, runner and stop state (default)

Options:
  --arches LIST      Passed to chain-autopilot.sh run (default: its own rotation)
  --runner DIR       Checkout the loop runs from (default ~/ap-runner)
  --state-dir DIR    Autopilot state (default <runner>/logs/autopilot)
  --unit NAME        Unit name (default chain-autopilot)
  --remote NAME      Remote the runner follows (default origin)
  --branch NAME      Branch the runner follows (default develop)
The unit refreshes the runner at each start, never while a chain runs.
EOF
}

as_parse() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --install) AS_MODE=install; shift ;;
      --uninstall) AS_MODE=uninstall; shift ;;
      --status) AS_MODE=status; shift ;;
      --refresh) AS_MODE=refresh; shift ;;
      --arches|--runner|--state-dir|--unit|--remote|--branch)
        [ "$#" -ge 2 ] || { as_usage >&2; exit 2; }
        as_set_opt "$1" "$2"; shift 2 ;;
      -h|--help) as_usage; exit 0 ;;
      *) as_usage >&2; exit 2 ;;
    esac
  done
  [ -n "${AS_STATE}" ] || AS_STATE="${AS_RUNNER}/logs/autopilot"
  as_check_path --runner "${AS_RUNNER}"
  as_check_path --state-dir "${AS_STATE}"
}

as_set_opt() {
  case "$1" in
    --arches) AS_ARCHES="$(normalize_target_arches "$2")" || exit 2 ;;
    --runner) AS_RUNNER="$2" ;;
    --state-dir) AS_STATE="$2" ;;
    --unit) [[ "$2" =~ ^[A-Za-z0-9_.-]+$ ]] || err "--unit $2: letters, digits, dot, dash and underscore only"; AS_UNIT="$2" ;;
    --remote) [[ "$2" =~ ^[A-Za-z0-9_.-]+$ ]] || err "--remote $2: not a remote name"; AS_REMOTE="$2" ;;
    --branch) [[ "$2" =~ ^[A-Za-z0-9_./-]+$ ]] || err "--branch $2: not a branch name"; AS_BRANCH="$2" ;;
  esac
}

# The path lands unquoted in ExecStart=, where a space would split it and a % is a specifier.
as_check_path() {
  [[ "$2" =~ ^/[A-Za-z0-9._/@+-]+$ ]] || err "$1 $2: an absolute path of letters, digits and ._/@+- only"
}

# systemd unquotes and expands specifiers in Environment=, so PATH is escaped for both.
as_unit_quote() {
  local v="$1"
  v="${v//\\/\\\\}"
  v="${v//\"/\\\"}"
  v="${v//%/%%}"
  printf '%s' "${v}"
}

as_render_unit() {
  local arches_arg=""
  [ -z "${AS_ARCHES}" ] || arches_arg=" --arches ${AS_ARCHES}"
  cat <<EOF
[Unit]
Description=Chain autopilot over ${AS_REMOTE}/${AS_BRANCH} (docs/linux-host-setup.md B12)
Wants=buildkit.service
After=containerd.service buildkit.service rootless-binfmt.service
ConditionPathExists=!${AS_STATE}/stop
StartLimitIntervalSec=0

[Service]
Type=simple
WorkingDirectory=${AS_RUNNER}
Environment="PATH=$(as_unit_quote "${PATH}")"
ExecStartPre=/usr/bin/env bash ${AS_SELF} --refresh --runner ${AS_RUNNER} --state-dir ${AS_STATE} --remote ${AS_REMOTE} --branch ${AS_BRANCH}
ExecStart=/usr/bin/env bash ${AS_RUNNER}/linux/scripts/chain-autopilot.sh run${arches_arg} --state-dir ${AS_STATE}
Restart=on-failure
RestartSec=5min
RestartSteps=4
RestartMaxDelaySec=1h
TimeoutStopSec=120

[Install]
WantedBy=default.target
EOF
}

as_linger() { loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null || true; }

# Without linger the user manager, and the unit with it, waits for a login that a booted WSL never makes.
as_ensure_linger() {
  if [ "$(as_linger)" = yes ]; then return 0; fi
  loginctl enable-linger "$(id -un)" >/dev/null 2>&1 || log "loginctl enable-linger was refused"
  if [ "$(as_linger)" != yes ]; then
    err "linger is off for $(id -un), so the unit would not start at boot; fix: sudo loginctl enable-linger $(id -un)"
  fi
  log "linger on for $(id -un)"
}

as_ensure_runner() {
  local hub
  if [ -e "${AS_RUNNER}" ]; then
    git -C "${AS_RUNNER}" rev-parse --is-inside-work-tree >/dev/null 2>&1 || err "${AS_RUNNER} exists but is not a git checkout"
    return 0
  fi
  hub="$(cd "${AS_HERE}/../.." && pwd)"
  git -C "${hub}" fetch -q "${AS_REMOTE}" "${AS_BRANCH}" || err "cannot fetch ${AS_REMOTE}/${AS_BRANCH} into ${hub}"
  git -C "${hub}" worktree add -q --detach "${AS_RUNNER}" FETCH_HEAD || err "cannot add the runner worktree ${AS_RUNNER}"
  log "runner ${AS_RUNNER} added from ${hub}"
}

# ExecStartPre: the runner moves only at a unit start, never under a loop that holds the state lock.
as_refresh() {
  local dirty
  mkdir -p "${AS_STATE}"
  exec 9>> "${AS_STATE}/lock"
  flock -n 9 || err "another autopilot holds ${AS_STATE}/lock; the runner stays where it is"
  dirty="$(git -C "${AS_RUNNER}" status --porcelain --untracked-files=no)" || err "cannot read ${AS_RUNNER}'s status"
  [ -z "${dirty}" ] || err "${AS_RUNNER} has local changes; commit or drop them, the runner refreshes only a clean tree"
  git -C "${AS_RUNNER}" fetch -q "${AS_REMOTE}" "${AS_BRANCH}" || err "cannot fetch ${AS_REMOTE}/${AS_BRANCH}; the unit retries"
  git -C "${AS_RUNNER}" checkout -q --detach FETCH_HEAD || err "cannot move ${AS_RUNNER} to ${AS_REMOTE}/${AS_BRANCH}"
  log "runner ${AS_RUNNER} at $(git -C "${AS_RUNNER}" rev-parse --short HEAD) (${AS_REMOTE}/${AS_BRANCH})"
}

as_install() {
  local file="${AS_UNIT_DIR}/${AS_UNIT}.service"
  systemctl --user show-environment >/dev/null 2>&1 || err "no systemd user manager; set systemd=true in /etc/wsl.conf"
  command -v nerdctl >/dev/null 2>&1 || err "nerdctl is not on PATH; run --install from a login shell, the unit keeps this PATH"
  as_ensure_linger
  as_ensure_runner
  [ -f "${AS_RUNNER}/linux/scripts/chain-autopilot.sh" ] || err "${AS_RUNNER} carries no linux/scripts/chain-autopilot.sh"
  mkdir -p "${AS_UNIT_DIR}" "${AS_STATE}"
  as_render_unit > "${file}.tmp"
  mv -f "${file}.tmp" "${file}"
  log "wrote ${file}"
  if [ -e "${AS_STATE}/stop" ]; then
    rm -f "${AS_STATE}/stop"
    log "cleared the stop request in ${AS_STATE}"
  fi
  systemctl --user daemon-reload
  systemctl --user enable "${AS_UNIT}.service"
  # A restart would kill the running chain; the new unit file applies at the next start.
  if systemctl --user is-active --quiet "${AS_UNIT}.service"; then
    log "${AS_UNIT} is running; the new unit applies after chain-autopilot.sh stop and systemctl --user start ${AS_UNIT}"
    return 0
  fi
  systemctl --user start --no-block "${AS_UNIT}.service"
  log "started ${AS_UNIT}; follow it with journalctl --user -u ${AS_UNIT} -f"
}

as_uninstall() {
  systemctl --user disable "${AS_UNIT}.service" 2>/dev/null || log "${AS_UNIT} was not enabled"
  rm -f "${AS_UNIT_DIR}/${AS_UNIT}.service"
  systemctl --user daemon-reload
  if systemctl --user is-active --quiet "${AS_UNIT}.service"; then
    log "${AS_UNIT} still runs; end it with chain-autopilot.sh stop --state-dir ${AS_STATE}"
  fi
  log "removed ${AS_UNIT}; linger stays as it is"
}

as_status() {
  printf 'unit      %s: %s, %s\n' "${AS_UNIT}" \
    "$(systemctl --user is-enabled "${AS_UNIT}.service" 2>/dev/null || true)" \
    "$(systemctl --user is-active "${AS_UNIT}.service" 2>/dev/null || true)"
  printf 'linger    %s\n' "$(as_linger)"
  printf 'runner    %s at %s\n' "${AS_RUNNER}" "$(git -C "${AS_RUNNER}" rev-parse --short HEAD 2>/dev/null || printf missing)"
  printf 'stop      %s\n' "$([ -e "${AS_STATE}/stop" ] && printf 'asked: the unit will not start' || printf none)"
}

as_main() {
  as_parse "$@"
  case "${AS_MODE}" in
    install) as_install ;;
    uninstall) as_uninstall ;;
    refresh) as_refresh ;;
    status) as_status ;;
  esac
}

[ "${BASH_SOURCE[0]}" != "$0" ] || as_main "$@"
