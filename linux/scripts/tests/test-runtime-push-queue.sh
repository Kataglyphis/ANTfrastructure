#!/usr/bin/env bash
# The background wrapper pusher and the parallel runtime gates, with the push stubbed: docs/linux-cross-builds.md#the-wrapper-push-runs-beside-the-next-build; -k knob|queue|errexit|lane|lane_killed|wiring|gates|early|early_edges|early_jobs|early_lane picks cases
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/process-end-fixture.sh"
# test-deps: linux/Dockerfile*
source "${TESTS_DIR}/meet.sh"
SCRIPTS="${TESTS_DIR}/.."
LIB="${SCRIPTS}/lib-runtime-push.sh"
RBF="${SCRIPTS}/01-core/runtime-build-fns.sh"
BRM="${SCRIPTS}/build-runtime-manifest.sh"
BRA="${SCRIPTS}/build-runtime-artifacts.sh"
CHAIN="${SCRIPTS}/build-cross-chain.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# The real EXIT trap stack, so the drain sees the lane's exit code as it does in a lane.
_TRAP="declare -a _EXIT_TRAP_STACK=()"$'\n'"$(t_fn_src "${SCRIPTS}/01-core/build-helpers.sh" trap_push)" || exit 1

# PUSH_GATE=<arch> holds that arch's push until ${W}/release exists (40 s at most); PUSH_FAIL=<arch> fails it.
_STUBS='log() { printf "LOG %s\n" "$*"; }
warn() { printf "WARN %s\n" "$*"; }
is_dry_run() { [ "${DRY_RUN:-0}" = 1 ]; }
runtime_pushes_wrapper_images() { [ "${PUSH_IMAGES:-1}" = 1 ]; }
_hold() { for _ in $(seq 400); do [ -e "${W}/release" ] && break; sleep 0.1; done; }
runtime_push_tag() {
  printf "start %s\n" "$1" >> "${W}/pushes"
  if [ "${1##*-}" = "${PUSH_GATE:-none}" ]; then _hold; fi
  printf "end %s\n" "$1" >> "${W}/pushes"
  [ "${1##*-}" != "${PUSH_FAIL:-none}" ]
}'
# One lane process in a fresh ${W}: the stubs, the trap stack, the real lib, then $1.
_run() {
  rm -rf "${_work}/w"; mkdir -p "${_work}/w"
  printf '%s\n' "set -euo pipefail" "${_STUBS}" "${_TRAP}" "source $(printf '%q' "${LIB}")" "$1" > "${_work}/lane.sh"
  W="${_work}/w" RUNTIME_PUSH_POLL_SECS=1 TMPDIR="${_work}/w" bash "${_work}/lane.sh" 2>&1
}
# The first upload, held open until ${W}/release exists, has started.
_HELD='runtime_push_queue_start
runtime_push_wrapper repo:latest-amd64 amd64
for _ in $(seq 200); do grep -q "start repo:latest-amd64" "${W}/pushes" 2>/dev/null && break; sleep 0.1; done'
_starts_ends() { printf '%s\n' "$1" | grep -E "^(${2:-start|end}) " | tr '\n' ' ' | sed 's/ $//'; }

# The gate loops over a stub gate; GATE_FAIL names the arch whose gate fails, MEET where the gates meet.
_EACH="source $(printf '%q' "${SCRIPTS}/lib-runtime-gates.sh")"
for _fn in _manifest_each_arch _manifest_gates_parallel; do
  _EACH+=$'\n'"$(t_fn_src "${BRM}" "${_fn}")" || exit 1
done
_GATE_STUBS="$(declare -f meet_peers)"'
set -euo pipefail
log() { printf "LOG %s\n" "$*"; }
warn() { printf "WARN %s\n" "$*"; }
arch_list_to_words() { printf "%s\n" "${1:-}" | tr ", " "\n\n"; }
TARGET_ARCHES="${ARCHES:-amd64,arm64,riscv64}"
_manifest_gate_arch() {
  printf "gate-%s line1\n" "$3"
  : > "${TMPDIR}/on.$$.$3"
  [ "$(find "${TMPDIR}" -maxdepth 1 -name "on.$$.*" | wc -l)" -lt 3 ] || echo THREE-AT-ONCE
  [ -z "${MEET:-}" ] || meet_peers "${MEET}" "$3" "${PEERS:-3}" 20 > "${MEET}/said.$3"
  sleep 1
  mv "${TMPDIR}/on.$$.$3" "${TMPDIR}/off.$$.$3"
  printf "gate-%s line2\n" "$3"
  [ "$3" != "${GATE_FAIL:-none}" ]
}'
_gates() {
  printf '%s\n' "${_GATE_STUBS}" "${_EACH}" "$1" > "${_work}/gates.sh"
  TMPDIR="${_work}" bash "${_work}/gates.sh" 2>&1
}
# One content-gate phase; prints its output and EACH-RC=<rc>.
_each() { _gates "${1:-}"$'\n''_manifest_each_arch "content gate" /bin/gate.sh && echo EACH-RC=0 || echo "EACH-RC=$?"'; }
_gate_lines() { printf '%s\n' "$1" | grep '^gate-' | tr '\n' ' ' | sed 's/ $//'; }

