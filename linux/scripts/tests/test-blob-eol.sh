#!/usr/bin/env bash
# verify_blob_eol.py grades committed or staged blobs against their base blob; see docs/line-endings.md#the-crlf-blobs-gate
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare WORK
t_fixture_workspace_init WORK REPO_ROOT || exit 1
GATE="${REPO_ROOT}/linux/scripts/verify_blob_eol.py"
PY="${PREFLIGHT_PYTHON:-python3}"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO=""
# _repo <name>: a repo whose first commit holds LF text, a CRLF text and a binary; every later byte is chosen by the case.
_repo() {
  REPO="${WORK}/$1"
  git init -q -b develop "${REPO}"
  printf 'one\ntwo\n' > "${REPO}/lf.json"
  printf 'one\r\ntwo\r\n' > "${REPO}/was-crlf.txt"
  printf 'GIF\0one\ntwo\n' > "${REPO}/blob.bin"
  t_git_commit "${REPO}"
}
_commit() { t_git_commit "${REPO}"; }

OUT=""; rc=0
# shellcheck disable=SC2086  # PREFLIGHT_PYTHON may be a command line
_gate() { rc=0; OUT="$(${PY} "${GATE}" --root "${REPO}" "$@" 2>&1)" || rc=$?; }

t_case "a CRLF blob over an LF base is refused, named, and the fix is printed"
_repo crlf
printf 'one\r\ntwo\r\n' > "${REPO}/lf.json"
printf 'one\r\ntwo\r\nthree\r\n' > "${REPO}/was-crlf.txt"; _commit damage
_gate
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "CR in 1 committed blob(s)"
t_assert_contains "${OUT}" "  lf.json"
t_assert_contains "${OUT}" "git add --renormalize"
t_assert_contains "${OUT}" "core.autocrlf=false clone"
t_assert_eq "0" "$(printf '%s' "${OUT}" | grep -c 'was-crlf.txt')" "a base that already had CR is not damage"

t_case "one CR line among LF lines over an LF base is refused too"
_repo mixed
printf 'one\ntwo\r\n' > "${REPO}/lf.json"; _commit damage
_gate
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "  lf.json"

t_case "a renamed file that gained CR is refused under its new name"
_repo rename
git -C "${REPO}" mv lf.json moved.json
printf 'one\r\ntwo\r\n' > "${REPO}/moved.json"; _commit rename
_gate
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "  moved.json"

t_case "a renormalized follow-up commit passes: the tree is graded, not each commit"
_repo renorm
printf 'one\r\ntwo\r\n' > "${REPO}/lf.json"; _commit damage
git -C "${REPO}" -c core.autocrlf=true add --renormalize lf.json
git -C "${REPO}" commit -qm renormalize
t_assert_eq "0" "$(git -C "${REPO}" cat-file blob HEAD:lf.json | tr -cd '\r' | wc -c)" "the renormalize stored LF"
_gate --base HEAD~2
t_assert_eq "0" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "no committed blob gained CR over an LF base"

t_case "-text and eol=crlf attributed files may carry CR"
_repo attrs
printf 'notext.json -text\ncrlf.json text eol=crlf\n' > "${REPO}/.gitattributes"
printf 'one\ntwo\n' > "${REPO}/notext.json"; cp "${REPO}/notext.json" "${REPO}/crlf.json"; _commit attrs
printf 'one\r\ntwo\r\n' > "${REPO}/notext.json"; cp "${REPO}/notext.json" "${REPO}/crlf.json"
# eol=crlf normalizes on add, so its CR blob is stored the way a non-git tool would store it.
_sha="$(git -C "${REPO}" hash-object -w --no-filters crlf.json)"
git -C "${REPO}" add notext.json
git -C "${REPO}" update-index --cacheinfo "100644,${_sha},crlf.json"
git -C "${REPO}" commit -qm crlf
t_assert_eq "2" "$(git -C "${REPO}" cat-file blob HEAD:crlf.json | tr -cd '\r' | wc -c)" "the eol=crlf blob really holds CR"
_gate
t_assert_eq "0" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "2 changed blob(s) graded"

t_case "a blob that is binary on either side may carry CR"
_repo binary
printf 'one\ntwo\n' > "${REPO}/becomes.bin"; _commit text
printf 'GIF\0one\r\ntwo\r\n' > "${REPO}/becomes.bin"
printf 'one\r\ntwo\r\n' > "${REPO}/blob.bin"; _commit binary
_gate
t_assert_eq "0" "${rc}" "a NUL in the new blob, or in the base blob, means binary: ${OUT}"
t_assert_contains "${OUT}" "2 changed blob(s) graded"

t_case "a new CRLF file has no base blob and is not graded"
_repo newfile
printf 'one\r\n' > "${REPO}/new.json"; _commit new
_gate
t_assert_eq "0" "${rc}" "${OUT}"

t_case "the default base is the merge-base with origin/develop"
_repo mergebase
printf 'one\r\ntwo\r\n' > "${REPO}/lf.json"; _commit damage
git -C "${REPO}" update-ref refs/remotes/origin/develop HEAD~1
git -C "${REPO}" commit -q --allow-empty -m later
_gate
t_assert_eq "1" "${rc}" "HEAD's parent is clean, so only the merge-base sees the damage: ${OUT}"
t_assert_contains "${OUT}" "at $(git -C "${REPO}" rev-parse HEAD~2) is LF"

t_case "on develop itself the base is HEAD's first parent"
_repo parent
printf 'one\r\ntwo\r\n' > "${REPO}/lf.json"; _commit damage
git -C "${REPO}" update-ref refs/remotes/origin/develop HEAD
_gate
t_assert_eq "1" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "at $(git -C "${REPO}" rev-parse HEAD~1) is LF"

t_case "no base at all is a loud failure, not an empty pass"
_repo nobase
_gate
t_assert_eq "2" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "no base to grade HEAD against"

t_case "--staged grades the index against HEAD, not the working tree"
_repo staged
printf 'one\r\ntwo\r\n' > "${REPO}/lf.json"
git -C "${REPO}" add lf.json
printf 'one\ntwo\n' > "${REPO}/lf.json"
_gate --staged
t_assert_eq "1" "${rc}" "CRLF staged, LF on disk: the commit would carry the CR: ${OUT}"
t_assert_contains "${OUT}" "CR in 1 staged blob(s) whose base blob at HEAD is LF"
git -C "${REPO}" -c core.autocrlf=true add --renormalize lf.json
printf 'one\r\ntwo\r\n' > "${REPO}/lf.json"
_gate --staged
t_assert_eq "0" "${rc}" "renormalized in the index, CRLF on disk only: ${OUT}"

t_case "--staged reads the index's .gitattributes"
_repo stagedattr
printf 'lf.json -text\n' > "${REPO}/.gitattributes"
printf 'one\r\ntwo\r\n' > "${REPO}/lf.json"
git -C "${REPO}" add .gitattributes lf.json
_gate --staged
t_assert_eq "0" "${rc}" "the -text attribute is staged with the file: ${OUT}"

t_case "--staged on a first commit has nothing to grade"
REPO="${WORK}/first"; git init -q "${REPO}"
printf 'one\r\n' > "${REPO}/a.json"; git -C "${REPO}" add a.json
_gate --staged
t_assert_eq "0" "${rc}" "${OUT}"
t_assert_contains "${OUT}" "no HEAD (first commit)"

t_summary
