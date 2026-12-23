#!/usr/bin/env bash
# A message passed to t_assert_ok/t_assert_fails would pass vacuously; see docs/cross-build-verification.md#the-linuxscriptstests-suites
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/process-end-fixture.sh"

# One harness run in its own shell, so its counters never touch ours.
_harness() {
  bash -c '
    source "'"${TESTS_DIR}"'/test-harness.sh"
    t_case inner
    '"$1"'
    t_summary' 2>&1
}

t_case "a well-formed assertion still passes and still fails"
t_assert_contains "$(_harness 't_assert_ok test -f "${_T_SCRIPTS}/tests/test-harness.sh"')" "1 assertion(s) passed"
t_assert_contains "$(_harness 't_assert_fails test -f /definitely/not/here')" "1 assertion(s) passed"
t_assert_contains "$(_harness 't_assert_ok test -f /definitely/not/here')" "expected success"
t_assert_contains "$(_harness 't_assert_fails test -f "${_T_SCRIPTS}/tests/test-harness.sh"')" "expected failure"

t_case "a message passed to t_assert_fails is caught, not counted as a failure"
_out="$(_harness 't_assert_fails test -f "${_T_SCRIPTS}/tests/test-harness.sh" "the message"')"
t_assert_contains "${_out}" "malformed test expression" \
  "test -f X msg exits 2 -- 'not zero', which reads as the failure the case wanted"
t_assert_contains "${_out}" "takes a COMMAND and no message"
t_assert_contains "${_out}" "t_assert_fails takes" "the message must name the assertion that was misused"
t_assert_contains "${_out}" "1 assertion(s) FAILED" "a vacuous pass is the whole defect"

t_case "the same trap on t_assert_ok is caught too"
_out="$(_harness 't_assert_ok test -f "${_T_SCRIPTS}/tests/test-harness.sh" "the message"')"
t_assert_contains "${_out}" "malformed test expression"
t_assert_contains "${_out}" "t_assert_ok takes"

t_case "only test/[ report a usage error, so nothing else is second-guessed"
# A command that legitimately exits 2 is judged on its exit code, not turned into a harness complaint.
t_assert_contains "$(_harness 't_assert_fails bash -c "exit 2"')" "1 assertion(s) passed" \
  "exit 2 from a real command is a real failure"
t_assert_contains "$(_harness 't_assert_ok bash -c "exit 0"')" "1 assertion(s) passed"

_tmp="$(mktemp -d)"
trap 'rm -rf "${_tmp}"' EXIT

t_case "t_assert_rc holds the exact exit code"
t_assert_contains "$(_harness 't_assert_rc 2 bash -c "exit 2"')" "1 assertion(s) passed"
_out="$(_harness 't_assert_rc 1 bash -c "echo usage: x; exit 2"')"
t_assert_contains "${_out}" "expected rc 1, got 2"
t_assert_contains "${_out}" "usage: x"
t_assert_contains "$(_harness 't_assert_rc 0 false')" "1 assertion(s) FAILED"

t_case "t_assert_grep and t_assert_no_grep read the file, a miss shows it, and a pattern may start with --"
printf 'alpha
beta 42
--flag
' > "${_tmp}/out"
t_assert_contains "$(_harness "t_assert_grep '${_tmp}/out' '^beta [0-9]+\$'")" "1 assertion(s) passed"
_out="$(_harness "t_assert_grep '${_tmp}/out' '^gamma'")"
t_assert_contains "${_out}" "no /^gamma/ in ${_tmp}/out"
t_assert_contains "${_out}" "alpha"
t_assert_contains "$(_harness "t_assert_grep '${_tmp}/out' '--flag'")" "1 assertion(s) passed"
t_assert_contains "$(_harness "t_assert_no_grep '${_tmp}/out' '^gamma'")" "1 assertion(s) passed"
t_assert_contains "$(_harness "t_assert_no_grep '${_tmp}/out' 'beta'")" "unexpected /beta/"
t_assert_contains "$(_harness "t_assert_no_grep '${_tmp}/missing' 'beta'")" "cannot read ${_tmp}/missing"