# The gate worker of a lane: the real functions over a stub gate script. GATE_RED and GATE_HOLD name an <arch>.<gate>; a held one waits for ${W}/release (40 s at most) in a process of its own, with a later sibling, and passes when that process dies.
_GATE_LANE="${_EACH}"
for _fn in _manifest_gate_arch _manifest_gate_built_arch _manifest_gates_start; do
  _GATE_LANE+=$'\n'"$(t_fn_src "${BRM}" "${_fn}")" || exit 1
done
_GATE_LANE+=$'\n'"$(declare -f meet_peers t_wait_gone)"$'\n'"REPO_ROOT=$(printf '%q' "$(cd "${SCRIPTS}/../.." && pwd)")"'
TARGET_ARCHES=riscv64,amd64
arch_list_to_words() { printf "%s\n" "${1:-}" | tr ", " "\n\n"; }
runtime_wrapper_tag() { printf "repo:latest-%s" "$1"; }
runtime_step_mark() { :; }
_manifest_pull_if_missing() { :; }
warn() { printf "WARN %s\n" "$*"; echo warned >> "${W}/gates"; }
run() {
  local gate held
  [ -f "$2" ] || return 127
  gate="$4.$(basename "$2" .sh)"
  echo "start ${gate}" >> "${W}/gates"
  if [ -n "${MEET:-}" ] && [ ! -e "${W}/meet/said.$4" ]; then meet_peers "${W}/meet" "$4" "${MEET}" 20 > "${W}/meet/said.$4"; fi
  if [ "${gate}" = "${GATE_HOLD:-none}" ]; then
    ( echo "${BASHPID}" > "${W}/held"; echo "held ${gate}" >> "${W}/gates"; _hold ) &
    held=$!
    _hold > /dev/null 2>&1 &
    wait "${held}" || true
  fi
  echo "gate-${gate}"
  echo "why-${gate}" >&2
  echo "end ${gate}" >> "${W}/gates"
  [ "${gate}" != "${GATE_RED:-none}" ] || [ -e "${W}/healed" ]
}
_until() { for _ in $(seq 200); do grep -q -x -e "$1" "${W}/gates" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
_until_ok() { for _ in $(seq 200); do [ "$(runtime_gates_verdict "$1.sh" "$2")" != ok ] || return 0; sleep 0.1; done; return 1; }
_phases() {
  echo PHASES
  _manifest_each_arch "Wrapper content gate" "${REPO_ROOT}/linux/scripts/verify-shipped-wrapper.sh" \
    && _manifest_each_arch "Runtime-image smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-runtime-image.sh" \
    && _manifest_each_arch "Web engine smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-web-engines.sh" \
    && echo PHASES-RC=0 || echo "PHASES-RC=$?"
}'
_gate_lane() { _run "${_GATE_LANE}"$'\n'"$1"; }

# The lane itself: the real _manifest_build_and_smoke over stub builds. It prints INDEX when the index would follow.
_LANE="${_GATE_LANE}"
for _fn in _manifest_build_arch _manifest_gates_finish _manifest_build_and_smoke; do
  _LANE+=$'\n'"$(t_fn_src "${BRM}" "${_fn}")" || exit 1
done
_LANE+='
RUNTIME_IMAGE_SMOKE=1 _BINFMT_ENSURED=1 MAX_PARALLEL_ARCHS=1 PUSH_IMAGES=0
ensure_foreign_binfmt() { :; }
runtime_input_preflight() { :; }
runtime_reuse_pull() { :; }
runtime_step_phase() { shift; "$@"; }
arch_loop_flag_prefix() { :; }
run_parallel_arch_loop() { local fn="$1" arch; shift 3; for arch in "$@"; do "${fn}" "${arch}"; done; }
runtime_wheels_arch_chain() { echo "BUILD $1"; }'
_lane() { _run "${_LANE}"$'\n'"${1:-}"$'\n''_manifest_build_and_smoke; echo INDEX' || true; }
_starts() { printf '%s\n' "$1" | grep -c -e "^start ${2:-}" || true; }

_section_knob() {
t_case "the knob: background by default, 0 is inline, anything else stops the lane"
t_assert_eq "async" "$(_run 'runtime_push_mode')"
t_assert_eq "inline" "$(RUNTIME_ASYNC_PUSH=0 _run 'runtime_push_mode')"
t_assert_contains "$(RUNTIME_ASYNC_PUSH=yes _run 'runtime_push_mode' || true)" "RUNTIME_ASYNC_PUSH=yes: expected 1"
t_assert_eq "2" "$(RUNTIME_ASYNC_PUSH=yes _run 'runtime_push_mode' >/dev/null 2>&1; echo $?)"

t_case "the gate worker's knob: early by default, 0 waits for the last build"
t_assert_eq "early" "$(_gate_lane 'runtime_gates_mode')"
t_assert_eq "last" "$(RUNTIME_EARLY_GATES=0 _gate_lane 'runtime_gates_mode')"

t_case "a chain's start refuses a typo in either gate switch, and an arch that is listed twice"
_check='runtime_gates_check "${TARGET_ARCHES}" && echo RC=0 || echo "RC=$?"'
t_assert_eq "RC=0" "$(_gate_lane "${_check}")"
t_assert_contains "$(RUNTIME_EARLY_GATES=yes _gate_lane "${_check}")" "RC=2"
t_assert_contains "$(RUNTIME_GATE_JOBS=0 _gate_lane "${_check}")" "RC=2"
_out="$(_gate_lane "TARGET_ARCHES=riscv64,amd64,riscv64; ${_check}")"
t_assert_contains "${_out}" "the arch list names riscv64 more than once"
t_assert_contains "${_out}" "RC=2"

t_case "the queue refuses a bad knob before the first build"
_out="$(RUNTIME_ASYNC_PUSH=2 _run 'runtime_push_queue_start && echo "RC=0" || echo "RC=$?"; echo "DIR=[${RUNTIME_PUSH_QUEUE_DIR}]"')"
t_assert_contains "${_out}" "RC=2"
t_assert_contains "${_out}" "DIR=[]"

t_case "no pusher without wrapper pushes, on a dry run, or with RUNTIME_ASYNC_PUSH=0: the push stays inline"
for _env in PUSH_IMAGES=0 DRY_RUN=1 RUNTIME_ASYNC_PUSH=0; do
  _out="$(_run "export ${_env}
runtime_push_queue_start
echo \"DIR=[\${RUNTIME_PUSH_QUEUE_DIR}]\"
runtime_push_wrapper repo:latest-amd64 amd64
cat \"\${W}/pushes\"")"
  t_assert_contains "${_out}" "DIR=[]" "${_env} starts no pusher"
  t_assert_contains "${_out}" "end repo:latest-amd64" "${_env} pushes inline, before the call returns"
done
}

