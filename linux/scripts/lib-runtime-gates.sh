# shellcheck shell=bash
# An arch's final gates run beside the next arch's build. docs/linux-cross-builds.md#each-arch-is-gated-right-after-its-build
[ -n "${_LIB_RUNTIME_GATES_SH_LOADED:-}" ] && return 0
_LIB_RUNTIME_GATES_SH_LOADED=1
# shellcheck source=linux/scripts/lib-runtime-switch.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-runtime-switch.sh"

RUNTIME_GATES_DIR=""
RUNTIME_GATES_PID=""

# Prints early or last. An unknown value is rc 2, so a typo stops a lane at its start.
runtime_gates_mode() {
  runtime_switch_mode RUNTIME_EARLY_GATES 1 early last "gate each arch after its build" "gate after the last build"
}

# <arches>: prints how many of them are gated at once, RUNTIME_GATE_JOBS or all. Anything but a positive integer is rc 2.
runtime_gates_jobs() {
  local jobs="${RUNTIME_GATE_JOBS:-$1}"
  case "${jobs}" in
    ''|0*|*[!0-9]*)
      printf '[ERROR] RUNTIME_GATE_JOBS=%s: expected a positive integer\n' "${jobs}" >&2
      return 2
      ;;
  esac
  [ "${jobs}" -le "$1" ] || jobs="$1"
  printf '%s' "${jobs}"
}

# <arches>: both switches and the list, for a chain that reaches the gates only hours later.
runtime_gates_check() {
  local twice
  runtime_gates_mode >/dev/null || return 2
  runtime_gates_jobs 99 >/dev/null || return 2
  # The verdicts go by arch: a repeated one would pass its second image with the first one's.
  twice="$(arch_list_to_words "$1" | LC_ALL=C sort | uniq -d | xargs)"
  [ -n "${twice}" ] || return 0
  printf '[ERROR] the arch list names %s more than once: %s\n' "${twice}" "$1" >&2
  return 2
}

# <jobs> <gate-pid...>: waits until fewer than <jobs> of these gates live. By pid: a killed gate leaves no file, and the pusher is a child of this shell too.
runtime_gates_slot() {
  local jobs="$1" pid live
  shift
  while :; do
    live=0
    for pid in "$@"; do
      if kill -0 "${pid}" 2>/dev/null; then live=$(( live + 1 )); fi
    done
    [ "${live}" -ge "${jobs}" ] || return 0
    sleep 1
  done
}

# <built-fn> <jobs>: a worker runs <built-fn> <arch> for each built arch, <jobs> at once. Main shell only: a lane's subshell could not stop it.
runtime_gates_start() {
  local mode
  mode="$(runtime_gates_mode)" || return 2
  RUNTIME_GATES_DIR=""
  RUNTIME_GATES_PID=""
  if [ "${mode}" = last ] || [ "${RUNTIME_IMAGE_SMOKE:-1}" != 1 ] || is_dry_run; then return 0; fi
  RUNTIME_GATES_DIR="$(mktemp -d "${TMPDIR:-/tmp}/runtime-early-gates.XXXXXX")" || return 1
  _runtime_gates_loop "$1" "$2" "$$" &
  RUNTIME_GATES_PID=$!
  trap_push runtime_gates_stop
  # Ahead of the other handlers too: a second Ctrl-C ends them halfway, and the gates would run on.
  _EXIT_TRAP_STACK=(runtime_gates_stop "${_EXIT_TRAP_STACK[@]}")
  log "[runtime-gates] worker pid ${RUNTIME_GATES_PID}: each arch is gated while the next one builds (RUNTIME_EARLY_GATES=0 waits for the last build)"
}

# <arch>: its wrapper is built. Without the mark the phases gate it, so a failed write must not fail the build.
runtime_gates_enqueue() {
  [ -z "${RUNTIME_GATES_DIR:-}" ] || : > "${RUNTIME_GATES_DIR}/built.$1" || true
}

# After the last build: from here on no build runs beside a gate, so a red one is final.
runtime_gates_alone() {
  [ -z "${RUNTIME_GATES_DIR:-}" ] || : > "${RUNTIME_GATES_DIR}/alone" || true
}

# The arches queued since the last look.
_runtime_gates_built() {
  find "${RUNTIME_GATES_DIR}" -name 'built.*' 2>/dev/null | sed 's/.*\.//' | sort
}

