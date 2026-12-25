#!/usr/bin/env bash
# Removes stale build trees and finished work clones, frees space step by step until each floor is met; never while a build runs: docs/linux-host-setup.md#b7a-automatic-reclaim
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../scripts/01-core/disk-guard.sh
source "${HERE}/../scripts/01-core/disk-guard.sh"
# shellcheck source=../scripts/01-core/runtime-push.sh
source "${HERE}/../scripts/01-core/runtime-push.sh"
# shellcheck source=reclaim-work-clones.sh
source "${HERE}/reclaim-work-clones.sh"
# shellcheck source=reclaim-leftovers.sh
source "${HERE}/reclaim-leftovers.sh"
# shellcheck source=reclaim-windows-space.sh
source "${HERE}/reclaim-windows-space.sh"
# shellcheck source=reclaim-rust-trees.sh
source "${HERE}/reclaim-rust-trees.sh"

MIN_FREE_GB=300
ALWAYS=0
DRY=0
RUST_TREES_ONLY=0
EXPORT_AGE_DAYS=14
BUILD_TREE_AGE_DAYS=3
BUILD_VOLUMES=()
HANDOFF_AGE_MIN=360
CACHE_DIR="${BUILDKIT_CACHE_DIR:-${HOME}/.cache/kata-buildcache}"
CONTEXT_ROOTS=(
  "${CROSS_CONTEXT_ROOT:-${XDG_CACHE_HOME:-${HOME}/.cache}/opencode/cross-stage-contexts}"
  "${RUNTIME_CONTEXT_ROOT:-${XDG_CACHE_HOME:-${HOME}/.cache}/opencode/runtime-build-contexts}"
)
STEPS=(reclaim_handoffs reclaim_dangling reclaim_volumes reclaim_layers reclaim_published reclaim_exports)
# Run first, at any free space and beside unrelated containers: a finished build tree is waste either way.
AGE_STEPS=(reclaim_stale_build_trees)

usage() {
  printf 'usage: reclaim-build-space.sh [--min-free-gb=N] [--always] [--dry-run] [--export-age-days=N] [--build-tree-age-days=N] [--build-volume=NAME]...\n' >&2
  printf '         [--work-clones] [--clone-root=DIR]... [--clone-age-days=N] [--clone-fetch-timeout=SECONDS]\n' >&2
  printf '         [--leftovers] [--leftover-age-hours=N] [--acceptance-root=DIR]...\n' >&2
  printf '         [--windows] [--windows-min-free-gb=N] [--windows-drive=DIR] [--windows-build-root=DIR]... [--windows-build-leaf=PATTERN]... [--windows-scratch-root=DIR]... [--windows-log-dir=DIR]\n' >&2
  printf '         [--rust-trees-only] [--rust-tree-age-hours=N]\n' >&2
  exit 2
}

say() { printf '[reclaim] %s\n' "$*"; }

parse_args() {
  local arg
  for arg in "$@"; do
    case "${arg}" in
      --min-free-gb=*) MIN_FREE_GB="${arg#*=}" ;;
      --export-age-days=*) EXPORT_AGE_DAYS="${arg#*=}" ;;
      --build-tree-age-days=*) BUILD_TREE_AGE_DAYS="${arg#*=}" ;;
      --build-volume=?*) BUILD_VOLUMES+=("${arg#*=}") ;;
      --always) ALWAYS=1 ;;
      --dry-run) DRY=1 ;;
      --rust-trees-only) RUST_TREES_ONLY=1 ;;
      *) clone_parse_arg "${arg}" || leftover_parse_arg "${arg}" || windows_parse_arg "${arg}" || rust_tree_parse_arg "${arg}" || usage ;;
    esac
  done
  args_valid || usage
}

args_valid() {
  local value
  for value in "${MIN_FREE_GB}" "${EXPORT_AGE_DAYS}" "${BUILD_TREE_AGE_DAYS}"; do
    _disk_guard_positive_integer "${value}" || return 1
  done
  clone_args_valid || return 1
  leftover_args_valid || return 1
  rust_tree_args_valid || return 1
  windows_args_valid
}

