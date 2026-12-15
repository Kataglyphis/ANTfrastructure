#!/usr/bin/env bash
# Starts a command as a bounded systemd user unit that keeps the caller's PATH; see AGENTS.md § Scripts and shared code.
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: run-user-unit.sh --unit NAME --max SPAN [--wait] [--dir DIR] [--env K=V]... -- COMMAND [ARG...]
  --max      RuntimeMaxSec as a systemd span: N, Ns, Nm, Nmin, Nh or Nd
  --wait     block until the unit ends and exit with its status (the unit is collected afterwards)
  --dir      working directory (default: the caller's)
  --env      extra environment for the unit; PATH is always the caller's
EOF
  exit 2
}

unit="" max="" wait=0 dir="${PWD}"
envs=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --unit) [ "$#" -ge 2 ] || usage; unit="$2"; shift 2 ;;
    --max) [ "$#" -ge 2 ] || usage; max="$2"; shift 2 ;;
    --wait) wait=1; shift ;;
    --dir) [ "$#" -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --env) [ "$#" -ge 2 ] || usage; case "$2" in [A-Za-z_]*=*) envs+=(-E "$2") ;; *) usage ;; esac; shift 2 ;;
    --) shift; break ;;
    *) usage ;;
  esac
done
[ -n "${unit}" ] && [ "$#" -gt 0 ] || usage
[[ "${max}" =~ ^[1-9][0-9]*(s|m|min|h|d)?$ ]] || usage
[ -d "${dir}" ] || { echo "run-user-unit.sh: no such directory: ${dir}" >&2; exit 2; }

args=(--user "--unit=${unit}" -p "RuntimeMaxSec=${max}" -p TimeoutStopSec=120
      "--working-directory=${dir}" --expand-environment=no -E "PATH=${PATH}" "${envs[@]}")
[ "${wait}" = 0 ] || args+=(--wait --collect)

# A failed unit of the same name blocks a new start until its state is cleared.
systemctl --user reset-failed "${unit}" 2>/dev/null || true
exec systemd-run "${args[@]}" "$@"
