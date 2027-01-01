#!/usr/bin/env bash
# This checks runner verdicts and scheduling, not the coverage of individual suites.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# A mutant of the runner would otherwise leave its root in the real TMPDIR.
t_private_tmpdir

_WORK="$(mktemp -d)"
trap 'rm -rf "${_WORK}"' EXIT
mkdir -p "${_WORK}/tests"
cp "${TESTS_DIR}/test-harness.sh" "${TESTS_DIR}/run-tests.sh" "${TESTS_DIR}/meet.sh" "${_WORK}/tests/"
cp "${TESTS_DIR}/../lib-ordered-jobs.sh" "${_WORK}/"

# _suite <name> <peers> <assertion>: a fixture suite that, given peers, waits for them under ${MEET} (MEET_SECS) and says met or alone.
_suite() {
  printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\nsource "$(dirname "$0")/meet.sh"\n[ %s = 0 ] || meet_peers "${MEET}" %s %s "${MEET_SECS}" >> "${MEET}/said"\nt_case one\n%s\nt_assert_ok true\nt_summary\n' \
    "$2" "$1" "$2" "$3" > "${_WORK}/tests/$1"
}
# _runner [VAR=VAL...]: rc and what the peers said, one per line, then the output of the copied runner.
_runner() {
  local out rc bound=120
  if [ "${1:-}" = --timeout ]; then bound="$2"; shift 2; fi
  rm -rf "${_WORK}/meet"; mkdir -p "${_WORK}/meet"; : > "${_WORK}/meet/said"
  # A runner that never ends is a verdict too: rc 124.
  out="$(env -u RUN_TESTS_JOBS MEET="${_WORK}/meet" MEET_SECS=20 "$@" timeout "$bound" bash "${_WORK}/tests/run-tests.sh" 2>&1)"; rc=$?
  printf 'RC=%s\nSAID=%s\n%s\n' "${rc}" "$(sort "${_WORK}/meet/said" | tr '\n' ' ' | sed 's/ $//')" "${out}"
}
_blocks() { printf '%s\n' "$1" | sed -n 's/^== \(.*\) ==$/\1/p' | tr '\n' ' ' | sed 's/ $//'; }
_said() { printf '%s\n' "$1" | sed -n 's/^SAID=//p'; }

t_case "no discovered suites fail instead of reporting success"
empty="$(_runner RUN_TESTS_JOBS=1)"
t_assert_contains "${empty}" "RC=1"
t_assert_contains "${empty}" "No linux script test suites ran successfully (discovered: 0, skipped: 0)"

mkdir -p "${_WORK}/fakebin"
printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\n" "${TEST_RUNNER_UNAME:?}"' > "${_WORK}/fakebin/uname"
chmod +x "${_WORK}/fakebin/uname"
printf '%s\n' '#!/usr/bin/env bash' 'exit 77' > "${_WORK}/tests/test-skipped.sh"

t_case "all permitted Git Bash skips fail when no suite runs"
all_skipped="$(_runner PATH="${_WORK}/fakebin:${PATH}" TEST_RUNNER_UNAME=MINGW64_NT RUN_TESTS_JOBS=1)"
t_assert_contains "${all_skipped}" "RC=1"
t_assert_contains "${all_skipped}" "No linux script test suites ran successfully (discovered: 1, skipped: 1)"
t_assert_contains "${all_skipped}" "skipped on this host: test-skipped.sh"

t_case "a permitted skip alongside a passing suite stays green"
_suite test-pass.sh 0 't_assert_ok true'
mixed="$(_runner PATH="${_WORK}/fakebin:${PATH}" TEST_RUNNER_UNAME=MINGW64_NT RUN_TESTS_JOBS=1)"
t_assert_contains "${mixed}" "RC=0"
t_assert_contains "${mixed}" "skipped on this host: test-skipped.sh"
t_assert_contains "${mixed}" "All linux script test suites passed (1 suites, 2 assertions)."

t_case "Linux still treats a suite exit 77 as a failure"
linux_skip="$(_runner PATH="${_WORK}/fakebin:${PATH}" TEST_RUNNER_UNAME=Linux RUN_TESTS_JOBS=1)"
t_assert_contains "${linux_skip}" "RC=1"
t_assert_contains "${linux_skip}" "1 suite(s) failed: test-skipped.sh"
rm -f "${_WORK}/tests/test-pass.sh" "${_WORK}/tests/test-skipped.sh"

# a and c wait for each other, so b ends first: completion order differs from name order (a, b, c).
_suite test-a.sh 2 't_assert_ok true'
_suite test-b.sh 0 't_assert_ok false'
_suite test-c.sh 2 't_assert_ok true'

