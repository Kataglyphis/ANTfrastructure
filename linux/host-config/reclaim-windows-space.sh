#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: below the Windows drive's floor, frees what an unelevated user may, from WSL: docs/automatic-reclaim.md#on-windows

WINDOWS=0
# The chain's disk guard reads the same two knobs, so both judge one drive by one floor.
WINDOWS_DRIVE="${CROSS_HOST_DRIVE:-/mnt/c}"
WINDOWS_PROFILE=""
WINDOWS_MIN_FREE_GB="${CROSS_HOST_MIN_FREE_GB:-100}"
WINDOWS_BUILD_ROOTS=()
WINDOWS_BUILD_LEAVES=()
WINDOWS_SCRATCH_ROOTS=()
WINDOWS_LOG_DIR=""
WINDOWS_LOG=""
WINDOWS_SHORT=0
WINDOWS_DOCKER=0
WINDOWS_TASKS=""
CLEAR_DISK_SPACE="${HERE}/../../windows/scripts/host/Clear-DiskSpace.ps1"

# 0 when it took the argument; the caller checks the values afterwards.
windows_parse_arg() {
  case "$1" in
    --windows) ;;
    --windows-min-free-gb=*) WINDOWS_MIN_FREE_GB="${1#*=}" ;;
    --windows-drive=?*) WINDOWS_DRIVE="${1#*=}" ;;
    --windows-build-root=?*) WINDOWS_BUILD_ROOTS+=("${1#*=}") ;;
    --windows-build-leaf=?*) WINDOWS_BUILD_LEAVES+=("${1#*=}") ;;
    --windows-scratch-root=?*) WINDOWS_SCRATCH_ROOTS+=("${1#*=}") ;;
    --windows-log-dir=?*) WINDOWS_LOG_DIR="${1#*=}" ;;
    *) return 1 ;;
  esac
  WINDOWS=1
  return 0
}

windows_args_valid() { _disk_guard_positive_integer "${WINDOWS_MIN_FREE_GB}"; }

# Journal and, once it is open, the Windows transcript the owner reads.
wsay() {
  say "$@"
  if [ -n "${WINDOWS_LOG}" ]; then printf '[reclaim] %s\n' "$*" >> "${WINDOWS_LOG}"; fi
  return 0
}

# Runs a Windows tool from the drive (cmd.exe refuses a UNC cwd), CRs dropped; with --log, its output also goes to the transcript.
win() {
  local log=/dev/null
  if [ "$1" = --log ]; then log="${WINDOWS_LOG:-/dev/null}"; shift; fi
  (cd "${WINDOWS_DRIVE}" && "$@") 2>&1 | tr -d '\r' | tee -a "${log}"
  return "${PIPESTATUS[0]}"
}

# The Windows user's profile as a WSL path; empty when Windows cannot be asked.
windows_profile() {
  local profile
  command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1 || return 0
  profile="$(win timeout 30 cmd.exe /d /c 'echo %USERPROFILE%' 2>/dev/null)" || return 0
  case "${profile}" in [A-Za-z]:\\*) wslpath -u "${profile}" 2>/dev/null || true ;; esac
}

# A systemd unit's PATH has no Windows folders, so the tools are looked up where Windows installs them.
windows_extend_path() {
  local dir apps
  for dir in "${WINDOWS_DRIVE}/Windows/System32" "${WINDOWS_DRIVE}/Program Files/PowerShell/7" \
             "${WINDOWS_DRIVE}/Program Files/Docker/Docker/resources/bin" "${WINDOWS_DRIVE}/Program Files/Docker"; do
    if [ -d "${dir}" ]; then PATH="${PATH}:${dir}"; fi
  done
  WINDOWS_PROFILE="$(windows_profile)"
  apps="${WINDOWS_PROFILE}/AppData/Local/Microsoft/WindowsApps"
  if [ -n "${WINDOWS_PROFILE}" ] && [ -d "${apps}" ]; then PATH="${PATH}:${apps}"; fi
  return 0
}

