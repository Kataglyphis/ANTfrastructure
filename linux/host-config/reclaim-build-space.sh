#!/usr/bin/env bash
# Frees build space step by step until the floor is met; never while a build runs: docs/linux-host-setup.md#b7a-automatic-reclaim
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../scripts/01-core/disk-guard.sh
source "${HERE}/../scripts/01-core/disk-guard.sh"
# shellcheck source=../scripts/01-core/runtime-push.sh
source "${HERE}/../scripts/01-core/runtime-push.sh"

MIN_FREE_GB=300
ALWAYS=0
DRY=0
EXPORT_AGE_DAYS=14
HANDOFF_AGE_MIN=360
CACHE_DIR="${BUILDKIT_CACHE_DIR:-${HOME}/.cache/kata-buildcache}"
CONTEXT_ROOTS=(
  "${CROSS_CONTEXT_ROOT:-${XDG_CACHE_HOME:-${HOME}/.cache}/opencode/cross-stage-contexts}"
  "${RUNTIME_CONTEXT_ROOT:-${XDG_CACHE_HOME:-${HOME}/.cache}/opencode/runtime-build-contexts}"
)
STEPS=(reclaim_handoffs reclaim_dangling reclaim_volumes reclaim_layers reclaim_published reclaim_exports)

usage() {
  printf 'usage: reclaim-build-space.sh [--min-free-gb=N] [--always] [--dry-run] [--export-age-days=N]\n' >&2
  exit 2
}

say() { printf '[reclaim] %s\n' "$*"; }

parse_args() {
  local arg
  for arg in "$@"; do
    case "${arg}" in
      --min-free-gb=*) MIN_FREE_GB="${arg#*=}" ;;
      --export-age-days=*) EXPORT_AGE_DAYS="${arg#*=}" ;;
      --always) ALWAYS=1 ;;
      --dry-run) DRY=1 ;;
      *) usage ;;
    esac
  done
  _disk_guard_positive_integer "${MIN_FREE_GB}" || usage
  _disk_guard_positive_integer "${EXPORT_AGE_DAYS}" || usage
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

# Unknown free space counts as short, so a broken df never hides a full disk.
floor_met() {
  local free
  [ "${ALWAYS}" = 0 ] || return 1
  free="$(free_gb)"
  if [ -n "${free}" ] && [ "${free}" -ge "${MIN_FREE_GB}" ]; then return 0; fi
  return 1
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
  local labels
  labels="$(nerdctl volume inspect --format '{{json .Labels}}' "$1" 2>/dev/null)" || labels=""
  case "${labels}" in *com.docker.compose.project*) return 0 ;; esac
  return 1
}

reclaim_volumes() {
  local volume
  while IFS= read -r volume; do
    [ -n "${volume}" ] || continue
    if volume_is_kept "${volume}"; then
      say "keeping volume ${volume}: compose data or a compile cache"
      continue
    fi
    act nerdctl volume rm "${volume}" || say "could not remove volume ${volume}; keeping it"
  done < <(nerdctl volume ls -q --filter dangling=true 2>/dev/null)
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

main() {
  local busy before after step
  parse_args "$@"
  exec 9> "${XDG_RUNTIME_DIR:-/tmp}/kataglyphis-reclaim.lock"
  if ! flock -n 9; then say "SKIPPED: another reclaim is running"; return 0; fi
  busy="$(_disk_guard_busy_builds)"
  if [ -n "${busy}" ]; then
    say "SKIPPED: a build or container is running, nothing was touched:"
    printf '%s\n' "${busy}" | sed 's/^/  /'
    return 0
  fi
  before="$(free_gb)"
  say "${before:-?}G free, floor ${MIN_FREE_GB}G$([ "${ALWAYS}" = 1 ] && printf ' (--always)')$([ "${DRY}" = 1 ] && printf ' (--dry-run)')"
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
  return 0
}

main "$@"
