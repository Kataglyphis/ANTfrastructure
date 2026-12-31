#!/usr/bin/env bash
# The PR verdict over a caller's toJSON(needs): green only when every needed job succeeded, since a skipped one proved nothing.
set -euo pipefail
_DIR="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=linux/scripts/lib/needs-verdict.sh
source "${_DIR}/lib/needs-verdict.sh"

: "${NEEDS:?}"

# pr_risky: true when BASE_REF names the base and pr_risk.py calls the change risky or cannot tell.
pr_risky() {
  local rc=0
  [ -n "${BASE_REF:-}" ] || return 1
  python3 -I "${_DIR}/pr_risk.py" classify --range "origin/${BASE_REF}...HEAD" >&2 || rc=$?
  [ "${rc}" = 1 ] && return 1
  return 0
}

needs_require pr-verdict 'type == "object" and length > 0' 'the non-empty JSON object toJSON(needs) gives' || exit 2
risky_red=0
# A job dropped from needs has no entry to be red, so a risky pull request names the three it must have.
if pr_risky && ! jq -e '.preflight.result == "success" and .["script-tests"].result == "success" and .["pr-mutations"].result == "success"' <<<"${NEEDS}" >/dev/null; then
  printf '::error title=pr-verdict: risky pull request::preflight, script-tests and pr-mutations must run and succeed, got %s\n' \
    "$(jq -c '{preflight: .preflight.result, "script-tests": .["script-tests"].result, "pr-mutations": .["pr-mutations"].result}' <<<"${NEEDS}")"
  risky_red=1
fi
# pr_shards_red: 1 unless the shards ran green on a scope that failed open, or were skipped on a selected or receipt-proved one.
pr_shards_red() {
  local seen
  jq -e 'has("mutations")' <<<"${NEEDS}" >/dev/null || return 1
  seen="$(jq -r '"\(.["pr-mutations"].outputs.scope // "none"):\(.mutations.result // "none")"' <<<"${NEEDS}")"
  case "${seen}" in
    full:success | selected:skipped | receipt:skipped) return 1 ;;
  esac
  printf '::error title=pr-verdict: mutation scope::scope:shards is %s; full needs green shards, selected and receipt skip them\n' "${seen}"
  return 0
}

shards_red=0
pr_shards_red && shards_red=1
needs_report_red 'pr-verdict: not green' '.value.result != "success"' mutations || exit 1
[ "${risky_red}" = 0 ] && [ "${shards_red}" = 0 ] || exit 1
printf 'every needed job succeeded: %s\n' "$(jq -r '[to_entries[] | select(.value.result == "success") | .key] | sort | join(", ")' <<<"${NEEDS}")"
