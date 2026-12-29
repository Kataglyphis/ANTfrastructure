#!/usr/bin/env bash
# Real pushes into a local bare remote through the real hook and gate: scope, Chrome delegation, coverage line, refusals. Does not start Chrome. See docs/mutation-gate.md#the-pre-push-hook
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
GATE="docs/scripts/verify_mutations.py"
REPO="${TESTS_DIR%/linux/scripts/tests}"
HOOKS="${REPO}/linux/host-config/git-hooks"
unset PREPUSH_MUTATION_JOBS GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX

_work="$(t_mktemp -d)"
_g() { git -C "${_work}/repo" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null "$@"; }
_push() { git -C "${_work}/repo" -c core.hooksPath="${HOOKS}" push -q origin develop 2>&1; }
_tip() { git -C "${_work}/remote.git" rev-parse develop; }
_gate() { (cd "${_work}/repo" && python3 "${GATE}" "$@" 2>&1); }

_entry() {  # <id> <target> <find> <replace> <test>
  printf '{"id":"%s","target":"%s","find":"%s","replace":"%s","test":"%s","why":"probe"}' "$1" "$2" "$3" "$4" "$5"
}
_manifest() {  # <entry json...>
  local IFS=,
  printf '[%s]\n' "$*" > "${_work}/repo/docs/scripts/mutations.json"
}

# The marker is split so this suite is not classified as a Chrome suite itself.
_chrome_marker="t_skip_unless_""chrome"
_webgpu_marker="# mutation-gate: needs a WebGPU ""adapter"
_rig() {
  rm -rf "${_work}/repo" "${_work}/remote.git"
  git init -q --bare -b develop "${_work}/remote.git"
  git init -q -b develop "${_work}/repo"
  _g remote add origin "${_work}/remote.git"
  local r="${_work}/repo"
  mkdir -p "${r}/docs/scripts" "${r}/linux/scripts/tests"
  cp "${REPO}/docs/scripts/"{verify_mutations,mutation_parse,mutation_scope,mutation_shards,mutation_push,mutation_workspace,mutation_manifest,strict_json}.py "${r}/docs/scripts/"
  cp "${REPO}/linux/scripts/"{verify_comment_size,gate_scope,quality_allow}.py "${REPO}/linux/scripts/comment-size.allow" "${r}/linux/scripts/"
  echo 'exit 0' > "${r}/linux/scripts/tests/test-doc-numbers.sh"
  echo 'exit 0' > "${r}/linux/scripts/tests/run-tests.sh"
  # The develop-red guard asks GitHub; test-develop-red-guard.sh proves it, this rig only needs it to pass.
  echo 'raise SystemExit(0)' > "${r}/linux/scripts/develop_red_guard.py"
  echo 'GUARD=on' > "${r}/plain.sh"
  echo 'GUARD=on' > "${r}/chrome.sh"
  echo 'GUARD=on' > "${r}/other.sh"
  echo 'grep -q GUARD=on plain.sh' > "${r}/plain-test.sh"
  # A suite that fails unmutated: a run of it would fail the gate, which is how these prove it never ran.
  printf '%s\n%s\nexit 1\n' "${_webgpu_marker}" "${_chrome_marker}" > "${r}/chrome-test.sh"
  echo 'GUARD=on' > "${r}/browser.sh"
  printf '%s\ngrep -q GUARD=on browser.sh\n' "${_chrome_marker}" > "${r}/browser-test.sh"
  echo 'exit 1' > "${r}/other-test.sh"
  _manifest "$(_entry probe.plain plain.sh GUARD=on GUARD=off 'bash plain-test.sh')" \
            "$(_entry probe.chrome chrome.sh GUARD=on GUARD=off 'bash chrome-test.sh')" \
            "$(_entry probe.other other.sh GUARD=on GUARD=off 'bash other-test.sh')" \
            "$(_entry probe.browser browser.sh GUARD=on GUARD=off 'bash browser-test.sh')"
  _g add -A
  _g commit -qm base
  _g push -q origin develop
}

