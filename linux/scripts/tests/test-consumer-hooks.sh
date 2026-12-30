#!/usr/bin/env bash
# The consumer hook pair under real git commits and pushes, over a hub copy whose downloaded linters are stubs; not covered: shellcheck, actionlint, gitleaks and ruff themselves. See docs/adopting-in-a-new-project.md#the-git-hooks-by-reference
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/gate-tree.sh"
t_private_tmpdir
HUB="${TESTS_DIR%/linux/scripts/tests}"
HOOKS_REL=third_party/ANTfrastructure/shared/linux/templates/git-hooks
# A hook or a CI runner that starts this suite must not hand its own git or CI state to the fixtures.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT CI
# Sourced for the gate lists and the notice function; the hooks run the copy inside each fixture.
# shellcheck source=../run-lint-gates.sh
source "${HUB}/linux/scripts/run-lint-gates.sh"

_work="$(t_mktemp -d)"
# A developer's global core.hooksPath or signing key must not decide what a fixture's git does.
: > "${_work}/gitconfig"
export GIT_CONFIG_GLOBAL="${_work}/gitconfig" GIT_CONFIG_NOSYSTEM=1
# An owned ancestor proves empty fixtures cannot inherit the checkout that owns TMPDIR.
git -C "${_work}" init -q -b fixture || exit 1
GIT_CEILING_DIRECTORIES="$(git -C "${_work}" rev-parse --show-toplevel)" || exit 1
export GIT_CEILING_DIRECTORIES
# Every stub appends here: a shell stub its name, a Python stub its arguments.
export HOOK_TEST_ARGV="${_work}/calls.log" HOOK_TEST_GATE_RC=0 HOOK_TEST_STALE_RC=0
_REAL=(shared/linux/templates/git-hooks/pre-commit shared/linux/templates/git-hooks/pre-push
  linux/scripts/run-lint-gates.sh linux/scripts/01-core/gates.sh linux/scripts/01-core/python-probe.sh
  linux/scripts/gate_scope.py linux/scripts/quality_allow.py linux/scripts/verify_large_files.py
  linux/scripts/verify_python_exec_flag.py linux/scripts/verify_blob_eol.py
  linux/scripts/lint_gates_table.py linux/scripts/quality_report_model.py
  docs/scripts/verify_mutations.py docs/scripts/mutation_parse.py docs/scripts/mutation_shards.py
  docs/scripts/mutation_push.py docs/scripts/mutation_scope.py docs/scripts/mutation_workspace.py docs/scripts/mutation_manifest.py docs/scripts/strict_json.py linux/scripts/verify-shell-eol.sh
  linux/scripts/lib/consumer-hook-container.sh linux/scripts/lib/log-bootstrap.sh linux/scripts/01-core/logging.sh)
# Short of a real token's length, so the hub's own secret scan does not read this suite as a leak.
_TOKEN="ghp_fixture"

# <path>: a green shell gate that records its name.
_stub_sh() {
  mkdir -p "$(dirname "$1")"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "${0##*/}" >> "${HOOK_TEST_ARGV}"\n' > "$1"
}

