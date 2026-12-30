#!/usr/bin/env bash
# The hook's order, flags and abort paths over a stub git, with stub and real gates; test-mutation-push.sh pushes for real. See docs/mutation-gate.md#the-pre-push-hook
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/gate-tree.sh"
HOOK="${TESTS_DIR}/../../host-config/git-hooks/pre-push"
REAL_GATE="${TESTS_DIR}/../../../docs/scripts/verify_mutations.py"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
# The default is under test, so a cap the pushing shell exports must not reach the hook.
unset PREPUSH_MUTATION_JOBS
_root="${_work}/root"
_ARGV="${_work}/argv.txt"
mkdir -p "${_root}/docs/scripts" "${_work}/bin" "${_work}/hooktmp"

cat > "${_work}/bin/git" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == *"cat-file -e 1111"* ]] && exit 1
[[ "$*" == *"--verify origin/develop"* ]] && exit "${HOOK_TEST_NO_DEVELOP:-0}"
[[ "$*" == *"fetch -q origin +refs/heads/develop:refs/remotes/origin/develop"* ]] && { echo fetch >> "${HOOK_TEST_ARGV}.fetch"; exit "${HOOK_TEST_FETCH_RC:-0}"; }
[[ "$*" == *kataglyphis.prePushBudget* ]] && { echo "${HOOK_TEST_BUDGET:-}"; exit 0; }
[[ "$*" == *kataglyphis.imageRunner* ]] && { echo "${HOOK_TEST_RUNNER:-}"; exit 0; }
case "$*" in
  *"rev-parse --show-toplevel"*) printf '%s\n' "${HOOK_TEST_ROOT}" ;;
  *"status --porcelain"*) [ -z "${HOOK_TEST_DIRTY:-}" ] || printf ' M %s\n' "${HOOK_TEST_DIRTY}" ;;
esac
STUB
chmod +x "${_work}/bin/git"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" > "${HOOK_TEST_ARGV}.runner"\nexit "${HOOK_TEST_RUNNER_RC:-0}"\n' > "${_work}/bin/fake-runner"
chmod +x "${_work}/bin/fake-runner"

_stub_gate() { gate_stub_recorder "${_root}/docs/scripts/verify_mutations.py"; }
mkdir -p "${_root}/linux/scripts/tests"
printf 'echo docnumbers >> "${HOOK_TEST_ARGV}.cheap"; exit "${HOOK_TEST_DOCS_RC:-0}"\n' > "${_root}/linux/scripts/tests/test-doc-numbers.sh"
printf 'printf "%%s" "${RUN_TESTS_BUDGET:-}" > "${HOOK_TEST_ARGV}.budget"\nprintf "%%s|%%s\\n" "${RUN_TESTS_RANGE:-}" "${RUN_TESTS_TIER:-}" > "${HOOK_TEST_ARGV}.suites"\necho "test-impact: selected by 1 changed path(s); 3 of 9 suites, tier unit" >&2\n[ -z "${HOOK_TEST_SUITES_SAY:-}" ] || echo "${HOOK_TEST_SUITES_SAY}" >&2\nexit "${HOOK_TEST_SUITES_RC:-0}"\n' > "${_root}/linux/scripts/tests/run-tests.sh"
printf 'import os, sys\nopen(os.environ["HOOK_TEST_ARGV"] + ".cheap", "a").write("comments\\n")\nsys.exit(int(os.environ.get("HOOK_TEST_COMMENT_RC", "0")))\n' > "${_root}/linux/scripts/verify_comment_size.py"
printf 'import os, sys\nopen(os.environ["HOOK_TEST_ARGV"] + ".guard", "w").write(" ".join(sys.argv[1:]) + "\\n")\nsys.exit(int(os.environ.get("HOOK_TEST_GUARD_RC", "0")))\n' > "${_root}/linux/scripts/develop_red_guard.py"