_section_queue() {
# The overlap a chain run must show: arm64 builds while amd64's upload is still streaming.
t_case "a queued push streams while the next arch builds, and the drain waits for it"
_out="$(PUSH_GATE=amd64 _run "${_HELD}"'
grep -q "end repo:latest-amd64" "${W}/pushes" && echo "AMD64-ENDED-EARLY" || echo "BUILD arm64 while amd64 pushes"
runtime_push_wrapper repo:latest-arm64 arm64
touch "${W}/release"
runtime_push_queue_finish; echo "FINISH-RC=$?"
cat "${W}/pushes"')"
t_assert_contains "${_out}" "BUILD arm64 while amd64 pushes" "the enqueue must return before the upload ends"
t_assert_contains "${_out}" "FINISH-RC=0"
t_assert_contains "${_out}" "queue drained: 2 push(es)"
t_assert_eq "start repo:latest-amd64 end repo:latest-amd64 start repo:latest-arm64 end repo:latest-arm64" \
  "$(_starts_ends "${_out}")" "FIFO and one at a time: the first arch built gets the whole uplink"
t_assert_contains "${_out}" "LOG [runtime-push] arch=amd64 start epoch="
t_assert_contains "${_out}" "LOG [runtime-push] arch=arm64 done epoch="

t_case "the pusher holds the arch's push marker while it uploads, and none without the build functions"
_out="$(PUSH_GATE=amd64 _run "$(t_fn_src "${SCRIPTS}/lib-orchestrator.sh" runtime_step_mark)
export RESOURCE_MONITOR_STEP_DIR=\"\${W}/steps\"
${_HELD}"'
echo "WHILE=$(ls "${RESOURCE_MONITOR_STEP_DIR}")"
touch "${W}/release"
runtime_push_queue_finish
echo "AFTER=[$(ls "${RESOURCE_MONITOR_STEP_DIR}")]"')"
t_assert_contains "${_out}" "WHILE=amd64.push"
t_assert_contains "${_out}" "AFTER=[]"
_out="$(_run 'runtime_push_queue_start
runtime_push_wrapper repo:latest-amd64 amd64
runtime_push_queue_finish; echo "FINISH-RC=$?"')"
t_assert_contains "${_out}" "FINISH-RC=0"

# Both land while the held push keeps the pusher from looking, so it sees them together.
t_case "items queued out of order still go oldest first"
_out="$(PUSH_GATE=amd64 _run "${_HELD}"'
printf "repo:latest-riscv64\n" > "${RUNTIME_PUSH_QUEUE_DIR}/.x"
printf "repo:latest-arm64\n" > "${RUNTIME_PUSH_QUEUE_DIR}/.y"
mv "${RUNTIME_PUSH_QUEUE_DIR}/.x" "${RUNTIME_PUSH_QUEUE_DIR}/q.2000000000000000000.riscv64"
mv "${RUNTIME_PUSH_QUEUE_DIR}/.y" "${RUNTIME_PUSH_QUEUE_DIR}/q.1000000000000000000.arm64"
touch "${W}/release"
runtime_push_queue_finish
cat "${W}/pushes"')"
t_assert_eq "start repo:latest-amd64 start repo:latest-arm64 start repo:latest-riscv64" "$(_starts_ends "${_out}" start)"

t_case "an item that lands between the empty read and the close is still pushed"
# The first read is forced empty, as if the enqueue came right after it; the pusher must look again once closed.
_out="$(_run '
mkdir -p "${W}/q"
printf "repo:latest-amd64\n" > "${W}/q/q.1000000000000000000.amd64"
: > "${W}/q/closed"
eval "_real_next() $(declare -f _runtime_push_next | tail -n +2)"
_runtime_push_next() { if [ ! -e "${W}/seen" ]; then : > "${W}/seen"; return 0; fi; _real_next "$@"; }
_runtime_pusher_loop "${W}/q" $$
cat "${W}/pushes"')"
t_assert_contains "${_out}" "end repo:latest-amd64"

t_case "a failed push fails the drain and names the arch; the next arch is still pushed"
_out="$(PUSH_FAIL=amd64 _run '
runtime_push_queue_start
runtime_push_wrapper repo:latest-amd64 amd64
runtime_push_wrapper repo:latest-arm64 arm64
runtime_push_queue_finish && echo "FINISH-RC=0" || echo "FINISH-RC=$?"
cat "${W}/pushes"')"
t_assert_contains "${_out}" "FINISH-RC=1"
t_assert_contains "${_out}" "push FAILED for: amd64(rc=1)"
t_assert_contains "${_out}" "end repo:latest-arm64" "one failed upload must not strand the queue behind it"
t_assert_contains "${_out}" "arch=amd64 done" "the loop survives the failure under errexit"

t_case "the drain is idempotent and a no-op without a queue"
_out="$(_run 'runtime_push_queue_finish; echo "RC1=$?"; runtime_push_queue_start; runtime_push_queue_finish; runtime_push_queue_finish; echo "RC2=$?"')"
t_assert_contains "${_out}" "RC1=0"
t_assert_contains "${_out}" "RC2=0"
t_assert_eq "1" "$(printf '%s\n' "${_out}" | grep -c 'queue drained' || true)"
}

