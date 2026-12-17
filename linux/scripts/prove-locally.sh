#!/usr/bin/env bash
# Prove HEAD's tree for CI's preflight and pr-mutations jobs and sign a receipt per run. See docs/proof-receipts.md#make-a-receipt
set -euo pipefail

usage() {
  echo "usage: prove-locally.sh [--full-mutations] [--push] [--base REV]" >&2
  exit 2
}

full=0 push=0 base=origin/develop
while [ "$#" -gt 0 ]; do
  case "$1" in
    --full-mutations) full=1 ;;
    --push) push=1 ;;
    --base) [ "$#" -ge 2 ] || usage; base="$2"; shift ;;
    *) usage ;;
  esac
  shift
done

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${root}"
# shellcheck source=linux/scripts/01-core/python-probe.sh
. linux/scripts/01-core/python-probe.sh
preflight_python_require prove-locally || exit 1
read -r -a receipt <<< "${PREFLIGHT_PYTHON}"
receipt+=(linux/scripts/proof_receipt.py)

tree="$("${receipt[@]}" tree)"
if ! git merge-base --is-ancestor "${base}" HEAD; then
  echo "prove-locally: HEAD does not contain ${base}, so CI's merge tree will differ and no receipt will match; merge it first" >&2
  exit 1
fi

bash linux/scripts/verify-uv-exports.sh
bash linux/scripts/01-core/check-webdav-types.sh
"${receipt[@]}" record --start-tree "${tree}" --gate ci:verify-uv-exports --gate ci:check-webdav-types

selection=''
if [ "${full}" -eq 0 ]; then
  # shellcheck disable=SC2086 # the interpreter may be a command line
  printed="$(${PREFLIGHT_PYTHON} docs/scripts/verify_mutations.py --push-range "${base}...HEAD" --print-scope)" || printed=''
  scope="$(sed -n 's/^scope=//p' <<< "${printed}")"
  selection="$(sed -n 's/^selection_sha256=//p' <<< "${printed}")"
  if [ "${scope}" != selected ]; then
    echo "prove-locally: mutation scope ${scope:-failed}, so the whole manifest runs, as CI's shards would" >&2
    full=1
  fi
fi

if [ "${full}" -eq 1 ]; then
  bash linux/scripts/preflight.sh
else
  PREFLIGHT_SKIP=mutations bash linux/scripts/preflight.sh
  # shellcheck disable=SC2086 # the interpreter may be a command line
  ${PREFLIGHT_PYTHON} docs/scripts/verify_mutations.py --push-range "${base}...HEAD"
  "${receipt[@]}" record --start-tree "${tree}" --gate pr-mutations --base "${base}" \
    --scope "${scope}" --selection-sha256 "${selection}"
fi

if [ "${push}" -eq 1 ]; then
  "${receipt[@]}" push
fi