# <dir>: the real hooks, aggregator and offline gates, their modes kept; a gate that needs a downloaded linter is a stub.
_hub_copy() {
  local d="$1" rel
  for rel in "${_REAL[@]}"; do
    mkdir -p "${d}/$(dirname "${rel}")"
    cp -p "${HUB}/${rel}" "${d}/${rel}"
  done
  for rel in lint-workflows.sh lint-python.sh; do _stub_sh "${d}/linux/scripts/${rel}"; done
  # --list-files only classifies paths, by suffix here, so it is logged apart from a lint run.
  printf '#!/usr/bin/env bash\nif [ "${1-}" = --list-files ]; then echo "lint-shell.sh --list-files" >> "${HOOK_TEST_ARGV}"; shift; for f in "$@"; do case "$f" in *.sh) echo "$f" ;; esac; done; exit 0; fi\nprintf "%%s\\n" "${0##*/}" >> "${HOOK_TEST_ARGV}"\n' \
    > "${d}/linux/scripts/lint-shell.sh"
  _stub_sh "${d}/shared/config/sync-shared-config.sh"
  gate_stub_secrets "${d}/linux/scripts/lint-secrets.sh"
  for rel in docs/scripts/sync_versions.py docs/scripts/verify_doc_dupes.py linux/scripts/verify_readme_length.py \
    linux/scripts/verify_readme_badges.py linux/scripts/verify_consumer_lanes.py linux/scripts/verify_doc_prose.py \
    linux/scripts/verify_pattern_limits.py \
    "${_LINT_GATES_RATCHET_DOC_GATES[@]}" "${_LINT_GATES_RATCHET_GATES[@]/%/.py}"; do
    case "${rel}" in */*) ;; *) rel="linux/scripts/${rel}" ;; esac
    [ -f "${d}/${rel}" ] || gate_stub_recorder "${d}/${rel}"
  done
}

_tip() { git -C "$1.git" rev-parse develop; }

# Native Git can spell a fixture root differently from Bash's temporary path.
_git_root() { git -C "$1" rev-parse --show-toplevel; }

# <dir> <git args...>: one git command over a fresh call log; output in _out, status in _rc.
_run() {
  : > "${HOOK_TEST_ARGV}"
  _out="$(git -C "$@" 2>&1)"
  _rc=$?
}

# [bare]: a consumer with the hub copy inside, one pushed commit and the adoption page's config line; bare has no wrapper.
_consumer() {
  local d
  d="$(mktemp -d "${_work}/consumer.XXXXXX")"
  {
    git init -q -b develop "${d}"
    git init -q --bare -b develop "${d}.git"
    git -C "${d}" config user.name fixture
    git -C "${d}" config user.email fixture@example.invalid
    git -C "${d}" remote add origin "${d}.git"
    mkdir -p "${d}/third_party" "${d}/scripts/linux/tests"
    cp -Rp "${_work}/hub" "${d}/third_party/ANTfrastructure"
    printf 'third_party/\n' >> "${d}/.git/info/exclude"
    printf '# fixture\n' > "${d}/README.md"
    printf 'antfrastructure-sh\n' > "${d}/.antfrastructure-shared.manifest"
    printf 'GUARD=on\n' > "${d}/scripts/linux/subject.sh"
    printf '[{"id":"demo.guard","target":"scripts/linux/subject.sh","find":"GUARD=on","replace":"GUARD=off","test":"true","why":"fixture"}]\n' \
      > "${d}/scripts/linux/tests/demo-mutations.json"
    if [ "${1:-}" != bare ]; then
      cat > "${d}/scripts/linux/run-lint-gates.sh" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
exec bash "${root}/third_party/ANTfrastructure/linux/scripts/run-lint-gates.sh" "${root}" --ratchets "$@"
WRAPPER
    fi
    git -C "${d}" add -A
    git -C "${d}" commit -qm base
    git -C "${d}" push -q origin develop
    git -C "${d}" config core.hooksPath "${d}/${HOOKS_REL}"
  } >/dev/null 2>&1
  printf '%s' "${d}"
}

# <dir> <file> <text>: stage a file with that content.
_stage() {
  mkdir -p "$(dirname "$1/$2")"
  printf '%s\n' "$3" > "$1/$2"
  git -C "$1" add -f "$2"
}

# <dir>: stage a binary over the large-file limit.
_stage_blob() {
  head -c 1048576 /dev/zero > "$1/blob.bin"
  git -C "$1" add blob.bin
}

# <dir> <want rc> [<file> <text>]: commit what is staged, and that file, through the commit hook; hold its verdict.
_commit() {
  [ "$#" -lt 4 ] || _stage "$1" "$3" "$4"
  _run "$1" commit -q -m change
  t_assert_eq "$2" "${_rc}" "${_out}"
}

# <dir> <want rc> [<file> <text>]: commit what is staged, and that file, past the commit hook; push; hold the push hook's verdict.
_push() {
  [ "$#" -lt 4 ] || _stage "$1" "$3" "$4"
  git -C "$1" commit -q --no-verify -m change >/dev/null 2>&1
  _run "$1" push -q origin develop
  t_assert_eq "$2" "${_rc}" "${_out}"
}

# <dir> <marker>: stage an extension that records where and how it ran, then exits EXTENSION_RC.
_extension() {
  cat > "$1/scripts/linux/pre-push-checks.sh" <<EXTENSION
{ pwd; echo "prefix=\${GIT_PREFIX+set}"; echo "calls=\$(grep -c . "\${HOOK_TEST_ARGV}")"; echo "stdin=\$(cat)"; } > '$2'
exit "\${EXTENSION_RC:-0}"
EXTENSION
  git -C "$1" add scripts/linux/pre-push-checks.sh
}

_section_commit() {
  local d bare head

  t_case "the adoption page's config line runs the hook, and a clean commit passes on the staged checks alone"
  d="$(_consumer)"
  SECONDS=0
  _commit "${d}" 0 README.md "more"
  t_assert_contains "${_out}" "pre-commit: scripts/linux/run-lint-gates.sh --staged" "the repo's own wrapper carries its flags"
  t_assert_contains "${_out}" "STAGED CHECKS OK (3 gate(s))" "large files, behind the wrapper's --ratchets, the secret scan and the line endings"
  t_assert_grep "${HOOK_TEST_ARGV}" '^lint-secrets\.sh .*/tree/README\.md$'
  t_assert_no_grep "${HOOK_TEST_ARGV}" '^(lint-(shell|workflows|python)|sync-shared-config)\.sh$|^--'
  t_assert_eq 1 "$((SECONDS < 60))" "a commit hook that takes a minute teaches --no-verify; took ${SECONDS}s"

  t_case "a staged 1 MB binary stops the commit, and the freeze file of the ratchet lets it through"
  _stage_blob "${d}"
  head="$(git -C "${d}" rev-parse HEAD)"
  _run "${d}" commit -q -m blob
  t_assert_eq 1 "${_rc}" "${_out}"
  t_assert_contains "${_out}" "blob.bin"
  t_assert_contains "${_out}" "STAGED CHECKS FAILED (1 of 3): large files"
  t_assert_contains "${_out}" "git commit --no-verify" "the refusal names the bypass"
  t_assert_eq "${head}" "$(git -C "${d}" rev-parse HEAD)" "no commit was made"
  _stage "${d}" large-files.allow "blob.bin | 1024 | fixture"
  _run "${d}" commit -q -m frozen
  t_assert_eq 0 "${_rc}" "the push grades the same freeze file, so the commit must: ${_out}"

  t_case "a staged secret stops the commit although the working tree no longer holds it"
  _stage "${d}" conf/app.txt "token = ${_TOKEN}"
  printf 'clean\n' > "${d}/conf/app.txt"
  _run "${d}" commit -q -m leak
  t_assert_eq 1 "${_rc}" "the commit carries the index, not the working tree: ${_out}"
  t_assert_contains "${_out}" "app.txt:github-pat"
  git -C "${d}" reset -q --hard

  t_case "an unstaged secret in the working tree does not stop a commit that leaves it out"
  printf 'token = %s\n' "${_TOKEN}" >> "${d}/scripts/linux/subject.sh"
  _stage "${d}" README.md "again"
  _run "${d}" commit -q -m unrelated
  t_assert_eq 0 "${_rc}" "the push reads the tree and stops that one: ${_out}"

  t_case "git commit -a and git commit <path> are graded on the index they build"
  _run "${d}" commit -q -a -m all
  t_assert_eq 1 "${_rc}" "the plain index does not show what -a adds: ${_out}"
  t_assert_contains "${_out}" "subject.sh:github-pat"
  _run "${d}" commit -q -m path scripts/linux/subject.sh
  t_assert_eq 1 "${_rc}" "nor what a path on the command line adds: ${_out}"
  git -C "${d}" checkout -q -- scripts/linux/subject.sh

  t_case "a vendored subtree is left to its own repository, the repo's own file beside it is not"
  _commit "${d}" 0 third_party/Vendored/deep/x.txt "token = ${_TOKEN}"
  t_assert_contains "${_out}" "nothing to scan"
  _commit "${d}" 1 third_party/own.txt "token = ${_TOKEN}"
  git -C "${d}" reset -q --hard

  t_case "a commit that only deletes passes without a scan"
  git -C "${d}" rm -q large-files.allow blob.bin
  _run "${d}" commit -q -m delete
  t_assert_eq 0 "${_rc}" "${_out}"
  t_assert_no_grep "${HOOK_TEST_ARGV}" 'lint-secrets'

  t_case "a repo without a wrapper falls back to the bare aggregator, which runs no ratchet check"
  bare="$(_consumer bare)"
  _stage_blob "${bare}"
  _run "${bare}" commit -q -m blob
  t_assert_eq 0 "${_rc}" "the large-file check is opt-in with --ratchets, which only a wrapper passes: ${_out}"
  t_assert_contains "${_out}" "linux/scripts/run-lint-gates.sh $(_git_root "${bare}") --staged"
  t_assert_contains "${_out}" "STAGED CHECKS OK (2 gate(s))"
  _stage "${bare}" conf/app.txt "token = ${_TOKEN}"
  _run "${bare}" commit -q -m leak
  t_assert_eq 1 "${_rc}" "the secret scan needs no flag: ${_out}"
}

