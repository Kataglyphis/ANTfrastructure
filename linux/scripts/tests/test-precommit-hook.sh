#!/usr/bin/env bash
# The hook's mutation step is sampled, and a sample must never read as full coverage; see docs/mutation-gate.md#the-pre-commit-hooks-cost-budget
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/gate-tree.sh"
HOOK="${TESTS_DIR}/../../host-config/git-hooks/pre-commit"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
# A hook that starts this suite must not hand its own repository to the fixture's real commits.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX

python3 - "${_work}/manifest.json" <<'PY'
import json
import sys

hot = [{"id": f"hot.e{n:02d}", "target": "a/hot.conf", "find": f"line-{n:02d}", "replace": "x",
        "test": "true", "why": "fixture"} for n in range(10)]
cold = [{"id": "cold.only", "target": "a/cold.conf", "find": "cold-line", "replace": "x",
         "test": "true", "why": "fixture"}]
pair = [{"id": "pair.two", "target": "a/pair.conf", "find": "p-1\np-2", "replace": "x",
         "test": "true", "why": "fixture"}]
crlf = [{"id": "crlf.pair", "target": "a/crlf.conf", "find": "p-1\np-2", "replace": "x",
         "test": "true", "why": "fixture"}]
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    json.dump(hot + cold + pair + crlf, fh)
PY
printf 'a/hot.conf\n' > "${_work}/hot.txt"
printf 'a/hot.conf\na/cold.conf\n' > "${_work}/both.txt"
printf 'a/untracked-by-any-entry.conf\n' > "${_work}/none.txt"

# <root>: a lint-dockerfiles.sh that records its argv and the staged list it is handed, and exits HOOK_TEST_DF_RC.
_df_stub() {
  mkdir -p "$1/linux/scripts"
  printf '#!/usr/bin/env bash\n{ printf "argv %%s\\n" "$*"; cat "$2"; } >> "${HOOK_TEST_DF_LOG:-/dev/null}"\nexit "${HOOK_TEST_DF_RC:-0}"\n' \
    > "$1/linux/scripts/lint-dockerfiles.sh"
}
_DF_LOG="${_work}/dockerfile-lint.txt"

# The plan reads staged lines from a real repository, so the selection is tested on git's own diff.
_prepo="${_work}/plan"
_pgit() {
  GIT_CONFIG_GLOBAL="${_work}/gitconfig" GIT_CONFIG_NOSYSTEM=1 \
    GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid \
    GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid \
    git -C "${_prepo}" "$@"
}
: > "${_work}/gitconfig"
mkdir -p "${_prepo}/a"
git init -q -b develop "${_prepo}"
for _n in 00 01 02 03 04 05 06 07 08 09; do printf 'line-%s\n' "${_n}"; done > "${_prepo}/a/hot.conf"
printf 'cold-line\n' > "${_prepo}/a/cold.conf"
printf 'p-1\np-2\np-3\n' > "${_prepo}/a/pair.conf"
printf 'p-1\r\np-2\r\np-3\r\n' > "${_prepo}/a/crlf.conf"
_pgit add -A
_pgit commit -q -m base
t_assert_eq "base" "$(_pgit log -1 --format=%s)" "the plan repository must hold its base commit"

# <cap> <paths...>: stage the working copies, print the plan, then put the repository back.
_plan_for() {
  local _cap="$1"
  shift
  _pgit add -- "$@"
  _pgit diff --cached --name-only --diff-filter=ACM > "${_work}/plan-staged.txt"
  (cd "${_prepo}" && bash "${HOOK}" --print-mutation-plan "${_cap}" "${_work}/manifest.json" "${_work}/plan-staged.txt")
  _pgit reset -q
  _pgit checkout -q -- .
  _pgit clean -fdq
}

t_case "a changed line that holds an entry's find selects that entry, and only it"
sed -i 's/^line-04$/line-04 edited/' "${_prepo}/a/hot.conf"
_out="$(_plan_for 16 a/hot.conf)"
t_assert_eq "plan 1 1" "$(head -1 <<<"${_out}")"
t_assert_eq "hot.e04" "$(sed -n 2p <<<"${_out}")"

t_case "a line no entry edits selects nothing, though its file holds entries"
sed -i '1i # a comment that edits no entry' "${_prepo}/a/hot.conf"
_out="$(_plan_for 16 a/hot.conf)"
t_assert_eq "plan 0 0" "$(head -1 <<<"${_out}")" "the entries moved down, and no changed line holds one"