t_case "a failure in the middle of a long run is named with its reason"
_excerpt="$(cd "${REPO}/docs/scripts" && python3 -c '
from mutation_push import output_excerpt
ok = "\n".join("  [ ok ] {} %d" % n for n in range(1, 10))
print(output_excerpt(ok.format(*["before"] * 9) + "\n  [FAIL] it broke\n    Expected: 1\n" + ok.format(*["after"] * 9)))')"
t_assert_contains "${_excerpt}" "before 3 | ... |   [FAIL] it broke |     Expected: 1 |   [ ok ] after 7"
t_assert_eq "0" "$(printf '%s\n' "${_excerpt}" | grep -c 'before 9')"

t_case "a push proves what it changes and hands WebGPU-adapter suites to CI, with the count"
_rig
echo '# edit' >> "${_work}/repo/plain.sh"
echo '# edit' >> "${_work}/repo/chrome.sh"
_g commit -qam change
_out="$(_push)"; _rc=$?
t_assert_eq "0" "${_rc}" "the push went through: ${_out}"
t_assert_eq "$(_g rev-parse HEAD)" "$(_tip)"
t_assert_contains "${_out}" "delegated 1 entr(ies) to CI, needs a WebGPU adapter: bash chrome-test.sh"
t_assert_contains "${_out}" "coverage: proved 1 of 2 selected; 1 delegated to CI, 0 skipped by this host; the manifest holds 4"
t_assert_contains "${_out}" "bites   probe.plain"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -e ': the whole manifest' -e 'every recorded mutation is caught')" "a push scope never claims full coverage"
t_assert_contains "${_out}" "run-in-ci-image.sh" "the delegated proof can be run by hand"

t_case "without the flag the same WebGPU suite runs: delegation is what kept it off the host"
t_assert_eq "1" "$(t_rc _gate --push-range HEAD~1...HEAD)"

t_case "a Chrome suite without the WebGPU marker is proved here, delegation flag or not"
_out="$(_gate --delegate-webgpu --only probe.browser 2>&1)"
t_assert_contains "${_out}" "coverage: proved 1 of 1 selected; 0 delegated to CI" "the keyring fix lets Chrome run on the build host"

t_case "a push that changes no recipe's files runs no suite, and says proved 0"
_rig
echo x > "${_work}/repo/notes.txt"
_g add -A
_g commit -qm notes
_out="$(_push)"; _rc=$?
t_assert_eq "0" "${_rc}" "${_out}"
t_assert_contains "${_out}" "nothing selected"
t_assert_contains "${_out}" "The nightly run proves the rest for this range: unknown path notes.txt" "the hook names the path that no recipe reads"

t_case "a push that changes the runner proves its selection here and names why CI proves every entry"
_rig
echo '# edit' >> "${_work}/repo/docs/scripts/mutation_shards.py"
_g commit -qam runner
_out="$(_push)"; _rc=$?
t_assert_eq "0" "${_rc}" "${_out}"
t_assert_contains "${_out}" "CI proves the whole manifest for this range: core file docs/scripts/mutation_shards.py"

t_case "uncommitted edits are not push scope"
_rig
echo '# edit' >> "${_work}/repo/other.sh"
_g add other.sh
echo '# edit' >> "${_work}/repo/plain.sh"
t_assert_contains "$(_gate --push-range HEAD...HEAD)" "nothing selected" "neither staged nor edited files are in a committed range"
t_assert_contains "$(_gate --changed --base HEAD)" "FAIL" "--changed keeps its by-hand meaning, staged and edited included"
_g reset -q --hard

t_case "a recipe added or edited on old code is proved by the push that adds it"
_rig
_manifest "$(_entry probe.plain plain.sh GUARD=on GUARD=off 'bash plain-test.sh')" \
          "$(_entry probe.chrome chrome.sh GUARD=on GUARD=off 'bash chrome-test.sh')" \
          "$(_entry probe.other other.sh GUARD=on GUARD=off 'bash other-test.sh')" \
          "$(_entry probe.new plain.sh GUARD=on GUARD=gone 'bash plain-test.sh')"