_section_eol() {
  local d head
  d="$(_consumer)"
  t_case "a staged shell script with CRLF stops the commit, and an unstaged deletion beside a clean commit does not"
  printf 'echo crlf\r\n' > "${d}/scripts/linux/crlf.sh"
  git -C "${d}" add scripts/linux/crlf.sh
  head="$(git -C "${d}" rev-parse HEAD)"
  _run "${d}" commit -q -m crlf
  t_assert_eq 1 "${_rc}" "${_out}"
  t_assert_contains "${_out}" "i/crlf  scripts/linux/crlf.sh"
  t_assert_eq "${head}" "$(git -C "${d}" rev-parse HEAD)" "no commit was made"
  git -C "${d}" rm -q --cached scripts/linux/crlf.sh && rm "${d}/scripts/linux/crlf.sh"
  rm "${d}/README.md"
  _stage "${d}" notes.txt "beside a deletion not staged yet"
  _run "${d}" commit -q -m beside
  t_assert_eq 0 "${_rc}" "the large-files gate grades the index, so a missing working-tree file is no partial tree: ${_out}"
  git -C "${d}" checkout -q -- README.md
}

_section_push() {
  local d bare tip

  t_case "a clean push runs the full gates through the wrapper and reaches the remote"
  d="$(_consumer)"
  _push "${d}" 0 README.md "more"
  t_assert_contains "${_out}" "pre-push: scripts/linux/run-lint-gates.sh"
  t_assert_contains "${_out}" "LINT GATES OK (14 gate(s))" "the thirteen of every consumer and the wrapper's ratchets"
  t_assert_contains "${_out}" "demo-mutations.json: 1 entr(ies)"
  t_assert_grep "${HOOK_TEST_ARGV}" '^lint-shell\.sh$'
  t_assert_grep "${HOOK_TEST_ARGV}" '^--against-hub --root '
  tip="$(git -C "${d}" rev-parse HEAD)"
  t_assert_eq "${tip}" "$(_tip "${d}")"

  t_case "a planted stale recipe passes the commit hook and stops the push, named"
  _stage "${d}" scripts/linux/subject.sh "GUARD=renamed"
  _run "${d}" commit -q -m refactor
  t_assert_eq 0 "${_rc}" "staleness is the push's check: ${_out}"
  _push "${d}" 1
  t_assert_contains "${_out}" "demo.guard" "the recipe to re-point"
  t_assert_contains "${_out}" "demo-mutations.json" "and its manifest"
  t_assert_contains "${_out}" "LINT GATES FAILED (1 of 14): mutation staleness"
  t_assert_contains "${_out}" "git push --no-verify" "the refusal names the bypass"
  t_assert_eq "${tip}" "$(_tip "${d}")" "the remote did not move"

  t_case "a wrapper that prints a failure and exits 1 stops the push"
  _stage "${d}" scripts/linux/subject.sh "GUARD=on"
  _push "${d}" 1 scripts/linux/run-lint-gates.sh "echo 'LINT GATES FAILED (1 of 9): shellcheck'; exit 1"
  t_assert_contains "${_out}" "pre-push: lint gates FAILED, the push is stopped"
  t_assert_eq "${tip}" "$(_tip "${d}")" "a printed failure reached CI once because nothing read the exit code"

  t_case "a push that only deletes a ref checks nothing"
  git -C "${d}" push -q --no-verify origin develop:scratch >/dev/null 2>&1
  _run "${d}" push -q origin :scratch
  t_assert_eq 0 "${_rc}" "${_out}"
  t_assert_contains "${_out}" "no commit to push"
  t_assert_eq "" "$(cat "${HOOK_TEST_ARGV}")" "a minute of gates for a deleted branch teaches --no-verify"

  t_case "without a wrapper the push runs the bare aggregator, staleness included and no ratchet"
  bare="$(_consumer bare)"
  _push "${bare}" 0 README.md "more"
  t_assert_contains "${_out}" "linux/scripts/run-lint-gates.sh $(_git_root "${bare}")"
  t_assert_contains "${_out}" "LINT GATES OK (13 gate(s))"
  t_assert_no_grep "${HOOK_TEST_ARGV}" '^--against-hub'
  _push "${bare}" 1 scripts/linux/subject.sh "GUARD=renamed"
  t_assert_contains "${_out}" "demo.guard"
}

