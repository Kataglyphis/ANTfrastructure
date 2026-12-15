#!/usr/bin/env bash
# sccache's shared S3 level in a BuildKit RUN or on a host, sourced by common.sh, compiler-cache.sh and probe-sccache.sh, `drain` its last command: docs/build-cache-tiers.md#the-shared-s3-level

# Only these names reach the server; anything else in the secret is ignored.
_SCCACHE_S3_NAMES="SCCACHE_BUCKET SCCACHE_ENDPOINT SCCACHE_REGION SCCACHE_S3_USE_SSL AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY"

_sccache_s3_log() {
  printf '[CACHE] %s\n' "$*" >&2
}

# <url>: host:port with no scheme or path, so a message can name the level without printing its URL.
sccache_s3_host_port() {
  local rest="${1#*://}" host port
  rest="${rest%%/*}"
  host="${rest%:*}"
  port="${rest##*:}"
  [ "${host}" != "${rest}" ] || port=80
  printf '%s:%s\n' "${host}" "${port}"
}

# <url>: 0 when its host:port takes a TCP connection within 2 s on one of SCCACHE_S3_PROBE_TRIES tries (a WireGuard re-handshake dropped a whole stage's level on 2026-10-28).
sccache_s3_endpoint_reachable() {
  local hp host port try
  hp="$(sccache_s3_host_port "$1")"
  host="${hp%:*}"
  port="${hp##*:}"
  [ -n "${host}" ] && [ -n "${port}" ] || return 1
  for try in $(seq 1 "${SCCACHE_S3_PROBE_TRIES:-3}"); do
    # shellcheck disable=SC2016 # expanded by the inner bash, from its arguments
    timeout 2 bash -c ': >"/dev/tcp/$1/$2"' _ "${host}" "${port}" 2>/dev/null && return 0
    [ "${try}" -ge "${SCCACHE_S3_PROBE_TRIES:-3}" ] || sleep 1
  done
  return 1
}

# The host's key file, which set-sccache-s3-level.sh writes; one owner, so every reader agrees on where it is.
sccache_s3_host_key_file() {
  printf '%s\n' "${KATAGLYPHIS_SCCACHE_S3_FILE:-${XDG_CONFIG_HOME:-${HOME:-/root}/.config}/kataglyphis/sccache-s3.env}"
}

# The secret's file: SCCACHE_S3_SECRET_FILE, else the RUN's mount, else the host file, which a host build reads (it has no mount).
_sccache_s3_secret_file() {
  local host
  host="$(sccache_s3_host_key_file)"
  if [ -n "${SCCACHE_S3_SECRET_FILE:-}" ] || [ -e /run/secrets/sccache_s3 ] || [ ! -e "${host}" ]; then
    printf '%s\n' "${SCCACHE_S3_SECRET_FILE:-/run/secrets/sccache_s3}"
  else
    printf '%s\n' "${host}"
  fi
}

# <assoc-name> [quiet]: the secret from _sccache_s3_secret_file, whitelisted names only; 1 without one, 2 when it is unreadable, 3 when it lacks a name the level needs.
_sccache_s3_secret_read() {
  local -n _s3_kv="$1"
  local file quiet="${2:-}" line name value
  file="$(_sccache_s3_secret_file)"
  [ -e "${file}" ] || return 1
  if [ ! -r "${file}" ]; then
    [ -n "${quiet}" ] || _sccache_s3_log "sccache: ${file} is not readable by uid $(id -u) -- no S3 level in this RUN"
    return 2
  fi
  while IFS= read -r line || [ -n "${line}" ]; do
    case "${line}" in ''|'#'*) continue ;; esac
    name="${line%%=*}"; value="${line#*=}"
    case " ${_SCCACHE_S3_NAMES} " in *" ${name} "*) _s3_kv["${name}"]="${value}" ;; esac
  done < "${file}"
  for name in SCCACHE_BUCKET SCCACHE_ENDPOINT AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY; do
    if [ -z "${_s3_kv[${name}]:-}" ]; then
      [ -n "${quiet}" ] || _sccache_s3_log "sccache: the S3 secret has no ${name} -- no S3 level in this RUN"
      return 3
    fi
  done
  return 0
}