_g commit -qam recipe
_out="$(_gate --push-range HEAD~1...HEAD)"
t_assert_contains "${_out}" "bites   probe.new"
t_assert_contains "${_out}" "proved 1 of 1 selected" "the three unchanged recipes stay out of scope"
_manifest "$(_entry probe.plain plain.sh GUARD=on GUARD=edited 'bash plain-test.sh')" \
          "$(_entry probe.chrome chrome.sh GUARD=on GUARD=off 'bash chrome-test.sh')" \
          "$(_entry probe.other other.sh GUARD=on GUARD=off 'bash other-test.sh')" \
          "$(_entry probe.new plain.sh GUARD=on GUARD=gone 'bash plain-test.sh')"
_g commit -qam edit
t_assert_contains "$(_gate --push-range HEAD~1...HEAD)" "bites   probe.plain" "an edited recipe is a changed recipe"

t_case "a surviving mutation stops the push and the remote stays put"
_rig
_before="$(_tip)"
echo 'exit 0' > "${_work}/repo/plain-test.sh"
_g commit -qam weaken
_out="$(_push)"; _rc=$?
t_assert_eq "1" "${_rc}"
t_assert_eq "${_before}" "$(_tip)"
t_assert_contains "${_out}" "SURVIVED"

t_case "the real comment-size gate stops a two-line comment the commit hook never saw"
_rig
_before="$(_tip)"
printf '# one\n# two\nGUARD=on\n' > "${_work}/repo/plain.sh"
_g commit -qam comment
_out="$(_push)"; _rc=$?
t_assert_eq "1" "${_rc}" "${_out}"
t_assert_eq "${_before}" "$(_tip)"
t_assert_contains "${_out}" "over one line"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'bites')" "no mutation runs after it"

t_case "a remote that moved since the last fetch refuses before any proof"
_rig
git clone -q "${_work}/remote.git" "${_work}/other"
git -C "${_work}/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m parallel
git -C "${_work}/other" push -q origin develop
rm -rf "${_work}/other"
echo '# edit' >> "${_work}/repo/plain.sh"
_g commit -qam late
_out="$(_push)"; _rc=$?
t_assert_eq "1" "${_rc}"
t_assert_contains "${_out}" "refused before any proof"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'bites')"

_push_ref() { git -C "${_work}/repo" -c core.hooksPath="${HOOKS}" push -q origin "$1" 2>&1; }
_has_ref() { git -C "${_work}/remote.git" rev-parse -q --verify "refs/heads/$1" >/dev/null && echo yes || echo no; }

t_case "a branch that merged develop proves its own change, not develop's"
_rig
_g checkout -qb feat
echo '# feat' >> "${_work}/repo/plain.sh"
_g commit -qam feat
_g push -q origin feat
_g checkout -q develop
# other-test.sh fails unmutated, like a develop entry already red there: selecting it fails the push.
echo '# develop' >> "${_work}/repo/other.sh"
_g commit -qam develop
_g push -q origin develop
_g checkout -q feat
_g merge -q --no-edit develop
_out="$(_push_ref feat)"; _rc=$?
t_assert_eq "0" "${_rc}" "${_out}"
t_assert_contains "${_out}" "--push-range origin/develop..."
t_assert_contains "${_out}" "bites   probe.plain"
t_assert_eq "0" "$(grep -c probe.other <<< "${_out}")" "the merge brought other.sh in from develop"
t_assert_eq "$(_g rev-parse HEAD)" "$(git -C "${_work}/remote.git" rev-parse feat)"
t_assert_contains "$(_gate --push-range origin/develop...HEAD)" "proved 1 of 1 selected" "the PR check's range selects what the hook does"