t_case "the oldest entry of a file is sampled when its line changes, under a small cap"
sed -i 's/^line-00$/line-00 edited/' "${_prepo}/a/hot.conf"
_out="$(_plan_for 3 a/hot.conf)"
t_assert_eq "plan 1 1" "$(head -1 <<<"${_out}")" "nine newer entries share the file and the cap is three"
t_assert_eq "hot.e00" "$(sed -n 2p <<<"${_out}")"

t_case "more changed-line entries than the cap: the newest are kept, newest first"
sed -i 's/^line-0\([2-5]\)$/line-0\1 edited/' "${_prepo}/a/hot.conf"
_out="$(_plan_for 2 a/hot.conf)"
t_assert_eq "plan 2 4" "$(head -1 <<<"${_out}")"
t_assert_eq "hot.e05" "$(sed -n 2p <<<"${_out}")"
t_assert_eq "hot.e04" "$(sed -n 3p <<<"${_out}")"

t_case "a multi-line find is placed on its whole span: a change to its last line selects it"
sed -i 's/^p-2$/p-2 edited/' "${_prepo}/a/pair.conf"
_out="$(_plan_for 16 a/pair.conf)"
t_assert_eq "plan 1 1" "$(head -1 <<<"${_out}")"
t_assert_eq "pair.two" "$(sed -n 2p <<<"${_out}")"

t_case "a change below a multi-line find's span does not sample it"
sed -i 's/^p-3$/p-3 edited/' "${_prepo}/a/pair.conf"
_out="$(_plan_for 16 a/pair.conf)"
t_assert_eq "plan 0 0" "$(head -1 <<<"${_out}")"

t_case "a removed line takes its find with it: the entry is sampled, so the gate names it"
sed -i '/^line-05$/d' "${_prepo}/a/hot.conf"
_out="$(_plan_for 16 a/hot.conf)"
t_assert_eq "plan 1 1" "$(head -1 <<<"${_out}")"
t_assert_eq "hot.e05" "$(sed -n 2p <<<"${_out}")"

t_case "an added line that repeats a find makes the entry ambiguous, and it is sampled"
printf 'line-03\n' >> "${_prepo}/a/hot.conf"
_out="$(_plan_for 16 a/hot.conf)"
t_assert_eq "plan 1 1" "$(head -1 <<<"${_out}")"
t_assert_eq "hot.e03" "$(sed -n 2p <<<"${_out}")"

t_case "cap 0 is uncapped: every entry on a changed line runs"
sed -i 's/^line-\(0[0-9]\)$/line-\1 edited/' "${_prepo}/a/hot.conf"
_out="$(_plan_for 0 a/hot.conf)"
t_assert_eq "plan 10 10" "$(head -1 <<<"${_out}")"

t_case "a staged file no entry targets selects nothing"
printf 'x\n' > "${_prepo}/a/untargeted.conf"
_out="$(_plan_for 16 a/untargeted.conf)"
t_assert_eq "plan 0 0" "$(head -1 <<<"${_out}")"

t_case "a CRLF file: a change below a multi-line find's span does not sample it"
printf 'p-1\r\np-2\r\np-3 edited\r\n' > "${_prepo}/a/crlf.conf"
_out="$(_plan_for 16 a/crlf.conf)"
t_assert_eq "plan 0 0" "$(head -1 <<<"${_out}")" "an unadjusted find misses the CRLF text, so the entry would be sampled"

t_case "a CRLF file: a change inside a multi-line find's span selects it"
printf 'p-1\r\np-2 edited\r\np-3\r\n' > "${_prepo}/a/crlf.conf"
_out="$(_plan_for 16 a/crlf.conf)"
t_assert_eq "plan 1 1" "$(head -1 <<<"${_out}")"
t_assert_eq "crlf.pair" "$(sed -n 2p <<<"${_out}")"

_NOTICE_SRC="$(t_fn_src "${HOOK}" _mutation_notice)" || exit 1
eval "${_NOTICE_SRC}"

t_case "a cut run SAYS it sampled, and names both numbers"
t_assert_contains "$(_mutation_notice 6 132)" "SAMPLED 6 of 132"
t_case "a cut run never reads as full coverage"
t_assert_contains "$(_mutation_notice 6 132)" "NOT full coverage"
t_case "an uncut run does not claim to have sampled"
t_assert_fails grep -q -e 'SAMPLED' <<<"$(_mutation_notice 5 5)"
t_assert_contains "$(_mutation_notice 5 5)" "all 5 entries"

