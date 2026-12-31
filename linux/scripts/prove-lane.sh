#!/usr/bin/env bash
# Replay a workflow file's pull request lane in the CI image and sign a receipt that lets GitHub skip it. See docs/lane-receipts.md#use-it
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: prove-lane.sh [--push] [--plan] [--force] [--parallel N] [workflow file]
  Run it in the app's checkout. The workflow file defaults to linux-x64.yml.
  --push        send the receipt to origin, then push the branch yourself
  --plan        print what would run, and run nothing
  --force       run although this machine is busy
  --parallel N  how many jobs at a time (default: from this machine's threads and memory)
EOF
  exit 2
}

HUB_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
push=0 plan=0 force=0 parallel="" workflow=linux-x64.yml
while [ "$#" -gt 0 ]; do
  case "$1" in
    --push) push=1 ;;
    --plan) plan=1 ;;
    --force) force=1 ;;
    --parallel) [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || usage; parallel="$2"; shift ;;
    -*) usage ;;
    *) workflow="$1" ;;
  esac
  shift
done

say() { printf 'prove-lane: %s\n' "$*" >&2; }
die() { say "$*"; exit 1; }

# shellcheck source=linux/scripts/01-core/python-probe.sh
source "${HUB_SCRIPTS}/01-core/python-probe.sh"
# shellcheck source=linux/scripts/01-core/parallelism.sh
source "${HUB_SCRIPTS}/01-core/parallelism.sh"
preflight_python_require prove-lane || exit 1
read -r -a python <<< "${PREFLIGHT_PYTHON}"
root="$(git rev-parse --show-toplevel)"
cd "${root}"
origin="$(git remote get-url origin)"
owner="$(sed -E 's#\.git$##; s#^.*[:/]([^/]+)/[^/]+$#\1#' <<< "${origin}")"
replay=("${python[@]}" "${HUB_SCRIPTS}/lane_replay.py" "${workflow}" --root "${root}" --owner "${owner}" --machine "$(uname -m)")
if [ "${plan}" -eq 1 ]; then exec "${replay[@]}"; fi

# A receipt that cannot be written or will not match costs a whole run, so every reason comes first.
receipt=("${python[@]}" "${HUB_SCRIPTS}/proof_receipt.py" --root "${root}")
key="${KATAGLYPHIS_PROOF_KEY:-${XDG_CONFIG_HOME:-${HOME}/.config}/kataglyphis/proof-receipt/id_ed25519}"
[ -f "${key}" ] || die "no signing key at ${key}; the owner makes one once (docs/proof-receipts.md#owner-setup)"
tree="$("${receipt[@]}" tree)"
git fetch -q origin +refs/heads/develop:refs/remotes/origin/develop
git merge-base --is-ancestor origin/develop HEAD \
  || die "HEAD does not contain origin/develop, so GitHub's merge has other files and no receipt will match; merge it first"
changed="$(git diff --name-only origin/develop HEAD -- .github | head -n 1)"
[ -z "${changed}" ] || die "the branch changes ${changed}, which only a runner can prove; push it as usual"

threads="$(detect_available_cores)"
memory_mb="$(_mem_available_mb)"
memory_gb="$(( ${memory_mb:-0} / 1024 ))"
load="$(_load_average)"
# A second heavy build beside another makes both slow, and GitHub does the same work for nothing.
if [ "${force}" -eq 0 ] && { [ "$((load * 2))" -ge "${threads}" ] || [ "${memory_gb}" -lt 16 ]; }; then
  say "this machine is busy (load ${load} on ${threads} threads, ${memory_gb} GB free): push as usual, and GitHub runs the lane"
  exit 75
fi
# A job on 8 threads is already twice a runner; one compiler job wants about 2 GB, so 16 GB per container.
if [ -z "${parallel}" ]; then
  parallel="$((threads / 8 < memory_gb / 16 ? threads / 8 : memory_gb / 16))"
  [ "${parallel}" -ge 1 ] || parallel=1
fi

logs="${XDG_CACHE_HOME:-${HOME}/.cache}/kataglyphis/lanes/$(basename "${root}")-${tree:0:12}"
mkdir -p "${logs}"
"${replay[@]}" --out "${logs}" > "${logs}/jobs"

# run_job <name> <plain|privileged>: one job in a fresh container, as on a fresh runner; its minutes go to <name>.rc.
run_job() {
  local flags=(--fresh-copy) begin="${SECONDS}" rc=0
  [ "$2" != privileged ] || flags+=(--privileged)
  bash "${HUB_SCRIPTS}/run-in-ci-image.sh" "${root}" "${flags[@]}" -- bash -c "$(<"${logs}/$1.sh")" > "${logs}/$1.log" 2>&1 || rc=$?
  printf '%s %s\n' "${rc}" "$(( (SECONDS - begin + 30) / 60 ))" > "${logs}/$1.rc"
}

mapfile -t jobs < "${logs}/jobs"
say "${#jobs[@]} job(s) of ${workflow}, ${parallel} at a time; logs in ${logs}"
running=0
for job in "${jobs[@]}"; do
  if [ "${running}" -ge "${parallel}" ]; then wait -n || true; running="$((running - 1))"; fi
  run_job "${job%%$'\t'*}" "${job#*$'\t'}" &
  running="$((running + 1))"
done
wait

red=0
for job in "${jobs[@]}"; do
  name="${job%%$'\t'*}" rc="" minutes=""
  read -r rc minutes < "${logs}/${name}.rc" || true
  say "${name}: $([ "${rc}" = 0 ] && echo green || echo "RED (exit ${rc:-unknown})") after ${minutes:-?} min"
  [ "${rc}" = 0 ] || { red=1; tail -n 25 "${logs}/${name}.log" >&2; }
done
[ "${red}" -eq 0 ] || die "a red job, so no receipt; the full logs are in ${logs}"

# run-in-ci-image.sh names the image it ran; two digests mean the tag moved between two jobs.
digest="$(grep -hoE 'run-in-ci-image.sh: image .* digest sha256:[0-9a-f]{64}' "${logs}"/*.log | grep -oE 'sha256:[0-9a-f]{64}' | sort -u || true)"
[[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || die "the runs name no single image digest (${digest:-none}), so no receipt; run it again"
"${receipt[@]}" record --key "${key}" --start-tree "${tree}" --lane "${workflow}" --image-digest "${digest}"
if [ "${push}" -eq 1 ]; then
  "${receipt[@]}" push
  say "now push the branch: GitHub finds the receipt and skips the lane"
fi
