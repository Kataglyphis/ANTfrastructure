#!/usr/bin/env bash
# run-lint-gates.sh and gates.sh graded on scope and vacuity: an aggregator's failure is green over nothing.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/gate-tree.sh"
t_private_tmpdir
SCRIPTS="${TESTS_DIR}/.."
GATE="${SCRIPTS}/run-lint-gates.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

_track_lint_fixture() {
  git -C "$1" init -q
  git -C "$1" add -A >/dev/null 2>&1
  printf '%s' "$1"
}

# A consumer with a vendored third_party/ subtree and one first-party file directly in third_party/.
_consumer() {
  local d; d="$(mktemp -d "${_work}/root.XXXXXX")"
  mkdir -p "${d}/scripts/lib" "${d}/third_party/Vendored/deep"
  printf '#!/usr/bin/env bash\ntrue\n' > "${d}/scripts/a.sh"
  printf '#!/usr/bin/env bash\ntrue\n' > "${d}/scripts/lib/b.sh"
  printf '#!/usr/bin/env bash\ntrue\n' > "${d}/third_party/Vendored/deep/c.sh"
  printf 'x\n' > "${d}/README.md"
  printf 'x\n' > "${d}/third_party/CMakeLists.txt"
  mkdir -p "${d}/aß-dir"; printf '#!/usr/bin/env bash\ntrue\n' > "${d}/aß-dir/d.sh"
  _track_lint_fixture "${d}"
}

t_case "the consumer root is mandatory and never inferred"
t_assert_eq "2" "$(t_rc bash "${GATE}")" \
  "a BASH_SOURCE-derived root resolves inside the submodule and grades ANTfrastructure"
t_assert_contains "$(t_out bash "${GATE}")" "consumer repo root is required"
t_assert_eq "2" "$(t_rc bash "${GATE}" "${_work}/does-not-exist")"
t_assert_eq "2" "$(t_rc bash "${GATE}" "${_work}")" \
  "a non-git root cannot produce a scope; it must say so rather than scan nothing"
t_assert_eq "2" "$(t_rc bash "${GATE}" "$(_consumer)" --nonsense)" \
  "an unknown flag must not be swallowed into a default scope"

# Sourced, not run: the gate binaries it would call each need a network bootstrap.
# shellcheck source=../run-lint-gates.sh
source "${GATE}"

_root="$(_consumer)"
_lint_gates_parse_args "${_root}"

t_case "the excluded prefix hides the vendored subtree, not the top-level file"
t_assert_eq "0" "$(t_rc _lint_gates_excluded third_party/Vendored/deep/c.sh)"
t_assert_eq "0" "$(t_rc _lint_gates_excluded third_party/CMakeLists.txt)"
t_assert_eq "1" "$(t_rc _lint_gates_excluded scripts/a.sh)"
t_assert_eq "1" "$(t_rc _lint_gates_excluded README.md)" \
  "a top-level file is never a prefix match, whatever it is called"

t_case "the shell list recurses and drops the vendored tree"
_files="$(_lint_gates_shell 2>/dev/null | sed -n 's/^  //p' | sort)"
t_assert_contains "${_files}" "scripts/a.sh"
t_assert_contains "${_files}" "scripts/lib/b.sh" \
  "a non-recursive glob covered scripts/*.sh only and still read as complete"
t_assert_contains "${_files}" "aß-dir/d.sh" \
  "git QUOTES a non-ASCII path unless -z is used, and the quoted string names nothing"
t_assert_eq "" "$(printf '%s\n' "${_files}" | grep 'third_party' || true)"

t_case "the consumer Ruff gate passes first-party shell scripts to embedded Python extraction"
_pyroot="$(_consumer)"
printf 'print("ok")\n' > "${_pyroot}/app.py"
git -C "${_pyroot}" add app.py >/dev/null 2>&1
_pystub="$(mktemp -d "${_work}/pystub.XXXXXX")/linux/scripts"
mkdir -p "${_pystub}"
cp "${SCRIPTS}/verify_python_exec_flag.py" "${SCRIPTS}/verify_blob_eol.py" "${_pystub}/"
cat > "${_pystub}/lint-python.sh" <<'SHELL_GATE'
printf '%s\n' "$@" > "${LINT_SCOPE_RECORD}"
SHELL_GATE
_pyargs="${_work}/python-args"
_consumer_python_args() {
  LINT_SCOPE_RECORD="${_pyargs}" _LINT_GATES_DIR="${_pystub}" _LINT_GATES_ROOT="$1" _lint_gates_python >/dev/null
}
_consumer_python_args "${_pyroot}"
t_assert_contains "$(cat "${_pyargs}")" "${_pyroot}/app.py"
t_assert_contains "$(cat "${_pyargs}")" "${_pyroot}/scripts/a.sh"
t_assert_eq "" "$(grep 'third_party[/\\]' "${_pyargs}" || true)" \
  "excluded vendor scripts must not reach the extractor"