# Opens the transcript in the scripts' log folder; a dry run writes nothing, so it opens none.
windows_open_log() {
  local dir="${WINDOWS_LOG_DIR:-${WINDOWS_PROFILE:+${WINDOWS_PROFILE}/claude-logs}}"
  [ "${DRY}" = 0 ] || return 0
  if [ -z "${dir}" ] || ! mkdir -p -- "${dir}" 2>/dev/null; then
    say "no Windows log folder; this step logs to the journal only"
    return 0
  fi
  WINDOWS_LOG="${dir}/reclaim-windows-space-$(date +%Y%m%d-%H%M%S).log"
  : > "${WINDOWS_LOG}" 2>/dev/null || WINDOWS_LOG=""
  if [ -n "${WINDOWS_LOG}" ]; then say "Windows transcript: ${WINDOWS_LOG}"; fi
  return 0
}

# Prints why a Windows build may be running, or nothing; a check that cannot answer counts as a build. buildkitd.exe is no sign of one: Stevedore runs it as a service.
windows_build_running() {
  local clients running
  command -v tasklist.exe >/dev/null 2>&1 || { printf 'tasklist.exe not found, so Windows processes cannot be checked'; return 0; }
  [ -n "${WINDOWS_TASKS}" ] || { printf 'tasklist.exe failed'; return 0; }
  clients="$(grep -i -o -E '^"(docker|nerdctl|buildctl)\.exe"' <<< "${WINDOWS_TASKS}" | tr -d '"' | sort -u | paste -sd' ')" || true
  if [ -n "${clients}" ]; then printf 'a container client runs on Windows: %s' "${clients}"; return 0; fi
  [ "${WINDOWS_DOCKER}" = 1 ] || return 0
  # A build container stays up between builds, so a running one is read as a build.
  running="$(win timeout 60 docker.exe ps --format '{{.Names}}')" || { printf 'docker.exe ps failed'; return 0; }
  if [ -n "${running}" ]; then printf 'a Windows container is running: %s' "$(paste -sd' ' <<< "${running}")"; fi
  return 0
}

# Sets WINDOWS_DOCKER when a docker.exe engine for Windows containers answers; logs why not otherwise.
windows_docker_ready() {
  local os
  WINDOWS_DOCKER=0
  if ! command -v docker.exe >/dev/null 2>&1; then wsay "no docker.exe: Windows container images are not checked"; return 0; fi
  os="$(win timeout 60 docker.exe info --format '{{.OSType}}' 2>/dev/null)" || os=""
  case "${os}" in
    windows) WINDOWS_DOCKER=1 ;;
    "") wsay "docker.exe engine does not answer: Windows container images are not checked" ;;
    *) wsay "docker.exe engine runs ${os} containers, not Windows ones: its images are not checked" ;;
  esac
  return 0
}

# 0 when a real run has reached the floor; a dry run frees nothing, so it walks every step.
windows_floor_reached() {
  [ "${DRY}" = 0 ] || return 1
  drive_has_floor "${WINDOWS_DRIVE}" "${WINDOWS_MIN_FREE_GB}"
}

# windows_paths <array name>: the ;-joined Windows paths of those WSL paths; -File binds a list as one string.
windows_paths() {
  local -n _wp_roots="$1"
  local root path joined=""
  for root in "${_wp_roots[@]}"; do
    if path="$(wslpath -w "${root}" 2>/dev/null)" && [ -n "${path}" ]; then joined+="${joined:+;}${path}"
    else wsay "keeping ${root}: it has no Windows path" >&2; fi
  done
  printf '%s' "${joined}"
}