# Runs the command, or only prints it under --dry-run.
act() {
  if [ "${DRY}" = 1 ]; then
    say "would run: $*"
    return 0
  fi
  "$@"
}

free_gb() { _disk_guard_free_gb "${CACHE_DIR}"; }

# 0 when <path>'s drive has <floor> GB free; unknown free space counts as short, so a broken df never hides a full disk.
drive_has_floor() {
  local free
  [ "${ALWAYS}" = 0 ] || return 1
  free="$(_disk_guard_free_gb "$1")"
  if [ -n "${free}" ] && [ "${free}" -ge "$2" ]; then return 0; fi
  return 1
}

floor_met() { drive_has_floor "${CACHE_DIR}" "${MIN_FREE_GB}"; }

# Named volumes that hold one build tree per top-level entry: the *-build ones, or exactly those given.
build_volumes() {
  if [ "${#BUILD_VOLUMES[@]}" -gt 0 ]; then
    printf '%s\n' "${BUILD_VOLUMES[@]}"
    return 0
  fi
  nerdctl volume ls -q 2>/dev/null | grep -e '-build$' || true
}

# "name|source" per mount of every running container; a failed answer fails, so the caller keeps every tree.
running_mounts() {
  local ids
  ids="$(nerdctl ps -q 2>/dev/null)" || return 1
  [ -n "${ids}" ] || return 0
  # shellcheck disable=SC2086 # one container id per word
  nerdctl inspect --format '{{range .Mounts}}{{.Name}}|{{.Source}}{{"\n"}}{{end}}' ${ids} 2>/dev/null
}

# Sets MOUNTS for the age steps, which run beside containers; mounts that cannot be read keep <what>.
load_mounts() {
  if MOUNTS="$(running_mounts)"; then return 0; fi
  say "keeping $1: the running containers' mounts cannot be read"
  return 1
}