t_case "the hook still names the gate it runs, so the registry's hook tier stays true"
t_assert_ok grep -q -F -e 'docs/scripts/verify_mutations.py' "${HOOK}"
t_assert_ok grep -q -F -e 'linux/scripts/verify_blob_eol.py --staged' "${HOOK}"

# End-to-end rig in a sandbox root: git, preflight and the gate are stubs, and the gate records its argv.
_root="${_work}/root"
_ARGV="${_work}/argv.txt"
mkdir -p "${_root}/linux/scripts" "${_root}/docs/scripts" "${_work}/bin"
printf '#!/usr/bin/env bash\nexit 0\n' > "${_root}/linux/scripts/preflight.sh"
_df_stub "${_root}"
cat > "${_work}/bin/git" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *"rev-parse --show-toplevel"*) printf '%s\n' "${HOOK_TEST_ROOT}" ;;
  *"--cached --name-only"*) cat "${HOOK_TEST_STAGED}" ;;
  *"config --get kataglyphis.imageRunner"*) printf '%s\n' "${HOOK_TEST_RUNNER:-}" ;;
esac
STUB
chmod +x "${_work}/bin/git"
gate_stub_recorder "${_root}/docs/scripts/verify_mutations.py"
printf 'import sys; sys.exit(0)\n' > "${_root}/linux/scripts/verify_blob_eol.py"

_run_hook() {
  rm -f "${_ARGV}"
  PATH="${_work}/bin:${PATH}" HOOK_TEST_ROOT="${_root}" HOOK_TEST_STAGED="$2" \
    HOOK_TEST_ARGV="${_ARGV}" HOOK_TEST_GATE_RC="${3-0}" HOOK_TEST_STALE_RC=0 \
    PRECOMMIT_MUTATION_CAP="$1" PRECOMMIT_MUTATION_MANIFEST="${_work}/manifest.json" \
    bash "${HOOK}" 2>&1
}
_gate_ids() { grep -o -e '--only' "${_ARGV}" | grep -c .; }
_notice_ran() { sed -n 's/.*SAMPLED \([0-9]*\) of [0-9]*.*/\1/p' <<<"$1"; }

t_case "capped, end to end: the SAMPLED notice reaches the developer's terminal"
_out="$(_run_hook 3 "${_work}/both.txt")"
t_assert_contains "${_out}" "SAMPLED 3 of 11"
t_assert_contains "${_out}" "NOT full coverage"
t_assert_contains "${_out}" "pre-commit: OK"

t_case "the sample size the notice states is the number of ids the gate was handed"
t_assert_eq "3" "$(_gate_ids)"
t_assert_eq "$(_gate_ids)" "$(_notice_ran "${_out}")"

t_case "uncapped, end to end: nothing on the terminal claims a sample"
_out="$(_run_hook 0 "${_work}/hot.txt")"
t_assert_fails grep -q -e 'SAMPLED' <<<"${_out}"
t_assert_contains "${_out}" "all 10 entries"
t_assert_eq "10" "$(_gate_ids)"

t_case "no entry targets a staged file: the gate is not run and nothing is claimed"
_out="$(_run_hook 3 "${_work}/none.txt")"
t_assert_fails test -e "${_ARGV}"
t_assert_fails grep -q -e 'mutation gate' <<<"${_out}"