_run_hook() {  # <staleness rc> <gate rc>; prints the hook's output then rc=<n>
  local _o _rc
  rm -f "${_ARGV}" "${_ARGV}.cheap"
  _o="$(PATH="${_work}/bin:${PATH}" TMPDIR="${_work}/hooktmp" HOOK_TEST_ROOT="${_root}" HOOK_TEST_ARGV="${_ARGV}" \
        HOOK_TEST_STALE_RC="${1:-0}" HOOK_TEST_GATE_RC="${2:-0}" bash "${HOOK}" 2>&1 </dev/null)"; _rc=$?
  printf '%s\nrc=%s\n' "${_o}" "${_rc}"
}
_call() { sed -n "$1p" "${_ARGV}"; }
_calls() { grep -c . "${_ARGV}" 2>/dev/null || echo 0; }

_stub_gate

t_case "both steps run, staleness first, and the push is let through"
_out="$(_run_hook 0 0)"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "pre-push: OK"
t_assert_eq "2" "$(_calls)" "one staleness pass and one real gate run"
t_assert_contains "$(_call 1)" "--stale-check" "the cheap whole-manifest pass goes first"
t_assert_contains "$(_call 2)" "--push-range" "then the entries the push actually adds"
t_assert_contains "$(_call 2)" "--delegate-webgpu" "only a suite that needs a real WebGPU adapter goes to CI"
t_assert_eq "0" "$(grep -c -e '--delegate-chrome' "${_ARGV}")" "Chrome suites run here before a push"

t_case "the cheap checks run on every push, before any mutation, and each stops it"
t_assert_eq "docnumbers comments" "$(tr '\n' ' ' < "${_ARGV}.cheap" | sed 's/ $//')" "a rebase moves both without a commit hook firing"
_out="$(HOOK_TEST_DOCS_RC=1 _run_hook 0 0)"
t_assert_contains "${_out}" "rc=1"
t_assert_contains "${_out}" "a page types a number a gate measures"
t_assert_eq "" "$(ls -A "${_work}/hooktmp")" "a refused push leaves no hook log behind"
t_assert_eq "0" "$(_calls)" "no mutation runs after a cheap refusal"
_out="$(HOOK_TEST_COMMENT_RC=1 _run_hook 0 0)"
t_assert_contains "${_out}" "rc=1"
t_assert_contains "${_out}" "over one line"
t_assert_eq "0" "$(_calls)" "no mutation runs after a cheap refusal"

t_case "uncommitted paths are named, and a clean tree is not"
_stub_gate
t_assert_contains "$(HOOK_TEST_DIRTY=a.sh _run_hook 0 0)" "1 uncommitted path(s)" "the checks read a tree the push does not carry"
t_assert_eq "0" "$(_run_hook 0 0 | grep -c uncommitted)"
_run_hook 0 0 >/dev/null

t_case "the staleness pass covers the WHOLE manifest, not the diff"
# Scoped to the diff, it would leave every other entry unchecked between a commit and CI.
t_assert_eq "--stale-check" "$(_call 1)" "no --only, no --changed: every recorded entry is read"

t_case "neither call opts out of isolation"
t_assert_eq "0" "$(grep -c -e '--in-place' "${_ARGV}")" \
  "the hook runs against the live working tree a build may be reading as a context"

t_case "a rotted manifest entry aborts the push"
_out="$(_run_hook 1 0)"
t_assert_contains "${_out}" "rc=1" "printing is not enough; the push must stop"
t_assert_contains "${_out}" "no longer applies"
t_assert_eq "1" "$(_calls)" "and the expensive step must not run after the cheap one refused"

t_case "a surviving mutation aborts the push"
_out="$(_run_hook 0 1)"
t_assert_contains "${_out}" "rc=1"
t_assert_contains "${_out}" "SURVIVED"