t_case "a consumer's suite sources lib/test-harness.sh from its own tree, and t_summary decides its exit"
mkdir -p "${_tmp}/consumer/scripts/linux/tests"
# consumer_suite <assertions>: a consumer-shaped suite that sources the hub's lib entry; prints its output and exit code.
consumer_suite() {
  printf '#!/usr/bin/env bash
set -u
source "%s/lib/test-harness.sh"
t_case one
%s
t_summary
' "${_T_SCRIPTS}" "$1"     > "${_tmp}/consumer/scripts/linux/tests/test-x.sh"
  (cd "${_tmp}/consumer" && bash scripts/linux/tests/test-x.sh 2>&1; echo "rc=$?")
}
_out="$(consumer_suite 't_assert_rc 0 true')"
t_assert_contains "${_out}" "1 assertion(s) passed"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "$(consumer_suite 't_assert_eq 1 2')" "rc=1"
t_assert_contains "$(consumer_suite ':')" "ZERO ASSERTIONS"

t_case "Python CI fixtures preserve paths and requested source bytes without workspace side effects"
fixture_sources="${_tmp}/fixture sources"
mkdir -p "${fixture_sources}/01-core" "${fixture_sources}/extra"
printf 'fixture_uv_loaded=1\n' > "${fixture_sources}/01-core/python_uv.sh"
printf 'fixture logging\n' > "${fixture_sources}/01-core/logging.sh"
printf 'fixture driver\n' > "${fixture_sources}/extra/driver.sh"
t_assert_ok t_python_ci_fixture "${_tmp}/python fixture" "${fixture_sources}" extra/driver.sh
t_assert_eq "${_tmp}/python fixture/ws" "${WS}"
t_assert_eq "${_tmp}/python fixture/tree" "${TREE}"
t_assert_eq "${_tmp}/python fixture/calls" "${CALLS}"
t_assert_eq "${_tmp}/python fixture/out" "${OUT}"
t_assert_eq "${_tmp}/python fixture/bin" "${BIN}"
t_assert_ok test -d "${WS}"
t_assert_ok test -d "${BIN}"
for relative in 01-core/python_uv.sh 01-core/logging.sh extra/driver.sh; do
  t_assert_ok cmp "${fixture_sources}/${relative}" "${TREE}/${relative}"
done
t_assert_eq "1|${WS}" "$(FIXTURE_WS="${WS}" bash -c 'source "$1"; detect_workspace; printf "%s|%s" "$fixture_uv_loaded" "$WORKSPACE_ROOT"' _ "${TREE}/02-toolchain/python/ci-common.sh")"
t_assert_fails t_python_ci_fixture "${_tmp}/missing source fixture" "${fixture_sources}" extra/missing.sh

t_case "t_wait_gone and t_assert_orphan_ends tell a process that ended from one that runs on"
sleep 60 & _alive=$!
t_assert_rc 1 t_wait_gone "${_alive}" 2
t_stop_children "${_alive}"
t_assert_ok t_wait_gone "${_alive}" 2
_pid="$(t_mktemp)"
bash -c "sleep 0.1 & echo \$! > ${_pid}; exec sleep 60" & _alive=$!
t_wait_file "${_pid}"
t_assert_ok t_wait_gone "$(cat "${_pid}")" 20
t_stop_children "${_alive}"
_ends='source "'"${TESTS_DIR}"'/process-end-fixture.sh"; '
_out="$(_harness "${_ends}"'_pid="$(t_mktemp)"; seq() { echo 1; }
t_assert_orphan_ends "${_pid}" bash -c "sleep 60 & echo \$! > ${_pid}"
unset -f seq; if t_wait_gone "$(cat "${_pid}")"; then echo dead; fi; t_assert_ok true')"
t_assert_contains "${_out}" "1/3 assertion(s) FAILED" "a child that outlives its parent is an error"
t_assert_contains "${_out}" "dead" "and the suite does not leave it running"
t_assert_contains "$(_harness "${_ends}"'t_assert_orphan_ends "$(t_mktemp)" true')" "1/2 assertion(s) FAILED" "a command that left no pid proves nothing"

t_case "t_sections runs every section by default and only the pick under -k"
_two='_section_a() { t_assert_ok true; }; _section_b() { t_assert_fails true; }; '
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b --")" "expected failure"
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b -- -k a")" "1 assertion(s) passed"
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b -- -k b")" "expected failure"