_section_errexit() {
t_case "a failed push does not end the pusher's loop while errexit is live"
_out="$(PUSH_FAIL=amd64 _run '
mkdir -p "${W}/q"
printf "repo:latest-amd64\n" > "${W}/q/q.1000000000000000000.amd64"
printf "repo:latest-arm64\n" > "${W}/q/q.2000000000000000000.arm64"
: > "${W}/q/closed"
_runtime_pusher_loop "${W}/q" $$
cat "${W}/pushes"
echo "RC=$(cat "${W}/q/rc.amd64")"' || true)"
t_assert_contains "${_out}" "end repo:latest-arm64"
t_assert_contains "${_out}" "RC=1"
}

_section_lane() {
t_case "a lane that fails still lets the wrappers it built land"
_out="$(PUSH_GATE=amd64 _run '
runtime_push_queue_start
runtime_push_wrapper repo:latest-amd64 amd64
( sleep 1; touch "${W}/release" ) &
exit 1' || true)"
t_assert_contains "${_out}" "the lane is exiting; the images it built still finish uploading first"
t_assert_contains "${_out}" "arch=amd64 done"
t_assert_contains "${_out}" "queue drained: 1 push(es)"

t_case "an interrupt stops the pusher instead of waiting out the upload"
t_needs "pgrep, which the chain's own reaper needs too" command -v pgrep
if command -v pgrep >/dev/null 2>&1; then
  _t0="$(date +%s)"
  _out="$(PUSH_GATE=amd64 _run "${_HELD}"'
exit 130' || true)"
  t_assert_contains "${_out}" "interrupted (rc 130): stopping the background pusher"
  t_assert_contains "${_out}" "push FAILED for: amd64(rc=none)"

  t_case "a lane that ends first stops the gate nobody will read, and leaves nothing behind"
  _lane_rc=0
  GATE_HOLD=riscv64.verify-shipped-wrapper _gate_lane 'pgrep() { sleep 0.4; command pgrep "$@"; }
_manifest_gates_start
runtime_gates_enqueue riscv64
_until "held riscv64.verify-shipped-wrapper"
exit 7' > /dev/null || _lane_rc=$?
  t_assert_eq "7" "${_lane_rc}" "the lane keeps its own exit code"
  t_assert_ok t_wait_gone "$(cat "${_work}/w/held")" 1
  t_assert_eq "" "$(find "${_work}/w" -name 'runtime-early-gates.*')"
  sleep 1
  t_assert_eq "" "$(grep -e 'smoke' "${_work}/w/gates" || true)" "a stopped content gate starts no smoke, however late its processes are listed"
  t_assert_ok test "$(( $(date +%s) - _t0 ))" -lt 30

  t_case "no gate starts while the stop lists the running ones"
  GATE_HOLD=riscv64.verify-shipped-wrapper _gate_lane 'pgrep() { command pgrep "$@"; if [ ! -e "${W}/listed" ]; then : > "${W}/listed"; sleep 3; fi; }
_manifest_gates_start
runtime_gates_enqueue riscv64
exit 7' > /dev/null || true
  t_assert_fails test -e "${_work}/w/held"
  touch "${_work}/w/release"

  t_case "a gate that is killed frees its slot"
  _out="$(RUNTIME_GATE_JOBS=1 GATE_HOLD=riscv64.verify-shipped-wrapper _gate_lane '
_manifest_gates_start
runtime_gates_enqueue riscv64
_until "held riscv64.verify-shipped-wrapper"
runtime_gates_enqueue amd64
kill -KILL "$(ps -o ppid= -p "$(cat "${W}/held")" | tr -d " ")"
touch "${W}/release"
if _until "start amd64.verify-shipped-wrapper"; then echo AMD64-GATED; fi')"
  t_assert_contains "${_out}" "AMD64-GATED"
fi

t_case "the pusher and the gate worker stop once their owner is gone"
for _loop in '_runtime_pusher_loop "${W}" 999999' 'RUNTIME_GATES_DIR="${W}" _runtime_gates_loop true 2 999999'; do
  _out="$(_gate_lane "${_loop} &"'
p=$!
if t_wait_gone "${p}" 300; then echo GONE; else echo ALIVE; fi
kill "${p}" 2>/dev/null || true')"
  t_assert_contains "${_out}" "GONE" "${_loop}"
done
}

