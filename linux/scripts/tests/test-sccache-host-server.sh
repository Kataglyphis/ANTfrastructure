#!/usr/bin/env bash
# sccache-host-server.sh's own cases: the level it picks, when it restarts, and that the key reaches only the server; a stub sccache, a local listener, no network.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../../host-config/sccache-host-server.sh"

# A stub server: its state file names the level it runs on, and a listener on SCCACHE_SERVER_PORT stands for the open port.
_sandbox() {
  # Fresh listeners per case: the harness's never accept, so a shared one runs out of backlog.
  [ "${#LISTENERS[@]}" -eq 0 ] || kill "${LISTENERS[@]}" 2>/dev/null
  t_listen_tcp; S3_PORT="${T_PORT}"; LISTENERS=("${T_LISTENER}")
  t_listen_tcp; SERVER_PORT="${T_PORT}"; LISTENERS+=("${T_LISTENER}")
  CASE_DIR="$(t_mktemp -d)"
  mkdir -p "${CASE_DIR}/stubs" "${CASE_DIR}/home"
  echo "${T_LISTENER}" > "${CASE_DIR}/listener"
  cat > "${CASE_DIR}/stubs/sccache" <<'SH'
#!/usr/bin/env bash
state="${STUB_DIR}/level"
case "$1" in
  --start-server)
    if [ "${SCCACHE_MULTILEVEL_CHAIN:-}" = disk,s3 ]; then
      # A refused server is gone, so its port closes; a taken port stays open under the other server.
      if [ -e "${STUB_DIR}/refuse-s3" ]; then
        echo "start s3 refused" >> "${STUB_DIR}/calls.log"
        kill "$(cat "${STUB_DIR}/listener")"
        # The signal returns before the port closes, and the subject looks at the port next.
        for _ in {1..100}; do timeout 1 bash -c ': >"/dev/tcp/127.0.0.1/$1"' _ "${SCCACHE_SERVER_PORT}" 2>/dev/null || break; sleep 0.02; done
        exit 2
      fi
      if [ -e "${STUB_DIR}/port-taken" ]; then rm "${STUB_DIR}/port-taken"; echo "start s3 port taken" >> "${STUB_DIR}/calls.log"; exit 2; fi
      echo s3 > "${state}"
    else
      echo disk > "${state}"
    fi
    echo "start $(cat "${state}") key=${AWS_SECRET_ACCESS_KEY:-none} webdav=${SCCACHE_WEBDAV_ENDPOINT:-none} idle=${SCCACHE_IDLE_TIMEOUT:-unset}" >> "${STUB_DIR}/calls.log" ;;
  --stop-server) echo stop >> "${STUB_DIR}/calls.log" ;;
  --show-stats)
    n="$(cat "${STUB_DIR}/requests" 2>/dev/null || echo 0)"
    [ ! -e "${STUB_DIR}/busy" ] || echo "$((n + 1))" > "${STUB_DIR}/requests"
    levels='null'
    [ "$(cat "${state}")" != s3 ] || levels='[{"name":"L0 (disk)"},{"name":"L1 (s3)"}]'
    printf '{"stats":{"compile_requests":%s,"multi_level":%s}}\n' "${n}" "${levels}" ;;
esac
SH
  chmod 755 "${CASE_DIR}/stubs/sccache"
  printf '%s\n' SCCACHE_BUCKET=b "SCCACHE_ENDPOINT=http://127.0.0.1:${S3_PORT}" AWS_ACCESS_KEY_ID=id AWS_SECRET_ACCESS_KEY=s3cret > "${CASE_DIR}/key.env"
}

# _run [NAME=value...]: the subject in a cleared environment, with SUBJECT_ARG when set; OUT and RC hold its output and status.
_run() {
  OUT="$(env -i PATH="${CASE_DIR}/stubs:/usr/bin:/bin" HOME="${CASE_DIR}/home" STUB_DIR="${CASE_DIR}" NO_COLOR=1 SCCACHE_S3_PROBE_TRIES=1 \
    SCCACHE_SERVER_PORT="${SERVER_PORT}" KATAGLYPHIS_SCCACHE_S3_FILE="${CASE_DIR}/key.env" "$@" bash "${SUBJECT}" ${SUBJECT_ARG:+"${SUBJECT_ARG}"} 2>&1)"
  RC=$?
}
_calls() { paste -sd'|' "${CASE_DIR}/calls.log" 2>/dev/null; }

LISTENERS=()
trap '[ "${#LISTENERS[@]}" -eq 0 ] || kill "${LISTENERS[@]}" 2>/dev/null' EXIT

