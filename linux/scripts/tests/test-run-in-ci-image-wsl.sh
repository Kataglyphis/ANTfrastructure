#!/usr/bin/env bash
# run-in-ci-image.sh on a Windows host: Linux images through Rancher's WSL distro, the checkout as /mnt/<drive>, over fakes. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
RUNNER="${TESTS_DIR}/../run-in-ci-image.sh"

w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT
mkdir -p "${w}/bin" "${w}/repo"
# A fake uname reports FAKE_UNAME, so this Linux runner plays a Git Bash host.
cat > "${w}/bin/uname" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_UNAME:-Linux}"
EOF
# A fake cygpath maps the checkout to FAKE_WIN_ROOT, as Git Bash maps /c/... to C:/...
cat > "${w}/bin/cygpath" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_WIN_ROOT}"
EOF
# A fake wsl.exe answers `nerdctl version` when FAKE_RANCHER=1 and records each call's arguments.
cat > "${w}/bin/wsl.exe" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${w}/wsl.args"
[ "\${FAKE_RANCHER:-0}" = 1 ] || exit 1
[ "\$5" = version ] && exit 0
exit 0
EOF
# The host's own fake nerdctl, which a Windows host must not reach for Linux images.
cat > "${w}/bin/nerdctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${w}/host.args"
exit 0
EOF
chmod +x "${w}/bin/"*

# _run [NAME=VALUE...] [-- runner options]: one runner call with the fakes first on PATH, its stderr in ${w}/err.
_run() {
  local envs=()
  while [[ "${1:-}" == *=* ]]; do envs+=("$1"); shift; done
  rm -f "${w}/wsl.args" "${w}/host.args"
  env -u WSL_DISTRO_NAME PATH="${w}/bin:${PATH}" "${envs[@]}" bash "${RUNNER}" "${w}/repo" \
    --image example/ci:latest "$@" -- true 2>"${w}/err"
}

t_case "a Git Bash host runs Linux images in Rancher's distro, with the checkout as /mnt/<drive>"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=C:/GitHub/Repo
t_assert_eq 0 "$?" "the run passes"
t_assert_grep "${w}/wsl.args" '^-d rancher-desktop -e nerdctl version$'
t_assert_grep "${w}/wsl.args" '^-d rancher-desktop -e nerdctl run .*-v /mnt/c/GitHub/Repo:/workspace -w /workspace'
t_assert_eq 1 "$(t_rc test -e "${w}/host.args")" "the host's own nerdctl is never called"

t_case "the distro is a knob"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=D:/src/Repo RUN_IN_CI_IMAGE_WSL_DISTRO=my-distro
t_assert_grep "${w}/wsl.args" '^-d my-distro -e nerdctl run .*-v /mnt/d/src/Repo:/workspace'

t_case "a checkout off the Windows drives is refused by name"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=//server/share/Repo
t_assert_eq 2 "$?" "a UNC checkout exits 2"
t_assert_grep "${w}/err" 'is not on a Windows drive'

t_case "without Rancher's distro the host's engine stays"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=0 FAKE_WIN_ROOT=C:/GitHub/Repo
t_assert_grep "${w}/host.args" '^run '

t_case "an explicit --engine wins over the detection"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=C:/GitHub/Repo --engine "${w}/bin/nerdctl"
t_assert_eq 1 "$(t_rc test -e "${w}/wsl.args")" "no wsl.exe call"
t_assert_grep "${w}/host.args" '^run '

t_case "a plain Linux host never asks WSL"
_run FAKE_UNAME=Linux FAKE_RANCHER=1 FAKE_WIN_ROOT=C:/GitHub/Repo
if grep -qi microsoft /proc/version 2>/dev/null; then
  printf '  SKIP [%s] %s\n' "${_T_CASE}" "this runner is itself a WSL distro"
else
  t_assert_eq 1 "$(t_rc test -e "${w}/wsl.args")" "no wsl.exe call"
  t_assert_grep "${w}/host.args" '^run '
fi

t_case "the container stops on an empty /workspace instead of running the command"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=C:/GitHub/Repo
t_assert_grep "${w}/wsl.args" 'ls -A /workspace'
t_assert_grep "${w}/wsl.args" 'the engine mounted no checkout'

t_case "every directory is a git safe.directory, so a root-owned submodule stays a checkout"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=C:/GitHub/Repo
t_assert_grep "${w}/wsl.args" "safe.directory '\*'"

t_case "a linked worktree is refused by name before any engine call"
printf 'gitdir: C:/GitHub/Repo/.git/worktrees/side\n' > "${w}/repo/.git"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=C:/GitHub/Repo
t_assert_eq 2 "$?" "a worktree exits 2"
t_assert_grep "${w}/err" 'is a linked git worktree'
t_assert_eq 1 "$(t_rc test -e "${w}/wsl.args")" "no engine call for a worktree"
printf 'gitdir: ../.git/modules/sub\n' > "${w}/repo/.git"
_run FAKE_UNAME=MINGW64_NT-10.0 FAKE_RANCHER=1 FAKE_WIN_ROOT=C:/GitHub/Repo
t_assert_eq 0 "$?" "a submodule checkout's relative gitdir still runs"
rm -f "${w}/repo/.git"

t_summary