t_case "tests red here before any mutation: the image proves those ids, and its run decides the push"
_red="[1/1] FAIL: lib.one -- baseline test already fails unmutated (vacuous bite)
FAILED: 1 of 2 entr(ies), in manifest order: lib.one"
_out="$(HOOK_TEST_RUNNER="fake-runner --" HOOK_TEST_GATE_SAY="${_red}" _run_hook 0 1)"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "pre-push: lib.one fail unmutated on this host; proven again in the image"
t_assert_eq "-- python3 docs/scripts/verify_mutations.py --only lib.one" "$(cat "${_ARGV}.runner")"
t_assert_contains "$(HOOK_TEST_RUNNER="fake-runner --" HOOK_TEST_RUNNER_RC=1 HOOK_TEST_GATE_SAY="${_red}" _run_hook 0 1)" "rc=1"
t_assert_contains "$(HOOK_TEST_GATE_SAY="${_red}" _run_hook 0 1)" "rc=1" "no runner: the push stops"
rm -f "${_ARGV}.runner"
t_assert_contains "$(HOOK_TEST_RUNNER="fake-runner --" HOOK_TEST_GATE_SAY="[1/1] SURVIVED: lib.one
FAILED: 1 of 2 entr(ies), in manifest order: lib.one" _run_hook 0 1)" "rc=1" "a survivor stops the push"
t_assert_fails test -e "${_ARGV}.runner"

t_case "the gate picks its own job count, one per CPU, and PREPUSH_MUTATION_JOBS caps it"
t_assert_eq "0" "$(_call 2 | grep -c -e '--jobs' || true)" "a fixed 4 left 28 of 32 cores idle through a 10-minute push"
rm -f "${_ARGV}"
PATH="${_work}/bin:${PATH}" HOOK_TEST_ROOT="${_root}" HOOK_TEST_ARGV="${_ARGV}" \
  HOOK_TEST_STALE_RC=0 HOOK_TEST_GATE_RC=0 PREPUSH_MUTATION_JOBS=1 bash "${HOOK}" >/dev/null 2>&1 </dev/null
t_assert_contains "$(_call 2)" "--jobs 1"

t_case "the gate grades each pushed ref from the tip git hands the hook"
_zero=0000000000000000000000000000000000000000
_push() {  # <remote sha> [<local sha>] [<ref>]: one pushed ref on stdin, as git writes it
  printf '%s %s %s %s\n' "${3:-refs/heads/develop}" "${2:-abc123}" "${3:-refs/heads/develop}" "$1" | _push_refs
}
_push_refs() {  # stdin: the pushed refs, as git writes them
  rm -f "${_ARGV}" "${_ARGV}.cheap" "${_ARGV}.fetch"
  PATH="${_work}/bin:${PATH}" HOOK_TEST_ROOT="${_root}" HOOK_TEST_ARGV="${_ARGV}" HOOK_TEST_STALE_RC=0 HOOK_TEST_GATE_RC=0 \
    bash "${HOOK}" 2>&1
}
_push 1282f76d >/dev/null
t_assert_contains "$(_call 2)" "--push-range 1282f76d...abc123" "develop is what the push updates; main lags it by hundreds of entries"
_push "${_zero}" >/dev/null
t_assert_contains "$(_call 2)" "--push-range origin/develop...abc123" "a new ref grades what it adds to develop"

t_case "a branch counts from develop, not its old tip, so a merged develop is not proved again"
_push 1282f76d abc123 refs/heads/feat >/dev/null
t_assert_eq "--push-range origin/develop...abc123 --delegate-webgpu" "$(_call 2)" "its old tip would count every develop commit the merge brought in"
_push 1282f76d abc123 refs/heads/main >/dev/null
t_assert_contains "$(_call 2)" "--push-range origin/develop...abc123" "main moves to develop's commits, which develop proved"

t_case "a slow host's budget reaches the suites and the gate for a branch; develop and main still prove everything"
export HOOK_TEST_BUDGET=120
_push 1282f76d abc123 refs/heads/feat >/dev/null
t_assert_eq "--push-range origin/develop...abc123 --delegate-webgpu --push-budget 120" "$(_call 2)"
t_assert_eq "120" "$(cat "${_ARGV}.budget")"
_push 1282f76d abc123 refs/heads/develop-tidy >/dev/null
t_assert_contains "$(_call 2)" "--push-budget 120" "a branch that only starts like develop is a branch"
for _ref in develop main; do
  _push 1282f76d abc123 "refs/heads/${_ref}" >/dev/null
  t_assert_eq "0" "$(_call 2 | grep -c -e '--push-budget')" "no pull request checks a push to ${_ref}"
  t_assert_eq "" "$(cat "${_ARGV}.budget")" "nor its suites"