t_case "a server on disk moves to S3 when the bucket answers, and the key reaches that server"
_sandbox; echo disk > "${CASE_DIR}/level"
_run SCCACHE_WEBDAV_ENDPOINT=http://old
t_assert_eq 0 "${RC}" "the run exits 0"
t_assert_eq "stop|start s3 key=s3cret webdav=none idle=0" "$(_calls)" "one restart, with the key, no WebDAV and no idle exit"
t_assert_contains "${OUT}" "disk -> s3" "the change is reported"

t_case "a server that already has the wanted level is left alone"
_sandbox; echo s3 > "${CASE_DIR}/level"
_run
t_assert_eq "" "$(_calls)" "nothing is stopped or started"

t_case "a dead bucket moves the server to disk alone, without the key"
_sandbox; echo s3 > "${CASE_DIR}/level"
sed 's#^SCCACHE_ENDPOINT=.*#SCCACHE_ENDPOINT=http://127.0.0.1:1#' "${CASE_DIR}/key.env" > "${CASE_DIR}/dead.env"
touch "${CASE_DIR}/busy"
_run SCCACHE_S3_SECRET_FILE="${CASE_DIR}/dead.env"
t_assert_eq "stop|start disk key=none webdav=none idle=0" "$(_calls)" "it restarts at once, even while busy"
t_assert_contains "${OUT}" "runs on disk alone" "the reason is reported"

t_case "a busy disk server is not interrupted to gain S3"
_sandbox; echo disk > "${CASE_DIR}/level"
touch "${CASE_DIR}/busy"
_run
t_assert_eq "" "$(_calls)" "no restart under a running build"
t_assert_contains "${OUT}" "S3 joins at the next check" "the delay is reported"

t_case "a server the bucket refuses starts on disk alone"
_sandbox; echo disk > "${CASE_DIR}/level"
touch "${CASE_DIR}/refuse-s3"
_run
t_assert_eq 0 "${RC}" "the run exits 0"
t_assert_eq "stop|start s3 refused|stop|start disk key=none webdav=none idle=0" "$(_calls)" "disk follows the refused start"

t_case "a compile that takes the port first does not cost the S3 level"
_sandbox; echo disk > "${CASE_DIR}/level"
touch "${CASE_DIR}/port-taken"
_run
t_assert_eq "stop|start s3 port taken|stop|start s3 key=s3cret webdav=none idle=0" "$(_calls)" "the S3 start is tried again"
t_assert_contains "${OUT}" "disk -> s3" "the server ends on S3"

t_case "KATAGLYPHIS_SCCACHE_S3=off leaves the S3 level out"
_sandbox; echo s3 > "${CASE_DIR}/level"
_run KATAGLYPHIS_SCCACHE_S3=off
t_assert_eq "stop|start disk key=none webdav=none idle=0" "$(_calls)" "the server moves to disk"

t_case "--install writes a disk-only config and enables both units; --uninstall removes both"
_sandbox; echo disk > "${CASE_DIR}/level"
t_write_exec_stub "${CASE_DIR}/stubs/systemctl"
echo 'echo "systemctl $*" >> "${STUB_DIR}/calls.log"' >> "${CASE_DIR}/stubs/systemctl"
SUBJECT_ARG=--install _run SCCACHE_HOST_CACHE_GIB=2
CONF="${CASE_DIR}/home/.config/sccache/config"
t_assert_eq 0 "${RC}" "the install exits 0"
t_assert_contains "$(sed '/^\[/,$d' "${CONF}")" "server_startup_timeout_ms = 30000" "the start limit stands above the first table"
t_assert_contains "$(cat "${CONF}")" 'chain = ["disk"]' "the config names disk alone"
t_assert_contains "$(cat "${CONF}")" "size = 2147483648" "the size is in bytes"
# The sandbox's random name can hold "s3" itself.
t_assert_eq "" "$(sed "s#${CASE_DIR}##" "${CONF}" | grep -iE 's3|secret')" "no bucket and no key in the config"
t_assert_contains "$(_calls)" "enable kataglyphis-sccache.service kataglyphis-sccache.timer" "the service and the timer are enabled"
t_assert_contains "$(cat "${CASE_DIR}/home/.config/systemd/user/kataglyphis-sccache.service")" "WantedBy=default.target" "the server starts with the session, before the timer"
SUBJECT_ARG=--uninstall _run
t_assert_eq "" "$(find "${CASE_DIR}/home/.config" "${CASE_DIR}/home/.local" -type f)" "no file stays behind"

t_case "an unknown argument is refused with exit 2"
_sandbox; echo disk > "${CASE_DIR}/level"
SUBJECT_ARG=--bogus _run
t_assert_eq 2 "${RC}" "the refusal exits 2"
t_assert_eq "" "$(_calls)" "nothing was called"

t_summary