# Temp files and stale build trees through Clear-DiskSpace.ps1's unelevated selection; it deletes only with -Apply.
windows_clear_files() {
  local pwsh script roots scratch rc=0
  if ! pwsh="$(command -v pwsh.exe)"; then wsay "no pwsh.exe: temp files and Windows build trees are not checked"; return 0; fi
  if ! script="$(wslpath -w "${CLEAR_DISK_SPACE}" 2>/dev/null)"; then wsay "Clear-DiskSpace.ps1 has no Windows path: skipped"; return 0; fi
  roots="$(windows_paths WINDOWS_BUILD_ROOTS)"
  scratch="$(windows_paths WINDOWS_SCRATCH_ROOTS)"
  local args=(-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "${script}" -UserScopeOnly
              -BuildTreeOlderThanDays "${BUILD_TREE_AGE_DAYS}")
  [ -z "${roots}" ] || args+=(-BuildTreeRoot "${roots}")
  [ -z "${scratch}" ] || args+=(-ScratchRoot "${scratch}")
  [ "${#WINDOWS_BUILD_LEAVES[@]}" -eq 0 ] || args+=(-BuildTreeLeaf "$(IFS=';'; printf '%s' "${WINDOWS_BUILD_LEAVES[*]}")")
  [ "${AGENT}" = 0 ] || args+=(-AgentWork)
  [ "${DRY}" = 1 ] || args+=(-Apply)
  wsay "Clear-DiskSpace.ps1 $([ "${DRY}" = 1 ] && printf 'report' || printf 'apply'): user temp${roots:+, build trees in ${roots}}${scratch:+, agent scratch in ${scratch}}"
  win --log timeout 2h "${pwsh}" "${args[@]}" || rc=$?
  if [ "${rc}" != 0 ]; then wsay "Clear-DiskSpace.ps1 exited ${rc}; nothing more from it this run"; fi
  return 0
}

# One docker.exe prune, or its line under --dry-run.
windows_prune() {
  if [ "${DRY}" = 1 ]; then wsay "would run: docker.exe $*"; return 0; fi
  win --log docker.exe "$@" || wsay "docker.exe $* failed"
}

# Cache first, since neither a dangling image nor build cache is anything's tag; then images no container uses.
windows_prune_docker() {
  if grep -q -i -e '^"buildkitd\.exe"' <<< "${WINDOWS_TASKS}"; then
    wsay "Stevedore runs here: its images and cache are left to Invoke-StevedoreMaintenance.ps1"
    return 0
  fi
  if windows_floor_reached; then wsay "floor met; stopping before the Windows container cache"; return 0; fi
  windows_prune image prune -f
  windows_prune builder prune -f
  if windows_floor_reached; then wsay "floor met; stopping before unused Windows images"; return 0; fi
  # A stopped build container still uses its image, so Docker keeps it.
  windows_prune image prune -a -f
}

# The Windows drive left short fails the run too, so the unit shows it.
windows_rc() {
  if [ "${WINDOWS_SHORT}" = 1 ]; then printf 3; else printf '%s' "${1:-0}"; fi
}

reclaim_windows_space() {
  local before busy
  [ "${WINDOWS}" = 1 ] || return 0
  if [ ! -d "${WINDOWS_DRIVE}" ]; then say "no Windows drive at ${WINDOWS_DRIVE}: not a WSL host, skipped"; return 0; fi
  before="$(_disk_guard_free_gb "${WINDOWS_DRIVE}")"
  if [ "${AGENT}" = 0 ] && drive_has_floor "${WINDOWS_DRIVE}" "${WINDOWS_MIN_FREE_GB}"; then
    say "${WINDOWS_DRIVE}: ${before}G free, floor ${WINDOWS_MIN_FREE_GB}G: nothing to do"
    return 0
  fi
  windows_extend_path
  windows_open_log
  wsay "${WINDOWS_DRIVE}: ${before:-?}G free, floor ${WINDOWS_MIN_FREE_GB}G$([ "${ALWAYS}" = 1 ] && printf ' (--always)')$([ "${DRY}" = 1 ] && printf ' (--dry-run)')"
  windows_docker_ready
  WINDOWS_TASKS="$(win timeout 60 tasklist.exe /fo csv /nh 2>/dev/null)" || WINDOWS_TASKS=""
  busy="$(windows_build_running)"
  if [ -n "${busy}" ]; then
    wsay "SKIPPED the Windows step, nothing was touched: ${busy}"
    return 0
  fi
  windows_clear_files
  if [ "${WINDOWS_DOCKER}" = 1 ]; then windows_prune_docker; fi
  wsay "Windows done: ${before:-?}G -> $(_disk_guard_free_gb "${WINDOWS_DRIVE}")G free"
  if [ "${DRY}" = 0 ] && [ "${ALWAYS}" = 0 ] && ! windows_floor_reached; then
    WINDOWS_SHORT=1
    wsay "STILL BELOW the ${WINDOWS_MIN_FREE_GB}G floor on ${WINDOWS_DRIVE}; the rest is the owner's call (docs/windows-disk-usage.md)"
  fi
  return 0
}
