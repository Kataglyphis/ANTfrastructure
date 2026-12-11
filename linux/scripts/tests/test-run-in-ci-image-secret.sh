#!/usr/bin/env bash
# run-in-ci-image.sh's --secret-file: the key file's mount, its mode check and the drain after the command, over a fake engine. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
RUNNER="${TESTS_DIR}/../run-in-ci-image.sh"

w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT
mkdir -p "${w}/bin" "${w}/repo"
# The runner refuses an empty /workspace, so the runs mount a checkout with one file.
: > "${w}/repo/.keep"
# The fake nerdctl answers every query with nothing and records the run's arguments.
cat > "${w}/bin/nerdctl" <<EOF
#!/usr/bin/env bash
[ "\$1" = run ] || exit 0
printf '%s\n' "\$*" > "${w}/run.args"
EOF
chmod +x "${w}/bin/nerdctl"
# A key file in the shape the S3 level reads. The values are dummies: the test never reaches a bucket.
printf 'SCCACHE_BUCKET=test-bucket\nAWS_ACCESS_KEY_ID=dummy\n' > "${w}/sccache-s3.env"
chmod 600 "${w}/sccache-s3.env"

# _run [runner options...]: one runner call over the fake engine, its stderr in ${w}/err.
_run() {
  rm -f "${w}/run.args"
  bash "${RUNNER}" "${w}/repo" --engine "${w}/bin/nerdctl" --image example/ci:latest "$@" -- true 2>"${w}/err"
}

t_case "a mode-600 key file is mounted read-only where the image's compile launcher looks"
_run --secret-file "${w}/sccache-s3.env"
t_assert_eq 0 "$?" "a run with a key file exits 0"
t_assert_grep "${w}/run.args" "type=bind,source=${w}/sccache-s3.env,target=/run/secrets/sccache_s3,readonly"

t_case "the command runs in a subshell and the S3 drain follows it"
t_assert_grep "${w}/run.args" '[(] true'
t_assert_grep "${w}/run.args" '__run_rc=[$][?]; bash /opt/scripts/core/sccache-s3-level.sh drain'

t_case "without --secret-file the run carries no key mount and no drain"
_run
t_assert_no_grep "${w}/run.args" '/run/secrets'
t_assert_no_grep "${w}/run.args" 'sccache-s3-level'

t_case "a key file that is not mode 600 is refused before any engine call"
cp "${w}/sccache-s3.env" "${w}/loose.env"
chmod 644 "${w}/loose.env"
_run --secret-file "${w}/loose.env"
t_assert_eq 2 "$?" "a loose key file exits 2"
t_assert_eq 1 "$(t_rc test -e "${w}/run.args")" "no run after a refused key file"

t_case "a missing key file is refused before any engine call"
_run --secret-file "${w}/absent.env"
t_assert_eq 2 "$?" "a missing key file exits 2"
t_assert_eq 1 "$(t_rc test -e "${w}/run.args")" "no run after a missing key file"

t_summary
