#!/usr/bin/env bash
# chain-latest.sh: the plan carries the profile into the command, and a start refuses before it touches systemd (CON-simplicity).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CHAIN="${TESTS_DIR}/../chain-latest.sh"
_out="$(mktemp)"
trap 'rm -f "${_out}"' EXIT

t_case "the plan names the profile's arches, stages and parallelism, and the command that would run"
bash "${CHAIN}" --plan > "${_out}" 2>&1
t_assert_contains "$(cat "${_out}")" "MAX_PARALLEL_ARCHS=3"
t_assert_contains "$(cat "${_out}")" "BUILD_MEM_DIVISOR=6 (min(arches, 3) x PAR_INTRA_STEP_BUDGET"
t_assert_contains "$(cat "${_out}")" "bash linux/scripts/build-cross-chain.sh --target-arches amd64,arm64,riscv64 --parallel-archs --from-stage base --push"
t_assert_contains "$(t_fn_src "${CHAIN}" run_body)" '--from-stage "${CHAIN_FROM_STAGE}" --push' "the unit publishes :latest, so it opts in to the push"

# A start refused by a gate: exit 4 and the gate's message, before any unit is touched.
t_refusal() {
  t_case "$1"
  # A runner below the other default threshold must still reach the gate under test.
  env CHAIN_MIN_FREE_GB=0 CHAIN_MIN_MEM_GB=0 "$2" bash "${CHAIN}" > "${_out}" 2>&1; rc=$?
  t_assert_eq "4" "${rc}"
  t_assert_contains "$(cat "${_out}")" "$3"
}
t_refusal "a start refuses below the disk gate, before any unit is touched" CHAIN_MIN_FREE_GB=999999 "G free is below the 999999G gate; not starting"
t_refusal "a start refuses below the memory gate" CHAIN_MIN_MEM_GB=999999 "G available is below the 999999G gate; not starting"

t_case "an unknown argument is a usage error"
bash "${CHAIN}" --bogus > "${_out}" 2>&1; rc=$?
t_assert_eq "2" "${rc}"

t_summary