# [bare]: a consumer whose run-in-container.sh records its command, then fails with CONTAINER_RC or runs it with the marker; its wrapper refuses a host run.
_consumer_in_container() {
  local d
  d="$(_consumer "$@")"
  cat > "${d}/scripts/linux/run-in-container.sh" <<'RUNNER'
printf 'container %s\n' "$*" >> "${HOOK_TEST_ARGV}"
[ "${CONTAINER_RC:-0}" = 0 ] || exit "${CONTAINER_RC}"
KATAGLYPHIS_IN_CONTAINER=1 exec "$@"
RUNNER
  if [ -f "${d}/scripts/linux/run-lint-gates.sh" ]; then
    sed -i '/^set -euo pipefail$/a [ "${KATAGLYPHIS_IN_CONTAINER:-}" = 1 ] || { echo "host run refused"; exit 2; }' "${d}/scripts/linux/run-lint-gates.sh"
  fi
  git -C "${d}" add scripts/linux >/dev/null 2>&1
  printf '%s' "${d}"
}

_section_container() {
  local d tip

  t_case "with a run-in-container.sh the push runs the guarded wrapper through it, never on the host"
  d="$(_consumer_in_container)"
  _push "${d}" 0
  t_assert_contains "${_out}" "pre-push: scripts/linux/run-in-container.sh bash scripts/linux/run-lint-gates.sh"
  t_assert_grep "${HOOK_TEST_ARGV}" '^container bash scripts/linux/run-lint-gates\.sh$'
  t_assert_contains "${_out}" "LINT GATES OK (14 gate(s))"
  t_assert_eq "$(git -C "${d}" rev-parse HEAD)" "$(_tip "${d}")"

  t_case "a container run that fails stops the push"
  tip="$(_tip "${d}")"
  export CONTAINER_RC=3
  _push "${d}" 1 README.md "red in the image"
  unset CONTAINER_RC
  t_assert_contains "${_out}" "pre-push: lint gates FAILED, the push is stopped"
  t_assert_eq "${tip}" "$(_tip "${d}")" "the push did not land"

  t_case "without a wrapper the container runs the bare aggregator by its path inside the repository"
  d="$(_consumer_in_container bare)"
  _push "${d}" 0
  t_assert_contains "${_out}" "pre-push: scripts/linux/run-in-container.sh bash third_party/ANTfrastructure/linux/scripts/run-lint-gates.sh ."
  t_assert_grep "${HOOK_TEST_ARGV}" '^container bash third_party/ANTfrastructure/linux/scripts/run-lint-gates\.sh \.$'
  t_assert_contains "${_out}" "LINT GATES OK (13 gate(s))"

  t_case "a hub outside the repository, which the container cannot see, stops the push by name"
  tip="$(_tip "${d}")"
  git -C "${d}" config core.hooksPath "$(_git_root "${_work}")/hub/shared/linux/templates/git-hooks"
  _push "${d}" 1 README.md "hub outside"
  t_assert_contains "${_out}" "so scripts/linux/run-in-container.sh cannot reach it"
  t_assert_no_grep "${HOOK_TEST_ARGV}" '^container '
  t_assert_eq "${tip}" "$(_tip "${d}")" "the push did not land"
}