t_case "a consumer with only shell scripts still runs the embedded Python gate"
_shellonly="$(_consumer)"
_consumer_python_args "${_shellonly}"
t_assert_contains "$(cat "${_pyargs}")" "${_shellonly}/scripts/a.sh"
t_assert_eq "" "$(grep '\.py$' "${_pyargs}" || true)"

t_case "the secret scope keeps the consumer's own file inside the vendored dir"
_export="$(mktemp -d "${_work}/export.XXXXXX")"
_lint_gates_tree_export "${_export}"
_scope="$(printf '%s\n' "${_LINT_GATES_SECRET_SCOPE[@]}")"
t_assert_contains "${_scope}" "third_party/CMakeLists.txt" \
  "dropping the whole prefix excluded the consumer's own file with the vendored tree"
t_assert_contains "${_scope}" "scripts"
t_assert_contains "${_scope}" "README.md"
t_assert_eq "" "$(printf '%s\n' "${_scope}" | grep -x 'third_party' || true)" \
  "the vendored directory itself must never be handed to gitleaks"
t_assert_eq 0 "$(t_rc test ! -e "${_export}/tree/third_party/Vendored")" "the vendored subtree is not even copied"

# Short of a real token's length, so the hub's own secret scan does not read this suite as a leak.
_PLANTED="token = ghp_fixture"
_secrets_stub="$(mktemp -d "${_work}/secrets.XXXXXX")"
gate_stub_secrets "${_secrets_stub}/lint-secrets.sh"
# <root>: the full secret gate over that tree, gitleaks a stand-in; output in _out, status in _rc.
_tree_secrets() {
  _lint_gates_parse_args "$1"
  _out="$(_LINT_GATES_DIR="${_secrets_stub}" _lint_gates_secrets 2>&1)"
  _rc=$?
}

t_case "CON286: an ignored file with a planted token is not reported, an untracked one that is not ignored is"
_leaky="$(_consumer)"
mkdir -p "${_leaky}/quality/.venv/lib" "${_leaky}/drafts"
printf 'x\n' > "${_leaky}/quality/pyproject.toml"
printf 'quality/.venv/\n' > "${_leaky}/.gitignore"
git -C "${_leaky}" add quality/pyproject.toml .gitignore >/dev/null 2>&1
printf '%s\n' "${_PLANTED}" > "${_leaky}/quality/.venv/lib/coreBundle.js"
_tree_secrets "${_leaky}"
t_assert_eq 0 "${_rc}" "a local virtualenv inside a tracked directory failed the gate on a dev host and passed in CI: ${_out}"
t_assert_contains "${_out}" "  quality" "the directory around the ignored file is still scanned"
printf '%s\n' "${_PLANTED}" > "${_leaky}/drafts/key.txt"
_tree_secrets "${_leaky}"
t_assert_eq 1 "${_rc}" "git add -A commits a file that is not ignored: ${_out}"
t_assert_contains "${_out}" "key.txt:github-pat"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep coreBundle || true)" "the ignored file stays unread beside a finding"

t_case "CON286: an unstaged edit is graded as the working tree holds it"
rm "${_leaky}/drafts/key.txt"
printf '%s\n' "${_PLANTED}" >> "${_leaky}/README.md"
_tree_secrets "${_leaky}"
t_assert_eq 1 "${_rc}" "the push ships what the working tree is committed as: ${_out}"
t_assert_contains "${_out}" "README.md:github-pat"
git -C "${_leaky}" checkout -q -- README.md

t_case "CON286: a deleted file and a nested repository are no content, and the scan still runs"
rm "${_leaky}/scripts/a.sh"
git init -q "${_leaky}/drafts/clone"
printf '%s\n' "${_PLANTED}" > "${_leaky}/drafts/clone/leak.txt"
_tree_secrets "${_leaky}"
t_assert_eq 0 "${_rc}" "a tracked file the working tree lacks has no bytes, and a nested repository is not this commit's: ${_out}"
t_assert_contains "${_out}" "  scripts"

