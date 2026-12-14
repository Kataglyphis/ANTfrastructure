#!/usr/bin/env bash
# Waits for every other AWAIT_EVENT-started run (default push) of REPO at HEAD_SHA; fails unless each is success, skipped or neutral; jq filters untested.
set -euo pipefail

: "${REPO:?}" "${HEAD_SHA:?}" "${RUN_ID:?}" "${BRANCH:?}" "${TIMEOUT_MINUTES:?}"
poll_seconds="${POLL_SECONDS:-60}"
# A scheduled run waits on the commit's other scheduled runs; push and dispatch callers keep push.
event="${AWAIT_EVENT:-push}"
# Job names, one per line, each of which must have succeeded in one of those runs, or the publish is withheld.
require_jobs="${REQUIRE_JOBS:-}"
# Three failed API reads in a row end the wait: a longer outage leaves the docs unpublished, never published red.
max_api_failures=3

# The event goes into the query string, so only a GitHub event name is taken.
if ! [[ "${event}" =~ ^[a-z_]+$ ]]; then
  printf '::error title=await-green: bad event::AWAIT_EVENT must be a GitHub event name, got %s\n' "${event}"
  exit 2
fi

# A fraction breaks the arithmetic, and over 350 the job's 360-minute limit kills it unnamed.
if ! [[ "${TIMEOUT_MINUTES}" =~ ^[0-9]+$ ]] || [ "${TIMEOUT_MINUTES}" -lt 1 ] || [ "${TIMEOUT_MINUTES}" -gt 350 ]; then
  printf '::error title=await-green: bad timeout::TIMEOUT_MINUTES must be a whole number from 1 to 350, got %s\n' "${TIMEOUT_MINUTES}"
  exit 2
fi

# The other runs as <id> TAB <status> TAB <conclusion> TAB <name> TAB <url> lines.
read_runs() {
  gh api --paginate "repos/${REPO}/actions/runs?head_sha=${HEAD_SHA}&event=${event}&per_page=100" \
    --jq '.workflow_runs[] | [.id, .status, (.conclusion // "none"), .name, .html_url] | @tsv'
}

# Sets pending (unfinished runs, empty when all completed), red (failed runs), green (their count) and passed (successful run ids).
judge_runs() {
  local id status conclusion name url
  pending=""
  red=()
  green=0
  passed=()
  # A tab is IFS whitespace, so an empty field would shift the rest: read_runs never prints one.
  while IFS=$'\t' read -r id status conclusion name url; do
    if [ -z "${id}" ] || [ "${id}" = "${RUN_ID}" ]; then continue; fi
    if [ "${status}" != completed ]; then
      pending+="${name} (${status}); "
      continue
    fi
    case "${conclusion}" in
      success) green=$(( green + 1 )); passed+=("${id}") ;;
      skipped|neutral) green=$(( green + 1 )) ;;
      # Every other conclusion, unknown ones too, keeps the site unpublished.
      *) red+=("${name}: ${conclusion} ${url}") ;;
    esac
  done <<<"$1"
}

verdict() {
  local line
  if [ "${#red[@]}" -eq 0 ]; then
    printf 'every other %s run of %s passed (%s)\n' "${event}" "${HEAD_SHA}" "${green}"
    return 0
  fi
  for line in "${red[@]}"; do printf '::error title=await-green: red run::%s\n' "${line}"; done
  printf '%s run(s) of %s did not pass; nothing is published\n' "${#red[@]}" "${HEAD_SHA}"
  return 1
}

say_output() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf '%s=%s\n' "$1" "$2" >> "${GITHUB_OUTPUT}"; fi
}

# api_read <what> <subject> <gh api args...>: the answer, retried while gh fails or (unless allow_empty=1) prints nothing.
api_read() {
  local what="$1" subject="$2" failures=0 answer
  shift 2
  until answer="$(gh api "$@")" && { [ -n "${answer}" ] || [ "${allow_empty:-0}" = 1 ]; }; do
    failures=$(( failures + 1 ))
    if [ "${failures}" -ge "${max_api_failures}" ]; then
      printf '::error title=await-green: %s unreadable::%s reads of %s failed in a row\n' "${what}" "${failures}" "${subject}" >&2
      return 1
    fi
    sleep "${poll_seconds}"
  done
  printf '%s\n' "${answer}"
}

# The names of the successful jobs of the passed runs, one per line.
read_passed_jobs() {
  local id
  for id in "${passed[@]}"; do
    allow_empty=1 api_read jobs "the jobs of run ${id}" --paginate "repos/${REPO}/actions/runs/${id}/jobs?per_page=100" \
      --jq '.jobs[] | select(.conclusion == "success") | .name' || return 1
  done
}

# A lane run only on request leaves no red run when it did not run, so its job must be found green by name.
check_jobs() {
  local done_jobs job names missing=()
  if [ -z "${require_jobs}" ]; then return 0; fi
  done_jobs="$(read_passed_jobs)" || return 1
  while IFS= read -r job; do
    if [ -z "${job}" ]; then continue; fi
    if ! grep -qxF -- "${job}" <<<"${done_jobs}"; then missing+=("${job}"); fi
  done <<<"${require_jobs}"
  if [ "${#missing[@]}" -gt 0 ]; then
    printf -v names '%s; ' "${missing[@]}"
    printf '::notice title=await-green: withheld::no successful job named %s at %s; nothing is published\n' "${names%; }" "${HEAD_SHA}"
    say_output withheld true
    return 0
  fi
  say_output withheld false
}

# A slower older commit would otherwise publish after a newer one and put the older site back live.
check_tip() {
  local tip
  tip="$(api_read tip "the tip of ${BRANCH}" "repos/${REPO}/commits/${BRANCH}" --jq .sha)" || return 1
  if [ "${tip}" != "${HEAD_SHA}" ]; then
    printf '::notice title=await-green: superseded::%s is now at %s; that commit publishes, %s does not\n' "${BRANCH}" "${tip}" "${HEAD_SHA}"
    say_output superseded true
    return 0
  fi
  say_output superseded false
}

deadline=$(( $(date +%s) + TIMEOUT_MINUTES * 60 ))
api_failures=0
while :; do
  if runs="$(read_runs)"; then
    api_failures=0
    judge_runs "${runs}"
    if [ -z "${pending}" ]; then verdict; check_jobs; check_tip; exit; fi
  else
    api_failures=$(( api_failures + 1 ))
    pending="the runs, unread (${api_failures} of ${max_api_failures} reads failed); "
    if [ "${api_failures}" -ge "${max_api_failures}" ]; then
      printf '::error title=await-green: runs unreadable::%s reads of the runs of %s failed in a row\n' "${api_failures}" "${HEAD_SHA}"
      exit 1
    fi
  fi
  if [ "$(date +%s)" -ge "${deadline}" ]; then
    printf '::error title=await-green: timed out::after %s min still waiting on %s\n' "${TIMEOUT_MINUTES}" "${pending}"
    exit 1
  fi
  printf 'waiting on %s\n' "${pending}"
  sleep "${poll_seconds}"
done