# Every remaining abort path: a hook that stops refusing ships what it was built to stop.
_abort_rig() {  # $1 = which gate fails, $2 = staged list; prints the output, then rc=<n>
  printf '#!/usr/bin/env bash\nexit %s\n' "$([ "$1" = preflight ] && echo 1 || echo 0)" \
    > "${_root}/linux/scripts/preflight.sh"
  mkdir -p "${_root}/linux/scripts/tests"
  printf '#!/usr/bin/env bash\nexit %s\n' "$([ "$1" = docnumbers ] && echo 1 || echo 0)" \
    > "${_root}/linux/scripts/tests/test-doc-numbers.sh"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s/bin/shellcheck"\nexit %s\n' \
    "${_work}" "$([ "$1" = printbin ] && echo 1 || echo 0)" \
    > "${_root}/linux/scripts/lint-shell.sh"
  printf '#!/usr/bin/env bash\nexit %s\n' "$([ "$1" = shellcheck ] && echo 1 || echo 0)" \
    > "${_work}/bin/shellcheck"
  chmod +x "${_work}/bin/shellcheck"
  printf 'import sys; sys.exit(%s)\n' "$([ "$1" = ratchet ] && echo 1 || echo 0)" \
    > "${_root}/linux/scripts/verify_shellcheck_warnings.py"
  printf 'import sys; sys.exit(%s)\n' "$([ "$1" = docdupes ] && echo 1 || echo 0)" \
    > "${_root}/docs/scripts/verify_doc_dupes.py"
  printf 'import sys; sys.exit(%s)\n' "$([ "$1" = blobeol ] && echo 1 || echo 0)" \
    > "${_root}/linux/scripts/verify_blob_eol.py"
  local _o _rc
  rm -f "${_DF_LOG}"
  _o="$(HOOK_TEST_DF_LOG="${_DF_LOG}" HOOK_TEST_DF_RC="$([ "$1" = dockerfile ] && echo 1 || echo 0)" \
    _run_hook 0 "${2:-${_work}/abort-staged.txt}" 0)"; _rc=$?
  printf '%s\nrc=%s\n' "${_o}" "${_rc}"
}
printf 'linux/scripts/subject.sh\ndocs/page.md\ndocs/scripts/mutations.json\n' > "${_work}/abort-staged.txt"
printf 'linux/scripts/subject.sh\ndocs/page.md\n' > "${_work}/no-doc-number-input.txt"

t_case "a failing fast preflight gate aborts the commit"
_out="$(_abort_rig preflight)"
t_assert_contains "${_out}" "pre-commit: FAILED" "the developer must be told which tier refused"
t_assert_contains "${_out}" "rc=1" "and the commit must not proceed"

t_case "no pinned shellcheck: the hook refuses rather than falling back to PATH"
# The stub still prints a usable path, so only --print-bin's exit code can stop the hook.
_out="$(_abort_rig printbin)"
t_assert_contains "${_out}" "no pinned shellcheck"
t_assert_contains "${_out}" "rc=1" "and the commit must not proceed"

t_case "a shellcheck error on a staged file aborts the commit"
_out="$(_abort_rig shellcheck)"
t_assert_contains "${_out}" "shellcheck FAILED on staged files"
t_assert_contains "${_out}" "rc=1"

t_case "a warning-ratchet regression on a staged file aborts the commit"
_out="$(_abort_rig ratchet)"
t_assert_contains "${_out}" "shellcheck warning ratchet FAILED"
t_assert_contains "${_out}" "rc=1"

t_case "a doc-duplication failure on a staged page aborts the commit"
_out="$(_abort_rig docdupes)"
t_assert_contains "${_out}" "doc duplication FAILED"
t_assert_contains "${_out}" "rc=1"

t_case "a staged blob that gained CR over an LF one aborts the commit"
_out="$(_abort_rig blobeol)"
t_assert_contains "${_out}" "a staged blob gained CR over an LF one"
t_assert_contains "${_out}" "rc=1"

t_case "stale derived doc numbers abort the commit when the manifest is staged"
# A staged manifest moves the quoted totals, so the hook must re-derive them.
_out="$(_abort_rig docnumbers)"
t_assert_contains "${_out}" "derived doc numbers are STALE"
t_assert_contains "${_out}" "rc=1"

t_case "the doc-numbers suite is not run when none of its inputs is staged"
_out="$(_abort_rig docnumbers "${_work}/no-doc-number-input.txt")"
t_assert_fails grep -q -e 'derived doc numbers' <<<"${_out}"
t_assert_contains "${_out}" "rc=0" "a commit that moves no input must not pay for the suite"

t_case "a dockerfile lint failure aborts the commit"
_out="$(_abort_rig dockerfile)"
t_assert_contains "${_out}" "dockerfile lint FAILED on staged files"
t_assert_contains "${_out}" "rc=1"

t_case "the dockerfile lint is handed the commit's staged list, and decides itself what to lint"
t_assert_eq "argv --staged" "$(sed -n '1s/^\(argv --staged\) .*/\1/p' "${_DF_LOG}")" "one --staged call with the list file"
t_assert_eq "$(cat "${_work}/abort-staged.txt")" "$(tail -n +2 "${_DF_LOG}")" "the list is the staged paths, in order"