t_case "CON286: a tree with no file outside its vendored subtree refuses to report green"
_vendored_only="$(mktemp -d "${_work}/vendored.XXXXXX")"
mkdir -p "${_vendored_only}/third_party/Vendored"
printf 'x\n' > "${_vendored_only}/third_party/Vendored/x.txt"
_track_lint_fixture "${_vendored_only}" >/dev/null
_tree_secrets "${_vendored_only}"
t_assert_eq 1 "${_rc}" "the staged gate passes over nothing, the tree gate must not: ${_out}"
t_assert_contains "${_out}" "refusing to report green over nothing"

t_case "an empty shell list FAILS instead of falling back to ANTfrastructure's own tree"
_empty="$(mktemp -d "${_work}/empty.XXXXXX")"
printf 'x\n' > "${_empty}/README.md"
_track_lint_fixture "${_empty}" >/dev/null
_lint_gates_parse_args "${_empty}"
# A green lint-shell.sh, as the real one is over a clean hub; a red one would hide a missing refusal.
_green="$(mktemp -d "${_work}/green.XXXXXX")"
printf '#!/usr/bin/env bash\nexit 0\n' > "${_green}/lint-shell.sh"
t_assert_eq "1" "$(_LINT_GATES_DIR="${_green}" t_rc _lint_gates_shell)" \
  "lint-shell.sh with zero file arguments lints ANTfrastructure and exits 0"

t_case "a no-shell consumer can opt in without invoking the shell linter"
_no_shell_marker="${_work}/shell-linter-called"
printf '#!/usr/bin/env bash\nprintf called > "${SHELL_CALL_MARKER}"\nexit 1\n' > "${_green}/lint-shell.sh"
_LINT_GATES_ALLOW_EMPTY_SHELL=0
_lint_gates_parse_args "${_empty}" --allow-empty-shell
t_assert_eq "1" "${_LINT_GATES_ALLOW_EMPTY_SHELL}"
t_assert_eq "0" "$(SHELL_CALL_MARKER="${_no_shell_marker}" _LINT_GATES_DIR="${_green}" t_rc _lint_gates_shell)" \
  "an empty opt-in must skip ShellCheck without falling back to the hub"
t_assert_contains "$(SHELL_CALL_MARKER="${_no_shell_marker}" _LINT_GATES_DIR="${_green}" t_out _lint_gates_shell)" "nothing to grade"
t_assert_eq "0" "$(t_rc test ! -f "${_no_shell_marker}")" \
  "the shell linter must not run with zero consumer files"
_LINT_GATES_ALLOW_EMPTY_SHELL=0

t_case "gates.sh: every gate runs, and the verdict is raised once at the end"
gate_reset "T"
run_gate "first" false
run_gate "second" true
run_gate "third" false
t_assert_eq "3" "${_GATE_RAN}" "stopping at the first failure costs one push per finding"
t_assert_eq "first third" "${_GATE_FAILURES[*]}"
t_assert_eq "1" "$(t_rc assert_gates)"

t_case "gates.sh: a batch in which NOTHING ran is not green"
gate_reset "T"
t_assert_eq "1" "$(t_rc assert_gates)" \
  "an aggregator that graded nothing reporting OK is the hazard, not an edge case"
t_assert_contains "$(t_out assert_gates)" "no gate ran"

# Shared-config gate: only its passing over nothing is pinned here; test-shared-config-sync.sh owns its verdicts.
_HUB="$(cd "${SCRIPTS}/../.." && pwd)"

_declaring() {  # _declaring <manifest-body> -> a git root carrying a faithful copy
  local d; d="$(mktemp -d "${_work}/decl.XXXXXX")"
  cp "${_HUB}/shared/config/.clang-format" "${d}/.clang-format"
  printf '%s\n' "$1" > "${d}/.antfrastructure-shared.manifest"
  _track_lint_fixture "${d}"
}

t_case "no manifest is a FAILURE, not a skip"
_lint_gates_parse_args "$(_consumer)"
t_assert_eq "1" "$(t_rc _lint_gates_shared_config)" \
  "the legacy fallback grades five root names the repo may never have taken; a green gate over nothing is what made this mechanism inert in the first place"
_out="$(t_out _lint_gates_shared_config)"
t_assert_contains "${_out}" "no .antfrastructure-shared.manifest"
t_assert_contains "${_out}" "antfrastructure-sh" \
  "the failure must spell the declaration, or it only says no"

t_case "a declared, faithful copy passes"
_lint_gates_parse_args "$(_declaring clang-format)"
t_assert_eq "0" "$(t_rc _lint_gates_shared_config)" \
  "it must be able to be green, or the reds prove only that it is broken"

