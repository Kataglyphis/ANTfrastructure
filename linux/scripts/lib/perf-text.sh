#!/usr/bin/env bash
# Sourced by a consumer's perf-host.sh: a text metric is the median of fresh CLI runs, since one fresh process is noisy. docs/fleet-health.md#perf-host
[ -n "${_PERF_TEXT_LOADED:-}" ] && return 0
_PERF_TEXT_LOADED=1
# shellcheck source=log-bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/log-bootstrap.sh"

# perf_text_contract: sets PERF_TEXT_PROMPT, _TOKENS, _REPLIES, _CHATS and the array PERF_TEXT_FOLLOW_UPS to the load every repository times.
perf_text_contract() {
  local values
  values="$(python3 -I -c 'import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    text = json.load(fh)["text"]
rows = [text["max_new_tokens"], text["timed_replies"], text["timed_chats"], text["prompt"], *text["follow_ups"]]
sys.stdout.buffer.write("\n".join(map(str, rows)).encode())' "$(dirname "${BASH_SOURCE[0]}")/../../../shared/contracts/perf-host.json")" || return 1
  # shellcheck disable=SC2034 # the consumer's perf-host.sh reads them.
  { read -r PERF_TEXT_TOKENS; read -r PERF_TEXT_REPLIES; read -r PERF_TEXT_CHATS; read -r PERF_TEXT_PROMPT; mapfile -t PERF_TEXT_FOLLOW_UPS; } <<< "${values}"
}

# The line the family's text CLIs print to stderr; anything after the rate, such as `, finish eos`, is ignored.
_PERF_TEXT_LINE='s/^[0-9]+ tokens, ([0-9.eE+-]+) ms to the first, ([0-9.eE+-]+) tokens\/s(,.*)?$/\1 \2/p'

# _perf_text_middle VALUE...: the median, the lower middle one for an even count.
_perf_text_middle() { printf '%s\n' "$@" | sort -g | sed -n "$((($# + 1) / 2))p"; }

# perf_text_median RUNS COMMAND...: prints {"ttft_ms": ..., "decode_tok_s": ...}; a failed run or one with no figures fails it.
perf_text_median() {
  local runs="${1:-}" run line ttfts=() rates=()
  [[ "${runs}" =~ ^[1-9][0-9]*$ && $# -gt 1 ]] || { printf 'usage: perf_text_median RUNS COMMAND...\n' >&2; return 2; }
  shift
  for ((run = 1; run <= runs; run++)); do
    # pipefail here: a crashed CLI whose last figure line came out must not count as a run.
    line="$(set -o pipefail; "$@" 2>&1 >/dev/null | sed -nE "${_PERF_TEXT_LINE}" | tail -1)" ||
      { printf 'perf_text_median: run %d of %d failed: %s\n' "${run}" "${runs}" "$1" >&2; return 1; }
    [ -n "${line}" ] ||
      { printf 'perf_text_median: run %d of %d printed no "<n> tokens, <ms> ms to the first, <rate> tokens/s" line\n' "${run}" "${runs}" >&2; return 1; }
    ttfts+=("${line% *}")
    rates+=("${line#* }")
  done
  printf '{"ttft_ms": %s, "decode_tok_s": %s}\n' "$(_perf_text_middle "${ttfts[@]}")" "$(_perf_text_middle "${rates[@]}")"
}
