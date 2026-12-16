#!/usr/bin/env bash
# Fake free space and recorded reclaim calls cover the pre-stage disk gate; no store, sampler or build runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_DIR="${TESTS_DIR}/../01-core"
CHAIN_SH="${TESTS_DIR}/../build-cross-chain.sh"
source "${TESTS_DIR}/test-harness.sh"
source "${CORE_DIR}/disk-guard.sh"
source "${CORE_DIR}/chain-storage.sh"

export CROSS_BUILDKIT_PRUNE=0 CROSS_IMAGE_PRUNE=0
workdir="$(mktemp -d)"
trap 'rm -rf "${workdir}"' EXIT

is_dry_run() { if [ "${DRY_RUN:-0}" = "1" ]; then return 0; fi; return 1; }
log()  { echo "[INFO] $*"; }
warn() { echo "[WARN] $*"; }
err()  { echo "[ERR] $*"; exit 8; }
arch_list_to_words() { echo "${1//,/ }"; }
stage_enabled() { return 0; }
cross_stage_is_per_arch() { if [ "$1" != "base" ]; then return 0; fi; return 1; }
cross_stage_applicable_arches() { arch_list_to_words "${2:-}"; }
cross_stage_tag() { printf 'ghcr.io/x/y:cross-%s%s' "$1" "${2:+-$2}"; }
_chain_status_emit() { printf 'STATUS %s %s\n' "$1" "$2" >> "${workdir}/calls"; }
_disk_guard_protected_slugs() { printf ''; }
_disk_guard_buildkit_fallback() { :; }
_chain_evict_slugs() { :; }
_chain_bc_free_gb() { _disk_guard_free_gb "$1"; }
_chain_num_below() { if [ "$1" -lt "$2" ]; then return 0; fi; return 1; }
_free=0
_disk_guard_free_gb() { printf '%s' "${_free}"; }
_disk_guard_image_store_fallback() {
  printf 'IMAGES %s %s in_flight=%s PROTECTED %s\n' "$1" "$2" "${4:-}" "$(printf '%s' "$3" | tr '\n' ' ')" >> "${workdir}/calls"
  [ -z "${_rescue_to:-}" ] || _free="${_rescue_to}"
}

# shellcheck disable=SC2034  # read by the sourced _disk_guard_stage_tags
CROSS_STAGE_ORDER=(base compiler sdk media android runtime)
export TARGET_ARCHES="arm64"
BUILDKIT_CACHE_DIR="${workdir}/bc"
mkdir -p "${BUILDKIT_CACHE_DIR}"
export XDG_STATE_HOME="${workdir}/state"
_need_tsv="${XDG_STATE_HOME}/kataglyphis/chain-stage-disk-need.tsv"

# <free GB> [VAR=value...]: runs the gate for media after sdk in a subshell.
_gate() {
  local free="$1"; shift
  : > "${workdir}/calls"
  _free="${free}"
  _gate_rc=0
  ( for kv in "$@"; do export "${kv?}"; done; _chain_pre_stage_disk_gate media sdk ) > "${workdir}/gate.txt" 2>&1 || _gate_rc=$?
}

t_case "an unmeasured stage starts, and says it records a peak"
_gate 10
t_assert_eq "0" "${_gate_rc}"
t_assert_grep "${workdir}/gate.txt" 'no measured peak yet'
t_assert_eq "" "$(cat "${workdir}/calls")" "with nothing measured there is nothing to aim at"

t_case "a measured peak makes the gate reclaim to peak plus floor BEFORE the stage"
_disk_guard_stage_need_record "${_need_tsv}" media arm64 86 3
_rescue_to=200 _gate 100
t_assert_eq "0" "${_gate_rc}" "$(cat "${workdir}/gate.txt")"
t_assert_grep "${workdir}/calls" "IMAGES ${BUILDKIT_CACHE_DIR} 123 in_flight=0"
t_assert_grep "${workdir}/calls" 'PROTECTED .*cross-sdk-arm64' "media's parent stays"

t_case "ample free space never reaches a store"
_gate 500
t_assert_eq "0" "${_gate_rc}"
t_assert_eq "" "$(cat "${workdir}/calls")"

t_case "a need that cannot be reached refuses the stage loudly"
_gate 100
t_assert_eq "1" "${_gate_rc}" "starting media at 100G ran the disk to 3G"
t_assert_grep "${workdir}/gate.txt" 'media would run out of disk: 100G free after reclaiming, ~123G needed'

t_case "FORCE_LOW_DISK is the only way past the refusal"
_gate 100 FORCE_LOW_DISK=1
t_assert_eq "0" "${_gate_rc}"
t_assert_grep "${workdir}/gate.txt" 'FORCE_LOW_DISK=1, starting it anyway'

t_case "a dry run and DISK_PREFLIGHT=0 leave the stores alone"
_gate 100 DRY_RUN=1
t_assert_eq "0" "${_gate_rc}"
_gate 100 DISK_PREFLIGHT=0
t_assert_eq "0" "${_gate_rc}"
t_assert_eq "" "$(cat "${workdir}/calls")"

t_case "a refused stage is marked failed and ends the chain"
_free=100
_enter_rc=0
( _chain_stage_enter media sdk ) > "${workdir}/enter.txt" 2>&1 || _enter_rc=$?
t_assert_eq "8" "${_enter_rc}"
t_assert_grep "${workdir}/calls" 'STATUS media failed'
t_assert_no_grep "${workdir}/calls" 'STATUS media running'

t_case "a finished stage records its drop from the monitor's lowest sample"
rm -f "${_need_tsv}"
_free=90
_chain_pre_stage_disk_gate sdk base >/dev/null 2>&1
printf 'epoch,disk_avail_gb\n1,80\n%s,20\n' "$(( _CHAIN_STAGE_T0 + 1 ))" > "${workdir}/resources-gate.csv"
_free=60
LOG_DIR="${workdir}" CROSS_RUN_ID=gate _chain_stage_disk_record sdk
t_assert_eq "70" "$(_disk_guard_stage_need_gb "${_need_tsv}" sdk arm64)" "90G at start, 20G at the low point"

t_case "the build loop enters each stage through the gate and records it after"
_loop="$(sed -n '/^_chain_run_build_loop() {$/,/^}$/p' "${CHAIN_SH}")"
t_assert_eq "_chain_stage_enter,_chain_stage_disk_record,_chain_stage_disk_guard" \
  "$(printf '%s\n' "${_loop}" | grep -oE '_chain_stage_enter|_chain_stage_disk_record|_chain_stage_disk_guard' | paste -sd, -)" \
  "a gate with no call site is inert"

t_summary