t_case "a declared copy that drifted FAILS, and is named"
_drift="$(_declaring clang-format)"
printf '# an edit the consumer made locally\n' >> "${_drift}/.clang-format"
_lint_gates_parse_args "${_drift}"
t_assert_eq "1" "$(t_rc _lint_gates_shared_config)"
t_assert_contains "$(t_out _lint_gates_shared_config)" "DRIFTED .clang-format"

t_case "the gate is registered, so it cannot be defined and never called"
t_assert_contains "$(cat "${GATE}")" 'run_gate "shared-config drift" _lint_gates_shared_config'

# Mutation staleness reads a consumer's own manifests and runs none of their tests.
_recipes() {  # _recipes <find text> -> a consumer whose one recipe names that text in scripts/linux/subject.sh
  local d; d="$(_consumer)"
  mkdir -p "${d}/scripts/linux/tests/fixtures"
  printf 'GUARD=on\n' > "${d}/scripts/linux/subject.sh"
  printf '[{"id":"probe.guard","target":"scripts/linux/subject.sh","find":"%s","replace":"GUARD=off","test":"false","why":"probe"}]\n' "$1" \
    > "${d}/scripts/linux/tests/probe-mutations.json"
  git -C "${d}" add -A >/dev/null 2>&1
  printf '%s' "${d}"
}

t_case "a recipe whose find text is gone FAILS the gate, named with its manifest"
_lint_gates_parse_args "$(_recipes GUARD=renamed-away)"
t_assert_eq "1" "$(t_rc _lint_gates_mutation_staleness)" \
  "the consumer's mutation lane finds it only after the push"
_out="$(t_out _lint_gates_mutation_staleness)"
t_assert_contains "${_out}" "probe.guard" "the recipe to re-point"
t_assert_contains "${_out}" "scripts/linux/tests/probe-mutations.json" "and the manifest that holds it"

t_case "a recipe that still applies passes, and its test is not run"
_lint_gates_parse_args "$(_recipes GUARD=on)"
t_assert_eq "0" "$(t_rc _lint_gates_mutation_staleness)" \
  "the recipe's test is \`false\`: a pass proves the gate read the edit and ran nothing"
t_assert_contains "$(t_out _lint_gates_mutation_staleness)" "probe-mutations.json: 1 entr(ies), no test run"

t_case "only a tracked manifest directly in scripts/linux/tests is graded"
_nested="$(_recipes GUARD=on)"
sed 's/GUARD=on/GUARD=gone/' "${_nested}/scripts/linux/tests/probe-mutations.json" \
  > "${_nested}/scripts/linux/tests/fixtures/stale-mutations.json"
git -C "${_nested}" add -A >/dev/null 2>&1
cp "${_nested}/scripts/linux/tests/fixtures/stale-mutations.json" "${_nested}/scripts/linux/tests/untracked-mutations.json"
_lint_gates_parse_args "${_nested}"
t_assert_eq "0" "$(t_rc _lint_gates_mutation_staleness)" \
  "a suite's fixture manifest is stale on purpose, and a scratch file is not the repo's"
t_assert_eq "1" "$(t_out _lint_gates_mutation_staleness | grep -c -e 'mutations\.json: ')" "one manifest graded"

t_case "a consumer without a manifest passes, and says so"
_lint_gates_parse_args "$(_consumer)"
t_assert_eq "0" "$(t_rc _lint_gates_mutation_staleness)"
t_assert_contains "$(t_out _lint_gates_mutation_staleness)" "nothing to grade"

t_case "mutation staleness is registered for every consumer, behind no flag"
t_assert_eq "1" "$(grep -c '^  run_gate "mutation staleness" _lint_gates_mutation_staleness$' "${GATE}")" \
  "the reusable lint lane passes no flag for it, so a flag would leave CI without the check"

t_case "--staged is accepted and sets the flag; no flag, the full gates"
_LINT_GATES_STAGED=0
_lint_gates_parse_args "$(_consumer)" --staged
t_assert_eq "1" "${_LINT_GATES_STAGED}"
_LINT_GATES_STAGED=0
_lint_gates_parse_args "$(_consumer)"
t_assert_eq "0" "${_LINT_GATES_STAGED}"

t_case "--index belongs to --staged, and an index file that is not there is refused"
t_assert_eq "2" "$(t_rc bash "${GATE}" "$(_consumer)" --index "${_work}/no-such-index")" \
  "the full gates read the working tree, so an index there would be ignored in silence"
