#!/usr/bin/env bash
# proof_receipt.py and ci-proof-receipt.sh over throwaway repos and keys; not covered: GitHub's own API, runner or ref storage.
set -u
# test-deps: docs/scripts/*.py
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless "ssh-keygen (openssh-client)" command -v ssh-keygen
SCRIPTS="${TESTS_DIR}/.."
PR="${SCRIPTS}/proof_receipt.py"
WRAP="${SCRIPTS}/ci-proof-receipt.sh"
NS='namespaces="kataglyphis-proof-receipt"'
W="$(t_mktemp -d)"
declare out rc

ssh-keygen -q -t ed25519 -N '' -C owner -f "${W}/key"
ssh-keygen -q -t ed25519 -N '' -C other -f "${W}/forger"
printf 'owner %s %s\n' "${NS}" "$(cat "${W}/key.pub")" > "${W}/signers"

# _repo <dir>: a develop commit carrying the two scripts the receipts read, with a bare origin.
_repo() {
  mkdir -p "$1/linux/scripts"
  git -C "$1" init -q -b develop
  cp "${PR}" "${SCRIPTS}/preflight.sh" "$1/linux/scripts/"
  printf 'logs/\n' > "$1/.gitignore"
  t_git_commit "$1"
  git init -q --bare "$1.origin"
  git -C "$1" remote add origin "$1.origin"
  git -C "$1" push -q origin develop
  git -C "$1" update-ref refs/remotes/origin/develop HEAD
}

# _gates <dir> [skip]: every preflight gate but skip, as --gate arguments.
_gates() {
  bash "$1/linux/scripts/preflight.sh" --list-gates | awk -v skip="${2:-}" '$0 != skip { print "--gate=" $0 }'
}

# _record <dir> [record args]: a receipt for HEAD's tree, signed with the owner's test key.
_record() {
  local d="$1"; shift
  out="$(python3 "${PR}" --root "${d}" record --key "${W}/key" --start-tree "$(git -C "${d}" rev-parse 'HEAD^{tree}')" "$@" 2>&1)"
  rc=$?
}

# _extract <dir> <receipts-dir>: every local receipt of HEAD's tree, one sub-directory each.
_extract() {
  local ref
  mkdir -p "$2"
  for ref in $(git -C "$1" for-each-ref --format='%(refname)' "refs/proofs/$(git -C "$1" rev-parse 'HEAD^{tree}')/"); do
    mkdir -p "$2/${ref##*/}"
    git -C "$1" show "${ref}:receipt.json" > "$2/${ref##*/}/receipt.json"
    git -C "$1" show "${ref}:receipt.json.sig" > "$2/${ref##*/}/receipt.json.sig"
  done
}

# _verify <dir> <receipts-dir> <job> [base-tree] [scope] [selection]
_verify() {
  local scope=()
  [ -z "${5:-}" ] || scope=(--scope "$5" --selection-sha256 "${6:-}")
  out="$(cd "$1" && python3 "${PR}" verify --tree "$(git rev-parse 'HEAD^{tree}')" --job "$3" --base-tree "${4:-}" \
    "${scope[@]}" --receipts "$2" --signers "${W}/signers" --principal owner 2>&1)"
  rc=$?
}

R="${W}/repo"; _repo "${R}"
mapfile -t ALL < <(_gates "${R}" mutations)
EXTRAS=(--gate ci:verify-uv-exports --gate ci:check-webdav-types)

t_case "a full preflight receipt plus the job's extra steps proves the preflight job"
_record "${R}" "${ALL[@]}" "${EXTRAS[@]}"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "proof-receipt: "
_extract "${R}" "${W}/ok"
_verify "${R}" "${W}/ok" preflight
t_assert_eq 0 "${rc}"
t_assert_eq 1 "$(printf '%s' "${out}" | wc -w)"

t_case "the same receipt proves no pr-mutations job: it ran no mutant"
_verify "${R}" "${W}/ok" pr-mutations "$(git -C "${R}" rev-parse 'HEAD^{tree}')"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "mutations (a full run: the pull request's mutation scope is full)"

