#!/usr/bin/env bash
# Shared by nightly-verdict.sh and pr-verdict.sh: which of a caller's toJSON(needs) jobs is red.
# shellcheck source=log-bootstrap.sh
source "${BASH_SOURCE[0]%/*}/log-bootstrap.sh" || return

# needs_require <title> <jq test> <what NEEDS must be>: 2 unless NEEDS is JSON that passes the test.
needs_require() {
  jq -e "$2" <<<"${NEEDS}" >/dev/null 2>&1 && return 0
  printf '::error title=%s: bad needs::NEEDS is not %s\n' "$1" "$3"
  return 2
}

# needs_report_red <title> <jq condition over one entry> [<job to leave out>]: one ::error line per red job; 1 when any.
needs_report_red() {
  local title="$1" cond="$2" skip="${3:-}" red line
  red="$(jq -r --arg g "${skip}" "to_entries[] | select(.key != \$g)
  | select(${cond}) | \"\\(.key): \\(.value.result // \"none\")\"" <<<"${NEEDS}")"
  [ -n "${red}" ] || return 0
  while IFS= read -r line; do printf '::error title=%s::%s\n' "${title}" "${line}"; done <<<"${red}"
  return 1
}
