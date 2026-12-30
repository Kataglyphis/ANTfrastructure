#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: the disks a run watches, their floors and the result it ends with: docs/automatic-reclaim.md#the-disks-it-watches

MIN_FREE_GB=auto
IMAGE_STORE="${HOME}/.local/share/containerd"
IMAGE_STORE_MIN_FREE_GB=auto
SHORT_DISKS=""
WENT=0
KEPT=0
declare -A FREE_BEFORE=()

# 0 when it took the argument; the caller checks the values afterwards.
disk_parse_arg() {
  case "$1" in
    --min-free-gb=*) MIN_FREE_GB="${1#*=}" ;;
    --image-store=?*) IMAGE_STORE="${1#*=}" ;;
    --image-store-min-free-gb=*) IMAGE_STORE_MIN_FREE_GB="${1#*=}" ;;
    *) return 1 ;;
  esac
}

disk_args_valid() {
  _disk_guard_positive_integer "${MIN_FREE_GB}" || return 1
  _disk_guard_positive_integer "${IMAGE_STORE_MIN_FREE_GB}"
}

# disk_field <size|source> <path>: df's answer for the disk that holds the path, or its nearest parent that exists.
disk_field() {
  local path="$2"
  while [ ! -e "${path}" ] && [ "${path}" != / ]; do path="$(dirname -- "${path}")"; done
  df -BG --output="$1" "${path}" 2>/dev/null | tail -n 1 || true
}

# disk_share <path> <percent> <most>: that share of the disk in GB, never more than <most>; <most> when df does not know the size.
disk_share() {
  local size share
  size="$(disk_field size "$1" | tr -dc '0-9')"
  share=$(( ${size:-0} * $2 / 100 ))
  if [ -z "${size}" ] || [ "${share}" -gt "$3" ]; then share="$3"; fi
  if [ "${share}" -lt 1 ]; then share=1; fi
  printf '%s' "${share}"
}

# The floors nobody gave: a disk smaller than the usual floor could never reach it, and every run would empty it.
set_default_floors() {
  if [ "${MIN_FREE_GB}" = auto ]; then MIN_FREE_GB="$(disk_share "${CACHE_DIR}" 30 300)"; fi
  if [ "${IMAGE_STORE_MIN_FREE_GB}" = auto ]; then IMAGE_STORE_MIN_FREE_GB="$(disk_share "${IMAGE_STORE}" 20 300)"; fi
}

# 0 when the images lie on a disk of their own (docs/wsl-image-disk.md): then removing them does nothing for the main disk.
image_store_apart() {
  local store main
  [ -d "${IMAGE_STORE}" ] || return 1
  store="$(disk_field source "${IMAGE_STORE}")"
  main="$(disk_field source "${CACHE_DIR}")"
  if [ -n "${store}" ] && [ -n "${main}" ] && [ "${store}" != "${main}" ]; then return 0; fi
  return 1
}

# 0 when <path>'s drive has <floor> GB free; unknown free space counts as short, so a broken df never hides a full disk.
drive_has_floor() {
  local free
  [ "${ALWAYS}" = 0 ] || return 1
  free="$(_disk_guard_free_gb "$1")"
  if [ -n "${free}" ] && [ "${free}" -ge "$2" ]; then return 0; fi
  return 1
}

floor_met() { drive_has_floor "${CACHE_DIR}" "${MIN_FREE_GB}"; }

image_floor_met() { drive_has_floor "${IMAGE_STORE}" "${IMAGE_STORE_MIN_FREE_GB}"; }

all_floors_met() {
  floor_met || return 1
  if image_store_apart; then image_floor_met || return 1; fi
  return 0
}

# 0 when the disk that <step> frees has its floor: the image steps free the store's disk, every other step the main one.
step_floor_met() {
  case "$1" in reclaim_dangling|reclaim_published) if image_store_apart; then image_floor_met; return; fi ;; esac
  floor_met
}

# "label|path|floor" per disk this run answers for.
watched_disks() {
  printf 'main disk|%s|%s\n' "${CACHE_DIR}" "${MIN_FREE_GB}"
  if image_store_apart; then printf 'image store|%s|%s\n' "${IMAGE_STORE}" "${IMAGE_STORE_MIN_FREE_GB}"; fi
  if [ "${WINDOWS}" = 1 ] && [ -d "${WINDOWS_DRIVE}" ]; then printf 'Windows drive|%s|%s\n' "${WINDOWS_DRIVE}" "${WINDOWS_MIN_FREE_GB}"; fi
}

remember_free_space() {
  local label path
  while IFS='|' read -r label path _; do FREE_BEFORE["${label}"]="$(_disk_guard_free_gb "${path}")"; done < <(watched_disks)
}

# Ends each run with the free room of every disk before and after, then the outcome in one line; sets SHORT_DISKS.
print_result() {
  local label path floor free went=removed
  if [ "${DRY}" = 1 ]; then went="would remove"; fi
  while IFS='|' read -r label path floor; do
    free="$(_disk_guard_free_gb "${path}")"
    say "${label} (${path}): ${FREE_BEFORE["${label}"]:-?}G -> ${free:-?}G free, floor ${floor}G"
    if [ -z "${free}" ] || [ "${free}" -lt "${floor}" ]; then SHORT_DISKS+="${SHORT_DISKS:+, }${label}"; fi
  done < <(watched_disks)
  say "RESULT: $1; ${went} ${WENT}, kept ${KEPT}${SHORT_DISKS:+; below its floor: ${SHORT_DISKS}}"
}