t_case "every gate green: the hook lets the commit through"
_out="$(_abort_rig none)"
t_assert_contains "${_out}" "rc=0" "the rig itself must be able to pass, or the three cases above prove nothing"

t_case "a surviving mutation aborts the commit, it does not just print"
t_assert_fails _run_hook 3 "${_work}/both.txt" 1
t_assert_contains "$(_run_hook 3 "${_work}/both.txt" 1)" "a recorded mutation SURVIVED"

# CON279: a host without pwsh proves the sample in the image when the clone names a runner.
cat > "${_work}/bin/fake-runner" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" > "${HOOK_TEST_RUNNER_ARGV}"
exit "${HOOK_TEST_RUNNER_RC:-0}"
STUB
chmod +x "${_work}/bin/fake-runner"
_RUNNER_ARGV="${_work}/runner-argv.txt"
_run_hook_runner() {  # $1 = runner setting, $2 = gate's message, $3 = runner rc
  rm -f "${_RUNNER_ARGV}"
  HOOK_TEST_RUNNER="$1" HOOK_TEST_GATE_SAY="$2" HOOK_TEST_RUNNER_RC="${3:-0}" \
    HOOK_TEST_RUNNER_ARGV="${_RUNNER_ARGV}" _run_hook 3 "${_work}/both.txt" 1
}
_no_pwsh="FAIL: pwsh is not on PATH, so PowerShell mutants cannot be checked to parse"

t_case "CON279: no pwsh here and a runner set: the sample runs in the image, and that run decides"
_out="$(_run_hook_runner "fake-runner --" "${_no_pwsh}" 0)"
t_assert_contains "${_out}" "pre-commit: OK"
t_assert_contains "$(cat "${_RUNNER_ARGV}")" "-- python3 docs/scripts/verify_mutations.py --only"
t_assert_eq "3" "$(grep -o -e '--only' "${_RUNNER_ARGV}" | grep -c .)" "the image proves the same sample"
t_assert_fails _run_hook_runner "fake-runner --" "${_no_pwsh}" 1

t_case "a pwsh test on a host without pwsh: the rest proves here, only the named ids go to the image"
_out="$(HOOK_TEST_DELEGATED_RC=0 _run_hook_runner "fake-runner --" \
  "FAIL: pwsh is not on PATH, so 2 selected test(s) cannot run here: lib.one, lib.two" 0)"
t_assert_contains "${_out}" "pre-commit: OK"
t_assert_eq "-- python3 docs/scripts/verify_mutations.py --only lib.one --only lib.two" "$(cat "${_RUNNER_ARGV}")" \
  "the image proves only the pwsh tests, so a test written for the host never runs where it cannot"
t_assert_contains "$(cat "${_ARGV}")" "--delegate-webgpu"
HOOK_TEST_DELEGATED_RC=1 t_assert_fails _run_hook_runner "fake-runner --" \
  "FAIL: pwsh is not on PATH, so 1 selected test(s) cannot run here: lib.one" 0
t_assert_eq "-- python3 docs/scripts/verify_mutations.py --only lib.one" "$(cat "${_RUNNER_ARGV}")" \
  "a survivor on the host stops the commit, after the image had its say"

t_case "tests red here before any mutation: only those ids go to the image, and the image decides"
# <n/m> <id>: the gate's line for a test that was red before any mutation.
_red() { printf '[%s] FAIL: %s -- baseline test already fails unmutated (vacuous bite)\n' "$1" "$2"; }
_two_failed="FAILED: 2 of 3 entr(ies), in manifest order: lib.one, lib.two"
_vac="$(_red 1/2 lib.one; _red 2/2 lib.two; printf '%s' "${_two_failed}")"
_out="$(_run_hook_runner "fake-runner --" "${_vac}" 0)"
t_assert_contains "${_out}" "pre-commit: OK"
t_assert_contains "${_out}" "fail unmutated on this host; proven again in the image"
t_assert_eq "-- python3 docs/scripts/verify_mutations.py --only lib.one --only lib.two" "$(cat "${_RUNNER_ARGV}")"
t_assert_fails _run_hook_runner "fake-runner --" "${_vac}" 1
t_assert_fails _run_hook_runner "" "${_vac}" 0
t_case "a pwsh test and host-red tests in one sample: both kinds go to the image, together"
_out="$(HOOK_TEST_DELEGATED_RC=1 HOOK_TEST_DELEGATED_SAY="${_vac}" _run_hook_runner "fake-runner --" \
  "FAIL: pwsh is not on PATH, so 1 selected test(s) cannot run here: lib.ps" 0)"