t_case "a clone without origin/develop fetches it, and never counts from main"
_rig
_g push -q origin develop:main
_g fetch -q origin
_g update-ref -d refs/remotes/origin/develop
_g checkout -qb feat
echo '# feat' >> "${_work}/repo/plain.sh"
_g commit -qam feat
_out="$(_push_ref feat)"; _rc=$?
t_assert_eq "0" "${_rc}" "${_out}"
t_assert_contains "${_out}" "proved 1 of 1 selected"
t_assert_eq "$(_tip)" "$(_g rev-parse refs/remotes/origin/develop)" "the hook fetched develop"
git -C "${_work}/remote.git" symbolic-ref HEAD refs/heads/main
git -C "${_work}/remote.git" update-ref -d refs/heads/develop
_g update-ref -d refs/remotes/origin/develop
_g checkout -qb feat2
_out="$(_push_ref feat2)"; _rc=$?
t_assert_eq "1" "${_rc}" "${_out}"
t_assert_contains "${_out}" "origin/develop is missing and could not be fetched"
t_assert_eq "0" "$(grep -c -e 'origin/main' -e 'bites' <<< "${_out}")" "main would select thousands of entries this push never touched"
t_assert_eq "no" "$(_has_ref feat2)"

t_case "a pwsh suite goes to CI on a host without pwsh, before its mutant's parse, and runs here where pwsh is"
_rig
echo 'GUARD=on' > "${_work}/repo/ps.sh"
echo '$guard = 1' > "${_work}/repo/mod.psm1"
_manifest "$(_entry probe.ps ps.sh GUARD=on GUARD=off 'pwsh -NoProfile -File ps-test.ps1')" \
          "$(_entry probe.psm mod.psm1 'guard = 1' 'guard = 2' 'pwsh -NoProfile -File ps-test.ps1')"
_g add -A
_g commit -qm pwsh
# A PATH with python3 and nothing else is a host without pwsh, even on a runner that has one.
mkdir -p "${_work}/nopwsh" "${_work}/bin"
ln -sf "$(command -v python3)" "${_work}/nopwsh/python3"
_out="$(PATH="${_work}/nopwsh" _gate --delegate-webgpu --only probe.ps --only probe.psm)"
t_assert_contains "${_out}" "delegated 2 entr(ies) to CI, needs pwsh, which this host lacks: pwsh -NoProfile -File ps-test.ps1"
t_assert_contains "${_out}" "2 delegated to CI"
t_assert_eq "0" "$(grep -c 'cannot be checked to parse' <<< "${_out}")" "a PowerShell mutant is parsed where it is proved"
t_case "without --delegate-webgpu, a pwsh test on a host without pwsh is named on the line the commit hook reruns in the image on"
_out="$(PATH="${_work}/nopwsh" _gate --only probe.ps)"
t_assert_contains "${_out}" "FAIL: pwsh is not on PATH, so 1 selected test(s) cannot run here: probe.ps" \
  "its exit 127 would read as a vacuous bite, which the hook cannot tell from a weak test"
t_assert_eq 1 "$(PATH="${_work}/nopwsh" t_rc _gate --only probe.ps)"

# A stand-in program first on PATH. Windows' cmd and Python only find one with a file ending, so it gets a .cmd too.
_stand_in() {
  printf '%s\n' '#!/usr/bin/env bash' "$2" > "${_work}/bin/$1"
  chmod +x "${_work}/bin/$1"
  printf '@bash "%%~dp0%s" %%*\r\n' "$1" > "${_work}/bin/$1.cmd"
}
# This pwsh runs the suite: the recipe is proved here.
_stand_in pwsh 'grep -q GUARD=on ps.sh'
_out="$(PATH="${_work}/bin:${PATH}" _gate --delegate-webgpu --only probe.ps)"
t_assert_contains "${_out}" "coverage: proved 1 of 1 selected; 0 delegated to CI"
t_assert_eq "True False False True" "$(cd "${_work}/repo/docs/scripts" && python3 -c '
import mutation_push as m
print(*(m.needs_pwsh(c) for c in ("pwsh -File a.ps1", "bash test-pwsh.sh", "python3 x_pwsh.py", "subprocess.run([\x27pwsh\x27])")))')"
# A suite that demands pwsh through the harness needs it too; split like the Chrome marker, so this one is not.
printf '%s\n' 't_skip_unless "PowerShell 7" command -v'' pwsh' > "${_work}/repo/needs-pwsh.sh"
t_assert_eq "True False" "$(cd "${_work}/repo/docs/scripts" && python3 -c '
import mutation_push as m, sys
print(m.needs_pwsh("bash needs-pwsh.sh", sys.argv[1]), m.needs_pwsh("bash plain-test.sh", sys.argv[1]))' "${_work}/repo")"
# A bash test on a PowerShell module: the parse check reads that target with pwsh, so it is set aside like the others.
t_assert_eq "True False" "$(cd "${_work}/repo/docs/scripts" && python3 -c '
import mutation_push as m, sys
print(m.entry_needs_pwsh({"target": "mod.psm1", "test": "bash plain-test.sh"}, sys.argv[1]), m.entry_needs_pwsh({"target": "lib.sh", "test": "bash plain-test.sh"}, sys.argv[1]))' "${_work}/repo")"