done
printf 'refs/heads/a aaa refs/heads/a 1282f76d\nrefs/heads/develop ddd refs/heads/develop 2222bbbb\n' | _push_refs >/dev/null
t_assert_eq "0" "$(_call 2 | grep -c -e '--push-budget')" "develop beside a branch proves everything"
for _bad in 0 2m -5; do
  _out="$(HOOK_TEST_BUDGET="${_bad}" _push 1282f76d abc123 refs/heads/feat; echo "rc=$?")"
  t_assert_contains "${_out}" "rc=1" "a budget of ${_bad} is a typo, not a size"
  t_assert_contains "${_out}" "kataglyphis.prePushBudget is whole seconds above 0, not '${_bad}'"
done
unset HOOK_TEST_BUDGET

t_case "a missing develop is fetched, and never replaced by main"
export HOOK_TEST_NO_DEVELOP=1
_push "${_zero}" >/dev/null
t_assert_eq "fetch" "$(cat "${_ARGV}.fetch")" "a clone made from a worktree has no origin/develop"
t_assert_contains "$(_call 2)" "--push-range origin/develop...abc123"
_out="$(HOOK_TEST_FETCH_RC=1 _push "${_zero}"; echo "rc=$?")"
t_assert_contains "${_out}" "rc=1" "main would select thousands of entries the push never touched"
t_assert_contains "${_out}" "origin/develop is missing and could not be fetched"
t_assert_eq "0" "$(_calls)" "no gate runs without a base"
t_assert_eq "0" "$(grep -c origin/main <<< "${_out}")"
unset HOOK_TEST_NO_DEVELOP

t_case "a remote tip this clone has not fetched refuses before any proof"
_out="$(_push 1111aaaa; echo "rc=$?")"
t_assert_contains "${_out}" "rc=1" "git rejects this push anyway, after the proofs"
t_assert_contains "${_out}" "refused before any proof"
t_assert_eq "0" "$(_calls)"

t_case "a deletion-only push runs no gate, and a mixed push runs them all"
_out="$(_push 1282f76d "${_zero}"; echo "rc=$?")"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "deletes only, no gate to run"
t_assert_eq "0" "$(_calls)" "a deletion ships no code, so a stale derived number must not block it"
t_assert_fails test -e "${_ARGV}.cheap"
printf 'refs/heads/gone %s refs/heads/gone 1282f76d\nrefs/heads/a aaa refs/heads/a 1282f76d\n' "${_zero}" | _push_refs >/dev/null
t_assert_eq "docnumbers comments" "$(tr '\n' ' ' < "${_ARGV}.cheap" | sed 's/ $//')" "a deletion beside an update still runs the cheap checks"
t_assert_eq "--push-range origin/develop...aaa" "$(_call 2 | grep -o -e '--push-range [^ ]*')" "and grades only the updated ref"

t_case "a proof receipt carries no source: alone it runs no gate, beside a branch only the branch is graded"
_zero40="$(printf '0%.0s' $(seq 1 40))"
_out="$(printf 'refs/proofs/t/r ccc refs/proofs/t/r %s\n' "${_zero40}" | _push_refs; echo "rc=$?")"
t_assert_contains "${_out}" "rc=0"
t_assert_eq "0" "$(_calls)" "a parentless receipt commit has no merge base, so its range fails the push"
printf 'refs/proofs/t/r ccc refs/proofs/t/r %s\nrefs/heads/a aaa refs/heads/a 1282f76d\n' "${_zero40}" | _push_refs >/dev/null
t_assert_eq "--push-range origin/develop...aaa" "$(_call 2 | grep -o -e '--push-range .*' | sed 's/ --delegate.*//')"

