#!/usr/bin/env bash
# Host storage policies use the orchestrator's stage selection and logging functions.

# Owned here: the room a build needs on the Windows drive under WSL, 0 for no floor, and the watch over the disk file's piece list.
: "${CROSS_HOST_MIN_FREE_GB:=100}"
: "${CROSS_HOST_DISK_WATCH:=1}"

_chain_recover_disk_pressure() {
  local bc_dir="$1" threshold="$2" completed_stage="$3"
      if [ "${free_gb}" -lt "${threshold}" ]; then
        _disk_guard_release_stale_records "${bc_dir}" "${threshold}"
        _disk_guard_buildkit_fallback "${bc_dir}" "${threshold}"
        free_gb="$(_disk_guard_free_gb "${bc_dir}")"
      fi
      if [ -z "${free_gb}" ] || [ "${free_gb}" -lt "${threshold}" ]; then
        log "[disk-guard] still ${free_gb:-?}G free after pruning — skipping local cache exports for remaining stages (CROSS_NO_LOCAL_CACHE_EXPORT=1)"
        export CROSS_NO_LOCAL_CACHE_EXPORT=1
      else
        log "[disk-guard] after pruning: ${free_gb}G free"
      fi
}

_chain_preflight_trim_verdict() {
    if [ "${CROSS_PREFLIGHT_TRIM:-1}" != "0" ]; then
      _disk_guard_trim_cache_export "${bc_dir}" "${need_gb}" "" "" "${CROSS_TRIM_KEEP_SLUGS:-3}"
      trimmed="$(_disk_guard_free_gb "${bc_dir}")"
      [ -n "${trimmed}" ] && free_now="${trimmed}"
      bc_gb="$(du -sBG "${bc_dir}" 2>/dev/null | cut -f1 | tr -dc '0-9' || true)"
    fi
    if [ "${free_now}" -lt "${need_gb}" ]; then
      [ -n "${bc_gb}" ] && [ "${bc_gb}" -gt 40 ] && \
        log "  Reclaim ~${bc_gb}G: rm -rf ${bc_dir}/* (regenerable cross-run cache export)."
      log "  Also: buildctl prune ; nerdctl --namespace default system prune -f."
      err "Insufficient disk: ${free_now}G free, ~${need_gb}G recommended. Free space or set FORCE_LOW_DISK=1."
    else
      log "disk preflight OK after trim: ${free_now}G free (>= ~${need_gb}G for ${n_arch} arch from-stage ${FROM_STAGE})."
    fi
}

_chain_collect_archived_runs() {
  local line leaf
  while IFS= read -r line; do
    leaf="${line#* }"                                  # strip the mtime key
    [ -n "${leaf}" ] || continue
    [[ "${leaf}" =~ ^([0-9]{8}-[0-9]{6}(-[A-Za-z0-9]+)?|[0-9]{1,10})$ ]] || continue
    [ "${leaf}" = "${CROSS_RUN_ID:-}" ] && continue
    runs+=( "${leaf}" )
  done < <(find "${arch_dir}" -mindepth 1 -maxdepth 1 -type d ! -type l \
             -printf '%T@ %f\n' 2>/dev/null | sort -rn)
}

# <stage GB>: what the whole run needs; the runtime lane's transient cost counts, and _chain_runtime_lane_disk_gate enforces it.
_chain_preflight_total_gb() {
  if ! stage_enabled runtime; then printf '%s' "$1"; return 0; fi
  # A run starting at the runtime stage has no earlier stage to pay for.
  if [ "${FROM_STAGE}" = runtime ]; then printf '%s' "$(_chain_runtime_lane_need_gb)"; return 0; fi
  printf '%s' "$(( $1 + $(_chain_runtime_lane_need_gb) ))"
}

_chain_preflight_lane_warning() {
  local free="$1" need="$2" combined="$3"
  if ! stage_enabled runtime || [ "${free}" -ge "${combined}" ]; then return 0; fi
  warn "DISK PREFLIGHT: this run also enters the runtime lane, which needs ~$(_chain_runtime_lane_need_gb)G more on top of the ~${need}G of stage cost (~${combined}G total) — only ${free}G is free. The lane-entry gate refuses there instead of ENOSPC-ing hours in (CROSS_RUNTIME_LANE_GB)."
}