_section_lane_killed() {
t_case "a second signal, in another exit handler or in the stop itself, leaves no gate and no frozen worker"
t_needs "pgrep, which the chain's own reaper needs too" command -v pgrep
for _second in 'trap_push "echo slow >> ${W}/gates; sleep 2"; ( _until slow; kill -TERM $$ ) &' \
  'pgrep() { local me="${BASHPID}"; command pgrep "$@"; if [ ! -e "${W}/listed" ]; then : > "${W}/listed"; kill -TERM $$ $(ps -o ppid= -p "${me}"); sleep 0.5; fi; }'; do
  GATE_HOLD=riscv64.verify-shipped-wrapper _gate_lane 'trap "exit 130" INT TERM
'"${_second}"'
_manifest_gates_start
echo "${RUNTIME_GATES_PID}" > "${W}/worker"
runtime_gates_enqueue riscv64
_until "held riscv64.verify-shipped-wrapper"
exit 7' > /dev/null || true
  t_assert_ok t_wait_gone "$(cat "${_work}/w/held")"
  t_assert_ok t_wait_gone "$(cat "${_work}/w/worker")"
  { kill -KILL "$(cat "${_work}/w/worker")" "$(cat "${_work}/w/held")" || true; } 2>/dev/null
  touch "${_work}/w/release"
done

t_case "a lane that is killed hard takes its gate worker along"
t_assert_orphan_ends "${_work}/w/worker" _gate_lane '_manifest_gates_start
echo "${RUNTIME_GATES_PID}" > "${W}/worker"
kill -KILL $$'

t_case "and no further gate starts for it"
{ GATE_HOLD=riscv64.verify-shipped-wrapper RUNTIME_GATE_JOBS=1 _gate_lane '_manifest_gates_start
echo "${RUNTIME_GATES_PID}" > "${W}/worker"
runtime_gates_enqueue riscv64
_until "held riscv64.verify-shipped-wrapper"
runtime_gates_enqueue amd64
for _ in $(seq 100); do [ -e "${RUNTIME_GATES_DIR}/built.amd64" ] || break; sleep 0.1; done
kill -KILL $$' > /dev/null || true; } 2>/dev/null
touch "${_work}/w/release"
t_assert_ok t_wait_gone "$(cat "${_work}/w/worker")" 300
t_stop_children "$(cat "${_work}/w/worker")"
t_assert_eq "end riscv64.verify-shipped-wrapper" "$(tail -n 1 "${_work}/w/gates")" "the running one still ends by itself"
t_assert_eq "1" "$(_starts "$(cat "${_work}/w/gates")")"
}

_section_wiring() {
# The wiring: the wrapper builds hand their push to the queue, and the index waits for it.
t_case "both wrapper ship steps push through the queue hook, which falls back inline"
for _fn in _runtime_ship_image _runtime_ship_rootfs; do
  _src="$(t_fn_src "${RBF}" "${_fn}")" || exit 1
  t_assert_contains "${_src}" '_runtime_push_wrapper_tag "${tag}" "${arch}" || return 1'
  t_assert_eq "0" "$(printf '%s\n' "${_src}" | grep -c 'runtime_push_tag' || true)" "${_fn} must not push past the queue"
done
_hook="$(t_fn_src "${RBF}" _runtime_push_wrapper_tag)" || exit 1
t_assert_eq "PUSHED x" "$(bash -c 'runtime_push_tag() { echo "PUSHED $1"; }'$'\n'"${_hook}"$'\n''_runtime_push_wrapper_tag x amd64')" \
  "without the lib the hook is the old inline push"

t_case "the manifest lane: gate worker and queue before the loop, verdicts after it, drain before the index"
_build="$(t_fn_src "${BRM}" _manifest_build_and_smoke)" || exit 1
_order="$(printf '%s\n' "${_build}" | grep -E 'runtime_push_queue_start|_manifest_gates_start|run_parallel_arch_loop|_manifest_gates_finish|_manifest_each_arch|runtime_push_queue_finish' \
  | sed 's/^ *//; s/^runtime_step_phase [a-z-]* //; s/ .*//' | tr '\n' ' ')"
t_assert_eq "_manifest_gates_start runtime_push_queue_start run_parallel_arch_loop _manifest_gates_finish _manifest_each_arch _manifest_each_arch _manifest_each_arch runtime_push_queue_finish " "${_order}"
_built="$(t_fn_src "${BRM}" _manifest_build_arch)"$'\n''runtime_gates_enqueue() { echo "gate $1"; }'$'\n''_manifest_build_arch amd64; echo "rc=$?"' || exit 1
t_assert_eq "build amd64 gate amd64 rc=0 " "$(bash -c 'runtime_wheels_arch_chain() { echo "build $1"; }'$'\n'"${_built}" | tr '\n' ' ')"
t_assert_eq "rc=3 " "$(bash -c 'runtime_wheels_arch_chain() { return 3; }'$'\n'"${_built}" | tr '\n' ' ')" "a wrapper that did not build is not gated"
_art="$(t_fn_src "${BRA}" main)" || exit 1
t_assert_contains "${_art}" 'runtime_push_queue_start || exit $?'
t_assert_contains "${_art}" 'runtime_push_queue_finish'
t_assert_contains "$(t_fn_src "${CHAIN}" _chain_validate_knobs)" 'runtime_push_mode >/dev/null || exit 2' \
  "a typo stops the chain at its start, not at the runtime lane hours later"
t_assert_contains "$(t_fn_src "${CHAIN}" _chain_validate_knobs)" 'runtime_gates_check "${TARGET_ARCHES}" || exit 2'
t_assert_contains "$(t_fn_src "${CHAIN}" _chain_runtime_failure_report)" '([runtime-gates] above)' "an arch with another build after it may have been gated early"
t_assert_contains "$(cat "${SCRIPTS}/lib-orchestrator.sh")" 'source "${_LIB_ORCHESTRATOR_DIR}/lib-runtime-push.sh"'
t_assert_contains "$(cat "${SCRIPTS}/lib-orchestrator.sh")" 'source "${_LIB_ORCHESTRATOR_DIR}/lib-runtime-gates.sh"'
t_assert_eq "" "$(grep -ln -e 'lib-runtime-push' -e 'lib-runtime-gates' "${SCRIPTS}"/../Dockerfile* 2>/dev/null || true)" \
  "no image closure holds the libs, so editing them re-keys no stage"
}

_section_gates() {
# A rendezvous, never a wall-clock comparison: a loaded host slows both runs unevenly.
t_case "the gates run side by side, and each arch's output prints whole, in arch order"
mkdir -p "${_work}/meet"
_out="$(MEET="${_work}/meet" _each)"
t_assert_eq "met met met" "$(cat "${_work}/meet"/said.* | tr '\n' ' ' | sed 's/ $//')" "all three gates must be running at once"
t_assert_contains "${_out}" "EACH-RC=0"
t_assert_eq "gate-amd64 line1 gate-amd64 line2 gate-arm64 line1 gate-arm64 line2 gate-riscv64 line1 gate-riscv64 line2" \
  "$(_gate_lines "${_out}")"

t_case "one failing arch fails the phase, names it, and the others still finish"
_out="$(GATE_FAIL=arm64 _each)"
t_assert_contains "${_out}" "EACH-RC=1"
t_assert_contains "${_out}" "content gate FAILED for: arm64"
t_assert_contains "$(_gate_lines "${_out}")" "gate-riscv64 line2"

t_case "RUNTIME_GATE_JOBS=1 gates in turn and stops at the first failure, as before"
_out="$(RUNTIME_GATE_JOBS=1 GATE_FAIL=amd64 _each)"
t_assert_contains "${_out}" "EACH-RC=1"
t_assert_eq "gate-amd64 line1 gate-amd64 line2" "$(_gate_lines "${_out}")" "serial mode stops at the first red arch"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'runtime-gates' || true)" "and prints no parallel framing"

t_case "a bad RUNTIME_GATE_JOBS stops the phase; a cap is clamped to the arch count, and a lower one still gates all"
t_assert_contains "$(RUNTIME_GATE_JOBS=x _each)" "EACH-RC=2"
t_assert_contains "$(RUNTIME_GATE_JOBS=0 _each)" "EACH-RC=2"
t_assert_contains "$(RUNTIME_GATE_JOBS=00 _each)" "EACH-RC=2"
t_assert_contains "$(RUNTIME_GATE_JOBS=9 _each)" "3 arch(es), 3 at a time"
_out="$(RUNTIME_GATE_JOBS=2 _each)"
t_assert_contains "${_out}" "3 arch(es), 2 at a time"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c THREE-AT-ONCE || true)"
t_assert_eq "6 EACH-RC=0" "$(printf '%s\n' "${_out}" | grep -c '^gate-') $(printf '%s\n' "${_out}" | grep EACH-RC)"

