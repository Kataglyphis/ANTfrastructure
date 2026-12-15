#!/usr/bin/env bash
# Real fixture processes pin which argv counts as a running build; it does not cover processes of another uid.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/../01-core/disk-guard.sh"

work="$(mktemp -d)"
_pids=()
_cleanup() { t_stop_children "${_pids[@]}"; rm -rf "${work}"; }
trap _cleanup EXIT
mkdir -p "${work}/stub"
printf '#!/usr/bin/env bash\nsleep 20\n' > "${work}/stub/build-cross-chain.sh"
export CROSS_CHAIN_PIDFILE="${work}/chain.pid"

# spawn <argv...>: a fixture that ends on its own; sets pid and waits until its argv is in /proc.
spawn() {
  "$@" &
  pid=$!
  _pids+=("${pid}")
  local _
  for _ in $(seq 1 50); do
    if tr '\0' ' ' < "/proc/${pid}/cmdline" 2>/dev/null | grep -q -e 'build-cross-chain'; then return 0; fi
    sleep 0.1
  done
  return 0
}

verdict() { if _disk_guard_pid_is_build "$1"; then echo build; else echo other; fi; }
argv_verdict() { if _disk_guard_build_argv "$@"; then echo build; else echo other; fi; }

t_case "a real build-cross-chain.sh run by bash counts"
spawn bash "${work}/stub/build-cross-chain.sh"
real="${pid}"
t_assert_eq build "$(verdict "${real}")" "bash <dir>/build-cross-chain.sh is the chain"

t_case "a bash -c string that only names the chain does not count"
spawn bash -c ": linux/scripts/build-cross-chain.sh --target-arches amd64; sleep 20; true"
t_assert_eq other "$(verdict "${pid}")" "text inside -c is not a running chain"

t_case "a long argument list that names the chain does not count"
spawn bash -c 'sleep 20; true' shellcheck linux/scripts/build-cross-chain.sh linux/scripts/build-cross-stage.sh
t_assert_eq other "$(verdict "${pid}")" "an argument after the program is not the program"

t_case "the argv rules"
t_assert_eq build "$(argv_verdict /usr/bin/env bash -o pipefail linux/scripts/build-cross-stage.sh --x)"
t_assert_eq build "$(argv_verdict bash -eu /opt/build-runtime-manifest.sh)"
t_assert_eq other "$(argv_verdict bash -ec 'bash build-cross-chain.sh')"
t_assert_eq other "$(argv_verdict shellcheck build-cross-chain.sh)"
t_assert_eq build "$(argv_verdict /usr/local/bin/buildctl --addr=unix:///x build --frontend=dockerfile.v0)"
t_assert_eq other "$(argv_verdict buildctl du --verbose)"
t_assert_eq build "$(argv_verdict nerdctl.gomodjail build -t x .)"
t_assert_eq other "$(argv_verdict nerdctl ps -q)"
t_assert_eq other "$(argv_verdict grep -e 'buildctl build')"

t_case "a live chain pidfile counts, a stale one does not"
printf '%s\n' "${real}" > "${CROSS_CHAIN_PIDFILE}"
t_assert_eq "${real}" "$(_disk_guard_chain_pidfile_pid)"
bash -c 'exit 0' &
dead=$!
wait "${dead}"
printf '%s\n' "${dead}" > "${CROSS_CHAIN_PIDFILE}"
t_assert_eq "" "$(_disk_guard_chain_pidfile_pid)" "a dead pid is a stale pidfile"
printf 'garbage\n' > "${CROSS_CHAIN_PIDFILE}"
t_assert_eq "" "$(_disk_guard_chain_pidfile_pid)" "a garbage file names no pid"

t_case "the process list keeps only real builds"
fake_pids=("${real}" "${pid}" "$$")
pgrep() { if [ "${#fake_pids[@]}" -gt 0 ]; then printf '%s\n' "${fake_pids[@]}"; fi; }
rm -f "${CROSS_CHAIN_PIDFILE}"
out="$(_disk_guard_build_procs)"
t_assert_contains "${out}" "process ${real} bash ${work}/stub/build-cross-chain.sh"
t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -c -e '^process ')" "only the real chain is listed"
printf '%s\n' "${real}" > "${CROSS_CHAIN_PIDFILE}"
out="$(_disk_guard_build_procs)"
t_assert_eq "process ${real} (live chain pidfile)" "${out}" "the pidfile names the chain once"
fake_pids=()
printf '%s\n' "$$" > "${CROSS_CHAIN_PIDFILE}"
t_assert_eq "" "$(_disk_guard_build_procs)" "the caller's own chain is not in its way"
unset -f pgrep

t_case "a missing chain-lifecycle.sh counts as busy"
out="$(unset -f cross_chain_pidfile_path; _DISK_GUARD_DIR="${work}/none" _disk_guard_build_procs 2>&1)"
t_assert_contains "${out}" "pidfile: chain-lifecycle.sh not found"

t_summary
