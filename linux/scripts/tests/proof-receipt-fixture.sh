#!/usr/bin/env bash
# What the proof receipt suites share: the owner's and a forger's key, a stubbed gh, a receipt for a tree, and the CI script's call. Sourced after test-harness.sh.
# shellcheck disable=SC2034 # the suites read out and rc.
SCRIPTS="${TESTS_DIR}/.."
PR="${SCRIPTS}/proof_receipt.py"
WRAP="${SCRIPTS}/ci-proof-receipt.sh"
NS='namespaces="kataglyphis-proof-receipt"'
W="$(t_mktemp -d)"
declare out rc

ssh-keygen -q -t ed25519 -N '' -C owner -f "${W}/key"
ssh-keygen -q -t ed25519 -N '' -C other -f "${W}/forger"
printf 'owner %s %s\n' "${NS}" "$(cat "${W}/key.pub")" > "${W}/signers"

# _publish <dir>: its files as the first commit of develop, on a bare origin too.
_publish() {
  t_git_commit "$1"
  git init -q --bare "$1.origin"
  git -C "$1" remote add origin "$1.origin"
  git -C "$1" push -q origin develop
}

# _record <dir> [record args]: a receipt for HEAD's tree, signed with the owner's test key.
_record() {
  local d="$1"; shift
  out="$(python3 "${PR}" --root "${d}" record --key "${W}/key" --start-tree "$(git -C "${d}" rev-parse 'HEAD^{tree}')" "$@" 2>&1)"
  rc=$?
}

# _merge <dir> <base>: check out GitHub's merge commit of HEAD into base.
_merge() {
  git -C "$1" -c user.email=t@t -c user.name=t checkout -q --detach \
    "$(git -C "$1" -c user.email=t@t -c user.name=t commit-tree 'HEAD^{tree}' -p "$2" -p HEAD -m merge)"
}

STUB="$(t_mktemp -d)"
t_write_exec_stub "${STUB}/gh"
printf "cat '%s'\n" "${W}/gh-keys" >> "${STUB}/gh"
cp "${W}/key.pub" "${W}/gh-keys"

# _wrap <dir> <arguments> [VAR=value]...: the CI script as a workflow runs it, the owner's pull request by default.
_wrap() {
  local d="$1" job; read -r -a job <<< "$2"; shift 2
  : > "${W}/output"; : > "${W}/summary"
  out="$(cd "${d}" && env PATH="${STUB}:${PATH}" GITHUB_OUTPUT="${W}/output" GITHUB_STEP_SUMMARY="${W}/summary" \
    EVENT_NAME=pull_request BASE_REF=develop OWNER=owner REPOSITORY=o/hub HEAD_REPO=o/hub \
    ACTOR=owner TRIGGERING_ACTOR=owner PR_AUTHOR=owner "$@" bash "${WRAP}" "${job[@]}" 2>&1)"
  rc=$?
}