t_assert_eq "2" "$(t_rc bash "${GATE}" "$(_consumer)" --staged --index "${_work}/no-such-index")"
t_assert_contains "$(t_out bash "${GATE}" "$(_consumer)" --staged --index "${_work}/no-such-index")" "--index: no such file" \
  "git reads a missing index as an empty one, and an empty one has nothing staged"
t_assert_eq "2" "$(t_rc bash "${GATE}" "$(_consumer)" --staged --index)" "the flag takes the file"

t_case "gates.sh: a clean batch is green, and a missing command is a caller bug"
gate_reset "T"
run_gate "only" true
t_assert_eq "0" "$(t_rc assert_gates)" \
  "it must be able to be green, or the reds above prove only that it is broken"
t_assert_eq "2" "$(t_rc run_gate "nocmd")"

# A gate that could not run is neither pass nor failure; see docs/shared-script-libraries.md#gate-aggregation-01-coregatessh

t_case "gates.sh: gate_skip records the gate and its reason, and grades nothing"
gate_reset "T"
# t_out's record dies with its subshell; the bare call below is what marks this shell.
_skip_out="$(t_out gate_skip "clang-tidy" "not installed in this image")"
t_assert_contains "${_skip_out}" "SKIPPED"
t_assert_contains "${_skip_out}" "not installed in this image" \
  "a skip without its reason reads the same as a gate somebody quietly deleted"
gate_skip "clang-tidy" "not installed in this image" 2>/dev/null
t_assert_eq "clang-tidy" "${_GATE_SKIPPED[*]}"
t_assert_eq "0" "${_GATE_RAN}" \
  "counting a skip as a gate that RAN makes a batch of nothing but skips green"

t_case "gates.sh: the reason is optional, and gate_reset empties the bucket"
gate_reset "T"
gate_skip "bare" 2>/dev/null
t_assert_eq "bare" "${_GATE_SKIPPED[*]}"
gate_reset "T"
t_assert_eq "0" "${#_GATE_SKIPPED[@]}" \
  "a skip surviving gate_reset reds the NEXT batch over a tool it never wanted"

t_case "gates.sh: a skip is RED by default"
gate_reset "T"
run_gate "ran" true >/dev/null
gate_skip "missing-tool" "no such binary" 2>/dev/null
t_assert_eq "1" "$(t_rc assert_gates)" \
  "a silently tolerated skip is the 'allowed to fail' default the fleet rule forbids"
_skip_verdict="$(t_out assert_gates)"
t_assert_contains "${_skip_verdict}" "missing-tool"
t_assert_contains "${_skip_verdict}" "--tolerate-skips" \
  "the red must name the flag, or the only visible way out of it is to delete the gate"

t_case "gates.sh: --tolerate-skips is what makes that same batch green"
t_assert_eq "0" "$(t_rc assert_gates --tolerate-skips)" \
  "tolerance must be reachable, or the red above proves only that it is broken"
t_assert_contains "$(t_out assert_gates --tolerate-skips)" "1 skipped" \
  "a tolerated skip is still printed: tolerated is not the same as invisible"

t_case "gates.sh: a batch of ONLY skips is red even WITH --tolerate-skips"
gate_reset "T"
gate_skip "one" "absent" 2>/dev/null
gate_skip "two" "absent" 2>/dev/null
t_assert_eq "1" "$(t_rc assert_gates --tolerate-skips)" \
  "nothing was graded, so there is no result to tolerate - the vacuity rule outranks the flag"
t_assert_contains "$(t_out assert_gates --tolerate-skips)" "no gate ran"

t_case "gates.sh: --tolerate-skips does not tolerate a FAILURE sharing the batch"
gate_reset "T"
run_gate "broken" false >/dev/null 2>&1
gate_skip "absent" "no binary" 2>/dev/null
t_assert_eq "1" "$(t_rc assert_gates --tolerate-skips)"
t_assert_contains "$(t_out assert_gates --tolerate-skips)" "T FAILED (1 of 1): broken" \
  "one flag covering both buckets would make a missing tool a way to pass a failing one"

t_case "gates.sh: an unknown assert_gates flag is a caller bug, not a verdict"
gate_reset "T"
run_gate "ran" true >/dev/null
t_assert_eq "2" "$(t_rc assert_gates --tolerate-skip)" \
  "a near-miss flag swallowed as 'no flag given' silently re-arms the default it was meant to lift"
t_assert_eq "2" "$(t_rc assert_gates --fail-on-skip)" \
  "--fail-on-skip is the OLD spelling and is now the DEFAULT; accepting it would green batches it used to red"