t_case "t_sections fails on a pick naming no section, even beside a valid one"
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b -- -k a -k gone")" "no section named gone"
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b -- -k a -k gone")" "assertion(s) FAILED"

t_case "t_sections fails on an argument that is no pick"
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b -- a")" "expected -k <section>"
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b -- x a")" "expected -k <section>"
t_assert_contains "$(_harness "${_two} t_sections _section_a _section_b -- -k")" "assertion(s) FAILED"

t_case "t_node_cases passes a case only on its own ok line, never on a longer name's"
# A stub stands in for node, which some hosts lack; the real check below then skips silently.
_stub="$(t_mktemp -d)"
cat > "${_stub}/node" <<'STUB'
#!/usr/bin/env bash
printf 'FAIL stream: stub\nok streamed\n'
STUB
chmod +x "${_stub}/node"
t_assert_contains "$(export PATH="${_stub}:${PATH}"; _harness "t_node_cases cases 'stream streamed' 'unused.mjs'")" "1/2 assertion(s) FAILED"
if command -v node >/dev/null 2>&1; then
  _js="$(t_mktemp -d)/cases.mjs"
  printf '%s\n' 'export default { async stream() { throw new Error("x"); }, async streamed() {} };' > "${_js}"
  t_assert_contains "$(_harness "t_node_cases cases 'stream streamed' '${_js}'")" "1/2 assertion(s) FAILED"
fi

t_case "allocation failure fixture preserves raw, empty and missing-path outcomes"
status=0
output="$(t_failed_temp_allocation failed '/fixture path/absent')" || status=$?
t_assert_eq 71 "${status}"
t_assert_eq '' "${output}"
for allocation in empty missing; do
  status=0
  output="$(t_failed_temp_allocation "${allocation}" '/fixture path/absent')" || status=$?
  t_assert_eq 0 "${status}"
  expected=''
  [ "${allocation}" != missing ] || expected='/fixture path/absent'
  t_assert_eq "${expected}" "${output}"
done

# _stand_in: a scratch checkout standing in for the real one, as the cwd run-tests.sh gives a suite.
_stand_in() {
  local d
  d="$(t_mktemp -d)" || return 1
  command git -C "${d}" init -q -b develop || return 1
  command git -C "${d}" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base || return 1
  printf '%s' "${d}"
}
_stand_in_state() { printf '%s|%s|%s' "$(command git -C "$1" config --bool core.bare)" "$(command git -C "$1" branch --list)" "$(command git -C "$1" rev-parse HEAD)"; }

t_case "git -C with an empty path is refused, fails the suite, and leaves the checkout it would hit alone"
_si="$(_stand_in)"
: "${_si:?}"
_before="$(_stand_in_state "${_si}")"
_out="$(cd "${_si}" && _harness 'git -C "" checkout -q -b main; git -C "" config core.bare true; t_assert_ok true')"
t_assert_contains "${_out}" 'refused git -C ""' "said in words"
t_assert_contains "${_out}" "assertion(s) FAILED" "the suite fails although its one assertion passed"
t_assert_eq "${_before}" "$(_stand_in_state "${_si}")" "no branch, no commit, no core.bare in the stand-in"
t_assert_contains "$(cd "${_si}" && _harness 'git -C "$PWD" status --short >/dev/null; t_assert_ok true')" "1 assertion(s) passed" "a real -C path still runs"

t_case "the fleet's fixture with an empty CB fails loudly and leaves the checkout alone"
_out="$(cd "${_si}" && bash -c 'source "'"${TESTS_DIR}"'/renovate-fixtures.sh"; t_case inner
  CB=""; _add_sub "${CB}" "${WORK}/none" third_party/hub; t_assert_ok true; t_summary' 2>&1)"
t_assert_contains "${_out}" 'a fixture path came back empty' "even with the fixture's stderr sent to /dev/null"
t_assert_contains "${_out}" "assertion(s) FAILED"
t_assert_eq "${_before}" "$(_stand_in_state "${_si}")" "the stand-in kept its branches, HEAD and core.bare"

t_summary