# 0 when the RUN's secret configures the S3 level, judged without the TCP probe.
_sccache_s3_secret_complete() {
  # shellcheck disable=SC2034 # filled through _sccache_s3_secret_read's nameref
  local -A _s3_seen=()
  _sccache_s3_secret_read _s3_seen quiet
}

# <array-name> [<why-name>]: fills the array with NAME=value pairs for the server, or leaves it empty and says why; <why-name> gets "degraded <reason>" for a dead endpoint or an unreadable secret; the drain fails that RUN.
sccache_s3_env() {
  local -n _s3_out="$1"
  local _s3_why_sink="" name rc=0
  local -n _s3_why="${2:-_s3_why_sink}"
  _s3_out=()
  _s3_why=""
  local -A _s3_secret=()
  _sccache_s3_secret_read _s3_secret || rc=$?
  if [ "${rc}" -eq 2 ]; then
    _s3_why="degraded the secret is not readable by uid $(id -u)"
  fi
  [ "${rc}" -eq 0 ] || return 0
  if ! sccache_s3_endpoint_reachable "${_s3_secret[SCCACHE_ENDPOINT]}"; then
    _sccache_s3_log "sccache: the S3 level (${_s3_secret[SCCACHE_ENDPOINT]}) takes no TCP connection within 2 s on ${SCCACHE_S3_PROBE_TRIES:-3} tries -- this RUN fails at its drain, since its S3 level is configured"
    _s3_why="degraded ${_s3_secret[SCCACHE_ENDPOINT]} takes no TCP connection from this RUN"
    return 0
  fi
  for name in "${!_s3_secret[@]}"; do _s3_out+=("${name}=${_s3_secret[${name}]}"); done
  _s3_out+=("SCCACHE_MULTILEVEL_CHAIN=disk,s3")
}

# The server starts in another process than the drain, so its S3 outcome travels in a file: "s3" or "degraded <reason>".
_sccache_s3_state_file() {
  printf '%s/sccache-s3-%s.state\n' "${TMPDIR:-/tmp}" "$(id -u)"
}

_sccache_s3_set_state() {
  printf '%s\n' "$*" > "$(_sccache_s3_state_file)" 2>/dev/null || true
}

# 0 when this sccache can chain levels: the chain was checked against 0.18's multilevel.rs only.
_sccache_s3_version_ok() {
  local v
  v="$(sccache --version 2>/dev/null | awk '{print $2}')"
  [ -n "${v}" ] || return 1
  [ "$(printf '%s\n' 0.18.0 "${v}" | sort -V | head -n 1)" = 0.18.0 ] && return 0
  return 1
}

# 0 when a server accepts on the socket: a plain connect, since `sccache --show-stats` exits 0 behind a stale socket and skipped the S3 start.
_sccache_server_listening() {
  [ -S "$1" ] || return 1
  # Without python3 a live server cannot be told from a stale socket, so the server is left alone.
  command -v python3 >/dev/null 2>&1 || return 0
  python3 -c 'import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(2)
try:
    s.connect(sys.argv[1])
except OSError:
    sys.exit(1)' "$1" 2>/dev/null
}

# opendal logs a failed S3 write at warn, which an empty or unset SCCACHE_LOG hides; the drain re-puts each write from those lines.
_sccache_s3_log_filter() {
  case ",${SCCACHE_LOG:-}," in
    *,opendal*) printf '%s\n' "${SCCACHE_LOG}" ;;
    *) printf '%s\n' "${SCCACHE_LOG:-error},opendal::services=warn" ;;
  esac
}

