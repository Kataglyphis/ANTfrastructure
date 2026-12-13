#!/usr/bin/env bash
# A SIGSTOPped supervisor cannot hang the run; not covered: a supervisor that exits without an rc, or several stalled jobs at once.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless "setsid (process groups)" command -v setsid

LIB="${TESTS_DIR}/../lib-ordered-jobs.sh"
_WORK="$(mktemp -d)"
_driver=""

# Only a failed run reaches this: the guard kills the groups itself, so this is the safety net.
_kill_groups() {
  [ -z "${_driver}" ] || kill -KILL -- "-${_driver}" 2>/dev/null || true
  t_kill_recorded_groups "${_WORK}"/tmp/ordered-jobs.*/*.pgid "${_WORK}"/tmp/ordered-jobs.*/*.watch
}
trap '_kill_groups; rm -rf "${_WORK}"' EXIT

# A finished child stays a zombie until it is reaped, so a zombie counts as gone.
_alive() {
  local state
  state="$(awk '{print $3}' "/proc/$1/stat" 2>/dev/null)"
  if [ -n "${state}" ] && [ "${state}" != Z ]; then return 0; fi
  return 1
}

mkdir -p "${_WORK}/tmp"
cat > "${_WORK}/driver.sh" <<'DRIVER'
#!/usr/bin/env bash
source "$1"
_OJ_STALL_GRACE=3
OJ_TIMEOUT=2
report() { printf 'report %s rc=%s\n' "$1" "$2" >> "${REPORT_FILE}"; cat "$3" >> "${REPORT_FILE}"; }
oj_add sleep 131
oj_add sleep 131
oj_run 2 report
DRIVER

REPORT="${_WORK}/report.txt"
t_case "a supervisor stopped mid-job is failed by the stall guard and the run ends"
setsid env TMPDIR="${_WORK}/tmp" REPORT_FILE="${REPORT}" bash "${_WORK}/driver.sh" "${LIB}" </dev/null >"${_WORK}/driver.out" 2>&1 &
_driver=$!

_jobs_started() {
  local d
  for d in "${_WORK}"/tmp/ordered-jobs.*; do
    [ -s "${d}/0.pgid" ] && [ -s "${d}/1.pgid" ] && return 0
  done
  return 1
}
_deadline=$((SECONDS + 30))
until _jobs_started; do
  [ "${SECONDS}" -lt "${_deadline}" ] || break
  sleep 0.2
done
_dir="$(ls -d "${_WORK}"/tmp/ordered-jobs.* 2>/dev/null | head -n 1)"
_cmd0="$(cat "${_dir}/0.pgid" 2>/dev/null)"
_sup="$(awk '{print $4}' "/proc/${_cmd0}/stat" 2>/dev/null)"
t_assert_eq 1 "$([ -n "${_sup}" ] && echo 1 || echo 0)" "job 0's supervisor is found from its command"
kill -STOP "${_sup}" 2>/dev/null

_deadline=$((SECONDS + 60))
while _alive "${_driver}" && [ "${SECONDS}" -lt "${_deadline}" ]; do sleep 0.3; done
_hung=0
if _alive "${_driver}"; then _hung=1; fi
_group0="$(kill -0 -- "-${_cmd0}" 2>/dev/null && echo alive || echo gone)"
_kill_groups
wait "${_driver}" 2>/dev/null || true

t_assert_eq 0 "${_hung}" "the run ends although one supervisor is stopped"
t_assert_contains "$(cat "${REPORT}" 2>/dev/null)" "made no progress" "the stopped job says why it was failed"
t_assert_eq 1 "$(grep -Ec '^report 0 rc=[1-9]' "${REPORT}" 2>/dev/null || true)" "the stopped job is reported as failed"
t_assert_eq gone "${_group0}" "the stopped job's command group is gone"
t_summary
