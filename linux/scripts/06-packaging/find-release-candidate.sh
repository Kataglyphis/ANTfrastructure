#!/usr/bin/env bash
# Finds the finished release candidate of this commit: run and artifact stay empty when main has to build. See docs/release-build-once.md#what-counts
set -euo pipefail

: "${REPO:?}" "${SHA:?}" "${REF:?}" "${WORKFLOW_REF:?}"
UPLOAD=release-candidate-files

# <run> <artifact> <why>: the two outputs and one summary line.
decide() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf 'run=%s\nartifact=%s\n' "$1" "$2" >> "${GITHUB_OUTPUT}"; fi
  printf '%s\n' "$3"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then printf 'Release: %s\n' "$3" >> "${GITHUB_STEP_SUMMARY}"; fi
  exit 0
}

unreadable() {
  printf '::error title=release candidate: %s\n' "$1"
  exit 1
}

# The caller's file, from owner/repo/.github/workflows/<file>@<ref>: only this file's runs build a candidate.
workflow_file="${WORKFLOW_REF%%@*}"
workflow_file="${workflow_file##*/.github/workflows/}"
[[ "${workflow_file}" =~ ^[A-Za-z0-9._-]+\.ya?ml$ ]] || unreadable "bad workflow_ref::no workflow file in ${WORKFLOW_REF}"

if [ "${REF}" != refs/heads/main ]; then decide "" "" "${REF} is not main, so this run builds"; fi
if [ "${DRY_RUN:-false}" != false ]; then decide "" "" "a dry run publishes nothing, so this run builds"; fi

# A failed read fails the job: building again for an hour would hide it.
if ! runs="$(gh api "repos/${REPO}/actions/workflows/${workflow_file}/runs?head_sha=${SHA}&branch=develop&event=workflow_dispatch&status=success&per_page=50" \
  --jq '.workflow_runs[] | [.id, .head_sha, .head_branch, .event, .conclusion, .head_repository.full_name] | @tsv')"; then
  unreadable "runs unreadable::the runs of ${workflow_file} for ${SHA} could not be read"
fi

while IFS=$'\t' read -r id head branch event conclusion from; do
  if [ -z "${id}" ]; then continue; fi
  [[ "${id}" =~ ^[0-9]+$ ]] || unreadable "runs unreadable::unexpected run id ${id}"
  # Checked again here: a filter that the API ignores would publish another commit's files.
  if [ "${head}|${branch}|${event}|${conclusion}|${from}" != "${SHA}|develop|workflow_dispatch|success|${REPO}" ]; then continue; fi
  if ! uploads="$(gh api "repos/${REPO}/actions/runs/${id}/artifacts?name=${UPLOAD}&per_page=100" \
    --jq '.artifacts[] | select(.expired == false) | [.id, .name] | @tsv')"; then
    unreadable "uploads unreadable::the uploads of run ${id} could not be read"
  fi
  # A rerun leaves the upload of each attempt; the newest has the highest id.
  newest=""
  while IFS=$'\t' read -r artifact name; do
    if [ "${name}" != "${UPLOAD}" ]; then continue; fi
    [[ "${artifact}" =~ ^[0-9]+$ ]] || unreadable "uploads unreadable::unexpected artifact id ${artifact}"
    if [ -z "${newest}" ] || [ "${artifact}" -gt "${newest}" ]; then newest="${artifact}"; fi
  done <<<"${uploads}"
  if [ -n "${newest}" ]; then decide "${id}" "${newest}" "publishes the files of candidate run ${id}, nothing is built again"; fi
  printf 'run %s has no %s that is still kept\n' "${id}" "${UPLOAD}"
done <<<"${runs}"

decide "" "" "no finished candidate of ${SHA}, so this run builds"
