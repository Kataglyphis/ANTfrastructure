#!/usr/bin/env bash
# await-green-runs.sh over a stubbed gh that answers the --jq lines; not covered: the jq filter against GitHub's real payload.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
AWAIT="${TESTS_DIR}/../await-green-runs.sh"
mkdir -p "${_work}/bin"
# A commits read answers tip (exit tip.rc); poll n answers poll.<n> (the last one repeats), exit poll.<n>.rc.
cat > "${_work}/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_LOG}"
case "$*" in
  *"/commits/"*) cat "${FIX}/tip" 2>/dev/null; exit "$(cat "${FIX}/tip.rc" 2>/dev/null || echo 0)" ;;
esac
n=$(( $(cat "${FIX}/count" 2>/dev/null || echo 0) + 1 ))
printf '%s' "${n}" > "${FIX}/count"
while [ "${n}" -gt 1 ] && [ ! -e "${FIX}/poll.${n}" ]; do n=$(( n - 1 )); done
cat "${FIX}/poll.${n}" 2>/dev/null
exit "$(cat "${FIX}/poll.${n}.rc" 2>/dev/null || echo 0)"
STUB
chmod +x "${_work}/bin/gh"
# Each read of the clock is an hour later, so a timeout case ends on its second check.
mkdir -p "${_work}/clock"
cat > "${_work}/clock/date" <<'STUB'
#!/usr/bin/env bash
n=$(( $(cat "${FIX}/clock.count" 2>/dev/null || echo 0) + 1 ))
printf '%s' "${n}" > "${FIX}/clock.count"
printf '%s\n' "$(( 1000000 + n * 3600 ))"
STUB
chmod +x "${_work}/clock/date"
declare out rc
_await() {
  : > "${_work}/log"
  : > "${_work}/output"
  out="$(PATH="${EXTRA_PATH:-}${_work}/bin:${PATH}" GH_LOG="${_work}/log" FIX="${_work}" REPO=o/r HEAD_SHA=abc \
    RUN_ID=1 BRANCH=develop GITHUB_OUTPUT="${_work}/output" TIMEOUT_MINUTES="${TIMEOUT:-5}" POLL_SECONDS=0 \
    timeout 30 bash "${AWAIT}" 2>&1)"
  rc=$?
}
# <poll> <id|status|conclusion|name>...: what that poll answers, one run per argument.
_plant() {
  local poll="$1" run
  shift
  rm -f "${_work}/poll.${poll}" "${_work}/poll.${poll}.rc"
  : > "${_work}/poll.${poll}"
  for run in "$@"; do
    IFS="|" read -r id status conclusion name <<<"${run}"
    printf '%s\t%s\t%s\t%s\thttps://x/%s\n' "${id}" "${status}" "${conclusion}" "${name}" "${id}" >> "${_work}/poll.${poll}"
  done
}
_reset() {
  rm -f "${_work}"/poll.* "${_work}/count" "${_work}"/tip* "${_work}/clock.count"
  printf 'abc\n' > "${_work}/tip"
}
_polls() { cat "${_work}/count"; }

t_case "every other run green passes, and the query names the commit's push runs"
_reset
_plant 1 "2|completed|success|lint" "3|completed|skipped|arm64" "4|completed|neutral|audit"
_await
t_assert_eq "0" "${rc}"
t_assert_contains "${out}" "every other push run of abc passed (3)"
t_assert_contains "$(cat "${_work}/log")" "--paginate repos/o/r/actions/runs?head_sha=abc&event=push&per_page=100"
t_assert_contains "$(cat "${_work}/log")" "api repos/o/r/commits/develop --jq .sha"
t_assert_eq "superseded=false" "$(cat "${_work}/output")"

t_case "a newer branch tip supersedes a green commit: exit 0, superseded=true, the tip named"
_reset
printf 'def\n' > "${_work}/tip"
_plant 1 "2|completed|success|lint"
_await
t_assert_eq "0" "${rc}"
t_assert_eq "superseded=true" "$(cat "${_work}/output")"
t_assert_contains "${out}" "::notice title=await-green: superseded::develop is now at def"

