#!/usr/bin/env bash
# What run-in-ci-image.sh copies in and back under a rootless engine: the fake engine runs the container script over temp dirs. See docs/rootless-container-runs.md#what-the-copy-leaves-out
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/git-fixture-env.sh"
t_skip_unless "the copy, which only a rootless engine on Linux takes" test "$(uname -s)" = Linux
RUNNER="${TESTS_DIR}/../run-in-ci-image.sh"
TAG='Signature: 8a477f597d28d172789f06886806bc55'

w="$(t_mktemp -d)" || exit 1
mkdir -p "${w}/bin"
# setpriv needs root, and the copy already belongs to this user.
printf '#!/bin/sh\nwhile [ "${1#--}" != "$1" ]; do shift; done\nexec "$@"\n' > "${w}/bin/setpriv"
cat > "${w}/bin/nerdctl" <<EOF
#!/usr/bin/env bash
case "\$*" in
  info*) echo rootless; exit 0 ;;
  "image inspect"*Created*) date -u +%FT%TZ; exit 0 ;;
  "image inspect"*Config.User*) id -un; exit 0 ;;
esac
[ "\$1" = run ] || exit 0
while [ "\$1" != example/ci:latest ]; do [ "\$1" != -w ] || dir="\$2"; shift; done
# Only the run itself has a -w; the hand-over of a volume needs a real root.
[ -n "\${dir:-}" ] || exit 0
inside() { local s="\${1//\/host-checkout/${w}/host}"; s="\${s//\/tmp\/run-in-ci-image./${w}/stamp.}"; printf '%s' "\${s//\/workspace/${w}/work}"; }
script="\$(inside "\$4")" command="\$(inside "\$7")"
mkdir -p "\$(inside "\${dir}")" && cd "\$(inside "\${dir}")" || exit 9
exec bash -c "\${script}" "\$5" "\$6" "\${command}" "\${@:8}"
EOF
chmod +x "${w}/bin/setpriv" "${w}/bin/nerdctl"
export KATAGLYPHIS_SCCACHE_S3_FILE="${w}/no-key" RUN_IN_CI_IMAGE_MAX_AGE_DAYS=0 PATH="${w}/bin:${PATH}"

# _fresh: a host checkout with one commit, and an empty container side.
_fresh() {
  rm -rf "${w}/host" "${w}/work"
  mkdir -p "${w}/host" "${w}/work"
  git init -q "${w}/host"
  printf 'one\n' > "${w}/host/code"
  printf 'lock\n' > "${w}/host/Cargo.lock"
  t_git_commit "${w}/host"
}
# _run <command> [runner options...]: one run over the copy, its stderr in ${w}/err.
_run() {
  local command="$1"
  shift
  bash "${RUNNER}" "${w}/host" --engine "${w}/bin/nerdctl" --image example/ci:latest "$@" -- bash -c "${command}" > "${w}/out" 2> "${w}/err"
}
# _has <root> <path...>: "yes" or "no" per path.
_has() { local root="$1" path; shift; for path in "$@"; do if [ -e "${w}/${root}/${path}" ]; then echo yes; else echo no; fi; done | paste -sd' '; }

t_case "a build directory with a CACHEDIR.TAG travels in neither direction, and stderr names it"
_fresh
mkdir -p "${w}/host/target/debug" "${w}/host/sub/my cache"
printf '%s\n# made by cargo\n' "${TAG}" | tee "${w}/host/target/CACHEDIR.TAG" > "${w}/host/sub/my cache/CACHEDIR.TAG"
: > "${w}/host/target/debug/old"
_run 'mkdir -p logs/ct/debug dist; touch -d 2020-01-01 dist/dated; printf "%s" "'"${TAG}"'" > logs/ct/CACHEDIR.TAG; echo x > logs/ct/debug/app; echo x > logs/kept; echo x > dist/app'
t_assert_eq 0 "$?" "the run passes: $(cat "${w}/err")"
t_assert_eq "no no yes" "$(_has work target "sub/my cache" code)" "the host's caches stay on the host"
t_assert_eq "no yes yes yes" "$(_has host logs/ct logs/kept dist/app dist/dated)" "the run's cache stays in the container, its other files come back"
t_assert_eq "yes" "$(_has host target/debug/old)" "the host keeps its own cache"
t_assert_grep "${w}/err" '^run-in-ci-image.sh: not copied in, marked as a cache by CACHEDIR.TAG: (sub/my\\ cache target|target sub/my\\ cache)$'
t_assert_grep "${w}/err" '^run-in-ci-image.sh: not copied back, marked as a cache by CACHEDIR.TAG .*: logs/ct$'

t_case "--fresh-copy: the tracked files and git travel in, a build tree does not, and nothing comes back"
_fresh
git init -q "${w}/part"; printf 'p\n' > "${w}/part/inner"; t_git_commit "${w}/part"
git -C "${w}/host" -c protocol.file.allow=always submodule --quiet add "${w}/part" sub
t_git_commit "${w}/host"
# Both stay untracked, so only after the commit.
mkdir "${w}/host/build"; printf 'old\n' | tee "${w}/host/build/app" > "${w}/host/sub/loose"
GIT_CONFIG_GLOBAL="${w}/container-config" _run 'git status --porcelain; git -C sub log --format=%s | wc -l; echo made > made; exit 5' --fresh-copy
t_assert_eq 5 "$?" "the command's exit code: $(cat "${w}/err")"
t_assert_eq "yes yes no no yes" "$(_has work code sub/inner build sub/loose made)"
t_assert_eq "no yes" "$(_has host made build/app)" "the host keeps its files and gets none"
t_assert_eq "1" "$(tr -d ' \n' < "${w}/out")" "git answers in the tree and in the submodule, and calls both clean"
t_assert_grep "${w}/err" 'the tracked files are copied in and nothing is copied back'