# A rendezvous, never a wall-clock comparison: a loaded host slows both runs unevenly.
t_case "RUN_TESTS_JOBS=1 runs them in turn"
# a waits 5 s: long enough that a c started beside it would be met, so an uncapped runner says met met.
ser="$(_runner RUN_TESTS_JOBS=1 MEET_SECS=5)"
t_assert_eq "alone met" "$(_said "${ser}")" "in turn, a ends before c starts"

t_case "side by side, the blocks still print in name order and a red suite fails the run"
par="$(_runner RUN_TESTS_JOBS=3)"
t_assert_contains "${par}" "RC=1"
t_assert_eq "test-a.sh test-b.sh test-c.sh" "$(_blocks "${par}")"
t_assert_contains "${par}" "1 suite(s) failed: test-b.sh"
t_assert_eq "met met" "$(_said "${par}")"
t_assert_eq "$(printf '%s\n' "${ser}" | sed 1,2d)" "$(printf '%s\n' "${par}" | sed 1,2d)" "the report must not depend on the job count"

t_case "the default runs one suite per CPU despite the outer runner cap"
t_needs "a second CPU" test "$(nproc 2>/dev/null || echo 1)" -ge 2
for _inherited_jobs in 1 invalid; do
  t_assert_eq "met met" "$(_said "$(RUN_TESTS_JOBS="${_inherited_jobs}" _runner)")" "outer cap ${_inherited_jobs} must not select the fixture default"
done

t_case "the totals add up across suites that finished out of order"
_suite test-b.sh 0 't_assert_ok true'
out="$(_runner RUN_TESTS_JOBS=2)"
t_assert_contains "${out}" "RC=0"
t_assert_contains "${out}" "All linux script test suites passed (3 suites, 6 assertions)."

t_case "a suite still receives SIGINT, which a background job would ignore"
mv "${_WORK}/tests/test-a.sh" "${_WORK}/tests/test-a.off"
mv "${_WORK}/tests/test-c.sh" "${_WORK}/tests/test-c.off"
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\nt_case int\ntrap "t_assert_ok true; t_summary" INT\nkill -INT $$\nsleep 3\nt_assert_ok false\nt_summary\n' \
  > "${_WORK}/tests/test-b.sh"
t_assert_contains "$(_runner RUN_TESTS_JOBS=2)" "RC=0"

t_case "a suite that leaves a file in its TMPDIR fails by name, and its neighbour stays green"
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\nt_case leak\n: > "$(mktemp)"\nt_assert_ok true\nt_summary\n' > "${_WORK}/tests/test-leak.sh"
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\nt_case tidy\nd="$(t_mktemp -d)"; : > "${d}/f"\nt_private_tmpdir\n: > "$(mktemp)"\nt_assert_ok true\nt_summary\n' > "${_WORK}/tests/test-tidy.sh"
_outer="${_WORK}/outer"; mkdir -p "${_outer}"
leak="$(_runner TMPDIR="${_outer}" RUN_TESTS_JOBS=2)"
t_assert_contains "${leak}" "RC=1"
t_assert_contains "${leak}" "LEFTOVER: this suite left in TMPDIR: tmp."
t_assert_contains "${leak}" "1 suite(s) failed: test-leak.sh"
t_assert_eq "" "$(ls -A "${_outer}")" "the run removes every suite's TMPDIR and its own"
rm -f "${_WORK}/tests/test-leak.sh" "${_WORK}/tests/test-tidy.sh"

t_case "t_mktemp survives a subshell's exit and goes with the suite"
_tracked="${_WORK}/tracked"
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\nt_case keep\nd="$(t_mktemp -d)"\n( t_summary ) >/dev/null\nt_assert_ok test -d "${d}"\nprintf "%%s" "${d}" > "$1"\nt_summary\n' > "${_WORK}/tests/fixture-tracked.sh"
t_assert_ok bash "${_WORK}/tests/fixture-tracked.sh" "${_tracked}"
t_assert_fails test -e "$(cat "${_tracked}")"

t_case "a suite that exits without a summary still removes its t_mktemp trees"
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\nd="$(t_mktemp -d)"\nprintf "%%s" "${d}" > "$1"\nexit 0\n' > "${_WORK}/tests/fixture-early.sh"
t_assert_ok bash "${_WORK}/tests/fixture-early.sh" "${_tracked}"
t_assert_fails test -e "$(cat "${_tracked}")"

t_case "a suite with its own EXIT trap still removes its t_mktemp trees at the summary"
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\ntrap : EXIT\nt_case own\nd="$(t_mktemp -d)"\nprintf "%%s" "${d}" > "$1"\nt_assert_ok true\nt_summary\n' > "${_WORK}/tests/fixture-own-trap.sh"
t_assert_ok bash "${_WORK}/tests/fixture-own-trap.sh" "${_tracked}"
t_assert_fails test -e "$(cat "${_tracked}")"

t_case "a jobs value that is not a positive integer is a usage error"
for _bad in 0 x -1; do
  t_assert_contains "$(_runner --timeout 10 RUN_TESTS_JOBS="${_bad}")" "RC=2"
