#!/usr/bin/env bash
# CI side of the proof receipts: proved=true only for the owner's own pull request into develop. See docs/proof-receipts.md#what-ci-accepts
set -uo pipefail

job="${1:-}"
case "${job}:${2:-}" in
  preflight: | pr-mutations:) ;;
  lane:*.yml | lane:*.yaml) job="${2##*/}" ;;
  *) echo "usage: ci-proof-receipt.sh preflight | pr-mutations | lane <workflow file>" >&2; exit 2 ;;
esac
lane="${2:+${job}}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)" || exit 2
trap 'rm -rf "${work}"' EXIT

# _verdict <proved> <line>: the step output the job's later steps read, and one summary line.
_verdict() {
  printf 'proved=%s\n' "$1" >> "${GITHUB_OUTPUT:-/dev/null}"
  printf '%s\n' "$2" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

# _refuse <reason>: the full run, with the reason a receipt did not count.
_refuse() {
  _verdict false "No proof receipt accepted for ${job}: $1. Running the full job."
  exit 0
}

# _identity: only the owner's own push into develop, from this repository, may skip anything.
_identity() {
  [ "${EVENT_NAME:-}" = pull_request ] || _refuse "event ${EVENT_NAME:-unset} is not a pull request"
  [ "${BASE_REF:-}" = develop ] || _refuse "base ${BASE_REF:-unset}: promotion to main always runs in full"
  [ -n "${OWNER:-}" ] || _refuse "no repository owner given"
  [ "${HEAD_REPO:-}" = "${REPOSITORY:-}" ] || _refuse "head ${HEAD_REPO:-unset} is a fork"
  local who
  for who in "${ACTOR:-}" "${TRIGGERING_ACTOR:-}" "${PR_AUTHOR:-}"; do
    [ "${who}" = "${OWNER}" ] || _refuse "${who:-an unnamed actor} is not the owner ${OWNER}"
  done
}

# _tree_scope: GitHub's merge commit, whose first parent is the base; a workflow change must run on a runner.
_tree_scope() {
  git rev-parse -q --verify 'HEAD^2' >/dev/null 2>&1 || _refuse "HEAD is not GitHub's merge commit"
  local touched
  touched="$(git diff --name-only 'HEAD^1' HEAD -- .github | head -n 1)"
  [ -z "${touched}" ] || _refuse "the pull request changes ${touched}, which only a runner can prove"
}

# _fetch_receipts <tree>: one directory per receipt under ${work}/r.
_fetch_receipts() {
  local ref dir
  git fetch -q --no-tags --depth=1 origin "+refs/proofs/$1/*:refs/proofs/$1/*" 2>/dev/null || return 1
  mkdir -p "${work}/r"
  while IFS= read -r ref; do
    dir="${work}/r/${ref##*/}"
    mkdir -p "${dir}"
    git show "${ref}:receipt.json" > "${dir}/receipt.json" 2>/dev/null || return 1
    git show "${ref}:receipt.json.sig" > "${dir}/receipt.json.sig" 2>/dev/null || return 1
  done < <(git for-each-ref --format='%(refname)' "refs/proofs/$1/")
  [ -n "$(ls -A "${work}/r")" ] || return 1
  return 0
}

# _signers: the owner's GitHub SSH signing keys, never a key the tree names.
_signers() {
  gh api "users/${OWNER}/ssh_signing_keys" --jq '.[].key' 2>/dev/null \
    | awk -v who="${OWNER}" 'NF { print who " namespaces=\"kataglyphis-proof-receipt\" " $0 }' > "${work}/signers"
  [ -s "${work}/signers" ] || return 1
  return 0
}

# _mutation_scope: --scope and --selection-sha256 for verify, from the base branch's selector; any failure means full.
_mutation_scope() {
  local printed scope selection
  mkdir -p "${work}/base"
  if git archive 'HEAD^1' -- ':(glob)docs/scripts/*.py' 2>/dev/null | tar -x -C "${work}/base" 2>/dev/null \
    && printed="$(python3 "${work}/base/docs/scripts/verify_mutations.py" --root "${PWD}" \
      --manifest "${PWD}/docs/scripts/mutations.d" --push-range 'HEAD^1...HEAD' --print-scope 2>/dev/null)"; then
    scope="$(sed -n 's/^scope=//p' <<< "${printed}")"
    selection="$(sed -n 's/^selection_sha256=//p' <<< "${printed}")"
  fi
  [ "${scope:-}" = selected ] || scope=full
  printf '%s\n' --scope "${scope}" --selection-sha256 "${selection:-}"
}

_identity
_tree_scope
tree="$(git rev-parse 'HEAD^{tree}')"
_fetch_receipts "${tree}" || _refuse "no receipt for tree ${tree:0:12} under refs/proofs"
_signers || _refuse "${OWNER} has no SSH signing key on GitHub"
if [ -n "${lane}" ]; then
  # An app's tree holds no verifier, so the hub's own beside this script judges it.
  verifier="${SCRIPT_DIR}/proof_receipt.py" skipped="the jobs of ${lane} behind this gate"
  image="$(bash "${SCRIPT_DIR}/ci-image-ref.sh")" || _refuse "the image reference could not be read"
  docker manifest inspect "${image}" > "${work}/images" 2>/dev/null || _refuse "the registry did not name the digests of ${image}"
  claim=(verify-lane --lane "${lane}" --images "${work}/images")
else
  # The verifier as the base branch has it, so a pull request cannot loosen its own check.
  verifier="${work}/proof_receipt.py" skipped="the ${job} steps"
  git show 'HEAD^1:linux/scripts/proof_receipt.py' > "${verifier}" 2>/dev/null || _refuse "the base branch has no proof_receipt.py"
  claim=(verify --job "${job}" --base-tree "$(git rev-parse 'HEAD^1^{tree}')")
  [ "${job}" != pr-mutations ] || mapfile -t -O "${#claim[@]}" claim < <(_mutation_scope)
fi
ids="$(python3 "${verifier}" "${claim[@]}" --tree "${tree}" --receipts "${work}/r" \
  --signers "${work}/signers" --principal "${OWNER}" 2>"${work}/why")" \
  || _refuse "$(tr '\n' ' ' < "${work}/why")"
_verdict true "Proved locally by receipt ${ids} on tree ${tree:0:12}; ${skipped} are skipped."
