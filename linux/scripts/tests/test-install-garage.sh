#!/usr/bin/env bash
# install-garage.sh on a fake release: plan, digest refusal, install, restart only when idle, rollback, staging failure. Does not cover a real garage.service, the real S3 port or the real binary.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
INSTALLER="${TESTS_DIR}/../../host-config/install-garage.sh"

# _fake_garage <path> <version>: answers --version and `-c <cfg> status`, the two calls the installer makes.
_fake_garage() {
  mkdir -p "$(dirname "$1")"
  printf '%s\n' '#!/usr/bin/env bash' 'case "$1" in' "  --version) echo \"garage v$2 [features: test]\" ;;" '  -c) exit 0 ;;' '  *) exit 1 ;;' 'esac' > "$1"
  chmod 755 "$1"
}

# _stubs <dir>: systemctl, ss, uname and install; the first three answer from STUB_* variables, install fails staging when STUB_INSTALL_FAIL=1.
_stubs() {
  mkdir -p "$1"
  cat > "$1/systemctl" <<'SH'
#!/usr/bin/env bash
echo "systemctl $*" >> "${STUB_CALLS}"
case "$1" in
  is-active)
    case "$*" in *sccache-evict*) [ "${STUB_EVICT:-0}" = 1 ]; exit $? ;; esac
    exit 0 ;;
  show) echo "${STUB_STARTED:-Sun 2099-01-01 00:00:00 UTC}" ;;
esac
exit 0
SH
  cat > "$1/ss" <<'SH'
#!/usr/bin/env bash
case "${STUB_SS:-idle}" in
  fail) exit 1 ;;
  busy) echo "ESTAB 0 0 10.8.0.1:3900 10.8.0.9:51234" ;;
esac
exit 0
SH
  cat > "$1/uname" <<'SH'
#!/usr/bin/env bash
echo "${STUB_ARCH:-x86_64}"
SH
  printf '#!/usr/bin/env bash\ncase "$*" in\n  *.new) if [ "${STUB_INSTALL_FAIL:-0}" = 1 ]; then exit 1; fi ;;\nesac\nexec %s "$@"\n' "$(command -v install)" > "$1/install"
  chmod 755 "$1/systemctl" "$1/ss" "$1/uname" "$1/install"
}

# _pins <dir> <version> <sha>: the tool-pins file the installer reads in this case.
_pins() {
  printf 'GARAGE_VERSION=%s\nGARAGE_DOWNLOAD_BASE=file://%s/release/_releases/v\nGARAGE_LINUX_X86_64_SHA256=%s\n' "$2" "$1" "$3" > "$1/tool-pins.env"
}

# _new_case: sets CASE_DIR, OLD_SHA and NEW_SHA; garage v2.5.0 is installed and v9.9.9 is the release to move to.
_new_case() {
  unset ARMED STUB_SS STUB_EVICT STUB_STARTED STUB_ARCH STUB_INSTALL_FAIL
  CASE_DIR="$(t_mktemp -d)"
  _stubs "${CASE_DIR}/stubs"
  _fake_garage "${CASE_DIR}/bin/garage" 2.5.0
  _fake_garage "${CASE_DIR}/release/_releases/v9.9.9/x86_64-unknown-linux-musl/garage" 9.9.9
  OLD_SHA="$(sha256sum "${CASE_DIR}/bin/garage" | cut -d' ' -f1)"
  NEW_SHA="$(sha256sum "${CASE_DIR}/release/_releases/v9.9.9/x86_64-unknown-linux-musl/garage" | cut -d' ' -f1)"
  _pins "${CASE_DIR}" 9.9.9 "${NEW_SHA}"
  : > "${CASE_DIR}/calls.log"
}

# _run [installer args]: runs the installer on CASE_DIR; OUT holds its output and RC its exit code.
_run() {
  RC=0
  OUT="$(env PATH="${CASE_DIR}/stubs:${PATH}" STUB_CALLS="${CASE_DIR}/calls.log" \
    GARAGE_TOOL_PINS="${CASE_DIR}/tool-pins.env" GARAGE_BIN="${CASE_DIR}/bin/garage" \
    GARAGE_CONFIG="${CASE_DIR}/garage.toml" GARAGE_BACKUP_DIR="${CASE_DIR}/backups" \
    GARAGE_INSTALL_CONFIRM="${ARMED:-0}" STUB_SS="${STUB_SS:-idle}" STUB_EVICT="${STUB_EVICT:-0}" \
    STUB_STARTED="${STUB_STARTED:-}" STUB_ARCH="${STUB_ARCH:-x86_64}" STUB_INSTALL_FAIL="${STUB_INSTALL_FAIL:-0}" \
    bash "${INSTALLER}" "$@" 2>&1)" || RC=$?
}

_restarts() { grep -c 'systemctl restart' "${CASE_DIR}/calls.log" || true; }
_disk_sha() { sha256sum "${CASE_DIR}/bin/garage" | cut -d' ' -f1; }
_backup_count() { ls -A "${CASE_DIR}/backups" 2>/dev/null | wc -l | tr -d ' '; }

t_case "a dry run plans the install and changes nothing"
_new_case
_run
t_assert_eq "${RC}" 0 "the dry run exits 0"
t_assert_contains "${OUT}" "plan: install v9.9.9 over v2.5.0" "the plan names both versions"
t_assert_eq "$(_disk_sha)" "${OLD_SHA}" "the binary is untouched"
t_assert_eq "$(_backup_count)" 0 "no backup is made"

