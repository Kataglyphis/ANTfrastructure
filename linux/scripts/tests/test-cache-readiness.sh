#!/usr/bin/env bash
# Stubbed cache functions cover startup policy, health verdicts and launcher bytes; the RUN-form cases run the real probe on a fake sccache, so real daemons, compilers and S3 networks are not covered.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CORE="${1:-${TESTS_DIR}/../01-core}"
PROBE="${2:-${TESTS_DIR}/../02-toolchain/probe-sccache.sh}"
RECEIPT="${3:-}"
[ -z "$RECEIPT" ] || : > "$RECEIPT"
_cache_receipt_contract() {
  local receipt="$2/receipt with spaces"
  t_case 'optional receipts preserve field order and shell quoting'
  t_assert_ok t_record_fixture_receipt '' ignored
  t_assert_eq '' "$(t_record_fixture_receipt '' ignored)"
  t_record_fixture_receipt "$receipt" 'first value' '' 'second*'
  t_assert_eq "first\\ value '' second\\* " "$(cat "$receipt")"
}
_t_probe_file _cache_receipt_contract

_cache_readiness_worker() {
  local WORK="$1"
  mkdir -p "$WORK/01-core" "$WORK/toolchain" "$WORK/installed"
  cp "$CORE/compiler-cache-utils.sh" "$WORK/01-core/"
  awk '/^cat > .*probe.c/ {exit} {print}' "$PROBE" > "$WORK/toolchain/probe-sccache.sh"
cat > "$WORK/worker.sh" <<'WORKER'
set -uo pipefail
source "$1"
core="$2"; fixture="$3"; caller="$4"; hook_status="$5"; health_status="$6"
source "$core/compiler-cache-utils.sh"
# Installed-path lookup is redirected into a disposable fixture without touching /opt.
if declare -F compiler_cache_guarded_launcher >/dev/null; then
  eval "$(declare -f compiler_cache_guarded_launcher | sed "s|/opt/scripts/core|$fixture/installed|g")"
fi
t_source_functions "$core/common.sh" ensure_sccache_env compiler_cache_launcher
t_source_functions "$core/compiler-cache.sh" _resolve_compiler_cache_launcher sccache_export_server_address
eval "$(declare -f compiler_cache_launcher | sed "s|/opt/scripts/core|$fixture/installed|g")"
_COMMON_SH_DIR="$fixture/01-core"; _CC_SH_DIR="$_COMMON_SH_DIR"
sccache_configure_server_address() { printf 'address\n' >> "$fixture/trace"; }
sccache_start_server() { printf 'hook\n' >> "$fixture/trace"; return "$hook_status"; }
sccache() {
  printf '%s\n' "$*" >> "$fixture/trace"
  case "$1" in --version) printf 'sccache 0.14.0\n' ;; --start-server) return 7 ;; --show-stats) printf "stats stdout\n"; printf "stats stderr\n" >&2; return "$health_status" ;; *) return 99 ;; esac
}
ccache() { return 0; }
info() { :; }
warn() { printf 'WARN %s\n' "$*" >&2; }
SCCACHE_DIR="$fixture/cache" USE_SCCACHE=1
case "$caller" in
  common) compiler_cache_launcher ;;
  standalone) unset -f compiler_cache_launcher; _resolve_compiler_cache_launcher ;;
  probe) source "$fixture/toolchain/probe-sccache.sh" ;;
esac
WORKER
}