t_assert_contains "$(t_out assert_gates --nonsense)" "unknown argument"

# run_gate's subshell keeps a helper's `exit 1` from unwinding the driver; a copy without it must die.
_GATES="${SCRIPTS}/01-core/gates.sh"
_subshell_hits() { grep -c '( "\$@" )' "$1" || true; }

_driver="${_work}/exiting-gate-driver.sh"
cat > "${_driver}" <<'DRIVER'
set -u
source "$1"
_erring() { echo "helper says no" >&2; exit 1; }
gate_reset "D"
run_gate "before" true
run_gate "erring" _erring
run_gate "after"  true
assert_gates
echo "VERDICT-REACHED rc=$?"
DRIVER

t_case "gates.sh: a gate whose command exits 1 does not kill the driver"
t_assert_eq "1" "$(_subshell_hits "${_GATES}")" \
  "the subshell this case is about is gone from the shipped file"
_shipped_out="$(bash "${_driver}" "${_GATES}" 2>&1)"
t_assert_contains "${_shipped_out}" "== after ==" \
  "the exit unwound the driver, so every gate after the erring one never ran"
t_assert_contains "${_shipped_out}" "D FAILED (1 of 3): erring" \
  "assert_gates has to be REACHED, and still name the one gate that failed"
t_assert_contains "${_shipped_out}" "VERDICT-REACHED rc=1"

t_case "gates.sh: and without the subshell that same driver dies mid-batch"
_bare="${_work}/gates-no-subshell.sh"
sed 's/^  ( "\$@" ) || status=\$?$/  "$@" || status=$?/' "${_GATES}" > "${_bare}"
t_assert_eq "0" "$(_subshell_hits "${_bare}")" \
  "the control copy still has the subshell, so this whole case would pass vacuously"
_bare_out="$(bash "${_driver}" "${_bare}" 2>&1)"
t_assert_eq "1" "$(t_rc bash "${_driver}" "${_bare}")"
t_assert_eq "" "$(printf '%s\n' "${_bare_out}" | grep 'VERDICT-REACHED' || true)" \
  "the control must die BEFORE its verdict; if it survives, the case above is not about the subshell"
t_assert_eq "" "$(printf '%s\n' "${_bare_out}" | grep '== after ==' || true)" \
  "and it must take the remaining gates with it - that loss is the cost being pinned"

# Ratchet gates are opt-in: a tree with no freeze files is red on its first run.
t_case "--ratchets is accepted and sets the flag; no flag, no ratchet"
_LINT_GATES_RATCHETS=0
_lint_gates_parse_args "$(_consumer)" --ratchets
t_assert_eq "1" "${_LINT_GATES_RATCHETS}"
_LINT_GATES_RATCHETS=0
_lint_gates_parse_args "$(_consumer)"
t_assert_eq "0" "${_LINT_GATES_RATCHETS}"

t_case "the ratchet gate is registered, and only behind the flag"
t_assert_contains "$(cat "${GATE}")" 'run_gate "ratchets" _lint_gates_ratchet'
t_assert_eq "0" "$(grep -c '^  run_gate "ratchets"' "${GATE}")" \
  "an unconditional registration reddens every consumer that has not seeded its freeze files"

t_case "consumer duplication is separately selectable without changing the ratchets contract"
_LINT_GATES_CODE_DUPES=0
_LINT_GATES_CODE_DUPES_REPORT=0
_lint_gates_parse_args "$(_consumer)" --code-dupes --code-dupes-report
t_assert_eq "1|1" "${_LINT_GATES_CODE_DUPES}|${_LINT_GATES_CODE_DUPES_REPORT}"
t_assert_contains "$(cat "${GATE}")" 'run_gate "code duplication" _lint_gates_code_dupes strict' \
  "the strict scanner must be independently reachable"
t_assert_contains "$(cat "${GATE}")" 'run_gate "code duplication report" _lint_gates_code_dupes report' \
  "the advisory scanner must be independently reachable"
t_assert_eq "0" "$(grep -c '_lint_gates_code_dupes || rc=1' "${GATE}")" \
  "the old ratchets contract must not suddenly fail on consumer duplication debt"
t_assert_contains "$(cat "${GATE}")" 'local args=(--root "${_LINT_GATES_ROOT}" --allow-empty --report)' \
  "the scanner must grade the caller root and emit the artifact"
t_assert_eq "0" "$(t_rc test -f "${_HUB}/docs/scripts/verify_code_dupes.py")"