t_case "a long-running background job (the pusher) neither holds the gates nor takes one of their slots"
_t0="$(date +%s)"
mkdir -p "${_work}/meet2"
_out="$(ARCHES=amd64,arm64 RUNTIME_GATE_JOBS=2 MEET="${_work}/meet2" PEERS=2 _each 'sleep 40 > /dev/null & _p=$!; trap "kill ${_p}" EXIT')"
t_assert_contains "${_out}" "EACH-RC=0"
t_assert_eq "met met" "$(cat "${_work}/meet2"/said.* | tr '\n' ' ' | sed 's/ $//')"
t_assert_ok test "$(( $(date +%s) - _t0 ))" -lt 40
}

_section_early() {
t_case "an arch is gated while the next one builds, and the phases after the loop take the verdicts over"
_out="$(_gate_lane '
_manifest_gates_start
runtime_gates_enqueue riscv64
_until_ok smoke-web-engines riscv64
echo "AMD64 BUILT"
runtime_gates_enqueue amd64
runtime_gates_finish
_phases
cat "${W}/gates"')"
for _gate in verify-shipped-wrapper smoke-runtime-image smoke-web-engines; do
  t_assert_contains "${_out%%AMD64 BUILT*}" "[gate riscv64] gate-riscv64.${_gate}" "the output is there before the next arch is built"
done
t_assert_contains "${_out#*PHASES}" "Runtime-image smoke: amd64 passed, its output is above"
t_assert_contains "${_out}" "PHASES-RC=0"
t_assert_eq "6" "$(_starts "${_out}")" "a green verdict is kept, never gated a second time"
t_assert_eq "start riscv64.verify-shipped-wrapper start riscv64.smoke-runtime-image start riscv64.smoke-web-engines " \
  "$(printf '%s\n' "${_out}" | grep '^start riscv64' | tr '\n' ' ')" "the content gate before the smoke"

t_case "a red gate shows its output at once, skips that arch's smoke, and the phase after the loop decides again"
_red='
_manifest_gates_start
runtime_gates_enqueue riscv64
_until warned
echo "AMD64 BUILT"
runtime_gates_enqueue amd64
runtime_gates_finish
'
_out="$(GATE_RED=riscv64.verify-shipped-wrapper _gate_lane "${_red}"'_phases
cat "${W}/gates"')"
t_assert_contains "${_out%%AMD64 BUILT*}" "[gate riscv64] gate-riscv64.verify-shipped-wrapper" "the output is there before the next arch is built"
t_assert_contains "${_out%%AMD64 BUILT*}" "[gate riscv64] why-riscv64.verify-shipped-wrapper" "a gate says why on stderr"
t_assert_contains "${_out%%AMD64 BUILT*}" "early Wrapper content gate FAILED for riscv64 (rc 1)"
t_assert_contains "${_out}" "PHASES-RC=1" "red twice is red"
t_assert_eq "2 0 1" "$(_starts "${_out}" riscv64.verify) $(_starts "${_out}" riscv64.smoke-runtime) $(_starts "${_out}" amd64.smoke-runtime)" \
  "one more try, no smoke of a stale wrapper, and the next arch gated all the same"
_out="$(GATE_RED=riscv64.verify-shipped-wrapper _gate_lane "${_red}"'touch "${W}/healed"
_phases
cat "${W}/gates"')"
t_assert_contains "${_out}" "PHASES-RC=0" "a gate that was red only beside a build passes without one"
t_assert_eq "1" "$(_starts "${_out}" riscv64.smoke-runtime)" "and its smoke runs then"

t_case "the last arch has no build beside it, so its red gate stays red after one run"
_out="$(GATE_RED=amd64.verify-shipped-wrapper _gate_lane '
eval "_real_built() $(declare -f _runtime_gates_built | tail -n +2)"
_runtime_gates_built() {
  local seen; seen="$(_real_built)"; printf "%s\n" "${seen}"
  if [ "${seen}" = amd64 ]; then sleep() { echo paused >> "${W}/gates"; for _ in $(seq 200); do [ ! -e "${RUNTIME_GATES_DIR}/closed" ] || return 0; command sleep 0.1; done; }; fi
}
_manifest_gates_start
runtime_gates_enqueue riscv64
_until_ok smoke-runtime-image riscv64
runtime_gates_enqueue amd64
_until "paused\|start amd64.verify-shipped-wrapper"
runtime_gates_finish
_phases
cat "${W}/gates"')"
t_assert_contains "${_out}" "PHASES-RC=1"
t_assert_contains "${_out#*PHASES}" "Wrapper content gate: amd64 FAILED, its output is above"
t_assert_eq "1" "$(_starts "${_out}" amd64)"

}

