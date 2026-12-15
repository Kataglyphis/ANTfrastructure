#!/usr/bin/env bash
# init-sccache.sh's own cases: refusals before any change, the dry run, the order of the steps, and the probe's verdict; stubs only, no network, no real sccache.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
WRAPPER="${TESTS_DIR}/../../host-config/init-sccache.sh"

# _sandbox <dir>: the host-config layout the wrapper expects, with stubs that log to <dir>/calls.log and the real logging helpers.
_sandbox() {
  local dir="$1"
  mkdir -p "${dir}/host-config" "${dir}/scripts/01-core" "${dir}/scripts/02-toolchain" "${dir}/stubs" "${dir}/home"
  cp "${WRAPPER}" "${dir}/host-config/init-sccache.sh"
  cp "${TESTS_DIR}/../01-core/logging.sh" "${TESTS_DIR}/../01-core/sccache-s3-level.sh" "${dir}/scripts/01-core/"
  cat > "${dir}/host-config/install-sccache.sh" <<'SH'
#!/usr/bin/env bash
echo "install-sccache${1:+ $*}" >> "${SANDBOX_CALLS}"
echo "[INFO] already at 0.21.0"
SH
  cat > "${dir}/host-config/set-sccache-s3-level.sh" <<'SH'
#!/usr/bin/env bash
echo "set-key $*" >> "${SANDBOX_CALLS}"
mkdir -p "$(dirname "${KATAGLYPHIS_SCCACHE_S3_FILE}")"
printf 'AWS_SECRET_ACCESS_KEY=stub\n' > "${KATAGLYPHIS_SCCACHE_S3_FILE}"
SH
  cat > "${dir}/scripts/02-toolchain/probe-sccache.sh" <<'SH'
#!/usr/bin/env bash
echo "probe strict=${PROBE_STRICT:-unset} sccache_dir=${SCCACHE_DIR:-unset}" >> "${SANDBOX_CALLS}"
if [ -f "${KATAGLYPHIS_SCCACHE_S3_FILE}" ] && [ "${PROBE_STUB_S3:-ok}" = ok ]; then
  echo "S3 level: ok"
else
  echo "S3 level: not configured, disk only (the standard has both levels: docs/sccache-standard.md)"
fi
exit "${PROBE_STUB_RC:-0}"
SH
  cat > "${dir}/stubs/sccache" <<'SH'
#!/usr/bin/env bash
echo "sccache $*" >> "${SANDBOX_CALLS}"
SH
  chmod 755 "${dir}/host-config/install-sccache.sh" "${dir}/host-config/set-sccache-s3-level.sh" \
    "${dir}/scripts/02-toolchain/probe-sccache.sh" "${dir}/stubs/sccache"
}

# _run_wrapper <dir> [args...]: the wrapper in a cleared environment, HOME inside <dir>; OUT and RC hold its output and status.
_run_wrapper() {
  local dir="$1"
  shift
  # shellcheck disable=SC2034 # passed by name to t_run_clean
  local -a env_pairs=(PATH="${dir}/stubs:/usr/bin:/bin" HOME="${dir}/home" SANDBOX_CALLS="${dir}/calls.log"
    KATAGLYPHIS_SCCACHE_S3_FILE="${dir}/home/.config/kataglyphis/sccache-s3.env"
    PROBE_STUB_S3="${PROBE_STUB_S3:-ok}" PROBE_STUB_RC="${PROBE_STUB_RC:-0}")
  t_run_clean "${dir}/host-config/init-sccache.sh" env_pairs "$@"
}

# _init_case [key-file-text]: a new case directory with the sandbox, and a key file with that text when one is given.
_init_case() {
  CASE_DIR="$(t_mktemp -d)"
  _sandbox "${CASE_DIR}"
  if [ "$#" -gt 0 ]; then
    mkdir -p "${CASE_DIR}/home/.config/kataglyphis"
    printf '%s\n' "$1" > "${CASE_DIR}/home/.config/kataglyphis/sccache-s3.env"
  fi
}

# _endpoint_run <dir>: the wrapper with an endpoint and a key; RC and OUT hold its status and output.
_endpoint_run() {
  _run_wrapper "$1" --endpoint https://garage.example --access-key-id KEY1
}

# _run_with_endpoint <dir>: _endpoint_run, which must exit 0.
_run_with_endpoint() {
  _endpoint_run "$1"
  t_assert_eq 0 "${RC}" "the run exits 0"
}