_section_commit_container() {
  local d wt head

  t_case "with a run-in-container.sh the commit runs the guarded wrapper through it, the index by its path inside the repository"
  d="$(_consumer_in_container)"
  git -C "${d}" commit -q --no-verify -m runner >/dev/null 2>&1
  _commit "${d}" 0 README.md "in the image"
  t_assert_contains "${_out}" "pre-commit: scripts/linux/run-in-container.sh bash scripts/linux/run-lint-gates.sh --staged --index .git/index"
  t_assert_grep "${HOOK_TEST_ARGV}" '^container bash scripts/linux/run-lint-gates\.sh --staged --index \.git/index$'
  t_assert_contains "${_out}" "STAGED CHECKS OK (3 gate(s))"

  t_case "in the container, the lock file git commit -a builds is the index graded"
  head="$(git -C "${d}" rev-parse HEAD)"
  printf 'token = %s\n' "${_TOKEN}" >> "${d}/scripts/linux/subject.sh"
  _run "${d}" commit -q -a -m all
  t_assert_grep "${HOOK_TEST_ARGV}" '^container bash scripts/linux/run-lint-gates\.sh --staged --index \.git/index\.lock$'
  t_assert_contains "${_out}" "subject.sh:github-pat" "the leak only -a stages was found: rc ${_rc}"
  t_assert_eq "${head}" "$(git -C "${d}" rev-parse HEAD)" "no commit was made"
  git -C "${d}" checkout -q -- scripts/linux/subject.sh

  t_case "a container run that fails stops the commit"
  export CONTAINER_RC=3
  _commit "${d}" 1 README.md "red in the image"
  unset CONTAINER_RC
  t_assert_contains "${_out}" "pre-commit: FAILED"
  t_assert_eq "${head}" "$(git -C "${d}" rev-parse HEAD)" "no commit was made"
  git -C "${d}" reset -q --hard

  t_case "an index outside the repository, as in a linked worktree, stops the commit by name"
  wt="$(_git_root "${_work}")/worktree.$$"
  git -C "${d}" worktree add -q "${wt}" -b side >/dev/null 2>&1
  _commit "${wt}" 1 README.md "in a worktree"
  t_assert_contains "${_out}" "pre-commit: this commit's index at "
  t_assert_contains "${_out}" "so scripts/linux/run-in-container.sh cannot reach it"
  t_assert_no_grep "${HOOK_TEST_ARGV}" '^container '

  t_case "without a wrapper the container runs the bare aggregator by its path inside the repository"
  d="$(_consumer_in_container bare)"
  git -C "${d}" commit -q --no-verify -m runner >/dev/null 2>&1
  _commit "${d}" 0 README.md "bare in the image"
  t_assert_grep "${HOOK_TEST_ARGV}" '^container bash third_party/ANTfrastructure/linux/scripts/run-lint-gates\.sh \. --staged --index \.git/index$'
  t_assert_contains "${_out}" "STAGED CHECKS OK (2 gate(s))"

  t_case "a hub outside the repository stops the commit by name"
  git -C "${d}" config core.hooksPath "$(_git_root "${_work}")/hub/shared/linux/templates/git-hooks"
  _commit "${d}" 1 README.md "hub outside"
  t_assert_contains "${_out}" "pre-commit: the hub at "
  t_assert_no_grep "${HOOK_TEST_ARGV}" '^container '
}

