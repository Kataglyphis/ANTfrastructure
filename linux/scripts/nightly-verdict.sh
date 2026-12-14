#!/usr/bin/env bash
# The Nightly verdict over a caller's toJSON(needs): red on any failed or cancelled lane; an unmoved develop copies its earlier verdict.
set -euo pipefail

: "${NEEDS:?}"
gate="${GATE:-changed}"

if ! jq -e 'type == "object"' <<<"${NEEDS}" >/dev/null 2>&1; then
  printf '::error title=nightly-verdict: bad needs::NEEDS is not the JSON object toJSON(needs) gives\n'
  exit 2
fi
if ! jq -e --arg g "${gate}" 'has($g)' <<<"${NEEDS}" >/dev/null; then
  printf '::error title=nightly-verdict: no gate::the verdict job needs the %s job (nightly-gate.yml)\n' "${gate}"
  exit 2
fi

gate_result="$(jq -r --arg g "${gate}" '.[$g].result // "none"' <<<"${NEEDS}")"
run="$(jq -r --arg g "${gate}" '.[$g].outputs.run // ""' <<<"${NEEDS}")"
previous_sha="$(jq -r --arg g "${gate}" '.[$g].outputs["previous-sha"] // ""' <<<"${NEEDS}")"
previous_conclusion="$(jq -r --arg g "${gate}" '.[$g].outputs["previous-conclusion"] // ""' <<<"${NEEDS}")"

# A gate that did not finish green decided nothing, so nothing after it counts.
if [ "${gate_result}" != success ]; then
  printf '::error title=nightly-verdict: gate %s::the %s job did not succeed\n' "${gate_result}" "${gate}"
  exit 1
fi

case "${run}" in
  false)
    # The commit was graded before: this run's skipped lanes would otherwise read as a pass.
    if [ "${previous_conclusion}" = success ]; then
      printf 'develop did not move; the earlier run of %s was green\n' "${previous_sha}"
      exit 0
    fi
    printf '::error title=nightly-verdict: unchanged and red::develop did not move; the earlier run of %s concluded %s\n' \
      "${previous_sha}" "${previous_conclusion:-none}"
    exit 1
    ;;
  true) ;;
  *)
    printf '::error title=nightly-verdict: bad gate output::%s gave run=%s, not true or false\n' "${gate}" "${run}"
    exit 1
    ;;
esac

# A lane its own if: left out is skipped and passes; every other result but success is red.
red="$(jq -r --arg g "${gate}" 'to_entries[] | select(.key != $g)
  | select(.value.result != "success" and .value.result != "skipped") | "\(.key): \(.value.result)"' <<<"${NEEDS}")"
if [ -n "${red}" ]; then
  while IFS= read -r line; do printf '::error title=nightly-verdict: red lane::%s\n' "${line}"; done <<<"${red}"
  exit 1
fi
# A round in which every lane was skipped built nothing, so it proves nothing.
passed="$(jq -r --arg g "${gate}" '[to_entries[] | select(.key != $g and .value.result == "success")] | length' <<<"${NEEDS}")"
if [ "${passed}" -eq 0 ]; then
  printf '::error title=nightly-verdict: nothing ran::develop moved, but no lane succeeded; every lane was skipped\n'
  exit 1
fi
printf 'every lane passed or was not asked for\n'
