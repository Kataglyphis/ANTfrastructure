#!/usr/bin/env bash
# Extracted chain functions use fake disk measurements and reclaim calls, not real stores, samplers or builds.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CORE="${1:-${TESTS_DIR}/../01-core}"
CHAIN="${2:-${TESTS_DIR}/../build-cross-chain.sh}"
RECEIPT="${3:-}"
[ -z "${RECEIPT}" ] || : > "${RECEIPT}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
cat > "${WORK}/worker.sh" <<'WORKER'
set -uo pipefail
source "$1"
source "$2/disk-guard.sh"
t_source_functions "$2/parallel-loop.sh" parallel_require_child_stop parallel_stop_child_advisory
t_source_functions "$2/cross-stage-build.sh" _cross_salvage_disk_ok
t_source_functions "$3" _chain_disk_watch_start _chain_is_live_other_pid
t_source_functions "$(dirname "$3")/lib-chain-runtime-disk.sh" _chain_runtime_lane_disk_gate _chain_runtime_build_jobs_cap _chain_runtime_build_jobs_fit
kind="$4" threshold="$5" measured="$6" policy="$7" fixture="$8"
_disk_guard_free_gb() { printf 'probe\n' >> "$fixture/probes"; printf '%s' "$measured"; }
log() { printf 'LOG %s\n' "$*"; }
warn() { printf 'WARN %s\n' "$*"; }
err() { printf 'ERR %s\n' "$*"; return 8; }
is_dry_run() { [ "$policy" = dry ]; }
_chain_runtime_lane_need_gb() { printf '%s' "$CROSS_RUNTIME_LANE_GB"; }
_disk_guard_protected_slugs() { printf protected; }
_disk_guard_host_free_gb() { printf '%s' "${HOST_DRIVE_GB:-}"; }
_disk_guard_stage_tags() { printf tags; }
_disk_guard_watch_loop() { printf 'WATCH %s\n' "$*" > "$fixture/watch"; }
_disk_guard_reclaim_begin() { printf 'BEGIN\n'; }
_disk_guard_trim_cache_export() { printf 'TRIM %s\n' "$*"; }
_disk_guard_release_stale_records() { printf 'RELEASE %s\n' "$*"; }
_disk_guard_buildkit_fallback() { printf 'BUILDKIT %s\n' "$*"; }
_disk_guard_image_store_fallback() { printf 'IMAGES %s\n' "$*"; }
_disk_guard_reclaim_record() { printf 'RECORD %s\n' "$*"; }
arch_list_to_words() { printf '%s\n' ${1//,/ }; }
BUILDKIT_CACHE_DIR=cache SALVAGE_MIN_FREE_GB="$threshold" CROSS_RUNTIME_LANE_GB="$threshold" CROSS_DISK_GUARD_GB="$threshold"
DISK_PREFLIGHT=1 CROSS_DISK_WATCH=1 CROSS_DISK_WATCH_SECS=120 CROSS_TRIM_KEEP_SLUGS=3 FORCE_LOW_DISK=0
[ "$policy" != force ] || FORCE_LOW_DISK=1
rc=0
case "$kind" in
  salvage) _cross_salvage_disk_ok cache || rc=$? ;;
  runtime) _chain_runtime_lane_disk_gate || rc=$? ;;
  watch) _chain_disk_watch_start fixture || rc=$?; [ -z "${_CHAIN_DISK_WATCH_PID:-}" ] || wait "$_CHAIN_DISK_WATCH_PID" ;;
