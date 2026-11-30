#!/usr/bin/env bash
# Waits for every other push-started run of REPO at HEAD_SHA; fails unless each is success, skipped or neutral; jq filter untested.
set -euo pipefail

: "${REPO:?}" "${HEAD_SHA:?}" "${RUN_ID:?}" "${BRANCH:?}" "${TIMEOUT_MINUTES:?}"
poll_seconds="${POLL_SECONDS:-60}"
# Three failed API reads in a row end the wait: a longer outage leaves the docs unpublished, never published red.
max_api_failures=3

# A fraction breaks the arithmetic, and over 350 the job's 360-minute limit kills it unnamed.
if ! [[ "${TIMEOUT_MINUTES}" =~ ^[0-9]+$ ]] || [ "${TIMEOUT_MINUTES}" -lt 1 ] || [ "${TIMEOUT_MINUTES}" -gt 350 ]; then
  printf '::error title=await-green: bad timeout::TIMEOUT_MINUTES must be a whole number from 1 to 350, got %s\n' "${TIMEOUT_MINUTES}"
  exit 2
fi

# The other runs as <id> TAB <status> TAB <conclusion> TAB <name> TAB <url> lines.
read_runs() {
  gh api --paginate "repos/${REPO}/actions/runs?head_sha=${HEAD_SHA}&event=push&per_page=100" \
    --jq '.workflow_runs[] | [.id, .status, (.conclusion // "none"), .name, .html_url] | @tsv'
}

# Sets pending (unfinished runs, empty when all completed), red (failed runs) and green (their count).
judge_runs() {
  local id status conclusion name url
  pending=""
  red=()
  green=0
  # A tab is IFS whitespace, so an empty field would shift the rest: read_runs never prints one.
  while IFS=$'\t' read -r id status conclusion name url; do
    if [ -z "${id}" ] || [ "${id}" = "${RUN_ID}" ]; then continue; fi
    if [ "${status}" != completed ]; then
      pending+="${name} (${status}); "
      continue
    fi
    case "${conclusion}" in
      success|skipped|neutral) green=$(( green + 1 )) ;;
      # Every other conclusion, unknown ones too, keeps the site unpublished.
      *) red+=("${name}: ${conclusion} ${url}") ;;
    esac
  done <<<"$1"
}

verdict() {
  local line
  if [ "${#red[@]}" -eq 0 ]; then
    printf 'every other push run of %s passed (%s)\n' "${HEAD_SHA}" "${green}"
    return 0
  fi
  for line in "${red[@]}"; do printf '::error title=await-green: red run::%s\n' "${line}"; done
  printf '%s run(s) of %s did not pass; nothing is published\n' "${#red[@]}" "${HEAD_SHA}"
  return 1
}

say_output() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf 'superseded=%s\n' "$1" >> "${GITHUB_OUTPUT}"; fi
}

# A slower older commit would otherwise publish after a newer one and put the older site back live.
check_tip() {
  local tip failures=0
  until tip="$(gh api "repos/${REPO}/commits/${BRANCH}" --jq .sha)" && [ -n "${tip}" ]; do
    failures=$(( failures + 1 ))
    if [ "${failures}" -ge "${max_api_failures}" ]; then
      printf '::error title=await-green: tip unreadable::%s reads of the tip of %s failed in a row\n' "${failures}" "${BRANCH}"
      return 1
    fi
    sleep "${poll_seconds}"
  done
  if [ "${tip}" != "${HEAD_SHA}" ]; then
    printf '::notice title=await-green: superseded::%s is now at %s; that commit publishes, %s does not\n' "${BRANCH}" "${tip}" "${HEAD_SHA}"
    say_output true
    return 0
  fi
  say_output false
}

deadline=$(( $(date +%s) + TIMEOUT_MINUTES * 60 ))
api_failures=0
while :; do
  if runs="$(read_runs)"; then
    api_failures=0
    judge_runs "${runs}"
    if [ -z "${pending}" ]; then verdict; check_tip; exit; fi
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