_section_table() {
  local d fixture

  t_case "without a wrapper a [lint-gates] table gives both hooks the gates CI runs, on the host and in the container"
  for fixture in _consumer _consumer_in_container; do
    d="$("${fixture}" bare)"
    _push "${d}" 0 quality-report.toml $'[lint-gates]\nratchets = true'
    t_assert_contains "${_out}" "LINT GATES OK (14 gate(s))" "a push passed here without the ratchets, and CI refused it"
    t_assert_grep "${HOOK_TEST_ARGV}" '^--against-hub --root '
    _stage_blob "${d}"
    _commit "${d}" 1
    t_assert_contains "${_out}" "STAGED CHECKS FAILED (1 of 3): large files"
  done
}

# <dir> <what> <path>: hook_repo_relative run from <dir>, in a subshell so the library's loggers stay out of this suite.
_repo_relative() {
  # shellcheck source=../lib/consumer-hook-container.sh
  (cd "$1" && source "${HUB}/linux/scripts/lib/consumer-hook-container.sh" && hook_repo_relative t "$2" "$3")
}

_section_paths() {
  local d out

  t_case "hook_repo_relative names a path inside the working directory relative to it, however that directory is spelled"
  d="$(mktemp -d "${_work}/paths.XXXXXX")"
  mkdir -p "${d}/repo/.git" "${d}/elsewhere"
  ln -s "${d}/repo" "${d}/link"
  t_assert_eq ".git/index" "$(_repo_relative "${d}/repo" "the index" "${d}/repo/.git/index")"
  t_assert_eq ".git/index" "$(_repo_relative "${d}/link" "the index" "${d}/repo/.git/index")"
  t_assert_eq ".git/index" "$(_repo_relative "${d}/repo" "the index" "${d}/link/.git/index")"
  t_assert_eq "third_party/hub" "$(_repo_relative "${d}/repo" "the hub" "${d}/repo/third_party/hub")"

  t_case "hook_repo_relative refuses a path outside the working directory, by name and with 1"
  out="$(_repo_relative "${d}/repo" "the index" "${d}/elsewhere/index" 2>&1)"
  t_assert_eq 1 "$?" "${out}"
  t_assert_contains "${out}" "t: the index at ${d}/elsewhere/index is outside"
  t_assert_eq 1 "$(_repo_relative "${d}/repo" "a sibling" "${d}/repository/x" >/dev/null 2>&1; echo $?)" \
    "a sibling whose name starts like the root is outside"
}

