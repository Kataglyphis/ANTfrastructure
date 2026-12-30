#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: tells a build from a container's client, and finds the tools a bare shell misses: docs/automatic-reclaim.md#beside-running-work

# shellcheck source=prefix-common.sh
source "${HERE}/prefix-common.sh"

BUSY=""

# wsl.exe --exec starts without ~/.local/bin and the engine's prefix; both go last, so the caller's own tools win.
reclaim_extend_path() {
  local prefix
  prefix="$(nerdctl_host_prefix)"
  PATH="${PATH}:${HOME}/.local/bin:${prefix}/bin"
  export PATH
  if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "/run/user/$(id -u)" ]; then
    XDG_RUNTIME_DIR="/run/user/$(id -u)"
    export XDG_RUNTIME_DIR
  fi
}

# The engine whose running containers are asked for their mounts; empty on a host with none.
container_engine() {
  local name
  for name in nerdctl docker podman; do
    if command -v "${name}" >/dev/null 2>&1; then printf '%s' "${name}"; return 0; fi
  done
}

# 0 when no container's own process runs, whichever engine started it; a search that cannot answer fails.
no_container_process() {
  local rc=0
  pgrep -f 'containerd-shim|conmon' >/dev/null 2>&1 || rc=$?
  if [ "${rc}" != 1 ]; then return 1; fi
}

# 0 when the pid is the client of one container (`nerdctl run`), or has ended; the first engine verb decides, as in `nerdctl run image bash build`.
pid_is_runner() {
  local -a argv=()
  local arg
  [ -d "/proc/$1" ] || return 0
  mapfile -d '' -t argv 2>/dev/null < "/proc/$1/cmdline" || return 1
  case "${argv[0]:-}" in nerdctl*|*/nerdctl*) ;; *) return 1 ;; esac
  for arg in "${argv[@]:1}"; do
    case "${arg}" in
      run) return 0 ;;
      build|pull|push|save|load|compose|convert) return 1 ;;
    esac
  done
  return 1
}

# 0 when only containers and their clients keep the host busy; a build, or a check that cannot answer, stops every step.
only_containers_busy() {
  local line pid in_arguments=0
  while IFS= read -r line; do
    case "${line}" in
      "process "[0-9]*)
        pid="${line#process }"
        pid_is_runner "${pid%% *}" || return 1
        in_arguments=1 ;;
      "container "*|"containers: "*) in_arguments=0 ;;
      "pidfile: "*|"processes: "*) return 1 ;;
      # A client's arguments may hold line breaks, so what follows its line belongs to it.
      *) [ "${in_arguments}" = 1 ] || return 1 ;;
    esac
  done <<< "$1"
  return 0
}

# The volume names and paths in the arguments of every running client, as "word|word" lines like running_mounts': its container may be a moment away from `nerdctl ps`.
runner_mounts() {
  local line pid
  while IFS= read -r line; do
    case "${line}" in "process "[0-9]*) ;; *) continue ;; esac
    pid="${line#process }"
    tr '\0:,=' '\n\n\n\n' 2>/dev/null < "/proc/${pid%% *}/cmdline" | sed -n -E 's#^(/.+|[A-Za-z0-9][A-Za-z0-9_.-]*)$#\1|\1#p' || true
  done < <(_disk_guard_build_procs)
}

show_busy() { printf '%s\n' "${BUSY}" | cut -c1-160 | head -n 12 | sed 's/^/  /'; }

# 0 when a build is in the way; a dry run only reads, so it reports anyway and says what a real run would do now.
blocked_by_build() {
  if [ -z "${BUSY}" ] || only_containers_busy "${BUSY}"; then return 1; fi
  if [ "${DRY}" = 1 ]; then
    say "a build is running: now a real run would touch nothing"
    show_busy
    return 1
  fi
  say "SKIPPED: a build or container is running, nothing was touched:"
  show_busy
  return 0
}