# 0 when the host's reclaim tool ran, so the caller measures again: docs/linux-host-setup.md#b7a-automatic-reclaim
_chain_preflight_reclaim() {
  local free="$1" want="$2" tool rc=0
  tool="${_CHAIN_RECLAIM_TOOL:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../host-config" 2>/dev/null && pwd)/reclaim-build-space.sh}"
  if [ "${CROSS_PREFLIGHT_RECLAIM:-1}" != 1 ] || [ "${FORCE_LOW_DISK:-0}" = 1 ] || [ ! -f "${tool}" ]; then return 1; fi
  if is_dry_run; then
    log "  [DRY RUN] would run reclaim-build-space.sh --min-free-gb=${want}; nothing removed."
    return 1
  fi
  log "DISK PREFLIGHT: ${free}G free < ~${want}G for this run — reclaiming build space first (CROSS_PREFLIGHT_RECLAIM=0 skips)."
  bash "${tool}" --min-free-gb="${want}" || rc=$?
  if [ "${rc}" -ne 0 ] && [ "${rc}" -ne 3 ]; then
    warn "reclaim-build-space.sh failed (rc=${rc}); the preflight judges the disk as it is"
  fi
  return 0
}

# <arches>: the stage cost before the runtime lane; a run that builds gpu or earlier pays more per arch.
_chain_preflight_stage_gb() {
  local per_arch need
  case "${FROM_STAGE}" in base|compiler|sdk|gpu) per_arch=60 ;; *) per_arch=40 ;; esac
  need=$(( $1 * per_arch )); [ "${need}" -ge 60 ] || need=60
  printf '%s' "${need}"
}

# Read-only: 0 when free disk covers the preflight's whole-run number, so a caller may start this run beside other work.
_chain_disk_check() {
  local n free need
  n="$(arch_list_to_words "${TARGET_ARCHES}" | wc -w)"; [ "${n}" -ge 1 ] || n=1
  need="$(_chain_preflight_total_gb "$(_chain_preflight_stage_gb "${n}")")"
  free="$(_disk_guard_free_gb "${BUILDKIT_CACHE_DIR:-${HOME:-/root}/.cache/kata-buildcache}")"
  _disk_guard_host_floor "${CROSS_HOST_MIN_FREE_GB}" "a build beside other work" || return 3
  log "disk-check: ${free:-?}G free, ~${need}G needed for ${TARGET_ARCHES} from-stage ${FROM_STAGE}"
  # Unknown free space counts as none: the caller then waits instead of guessing.
  [ "${free:-0}" -ge "${need}" ] || return 3
}

