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
cat > "${w}/bin/uname" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\${FAKE_UNAME:-Linux}"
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

# The host the fakes play: Git Bash with Rancher's distro and a checkout on C:, unless a case changes one.
UNAME=MINGW64_NT-10.0 RANCHER=1 ROOT=C:/GitHub/Repo
# The runner mounts the host's S3 key file on its own, so the suite points it at a path of its own.
export KATAGLYPHIS_SCCACHE_S3_FILE="${w}/host-key/sccache-s3.env"

# _run [runner options...]: one runner call with the fakes first on PATH, its stderr in ${w}/err.
_run() {
  rm -f "${w}/wsl.args" "${w}/host.args"
  env -u WSL_DISTRO_NAME -u KATAGLYPHIS_SCCACHE_S3 PATH="${w}/bin:${PATH}" FAKE_UNAME="${UNAME}" FAKE_RANCHER="${RANCHER}" FAKE_WIN_ROOT="${ROOT}" \
    bash "${RUNNER}" "${w}/repo" --image example/ci:latest "$@" -- true 2>"${w}/err"
}

t_case "a Git Bash host runs Linux images in Rancher's distro, the checkout as /mnt/<drive>, every directory trusted"
_run
t_assert_eq 0 "$?" "the run passes"
t_assert_grep "${w}/wsl.args" '^-d rancher-desktop -e nerdctl version$'
t_assert_grep "${w}/wsl.args" '^-d rancher-desktop -e nerdctl run .*-v /mnt/c/GitHub/Repo:/workspace -w /workspace'
t_assert_eq 1 "$(t_rc test -e "${w}/host.args")" "the host's own nerdctl is never called"
# A root-owned submodule stays a checkout, and an empty mount stops the run instead of testing nothing.
t_assert_grep "${w}/wsl.args" "safe.directory '\*'"
t_assert_grep "${w}/wsl.args" 'ls -A /workspace'
t_assert_grep "${w}/wsl.args" 'the engine mounted no checkout'

t_case "the distro is a knob"
ROOT=D:/src/Repo RUN_IN_CI_IMAGE_WSL_DISTRO=my-distro _run
t_assert_grep "${w}/wsl.args" '^-d my-distro -e nerdctl run .*-v /mnt/d/src/Repo:/workspace'

t_case "a checkout off the Windows drives is refused by name"
ROOT=//server/share/Repo _run
t_assert_eq 2 "$?" "a UNC checkout exits 2"
t_assert_grep "${w}/err" 'is not on a Windows drive'

t_case "without Rancher's distro the host's engine stays"
RANCHER=0 _run
t_assert_grep "${w}/host.args" '^run '

t_case "an explicit --engine wins over the detection"
_run --engine "${w}/bin/nerdctl"
t_assert_eq 1 "$(t_rc test -e "${w}/wsl.args")" "no wsl.exe call"
t_assert_grep "${w}/host.args" '^run '

t_case "a plain Linux host never asks WSL"
UNAME=Linux _run
if grep -qi microsoft /proc/version 2>/dev/null; then
  printf '  SKIP [%s] %s\n' "${_T_CASE}" "this runner is itself a WSL distro"
else
  t_assert_eq 1 "$(t_rc test -e "${w}/wsl.args")" "no wsl.exe call"
  t_assert_grep "${w}/host.args" '^run '
fi

t_case "through Rancher's distro a host key file is left out with a notice, not a failure"
mkdir -p "${w}/host-key"
printf 'SCCACHE_BUCKET=test-bucket\n' > "${KATAGLYPHIS_SCCACHE_S3_FILE}"
chmod 600 "${KATAGLYPHIS_SCCACHE_S3_FILE}"
_run
t_assert_eq 0 "$?" "the run passes without the S3 level"
t_assert_no_grep "${w}/wsl.args" '/run/secrets'
t_assert_no_grep "${w}/wsl.args" 'sccache-s3-level'
t_assert_grep "${w}/err" "S3 level off [(]rancher-desktop cannot mount ${KATAGLYPHIS_SCCACHE_S3_FILE}; run from a native engine for the S3 level[)], "

t_case "through Rancher's distro an explicit --secret-file is still refused"
_run --secret-file "${KATAGLYPHIS_SCCACHE_S3_FILE}"
t_assert_eq 2 "$?" "an explicit key file exits 2"
t_assert_grep "${w}/err" "is not passed through Rancher's distro"
rm -rf "${w}/host-key"

t_case "a linked worktree is refused by name before any engine call, a submodule's relative gitdir is not"
printf 'gitdir: C:/GitHub/Repo/.git/worktrees/side\n' > "${w}/repo/.git"
_run
t_assert_eq 2 "$?" "a worktree exits 2"
t_assert_grep "${w}/err" 'is a linked git worktree'
t_assert_eq 1 "$(t_rc test -e "${w}/wsl.args")" "no engine call for a worktree"
printf 'gitdir: ../.git/modules/sub\n' > "${w}/repo/.git"
_run
t_assert_eq 0 "$?" "a submodule checkout's relative gitdir still runs"
rm -f "${w}/repo/.git"

t_summary
