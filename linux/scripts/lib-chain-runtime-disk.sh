#!/usr/bin/env bash
# The runtime lane's entry gate: the disk it needs and the wrapper builds that fit. docs/build-cache-tiers.md#the-lane-entry-gate-sums-the-arches
[ -n "${_LIB_CHAIN_RUNTIME_DISK_LOADED:-}" ] && return 0
_LIB_CHAIN_RUNTIME_DISK_LOADED=1
_CHAIN_RUNTIME_BUILD_JOBS=1

# <arch>: GB one arch adds to the runtime lane once its android parent is local. docs/build-cache-tiers.md#the-lane-entry-gate-sums-the-arches
_chain_runtime_arch_gb() {
  local gb="${CROSS_RUNTIME_LANE_GB:-}"
  case "${gb}" in
    ''|*[!0-9]*) case "$1" in amd64) gb=165 ;; *) gb=105 ;; esac ;;
  esac
  printf '%s' "${gb}"
}

# GB the image acceptance fills while every wrapper is still local: OxidANT's build tree alone is 49; 0 for a run that publishes no index.
_chain_runtime_acceptance_gb() {
  local knob
  for knob in CROSS_NO_PUSH CROSS_RUNTIME_DEFER_PUBLISH CROSS_RUNTIME_SKIP_MANIFEST; do
    if [ "${!knob:-0}" = "1" ]; then printf '0'; return 0; fi
  done
  printf '50'
}

# Free-GB the runtime lane needs: every wrapper stays local until the gates after the arch loop, so arches add up.
_chain_runtime_lane_need_gb() {
  local arch per tag need=0 credit="${CROSS_RUNTIME_WRAPPER_GB:-50}"
  case "${credit}" in ''|*[!0-9]*) credit=50 ;; esac
  for arch in $(arch_list_to_words "${TARGET_ARCHES}"); do
    per="$(_chain_runtime_arch_gb "${arch}")"
    [ "${per}" -gt 0 ] || { printf '0'; return 0; }
    # A wrapper left by an earlier run is replaced by this one's, which releases its unique layers; a dry run asks no engine.
    tag="$(RUNTIME_IMAGE_PREFIX="${FINAL_IMAGE}" runtime_wrapper_tag "${arch}" 2>/dev/null || true)"
    if [ -n "${tag}" ] && ! is_dry_run && image_exists "${NERDCTL_BIN:-nerdctl}" "${tag}"; then
      per=$(( per > credit ? per - credit : 0 ))
    fi
    need=$(( need + per ))
  done
  need=$(( need + $(_chain_runtime_acceptance_gb) ))
  # The in-stage watch trims below CROSS_DISK_GUARD_GB, so the lane must end above it.
  case "${CROSS_DISK_GUARD_GB:-40}" in ''|*[!0-9]*) ;; *) need=$(( need + ${CROSS_DISK_GUARD_GB:-40} )) ;; esac
  printf '%s' "${need}"
}

# RUNTIME_BUILD_JOBS: wrapper builds at once, default 1 (in turn), at most one per arch.
_chain_runtime_build_jobs_cap() {
  local cap="${RUNTIME_BUILD_JOBS:-1}" n
  case "${cap}" in ''|*[!0-9]*|0) err "RUNTIME_BUILD_JOBS=${cap}: expected a positive integer"; return 2 ;; esac
  [ "${cap}" -gt 1 ] || { printf '1'; return 0; }
  n="$(arch_list_to_words "${TARGET_ARCHES}" | wc -w)"
  [ "${n}" -ge 1 ] || n=1
  [ "${cap}" -le "${n}" ] || cap="${n}"
  printf '%s' "${cap}"
}

# <free GB> <need GB> <cap>: builds that fit; each past the first adds a CROSS_DISK_GUARD_GB floor, since k builds drain it k times as fast between watch samples.
_chain_runtime_build_jobs_fit() {
  local free="$1" need="$2" cap="$3" floor="${CROSS_DISK_GUARD_GB:-40}" jobs=0
  case "${floor}" in ''|*[!0-9]*) floor=0 ;; esac
  while [ "${jobs}" -lt "${cap}" ] && [ "${free}" -ge $(( need + jobs * floor )) ]; do jobs=$(( jobs + 1 )); done
  printf '%s' "${jobs}"
}