t_assert_contains "${_out}" "pre-commit: OK"
t_assert_eq "-- python3 docs/scripts/verify_mutations.py --only lib.ps --only lib.one --only lib.two" "$(cat "${_RUNNER_ARGV}")"

t_case "one vacuous test beside a real survivor: the commit stops and the image is not asked"
t_assert_fails _run_hook_runner "fake-runner --" "$(_red 1/2 lib.one; printf '[2/2] SURVIVED: lib.two\n%s' "${_two_failed}")" 0
t_assert_fails test -e "${_RUNNER_ARGV}"

t_case "CON279: no runner set, or a real survivor: the commit stops and the image is not asked"
t_assert_fails _run_hook_runner "" "${_no_pwsh}" 0
t_assert_fails _run_hook_runner "fake-runner --" "SURVIVED: lib.example" 0
t_assert_fails test -e "${_RUNNER_ARGV}"

t_case "a CRLF-printing python (Windows) still yields bare ids, in the plan and at the gate"
cat > "${_work}/crlf-python" <<'STUB'
#!/usr/bin/env bash
python3 "$@" | sed 's/$/\r/'
STUB
chmod +x "${_work}/crlf-python"
sed -i 's/^line-07$/line-07 edited/' "${_prepo}/a/hot.conf"
_crlf_plan="$(PREFLIGHT_PYTHON="${_work}/crlf-python" _plan_for 3 a/hot.conf)"
t_assert_eq "0" "$(printf '%s' "${_crlf_plan}" | tr -cd '\r' | wc -c | tr -d ' ')" "no carriage return survives the plan"
t_assert_eq "plan 1 1" "$(printf '%s\n' "${_crlf_plan}" | head -1)"
PREFLIGHT_PYTHON="${_work}/crlf-python" _run_hook 3 "${_work}/both.txt" >/dev/null
t_assert_eq "0" "$(tr -cd '\r' < "${_ARGV}" | wc -c | tr -d ' ')" "the gate receives ids without \r"

# Real commits from here: the stub git above cannot show which index the hook reads.
_repo="${_work}/repo"
_SC_LOG="${_work}/shellcheck-argv.txt"
: > "${_work}/gitconfig"
mkdir -p "${_repo}/linux/scripts" "${_repo}/docs/scripts" "${_repo}/a"
printf '#!/usr/bin/env bash\nexit 0\n' > "${_repo}/linux/scripts/preflight.sh"
_df_stub "${_repo}"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s/bin/shellcheck-recorder"\n' "${_work}" > "${_repo}/linux/scripts/lint-shell.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "${HOOK_TEST_SC_LOG}"\nexit "${HOOK_TEST_SC_RC:-0}"\n' \
  > "${_work}/bin/shellcheck-recorder"
chmod +x "${_work}/bin/shellcheck-recorder"
printf 'import sys; sys.exit(0)\n' > "${_repo}/linux/scripts/verify_shellcheck_warnings.py"
cp "${TESTS_DIR}/../verify_blob_eol.py" "${_repo}/linux/scripts/verify_blob_eol.py"
gate_stub_recorder "${_repo}/docs/scripts/verify_mutations.py"
printf 'x\n' > "${_repo}/a/hot.conf"
printf 'GUARD=on\n' > "${_repo}/linux/scripts/subject.sh"
printf 'GUARD=on\n' > "${_repo}/linux/scripts/left-out.sh"