_section_early_edges() {
t_case "a mark that cannot be written leaves the arch to the phases"
_out="$(_gate_lane '
( for _ in $(seq 150); do sleep 0.1; done; kill -KILL $$ ) > /dev/null 2>&1 &
trap_push "kill $!"
_manifest_gates_start
mv "${RUNTIME_GATES_DIR}" "${W}/moved"
runtime_gates_enqueue riscv64
runtime_gates_finish
_phases
cat "${W}/gates"')"
t_assert_contains "${_out}" "PHASES-RC=0"
t_assert_eq "6" "$(_starts "${_out#*PHASES}")"

t_case "an arch that lands between the look at the queue and the close is still gated"
_out="$(_gate_lane '
mkdir -p "${W}/g"
RUNTIME_GATES_DIR="${W}/g"
eval "_real_built() $(declare -f _runtime_gates_built | tail -n +2)"
_runtime_gates_built() { _real_built; if [ ! -e "${W}/seen" ]; then : > "${W}/seen"; runtime_gates_enqueue amd64; : > "${W}/g/closed"; fi; }
_runtime_gates_loop _manifest_gate_built_arch 2 $$
cat "${W}/gates"')"
t_assert_eq "3" "$(_starts "${_out}" amd64)"

t_case "without the worker the phases gate every arch"
for _env in RUNTIME_EARLY_GATES=0 DRY_RUN=1; do
  _out="$(_gate_lane "export ${_env}
_manifest_gates_start
echo \"DIR=[\${RUNTIME_GATES_DIR}]\"
runtime_gates_enqueue riscv64
runtime_gates_finish
_phases
cat \"\${W}/gates\"")"
  t_assert_contains "${_out}" "DIR=[]" "${_env} starts no worker"
  t_assert_eq "6" "$(_starts "${_out#*PHASES}")" "${_env} leaves every gate to the phases"
done
}

_section_early_jobs() {
t_case "the worker gates every built arch at once"
_out="$(MEET=3 _gate_lane '
mkdir -p "${W}/meet"
_manifest_gates_start
for arch in riscv64 amd64 arm64; do runtime_gates_enqueue "${arch}"; done
runtime_gates_finish
cat "${W}/meet"/said.*')"
t_assert_eq "3" "$(printf '%s\n' "${_out}" | grep -c -x met || true)"

t_case "RUNTIME_GATE_JOBS caps the worker, and the lane's own job (the pusher) does not count"
_out="$(RUNTIME_GATE_JOBS=1 GATE_HOLD=riscv64.verify-shipped-wrapper _gate_lane 'sleep 40 > /dev/null & trap_push "kill $!"
_manifest_gates_start
runtime_gates_enqueue riscv64
_until "held riscv64.verify-shipped-wrapper"
runtime_gates_enqueue amd64
sleep 3
grep -q "start amd64" "${W}/gates" && echo AMD64-BESIDE || echo AMD64-WAITS
touch "${W}/release"
runtime_gates_finish
cat "${W}/gates"')"
t_assert_contains "${_out}" "AMD64-WAITS"
t_assert_eq "6" "$(_starts "${_out}")"

t_case "a bad knob or a repeated arch stops the lane before its first build"
_out="$(RUNTIME_GATE_JOBS=0 _gate_lane '_manifest_gates_start && echo RC=0 || echo "RC=$?"; echo "DIR=[${RUNTIME_GATES_DIR}]"')"
t_assert_contains "${_out}" "RC=2"
t_assert_contains "${_out}" "DIR=[]"
for _start in _manifest_gates_start 'runtime_gates_start true 1'; do
  _out="$(RUNTIME_EARLY_GATES=yes _gate_lane "${_start}"' && echo RC=0 || echo "RC=$?"')"
  t_assert_contains "${_out}" "RUNTIME_EARLY_GATES=yes: expected 1"
  t_assert_contains "${_out}" "RC=2"
done
t_assert_contains "$(_gate_lane 'TARGET_ARCHES=amd64,amd64; _manifest_gates_start && echo RC=0 || echo "RC=$?"')" "RC=2"
}

_section_early_lane() {
t_case "the lane gates the first arch while the second one builds, each gate once"
_out="$(_lane 'runtime_wheels_arch_chain() { [ "$1" != amd64 ] || _until_ok smoke-web-engines riscv64; }')"
t_assert_contains "${_out}" "INDEX"
t_assert_eq "6" "$(_starts "$(cat "${_work}/w/gates")")"

t_case "a red gate stops the lane before the index, whichever gate it is"
for _gate in verify-shipped-wrapper smoke-runtime-image smoke-web-engines; do
  t_assert_eq "0" "$(GATE_RED="riscv64.${_gate}" _lane | grep -c -x INDEX || true)" "${_gate}"
done

t_case "a failed build ends the running gates before the lane waits for its uploads"
_lane 'PUSH_IMAGES=1 PUSH_GATE=riscv64 GATE_HOLD=riscv64.verify-shipped-wrapper
runtime_wheels_arch_chain() {
  if [ "$1" = riscv64 ]; then runtime_push_wrapper repo:latest-riscv64 riscv64; return; fi
  _until "held riscv64.verify-shipped-wrapper"
  ( if t_wait_gone "$(cat "${W}/held")"; then echo "gate ended first" >> "${W}/gates"; fi
    touch "${W}/release" ) &
  return 1
}' > /dev/null
t_assert_eq "1" "$(grep -c -x 'gate ended first' "${_work}/w/gates")"
t_assert_eq "end repo:latest-riscv64" "$(tail -n 1 "${_work}/w/pushes")" "and the upload still lands"

t_case "RUNTIME_IMAGE_SMOKE=0 gates nothing"
t_assert_contains "$(_lane 'RUNTIME_IMAGE_SMOKE=0')" "INDEX"
t_assert_fails test -e "${_work}/w/gates"

t_case "a bad RUNTIME_GATE_JOBS stops the lane before its first build"
t_assert_eq "0" "$(RUNTIME_GATE_JOBS=0 _lane | grep -c '^BUILD' || true)"

t_case "a reused child is pulled first, then gated beside the last built arch, each gate once"
_reused='TARGET_ARCHES=riscv64 RUNTIME_INDEX_ARCHES=riscv64,amd64 RUNTIME_REUSED_REFS="amd64 repo:latest-amd64@sha256:1"
runtime_reuse_pull() { echo pulled >> "${W}/gates"; }'
MEET=2 _lane "${_reused}"$'\n''mkdir -p "${W}/meet"' > /dev/null
t_assert_eq "met met" "$(cat "${_work}/w/meet"/said.* | tr '\n' ' ' | sed 's/ $//')"
t_assert_eq "3 3" "$(_starts "$(cat "${_work}/w/gates")" amd64) $(_starts "$(cat "${_work}/w/gates")" riscv64)"
t_assert_eq "pulled" "$(grep -x -e pulled -e "start amd64.*" "${_work}/w/gates" | head -n 1)" "the gates read the pulled bytes"

t_case "the last built arch is alone while the reused ones are pulled, so its red gate is final"
_out="$(GATE_RED=riscv64.verify-shipped-wrapper _lane "${_reused/echo pulled/_until warned; echo pulled}")"
t_assert_contains "${_out}" "Wrapper content gate: riscv64 FAILED, its output is above"
t_assert_eq "1" "$(_starts "$(cat "${_work}/w/gates")" riscv64)"

t_case "a pull that fails stops the lane before the index"
t_assert_eq "0" "$(_lane "${_reused/echo pulled/return 1; echo pulled}" | grep -c -x INDEX || true)"

t_case "without the worker a reused child gets every gate from the phases"
RUNTIME_EARLY_GATES=0 _lane "${_reused}" > /dev/null
t_assert_eq "3" "$(_starts "$(cat "${_work}/w/gates")" amd64)"

t_case "without the worker every content gate starts before any smoke"
RUNTIME_EARLY_GATES=0 _lane > /dev/null
t_assert_eq "verify-shipped-wrapper verify-shipped-wrapper smoke-runtime-image smoke-runtime-image smoke-web-engines smoke-web-engines " \
  "$(sed -n 's/^start [a-z0-9]*\.//p' "${_work}/w/gates" | tr '\n' ' ')"
}

t_sections _section_knob _section_queue _section_errexit _section_lane _section_lane_killed _section_wiring _section_gates _section_early _section_early_edges _section_early_jobs _section_early_lane -- "$@"
t_summary
