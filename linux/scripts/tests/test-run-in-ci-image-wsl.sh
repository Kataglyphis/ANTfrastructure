#!/usr/bin/env bash
# run-in-ci-image.sh on a Windows host: Linux images through WSL containers (wslc), the checkout as C:/..., over fakes. See docs/linux-containers-on-windows.md § Which tool drives which engine
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
RUNNER="${TESTS_DIR}/../run-in-ci-image.sh"

w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT
mkdir -p "${w}/bin" "${w}/repo"
# A fake uname reports FAKE_UNAME, and FAKE_UNAME_R for -r, so this runner plays a Git Bash host or a WSL distro.
cat > "${w}/bin/uname" <<EOF
#!/usr/bin/env bash
if [ "\${1-}" = -r ]; then printf '%s\n' "\${FAKE_UNAME_R}"; else printf '%s\n' "\${FAKE_UNAME:-Linux}"; fi
EOF
# Fake cygpath and wslpath map the checkout to FAKE_WIN_ROOT, as Git Bash and WSL map it to C:/...
for tool in cygpath wslpath; do
  cat > "${w}/bin/${tool}" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_WIN_ROOT}"
EOF
done
# A fake wslc.exe answers --version when FAKE_WSLC=1, prints FAKE_IMAGE_JSON for an inspect, and records each call.
cat > "${w}/bin/wslc.exe" <<EOF
#!/usr/bin/env bash
[ "\${FAKE_WSLC:-0}" = 1 ] || exit 1
printf '%s\n' "\$*" >> "${w}/wslc.args"
case "\$1 \$2" in
  "image inspect") [ -n "\${FAKE_IMAGE_JSON:-}" ] || exit 1; printf '%s\n' "\${FAKE_IMAGE_JSON}" ;;
esac
exit 0
EOF
# The host's own fake nerdctl and docker answer when FAKE_NERDCTL or FAKE_DOCKER is 1; a Git Bash host must not reach them.
for tool in nerdctl docker; do
  flag="FAKE_${tool^^}"
  cat > "${w}/bin/${tool}" <<EOF
#!/usr/bin/env bash
[ "\${${flag}:-0}" = 1 ] || exit 1
printf '%s\n' "\$*" >> "${w}/${tool/nerdctl/host}.args"
exit 0
EOF
done
chmod +x "${w}/bin/"*

# The host the fakes play: Git Bash with wslc and a checkout on C:, unless a case changes one.
UNAME=MINGW64_NT-10.0 UNAME_R=3.5.4-0.x86_64 WSLC=1 NERDCTL=1 DOCKER=0 ROOT=C:/GitHub/Repo IMAGE_JSON=""
# What uname -r says in a WSL2 distro, and on a plain Linux host.
WSL_KERNEL=6.6.87.2-microsoft-standard-WSL2 LINUX_KERNEL=6.8.0-49-generic
# The runner mounts the host's S3 key file on its own, so the suite points it at a path of its own.
export KATAGLYPHIS_SCCACHE_S3_FILE="${w}/host-key/sccache-s3.env"

# _run [runner options...]: one runner call with the fakes first on PATH, its stderr in ${w}/err.
_run() {
  rm -f "${w}/wslc.args" "${w}/host.args" "${w}/docker.args"
  env -u KATAGLYPHIS_SCCACHE_S3 KATAGLYPHIS_SCCACHE_S3="${S3:-}" PATH="${w}/bin:${PATH}" FAKE_UNAME="${UNAME}" FAKE_UNAME_R="${UNAME_R}" FAKE_WSLC="${WSLC}" \
    FAKE_NERDCTL="${NERDCTL}" FAKE_DOCKER="${DOCKER}" FAKE_WIN_ROOT="${ROOT}" FAKE_IMAGE_JSON="${IMAGE_JSON}" \
    RUN_IN_CI_IMAGE_MAX_AGE_DAYS=0 bash "${RUNNER}" "${w}/repo" --image example/ci:latest "$@" -- true 2>"${w}/err"
}