_section_extension() {
  local d tip marker

  t_case "the extension point does not run after failed gates"
  d="$(_consumer)"
  marker="${_work}/extension-ran"
  _extension "${d}" "${marker}"
  _push "${d}" 1 scripts/linux/subject.sh "GUARD=renamed"
  t_assert_eq 0 "$(t_rc test ! -e "${marker}")" "a suite run over a tree the gates refused costs time and proves nothing"

  t_case "the extension point runs after green gates, at the top level, with git's hook state cleared and no input"
  _push "${d}" 0 scripts/linux/subject.sh "GUARD=on"
  t_assert_contains "${_out}" "pre-push: scripts/linux/pre-push-checks.sh"
  t_assert_eq "${d}" "$(sed -n 1p "${marker}")" "the script may use paths from the repository root"
  t_assert_eq "prefix=" "$(sed -n 2p "${marker}")" "its fixtures' git calls must not act on this repository"
  t_assert_eq 1 "$(($(sed -n 's/^calls=//p' "${marker}") > 10))" "the gates ran first: $(cat "${marker}")"
  t_assert_eq "stdin=" "$(sed -n 4p "${marker}")" "a script that reads must not wait on the push"
  tip="$(git -C "${d}" rev-parse HEAD)"
  t_assert_eq "${tip}" "$(_tip "${d}")"

  t_case "a failing extension stops the push, with its exit code"
  export EXTENSION_RC=3
  _push "${d}" 1 README.md "third"
  unset EXTENSION_RC
  t_assert_contains "${_out}" "scripts/linux/pre-push-checks.sh FAILED (exit 3), the push is stopped"
  t_assert_eq "${tip}" "$(_tip "${d}")" "the remote did not move"
}

# <dir>: an extension that lacks a prerequisite on the host and passes where IN_IMAGE is set, unless IMAGE_RC says no.
_extension_needing_the_image() {
  cat > "$1/scripts/linux/pre-push-checks.sh" <<'EXTENSION'
if [ -z "${IN_IMAGE+set}" ]; then
  echo "  FAIL [test-browser.sh] prerequisite missing: node" >&2
  exit 1
fi
exit "${IMAGE_RC:-0}"
EXTENSION
  git -C "$1" add scripts/linux/pre-push-checks.sh
}

_section_image_runner() {
  local d runner
  runner="$(_git_root "${_work}")/image-runner"
  cat > "${runner}" <<RUNNER
#!/usr/bin/env bash
printf 'runner %s\n' "\$*" >> "\${HOOK_TEST_ARGV}"
[ "\$1" = -- ] || exit 9
IN_IMAGE=1 bash -c "\$2"
RUNNER
  chmod +x "${runner}"

  t_case "CON277: without an image runner a missing prerequisite stops the push"
  d="$(_consumer)"
  _extension_needing_the_image "${d}"
  _push "${d}" 1 README.md "needs node"
  t_assert_contains "${_out}" "pre-push-checks.sh FAILED (exit 1), the push is stopped"

  t_case "CON277: with an image runner the suites run again in the image, and a green run there lets the push through"
  git -C "${d}" config kataglyphis.imageRunner "${runner} --"
  _push "${d}" 0 README.md "needs node again"
  t_assert_contains "${_out}" "again in the image through '${runner} --'"
  t_assert_grep "${HOOK_TEST_ARGV}" "^runner -- bash scripts/linux/pre-push-checks.sh$"

  t_case "CON277: a failure in the image still stops the push"
  export IMAGE_RC=4
  _push "${d}" 1 README.md "broken in the image"
  unset IMAGE_RC
  t_assert_contains "${_out}" "pre-push-checks.sh FAILED (exit 4), the push is stopped"

  t_case "CON277: a real failure on the host is not re-run in the image"
  : > "${HOOK_TEST_ARGV}"
  cat > "${d}/scripts/linux/pre-push-checks.sh" <<'EXTENSION'
echo "a suite failed" >&2
exit 5
EXTENSION
  git -C "${d}" add scripts/linux/pre-push-checks.sh
  _push "${d}" 1 README.md "really broken"
  t_assert_contains "${_out}" "pre-push-checks.sh FAILED (exit 5), the push is stopped"
  t_assert_no_grep "${HOOK_TEST_ARGV}" "^runner "
}

_section_handover() {
  local d hook

  t_case "a repo's own hooks directory hands over to the pair, with the commit's index and the pushed refs"
  d="$(_consumer)"
  mkdir -p "${d}/scripts/git-hooks"
  for hook in pre-commit pre-push; do
    printf '#!/usr/bin/env bash\nexec bash %s/%s "$@"\n' "${HOOKS_REL}" "${hook}" > "${d}/scripts/git-hooks/${hook}"
    chmod +x "${d}/scripts/git-hooks/${hook}"
  done
  git -C "${d}" config core.hooksPath scripts/git-hooks
  printf 'token = %s\n' "${_TOKEN}" >> "${d}/scripts/linux/subject.sh"
  _run "${d}" commit -q -a -m leak
  t_assert_eq 1 "${_rc}" "${_out}"
  t_assert_contains "${_out}" "subject.sh:github-pat" "the index git handed the outer hook reached the staged checks"
  git -C "${d}" checkout -q -- scripts/linux/subject.sh
  _push "${d}" 1 scripts/linux/subject.sh "GUARD=renamed"
  t_assert_contains "${_out}" "demo.guard"
  _run "${d}" push -q origin :develop
  t_assert_contains "${_out}" "no commit to push" "the ref list on standard input reached the pair"
}