t_case "every pushed ref that is not a deletion is graded"
printf 'refs/heads/a aaa refs/heads/a 1282f76d\nrefs/heads/develop ddd refs/heads/develop 2222bbbb\nrefs/heads/b bbb refs/heads/b 1282f76d\n' | _push_refs >/dev/null
t_assert_contains "$(_call 2)" "--push-range origin/develop...aaa --push-range 2222bbbb...ddd --push-range origin/develop...bbb" "the first ref alone would leave the others unproved"

t_case "the unit suites of every pushed range run before the mutation gate"
printf 'refs/heads/a aaa refs/heads/a 1282f76d\nrefs/heads/develop ddd refs/heads/develop 2222bbbb\n' | _push_refs >/dev/null
t_assert_eq "origin/develop...aaa 2222bbbb...ddd|unit" "$(cat "${_ARGV}.suites")" "the selector reads the same ranges the mutation gate grades"
_out="$(_run_hook 0 0)"
t_assert_contains "${_out}" "test-impact: selected by 1 changed path(s)" "the selector's reason reaches the pusher"

t_case "a failing selected suite stops the push before any mutation"
_out="$(HOOK_TEST_SUITES_RC=1 _run_hook 0 0)"
t_assert_contains "${_out}" "rc=1"
t_assert_contains "${_out}" "a selected suite failed"
t_assert_eq "1" "$(_calls)" "only the staleness pass ran; the mutation gate did not"

t_case "suites red on this host run again in the image, and that run decides the push"
# <runner> <runner rc> [report]: a push whose host run is red; leaves what the runner was asked in ${_ARGV}.runner.
_red_suites() {
  rm -f "${_ARGV}.runner"
  HOOK_TEST_SUITES_RC=1 HOOK_TEST_SUITES_SAY="${3-2 suite(s) failed: test-one.sh test-two.sh}" \
    HOOK_TEST_RUNNER="$1" HOOK_TEST_RUNNER_RC="$2" _run_hook 0 0
}
_out="$(_red_suites "fake-runner --" 0)"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "pre-push: red on this host, so again in the image: test-one.sh test-two.sh"
t_assert_eq "-- bash linux/scripts/tests/rerun-host-red.sh test-one.sh test-two.sh" "$(cat "${_ARGV}.runner")"
t_assert_contains "$(_red_suites "fake-runner --" 1)" "rc=1" "red in the image too"
t_assert_contains "$(_red_suites "" 0)" "rc=1" "no runner: the push stops"
t_assert_contains "$(_red_suites "fake-runner --" 0 "")" "rc=1" "a run that names no suite stops the push"
t_assert_fails test -e "${_ARGV}.runner"
_out="$(_red_suites "fake-runner --" 0 $'1 suite(s) failed: test-inner.sh\'\n1 suite(s) failed: test-one.sh')"
t_assert_contains "${_out}" "rc=0"
t_assert_eq "-- bash linux/scripts/tests/rerun-host-red.sh test-one.sh" "$(cat "${_ARGV}.runner")" "a suite that prints a run of its own names nothing"

t_case "the develop-red guard hears the push URL and every updated ref, and a refusal stops the push before any check"
rm -f "${_ARGV}.guard"
_out="$(printf 'refs/heads/a aaa refs/heads/a 1282f76d\nrefs/heads/gone %s refs/heads/gone 1282f76d\nrefs/heads/develop ddd refs/heads/develop 2222bbbb\n' "${_zero}" \
  | PATH="${_work}/bin:${PATH}" HOOK_TEST_ROOT="${_root}" HOOK_TEST_ARGV="${_ARGV}" HOOK_TEST_STALE_RC=0 HOOK_TEST_GATE_RC=0 \
    bash "${HOOK}" origin https://github.com/Kataglyphis/Fam.git 2>&1; echo "rc=$?")"
t_assert_contains "${_out}" "rc=0"
t_assert_eq "--remote-url https://github.com/Kataglyphis/Fam.git --ref refs/heads/a --ref refs/heads/develop" "$(cat "${_ARGV}.guard")" \
  "a deleted ref lands nothing, so only the updated ones are asked about"
