#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: removes the folders finished agent work left in a hub checkout's ignored logs folder: docs/automatic-reclaim.md#old-agent-logs

AGENT_LOGS=0
AGENT_LOG_AGE_DAYS=14

# 0 when it took the argument; the caller checks the values afterwards.
agent_log_parse_arg() {
  case "$1" in
    --agent-logs) ;;
    --agent-log-age-days=*) AGENT_LOG_AGE_DAYS="${1#*=}" ;;
    *) return 1 ;;
  esac
  AGENT_LOGS=1
}

agent_log_args_valid() { _disk_guard_positive_integer "${AGENT_LOG_AGE_DAYS}"; }

# This user's hub checkouts on the home disk, no other disk and no link: the one this script is in, then those in ~ and ~/GitHub.
hub_checkouts() {
  local dir
  for dir in "${HERE}/../../" "${HOME}"/*/ "${HOME}"/GitHub/*/; do
    if [ ! -e "${dir}.git" ] || ! on_home_disk "${dir}"; then continue; fi
    case "$(git -C "${dir}" remote get-url origin 2>/dev/null)" in
      *[/:]Kataglyphis/ANTfrastructure|*[/:]Kataglyphis/ANTfrastructure.git) realpath -- "${dir}" ;;
    esac
  done | sort -u
}

# git_words <hub> <args>...: the words git grep finds; fails on any complaint, since git passes over a file it cannot read and then answers "none".
git_words() {
  local hub="$1" complaint rc=0
  shift
  { complaint="$(git -C "${hub}" grep "$@" 2>&1 >&3)" || rc=$?; } 3>&1
  if [ "${rc}" -le 1 ] && [ -z "${complaint}" ]; then return 0; fi
  return 1
}

# named_in_docs <hub> <name>...: the names a Markdown file or docs/ holds as a whole word, on disk or on any branch; fails when git cannot tell.
named_in_docs() {
  local hub="$1" name refs
  local -a words=() branches=()
  shift
  for name in "$@"; do words+=(-e "${name}"); done
  git_words "${hub}" --untracked -h -o -w -F "${words[@]}" -- '*.md' docs || return 1
  refs="$(git -C "${hub}" for-each-ref --format='%(objectname)' refs/heads refs/remotes 2>/dev/null)" || return 1
  [ -n "${refs}" ] || return 0
  mapfile -t branches < <(sort -u <<< "${refs}")
  git_words "${hub}" -h -o -w -F "${words[@]}" "${branches[@]}" -- '*.md' docs
}

# Prints why the folder stays, or nothing; the cheap checks come first.
agent_log_keep_reason() {
  local dir="$1" why
  if [ -n "$(written_since "${dir}" "${AGENT_LOG_AGE_DAYS} days")" ]; then printf 'written within %s days' "${AGENT_LOG_AGE_DAYS}"; return 0; fi
  if [ -n "$(find "${dir}" -type l -print -quit 2>/dev/null)" ]; then printf 'it holds a link'; return 0; fi
  # Agents save work that no remote has as a bundle, or as a patch on top of their folder.
  if [ -n "$(find "${dir}" -type f -name '*.bundle' -print -quit; find "${dir}" -maxdepth 1 -type f \( -name '*.patch' -o -name '*.diff' \) -print -quit)" ]; then
    printf 'it holds a git bundle or a patch'
    return 0
  fi
  why="$(folder_user "${dir}")"
  printf '%s' "${why:-$(git_work_in "${dir}")}"
}

reclaim_logs_of() {
  local hub="$1" name dir named why
  local -a old=()
  if [ ! -d "${hub}/logs" ] || ! git -C "${hub}" check-ignore -q logs 2>/dev/null; then return 0; fi
  # Folders only: loose files there are receipts, settings and backups. find does not enter a logs folder that is a link.
  while IFS= read -r name; do
    why="$(agent_log_keep_reason "${hub}/logs/${name}")"
    if [ -n "${why}" ]; then say "keeping ${hub}/logs/${name}: ${why}"; else old+=("${name}"); fi
  done < <(find "${hub}/logs" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort)
  # The documents come last: that search reads every branch, and most folders are young.
  [ "${#old[@]}" -gt 0 ] || return 0
  if ! named="$(named_in_docs "${hub}" "${old[@]}")"; then say "keeping ${hub}/logs: git cannot tell which folders its documents name"; return 0; fi
  for name in "${old[@]}"; do
    dir="${hub}/logs/${name}"
    if grep -q -F -x -e "${name}" <<< "${named}"; then say "keeping ${dir}: a document names it"; continue; fi
    # Asked again, since the search can take minutes.
    why="$(agent_log_keep_reason "${dir}")"
    if [ -n "${why}" ]; then say "keeping ${dir}: ${why}"; continue; fi
    remove_dir "old agent logs" "${dir}" "${dir}" "finished, unwritten for ${AGENT_LOG_AGE_DAYS}+ days, named in no document" || true
  done
}

reclaim_agent_logs() {
  local hub
  [ "${AGENT_LOGS}" = 1 ] || return 0
  load_users "every agent log" || return 0
  while IFS= read -r hub; do reclaim_logs_of "${hub}"; done < <(hub_checkouts)
}
