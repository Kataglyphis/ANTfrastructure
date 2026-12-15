#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: below the Windows drive's floor, frees what an unelevated user may, from WSL: docs/linux-host-setup.md#b7a-automatic-reclaim

WINDOWS_DRIVE=/mnt/c
WINDOWS_MIN_FREE_GB=100
WINDOWS_BUILD_ROOTS=()
WINDOWS_BUILD_LEAVES=()
WINDOWS_LOG_DIR=""
WINDOWS_LOG=""
WINDOWS_SHORT=0
CLEAR_DISK_SPACE="${HERE}/../../windows/scripts/host/Clear-DiskSpace.ps1"

# Journal and, once it is open, the Windows transcript the owner reads.
wsay() {
  say "$@"
  [ -z "${WINDOWS_LOG}" ] || printf '[reclaim] %s\n' "$*" >> "${WINDOWS_LOG}"
}

# Runs a Windows tool with the drive as cwd (cmd.exe refuses a UNC cwd), CRs dropped, output to both logs.
wrun() {
  local rc
  set +e
  (cd "${WINDOWS_DRIVE}" && "$@") 2>&1 | tr -d '\r' | tee -a "${WINDOWS_LOG:-/dev/null}"
  rc="${PIPESTATUS[0]}"
  set -e
  return "${rc}"
}

windows_free_gb() { _disk_guard_free_gb "${WINDOWS_DRIVE}"; }

# A systemd unit's PATH has no Windows folders, so the tools are looked up where Windows installs them.
windows_extend_path() {
  local dir profile
  for dir in "${WINDOWS_DRIVE}/Windows/System32" "${WINDOWS_DRIVE}/Program Files/PowerShell/7" \
             "${WINDOWS_DRIVE}/Program Files/Docker/Docker/resources/bin" "${WINDOWS_DRIVE}/Program Files/Docker"; do
    [ -d "${dir}" ] && PATH="${PATH}:${dir}"
  done
  profile="$(windows_profile)"
  if [ -n "${profile}" ] && [ -d "${profile}/AppData/Local/Microsoft/WindowsApps" ]; then
    PATH="${PATH}:${profile}/AppData/Local/Microsoft/WindowsApps"
  fi
  return 0
}

# The Windows user's profile as a WSL path; empty when Windows cannot be asked.
windows_profile() {
  local win
  command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1 || return 0
  win="$( (cd "${WINDOWS_DRIVE}" && timeout 30 cmd.exe /d /c 'echo %USERPROFILE%') 2>/dev/null | tr -d '\r')" || return 0
  case "${win}" in [A-Za-z]:\\*) wslpath -u "${win}" 2>/dev/null || true ;; esac
}

# Opens the transcript in the scripts' log folder; a dry run writes nothing, so it opens none.
windows_open_log() {
  local dir="${WINDOWS_LOG_DIR}"
  [ "${DRY}" = 0 ] || return 0
  if [ -z "${dir}" ]; then
    dir="$(windows_profile)"
    [ -z "${dir}" ] || dir="${dir}/claude-logs"
  fi
  if [ -z "${dir}" ] || ! mkdir -p -- "${dir}" 2>/dev/null; then
    say "no Windows log folder; this step logs to the journal only"
    return 0
  fi
  WINDOWS_LOG="${dir}/reclaim-windows-space-$(date +%Y%m%d-%H%M%S).log"
  : > "${WINDOWS_LOG}" 2>/dev/null || WINDOWS_LOG=""
  [ -z "${WINDOWS_LOG}" ] || say "Windows transcript: ${WINDOWS_LOG}"
}

# Prints why a Windows build may be running, or nothing; a check that cannot answer counts as a build.
windows_build_running() {
  local procs names
  if ! command -v tasklist.exe >/dev/null 2>&1; then printf 'tasklist.exe not found, so Windows processes cannot be checked'; return 0; fi
  procs="$( (cd "${WINDOWS_DRIVE}" && timeout 60 tasklist.exe /fo csv /nh) 2>/dev/null | tr -d '\r')" \
    || { printf 'tasklist.exe failed'; return 0; }
  names="$(grep -i -o -E '^"(docker|nerdctl|buildctl|buildkitd)\.exe"' <<< "${procs}" | tr -d '"' | sort -u | tr '\n' ' ')" || true
  if [ -n "${names}" ]; then printf 'a container client runs on Windows: %s' "${names% }"; return 0; fi
  [ "${WINDOWS_DOCKER}" = 1 ] || return 0
  # A build container stays up between builds, so a running one is read as a build.
  names="$( (cd "${WINDOWS_DRIVE}" && timeout 60 docker.exe ps --format '{{.Names}}') 2>/dev/null | tr -d '\r')" \
    || { printf 'docker.exe ps failed'; return 0; }
  if [ -n "${names}" ]; then printf 'a Windows container is running: %s' "$(tr '\n' ' ' <<< "${names}" | sed 's/ $//')"; fi
  return 0
}

# 1 with a log line when no docker.exe engine for Windows containers answers.
WINDOWS_DOCKER=0
windows_docker_ready() {
  local os
  WINDOWS_DOCKER=0
  if ! command -v docker.exe >/dev/null 2>&1; then wsay "no docker.exe: Windows container images are not checked"; return 1; fi
  os="$( (cd "${WINDOWS_DRIVE}" && timeout 60 docker.exe info --format '{{.OSType}}') 2>/dev/null | tr -d '\r')" || os=""
  case "${os}" in
    windows) WINDOWS_DOCKER=1; return 0 ;;
    "") wsay "docker.exe engine does not answer: Windows container images are not checked" ;;
    *) wsay "docker.exe engine runs ${os} containers, not Windows ones: its images are not checked" ;;
  esac
  return 1
}

