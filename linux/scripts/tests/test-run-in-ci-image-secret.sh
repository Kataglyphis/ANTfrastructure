#!/usr/bin/env bash
# run-in-ci-image.sh's S3 level: --secret-file, the host key file's auto mount, its opt-outs, the mode check and the drain, over a fake engine. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/run-in-ci-image-fixture.sh"
RUNNER="${TESTS_DIR}/../run-in-ci-image.sh"

w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT
ci_fake_engine "${w}"
# A key file in the shape the S3 level reads. The values are dummies: the test never reaches a bucket.
printf 'SCCACHE_BUCKET=test-bucket\nAWS_ACCESS_KEY_ID=dummy\n' > "${w}/sccache-s3.env"
chmod 600 "${w}/sccache-s3.env"

# _run [runner options...]: one runner call on ${w}/repo over the fake engine, its stderr in ${w}/err.
_run() { ci_fake_run "${w}" "${w}/repo" "$@"; }

t_case "a mode-600 key file is mounted read-only where the image's compile launcher looks"
_run --secret-file "${w}/sccache-s3.env"
t_assert_eq 0 "$?" "a run with a key file exits 0"
t_assert_grep "${w}/run.args" "type=bind,source=${w}/sccache-s3.env,target=/run/secrets/sccache_s3,readonly"

t_case "the command runs in a subshell and the S3 drain follows it"
t_assert_grep "${w}/run.args" '[(] true'
t_assert_grep "${w}/run.args" '__run_rc=[$][?]; bash /opt/scripts/core/sccache-s3-level.sh drain'

t_case "without --secret-file and without a host key file the run carries no key mount and no drain"
CI_FAKE_S3=on _run
t_assert_eq 0 "$?" "a run without a key file exits 0"
t_assert_no_grep "${w}/run.args" '/run/secrets'
t_assert_no_grep "${w}/run.args" 'sccache-s3-level'
t_assert_grep "${w}/err" "^run-in-ci-image.sh: sccache: disk level .*, S3 level off [(]no key file at ${KATAGLYPHIS_SCCACHE_S3_FILE}[)], RUSTC_WRAPPER "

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

# The host's own key file, where set-sccache-s3-level.sh writes it.
HOST_KEY="${KATAGLYPHIS_SCCACHE_S3_FILE}"
mkdir -p "$(dirname "${HOST_KEY}")"
cp "${w}/sccache-s3.env" "${HOST_KEY}"
chmod 600 "${HOST_KEY}"

t_case "as in CI, a present host key file stays out unless KATAGLYPHIS_SCCACHE_S3=on asks for it"
_run
t_assert_eq 0 "$?" "a run that did not ask exits 0"
t_assert_no_grep "${w}/run.args" '/run/secrets'
t_assert_no_grep "${w}/run.args" 'sccache_start_server'
t_assert_grep "${w}/err" 'S3 level off [(]as in CI; KATAGLYPHIS_SCCACHE_S3=on mounts the host key file[)], '

t_case "KATAGLYPHIS_SCCACHE_S3=on mounts and drains the host key file without --secret-file, and the status line says so"
CI_FAKE_S3=on _run --volume repo-sccache:/var/cache/sccache
t_assert_eq 0 "$?" "a run with the host key file exits 0"
t_assert_grep "${w}/run.args" "type=bind,source=${HOST_KEY},target=/run/secrets/sccache_s3,readonly"
t_assert_grep "${w}/run.args" '__run_rc=[$][?]; bash /opt/scripts/core/sccache-s3-level.sh drain'
t_assert_grep "${w}/err" "^run-in-ci-image.sh: sccache: disk level .*, S3 level on [(]key file ${HOST_KEY}[)], RUSTC_WRAPPER "
t_case "with the S3 level the server starts with it before the command, so the first compile cannot autostart one without it"
t_assert_grep "${w}/run.args" 'source /opt/scripts/core/sccache-s3-level.sh && sccache_start_server; fi; [(] true'


t_case "the key file's path follows XDG_CONFIG_HOME when KATAGLYPHIS_SCCACHE_S3_FILE is unset"
mkdir -p "${w}/xdg/kataglyphis"
cp "${HOST_KEY}" "${w}/xdg/kataglyphis/sccache-s3.env"
chmod 600 "${w}/xdg/kataglyphis/sccache-s3.env"
CI_FAKE_S3=on KATAGLYPHIS_SCCACHE_S3_FILE='' XDG_CONFIG_HOME="${w}/xdg" _run
t_assert_grep "${w}/run.args" "type=bind,source=${w}/xdg/kataglyphis/sccache-s3.env,target=/run/secrets/sccache_s3,readonly"

t_case "--no-s3-level leaves a present host key file out"
CI_FAKE_S3=on _run --no-s3-level
t_assert_eq 0 "$?" "an opted-out run exits 0"
t_assert_no_grep "${w}/run.args" '/run/secrets'
t_assert_no_grep "${w}/run.args" 'sccache-s3-level'
t_assert_grep "${w}/err" 'S3 level off [(]--no-s3-level[)], '
t_assert_no_grep "${w}/run.args" 'sccache_start_server'

t_case "KATAGLYPHIS_SCCACHE_S3=off on the host leaves a present host key file out"
KATAGLYPHIS_SCCACHE_S3=off bash "${RUNNER}" "${w}/repo" --engine "${w}/bin/nerdctl" --image example/ci:latest -- true 2>"${w}/err"
t_assert_eq 0 "$?" "an opted-out run exits 0"
t_assert_no_grep "${w}/run.args" '/run/secrets'
t_assert_grep "${w}/err" 'S3 level off [(]KATAGLYPHIS_SCCACHE_S3=off[)], '

t_case "an explicit --secret-file wins over the host key file"
_run --secret-file "${w}/sccache-s3.env"
t_assert_grep "${w}/run.args" "type=bind,source=${w}/sccache-s3.env,target=/run/secrets/sccache_s3,readonly"
t_assert_no_grep "${w}/run.args" "source=${HOST_KEY},"
t_assert_grep "${w}/err" "S3 level on [(]--secret-file ${w}/sccache-s3.env[)], "

t_case "--secret-file together with --no-s3-level is refused before any engine call"
_run --secret-file "${w}/sccache-s3.env" --no-s3-level
t_assert_eq 2 "$?" "contradicting options exit 2"
t_assert_eq 1 "$(t_rc test -e "${w}/run.args")" "no run after contradicting options"

t_case "a host key file that is not mode 600 is refused before any engine call"
chmod 644 "${HOST_KEY}"
CI_FAKE_S3=on _run
t_assert_eq 2 "$?" "a loose host key file exits 2"
t_assert_grep "${w}/err" "the sccache S3 key file ${HOST_KEY} must be mode 600"
t_assert_eq 1 "$(t_rc test -e "${w}/run.args")" "no run after a loose host key file"
CI_FAKE_S3=on _run --no-s3-level
t_assert_eq 0 "$?" "--no-s3-level runs past a loose host key file"
chmod 600 "${HOST_KEY}"


t_summary
