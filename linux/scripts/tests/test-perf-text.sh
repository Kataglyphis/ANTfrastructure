#!/usr/bin/env bash
# lib/perf-text.sh over a stub CLI that replays a plan, and the shared load; a real model run is each consumer's perf-host.sh.
set -u
TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/lib/perf-text.sh
source "${TESTS}/../lib/perf-text.sh"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS}/test-harness.sh"
{ read -r _HUB; read -r WORK; } < <(t_suite_init)

export PLAN="${WORK}/plan"
cat > "${WORK}/cli" <<'SH'
#!/usr/bin/env bash
echo run >> "${PLAN}.calls"
IFS='|' read -r code line < <(sed -n "$(wc -l < "${PLAN}.calls")p" "${PLAN}")
echo "1 tokens, 9999 ms to the first, 9999 tokens/s"
printf 'loading model\n' >&2
[ -z "${line}" ] || printf '%s\n' "${line}" >&2
exit "${code:-0}"
SH
chmod +x "${WORK}/cli"

# _plan LINE...: one `<exit>|<stderr figure line>` per run, counted from the first again.
_plan() { printf '%s\n' "$@" > "${PLAN}"; rm -f "${PLAN}.calls"; }
# _median RUNS: the function's stdout, stderr and status over the stub.
_median() {
  perf_text_median "$1" "${WORK}/cli" --prompt "two cats" > "${WORK}/out" 2> "${WORK}/err"
  rc=$?
}

_plan '0|48 tokens, 50 ms to the first, 5 tokens/s' '0|48 tokens, 10 ms to the first, 1 tokens/s' \
  '0|48 tokens, 30 ms to the first, 3 tokens/s' '0|48 tokens, 20 ms to the first, 2 tokens/s' \
  '0|48 tokens, 40 ms to the first, 4 tokens/s'
_median 5
t_case "five runs: each metric is its own median, and the CLI's stdout is not read"
t_assert_eq 0 "${rc}" "exit code"
t_assert_eq '{"ttft_ms": 30, "decode_tok_s": 3}' "$(cat "${WORK}/out")"
t_assert_eq 5 "$(wc -l < "${PLAN}.calls")"

_plan '0|48 tokens, 12.5 ms to the first, 1.5e+02 tokens/s, finish eos' '0|48 tokens, 7.25 ms to the first, 90 tokens/s'
_median 2
t_case "a finish suffix and an exponent parse; an even count takes the lower middle"
t_assert_eq 0 "${rc}" "exit code"
t_assert_eq '{"ttft_ms": 7.25, "decode_tok_s": 90}' "$(cat "${WORK}/out")"

_plan '0|48 tokens, 10 ms to the first, 1 tokens/s' '3|48 tokens, 20 ms to the first, 2 tokens/s' \
  '0|48 tokens, 30 ms to the first, 3 tokens/s'
_median 3
t_case "a run that exits nonzero fails the metric even when its figures came out"
t_assert_eq 1 "${rc}" "exit code"
t_assert_contains "$(cat "${WORK}/err")" "run 2 of 3 failed"
t_assert_eq "" "$(cat "${WORK}/out")"
t_assert_eq 2 "$(wc -l < "${PLAN}.calls")"

_plan '0|48 tokens, 10 ms to the first, 1 tokens/s' '0|'
_median 2
t_case "a run that prints no figure line fails the metric"
t_assert_eq 1 "${rc}" "exit code"
t_assert_contains "$(cat "${WORK}/err")" "run 2 of 2 printed no"

for args in "" "5" "0 ${WORK}/cli" "x ${WORK}/cli"; do
  _plan '0|48 tokens, 10 ms to the first, 1 tokens/s'
  # shellcheck disable=SC2086
  perf_text_median ${args} > "${WORK}/out" 2> "${WORK}/err"
  rc=$?
  t_case "usage refusal for '${args}': exit 2 before any run"
  t_assert_eq 2 "${rc}" "exit code"
  t_assert_contains "$(cat "${WORK}/err")" "usage: perf_text_median RUNS COMMAND..."
  t_assert_fails test -e "${PLAN}.calls"
done

t_case "Bash gets the shared load; a changed value needs new baselines in every repository (docs/fleet-health.md#the-shared-load)"
perf_text_contract
t_assert_eq 0 "$?" "exit code"
t_assert_eq "Tell a short story about two cats on a sofa." "${PERF_TEXT_PROMPT}"
t_assert_eq "48 tokens, 5 replies, 3 chats" "${PERF_TEXT_TOKENS} tokens, ${PERF_TEXT_REPLIES} replies, ${PERF_TEXT_CHATS} chats"
t_assert_eq "Give the grey cat a name.|What does the black cat do when the grey one sleeps?|Where do they go when it rains?|End the story in one sentence.|" \
  "$(printf '%s|' "${PERF_TEXT_FOLLOW_UPS[@]}")"
t_assert_eq 30 "$(t_json "${_HUB}/shared/contracts/perf-host.json" 'm["detector"]["timed_runs"]')" "timed detections"

t_case "a hub without the shared load fails the metric"
mkdir -p "${WORK}/hub/linux/scripts/lib"
cp "${TESTS}/../lib/perf-text.sh" "${TESTS}/../lib/log-bootstrap.sh" "${WORK}/hub/linux/scripts/lib/"
t_assert_eq 1 "$(t_rc bash -c "source '${WORK}/hub/linux/scripts/lib/perf-text.sh' && perf_text_contract")" "exit code"

t_summary