# <root> <aggregator dir>: the notice's lines for that root.
_notice() { _LINT_GATES_ROOT="$1" _LINT_GATES_DIR="$2" _lint_gates_hook_notice 2>&1; }

_section_notice() {
  local d out plain hub gates

  t_case "--index without --staged is refused before any gate runs; here the gates are stubs, so a mutant ends fast"
  d="$(_consumer)"
  gates="${d}/third_party/ANTfrastructure/linux/scripts"
  : > "${HOOK_TEST_ARGV}"
  out="$(bash "${gates}/run-lint-gates.sh" "${d}" --index "${d}/.git/index" 2>&1)"
  t_assert_eq 2 "$?" "the full gates read the working tree, so an index there would be ignored in silence: ${out}"
  t_assert_contains "${out}" "--index belongs to --staged"
  t_assert_eq "" "$(cat "${HOOK_TEST_ARGV}")" "no gate ran"

  t_case "a clone without hooks is told so in one line, and the gates still pass"
  git -C "${d}" config --unset core.hooksPath
  out="$(cd "${d}" && bash scripts/linux/run-lint-gates.sh 2>&1)"
  t_assert_eq 0 "$?" "a warning is not a verdict: ${out}"
  t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -c -e 'core.hooksPath is unset')" "${out}"
  t_assert_contains "${out}" "set it once: git config core.hooksPath ${d}/${HOOKS_REL}"
  t_assert_eq "LINT GATES OK (14 gate(s))" "$(printf '%s\n' "${out}" | tail -n 1)" "the verdict stays the last line"
  t_assert_contains "$(cd "${d}" && bash scripts/linux/run-lint-gates.sh --staged 2>&1)" "core.hooksPath is unset" \
    "the staged checks run by hand say it too"

  t_case "CI gets no such line"
  out="$(cd "${d}" && CI=true bash scripts/linux/run-lint-gates.sh 2>&1)"
  t_assert_contains "${out}" "LINT GATES OK"
  t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -c -e 'hooksPath')" "${out}"

  t_case "a clone with its own or an absolute hooks path gets no such line"
  git -C "${d}" config core.hooksPath scripts/git-hooks
  t_assert_eq "" "$(_notice "${d}" "${gates}")" "a repo's own hook directory is a decision, not a gap"
  git -C "${d}" config core.hooksPath "${d}/${HOOKS_REL}"
  t_assert_eq "" "$(_notice "${d}" "${gates}")" "the adoption page's absolute line"

  t_case "the hub's hooks by a relative path are named: a worktree without the submodule runs none"
  git -C "${d}" config core.hooksPath "${HOOKS_REL}"
  t_assert_contains "$(_notice "${d}" "${gates}")" "core.hooksPath is relative in ${d}"
  t_assert_contains "$(_notice "${d}" "${gates}")" "set it absolute: git config core.hooksPath ${d}/${HOOKS_REL}"
  git -C "${d}" config --unset core.hooksPath
  t_assert_contains "$(_notice "${d}" "${gates}")" "core.hooksPath is unset"

  t_case "a tree that is not a git checkout gets the aggregator's refusal and no such line"
  plain="$(mktemp -d "${_work}/plain.XXXXXX")"
  out="$(bash "${gates}/run-lint-gates.sh" "${plain}" 2>&1)"
  t_assert_eq 2 "$?"
  t_assert_contains "${out}" "is not a git checkout"
  t_assert_eq "" "$(_notice "${plain}" "${gates}")"

  t_case "the hub with its own hooks configured gets no such line, and without them it is sent to make hooks"
  hub="$(mktemp -d "${_work}/hubroot.XXXXXX")"
  mkdir -p "${hub}/linux/scripts"
  git -C "${hub}" init -q
  git -C "${hub}" config core.hooksPath linux/host-config/git-hooks
  t_assert_eq "" "$(_notice "${hub}" "${hub}/linux/scripts")"
  git -C "${hub}" config --unset core.hooksPath
  out="$(_notice "${hub}" "${hub}/linux/scripts")"
  t_assert_contains "${out}" "set it once: make hooks"
  t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -c -e 'templates/git-hooks')" "the consumer pair is not the hub's"
}

_hub_copy "${_work}/hub"
t_sections _section_commit _section_eol _section_push _section_container _section_commit_container _section_table _section_paths _section_extension _section_image_runner _section_handover _section_notice -- "$@"
t_summary