# Refuse a runtime lane that cannot fit before hours are spent, and size its concurrent builds to the space; FORCE_LOW_DISK and --dry-run precede the trim.
_chain_runtime_lane_disk_gate() {
  local cap
  cap="$(_chain_runtime_build_jobs_cap)" || return 2
  # Without a measurement the cap stands: the gate is off or the free space unknown.
  _CHAIN_RUNTIME_BUILD_JOBS="${cap}"
  [ "${DISK_PREFLIGHT:-1}" = "1" ] || return 0
  _disk_guard_positive_integer "${CROSS_RUNTIME_LANE_GB:-1}" || return 0
  local bc_dir="${BUILDKIT_CACHE_DIR:-${HOME:-/root}/.cache/kata-buildcache}"
  local need free_gb host_gb protected
  need="$(_chain_runtime_lane_need_gb)"
  host_gb="$(_disk_guard_host_free_gb)"
  if [ "${host_gb:-${need}}" -lt "${need}" ]; then
    warn "[disk-guard] the Windows drive below WSL has ${host_gb}G free and this lane needs ~${need}G; only what the disk file already holds unused comes on top"
  fi
  free_gb="$(_disk_guard_free_gb "${bc_dir}")"
  [ -n "${free_gb}" ] || return 0
  if [ "${free_gb}" -ge "${need}" ]; then
    _CHAIN_RUNTIME_BUILD_JOBS="$(_chain_runtime_build_jobs_fit "${free_gb}" "${need}" "${cap}")"
    log "[disk-guard] runtime lane: ${free_gb}G free (>= ~${need}G needed), ${_CHAIN_RUNTIME_BUILD_JOBS} of ${cap} wrapper build(s) at once"
    return 0
  fi
  if [ "${FORCE_LOW_DISK:-0}" = "1" ]; then
    _CHAIN_RUNTIME_BUILD_JOBS=1
    warn "[disk-guard] runtime lane: ${free_gb}G free, ~${need}G needed — FORCE_LOW_DISK=1, continuing on the warm cache without trimming it, one wrapper build at a time."
    return 0
  fi
  if is_dry_run; then
    log "[disk-guard] [DRY RUN] runtime lane would reclaim in ${bc_dir}; nothing removed."
    return 0
  fi
  log "[disk-guard] runtime lane needs ~${need}G free but only ${free_gb}G is left — reclaiming before the wrapper builds start."
  protected="$(_disk_guard_protected_slugs '')"
  _disk_guard_reclaim_begin
  # Images first: before any wrapper build nothing is in flight, and this lever costs no rebuild time (docs/build-cache-tiers.md#322-the-image-store-lever-disk3).
  _disk_guard_image_store_fallback "${bc_dir}" "${need}" "$(_disk_guard_stage_tags '' 1)" 0
  _disk_guard_trim_cache_export "${bc_dir}" "${need}" "${protected}" "" "${CROSS_TRIM_KEEP_SLUGS:-3}"
  _disk_guard_release_stale_records "${bc_dir}" "${need}"
  _disk_guard_buildkit_fallback "${bc_dir}" "${need}"
  _disk_guard_reclaim_record "runtime-lane-entry" "${free_gb}" "${bc_dir}"
  free_gb="$(_disk_guard_free_gb "${bc_dir}")"
  [ -n "${free_gb}" ] || return 0
  if [ "${free_gb}" -ge "${need}" ]; then
    _CHAIN_RUNTIME_BUILD_JOBS="$(_chain_runtime_build_jobs_fit "${free_gb}" "${need}" "${cap}")"
    log "[disk-guard] runtime lane: ${free_gb}G free after the reclaim, ${_CHAIN_RUNTIME_BUILD_JOBS} of ${cap} wrapper build(s) at once"
    return 0
  fi
  err "runtime lane refused: ${free_gb}G free, ~${need}G needed (per arch: CROSS_RUNTIME_LANE_GB, default 165G amd64 / 105G others, less CROSS_RUNTIME_WRAPPER_GB for a wrapper already local, plus the CROSS_DISK_GUARD_GB floor). The 2026-09-01 run entered this lane with 88G and died 28 minutes later with 'no image was built'. Free space, then re-run with --from-stage runtime; or set FORCE_LOW_DISK=1 / CROSS_RUNTIME_LANE_GB=0 to accept the risk."
}