t_case "a Git Bash host runs Linux images in wslc, the checkout as C:/..., every directory trusted"
_run
t_assert_eq 0 "$?" "the run passes"
t_assert_grep "${w}/wslc.args" '^--version$'
t_assert_grep "${w}/wslc.args" '^run .*-v C:/GitHub/Repo:/workspace -w /workspace'
t_assert_eq 1 "$(t_rc test -e "${w}/host.args")" "the host's own nerdctl is never called"
# A root-owned submodule stays a checkout, and an empty mount stops the run instead of testing nothing.
t_assert_grep "${w}/wslc.args" "safe.directory '\*'"
t_assert_grep "${w}/wslc.args" 'ls -A /workspace'
t_assert_grep "${w}/wslc.args" 'the engine mounted no checkout'
t_assert_eq 1 "$(t_rc grep -q -e '--security-opt' "${w}/wslc.args")" "no nerdctl-only flag reaches wslc"

t_case "a WSL distro runs Linux images in its own nerdctl when it answers, even with wslc and an ext4 checkout"
UNAME=Linux UNAME_R="${WSL_KERNEL}" ROOT=""
_run
t_assert_eq 0 "$?" "the run passes"
t_assert_grep "${w}/host.args" '^info$'
t_assert_grep "${w}/host.args" "^run .*-v ${w}/repo:/workspace"
t_assert_eq 1 "$(t_rc test -e "${w}/wslc.args")" "wslc is never asked"
t_assert_eq 1 "$(t_rc test -e "${w}/docker.args")" "docker is never asked"

t_case "a WSL distro whose nerdctl does not answer runs in its docker"
NERDCTL=0 DOCKER=1 _run
t_assert_eq 0 "$?" "the run passes"
t_assert_grep "${w}/docker.args" '^info$'
t_assert_grep "${w}/docker.args" "^run .*-v ${w}/repo:/workspace"
t_assert_eq 1 "$(t_rc test -e "${w}/wslc.args")" "wslc is never asked"

t_case "a WSL distro with no Linux engine answering runs Linux images in wslc"
ROOT=D:/src/Repo NERDCTL=0 _run
t_assert_eq 0 "$?" "the run passes"
t_assert_grep "${w}/wslc.args" '^run .*-v D:/src/Repo:/workspace'

t_case "in a WSL distro an explicit --engine wins over its own nerdctl"
DOCKER=1 _run --engine docker
t_assert_grep "${w}/docker.args" '^run '
t_assert_eq 1 "$(t_rc test -e "${w}/host.args")" "nerdctl is never asked"
t_assert_eq 1 "$(t_rc test -e "${w}/wslc.args")" "wslc is never asked"
UNAME=MINGW64_NT-10.0 UNAME_R=3.5.4-0.x86_64 ROOT=C:/GitHub/Repo

t_case "a checkout off the Windows drives is refused by name"
ROOT=//server/share/Repo _run
t_assert_eq 2 "$?" "a UNC checkout exits 2"
t_assert_grep "${w}/err" 'is not on a Windows drive, so wslc cannot mount it'

t_case "the flags wslc lacks are refused before any run, never dropped"
for flag in "--platform linux/arm64" --privileged; do
  # shellcheck disable=SC2086 # the flag and its value are two words on purpose.
  _run ${flag}
  t_assert_eq 2 "$?" "${flag} exits 2"
  t_assert_grep "${w}/err" "wslc has no ${flag%% *}"
  t_assert_eq 1 "$(t_rc grep -q '^run ' "${w}/wslc.args")" "no container ran for ${flag}"
done

t_case "a memory cap reaches wslc without --memory-swap, which it rejects"
_run --memory 4g
t_assert_grep "${w}/wslc.args" '^run .*--memory 4g'
t_assert_eq 1 "$(t_rc grep -q -e '--memory-swap' "${w}/wslc.args")" "no --memory-swap for wslc"

t_case "the image's user and age come from wslc's JSON"
IMAGE_JSON='[{"Config":{"Env":["A=1"],"User":"1001"},"Created":"2026-12-01T00:00:00Z","Id":"sha256:x"}]'
_run --volume cache:/cache
t_assert_grep "${w}/err" 'local copy created 2026-12-01T00:00:00Z'
t_assert_grep "${w}/wslc.args" '^run .*--user 0:0 .* sh -c .*chown -h .* sh 1001 /cache$'
IMAGE_JSON=""