_out="$(HOOK_TEST_GUARD_RC=1 _push 1282f76d; echo "rc=$?")"
t_assert_contains "${_out}" "rc=1" "a red develop stops the push"
t_assert_fails test -e "${_ARGV}.cheap"
t_assert_eq "0" "$(_calls)" "nothing is proved for a push that is refused anyway"

t_case "git's hook environment never reaches a gate"
# See docs/linux-cross-failures.md#a-push-leaves-the-repo-bare-corebare-and-coreworktree-do-not-make-sense
cat > "${_root}/docs/scripts/verify_mutations.py" <<'STUB'
import os
import pathlib

leaked = [k for k in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_PREFIX") if k in os.environ]
record = pathlib.Path(os.environ["HOOK_TEST_ARGV"])
record.write_text(record.read_text() + " ".join(leaked) + "|\n" if record.exists() else " ".join(leaked) + "|\n")
STUB
rm -f "${_ARGV}"
PATH="${_work}/bin:${PATH}" HOOK_TEST_ROOT="${_root}" HOOK_TEST_ARGV="${_ARGV}" \
  GIT_DIR=/nonexistent/gitdir GIT_WORK_TREE=/nonexistent GIT_INDEX_FILE=/nonexistent/index GIT_PREFIX=sub/ \
  bash "${HOOK}" >/dev/null 2>&1 </dev/null
t_assert_eq "2" "$(_calls)" "both gate calls ran"
t_assert_eq "0" "$(grep -c 'GIT_' "${_ARGV}")" "a GIT_* variable reached a gate; its fixtures would act on the real repository"
_stub_gate

# Only the real gate proves the hook stops a push over an entry that no longer applies.

_real_rig() {  # <find string planted in the manifest>
  cp "${REAL_GATE}" "${REAL_GATE%/*}/mutation_parse.py" "${REAL_GATE%/*}/mutation_shards.py" "${REAL_GATE%/*}/mutation_push.py" "${REAL_GATE%/*}/mutation_scope.py" "${REAL_GATE%/*}/mutation_workspace.py" "${REAL_GATE%/*}/mutation_manifest.py" "${REAL_GATE%/*}/strict_json.py" "${_root}/docs/scripts/"
  printf 'GUARD=on\n' > "${_root}/subject.sh"
  printf '[{"id":"probe.one","target":"subject.sh","find":"%s","replace":"GUARD=off","test":"true","why":"probe"}]\n' \
    "$1" > "${_root}/docs/scripts/mutations.json"
}

t_case "the real gate, driven by the real hook, passes a manifest that still applies"
_real_rig "GUARD=on"
_out="$(_run_hook 0 0)"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "every recorded mutation still applies"

t_case "the real gate, driven by the real hook, STOPS a push over a rotted entry"
_real_rig "GUARD=renamed-away"
_out="$(_run_hook 0 0)"
t_assert_contains "${_out}" "rc=1" "this is the rot class the repo keeps hitting; it must block"
t_assert_contains "${_out}" "probe.one" "and it must name the entry that rotted"

t_case "the real staleness pass runs no test, so it costs a read per entry"
# `"test": "false"` would fail every entry if the pass ran it, so a healthy verdict proves it did not.
cp "${REAL_GATE}" "${REAL_GATE%/*}/mutation_parse.py" "${REAL_GATE%/*}/mutation_shards.py" "${REAL_GATE%/*}/mutation_push.py" "${REAL_GATE%/*}/mutation_scope.py" "${REAL_GATE%/*}/mutation_workspace.py" "${REAL_GATE%/*}/mutation_manifest.py" "${REAL_GATE%/*}/strict_json.py" "${_root}/docs/scripts/"
printf 'GUARD=on\n' > "${_root}/subject.sh"
printf '[{"id":"probe.one","target":"subject.sh","find":"GUARD=on","replace":"GUARD=off","test":"false","why":"probe"}]\n' \
  > "${_root}/docs/scripts/mutations.json"
_out="$(_run_hook 0 0)"
t_assert_contains "${_out}" "every recorded mutation still applies"
t_assert_contains "${_out}" "rc=0"

t_summary