t_case "a binary that matches the pin, under a unit started after it, is up to date"
_new_case
_pins "${CASE_DIR}" 2.5.0 "${OLD_SHA}"
_run
t_assert_eq "${RC}" 0 "up to date exits 0"
t_assert_contains "${OUT}" "up to date" "the run says so"

t_case "a download whose digest differs from the pin is refused and nothing changes"
_new_case
_pins "${CASE_DIR}" 9.9.9 "$(printf '0%.0s' {1..64})"
ARMED=1 _run
t_assert_eq "${RC}" 1 "a mismatch exits 1"
t_assert_contains "${OUT}" "checksum mismatch" "the refusal names the digest"
t_assert_eq "$(_disk_sha)" "${OLD_SHA}" "the old binary is still in place"
t_assert_eq "$(_backup_count)" 0 "no backup is made for a refused download"

t_case "an armed run installs the pinned binary, keeps the old one, and leaves the restart pending"
_new_case
STUB_STARTED="Mon 2000-01-03 00:00:00 UTC" ARMED=1 _run
t_assert_eq "${RC}" 0 "the install exits 0"
t_assert_contains "${OUT}" "installed v9.9.9" "the run reports the install"
t_assert_contains "$("${CASE_DIR}/bin/garage" --version)" "v9.9.9" "the binary on disk is the new one"
t_assert_contains "${OUT}" "restart pending" "the running unit waits for a restart"
t_assert_eq "$(sha256sum "${CASE_DIR}/backups"/garage-v2.5.0-* | cut -d' ' -f1)" "${OLD_SHA}" "the previous binary is kept"

t_case "a binary that cannot be staged stops the install and keeps the old one"
_new_case
STUB_STARTED="Mon 2000-01-03 00:00:00 UTC" STUB_INSTALL_FAIL=1 ARMED=1 _run
t_assert_eq "${RC}" 1 "a failed stage exits 1; a silent install would exit 0"
t_assert_contains "${OUT}" "could not stage" "the failure is named"
t_assert_eq "$(_disk_sha)" "${OLD_SHA}" "the old binary is still in place"
t_assert_eq "$(_restarts)" 0 "garage.service is not restarted"

t_case "--restart waits while an S3 client is connected"
_new_case
STUB_STARTED="Mon 2000-01-03 00:00:00 UTC" STUB_SS=busy ARMED=1 _run --restart
t_assert_eq "${RC}" 0 "a waiting restart still exits 0"
t_assert_contains "${OUT}" "S3 connections on :3900: 1" "the run names the count"
t_assert_eq "$(_restarts)" 0 "garage.service is not restarted"

t_case "--restart waits while sccache-evict is running"
_new_case
STUB_STARTED="Mon 2000-01-03 00:00:00 UTC" STUB_EVICT=1 ARMED=1 _run --restart
t_assert_contains "${OUT}" "sccache-evict.service is running" "the run names the eviction"
t_assert_eq "$(_restarts)" 0 "garage.service is not restarted"

t_case "--restart waits when ss cannot say whether clients are connected"
_new_case
STUB_STARTED="Mon 2000-01-03 00:00:00 UTC" STUB_SS=fail ARMED=1 _run --restart
t_assert_contains "${OUT}" "S3 connections on :3900: unknown" "an unanswered count counts as busy"
t_assert_eq "$(_restarts)" 0 "garage.service is not restarted"

t_case "--restart on an idle S3 server restarts garage.service and waits for it to answer"
_new_case
STUB_STARTED="Mon 2000-01-03 00:00:00 UTC" ARMED=1 _run --restart
t_assert_eq "${RC}" 0 "the restart exits 0"
t_assert_contains "${OUT}" "restarted garage.service" "the run reports the restart"
t_assert_eq "$(_restarts)" 1 "garage.service is restarted once"

t_case "--rollback restores the kept binary"
_new_case
STUB_STARTED="Mon 2000-01-03 00:00:00 UTC" ARMED=1 _run
ARMED=1 _run --rollback
t_assert_eq "${RC}" 0 "the rollback exits 0"
t_assert_contains "${OUT}" "restored" "the run reports the restore"
t_assert_eq "$(_disk_sha)" "${OLD_SHA}" "the old binary is back in place"

t_case "--rollback refuses when there is no backup"
_new_case
ARMED=1 _run --rollback
t_assert_eq "${RC}" 1 "no backup exits 1"
t_assert_contains "${OUT}" "no backup in" "the refusal names the backup dir"

t_case "a host that is not x86_64 is refused before anything is written"
_new_case
STUB_ARCH=aarch64 _run
t_assert_eq "${RC}" 1 "the refusal exits 1"
t_assert_contains "${OUT}" "covers x86_64 only" "the refusal names the pin's arch"

t_case "a pin file without GARAGE_VERSION stops the run"
_new_case
sed -i '/^GARAGE_VERSION=/d' "${CASE_DIR}/tool-pins.env"
_run
t_assert_eq "${RC}" 1 "a missing pin exits 1"
t_assert_contains "${OUT}" "no GARAGE_VERSION" "the message names the key"

t_case "an unknown flag is refused"
_new_case
_run --bogus
t_assert_eq "${RC}" 1 "an unknown flag exits 1"

t_summary