# Starts the server, with the S3 level when the RUN has its secret; the key stays out of the build's own environment.
sccache_start_server() {
  local -a s3=()
  local why="" out
  # Without a socket a running server cannot be told apart, and a second start must not replace it.
  if [ -z "${SCCACHE_SERVER_UDS:-}" ] || ! _sccache_s3_version_ok; then
    if _sccache_s3_secret_complete; then
      why="this server cannot chain levels (no SCCACHE_SERVER_UDS, or sccache older than 0.18)"
      _sccache_s3_log "sccache: ${why} -- the configured S3 level is left out"
      _sccache_s3_set_state "degraded ${why}"
    fi
    sccache --start-server >/dev/null 2>&1 || true
    return 0
  fi
  if _sccache_server_listening "${SCCACHE_SERVER_UDS}"; then
    return 0
  fi
  sccache_s3_env s3 why
  if [ "${#s3[@]}" -gt 0 ]; then
    # The client can exit 0 after giving up on a server that is still checking its levels.
    if out="$(env "${s3[@]}" SCCACHE_LOG="$(_sccache_s3_log_filter)" sccache --start-server 2>&1)" && ! grep -qE 'Timed out waiting for server startup|Server startup failed' <<<"${out}"; then
      _sccache_s3_log "sccache levels: disk ${SCCACHE_DIR:-} -> s3 $(printf '%s\n' "${s3[@]}" | sed -n 's/^SCCACHE_ENDPOINT=//p')"
      _sccache_s3_set_state s3
      return 0
    fi
    out="$(grep -m1 -E 'error|Timed out' <<<"${out}" || echo 'no reason given')"
    # One level that fails its startup check stops the whole server, so a refused key would leave every compile uncached.
    _sccache_s3_log "sccache: the server did not start with the S3 level (${out}) -- starting it on disk alone"
    why="degraded the server did not start with it (${out})"
    sccache --stop-server >/dev/null 2>&1 || true
  fi
  if [ -n "${why}" ]; then _sccache_s3_set_state "${why}"; else rm -f "$(_sccache_s3_state_file)"; fi
  sccache --start-server >/dev/null 2>&1 || true
}

# sccache reports a count as an int or as per-language counts, so every reader sums it the same way.
_sccache_py_count='def n(obj, key):
    v = obj.get(key) or 0
    return sum((v.get("counts") or {}).values()) if isinstance(v, dict) else int(v)
'

# <python>: runs it on the server's JSON stats, with `s` bound to their "stats" object.
_sccache_stats_json() {
  sccache --show-stats --stats-format json 2>/dev/null \
    | python3 -c $'import json, sys\ns = json.load(sys.stdin).get("stats") or {}\n'"$1" 2>/dev/null
}

# Echoes the uploads still pending (the most any slower level lags level 0), the failed ones, and a tally; nothing without a chain.
_sccache_s3_pending() {
  _sccache_stats_json '
levels = s.get("multi_level") or []
if len(levels) >= 2:
    l0 = levels[0]["writes"]
    print(max(l0 - l["writes"] - l["write_failures"] for l in levels[1:]),
          sum(l["write_failures"] for l in levels[1:]),
          "; ".join("%s: %d written, %d failed" % (l["name"], l["writes"], l["write_failures"]) for l in levels[1:]),
          "of", l0)
'
}

# One line of the server's compile totals, so every sccache RUN's log measures whether its compiles reached the cache.
_sccache_stats_line() {
  _sccache_stats_json "${_sccache_py_count}"'
print("sccache-stats| %d requests, %d hits, %d misses, %d errors, %d not cacheable"
      % (n(s, "compile_requests"), n(s, "cache_hits"), n(s, "cache_misses"), n(s, "cache_errors"),
         n(s, "requests_not_cacheable") + n(s, "non_cacheable_compilations")))
' >&2 || true
}

# The launcher hands a uid that cannot write the named log a per-user one, so read where that server wrote. docs/build-cache-tiers.md#disabled-caching-and-the-error-log
_sccache_error_log() {
  local log="${SCCACHE_ERROR_LOG:-}" user
  user="${TMPDIR:-/tmp}/sccache-$(id -u).log"
  if [ -z "${log}" ] || { ! { [ -f "${log}" ] && [ -w "${log}" ]; } && [ -f "${user}" ]; }; then
    log="${user}"
  fi
  printf '%s\n' "${log}"
}

# <log>: opendal's line for each failed S3 write; a read that missed logs "read failed" and is no failed write.
_sccache_s3_failed_write_lines() {
  grep -E 'service=s3 name=[^ ]* path=[A-Za-z0-9_./-]+[^:]*: write (close |abort )?failed' "$1" 2>/dev/null || true
}