t_case "no key file and no --endpoint: refused with exit 2, before anything runs"
CASE_DIR="$(t_mktemp -d)"
_sandbox "${CASE_DIR}"
_run_wrapper "${CASE_DIR}"
t_assert_eq 2 "${RC}" "the refusal exits 2"
t_assert_contains "${OUT}" "pass --endpoint URL and --access-key-id ID" "the refusal names what is missing"
t_assert_eq absent "$([ -e "${CASE_DIR}/calls.log" ] && echo present || echo absent)" "nothing was called"

t_case "--dry-run prints the plan, calls only the installer's dry run, and changes nothing"
CASE_DIR="$(t_mktemp -d)"
_sandbox "${CASE_DIR}"
_run_wrapper "${CASE_DIR}" --dry-run
t_assert_eq 0 "${RC}" "the dry run exits 0"
t_assert_contains "${OUT}" "dry run: nothing changes" "the dry run says so"
t_assert_eq "install-sccache --dry-run" "$(paste -sd'|' "${CASE_DIR}/calls.log")" "only the installer's dry run is called"
t_assert_eq absent "$([ -e "${CASE_DIR}/home/.config/kataglyphis/sccache-s3.env" ] && echo present || echo absent)" "no key file is written"
t_assert_eq absent "$([ -e "${CASE_DIR}/home/.cache/sccache" ] && echo present || echo absent)" "SCCACHE_DIR is not created"

t_case "a first run installs, stores the key, stops the server, and the probe answers S3 level: ok"
_init_case
_run_with_endpoint "${CASE_DIR}"
t_assert_eq "install-sccache|set-key --endpoint https://garage.example --access-key-id KEY1|sccache --stop-server|probe strict=1 sccache_dir=${CASE_DIR}/home/.cache/sccache" "$(paste -sd'|' "${CASE_DIR}/calls.log")" "the steps run in this order"
t_assert_contains "${OUT}" "S3 level: ok" "the probe's verdict is shown"
t_assert_contains "${OUT}" "export SCCACHE_DIR=\"${CASE_DIR}/home/.cache/sccache\"" "the profile line is printed"

t_case "a stored key skips the key step; endpoint arguments are then reported as unused"
_init_case 'AWS_SECRET_ACCESS_KEY=old'
_run_with_endpoint "${CASE_DIR}"
t_assert_eq "install-sccache|probe strict=1 sccache_dir=${CASE_DIR}/home/.cache/sccache" "$(paste -sd'|' "${CASE_DIR}/calls.log")" "no key is stored and no server is stopped"
t_assert_contains "${OUT}" "are not used" "the endpoint arguments are reported as unused"

t_case "a probe without S3 level: ok fails the run"
_init_case
PROBE_STUB_S3=off _endpoint_run "${CASE_DIR}"
t_assert_eq 1 "${RC}" "a probe without S3 level: ok fails the run"
t_assert_contains "${OUT}" "does not report S3 level: ok" "the refusal says what the probe must report"

t_case "a probe that exits non-zero fails the run, even with S3 level: ok"
_init_case
PROBE_STUB_RC=1 _endpoint_run "${CASE_DIR}"
t_assert_eq 1 "${RC}" "the run fails"
t_assert_contains "${OUT}" "the probe failed with status 1" "the refusal names the status"

t_case "a failed installer stops the run before any key is stored"
CASE_DIR="$(t_mktemp -d)"
_sandbox "${CASE_DIR}"
printf '%s\n' '#!/usr/bin/env bash' 'echo install-sccache >> "${SANDBOX_CALLS}"' 'exit 1' > "${CASE_DIR}/host-config/install-sccache.sh"
chmod 755 "${CASE_DIR}/host-config/install-sccache.sh"
_run_wrapper "${CASE_DIR}" --endpoint https://garage.example --access-key-id KEY1
t_assert_eq 1 "${RC}" "the run fails"
t_assert_eq "install-sccache" "$(paste -sd'|' "${CASE_DIR}/calls.log")" "no key step and no probe run after the failed installer"

t_case "an unknown argument is refused with exit 2"
CASE_DIR="$(t_mktemp -d)"
_sandbox "${CASE_DIR}"
_run_wrapper "${CASE_DIR}" --bogus
t_assert_eq 2 "${RC}" "the refusal exits 2"
t_assert_eq absent "$([ -e "${CASE_DIR}/calls.log" ] && echo present || echo absent)" "nothing was called"

t_summary