done

t_case "a suite that changes the checkout the run started in fails the run, by name"
_co="$(t_mktemp -d)"
: "${_co:?}"
command git -C "${_co}" init -q -b develop
command git -C "${_co}" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
printf '%s\n' '#!/usr/bin/env bash' 'source "$(dirname "$0")/test-harness.sh"' 't_case corrupt' \
  'command git checkout -q -b main' 'command git config core.bare true' 't_assert_ok true' 't_summary' > "${_WORK}/tests/test-corrupt.sh"
corrupt="$(cd "${_co}" && _runner RUN_TESTS_JOBS=1)"
t_assert_contains "${corrupt}" "RC=1"
t_assert_contains "${corrupt}" "REPO CHANGED: ${_co} went from false|refs/heads/develop|"
t_assert_contains "${corrupt}" "1 suite(s) failed: test-corrupt.sh"
rm -f "${_WORK}/tests/test-corrupt.sh"

t_case "a selector whose stdout is CRLF still discovers its suites"
printf '%s\n' '#!/usr/bin/env bash' 'source "$(dirname "$0")/test-harness.sh"' 't_case ok' 't_assert_ok true' 't_summary' \
  > "${_WORK}/tests/test-crlf-a.sh"
printf '%s\n' '#!/usr/bin/env bash' 'source "$(dirname "$0")/test-harness.sh"' 't_case ok' 't_assert_ok true' 't_summary' \
  > "${_WORK}/tests/test-crlf-b.sh"
# Windows python writes CRLF into the pipe; the stub plays that selector and names only the two fixture suites.
printf '%s\n' '#!/usr/bin/env bash' 'printf "test-crlf-a.sh\r\ntest-crlf-b.sh\r\n"' > "${_WORK}/fakebin/crlf-python"
chmod +x "${_WORK}/fakebin/crlf-python"
crlf="$(_runner PREFLIGHT_PYTHON="${_WORK}/fakebin/crlf-python" RUN_TESTS_RANGE="base...head" RUN_TESTS_JOBS=1)"
t_assert_contains "${crlf}" "RC=0"
t_assert_eq "test-crlf-a.sh test-crlf-b.sh" "$(_blocks "${crlf}")"
rm -f "${_WORK}/tests/test-crlf-a.sh" "${_WORK}/tests/test-crlf-b.sh" "${_WORK}/fakebin/crlf-python"

t_case "RUN_TESTS_ONLY runs the named suites and no other"
_suite test-a.sh 0 ''; _suite test-b.sh 0 ''; _suite test-c.sh 0 ''
only="$(_runner RUN_TESTS_JOBS=2 RUN_TESTS_ONLY="test-c.sh test-a.sh")"
t_assert_contains "${only}" "RC=0"
t_assert_eq "test-a.sh test-c.sh" "$(_blocks "${only}")"
t_assert_contains "$(_runner RUN_TESTS_ONLY="test-gone.sh")" "RC=1" "a name that matches no suite runs nothing"

t_case "RUN_TESTS_SHARD: the shares split the selection, each suite in exactly one"
s0="$(_runner RUN_TESTS_JOBS=2 RUN_TESTS_SHARD=0/2)"
s1="$(_runner RUN_TESTS_JOBS=2 RUN_TESTS_SHARD=1/2)"
t_assert_eq "test-a.sh test-c.sh|test-b.sh" "$(_blocks "${s0}")|$(_blocks "${s1}")"
t_assert_contains "${s0}${s1}" "RC=0"
t_assert_eq "test-c.sh" "$(_blocks "$(_runner RUN_TESTS_SHARD=1/2 RUN_TESTS_ONLY="test-a.sh test-c.sh")")" "a share counts the selected suites, not every file"

t_case "a share the selection leaves empty is green and says so; a selection that names nothing still fails"
empty_share="$(_runner RUN_TESTS_SHARD=1/2 RUN_TESTS_ONLY="test-a.sh")"
t_assert_contains "${empty_share}" "RC=0"
t_assert_contains "${empty_share}" "Share 1/2 holds none of the 1 selected suite(s); the other shares run them."
t_assert_contains "$(_runner RUN_TESTS_SHARD=1/2 RUN_TESTS_ONLY="test-gone.sh")" "RC=1"

t_case "a share out of range or malformed is refused, never read as every suite or none"
for _bad in 2/2 1 1/ /2 a/2 1/0 -1/2 01/2; do
  bad_share="$(_runner RUN_TESTS_SHARD="${_bad}")"
  t_assert_contains "${bad_share}" "RC=2" "${_bad}"
  t_assert_contains "${bad_share}" "RUN_TESTS_SHARD is K/N with K from 0 to N-1, not '${_bad}'"
done
rm -f "${_WORK}/tests/"test-[abc].sh

t_summary