# <built-fn> <jobs> <owner-pid>: ends once the queue is closed, or with its owner.
_runtime_gates_loop() {
  local closed arch
  local -a gates=()
  while :; do
    # Read before the queue: the last arch may land between the two looks.
    closed=0
    [ ! -e "${RUNTIME_GATES_DIR}/closed" ] || closed=1
    # The pause follows the look, so the last arch's gates start after the lane's mark that no build is left.
    for arch in $(_runtime_gates_built; sleep 1); do
      rm -f "${RUNTIME_GATES_DIR}/built.${arch}"
      runtime_gates_slot "$2" "${gates[@]}"
      "$1" "${arch}" &
      gates+=("$!")
    done
    if [ "${closed}" = 1 ] || ! kill -0 "$3" 2>/dev/null; then break; fi
  done
  [ "${#gates[@]}" -eq 0 ] || wait "${gates[@]}" 2>/dev/null || true
}

# <script> <arch>: where that gate's output goes; the verdict is kept beside it as .ok or .red.
_runtime_gates_file() {
  printf '%s/%s.%s' "${RUNTIME_GATES_DIR}" "$2" "$(basename "$1" .sh)"
}

# <gate-fn> <label> <script> <arch>: prints the gate's output as one block. Red beside a build is no verdict yet: the phase after the loop runs that gate again.
runtime_gates_run() {
  local out beside=1 rc=0
  # Nobody reads a verdict once the lane is gone.
  kill -0 "$$" 2>/dev/null || return 1
  out="$(_runtime_gates_file "$3" "$4")"
  [ ! -e "${RUNTIME_GATES_DIR}/alone" ] || beside=0
  "$@" > "${out}" 2>&1 || rc=$?
  sed -u "s/^/[gate $4] /" "${out}"
  if [ "${rc}" -eq 0 ]; then
    log "[runtime-gates] early $2 $4: passed"
    : > "${out}.ok"
    return 0
  fi
  if [ "${beside}" -eq 1 ]; then
    warn "[runtime-gates] early $2 FAILED for $4 (rc ${rc}); the other arches build on, and it runs once more after the last build"
  else
    warn "[runtime-gates] early $2 FAILED for $4 (rc ${rc})"
    : > "${out}.red"
  fi
  return 1
}

# <script> <arch>: prints ok or red when the worker settled that gate, else nothing.
runtime_gates_verdict() {
  local out word
  [ -n "${RUNTIME_GATES_DIR:-}" ] || return 0
  out="$(_runtime_gates_file "$1" "$2")"
  for word in ok red; do
    if [ -e "${out}.${word}" ]; then printf '%s' "${word}"; fi
  done
}

# After the loop: the arches that are left are gated, then the phases read the verdicts.
runtime_gates_finish() {
  local t0
  [ -n "${RUNTIME_GATES_PID:-}" ] || return 0
  t0="$(date +%s)"
  runtime_gates_alone
  # Without this mark the worker would never end.
  : > "${RUNTIME_GATES_DIR}/closed" || { runtime_gates_stop; return 0; }
  wait "${RUNTIME_GATES_PID}" 2>/dev/null || true
  RUNTIME_GATES_PID=""
  log "[runtime-gates] worker done, waited $(( $(date +%s) - t0 ))s for it after the last build"
}

# <pid>: ends it with all its descendants. Each is frozen before its children are listed, or a gate whose export was just ended would go on to its smoke.
_runtime_gates_end() {
  local kid
  kill -STOP "$1" 2>/dev/null || return 0
  for kid in $(pgrep -P "$1" 2>/dev/null || true); do _runtime_gates_end "${kid}"; done
  { kill -TERM "$1"; kill -CONT "$1"; } 2>/dev/null || true
}

# The lane's exit handler: nobody reads a verdict any more.
runtime_gates_stop() {
  if [ -n "${RUNTIME_GATES_PID:-}" ]; then
    # A signal that ended the sweep halfway would leave the worker frozen.
    ( trap '' HUP INT TERM; _runtime_gates_end "${RUNTIME_GATES_PID}" )
    wait "${RUNTIME_GATES_PID}" 2>/dev/null || true
  fi
  [ -z "${RUNTIME_GATES_DIR:-}" ] || rm -rf "${RUNTIME_GATES_DIR}"
  RUNTIME_GATES_DIR=""
  RUNTIME_GATES_PID=""
}