esac
printf 'JOBS=%s STATUS=%s\n' "${_CHAIN_RUNTIME_BUILD_JOBS:-unset}" "$rc"
WORKER
for kind in salvage runtime watch; do
  for threshold in invalid 0 10; do
    for measured in '' 5 20; do
      for policy in normal dry force; do
        t_case "${kind} threshold '${threshold}' measurement '${measured}' ${policy}"
        rm -f "${WORK}/probes" "${WORK}/watch"
        out="$(t_run_fixture_worker "${WORK}/worker.sh" "${CORE}" "${CHAIN}" "$kind" "$threshold" "$measured" "$policy" "$WORK" 2>&1)"
        t_record_fixture_receipt "${RECEIPT}" "${kind}/${threshold}/${measured}/${policy}" "${out}"
        expected_status=0
        if [ "$threshold" = 10 ] && [ "$measured" = 5 ]; then
          case "$kind/$policy" in salvage/*) expected_status=1 ;; runtime/normal) expected_status=8 ;; esac
        fi
        t_assert_eq "$expected_status" "${out##*STATUS=}"
        if [ "$kind/$threshold/$measured/$policy" = runtime/10/5/normal ]; then
          t_assert_contains "${out}" $'RELEASE cache 10\nBUILDKIT cache 10'
        fi
        expected_probes=''
        if [ "$threshold" = 10 ] && [ "$kind" != watch ]; then
          expected_probes=probe
          if [ "$kind/$measured/$policy" = runtime/5/normal ]; then expected_probes+=$'\nprobe'; fi
        fi
        actual_probes=''; [ ! -f "${WORK}/probes" ] || actual_probes="$(cat "${WORK}/probes")"
        t_assert_eq "$expected_probes" "$actual_probes"
        expected_watch=''
        if [ "$kind" = watch ] && [ "$threshold" = 10 ] && [ "$policy" != dry ]; then expected_watch="WATCH cache 10 120 protected 3 "; fi
        actual_watch=''; [ ! -f "${WORK}/watch" ] || actual_watch="$(cat "${WORK}/watch")"
        if [ -n "$expected_watch" ]; then t_assert_contains "$actual_watch" "$expected_watch"; else t_assert_eq '' "$actual_watch"; fi
      done
    done
  done
done
# _jobs <measured> <policy> <RUNTIME_BUILD_JOBS> <arches>: the gate's sizing at a need and floor of 10 G each.
_jobs() {
  local out
  out="$(RUNTIME_BUILD_JOBS="$3" TARGET_ARCHES="$4" t_run_fixture_worker "${WORK}/worker.sh" "${CORE}" "${CHAIN}" runtime 10 "$1" "$2" "${WORK}" 2>&1)"
  printf '%s' "${out##*JOBS=}"
}
# <Windows drive GB>: the gate's words at a need of 10 G with 20 G free in the guest.
_gate_with_drive() { HOST_DRIVE_GB="$1" t_run_fixture_worker "${WORK}/worker.sh" "${CORE}" "${CHAIN}" runtime 10 20 normal "${WORK}" 2>&1; }
t_case "the lane gate names a Windows drive with less than the need, and starts: the disk file may hold unused room"
t_assert_contains "$(_gate_with_drive 9)" "the Windows drive below WSL has 9G free and this lane needs ~10G"
t_assert_contains "$(_gate_with_drive 9)" "STATUS=0"
for drive in '' 10; do
  _gate_with_drive "${drive}" > "${WORK}/gate.txt"
  t_assert_no_grep "${WORK}/gate.txt" "Windows drive" "'${drive}': none there, or enough"
done
t_case "RUNTIME_BUILD_JOBS: each build past the first needs another CROSS_DISK_GUARD_GB, so the free space sizes the builds"
t_assert_eq "2 STATUS=0" "$(_jobs 20 normal 3 amd64,arm64,riscv64)" "20 G free: 10 for the lane, 10 for a second build, none left for a third"
t_assert_eq "3 STATUS=0" "$(_jobs 30 normal 3 amd64,arm64,riscv64)"
t_assert_eq "1 STATUS=0" "$(_jobs 20 normal '' amd64,arm64,riscv64)" "unset is one at a time, as before"
t_assert_eq "1 STATUS=0" "$(_jobs 30 normal 9 amd64)" "never more builds than arches"
t_assert_eq "1 STATUS=0" "$(_jobs 5 force 3 amd64,arm64,riscv64)" "FORCE_LOW_DISK builds one at a time"
t_assert_eq "3 STATUS=0" "$(_jobs '' normal 3 amd64,arm64,riscv64)" "no measurement leaves the cap"
t_assert_contains "$(_jobs 5 normal 3 amd64,arm64,riscv64)" "STATUS=8" "short even after the reclaim: refused, as before"
for bad in 0 x -1; do
  t_assert_contains "$(_jobs 30 normal "${bad}" amd64)" "STATUS=2" "RUNTIME_BUILD_JOBS=${bad} is a typo, not a request"
done
t_summary
