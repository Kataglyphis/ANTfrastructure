#!/usr/bin/env bash
# The PR verdict over a caller's toJSON(needs): green only when every needed job succeeded, since a skipped one proved nothing.
set -euo pipefail
# shellcheck source=linux/scripts/lib/needs-verdict.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/needs-verdict.sh"

: "${NEEDS:?}"

needs_require pr-verdict 'type == "object" and length > 0' 'the non-empty JSON object toJSON(needs) gives' || exit 2
needs_report_red 'pr-verdict: not green' '.value.result != "success"' || exit 1
printf 'every needed job succeeded: %s\n' "$(jq -r 'keys | join(", ")' <<<"${NEEDS}")"