# 0 when a running container mounts the volume by name or its directory, or a path inside it.
volume_in_use() {
  local volume="$1" dir="$2" mounts="$3" name source
  # Not a tab: IFS whitespace would fold a bind mount's empty name into its source.
  while IFS='|' read -r name source; do
    if [ "${name}" = "${volume}" ]; then return 0; fi
    case "${source}" in "${dir}"|"${dir}"/*) return 0 ;; esac
  done <<< "${mounts}"
  return 1
}

# remove_dir <what> <dir> <shown as> <why>: logs and deletes it; 1 when part of it stays, so the caller keeps what depends on it.
remove_dir() {
  local size
  size="$(du -sh -- "$2" 2>/dev/null | cut -f1)"
  if [ "${DRY}" = 1 ]; then
    say "would remove $1 (${size:-?}, $4): $3"
    return 0
  fi
  say "removing $1 (${size:-?}, $4): $3"
  rm -rf -- "$2" 2>/dev/null || true
  if [ -e "$2" ]; then say "could not remove all of $2; keeping the rest"; return 1; fi
}

reclaim_stale_build_trees() { remove_build_trees "stale build tree" "${BUILD_TREE_AGE_DAYS} days"; }

# remove_build_trees <what> <age> [filter]: removes each top-level entry of a build volume that passes the filter when nothing anywhere under it was written for <age>.
remove_build_trees() {
  local what="$1" age="$2" filter="${3:-true}" volume dir tree newest
  # This step's own guard: it also runs while containers do, so each volume is checked against their mounts.
  load_mounts "every build tree" || return 0
  while IFS= read -r volume; do
    [ -n "${volume}" ] || continue
    dir="$(nerdctl volume inspect --format '{{.Mountpoint}}' "${volume}" 2>/dev/null)" || dir=""
    if [ -z "${dir}" ] || [ ! -d "${dir}" ]; then
      say "keeping volume ${volume}: no directory found for it"
      continue
    fi
    if volume_in_use "${volume}" "${dir}" "${MOUNTS}"; then
      say "keeping volume ${volume}: a running container mounts it"
      continue
    fi
    while IFS= read -r tree; do
      "${filter}" "${tree}" || continue
      # An unreadable corner may hide a fresh file, so a failed search keeps the tree.
      newest="$(find "${tree}" -newermt "${age} ago" -print -quit 2>/dev/null)" || newest="unreadable"
      [ -z "${newest}" ] || continue
      remove_dir "${what}" "${tree}" "${volume}:${tree#"${dir}"/}" "unwritten for ${age/ /+ }" || true
    done < <(find "${dir}" -mindepth 1 -maxdepth 1 2>/dev/null | sort)
  done < <(build_volumes)
}

reclaim_handoffs() {
  local root dir
  for root in "${CONTEXT_ROOTS[@]}"; do
    [ -d "${root}" ] || continue
    while IFS= read -r dir; do
      say "handoff left by an earlier run: ${dir}"
      act rm -rf -- "${dir}"
    done < <(find "${root}" -mindepth 1 -maxdepth 1 -type d -mmin +"${HANDOFF_AGE_MIN}" 2>/dev/null)
  done
}

reclaim_dangling() {
  if [ "${DRY}" = 1 ]; then
    say "would remove untagged images: $(nerdctl images -q --filter dangling=true 2>/dev/null | sort -u | tr '\n' ' ')"
    return 0
  fi
  nerdctl image prune -f
}

# A compose volume holds a stack's data (models, chats); a compile-cache volume is the same promise as the cachemounts.
volume_is_kept() {
  case "$1" in *sccache*|*ccache*|*cargo*|*uv-cache*|*-uv) return 0 ;; esac
  # The local Forgejo mirror's repositories (forgejo-local-mirror.sh); its volume carries no compose label.
  case "$1" in forgejo-bb-data) return 0 ;; esac
  # A build volume loses only its stale trees, in stale_build_trees; whole, it holds the warm incremental builds.
  case "$1" in *-build) return 0 ;; esac
  local labels
  labels="$(nerdctl volume inspect --format '{{json .Labels}}' "$1" 2>/dev/null)" || labels=""
  case "${labels}" in *com.docker.compose.project*) return 0 ;; esac
  return 1
}

reclaim_volumes() {
  local volume unused
  # Newer nerdctl refuses this filter; without a list the step must not look like one that found nothing.
  if ! unused="$(nerdctl volume ls -q --filter dangling=true 2>&1)"; then
    say "SKIPPED the volumes, nerdctl does not list the unused ones: ${unused##*$'\n'}"
    return 0
  fi
  while IFS= read -r volume; do
    [ -n "${volume}" ] || continue
    if volume_is_kept "${volume}"; then
      say "keeping volume ${volume}: compose or Forgejo data, a compile cache or a build volume"
      continue
    fi
    act nerdctl volume rm "${volume}" || say "could not remove volume ${volume}; keeping it"
  done <<< "${unused}"
}

reclaim_layers() {
  if [ "${DRY}" = 1 ]; then
    DRY_RUN=1 bash "${HERE}/prune-safe.sh"
    return 0
  fi
  PRUNE_KEEP_GB=120 PRUNE_DUP_CACHEMOUNTS=0 bash "${HERE}/prune-safe.sh"
}

# 0 when ghcr.io serves <repo>@<digest>, so the bytes can be pulled back; any failure keeps the image.
registry_has() {
  if [ -n "$(_runtime_registry_head "$1" "$2")" ]; then return 0; fi
  return 1
}

reclaim_published() {
  local ref digest repo
  while IFS=$'\t' read -r ref digest; do
    repo="${ref#ghcr.io/}"
    repo="${repo%:*}"
    if ! registry_has "${repo}" "${digest}"; then
      say "keeping ${ref}: ghcr.io does not serve ${digest}"
      continue
    fi
    say "published, can be pulled again: ${ref}@${digest}"
    act nerdctl rmi "${ref}" || say "could not remove ${ref}; keeping it"
  done < <(nerdctl images --format '{{.Repository}}:{{.Tag}}{{"\t"}}{{.Digest}}' 2>/dev/null \
             | awk -F'\t' '$1 ~ /^ghcr\.io\// && $1 !~ /:<none>$/ && $2 ~ /^sha256:/' | sort -u)
}

reclaim_exports() {
  local dir
  [ -d "${CACHE_DIR}" ] || return 0
  for dir in "${CACHE_DIR}"/*/; do
    [ -d "${dir}" ] || continue
    if [ -n "$(find "${dir}" -newermt "${EXPORT_AGE_DAYS} days ago" -print -quit 2>/dev/null)" ]; then continue; fi
    say "cache export unwritten for ${EXPORT_AGE_DAYS}+ days: ${dir%/}"
    act rm -rf -- "${dir%/}"
  done
}