# <git args...>: git in the fixture, under no developer's config and with the hook under test.
_git() {
  GIT_CONFIG_GLOBAL="${_work}/gitconfig" GIT_CONFIG_NOSYSTEM=1 git -C "${_repo}" -c user.name=fixture \
    -c user.email=fixture@example.invalid -c core.hooksPath="${HOOK%/*}" "$@"
}
# <shellcheck rc> <git commit args...>: one real commit through the hook; output in _out, status in _rc.
_commit() {
  local _sc_rc="$1"
  shift
  rm -f "${_ARGV}" "${_SC_LOG}"
  _out="$(HOOK_TEST_ARGV="${_ARGV}" HOOK_TEST_GATE_RC=0 HOOK_TEST_STALE_RC=0 HOOK_TEST_SC_LOG="${_SC_LOG}" \
    HOOK_TEST_SC_RC="${_sc_rc}" PRECOMMIT_MUTATION_CAP=0 PRECOMMIT_MUTATION_MANIFEST="${_work}/manifest.json" \
    _git commit -q "$@" 2>&1 </dev/null)"
  _rc=$?
}
_checked() { cat "${_SC_LOG}" 2>/dev/null; }
git init -q -b develop "${_repo}" >/dev/null 2>&1
_git add -A >/dev/null 2>&1
_git commit -q --no-verify -m base >/dev/null 2>&1
t_assert_eq "base" "$(_git log -1 --format=%s 2>&1)" "the fixture repository must hold its first commit, or no case below commits anything"

t_case "git commit -a: the shell file only the commit's own index lists is checked"
printf 'GUARD=off\n' > "${_repo}/linux/scripts/subject.sh"
printf 'y\n' > "${_repo}/a/hot.conf"
_commit 0 -a -m all
t_assert_eq 0 "${_rc}" "a clean commit passes: ${_out}"
t_assert_contains "$(_checked)" "linux/scripts/subject.sh" "the plain index does not list what -a adds: ${_out}"
t_assert_eq "10" "$(_gate_ids)" "the mutation sample reads the same list"

t_case "git commit -a: a shellcheck finding in such a file stops the commit"
_tip="$(_git rev-parse HEAD)"
printf 'GUARD=again\n' > "${_repo}/linux/scripts/subject.sh"
_commit 1 -a -m refused
t_assert_eq 1 "${_rc}" "${_out}"
t_assert_contains "${_out}" "shellcheck FAILED on staged files"
t_assert_eq "${_tip}" "$(_git rev-parse HEAD)" "nothing was committed"

t_case "git commit <path>: the file named on the command line is checked"
_commit 0 -m path linux/scripts/subject.sh
t_assert_eq 0 "${_rc}" "${_out}"
t_assert_contains "$(_checked)" "linux/scripts/subject.sh" "nor what a path on the command line adds: ${_out}"

t_case "a plain commit is graded on what is staged, not on the working tree"
printf 'GUARD=staged\n' > "${_repo}/linux/scripts/subject.sh"
_git add linux/scripts/subject.sh
printf 'GUARD=unstaged\n' > "${_repo}/linux/scripts/left-out.sh"
_commit 0 -m plain
t_assert_eq 0 "${_rc}" "${_out}"
t_assert_eq "-S error linux/scripts/subject.sh" "$(_checked)" "the file left out of the commit is not this commit's"

t_case "an index that cannot be read stops the commit: an empty list would pass every staged check"
printf 'not an index\n' > "${_work}/broken-index"
_out="$(cd "${_repo}" && GIT_INDEX_FILE="${_work}/broken-index" HOOK_TEST_ARGV="${_ARGV}" bash "${HOOK}" 2>&1 </dev/null)"
t_assert_eq 1 "$?" "${_out}"
t_assert_contains "${_out}" "cannot read this commit's staged files"

t_case "git commit -a: a line the commit changes runs the entry that edits it, read through the commit's index"
printf 'line-00\nline-01\nline-02\nline-03\nline-04\nline-05\nline-06\nline-07\nline-08\nline-09\n' > "${_repo}/a/hot.conf"
_commit 0 -a -m lines
t_assert_eq 0 "${_rc}" "${_out}"
sed -i 's/^line-04$/line-04 edited/' "${_repo}/a/hot.conf"
_commit 0 -a -m edit04
t_assert_eq 0 "${_rc}" "${_out}"
t_assert_eq "1" "$(_gate_ids)" "only the entry on the changed line runs"
t_assert_contains "$(cat "${_ARGV}")" "hot.e04"

t_case "git commit -a: a CR that only the commit's own index gives an LF file stops the commit"
_tip="$(_git rev-parse HEAD)"
printf 'line-00\r\nline-01\n' > "${_repo}/a/hot.conf"
_commit 0 -a -m crlf
t_assert_eq 1 "${_rc}" "${_out}"
t_assert_contains "${_out}" "  a/hot.conf"
t_assert_eq "${_tip}" "$(_git rev-parse HEAD)" "nothing was committed"

t_summary
