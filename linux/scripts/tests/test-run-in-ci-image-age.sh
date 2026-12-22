#!/usr/bin/env bash
# run-in-ci-image.sh pulls a local copy the registry no longer names, else one older than RUN_IN_CI_IMAGE_MAX_AGE_DAYS, over a fake engine. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
RUNNER="${TESTS_DIR}/../run-in-ci-image.sh"

w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT
mkdir -p "${w}/bin" "${w}/repo"
# The fake nerdctl reports FAKE_CREATED, FAKE_DIGEST as the local manifest and FAKE_REGISTRY as the registry's digests; it records pulls, registry queries and runs.
cat > "${w}/bin/nerdctl" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
  "image inspect")
    [[ "\$*" == *Created* ]] && printf '%s\n' "\${FAKE_CREATED:-}"
    [[ "\$*" == *ManifestDesc* ]] && printf '%s\n' "\${FAKE_DIGEST:-}"
    exit 0 ;;
  "manifest inspect") printf '%s\n' "\$*" >> "${w}/manifest.args"; printf '%s\n' "\${FAKE_REGISTRY:-}"; exit 0 ;;
esac
case "\$1" in
  pull) printf '%s\n' "\$*" >> "${w}/pull.args"; exit "\${FAKE_PULL_RC:-0}" ;;
  run) printf '%s\n' "\$*" > "${w}/run.args"; exit 0 ;;
esac
exit 0
EOF
chmod +x "${w}/bin/nerdctl"
# The runner mounts the host's S3 key file on its own, so the suite points it at a path that does not exist.
export KATAGLYPHIS_SCCACHE_S3_FILE="${w}/host-key/sccache-s3.env"

# The host may export its own limits and age; the suite sets each case's.
unset RUN_IN_CI_IMAGE_MAX_AGE_DAYS RUN_IN_CI_IMAGE_MEMORY RUN_IN_CI_IMAGE_CPUS

# _run [NAME=VALUE...]: one runner call over the fake engine, its stderr in ${w}/err.
_run() {
  rm -f "${w}/run.args" "${w}/pull.args" "${w}/manifest.args"
  env "$@" bash "${RUNNER}" "${w}/repo" \
    --engine "${w}/bin/nerdctl" --image example/ci:latest --platform linux/arm64 -- true 2>"${w}/err"
}
_days_ago() { date -u -d "$1 days ago" +%Y-%m-%dT%H:%M:%SZ; }

t_case "a copy older than the default week is pulled for its platform before the run"
_run FAKE_CREATED="$(_days_ago 21)"
t_assert_grep "${w}/pull.args" '^pull --platform linux/arm64 example/ci:latest$'
t_assert_grep "${w}/err" 'is 21 days old \(over 7\); pulling the current one'
t_assert_eq 0 "$(t_rc test -e "${w}/run.args")" "the run follows the pull"

t_case "a copy within the limit is not pulled"
_run FAKE_CREATED="$(_days_ago 3)"
t_assert_eq 1 "$(t_rc test -e "${w}/pull.args")" "no pull for a three-day-old copy"
t_assert_eq 0 "$(t_rc test -e "${w}/run.args")" "the run goes ahead"

t_case "the environment sets the limit, and 0 keeps any local copy"
_run FAKE_CREATED="$(_days_ago 3)" RUN_IN_CI_IMAGE_MAX_AGE_DAYS=2
t_assert_grep "${w}/err" 'is 3 days old \(over 2\)'
_run FAKE_CREATED="$(_days_ago 400)" RUN_IN_CI_IMAGE_MAX_AGE_DAYS=0
t_assert_eq 1 "$(t_rc test -e "${w}/pull.args")" "no pull with the limit at 0"

t_case "a failed pull warns and runs the old copy, so an offline host still builds"
_run FAKE_CREATED="$(_days_ago 30)" FAKE_PULL_RC=1
t_assert_grep "${w}/err" 'WARNING: could not pull example/ci:latest; running the 30-day-old local copy'
t_assert_eq 0 "$(t_rc test -e "${w}/run.args")" "the run goes ahead on the old copy"

t_case "a stamp date cannot read, or no local copy, pulls nothing here"
_run FAKE_CREATED="not a date"
t_assert_eq 1 "$(t_rc test -e "${w}/pull.args")" "no pull for an unreadable stamp"
_run FAKE_CREATED=""
t_assert_eq 1 "$(t_rc test -e "${w}/pull.args")" "no age check without a local copy"

OLD="sha256:$(printf '1%.0s' {1..64})" NEW="sha256:$(printf '2%.0s' {1..64})" ARM="sha256:$(printf '3%.0s' {1..64})"

t_case "a local copy the registry's manifest still names is current, however old, and the status line names its digest"
_run FAKE_CREATED="$(_days_ago 21)" FAKE_DIGEST="${OLD}" FAKE_REGISTRY="${ARM}
${OLD}"
t_assert_grep "${w}/manifest.args" '^manifest inspect example/ci:latest$'
t_assert_eq 1 "$(t_rc test -e "${w}/pull.args")" "no pull for the registry's own copy"
t_assert_grep "${w}/err" "^run-in-ci-image.sh: image example/ci:latest, local copy created .*, digest ${OLD}$"

t_case "a local copy the registry's manifest no longer names is pulled, however new"
_run FAKE_CREATED="$(_days_ago 1)" FAKE_DIGEST="${OLD}" FAKE_REGISTRY="${ARM}
${NEW}"
t_assert_grep "${w}/pull.args" '^pull --platform linux/arm64 example/ci:latest$'
t_assert_grep "${w}/err" "the registry's example/ci:latest no longer names the local copy ${OLD}; pulling the current one"

t_case "with the limit at 0 the registry is not asked"
_run FAKE_CREATED="$(_days_ago 1)" FAKE_DIGEST="${OLD}" FAKE_REGISTRY="${NEW}" RUN_IN_CI_IMAGE_MAX_AGE_DAYS=0
t_assert_eq 1 "$(t_rc test -e "${w}/manifest.args")" "no registry query"
t_assert_eq 1 "$(t_rc test -e "${w}/pull.args")" "no pull"

t_case "a malformed limit is refused before any engine call"
_run FAKE_CREATED="$(_days_ago 30)" RUN_IN_CI_IMAGE_MAX_AGE_DAYS=week
t_assert_eq 2 "$?" "a non-numeric limit exits 2"
t_assert_eq 1 "$(t_rc test -e "${w}/run.args")" "no run after a refused limit"

t_summary