t_case "a wrong gate list: a PREFLIGHT_ONLY run lacks gates, so the job runs in full"
P="${W}/partial"; _repo "${P}"
_record "${P}" --gate=shellcheck "${EXTRAS[@]}"
_extract "${P}" "${W}/partial-r"
_verify "${P}" "${W}/partial-r" preflight
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "gates without a valid receipt: "
t_assert_contains "${out}" "code-dupes"

t_case "partial runs on the same tree add up"
_record "${P}" "${ALL[@]}"
rm -rf "${W}/partial-r"; _extract "${P}" "${W}/partial-r"
_verify "${P}" "${W}/partial-r" preflight
t_assert_eq 0 "${rc}"
t_assert_eq 2 "$(printf '%s' "${out}" | wc -w)"

# _resign <dir> <key> [python-edit]: a copy of the valid receipts at dir, edited, then signed again with key.
_resign() {
  local d
  cp -R "${W}/ok" "$1"; d="$(ls "$1")"
  [ -z "${3:-}" ] || python3 -c "import json, sys
p = sys.argv[1]; b = json.load(open(p)); $3
open(p, 'w').write(json.dumps(b, indent=1, sort_keys=True) + '\\n')" "$1/${d}/receipt.json"
  rm -f "$1/${d}/receipt.json.sig"
  ssh-keygen -q -Y sign -f "$2" -n kataglyphis-proof-receipt "$1/${d}/receipt.json"
}

t_case "a receipt signed against another gate list is refused, though its signature holds"
_resign "${W}/gl" "${W}/key" 'b["gate_list_sha256"] = "0" * 64'
_verify "${R}" "${W}/gl" preflight
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "recorded against another gate list"

t_case "a forged receipt: signed by a key the owner does not hold"
_resign "${W}/forged" "${W}/forger"
_verify "${R}" "${W}/forged" preflight
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "signature does not verify for owner"