# Starts the watch over the disk file's piece list on Windows; it ends by itself once WSL idles. See docs/wsl-disk-repair.md
_chain_host_disk_watch() {
  local pwsh script drive="${CROSS_HOST_DRIVE:-/mnt/c}"
  [ "${CROSS_HOST_DISK_WATCH}" = "1" ] || return 0
  if is_dry_run || [ -z "$(_disk_guard_host_free_gb)" ]; then return 0; fi
  # A systemd unit's PATH has no Windows folders; the Store installs PowerShell per user.
  for pwsh in "$(command -v pwsh.exe || true)" "${drive}/Program Files/PowerShell/7/pwsh.exe" "${drive}"/Users/*/AppData/Local/Microsoft/WindowsApps/pwsh.exe; do
    if [ -n "${pwsh}" ] && { [ -e "${pwsh}" ] || [ -L "${pwsh}" ]; }; then break; fi
  done
  script="$(wslpath -w "${REPO_ROOT}/windows/scripts/host/Repair-WslDisk.ps1" 2>/dev/null || true)"
  if [ -z "${script}" ] || ! (cd "${drive}" && timeout 120 "${pwsh}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "${script}" -Watch -Detach) </dev/null; then
    warn "the watch over the WSL disk's piece list did not start; run Repair-WslDisk.ps1 -Watch on Windows beside this build"
  fi
  return 0
}

_chain_disk_preflight() {
  [ "${DISK_PREFLIGHT:-1}" = "1" ] || return 0
  if ! is_dry_run; then
    _disk_guard_host_floor "${CROSS_HOST_MIN_FREE_GB}" "this build" || err "the Windows drive is too full for a build (floor: CROSS_HOST_MIN_FREE_GB)"
  fi
  # The runtime stage also fills RUNTIME_CONTEXT_ROOT, so measure that filesystem too.
  local rt_root="${RUNTIME_CONTEXT_ROOT:-${XDG_CACHE_HOME:-${HOME:-/root}/.cache}/opencode/runtime-build-contexts}"
  local rt_free_gb
  rt_free_gb="$(_disk_guard_free_gb "${rt_root}")"
  local bc_dir="${BUILDKIT_CACHE_DIR:-${HOME:-/root}/.cache/kata-buildcache}"
  local free_gb n_arch need_gb bc_gb free_now trimmed
  # The cache dir's own filesystem: its parent is the wrong device when the cache is a mount.
  free_gb="$(_disk_guard_free_gb "${bc_dir}")"
  [ -n "${free_gb}" ] || free_gb="$(_disk_guard_free_gb /)"
  [ -n "${free_gb}" ] || return 0
  n_arch="$(arch_list_to_words "${TARGET_ARCHES}" | wc -w)"; [ "${n_arch}" -ge 1 ] || n_arch=1
  need_gb="$(_chain_preflight_stage_gb "${n_arch}")"
  # || true: du fails on a never-built host, and the size is only advisory.
  bc_gb="$(du -sBG "${bc_dir}" 2>/dev/null | cut -f1 | tr -dc '0-9' || true)"

  local combined
  combined="$(_chain_preflight_total_gb "${need_gb}")"
  if [ "${free_gb}" -lt "${combined}" ] && _chain_preflight_reclaim "${free_gb}" "${combined}"; then
    free_gb="$(_disk_guard_free_gb "${bc_dir}")"
    free_gb="${free_gb:-0}"
  fi
  _chain_preflight_lane_warning "${free_gb}" "${need_gb}" "${combined}"

  if [ "${free_gb}" -lt "${need_gb}" ]; then
    log "DISK PREFLIGHT: ${free_gb}G free < ~${need_gb}G recommended (${n_arch} arch(es), from-stage ${FROM_STAGE})."
    # Trim is the last resort, after FORCE_LOW_DISK and the dry-run guard (docs/build-cache-tiers.md).
    free_now="${free_gb}"
    if [ "${FORCE_LOW_DISK:-0}" = "1" ]; then
      log "  FORCE_LOW_DISK=1 — continuing on the warm cache, not trimming it (ENOSPC risk accepted)."
      return 0
    fi
    if is_dry_run; then
      log "  [DRY RUN] would trim regenerable cache exports in ${bc_dir}; nothing removed."
      return 0
    fi
    _chain_preflight_trim_verdict
  else
    log "disk preflight OK: ${free_gb}G free (>= ~${need_gb}G for ${n_arch} arch from-stage ${FROM_STAGE})."
  fi

  _chain_preflight_runtime_advisory
}

_chain_prune_archived_logs() {
  local keep="${CROSS_LOG_ARCHIVE_KEEP:-5}"
  case "${keep}" in
    ''|*[!0-9]*)
      warn "CROSS_LOG_ARCHIVE_KEEP='${keep}' is not a non-negative integer — archive retention skipped"
      return 0 ;;
  esac
  [ "${keep}" -gt 0 ] || return 0            # 0 = retention deliberately off
  local root="${LOG_DIR:-}"
  [ -n "${root}" ] || return 0               # `--log-dir ""` = opt out
  local arch_dir="${root}/archive"
  [ -d "${arch_dir}" ] && [ ! -L "${arch_dir}" ] || return 0

  # By mtime: timestamp and bare-PID run ids do not sort together lexically.
  local -a runs=()
  _chain_collect_archived_runs

  local total="${#runs[@]}"
  [ "${total}" -gt "${keep}" ] || return 0
  local i victim target removed=0
  for (( i = keep; i < total; i++ )); do              # index 0..keep-1 = kept
    victim="${runs[i]}"
    [ -n "${victim}" ] && [ -n "${arch_dir}" ] || continue
    target="${arch_dir}/${victim}"
    [ -d "${target}" ] && [ ! -L "${target}" ] || continue
    # The archiving mv above is recoverable; this rm is not, so preview it.
    if is_dry_run; then
      log "[DRY RUN] archive retention: would remove ${arch_dir}/${victim}"
      continue
    fi
    if rm -rf -- "${target}" 2>/dev/null; then
      removed=$(( removed + 1 ))
      log "archive retention: removed ${arch_dir}/${victim}"
    else
      warn "archive retention: could not remove ${arch_dir}/${victim}"
    fi
  done
  log "archive retention: ${removed} old run dir(s) removed, newest ${keep} kept (CROSS_LOG_ARCHIVE_KEEP=${keep})"
}


_chain_preflight_runtime_advisory() {
  # ~30G per arch of rootfs + OCI layout on the runtime-context filesystem.
  if [ -n "${rt_free_gb}" ] && [ "${rt_free_gb}" != "${free_gb}" ]; then
    local rt_need; rt_need=$(( n_arch * 30 ))
    if [ "${rt_free_gb}" -lt "${rt_need}" ]; then
      log "DISK PREFLIGHT (runtime contexts): ${rt_free_gb}G free on ${rt_root} < ~${rt_need}G for ${n_arch} arch(es) — the runtime stage may ENOSPC there."
    fi
  fi
}


_chain_cache_size_cap() {
  # Phase 2 — total-size cap: free-space pruning alone lets the dir grow across runs.
  local cap_gb="${CROSS_CACHE_MAX_GB:-250}"
  [ "${cap_gb}" -gt 0 ] 2>/dev/null || return 0
  local total_gb
  # || true: the dir is absent under NO_CACHE=1, a relocated cache dir, or a --only runtime resume.
  total_gb="$(du -s --block-size=1G "${bc_dir}" 2>/dev/null | cut -f1 || true)"
  [ -n "${total_gb}" ] && [ "${total_gb}" -gt "${cap_gb}" ] || return 0
  [ -n "${protected}" ] || protected="$(_disk_guard_protected_slugs "${completed_stage}")"
  log "[disk-guard] cache exports total ${total_gb}G > cap ${cap_gb}G — LRU-pruning ${bc_dir} down to the cap (protected: ${protected:-none})"
  _chain_evict_slugs "${bc_dir}" protected _chain_bc_total_gb _chain_num_above "${cap_gb}" total_gb
  [ -n "${total_gb}" ] || return 0
  log "[disk-guard] cache exports now ${total_gb}G (cap ${cap_gb}G)"
}

# <bc_dir> <target GB> <completed stage>: images, then cache exports, then the store; 1 when free space turns unreadable.
_chain_disk_reclaim_to() {
  local bc_dir="$1" threshold="$2" completed_stage="$3" protected free_gb
  protected="$(_disk_guard_protected_slugs "${completed_stage}")"
  log "[disk-guard]   protected: ${protected:-none}"
  _disk_guard_reclaim_begin
  # Images first: the arch loop has joined, and this lever costs no rebuild time (docs/build-cache-tiers.md#322-the-image-store-lever-disk3).
  _disk_guard_image_store_fallback "${bc_dir}" "${threshold}" "$(_disk_guard_stage_tags "${completed_stage}" 1)" 0
  free_gb="$(_disk_guard_free_gb "${bc_dir}")"
  [ -n "${free_gb}" ] || return 1
  if [ "${free_gb}" -lt "${threshold}" ]; then
    _chain_evict_slugs "${bc_dir}" protected _chain_bc_free_gb _chain_num_below "${threshold}" free_gb
    [ -n "${free_gb}" ] || return 1
  fi
  _chain_recover_disk_pressure "${bc_dir}" "${threshold}" "${completed_stage}"
}

# <stage>: the arch set a stage's measured peak is keyed on; one key for a stage built once for the host.
_chain_stage_need_key() {
  local a out=""
  cross_stage_is_per_arch "$1" || { printf 'host'; return 0; }
  for a in $(cross_stage_applicable_arches "$1" "${TARGET_ARCHES}"); do out+="${out:+,}${a}"; done
  printf '%s' "${out}"
}

_CHAIN_STAGE_T0=""
_CHAIN_STAGE_FREE0=""

# <stage> <previous stage>: reclaims up to the stage's measured peak plus the floor before it starts, else refuses it. docs/build-cache-tiers.md#323-the-pre-stage-gate-aims-at-the-measured-need
_chain_pre_stage_disk_gate() {
  local stage="$1" prev="${2:-}" need floor="${CROSS_DISK_GUARD_GB:-40}" free_gb
  local bc_dir="${BUILDKIT_CACHE_DIR:-${HOME:-/root}/.cache/kata-buildcache}"
  _CHAIN_STAGE_T0="$(date +%s)"
  _CHAIN_STAGE_FREE0=""
  if is_dry_run || [ "${stage}" = runtime ]; then return 0; fi
  _CHAIN_STAGE_FREE0="$(_disk_guard_free_gb "${bc_dir}")"
  [ "${DISK_PREFLIGHT:-1}" = "1" ] && [ -n "${_CHAIN_STAGE_FREE0}" ] || return 0
  need="$(_disk_guard_stage_need_gb "$(_disk_guard_stage_need_file)" "${stage}" "$(_chain_stage_need_key "${stage}")")"
  [ -n "${need}" ] || { log "[disk-guard] ${stage}: no measured peak yet; this run records one"; return 0; }
  case "${floor}" in ''|*[!0-9]*) floor=0 ;; esac
  need=$(( need + floor ))
  [ "${_CHAIN_STAGE_FREE0}" -lt "${need}" ] || return 0
  log "[disk-guard] ${_CHAIN_STAGE_FREE0}G free < ~${need}G that ${stage} needs (measured peak + ${floor}G floor) — reclaiming before it starts"
  _chain_disk_reclaim_to "${bc_dir}" "${need}" "${prev}" || return 0
  free_gb="$(_disk_guard_free_gb "${bc_dir}")"
  _CHAIN_STAGE_FREE0="${free_gb}"
  [ -n "${free_gb}" ] && [ "${free_gb}" -lt "${need}" ] || return 0
  if [ "${FORCE_LOW_DISK:-0}" = 1 ]; then
    warn "[disk-guard] ${stage}: ${free_gb}G free, ~${need}G needed — FORCE_LOW_DISK=1, starting it anyway"
    return 0
  fi
  warn "[disk-guard] ${stage} would run out of disk: ${free_gb}G free after reclaiming, ~${need}G needed. Reclaim between runs (reclaim-build-space.sh) or set FORCE_LOW_DISK=1."
  return 1
}

# <stage>: records how far free space fell while the stage ran, from the resource monitor's samples and the end state.
_chain_stage_disk_record() {
  [ -n "${_CHAIN_STAGE_FREE0}" ] || return 0
  local bc_dir="${BUILDKIT_CACHE_DIR:-${HOME:-/root}/.cache/kata-buildcache}" low end
  end="$(_disk_guard_free_gb "${bc_dir}")"
  low="$(_disk_guard_csv_min_free_gb "${LOG_DIR:-${REPO_ROOT}/logs}/resources-${CROSS_RUN_ID:-}.csv" "${_CHAIN_STAGE_T0}")"
  if [ -z "${low}" ] || { [ -n "${end}" ] && [ "${end}" -lt "${low}" ]; }; then low="${end}"; fi
  _disk_guard_stage_need_record "$(_disk_guard_stage_need_file)" "$1" "$(_chain_stage_need_key "$1")" "${_CHAIN_STAGE_FREE0}" "${low}"
}

# <stage> <previous stage>: the pre-stage disk gate, then the running mark; a refusal ends the chain.
_chain_stage_enter() {
  _chain_pre_stage_disk_gate "$1" "$2" \
    || { _chain_status_emit "$1" "failed"; err "stage $1 refused before it started: too little disk for its measured peak"; }
  _chain_status_emit "$1" "running"
}