t_case "a red commit fails before the tip is read"
_reset
printf 'def\n' > "${_work}/tip"
_plant 1 "2|completed|failure|lint"
_await
t_assert_eq "1" "${rc}"
t_assert_eq "" "$(cat "${_work}/output")"

t_case "an unreadable tip is retried, and three failed reads fail closed"
_reset
_plant 1 "2|completed|success|lint"
printf '1' > "${_work}/tip.rc"
_await
t_assert_eq "1" "${rc}"
t_assert_eq "3" "$(grep -c -F /commits/ "${_work}/log")"
t_assert_contains "${out}" "await-green: tip unreadable"
t_assert_eq "" "$(cat "${_work}/output")"

t_case "a timeout that is not a whole number from 1 to 350 is refused"
for bad in 0 351 1.5 x; do
  _reset
  _plant 1 "2|completed|success|lint"
  TIMEOUT="${bad}" _await
  t_assert_eq "2" "${rc}"
  t_assert_contains "${out}" "await-green: bad timeout"
done
for good in 1 350; do
  _reset
  _plant 1 "2|completed|success|lint"
  TIMEOUT="${good}" _await
  t_assert_eq "0" "${rc}"
done

t_case "one failed run fails and is named"
_reset
_plant 1 "2|completed|success|lint" "3|completed|failure|Linux x64 · build + test"
_await
t_assert_eq "1" "${rc}"
t_assert_contains "${out}" "::error title=await-green: red run::Linux x64 · build + test: failure https://x/3"

t_case "a run still going is waited for, then passes"
_reset
_plant 1 "2|completed|success|lint" "3|in_progress|_|linux-x64"
_plant 2 "2|completed|success|lint" "3|queued|_|linux-x64"
_plant 3 "2|completed|success|lint" "3|completed|success|linux-x64"
_await
t_assert_eq "0" "${rc}"
t_assert_eq "3" "$(_polls)"
t_assert_contains "${out}" "waiting on linux-x64 (in_progress)"

t_case "a run still going is waited for even after another failed"
_reset
_plant 1 "2|completed|failure|lint" "3|in_progress|_|linux-x64"
_plant 2 "2|completed|failure|lint" "3|completed|success|linux-x64"
_await
t_assert_eq "1" "${rc}"
t_assert_eq "2" "$(_polls)"

t_case "cancelled, timed_out, startup_failure, action_required and an unknown conclusion each fail"
for c in cancelled timed_out startup_failure action_required stale; do
  _reset
  _plant 1 "2|completed|success|lint" "3|completed|${c}|web"
  _await
  t_assert_eq "1" "${rc}"
  t_assert_contains "${out}" "web: ${c}"
done

t_case "this run is excluded, whatever its own state"
_reset
_plant 1 "1|in_progress|_|docs" "2|completed|success|lint"
_await
t_assert_eq "0" "${rc}"
t_assert_eq "1" "$(_polls)"

t_case "a commit with no other run passes"
_reset
_plant 1 "1|in_progress|_|docs"
_await
t_assert_eq "0" "${rc}"
t_assert_contains "${out}" "passed (0)"

t_case "a run that never finishes times out and is named"
_reset
_plant 1 "2|in_progress|_|linux-x64"
TIMEOUT=1 EXTRA_PATH="${_work}/clock:" _await
t_assert_eq "1" "${rc}"
t_assert_eq "1" "$(_polls)"
t_assert_contains "${out}" "::error title=await-green: timed out::after 1 min still waiting on linux-x64 (in_progress)"

t_case "a failed read is retried, and three in a row fail"
_reset
_plant 1
printf '1' > "${_work}/poll.1.rc"
_plant 2 "2|completed|success|lint"
_await
t_assert_eq "0" "${rc}"
t_assert_eq "2" "$(_polls)"
_reset
_plant 1
printf '1' > "${_work}/poll.1.rc"
_await
t_assert_eq "1" "${rc}"
t_assert_eq "3" "$(_polls)"
t_assert_contains "${out}" "await-green: runs unreadable"

t_summary