# 0 when only containers keep the run busy; a build process or a failed process check stops every step.
only_containers_busy() {
  local line
  while IFS= read -r line; do
    case "${line}" in
      "container "*|"containers: "*) ;;
      *) return 1 ;;
    esac
  done <<< "$1"
  return 0
}

run_age_steps() {
  local step
  [ "${WORK_CLONES}" = 0 ] || AGE_STEPS+=(reclaim_work_clones)
  mapfile -t -O "${#AGE_STEPS[@]}" AGE_STEPS < <(leftover_steps)
  for step in "${AGE_STEPS[@]}"; do
    say "step ${step#reclaim_} (age-based: runs at any free space)"
    "${step}"
  done
}

main() {
  local busy before after step
  parse_args "$@"
  exec 9> "${XDG_RUNTIME_DIR:-/tmp}/kataglyphis-reclaim.lock"
  if ! flock -n 9; then say "SKIPPED: another reclaim is running"; return 0; fi
  busy="$(_disk_guard_busy_builds)"
  if [ -n "${busy}" ] && ! only_containers_busy "${busy}"; then
    say "SKIPPED: a build or container is running, nothing was touched:"
    printf '%s\n' "${busy}" | sed 's/^/  /'
    return 0
  fi
  before="$(free_gb)"
  say "${before:-?}G free, floor ${MIN_FREE_GB}G$([ "${ALWAYS}" = 1 ] && printf ' (--always)')$([ "${DRY}" = 1 ] && printf ' (--dry-run)')"
  if [ "${RUST_TREES_ONLY}" = 1 ]; then reclaim_rust_trees; return 0; fi
  run_age_steps
  if [ "${WINDOWS}" = 1 ]; then
    reclaim_rust_trees
    # Its own drive, floor and build check: a Linux container does not touch Windows' stores.
    say "step windows_space (its own floor: ${WINDOWS_MIN_FREE_GB}G on ${WINDOWS_DRIVE})"
    reclaim_windows_space
  fi
  if [ -n "${busy}" ]; then
    say "SKIPPED the floor-driven steps: a container is running:"
    printf '%s\n' "${busy}" | sed 's/^/  /'
    return "$(windows_rc 0)"
  fi
  for step in "${STEPS[@]}"; do
    if floor_met; then say "floor met; stopping before ${step#reclaim_}"; break; fi
    say "step ${step#reclaim_}"
    "${step}"
  done
  after="$(free_gb)"
  say "done: ${before:-?}G -> ${after:-?}G free"
  if [ "${ALWAYS}" = 0 ] && [ "${DRY}" = 0 ] && ! floor_met; then
    say "STILL BELOW the ${MIN_FREE_GB}G floor after every step; the rest is the owner's call (bash linux/host-config/disk-hogs.sh)"
    return 3
  fi
  return "$(windows_rc 0)"
}

main "$@"
