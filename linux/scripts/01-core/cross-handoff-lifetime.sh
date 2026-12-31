#!/usr/bin/env bash
# How long a handoff layout lives, and whether the next one fits. docs/linux-cross-builds.md#the-handoff-layouts-lifetime
[ -n "${_CROSS_HANDOFF_LIFETIME_SH_LOADED:-}" ] && return 0
_CROSS_HANDOFF_LIFETIME_SH_LOADED=1

# <stage> [arch]: a layout's name under the workdir; a shared stage carries no arch.
cross_handoff_name() {
  local stage="$1" arch="${2:-}"
  cross_stage_is_per_arch "${stage}" || arch=""
  printf '%s' "${stage}${arch:+-${arch}}"
}

# <stage> [arch]: each stage of this run that reads that layout, one per line; 1 when the run's stage range is unknown.
cross_handoff_consumers() {
  local parent="$1" parent_arch="${2:-}" child arch
  declare -F stage_enabled >/dev/null 2>&1 || return 1
  cross_stage_is_per_arch "${parent}" || parent_arch=""
  for child in "${CROSS_STAGE_ORDER[@]}"; do
    stage_enabled "${child}" || continue
    for arch in $(cross_stage_applicable_arches "${child}" "${TARGET_ARCHES:-}"); do
      if [ -n "${parent_arch}" ] && [ "${arch}" != "${parent_arch}" ]; then continue; fi
      [ "$(cross_stage_parent "${child}" "${arch}")" = "${parent}" ] || continue
      cross_handoff_name "${child}" "${arch}"
      printf '\n'
    done
  done | sort -u
}

# <stage> [arch]: 0 when a stage of this run reads the layout, or when that cannot be known.
cross_handoff_has_consumer() {
  local consumers
  consumers="$(cross_handoff_consumers "$1" "${2:-}")" || return 0
  [ -n "${consumers}" ] || return 1
  return 0
}

_cross_handoff_done_dir() { printf '%s' "${CROSS_CONTEXT_WORKDIR}/.consumers-done"; }

# One marker per layout whose upload is queued or running; docs/stage-uploads.md
cross_handoff_uploads_dir() { printf '%s' "${CROSS_CONTEXT_WORKDIR}/.uploads"; }

# <stage> <arch> [skip]: 0 while a reader other than <skip> has not finished its build; unknown counts as pending.
cross_handoff_pending() {
  local consumers c
  consumers="$(cross_handoff_consumers "$1" "${2:-}")" || return 0
  while IFS= read -r c; do
    if [ -z "${c}" ] || [ "${c}" = "${3:-}" ]; then continue; fi
    [ -e "$(_cross_handoff_done_dir)/${c}" ] || return 0
  done <<< "${consumers}"
  return 1
}

# <stage> <arch> <parent var> <parent-arch var>: sets the layout this stage reads; 1 for base.
_cross_handoff_parent_of() {
  local -n _chpo_parent="$3" _chpo_arch="$4"
  _chpo_parent="$(cross_stage_parent "$1" "${2:-}")"
  _chpo_arch=""
  [ -n "${_chpo_parent}" ] || return 1
  if cross_stage_is_per_arch "${_chpo_parent}"; then _chpo_arch="${2:-}"; fi
  return 0
}

# <stage> <arch>: records the stage's build as done, then removes its parent's layout once no reader is left.
cross_handoff_release_parent() {
  local parent parent_arch
  [ -n "${CROSS_CONTEXT_WORKDIR:-}" ] && [ -d "${CROSS_CONTEXT_WORKDIR}" ] || return 0
  mkdir -p "$(_cross_handoff_done_dir)" || return 0
  : > "$(_cross_handoff_done_dir)/$(cross_handoff_name "$1" "${2:-}")" || return 0
  _cross_handoff_parent_of "$1" "${2:-}" parent parent_arch || return 0
  _cross_handoff_drop_idle "${parent}" "${parent_arch}"
}

# <stage> <arch>: removes the layout once its upload and every reader are through.
_cross_handoff_drop_idle() {
  local name dir
  name="$(cross_handoff_name "$1" "${2:-}")"
  dir="${CROSS_CONTEXT_WORKDIR}/${name}"
  [ -d "${dir}" ] || return 0
  if [ -e "$(cross_handoff_uploads_dir)/${name}" ]; then return 0; fi
  cross_handoff_pending "$1" "${2:-}" && return 0
  log "[handoff] every reader of ${name} is built; removing its layout ($(_cross_handoff_gib "$(_cross_handoff_dir_bytes "${dir}")") GiB)"
  rm -rf -- "${dir}"
}

# <layout name>: its upload is through. The marker goes before the readers are read, as they are marked done before it is.
cross_handoff_uploaded() {
  local name="$1" stage="${1%%-*}" arch=""
  rm -f -- "$(cross_handoff_uploads_dir)/${name}" || return 1
  [ "${name}" = "${stage}" ] || arch="${name#*-}"
  _cross_handoff_drop_idle "${stage}" "${arch}"
}