t_case "a cache on a volume is no cache of the copy, so no line names it"
_fresh
mkdir -p "${w}/work/target"
_run 'printf "%s" "'"${TAG}"'" > target/CACHEDIR.TAG' --volume t:/workspace/target
t_assert_eq "0 yes no" "$? $(_has work target/CACHEDIR.TAG) $(_has host target)" "the volume's files stay there: $(cat "${w}/err")"
t_assert_no_grep "${w}/err" 'marked as a cache'

t_case "a virtual environment travels although uv tags it, and so does a directory whose tag is not valid"
_fresh
mkdir -p "${w}/host/.venv/bin" "${w}/host/notes"
printf '%s' "${TAG}" > "${w}/host/.venv/CACHEDIR.TAG"
printf 'home = /usr\n' > "${w}/host/.venv/pyvenv.cfg"
: > "${w}/host/.venv/bin/python"
printf 'Signature: none\n' > "${w}/host/notes/CACHEDIR.TAG"
_run 'mkdir -p new/bin; cp .venv/CACHEDIR.TAG .venv/pyvenv.cfg new/; echo x > new/bin/python; echo x > notes/more'
t_assert_eq "yes yes yes" "$(_has work .venv/bin/python notes/CACHEDIR.TAG code)" "in"
t_assert_eq "yes yes" "$(_has host new/bin/python notes/more)" "back"
t_assert_no_grep "${w}/err" 'marked as a cache'

t_case "a directory git tracks travels whatever its tag says, and a tag inside .git hides nothing"
_fresh
mkdir -p "${w}/host/fixture" "${w}/host/.git/annex"
printf '%s' "${TAG}" | tee "${w}/host/.git/annex/CACHEDIR.TAG" > "${w}/host/fixture/CACHEDIR.TAG"
t_git_commit "${w}/host"
_run 'git status --porcelain > status; echo x > fixture/more; echo x > .git/annex/more'
t_assert_eq "?? status" "$(cat "${w}/host/status")" "the run's git misses no tracked file"
t_assert_eq "yes yes" "$(_has host fixture/more .git/annex/more)" "back"
t_assert_no_grep "${w}/err" 'marked as a cache'

t_case "a tag at the root hides nothing, not even in a checkout without git"
_fresh
rm -rf "${w}/host/.git"
printf '%s' "${TAG}" > "${w}/host/CACHEDIR.TAG"
_run 'echo x > more'
t_assert_eq "yes yes" "$(_has work code) $(_has host more)" "in and back"
t_assert_no_grep "${w}/err" 'marked as a cache'

t_case "a commit made on the host during the run survives the copy back of the run's older index"
_fresh
mkdir -p "${w}/host/third" && git init -q "${w}/host/third/sub" && : > "${w}/host/third/sub/a" && t_git_commit "${w}/host/third/sub"
# The run's git status rewrites both indexes, as any gate does.
_run 'touch code third/sub/a; git add code; git -C third/sub add a; for r in "'"${w}"'/host" "'"${w}"'/host/third/sub"; do echo two > "$r/new"; git -C "$r" add new; git -C "$r" commit -q -m host; done'
t_assert_eq "0" "$?" "the run passes: $(cat "${w}/err")"
t_assert_eq "?? third/" "$(git -C "${w}/host" status --porcelain)" "the host's index still holds its commit"
t_assert_eq "" "$(git -C "${w}/host/third/sub" status --porcelain)" "a submodule's index too"
t_assert_grep "${w}/err" '^run-in-ci-image.sh: not copied back, changed on the host during the run: .*\.git/index'

t_case "it survives when its index looks older than the run, as behind a slow clock or copied back by a second run"
_fresh
_run 'touch code; git add code; cd "'"${w}"'/host"; echo two > new; git add new; git commit -q -m host; touch -d "-1 hour" .git/index'
t_assert_eq "" "$(git -C "${w}/host" status --porcelain)" "the host's index still holds its commit"
t_assert_grep "${w}/err" '^run-in-ci-image.sh: not copied back, changed on the host during the run: \.git/index$'

t_case "a commit the run makes reaches an idle host whole: branch, objects and index"
_fresh
_run 'echo two > new && git add new && git commit -q -m inside'
t_assert_eq "inside" "$(git -C "${w}/host" log -1 --format=%s)" "the branch"
t_assert_eq "" "$(git -C "${w}/host" status --porcelain)" "the index matches it"
t_assert_no_grep "${w}/err" 'changed on the host'

t_case "git's lock files travel in neither direction; a lockfile outside .git does"
_fresh
: > "${w}/host/.git/index.lock"
_run 'echo two > new && git add new; echo "rc=$?" > added; mkdir -p .git/refs/heads; : > .git/refs/heads/left.lock; echo x > Cargo.lock'
t_assert_eq "rc=0" "$(cat "${w}/host/added")" "the host's lock does not stop git in the run"
t_assert_eq "no" "$(_has host .git/refs/heads/left.lock)" "a lock the run left behind blocks nobody on the host"
t_assert_eq "x" "$(cat "${w}/host/Cargo.lock")" "Cargo.lock comes back"

t_case "the command starts in --workdir and its exit code is the runner's"
_fresh
_run 'pwd > where; exit 7' --workdir /workspace/deep
t_assert_eq 7 "$?" "the command's exit code"
t_assert_eq "${w}/work/deep" "$(cat "${w}/host/deep/where")" "the working directory"

t_summary