windows_floor_met() {
  local free
  free="$(windows_free_gb)"
  if [ "${DRY}" = 0 ] && [ "${ALWAYS}" = 0 ] && [ -n "${free}" ] && [ "${free}" -ge "${WINDOWS_MIN_FREE_GB}" ]; then return 0; fi
  return 1
}

# Temp files and stale build trees through Clear-DiskSpace.ps1's unelevated selection; it deletes only with -Apply.
windows_clear_files() {
  local pwsh script roots="" leaves="" root win rc=0
  if ! pwsh="$(command -v pwsh.exe)"; then wsay "no pwsh.exe: temp files and Windows build trees are not checked"; return 0; fi
  if ! script="$(wslpath -w "${CLEAR_DISK_SPACE}" 2>/dev/null)"; then wsay "Clear-DiskSpace.ps1 has no Windows path: skipped"; return 0; fi
  for root in "${WINDOWS_BUILD_ROOTS[@]}"; do
    if ! win="$(wslpath -w "${root}" 2>/dev/null)" || [ -z "${win}" ]; then wsay "keeping ${root}: it has no Windows path"; continue; fi
    roots+="${roots:+;}${win}"
  done
  [ "${#WINDOWS_BUILD_LEAVES[@]}" -eq 0 ] || leaves="$(IFS=';'; printf '%s' "${WINDOWS_BUILD_LEAVES[*]}")"
  # -File binds a list as one string, so roots and leaves travel ';'-joined.
  local args=(-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "${script}" -UserScopeOnly
              -BuildTreeOlderThanDays "${BUILD_TREE_AGE_DAYS}")
  [ -z "${roots}" ] || args+=(-BuildTreeRoot "${roots}")
  [ -z "${leaves}" ] || args+=(-BuildTreeLeaf "${leaves}")
  [ "${DRY}" = 1 ] || args+=(-Apply)
  wsay "Clear-DiskSpace.ps1 $([ "${DRY}" = 1 ] && printf 'report' || printf 'apply'): user temp${roots:+, build trees in ${roots}}"
  wrun timeout 2h "${pwsh}" "${args[@]}" || rc=$?
  [ "${rc}" = 0 ] || wsay "Clear-DiskSpace.ps1 exited ${rc}; nothing more from it this run"
  return 0
}

# Dangling images and build cache first: neither is anything's tag, so nothing has to be pulled again.
windows_prune_cache() {
  local verb
  for verb in image builder; do
    if [ "${DRY}" = 1 ]; then wsay "would run: docker.exe ${verb} prune -f"; continue; fi
    wrun docker.exe "${verb}" prune -f || wsay "docker.exe ${verb} prune -f failed"
  done
}

# Tagged images no container uses, the stopped build container's image excluded by Docker itself.
windows_prune_images() {
  if [ "${DRY}" = 1 ]; then wsay "would run: docker.exe image prune -a -f"; return 0; fi
  wrun docker.exe image prune -a -f || wsay "docker.exe image prune -a -f failed"
}

# The Windows drive left short fails the run too, so the unit shows it.
windows_rc() {
  if [ "${WINDOWS_SHORT}" = 1 ]; then printf 3; else printf '%s' "${1:-0}"; fi
}

reclaim_windows_space() {
  local free busy after
  if [ ! -d "${WINDOWS_DRIVE}" ]; then say "no Windows drive at ${WINDOWS_DRIVE}: not a WSL host, skipped"; return 0; fi
  free="$(windows_free_gb)"
  if [ "${ALWAYS}" = 0 ] && [ -n "${free}" ] && [ "${free}" -ge "${WINDOWS_MIN_FREE_GB}" ]; then
    say "${WINDOWS_DRIVE}: ${free}G free, floor ${WINDOWS_MIN_FREE_GB}G: nothing to do"
    return 0
  fi
  windows_extend_path
  windows_open_log
  wsay "${WINDOWS_DRIVE}: ${free:-?}G free, floor ${WINDOWS_MIN_FREE_GB}G$([ "${ALWAYS}" = 1 ] && printf ' (--always)')$([ "${DRY}" = 1 ] && printf ' (--dry-run)')"
  windows_docker_ready || true
  busy="$(windows_build_running)"
  if [ -n "${busy}" ]; then
    wsay "SKIPPED the Windows step, nothing was touched: ${busy}"
    return 0
  fi
  windows_clear_files
  if [ "${WINDOWS_DOCKER}" = 1 ]; then
    if windows_floor_met; then wsay "floor met; stopping before the Windows container cache"
    else windows_prune_cache; fi
    if windows_floor_met; then wsay "floor met; stopping before unused Windows images"
    else windows_prune_images; fi
  fi
  after="$(windows_free_gb)"
  wsay "Windows done: ${free:-?}G -> ${after:-?}G free"
  if [ "${DRY}" = 0 ] && [ "${ALWAYS}" = 0 ] && ! windows_floor_met; then
    WINDOWS_SHORT=1
    wsay "STILL BELOW the ${WINDOWS_MIN_FREE_GB}G floor on ${WINDOWS_DRIVE}; the rest is the owner's call (docs/windows-disk-usage.md)"
  fi
  return 0
}
