#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: removes stopped containers and the checkouts of finished image acceptances: docs/automatic-reclaim.md#leftovers

LEFTOVERS=0
LEFTOVER_AGE_HOURS=24
ACCEPTANCE_ROOTS=()

# 0 when it took the argument; the caller checks the values afterwards.
leftover_parse_arg() {
  case "$1" in
    --leftovers) ;;
    --leftover-age-hours=*) LEFTOVER_AGE_HOURS="${1#*=}" ;;
    --acceptance-root=?*) ACCEPTANCE_ROOTS+=("${1#*=}") ;;
    *) return 1 ;;
  esac
  LEFTOVERS=1
  return 0
}

leftover_args_valid() { _disk_guard_positive_integer "${LEFTOVER_AGE_HOURS}"; }

# The steps this file adds to the age-based ones.
leftover_steps() { [ "${LEFTOVERS}" = 0 ] || printf 'reclaim_leftovers\n'; }

# <"status|finished|created|labels">: prints why the container stays, or nothing.
container_keep_reason() {
  local status finished created labels since
  IFS='|' read -r status finished created labels <<< "$1"
  # nerdctl gives a container that never started no status at all.
  [ -n "${status}" ] || [ -z "${created}" ] || status=created
  case "${status}" in exited|created) ;; *) printf 'it is %s' "${status:-unreadable}"; return 0 ;; esac
  case "${labels}" in *com.docker.compose.project*|*restart.policy*) printf 'a service: compose or a restart policy'; return 0 ;; esac
  # A container that never started has no end, only a birth.
  case "${finished}" in ''|0001-*) finished="${created}" ;; esac
  since="$(date -d "${finished:-unreadable}" +%s 2>/dev/null)" || { printf 'its end time is unreadable'; return 0; }
  if [ $(( $(date +%s) - since )) -lt $(( LEFTOVER_AGE_HOURS * 3600 )) ]; then printf 'stopped within %s hours' "${LEFTOVER_AGE_HOURS}"; fi
  return 0
}

reclaim_stopped_containers() {
  local names name line reason
  names="$(nerdctl ps -a --format '{{.Names}}' 2>/dev/null)" || { say "keeping every container: nerdctl ps failed"; return 0; }
  while IFS= read -r name; do
    [ -n "${name}" ] || continue
    line="$(nerdctl inspect --type container --format '{{.State.Status}}|{{.State.FinishedAt}}|{{.Created}}|{{json .Config.Labels}}' "${name}" 2>/dev/null)" || line=""
    reason="$(container_keep_reason "${line}")"
    if [ -n "${reason}" ]; then say "keeping container ${name}: ${reason}"; continue; fi
    say "$([ "${DRY}" = 1 ] && printf 'would remove' || printf 'removing') stopped container ${name}"
    # Never forced, so one that starts meanwhile stays; its volumes stay too.
    act nerdctl container rm "${name}" >/dev/null || say "could not remove container ${name}; keeping it"
  done <<< "${names}"
}

# Only <run>/consumers goes: the logs and the receipt beside it are the proof of the run.
reclaim_acceptance_checkouts() {
  local base dir fresh open
  open="$(open_paths)"
  [ "${#ACCEPTANCE_ROOTS[@]}" -gt 0 ] || ACCEPTANCE_ROOTS=("${HERE}/../../logs/image-acceptance")
  for base in "${ACCEPTANCE_ROOTS[@]}"; do
    for dir in "${base}"/*/consumers; do
      if [ ! -d "${dir}" ] || [ -L "${dir}" ]; then continue; fi
      dir="$(realpath -- "${dir}")"
      fresh="$(find "${dir}" -newermt "${LEFTOVER_AGE_HOURS} hours ago" -print -quit 2>/dev/null)" || fresh="unreadable"
      if [ -n "${fresh}" ]; then say "keeping ${dir}: written within ${LEFTOVER_AGE_HOURS} hours"; continue; fi
      if clone_path_in_use "${dir}" "${open}" || clone_mounted "${dir}" "${MOUNTS}"; then say "keeping ${dir}: in use"; continue; fi
      remove_dir "acceptance checkouts" "${dir}" "${dir}" "unwritten for ${LEFTOVER_AGE_HOURS}+ hours" || true
    done
  done
}

reclaim_leftovers() {
  reclaim_stopped_containers
  load_mounts "every acceptance checkout" || return 0
  reclaim_acceptance_checkouts
}
