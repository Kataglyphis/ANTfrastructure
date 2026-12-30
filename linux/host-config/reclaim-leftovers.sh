#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: removes stopped containers and the checkouts of finished image acceptances: docs/automatic-reclaim.md#stopped-containers

LEFTOVERS=0
LEFTOVER_AGE_HOURS=24
# How long a container stays whose end nobody recorded, counted from the last thing it wrote.
LEFTOVER_UNKNOWN_END_HOURS=72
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

# "@<seconds>" of the newest file in a container's own folder: what it last wrote, or its start.
container_last_sign() {
  local newest
  newest="$(find "$1" -maxdepth 1 -type f -printf '@%T@\n' 2>/dev/null | sort -t @ -k 2 -n | tail -n 1)" || newest=""
  printf '%s' "${newest%%.*}"
}

# <"status|finished|created|log file|labels">: prints why the container stays, or nothing.
container_keep_reason() {
  local status finished created log labels since hours="${LEFTOVER_AGE_HOURS}"
  IFS='|' read -r status finished created log labels <<< "$1"
  case "${labels}" in
    *kataglyphis.keep*) printf 'labelled kataglyphis.keep'; return 0 ;;
    *com.docker.compose.project*|*restart.policy*) printf 'a service: compose or a restart policy'; return 0 ;;
  esac
  if [ -z "${status}" ] && [ -n "${created}" ]; then
    # nerdctl knows no status of a container that never started, nor, after a WSL restart, of any that ran.
    status=created finished="$(container_last_sign "${log%/*}")"
    if grep -q -e '"started_at":"2' "${log%/*}/lifecycle.json" 2>/dev/null; then hours="${LEFTOVER_UNKNOWN_END_HOURS}"; fi
  fi
  case "${status}" in exited|created) ;; *) printf 'it is %s' "${status:-unreadable}"; return 0 ;; esac
  # A container that never started has no end, only a birth.
  case "${finished}" in 0001-*) finished="${created}" ;; esac
  since="$(date -d "${finished:-unreadable}" +%s 2>/dev/null)" || { printf 'its end time is unreadable'; return 0; }
  if [ $(( $(date +%s) - since )) -lt $(( hours * 3600 )) ]; then printf 'stopped within %s hours' "${hours}"; fi
  return 0
}

reclaim_stopped_containers() {
  local names name line reason
  names="$(nerdctl ps -a --format '{{.Names}}' 2>/dev/null)" || { say "keeping every container: nerdctl ps failed"; return 0; }
  while IFS= read -r name; do
    [ -n "${name}" ] || continue
    line="$(nerdctl inspect --type container --format '{{.State.Status}}|{{.State.FinishedAt}}|{{.Created}}|{{.LogPath}}|{{json .Config.Labels}}' "${name}" 2>/dev/null)" || line=""
    reason="$(container_keep_reason "${line}")"
    if [ -n "${reason}" ]; then say "keeping container ${name}: ${reason}"; continue; fi
    say "$([ "${DRY}" = 1 ] && printf 'would remove' || printf 'removing') stopped container ${name}"
    # Never forced, so one that starts meanwhile stays; its volumes stay too.
    act nerdctl container rm "${name}" >/dev/null || say "could not remove container ${name}; keeping it"
  done <<< "${names}"
}

# Only <run>/consumers goes: the logs and the receipt beside it are the proof of the run.
reclaim_acceptance_checkouts() {
  local base dir why
  [ "${#ACCEPTANCE_ROOTS[@]}" -gt 0 ] || ACCEPTANCE_ROOTS=("${HERE}/../../logs/image-acceptance")
  for base in "${ACCEPTANCE_ROOTS[@]}"; do
    for dir in "${base}"/*/consumers; do
      if [ ! -d "${dir}" ] || ! on_home_disk "${dir}"; then continue; fi
      dir="$(realpath -- "${dir}")"
      why="$(folder_user "${dir}")"
      if [ -n "$(written_since "${dir}" "${LEFTOVER_AGE_HOURS} hours")" ]; then why="written within ${LEFTOVER_AGE_HOURS} hours"; fi
      [ -z "${why}" ] || { say "keeping ${dir}: ${why}"; continue; }
      remove_dir "acceptance checkouts" "${dir}" "${dir}" "unwritten for ${LEFTOVER_AGE_HOURS}+ hours" || true
    done
  done
}

reclaim_leftovers() {
  reclaim_stopped_containers
  load_users "every acceptance checkout" || return 0
  reclaim_acceptance_checkouts
}