t_case "without wslc the host's engine stays"
WSLC=0 _run
t_assert_grep "${w}/host.args" '^run '

t_case "an explicit --engine wins over the detection"
_run --engine "${w}/bin/nerdctl"
t_assert_eq 1 "$(t_rc test -e "${w}/wslc.args")" "wslc is never asked"
t_assert_grep "${w}/host.args" '^run '

t_case "a plain Linux host never asks wslc"
UNAME=Linux UNAME_R="${LINUX_KERNEL}" _run
t_assert_eq 1 "$(t_rc test -e "${w}/wslc.args")" "no wslc call"
t_assert_grep "${w}/host.args" '^run '

t_case "through wslc a host key file is left out with a notice, not a failure"
mkdir -p "${w}/host-key"
printf 'SCCACHE_BUCKET=test-bucket\n' > "${KATAGLYPHIS_SCCACHE_S3_FILE}"
chmod 600 "${KATAGLYPHIS_SCCACHE_S3_FILE}"
S3=on _run
t_assert_eq 0 "$?" "the run passes without the S3 level"
t_assert_no_grep "${w}/wslc.args" '/run/secrets'
t_assert_no_grep "${w}/wslc.args" 'sccache-s3-level'
t_assert_grep "${w}/err" "S3 level off [(]wslc cannot pass ${KATAGLYPHIS_SCCACHE_S3_FILE}; run from a Linux host for the S3 level[)], "

t_case "a WSL distro's own nerdctl mounts the host key file when asked, so the S3 level is on"
S3=on UNAME=Linux UNAME_R="${WSL_KERNEL}" _run
t_assert_eq 0 "$?" "the run passes"
t_assert_grep "${w}/host.args" "^run .*source=${KATAGLYPHIS_SCCACHE_S3_FILE},target=/run/secrets/sccache_s3"
t_assert_grep "${w}/err" "S3 level on [(]key file ${KATAGLYPHIS_SCCACHE_S3_FILE}[)]"
UNAME=MINGW64_NT-10.0 UNAME_R=3.5.4-0.x86_64

t_case "through wslc an explicit --secret-file is still refused"
_run --secret-file "${KATAGLYPHIS_SCCACHE_S3_FILE}"
t_assert_eq 2 "$?" "an explicit key file exits 2"
t_assert_grep "${w}/err" "is not passed through wslc"
rm -rf "${w}/host-key"

t_case "a linked worktree is refused by name before any engine call, a submodule's relative gitdir is not"
printf 'gitdir: C:/GitHub/Repo/.git/worktrees/side\n' > "${w}/repo/.git"
_run
t_assert_eq 2 "$?" "a worktree exits 2"
t_assert_grep "${w}/err" 'is a linked git worktree'
t_assert_eq 1 "$(t_rc test -e "${w}/wslc.args")" "no engine call for a worktree"
printf 'gitdir: ../.git/modules/sub\n' > "${w}/repo/.git"
_run
t_assert_eq 0 "$?" "a submodule checkout's relative gitdir still runs"
rm -f "${w}/repo/.git"

t_case "a Windows-drive checkout with CRLF over LF blobs is warned about, and still runs"
git init -q "${w}/repo" && git -C "${w}/repo" config core.autocrlf false
printf 'one\n' > "${w}/repo/a.json" && git -C "${w}/repo" add a.json
_run
t_assert_eq 0 "$?" "an LF checkout runs"
t_assert_no_grep "${w}/err" 'CRLF on disk'
printf 'one\r\n' > "${w}/repo/a.json"
_run
t_assert_eq 0 "$?" "a warning, not a refusal"
t_assert_grep "${w}/err" 'WARNING: 1 tracked file.* are LF in git but CRLF on disk'
t_assert_grep "${w}/err" 'git -c core.autocrlf=false clone'
UNAME=Linux UNAME_R="${WSL_KERNEL}" ROOT="" _run
t_assert_no_grep "${w}/err" 'CRLF on disk' "an ext4 checkout is not scanned"
rm -rf "${w}/repo/.git" "${w}/repo/a.json"

t_summary