_cache_readiness_case() {
  local caller="$1" hook="$2" health="$3" launcher="$4" WORK="$6"
  local rc out expected_rc expected_trace expected
  _cache_readiness_worker "$WORK"
  t_case "${caller} hook=${hook} health=${health} launcher=${launcher}"
  rm -f "$WORK/01-core/sccache-launcher.sh" "$WORK/trace"
  if [ "$launcher" = yes ]; then printf '#!/bin/sh\nexit 0\n' > "$WORK/01-core/sccache-launcher.sh"; chmod +x "$WORK/01-core/sccache-launcher.sh"; fi
  rc=0
  out="$(t_run_fixture_worker "$WORK/worker.sh" "$CORE" "$WORK" "$caller" "$hook" "$health" 2> "$WORK/err")" || rc=$?
  expected_rc=0; expected_trace=$'address\nhook'
  if [ "$hook" = 1 ]; then expected_trace+=$'\n--start-server'; fi
  expected_trace+=$'\n--show-stats'
  if [ "$caller" = probe ]; then
    expected_trace=$'--version\n--start-server\n--show-stats'
  fi
  # A dead server fails every caller: sccache is mandatory and nothing falls back to ccache.
  [ "$health" = 0 ] || expected_rc=1
  t_assert_eq "$expected_rc" "$rc"
  t_assert_eq "$expected_trace" "$(cat "$WORK/trace")"
  case "$caller/$health" in
    common/1) t_assert_contains "$(cat "$WORK/err")" 'WARN sccache server did not answer'
              t_assert_contains "$(cat "$WORK/err")" 'ERROR: sccache is unusable in this stage and no other compiler cache is allowed' ;;
    standalone/1) t_assert_contains "$(cat "$WORK/err")" 'ERROR: sccache is absent or its server does not answer' ;;
    */0) t_assert_eq '' "$(cat "$WORK/err")" ;;
  esac
  if [ "$caller" != probe ]; then
    expected=''
    if [ "$health" = 0 ]; then expected=sccache; [ "$launcher" != yes ] || expected="$WORK/01-core/sccache-launcher.sh"; fi
    t_assert_eq "$expected" "$out" "never ccache"
  else
    t_assert_contains "$out" '[probe-sccache] sccache: sccache 0.14.0'
  fi
  t_record_fixture_receipt "$RECEIPT" "$caller/$hook/$health/$launcher" "$rc" "${out//${WORK}/FIXTURE}" "$(cat "$WORK/err")"
  return 0
}

for caller in common standalone probe; do
  for hook in 0 1; do
    for health in 0 1; do
      for launcher in yes no; do
        _t_probe_file _cache_readiness_case "$caller" "$hook" "$health" "$launcher"
      done
    done
  done
done

RUN_WORK="$(t_mktemp -d)"
OK_STATS='{"stats":{"compile_requests":1,"multi_level":[{"name":"L0 (disk)","hits":0,"misses":1,"writes":1,"write_failures":0},{"name":"L1 (s3)","hits":0,"misses":1,"writes":1,"write_failures":0}]}}'
DEAD_STATS='{"stats":{"compile_requests":1,"multi_level":[{"name":"L0 (disk)","hits":0,"misses":1,"writes":1,"write_failures":0},{"name":"L1 (webdav)","hits":0,"misses":1,"writes":1,"write_failures":0}]}}'

# _probe_run_form <dir> <PROBE_STRICT> <stats-json> [absent|""] [endpoint]: the real probe with a fake sccache and a secret at its path; the endpoint defaults to one nothing listens on; prints its output and rc=<status>.
_probe_run_form() {
  local dir="$1" strict="$2" stats="$3" out rc endpoint="${5:-http://127.0.0.1:1}"
  mkdir -p "${dir}/tmp"
  if [ "${4:-}" != absent ]; then
    printf '%s\n' 'SCCACHE_BUCKET=sccache' "SCCACHE_ENDPOINT=${endpoint}" 'SCCACHE_REGION=garage' \
      'AWS_ACCESS_KEY_ID=GKtest' 'AWS_SECRET_ACCESS_KEY=s3cret' > "${dir}/secret"
  fi
  t_fake_sccache "${dir}" "${stats}"
  # A socket in the case's own dir: a socket at the host's /tmp path makes the start look already running.
  local -a socket=(SCCACHE_SERVER_UDS="${dir}/sccache.sock")
  if [ "${4:-}" = absent ]; then socket=(); fi
  out="$(env -u SCCACHE_SERVER_UDS -u SCCACHE_SERVER_PORT "${socket[@]}" PATH="${dir}/bin:${PATH}" TMPDIR="${dir}/tmp" PROBE_STRICT="${strict}" \
    SCCACHE_S3_PROBE_TRIES=1 SCCACHE_S3_SECRET_FILE="${dir}/secret" SCCACHE_ERROR_LOG="${dir}/probe.log" bash "${PROBE}" gcc 2>&1)"
  rc=$?
  printf '%s\nrc=%s\n' "${out}" "${rc}"
}

t_case 'RUN form: the server starts through the S3-aware path, and an ok verdict passes PROBE_STRICT=1'
t_listen_tcp
run="$(_probe_run_form "${RUN_WORK}/ok" 1 "${OK_STATS}" "" "http://127.0.0.1:${T_PORT}")"
kill "${T_LISTENER}" 2>/dev/null; wait "${T_LISTENER}" 2>/dev/null
t_assert_contains "${run}" "S3 level: ok L1 (s3): 0 hit(s), 1 miss(es), 1 written, 0 failed"
t_assert_contains "${run}" "sccache levels: disk" "the S3-aware start never ran"
t_assert_contains "${run}" "rc=0"
t_assert_contains "$(cat "${RUN_WORK}/ok/calls")" "start uds=${RUN_WORK}/ok/sccache.sock key=GKtest chain=disk,s3"

