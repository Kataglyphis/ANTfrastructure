#!/usr/bin/env bash
# Decides whether a push to develop has to build: run=false only when a pull request's green run of the same workflow file tested exactly these files.
set -euo pipefail

: "${REPO:?}" "${SHA:?}" "${REF:?}" "${EVENT:?}" "${WORKFLOW_REF:?}"

# <run> <why>: the output and one summary line.
decide() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf 'run=%s\n' "$1" >> "${GITHUB_OUTPUT}"; fi
  printf 'run=%s: %s\n' "$1" "$2"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then printf 'Green tree: run=%s, %s\n' "$1" "$2" >> "${GITHUB_STEP_SUMMARY}"; fi
  exit 0
}

if [ "${EVENT}" != push ] || [ "${REF}" != refs/heads/develop ]; then decide true "not a push to develop"; fi

# GitHub lists runs by the file name of their workflow.
workflow_file="$(basename "${WORKFLOW_REF%%@*}")"
case "${workflow_file}" in *.yml | *.yaml) ;; *) decide true "no workflow file in ${WORKFLOW_REF}" ;; esac

# <commit>: its tree, then its parents, on one line.
commit_facts() { gh api "repos/${REPO}/git/commits/$1" --jq '[.tree.sha, .parents[].sha] | join(" ")'; }

# Every answer that cannot be read builds: the gate saves time and proves nothing.
if ! facts="$(commit_facts "${SHA}")"; then decide true "the pushed commit could not be read"; fi
read -r tree _ head more <<<"${facts}"
if [ -z "${head:-}" ] || [ -n "${more:-}" ]; then decide true "no merge of one pull request"; fi
if ! facts="$(commit_facts "${head}")"; then decide true "the merged head ${head} could not be read"; fi
read -r head_tree _ <<<"${facts}"
# Equal trees: the head held all of develop, so the pull request's run had these files too.
if [ "${tree}" != "${head_tree}" ]; then decide true "develop had moved on since the pull request's head ${head}"; fi

if ! runs="$(gh api "repos/${REPO}/actions/workflows/${workflow_file}/runs?event=pull_request&head_sha=${head}&per_page=20" \
  --jq '.workflow_runs[] | [.id, .status, (.conclusion // "none"), (.head_repository.full_name // "none")] | @tsv')"; then
  decide true "the runs of ${workflow_file} could not be read"
fi
while IFS=$'\t' read -r id status conclusion origin; do
  if [ -z "${id}" ] || [ "${conclusion}" = cancelled ]; then continue; fi
  # The newest run that was not cancelled decides, so an older green one never hides a red rerun.
  if [ "${status}" = completed ] && [ "${conclusion}" = success ] && [ "${origin}" = "${REPO}" ]; then
    decide false "run ${id} of the pull request was green on the same files"
  fi
  decide true "the pull request's run ${id} is ${status}, ${conclusion}"
done <<<"${runs}"
decide true "no finished run of ${workflow_file} for ${head}"