t_case "a suite that demands Gradle goes to CI on a host without it, and runs here where Gradle is"
_rig
echo 'GUARD=on' > "${_work}/repo/app.gradle"
# Split like the Chrome marker, so that this suite does not demand Gradle itself.
printf '%s\n' ': t_skip_unless "gradle, and its JDK" gradle'' --version' 'grep -q GUARD=on app.gradle' > "${_work}/repo/gradle-test.sh"
_manifest "$(_entry probe.gradle app.gradle GUARD=on GUARD=off 'bash gradle-test.sh')"
_g add -A
_g commit -qm gradle
_out="$(PATH="${_work}/nopwsh" _gate --delegate-webgpu --only probe.gradle)"
t_assert_contains "${_out}" "delegated 1 entr(ies) to CI, needs gradle, which this host lacks: bash gradle-test.sh"
t_assert_contains "${_out}" "0 of 1 selected; 1 delegated to CI"
t_assert_contains "${_out}" "by hand: python3 docs/scripts/verify_mutations.py --only probe.gradle" "no image carries Gradle's command"
_stand_in gradle ''
_out="$(PATH="${_work}/bin:${PATH}" _gate --delegate-webgpu --only probe.gradle)"
t_assert_contains "${_out}" "coverage: proved 1 of 1"

t_case "a push budget proves the cheapest commands that fit and hands the rest to CI, by name"
_rig
printf '{"bash plain-test.sh": {"baseline": 2, "per_entry": 3}, "bash other-test.sh": {"baseline": 40, "per_entry": 50}}\n' \
  > "${_work}/repo/docs/scripts/mutation-costs.json"
_out="$(_gate --delegate-webgpu --push-budget 60 --only probe.plain --only probe.other)"; _rc=$?
t_assert_eq "0" "${_rc}" "the red, dear suite never ran: ${_out}"
t_assert_contains "${_out}" "bites   probe.plain"
t_assert_contains "${_out}" "delegated 1 entr(ies) to CI, over this host's push budget: bash other-test.sh"
t_assert_contains "${_out}" "coverage: proved 1 of 2 selected; 1 delegated to CI"
_out="$(_gate --delegate-webgpu --push-budget 95 --only probe.plain --only probe.other)"; _rc=$?
t_assert_eq "1" "${_rc}" "5 + 90 seconds fit, so the red suite runs and fails"
_out="$(_gate --delegate-webgpu --push-budget 1 --only probe.plain)"
t_assert_contains "${_out}" "coverage: proved 1 of 1 selected; 0 delegated to CI" "the cheapest command runs even past the budget"
t_assert_eq "2" "$(t_rc _gate --push-budget 60 --only probe.plain)" "a budget without delegation has nowhere to hand entries"