t_case "a tampered receipt: one gate added after signing"
X="${W}/tampered"; cp -R "${W}/partial-r" "${X}"
for d in "${X}"/*; do sed -i 's/"shellcheck"/"shellcheck", "code-dupes"/' "${d}/receipt.json"; done
_verify "${P}" "${X}" preflight
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "signature does not verify"

t_case "a stale tree: a receipt for the parent tree proves nothing once a commit lands"
S="${W}/stale"; _repo "${S}"
_record "${S}" "${ALL[@]}" "${EXTRAS[@]}"
_extract "${S}" "${W}/stale-r"
printf 'new\n' > "${S}/new.txt"; t_git_commit "${S}"
_verify "${S}" "${W}/stale-r" preflight
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" ", this run is tree "

t_case "record refuses a dirty work tree and a tree that moved during the run"
D="${W}/dirty"; _repo "${D}"
start="$(git -C "${D}" rev-parse 'HEAD^{tree}')"
printf 'x\n' > "${D}/untracked.txt"
_record "${D}" "${ALL[@]}"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "the work tree differs from HEAD"
t_git_commit "${D}"
out="$(python3 "${PR}" --root "${D}" record --key "${W}/key" --start-tree "${start}" --gate=shellcheck 2>&1)"; rc=$?
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "HEAD's tree moved during the run"
t_assert_eq "" "$(git -C "${D}" for-each-ref refs/proofs/)"

t_case "no signing key: no receipt and no failure"
out="$(python3 "${PR}" --root "${D}" record --key "${W}/absent" --start-tree x --gate=shellcheck 2>&1)"; rc=$?
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "no signing key at ${W}/absent, so no receipt"

t_case "a sharded mutation run proves no mutations"
M="${W}/mut"; _repo "${M}"
_record "${M}" --gate=mutations --gate=shellcheck --mutation-shard 1/12
_extract "${M}" "${W}/mut-r"
t_assert_no_grep "$(ls -d "${W}/mut-r"/*)/receipt.json" '"mutations"'
t_assert_grep "$(ls -d "${W}/mut-r"/*)/receipt.json" '"shellcheck"'

SEL="$(printf 'ab%.0s' {1..32})"
t_case "record refuses pr-mutations without the selected scope, the selection digest and the base"
B="${W}/base"; _repo "${B}"
basetree="$(git -C "${B}" rev-parse 'HEAD^{tree}')"
printf 'y\n' > "${B}/y.txt"; t_git_commit "${B}"
_record "${B}" --gate=pr-mutations --base origin/develop
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "pr-mutations needs --scope selected and the --selection-sha256"
_record "${B}" --gate=pr-mutations --base origin/develop --scope full --selection-sha256 "${SEL}"
t_assert_eq 1 "${rc}" "a full scope is proved only by the whole mutation gate"
_record "${B}" --gate=pr-mutations --scope selected --selection-sha256 "${SEL}"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "pr-mutations needs the --base"
t_assert_eq "" "$(git -C "${B}" for-each-ref refs/proofs/)"

t_case "pr-mutations: its selection over the same base tree proves a selected scope; another base, selection or a full scope does not"
_record "${B}" --gate=pr-mutations --base origin/develop --scope selected --selection-sha256 "${SEL}"
t_assert_eq 0 "${rc}" "${out}"
_extract "${B}" "${W}/base-r"
_verify "${B}" "${W}/base-r" pr-mutations "${basetree}" selected "${SEL}"
t_assert_eq 0 "${rc}" "${out}"
_verify "${B}" "${W}/base-r" pr-mutations "$(git -C "${B}" rev-parse 'HEAD^{tree}')" selected "${SEL}"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "mutations (full, or pr-mutations of selection ababababab"
_verify "${B}" "${W}/base-r" pr-mutations "${basetree}" selected "$(printf 'cd%.0s' {1..32})"
t_assert_eq 1 "${rc}" "a narrower selection than the pull request's"
_verify "${B}" "${W}/base-r" pr-mutations "${basetree}" full "${SEL}"
t_assert_eq 1 "${rc}" "a full-scope pull request needs the whole mutation gate"
t_assert_contains "${out}" "mutations (a full run: the pull request's mutation scope is full)"
_verify "${B}" "${W}/base-r" pr-mutations "${basetree}"
t_assert_eq 1 "${rc}" "no scope given is a full scope"
_record "${B}" --gate=mutations
rm -rf "${W}/base-r"; _extract "${B}" "${W}/base-r"
_verify "${B}" "${W}/base-r" pr-mutations "$(git -C "${B}" rev-parse 'HEAD^{tree}')" full
t_assert_eq 0 "${rc}" "a full mutation run proves a full scope"

# --- the CI wrapper over GitHub's merge commit ---

# _merge <dir> <base>: check out GitHub's merge commit of HEAD into base.
_merge() {
  git -C "$1" -c user.email=t@t -c user.name=t checkout -q --detach \
    "$(git -C "$1" -c user.email=t@t -c user.name=t commit-tree 'HEAD^{tree}' -p "$2" -p HEAD -m merge)"
}

# _pr <dir> <path> [content] [<path> <content>]...: develop with the scripts, a branch writing each path, its merge commit checked out.
_pr() {
  local d="$1" base; shift
  _repo "${d}"
  base="$(git -C "${d}" rev-parse HEAD)"
  while [ "$#" -gt 0 ]; do
    mkdir -p "$(dirname "${d}/$1")"; printf '%s\n' "${2:-x}" > "${d}/$1"
    shift; [ "$#" -eq 0 ] || shift
  done
  t_git_commit "${d}"
  _merge "${d}" "${base}"
}

STUB="$(t_mktemp -d)"
t_write_exec_stub "${STUB}/gh"
printf "cat '%s'\n" "${W}/gh-keys" >> "${STUB}/gh"
cp "${W}/key.pub" "${W}/gh-keys"

# _wrap <dir> <job> [VAR=value]...: the wrapper as the workflow runs it, the owner's pull request by default.
_wrap() {
  local d="$1" job="$2"; shift 2
  : > "${W}/output"; : > "${W}/summary"
  out="$(cd "${d}" && env PATH="${STUB}:${PATH}" GITHUB_OUTPUT="${W}/output" GITHUB_STEP_SUMMARY="${W}/summary" \
    EVENT_NAME=pull_request BASE_REF=develop OWNER=owner REPOSITORY=o/hub HEAD_REPO=o/hub \
    ACTOR=owner TRIGGERING_ACTOR=owner PR_AUTHOR=owner "$@" bash "${WRAP}" "${job}" 2>&1)"
  rc=$?
}

C="${W}/ci"; _pr "${C}" notes/x.txt
_record "${C}" "${ALL[@]}" "${EXTRAS[@]}"
git -C "${C}" push -q origin 'refs/proofs/*:refs/proofs/*'

t_case "the owner's pull request with a valid receipt is proved, and the summary says so"
_wrap "${C}" preflight
t_assert_eq 0 "${rc}"
t_assert_eq "proved=true" "$(cat "${W}/output")"
t_assert_contains "$(cat "${W}/summary")" "Proved locally by receipt "

t_case "a non-owner author, actor or re-runner falls back to the full run"
for who in ACTOR TRIGGERING_ACTOR PR_AUTHOR; do
  _wrap "${C}" preflight "${who}=renovate[bot]"
  t_assert_eq "proved=false" "$(cat "${W}/output")"
  t_assert_contains "${out}" "renovate[bot] is not the owner owner"
done

t_case "a fork, a push, or promotion to main falls back to the full run"
_wrap "${C}" preflight HEAD_REPO=someone/hub
t_assert_contains "$(cat "${W}/output")" "proved=false"
t_assert_contains "${out}" "is a fork"
_wrap "${C}" preflight EVENT_NAME=push
t_assert_contains "${out}" "is not a pull request"
_wrap "${C}" preflight BASE_REF=main
t_assert_contains "${out}" "promotion to main always runs in full"
t_assert_eq "proved=false" "$(cat "${W}/output")"

t_case "a forged receipt on the remote falls back to the full run"
FC="${W}/ci-forged"; _pr "${FC}" notes/x.txt
out="$(python3 "${PR}" --root "${FC}" record --key "${W}/forger" --start-tree "$(git -C "${FC}" rev-parse 'HEAD^{tree}')" "${ALL[@]}" "${EXTRAS[@]}" 2>&1)"
git -C "${FC}" push -q origin 'refs/proofs/*:refs/proofs/*'
_wrap "${FC}" preflight
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "signature does not verify"

t_case "a stale tree on the remote falls back to the full run"
SC="${W}/ci-stale"; _pr "${SC}" notes/x.txt
_record "${SC}" "${ALL[@]}" "${EXTRAS[@]}"
git -C "${SC}" push -q origin 'refs/proofs/*:refs/proofs/*'
sbase="$(git -C "${SC}" rev-parse 'HEAD^1')"
printf 'z\n' > "${SC}/z.txt"; t_git_commit "${SC}"
_merge "${SC}" "${sbase}"
_wrap "${SC}" preflight
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "no receipt for tree"

t_case "a wrong gate list on the remote falls back to the full run"
WC="${W}/ci-partial"; _pr "${WC}" notes/x.txt
_record "${WC}" --gate=shellcheck "${EXTRAS[@]}"
git -C "${WC}" push -q origin 'refs/proofs/*:refs/proofs/*'
_wrap "${WC}" preflight
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "gates without a valid receipt"

t_case "a workflow change always runs on a runner, receipt or not"
GC="${W}/ci-gh"; _pr "${GC}" .github/workflows/x.yml
_record "${GC}" "${ALL[@]}" "${EXTRAS[@]}"
git -C "${GC}" push -q origin 'refs/proofs/*:refs/proofs/*'
_wrap "${GC}" preflight
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "changes .github/workflows/x.yml, which only a runner can prove"

t_case "a pull request that loosens proof_receipt.py is still judged by the base branch's copy"
LC="${W}/ci-loose"; _pr "${LC}" linux/scripts/proof_receipt.py 'print("loose")'
_record "${LC}" --gate=shellcheck
git -C "${LC}" push -q origin 'refs/proofs/*:refs/proofs/*'
_wrap "${LC}" preflight
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "gates without a valid receipt"

DOCS="${TESTS_DIR}/../../../docs/scripts"
# _selector_pr <dir> <path> <content>...: _pr whose develop carries the hub's mutation selector and one recipe on src/a.sh.
_selector_pr() {
  mkdir -p "$1/docs/scripts/mutations.d" "$1/src"
  cp "${DOCS}"/*.py "$1/docs/scripts/"
  printf 'GUARD=on\n' > "$1/src/a.sh"
  printf 'grep -q GUARD=on src/a.sh\n' > "$1/src/test-a.sh"
  printf '[{"id": "probe.a", "target": "src/a.sh", "find": "GUARD=on", "replace": "GUARD=off", "test": "bash src/test-a.sh", "why": "probe"}]\n' \
    > "$1/docs/scripts/mutations.d/src__a.sh.json"
  _pr "$@"
}

# _hand_receipt <dir>: a pr-mutations receipt recorded by hand from the selection the tree's own selector prints.
_hand_receipt() {
  local printed
  printed="$(cd "$1" && PYTHONDONTWRITEBYTECODE=1 python3 docs/scripts/verify_mutations.py --root . \
    --manifest docs/scripts/mutations.d --push-range 'HEAD^1...HEAD' --print-scope)"
  _record "$1" --gate=pr-mutations --base 'HEAD^1' --scope selected \
    --selection-sha256 "$(sed -n 's/^selection_sha256=//p' <<< "${printed}")"
  git -C "$1" push -q origin 'refs/proofs/*:refs/proofs/*'
}

t_case "pr-mutations: a receipt of the pull request's own selection skips the job's steps"
MS="${W}/ci-selected"; _selector_pr "${MS}" src/a.sh 'GUARD=on # edit'
_hand_receipt "${MS}"
t_assert_eq 0 "${rc}" "${out}"
_wrap "${MS}" pr-mutations
t_assert_eq "proved=true" "$(cat "${W}/output")" "${out}"

t_case "pr-mutations: a narrower receipt on a full-scope pull request does not skip the shards"
MF="${W}/ci-full"; _selector_pr "${MF}" src/a.sh 'GUARD=on # edit' docs/scripts/mutation_new.py '# new'
_hand_receipt "${MF}"
t_assert_eq 0 "${rc}" "${out}"
_wrap "${MF}" pr-mutations
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "the pull request's mutation scope is full"
_record "${MF}" --gate=mutations
git -C "${MF}" push -q origin 'refs/proofs/*:refs/proofs/*'
_wrap "${MF}" pr-mutations
t_assert_eq "proved=true" "$(cat "${W}/output")" "a full mutation run proves a full scope"

t_case "pr-mutations: a pull request that loosens its selector is scoped by the base branch's copy"
ML="${W}/ci-loose-scope"; _selector_pr "${ML}" src/a.sh 'GUARD=on # edit' docs/scripts/mutation_scope.py \
  "$(sed "s/print(f\"scope={'full' if scope.full else 'selected'}\")/print(\"scope=selected\")/" "${DOCS}/mutation_scope.py")"
t_assert_contains "$(cat "${ML}/docs/scripts/mutation_scope.py")" 'print("scope=selected")'
_hand_receipt "${ML}"
_wrap "${ML}" pr-mutations
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "the pull request's mutation scope is full"

t_case "an owner with no signing key on GitHub falls back to the full run"
: > "${W}/gh-keys"
_wrap "${C}" preflight
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "has no SSH signing key on GitHub"
cp "${W}/key.pub" "${W}/gh-keys"

t_case "a checkout that is not GitHub's merge commit falls back to the full run"
git -C "${C}" checkout -q --detach 'HEAD^2'
_wrap "${C}" preflight
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "is not GitHub's merge commit"

t_summary