# <log>: its failed-write lines, else any level or S3 line, since a server older than 0.21 words them otherwise.
_sccache_s3_reason_lines() {
  if _sccache_s3_failed_write_lines "$1" | grep -q .; then
    _sccache_s3_failed_write_lines "$1" | cut -c1-300
  else
    grep -iE -e 's3|level|upload|write' "$1" 2>/dev/null || true
  fi
}

# The server log's last level or S3 lines, since the drain's tally only counts failed writes.
_sccache_s3_failure_reason() {
  local log reason
  log="$(_sccache_error_log)"
  reason="$(_sccache_s3_reason_lines "${log}" | tail -n 5)"
  printf 'sccache-drain| failed writes; %s says:\n%s\n' "${log}" "${reason:-nothing about levels or S3}" >&2
}

# <PUT|GET> <s3 path> <file> <NAME=value>...: one SigV4 request with the standard library (the images carry no S3 client); 0 on 2xx, 2 on 404.
_sccache_s3_request() {
  env "${@:4}" python3 - "$1" "$2" "$3" <<'PY'
import datetime
import hashlib
import hmac
import os
import sys
import urllib.error
import urllib.request

env = os.environ
method, path, name = sys.argv[1], sys.argv[2], sys.argv[3]
endpoint = env["SCCACHE_ENDPOINT"].rstrip("/")
if "://" not in endpoint:
    endpoint = ("https://" if env.get("SCCACHE_S3_USE_SSL", "true").lower() == "true" else "http://") + endpoint
host = endpoint.split("://", 1)[1]
region, bucket = env.get("SCCACHE_REGION") or "us-east-1", env["SCCACHE_BUCKET"]
body = b""
if method == "PUT":
    with open(name, "rb") as f:
        body = f.read()
now = datetime.datetime.now(datetime.UTC)
amz, day = now.strftime("%Y%m%dT%H%M%SZ"), now.strftime("%Y%m%d")
digest = hashlib.sha256(body).hexdigest()
canonical = "\n".join([method, f"/{bucket}/{path}", "", f"host:{host}", f"x-amz-content-sha256:{digest}", f"x-amz-date:{amz}", "", "host;x-amz-content-sha256;x-amz-date", digest])
scope = f"{day}/{region}/s3/aws4_request"
to_sign = "\n".join(["AWS4-HMAC-SHA256", amz, scope, hashlib.sha256(canonical.encode()).hexdigest()])
key = ("AWS4" + env["AWS_SECRET_ACCESS_KEY"]).encode()
for part in (day, region, "s3", "aws4_request"):
    key = hmac.new(key, part.encode(), hashlib.sha256).digest()
signature = hmac.new(key, to_sign.encode(), hashlib.sha256).hexdigest()
auth = f"AWS4-HMAC-SHA256 Credential={env['AWS_ACCESS_KEY_ID']}/{scope}, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature={signature}"
req = urllib.request.Request(f"{endpoint}/{bucket}/{path}", data=body if method == "PUT" else None, method=method,
                             headers={"x-amz-content-sha256": digest, "x-amz-date": amz, "Authorization": auth})
try:
    with urllib.request.urlopen(req, timeout=600) as r:
        if method == "GET":
            with open(name, "wb") as out:
                while chunk := r.read(1 << 20):
                    out.write(chunk)
        sys.exit(0 if 200 <= r.status < 300 else 1)
except urllib.error.HTTPError as e:
    print(f"{path}: HTTP {e.code}", file=sys.stderr)
    sys.exit(2 if e.code == 404 else 1)
except Exception as e:  # noqa: BLE001 -- the caller prints the path; one line of cause is enough
    print(f"{path}: {e}", file=sys.stderr)
    sys.exit(1)
PY
}

# <s3 path> <file> <NAME=value>...: the PUT half, kept for its callers.
_sccache_s3_put() {
  _sccache_s3_request PUT "$@"
}

