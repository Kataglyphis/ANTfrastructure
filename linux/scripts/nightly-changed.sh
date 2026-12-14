#!/usr/bin/env bash
# Decides whether a nightly run of develop has work: run=true unless the newest earlier completed run graded this same commit.
set -euo pipefail

: "${REPO:?}" "${RUN_ID:?}" "${SHA:?}" "${REF:?}" "${WORKFLOW_REF:?}"
force="${FORCE:-false}"

say_output() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf '%s=%s\n' "$1" "$2" >> "${GITHUB_OUTPUT}"; fi
}

# <run> <previous sha> <previous conclusion> <why>: the three outputs and one summary line.
decide() {
  say_output run "$1"
  say_output previous-sha "$2"
  say_output previous-conclusion "$3"
  printf 'run=%s: %s\n' "$1" "$4"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf 'Nightly gate: run=%s, %s (range %s..%s)\n' "$1" "$4" "${2:-none}" "${SHA}" >> "${GITHUB_STEP_SUMMARY}"
  fi
}

case "${force}" in
  true|false) ;;
  *) printf '::error title=nightly-gate: bad force::FORCE must be true or false, got %s\n' "${force}"; exit 2 ;;
esac

# The caller's file, from owner/repo/.github/workflows/<file>@<ref>; the API lists runs per workflow file.
workflow_file="${WORKFLOW_REF%%@*}"
workflow_file="${workflow_file##*/.github/workflows/}"
if ! [[ "${workflow_file}" =~ ^[A-Za-z0-9._-]+\.ya?ml$ ]]; then
  printf '::error title=nightly-gate: bad workflow_ref::no workflow file in %s\n' "${WORKFLOW_REF}"
  exit 2
fi

# Another branch has no nightly history to compare with; a dispatch there always runs.
if [ "${REF}" != refs/heads/develop ]; then
  decide true "" "" "${REF} is not develop"
  exit 0
fi

# Read failures fail the job: a silent run=false would copy a verdict nobody checked.
if ! runs="$(gh api "repos/${REPO}/actions/workflows/${workflow_file}/runs?branch=develop&status=completed&per_page=20" \
  --jq '.workflow_runs[] | [.id, .head_sha, (.conclusion // "none")] | @tsv')"; then
  printf '::error title=nightly-gate: runs unreadable::the completed develop runs of %s could not be read\n' "${workflow_file}"
  exit 1
fi

previous_sha=""
previous_conclusion=""
while IFS=$'\t' read -r id head conclusion; do
  if [ -z "${id}" ]; then continue; fi
  if ! [[ "${id}" =~ ^[0-9]+$ && "${head}" =~ ^[0-9a-f]{40}$ ]]; then
    printf '::error title=nightly-gate: runs unreadable::unexpected run line: %s %s %s\n' "${id}" "${head}" "${conclusion}"
    exit 1
  fi
  if [ "${id}" = "${RUN_ID}" ]; then continue; fi
  # A cancelled run graded nothing, so the run before it decides.
  if [ "${conclusion}" = cancelled ]; then continue; fi
  previous_sha="${head}"
  previous_conclusion="${conclusion}"
  break
done <<<"${runs}"

if [ -z "${previous_sha}" ]; then
  decide true "" "" "no earlier completed run of ${workflow_file} on develop"
elif [ "${force}" = true ]; then
  decide true "${previous_sha}" "${previous_conclusion}" "forced"
elif [ "${previous_sha}" != "${SHA}" ]; then
  decide true "${previous_sha}" "${previous_conclusion}" "develop moved"
else
  decide false "${previous_sha}" "${previous_conclusion}" "develop did not move; the earlier run concluded ${previous_conclusion}"
fi