t_case "every gate the ratchet step names ships beside the aggregator"
for _ratchet in "${_LINT_GATES_RATCHET_GATES[@]}"; do
  t_assert_eq "0" "$(t_rc test -f "${SCRIPTS}/${_ratchet}.py")" "${_ratchet}.py is named by the step and must exist"
  t_assert_contains "$(grep -c -- '--root' "${SCRIPTS}/${_ratchet}.py")" "" \
    "${_ratchet}.py must take --root, or the step grades the hub over a consumer"
  t_assert_eq "1" "$(grep -q -- '"--root"' "${SCRIPTS}/${_ratchet}.py" && echo 1 || echo 0)" \
    "${_ratchet}.py must take --root, or the step grades the hub over a consumer"
done

# Scan-root rule 2: an empty scan is the caller's decision, so the aggregator allows it once, out loud.
t_case "an empty *.sh scan is allowed once by the aggregator, not eight times in silence"
t_assert_contains "$(cat "${GATE}")" 'gate_scope.assert_non_empty(RELS, ROOT, ["*.sh"], "allow", "ratchets")' \
  "the one owner of rule 2 must be asked, not re-implemented in bash"
t_assert_contains "$(cat "${GATE}")" '_lint_gates_ratchet_scope' \
  "the ratchet step must consult the scope before running any gate"
_noshell="$(mktemp -d "${_work}/noshell.XXXXXX")"
printf 'x\n' > "${_noshell}/README.md"
git -C "${_noshell}" init -q
t_git_commit "${_noshell}"
_LINT_GATES_PY=""
if _lint_gates_interpreter >/dev/null 2>&1; then
  _LINT_GATES_ROOT="${_noshell}"
  t_assert_eq "1" "$(t_rc _lint_gates_ratchet_scope)" \
    "no tracked shell is 'nothing to grade', which is rc 1, not a refusal"
  t_assert_contains "$(t_out _lint_gates_ratchet_scope)" "nothing to grade" \
    "silence over an empty scope is what rule 2 exists to forbid"
  t_assert_eq "0" "$(t_rc _lint_gates_ratchet)" \
    "the step is green, and no gate ran"
  _LINT_GATES_ROOT="$(_consumer)"
  t_assert_eq "0" "$(t_rc _lint_gates_ratchet_scope)" \
    "a consumer that HAS shell must still be graded"
  _LINT_GATES_ROOT="${_work}"
  t_assert_eq "2" "$(t_rc _lint_gates_ratchet_scope)" \
    "a root that is not a checkout is a broken call, not an empty one"
fi