# <GET|PUT> <s3 path> <file>: one object of the shared level, with the RUN's secret; 1 without a level, 2 when a GET finds nothing.
_sccache_s3_transfer() {
  local -a env=()
  sccache_s3_env env
  [ "${#env[@]}" -gt 0 ] || return 1
  _sccache_s3_request "$1" "$2" "$3" "${env[@]}"
}

# <s3 path> <file>: GET into <file>.
sccache_s3_fetch() {
  _sccache_s3_transfer GET "$@"
}

# <s3 path> <file>: PUT <file>.
sccache_s3_store() {
  _sccache_s3_transfer PUT "$@"
}

# <failed>: a failed S3 write leaves the object on the disk level only (sccache does not retry); re-put each one the server log names, 1 when any stays on disk only or the log names fewer than failed.
_sccache_s3_reupload_failed() {
  local failed="${1:-0}" log disk="${SCCACHE_DIR:-/var/cache/sccache}" path key file n=0 ok=0
  log="$(_sccache_error_log)"
  local -a env=()
  sccache_s3_env env
  [ "${#env[@]}" -gt 0 ] || { _sccache_s3_log "sccache: no S3 level in this RUN, so nothing to re-upload"; return 1; }
  while IFS= read -r path; do
    [ -n "${path}" ] || continue
    n=$((n + 1))
    key="${path##*/}"
    # S3 keys an object <prefix>k0/k1/k2/key (opendal); sccache 0.18's disk level files compile objects at k0/k1/key and keeps the preprocessor cache at its full path.
    pre="${path%/*}"; pre="${pre%"${key:0:1}/${key:1:1}/${key:2:1}"}"
    file="${disk}/${path}"
    [ -f "${file}" ] || file="${disk}/${pre}${key:0:1}/${key:1:1}/${key}"
    if [ ! -f "${file}" ]; then
      printf 'sccache-drain| re-upload: %s is not on the disk level (%s)\n' "${key:0:12}" "${file}" >&2
      continue
    fi
    if _sccache_s3_put "${path}" "${file}" "${env[@]}"; then ok=$((ok + 1)); fi
  done < <(_sccache_s3_failed_write_lines "${log}" | grep -oE ' path=[A-Za-z0-9_./-]+' | sed 's/^ path=//' | sort -u)
  printf 'sccache-drain| re-uploaded %d of %d failed write(s) from the disk level\n' "${ok}" "${n}" >&2
  # A write the log does not name stays on disk only, so naming fewer than the stats count fails too.
  if [ "${n}" -lt "${failed}" ]; then
    printf 'sccache-drain| the server log names %d of %d failed write(s)\n' "${n}" "${failed}" >&2
    return 1
  fi
  if [ "${n}" -gt 0 ] && [ "${ok}" -eq "${n}" ]; then return 0; fi
  return 1
}

# [timeout-s]: the RUN's end kills the server and drops its background uploads, so wait for them first; 1 when the S3 check fails.
sccache_s3_drain() {
  local limit="${1:-${SCCACHE_S3_DRAIN_TIMEOUT:-600}}" start now report=-30 pending failed tally state server=0 left=0
  : "${SCCACHE_SERVER_UDS:=/tmp/sccache-$(id -u).sock}"
  export SCCACHE_SERVER_UDS
  state="$(cat "$(_sccache_s3_state_file)" 2>/dev/null || true)"
  # The RUN's /tmp lands in its layer, so the next RUN must not read this one's outcome.
  rm -f "$(_sccache_s3_state_file)"
  # Asking a server that is not there would start one.
  if [ -S "${SCCACHE_SERVER_UDS}" ] && command -v sccache >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    server=1
    _sccache_stats_line
    start="$(date +%s)"
    while :; do
      pending=""
      read -r pending failed tally < <(_sccache_s3_pending) || true
      [ -n "${pending:-}" ] || break
      now=$(( $(date +%s) - start ))
      if [ "${pending}" -le 0 ]; then
        printf 'sccache-drain| every upload done after %d s (%s)\n' "${now}" "${tally}" >&2
        if [ "${failed:-0}" -ne 0 ]; then
          _sccache_s3_failure_reason
          _sccache_s3_reupload_failed "${failed}" || left="${failed}"
        fi
        break
      fi
      if [ "${now}" -ge "${limit}" ]; then
        _sccache_s3_log "sccache: ${pending} upload(s) still pending after ${limit} s (${tally}); the RUN's end drops them, and a later build uploads them again"
        break
      fi
      if [ $(( now - report )) -ge 30 ]; then
        printf 'sccache-drain| %d upload(s) pending after %d s (%s)\n' "${pending}" "${now}" "${tally}" >&2
        report="${now}"
      fi
      sleep 2
    done
  fi
  sccache_s3_check "${state}" "${server}" "${left}"
}