t_case 'RUN form: a level that serves no compile fails PROBE_STRICT=1, and only reports without it'
run="$(_probe_run_form "${RUN_WORK}/dead" 1 "${DEAD_STATS}")"
t_assert_contains "${run}" "S3 level: fail the server runs without the S3 level (levels: L0 (disk), L1 (webdav))"
t_assert_contains "${run}" "takes no TCP connection within 2 s"
t_assert_contains "${run}" "the S3 level did not serve these compiles and PROBE_STRICT=1"
t_assert_contains "${run}" "rc=1"
t_assert_contains "$(_probe_run_form "${RUN_WORK}/dead-report" 0 "${DEAD_STATS}")" "rc=0"

t_case 'without the secret the probe keeps its direct start, prints no S3 verdict and says the level is not configured'
run="$(_probe_run_form "${RUN_WORK}/none" 1 "${OK_STATS}" absent)"
t_assert_eq "" "$(grep -E 'S3 level: (ok|fail)' <<<"${run}" || true)" "a probe with no secret printed an S3 verdict"
t_assert_contains "${run}" "S3 level: not configured, disk only" "a probe with no secret did not say the S3 level is missing"
t_assert_contains "${run}" "rc=0"
t_assert_eq "" "$(grep -e 'uds=' "${RUN_WORK}/none/calls" || true)" "the direct start set a server socket"
t_assert_contains "$(cat "${RUN_WORK}/none/calls")" "start key=none"

# _probe_log_of <dir> [VAR=value...]: the SCCACHE_ERROR_LOG the probe's server start receives, with a fresh HOME and a fake sccache.
_probe_log_of() {
  local d="$1" rec
  shift
  rec="${d}/started-with.log"
  mkdir -p "${d}/home" "${d}/wrap"
  t_fake_sccache "${d}" "${OK_STATS}"
  cat > "${d}/wrap/sccache" <<WRAP
#!/bin/bash
[ "\$1" = --start-server ] && printf '%s\n' "\${SCCACHE_ERROR_LOG-UNSET}" >> "${rec}"
exec "${d}/bin/sccache" "\$@"
WRAP
  chmod +x "${d}/wrap/sccache"
  env -u SCCACHE_ERROR_LOG -u XDG_STATE_HOME -u SCCACHE_S3_SECRET_FILE -u SCCACHE_SERVER_UDS -u SCCACHE_SERVER_PORT \
    HOME="${d}/home" PATH="${d}/wrap:${PATH}" PROBE_STRICT=0 "$@" bash "${PROBE}" gcc >/dev/null 2>&1
  cat "${rec}" 2>/dev/null || echo "no start"
}

t_case 'the probe starts its server with a log in the user state directory, never the fixed /tmp name'
_d="${RUN_WORK}/log-default"
t_assert_eq "${_d}/home/.local/state/kataglyphis/sccache-probe.log" "$(_probe_log_of "${_d}")"
t_assert_ok test -d "${_d}/home/.local/state/kataglyphis"

t_case 'a state directory that cannot be made leaves the server with no named log, not /tmp'
_d="${RUN_WORK}/log-blocked"
mkdir -p "${_d}" && printf 'a file, not a directory\n' > "${_d}/blocked"
t_assert_eq "UNSET" "$(_probe_log_of "${_d}" XDG_STATE_HOME="${_d}/blocked")"

t_case 'a named error log is still the one the server starts with'
_d="${RUN_WORK}/log-named"
t_assert_eq "${_d}/named.log" "$(_probe_log_of "${_d}" SCCACHE_ERROR_LOG="${_d}/named.log")"

t_case 'the summary says what sccache saw: a compile it did not store is "not seen", never "cached"'
run="$(_probe_run_form "${RUN_WORK}/summary" 0 "${OK_STATS}" absent)"
t_assert_contains "${run}" "result: 0 compiled through sccache, "
t_assert_contains "${run}" "not seen by sccache, 0 failed"
t_assert_eq "" "$(grep -E '[0-9] cached' <<<"${run}" || true)" "the summary still calls a compile that stored nothing cached"

t_summary
