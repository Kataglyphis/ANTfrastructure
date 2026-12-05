#!/usr/bin/env bash
# The wrapper's arguments, exit codes and log pointer, against a stub fleet run.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${here}/test-harness.sh"

WORK="$(t_mktemp -d)"
family="${WORK}/family"
hub="${family}/ANTfrastructure"
mkdir -p "${hub}/linux/scripts"
cp "${here}/../renovate-scheduled-report.sh" "${hub}/linux/scripts/"
cat > "${hub}/linux/scripts/renovate-fleet.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$(dirname "$0")/args.txt"
exit "$(cat "$(dirname "$0")/rc.txt")"
STUB

# Runs the wrapper from another directory with the stub's exit code $1; sets RC and OUT.
_report() {
  printf '%s\n' "$1" > "${hub}/linux/scripts/rc.txt"
  OUT="$(cd / && bash "${hub}/linux/scripts/renovate-scheduled-report.sh" 2>&1)"
  RC=$?
}

t_case "(W1) a clean report exits 0, covers the parent of the hub, and never applies"
_report 0
t_assert_eq "0" "${RC}" "nothing waiting is a healthy report"
ARGS="$(cat "${hub}/linux/scripts/args.txt")"
t_assert_contains "${ARGS}" "--github-owned --checkout-dir ${family} --timeout 1800" \
  "the fleet covers the parent of the hub, with a 1800 s budget per repo"
t_assert_eq "0" "$(printf '%s' "${ARGS}" | grep -c -- '--apply')" "the scheduled run never passes --apply"

t_case "(W2) an update waiting (exit 2) is a healthy report too"
_report 2
t_assert_eq "0" "${RC}" "exit 2 means every repo completed and an update is waiting"

t_case "(W3) a repo that could not finish (exit 1) fails the task"
_report 1
t_assert_eq "1" "${RC}" "a run that did not complete must not look green"

t_case "(W4) any other code, such as an interrupted run (143), fails the task"
_report 143
t_assert_eq "1" "${RC}" "only 0 and 2 are healthy"

t_case "(W5) the log lands in logs/, the latest link names it, and the output points at it"
_report 0
LATEST="$(readlink "${hub}/logs/renovate-fleet-latest.log")"
t_assert_contains "${LATEST}" "renovate-fleet-" "the link names a timestamped log"
t_assert_eq "1" "$([ -f "${hub}/logs/${LATEST}" ] && echo 1 || echo 0)" "and that log exists"
t_assert_contains "${OUT}" "renovate-fleet rc=0 log=${hub}/logs/${LATEST}" "the output names the log the link points at"

t_summary