# Reads the server's raw JSON stats: "idle" without compiles, "ok <tally>", or "fail <reason>"; the same verdict as Windows' Get-SccacheS3Verdict.
_sccache_s3_verdict() {
  local json
  json="$(sccache --show-stats --stats-format json 2>/dev/null)" || json=""
  python3 -c 'import json
import sys
'"${_sccache_py_count}"'
try:
    s = json.loads(sys.stdin.read())["stats"]
    requests = n(s, "compile_requests")
    levels = s.get("multi_level")
except (ValueError, KeyError, TypeError, AttributeError):
    print("fail the server stats do not parse")
    sys.exit(0)
if not requests:
    print("idle")
    sys.exit(0)
if not isinstance(levels, list) or len(levels) < 2:
    print("fail the server reports no per-level stats (no multi-level chain)")
    sys.exit(0)
s3 = [lv for lv in levels[1:] if "(s3)" in str(lv.get("name"))]
if not s3:
    print("fail the server runs without the S3 level (levels: %s)" % ", ".join(str(lv.get("name")) for lv in levels))
    sys.exit(0)
l0, l1 = levels[0], s3[0]
if n(l0, "misses") and not (n(l1, "hits") + n(l1, "misses") + n(l1, "writes") + n(l1, "write_failures")):
    print("fail %s shows no reads and no writes after %d level-0 miss(es)" % (l1.get("name"), n(l0, "misses")))
    sys.exit(0)
print("ok %s: %d hit(s), %d miss(es), %d written, %d failed" % (l1.get("name"), n(l1, "hits"), n(l1, "misses"), n(l1, "writes"), n(l1, "write_failures")))
' <<<"${json}" 2>/dev/null || printf 'fail the server stats do not parse\n'
}

# <state> <server: 0|1> <failed writes left>: a configured S3 level a compiling RUN did not use fails it. docs/build-cache-tiers.md#the-s3-level-check
sccache_s3_check() {
  local state="$1" server="$2" left="$3" verdict="" problem=""
  case "${state}" in
    s3|degraded\ *) ;;
    *)
      if ! _sccache_s3_secret_complete; then
        [ "${server}" = 0 ] || printf 'sccache-s3-check| no S3 level configured for this RUN; disk only\n' >&2
        return 0
      fi ;;
  esac
  if [ "${server}" = 1 ]; then
    verdict="$(_sccache_s3_verdict)"
  elif [ "${state#degraded }" != "${state}" ]; then
    verdict="fail the server cannot be asked"
  else
    return 0
  fi
  case "${verdict}" in
    idle) printf 'sccache-s3-check| no compiles in this RUN; nothing to check\n' >&2; return 0 ;;
    fail\ *)
      problem="${verdict#fail }"
      [ "${state#degraded }" = "${state}" ] || problem="the server runs without the S3 level: ${state#degraded } (${problem})" ;;
    *)
      if [ "${left:-0}" -eq 0 ]; then
        printf 'sccache-s3-check| ok: %s\n' "${verdict#ok }" >&2
        return 0
      fi
      problem="${left} write(s) to the S3 level failed and the re-upload did not recover them all" ;;
  esac
  printf 'sccache-s3-check| FAIL: %s (KATAGLYPHIS_SCCACHE_S3=off on the host leaves the S3 level out)\n' "${problem}" >&2
  return 1
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  case "${1:-}" in
    drain) sccache_s3_drain "${2:-}"; exit $? ;;
    *) printf 'usage: %s drain [timeout-s]\n' "${0##*/}" >&2; exit 2 ;;
  esac
fi