# <stage> <arch> <label>: 1 when a layout beside the disk floor would not fit, so that stage uploads inline instead.
cross_handoff_upload_fits() {
  local label="$3" up up_arch layout free need floor="${CROSS_DISK_GUARD_GB:-40}"
  need=$(( 60 * 1073741824 ))
  case "${floor}" in ''|*[!0-9]*) floor=40 ;; esac
  free="$(_cross_handoff_free_bytes "${CROSS_CONTEXT_WORKDIR}")"
  [ -n "${free}" ] || return 0
  if _cross_handoff_parent_of "$1" "${2:-}" up up_arch; then
    layout="${CROSS_CONTEXT_WORKDIR}/$(cross_handoff_name "${up}" "${up_arch}")"
    # The child holds every layer of its parent and adds its own.
    if [ -d "${layout}" ]; then need=$(( $(_cross_handoff_dir_bytes "${layout}") * 3 / 2 )); fi
  fi
  [ "${free}" -lt "$(( need + floor * 1073741824 ))" ] || return 0
  warn "[handoff] ${label}: $(_cross_handoff_gib "${free}") GiB free, ~$(_cross_handoff_gib "${need}") GiB for a layout beside the ${floor} GiB floor; this stage waits for its own upload"
  return 1
}

# <tag>: the bytes `nerdctl save` writes, its config and layer blobs; empty when unknown.
cross_handoff_image_bytes() {
  "${NERDCTL_BIN:-nerdctl}" image inspect --mode=native \
    --format '{{.Manifest.Config.Size}} {{range .Manifest.Layers}}{{.Size}} {{end}}' "$1" 2>/dev/null \
    | tr ' ' '\n' | awk '/^[0-9]+$/ { s += $1; n++ } END { if (n) printf "%.0f", s }' || true
}

_cross_handoff_free_bytes() {
  local gb=""
  declare -F _disk_guard_free_gb >/dev/null 2>&1 && gb="$(_disk_guard_free_gb "$1")"
  if [ -n "${gb}" ]; then printf '%s' "$(( gb * 1073741824 ))"; fi
}
_cross_handoff_dir_bytes() { du -sB1 "$1" 2>/dev/null | cut -f1 || true; }
_cross_handoff_gib() { awk -v b="${1:-0}" 'BEGIN { printf "%.1f", b / 1073741824 }'; }

# <label> <tag> <credit bytes> <why>: 1 when <tag>'s layout cannot fit beside what is free plus <credit>; an unknown size passes.
cross_handoff_space_ok() {
  local label="$1" tag="$2" credit="${3:-0}" why="$4" need free
  need="$(cross_handoff_image_bytes "${tag}")"
  free="$(_cross_handoff_free_bytes "${CROSS_CONTEXT_WORKDIR}")"
  if [ -z "${need}" ] || [ -z "${free}" ]; then return 0; fi
  [ "$(( free + ${credit:-0} ))" -lt "${need}" ] || return 0
  warn "[handoff] ${label}: ${why} needs ~$(_cross_handoff_gib "${need}") GiB (the blobs of ${tag}) on $(dirname "${CROSS_CONTEXT_WORKDIR}"), but only $(_cross_handoff_gib "${free}") GiB is free$([ "${credit:-0}" -eq 0 ] || printf ' plus %s GiB this stage releases' "$(_cross_handoff_gib "${credit}")"). Reclaim with linux/host-config/reclaim-build-space.sh, or set CROSS_CONTEXT_ROOT to a larger filesystem."
  return 1
}

# <stage> <arch> <label>: refuses a build whose layout could not be exported; the child holds every layer of its parent.
cross_handoff_entry_check() {
  local label="$3" up up_arch layout credit=0
  is_dry_run && return 0
  cross_local_handoff_enabled || return 0
  cross_handoff_has_consumer "$1" "${2:-}" || return 0
  _cross_handoff_parent_of "$1" "${2:-}" up up_arch || return 0
  layout="$(cross_stage_context_dir "${up}" "${up_arch}")" || return 0
  if [ -d "${layout}" ] && ! cross_handoff_pending "${up}" "${up_arch}" "$(cross_handoff_name "$1" "${2:-}")"; then
    credit="$(_cross_handoff_dir_bytes "${layout}")"
  fi
  cross_handoff_space_ok "${label}" "$(cross_stage_tag "${up}" "${2:-}")" "${credit:-0}" \
    "the layout this stage exports, at least its parent's size," && return 0
  if [ "${FORCE_LOW_DISK:-0}" = 1 ]; then
    warn "[handoff] ${label}: FORCE_LOW_DISK=1, building anyway"
    return 0
  fi
  warn "[handoff] ${label}: refused before the build, not at the export after it"
  return 1
}