# _consumer_plus <path> <text>...: a consumer with each path written as its text plus a newline, and tracked.
_consumer_plus() {
  local d; d="$(_consumer)"
  while [ "$#" -ge 2 ]; do
    mkdir -p "$(dirname "${d}/$1")" && printf '%s\n' "$2" > "${d}/$1"
    shift 2
  done
  git -C "${d}" add -A >/dev/null 2>&1
  printf '%s' "${d}"
}
# _limited <max> <Src/main.cpp text>: quality-report.toml forbids std::cout under Src/ beyond max; tools/ is free.
_limited() {
  _consumer_plus Src/main.cpp "$2" tools/allowed.cpp 'std::cout << 1;' quality-report.toml \
    "$(printf 'schema_version = 1\n[[metric]]\nname = "direct_stdout"\nkind = "pattern"\npattern = %s\ninclude = ["Src/*"]\nmax = %s' \
      "'\\bstd::cout\\b'" "$1")"
}
_pattern_gate() { _LINT_GATES_ROOT="$1" _LINT_GATES_PY="" _lint_gates_pattern_limits; }

t_case "a pattern row with max = 0 fails on a planted match and names its file and line"
_d="$(_limited 0 $'int main() {\n  std::cout << "hi";\n}')"
t_assert_eq "1" "$(t_rc _pattern_gate "${_d}")" "a match of a max = 0 row must fail the lint gates, not only be reported"
t_assert_contains "$(t_out _pattern_gate "${_d}")" "Src/main.cpp:2:" "the finding names file and line"
t_assert_eq "" "$(t_out _pattern_gate "${_d}" | grep 'tools/allowed.cpp' || true)" \
  "a match outside the row's include is not the row's"

t_case "a clean tree, a match within max, and a repo without the file pass"
t_assert_eq "0" "$(t_rc _pattern_gate "$(_limited 0 'int main() { return 0; }')")"
t_assert_eq "0" "$(t_rc _pattern_gate "$(_limited 1 'std::cout << 1;')")" "one match under max = 1 holds"
t_assert_eq "1" "$(t_rc _pattern_gate "$(_limited 1 $'std::cout << 1;\nstd::cout << 2;')")" "two under max = 1 fail"
t_assert_contains "$(t_out _pattern_gate "$(_consumer)")" "nothing to enforce"

t_case "a max that is no whole number of zero or more fails instead of lifting the limit"
for _bad in true -1 '"0"'; do
  t_assert_eq "1" "$(t_rc _pattern_gate "$(_limited "${_bad}" 'std::cout << 1;')")" "max = ${_bad} is malformed"
done
t_assert_contains "$(t_out _pattern_gate "$(_limited true 'x')")" "max must be a whole number"

# _named <rule> <Src/engine/load.cpp text>: quality-report.toml binds Src/ to one of the hub's named rules.
_named() {
  _consumer_plus Src/engine/load.cpp "$2" quality-report.toml \
    "$(printf 'schema_version = 1\n[[metric]]\nname = "throwing"\nkind = "pattern"\nuse = "%s"\ninclude = ["Src/*"]\nmax = 0' "$1")"
}

t_case "a row binds a named rule of the hub, and an unknown name fails instead of matching nothing"
_d="$(_named cxx-throwing-filesystem 'std::filesystem::create_directories(dir);')"
t_assert_eq "1" "$(t_rc _pattern_gate "${_d}")" "a throwing overload under a max = 0 rule must fail"
t_assert_contains "$(t_out _pattern_gate "${_d}")" "1 match(es) of cxx-throwing-filesystem, at most 0 allowed"
t_assert_contains "$(t_out _pattern_gate "${_d}")" "Src/engine/load.cpp:1:" "the finding names file and line"
t_assert_eq "0" "$(t_rc _pattern_gate "$(_named cxx-throwing-filesystem 'std::filesystem::create_directories(dir, ec);')")" \
  "the error_code overload does not throw"
_d="$(_named cxx-throwing-filesytem 'int main() { return 0; }')"
t_assert_eq "1" "$(t_rc _pattern_gate "${_d}")" "a misspelled rule must not pass a clean tree"
t_assert_contains "$(t_out _pattern_gate "${_d}")" "the hub has no rule 'cxx-throwing-filesytem'"

t_case "run-lint-gates.sh registers the pattern limits gate"
t_assert_contains "$(cat "${GATE}")" 'run_gate "pattern limits" _lint_gates_pattern_limits'

t_case "the Python gates run under PREFLIGHT_PYTHON, and a dead interpreter is named"
_LINT_GATES_PY=""
t_assert_eq "1" "$(PREFLIGHT_PYTHON=/nonexistent/python t_rc _lint_gates_interpreter)"
t_assert_contains "$(PREFLIGHT_PYTHON=/nonexistent/python t_out _lint_gates_interpreter)" "PREFLIGHT_PYTHON" \
  "the failure must name the knob that fixes it"

t_case "a working PREFLIGHT_PYTHON is published verbatim, a command line included"
# The probe's own hint is a multi-word PREFLIGHT_PYTHON, so it must reach the call sites unquoted.
_fakepy="$(mktemp -d)/fakepy"
printf '#!/bin/sh\nexit 0\n' > "${_fakepy}"; chmod +x "${_fakepy}"
_LINT_GATES_PY=""
PREFLIGHT_PYTHON="${_fakepy}" _lint_gates_interpreter
t_assert_eq "${_fakepy}" "${_LINT_GATES_PY}" "single-word interpreter published"
_LINT_GATES_PY=""
PREFLIGHT_PYTHON="${_fakepy} --flag" _lint_gates_interpreter
t_assert_eq "${_fakepy} --flag" "${_LINT_GATES_PY}" "multi-word interpreter published as one command line"
t_assert_eq "0" "$(grep -c '"\${_LINT_GATES_PY}"' "${GATE}")" \
  "the interpreter must be expanded UNQUOTED at every call site, or the hint the probe gives cannot work"

t_case "the probe did not shadow the ruff gate: _lint_gates_python is defined once and registered as ruff"
t_assert_eq "1" "$(grep -c '^_lint_gates_python() {' "${GATE}")" "one definition, the ruff scope"
t_assert_contains "$(cat "${GATE}")" 'run_gate "ruff" _lint_gates_python'
t_assert_eq "1" "$(grep -c '^_lint_gates_interpreter() {' "${GATE}")" "the probe has its own name"

t_summary