t_case "only a run that proved every entry may call itself whole, and CI's shards cannot delegate"
_rig
_manifest "$(_entry probe.plain plain.sh GUARD=on GUARD=off 'bash plain-test.sh')"
_g commit -qam one
_out="$(_gate)"
t_assert_contains "${_out}" "coverage: proved 1 of 1: the whole manifest"
t_assert_contains "${_out}" "every recorded mutation is caught"
_manifest "$(_entry probe.plain plain.sh GUARD=on GUARD=off 'bash plain-test.sh')" "$(_entry probe.two plain.sh GUARD=on GUARD=two 'bash plain-test.sh')"
_out="$(_gate --only probe.two)"
t_assert_contains "${_out}" "coverage: proved 1 of 1 selected; 0 delegated to CI, 0 skipped by this host; the manifest holds 2"
t_assert_contains "${_out}" "that is not the whole manifest"
_g commit -qam two
t_assert_eq "2" "$(t_rc _gate --delegate-webgpu --shard 0/2)" "a shard that delegates would shrink the only full proof"
t_assert_eq "2" "$(t_rc _gate --push-range nosuchref...HEAD)" "a failed diff is not an empty push"
t_assert_eq "2" "$(t_rc _gate --push-range HEAD)" "a range without its two ends is refused"

t_case "the real tree: one suite goes to CI everywhere, one more without Gradle, and CI's calls do not delegate"
_webgpu_suites="$(cd "${REPO}/docs/scripts" && python3 -c '
import mutation_manifest, mutation_push, sys
root = sys.argv[1]
cmds = {e["test"] for e in mutation_manifest.load(mutation_manifest.default_manifest())}
print(" ".join(sorted({c.rsplit("/", 1)[-1].split()[0] for c in cmds if mutation_push.needs_webgpu(c, root)})))' "${REPO}")"
t_assert_eq "test-ort-web-loader-chrome.sh" "${_webgpu_suites}" "the other Chrome suites run here before a push"
_gradle_suites="$(cd "${REPO}/docs/scripts" && python3 -c '
import mutation_manifest, mutation_push, sys
mutation_push.shutil.which = lambda _name: None
cmds = {e["test"] for e in mutation_manifest.load(mutation_manifest.default_manifest())}
print(*sorted(c for c in cmds if mutation_push.needs_gradle(c, sys.argv[1])))' "${REPO}")"
t_assert_eq "bash linux/scripts/tests/test-android-image-sdk.sh" "${_gradle_suites}" "the suites a host without Gradle hands to CI"
for _f in linux/scripts/preflight.sh .github/workflows/mutation-gates.yml; do
  t_assert_eq "0" "$(grep -c -e '--delegate-webgpu' -e '--push-range' -e '--push-budget' "${REPO}/${_f}")" "${_f} proves every entry"
done
t_assert_eq "0" "$(cat "${REPO}/.github/workflows/linux-x64.yml" "${REPO}/linux/scripts/preflight-ci.sh" | grep -c -e '--delegate-webgpu' -e '--push-budget' -e RUN_TESTS_BUDGET)" "CI is where entries are handed, so no CI job delegates"
t_assert_eq "2" "$(grep -c -e '--push-range' "${REPO}/.github/workflows/linux-x64.yml")" "only the pull request job scopes, in its scope step and its run; the shards prove every entry"

_external_gate() {
  python3 "${REPO}/${GATE}" --root "${_work}/repo" --manifest "${_work}/repo/docs/scripts/mutations.json" "$@" 2>&1
}

t_case 'an explicit external root supplies staged change selection as well as execution'
_rig
printf '# external staged edit\n' >> "${_work}/repo/plain.sh"
_g add plain.sh
_out="$(_external_gate --changed --base HEAD)"; _rc=$?
t_assert_eq 0 "$_rc" "$_out"
t_assert_contains "$_out" 'bites   probe.plain'
t_assert_contains "$_out" 'proved 1 of 1'

t_case 'an explicit external root supplies push-range history as well as execution'
_rig
base="$(_g rev-parse HEAD)"
printf '# external committed edit\n' >> "${_work}/repo/plain.sh"
_g commit -qam external-scope
_out="$(_external_gate --push-range "${base}...HEAD")"; _rc=$?
t_assert_eq 0 "$_rc" "$_out"
t_assert_contains "$_out" 'bites   probe.plain'
t_assert_contains "$_out" 'proved 1 of 1'

t_summary
