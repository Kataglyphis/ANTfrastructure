#!/usr/bin/env bash
# sccache-s3-level.sh: the secret becomes the server's S3 level, never the build's env; a dead level falls back; the drain waits. Not a live bucket, BuildKit's secret mount, real connect timing or the probe's RUN form.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

LIB="${TESTS_DIR}/../01-core/sccache-s3-level.sh"
LINUX_DIR="${TESTS_DIR}/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
mkdir -p "${WORK}/tmp"
# A developer's own host key file must not reach a case that expects none.
export KATAGLYPHIS_SCCACHE_S3_FILE="${WORK}/host-none.env"
STATE="${WORK}/tmp/sccache-s3-$(id -u).state"

# _fake_sccache <start: ok|fail-with-s3> <json>: records each start with whether it carried a key.
_fake_sccache() {
  t_fake_sccache "${WORK}" "$2" "$1"
}

_secret() {
  printf '%s\n' "$@" > "${WORK}/secret"
}

FULL=(SCCACHE_BUCKET=sccache SCCACHE_ENDPOINT=http://127.0.0.1:1 SCCACHE_REGION=garage
  AWS_ACCESS_KEY_ID=GKtest AWS_SECRET_ACCESS_KEY=s3cret)

# _env_of <reachable: 0|1>: the NAME=value list sccache_s3_env builds, one per line, sorted.
_env_of() {
  bash -c 'source "$1"; _rc="$2"; sccache_s3_endpoint_reachable() { return "${_rc}"; }; a=(); sccache_s3_env a; printf "%s\n" "${a[@]}" | sort' _ "${LIB}" "$1" 2>&1
}

t_case "a complete secret becomes the S3 level, chained behind disk, and only whitelisted names pass"
_secret "${FULL[@]}" 'PATH=/evil' '# a comment' '' 'LD_PRELOAD=/x.so'
out="$(SCCACHE_S3_SECRET_FILE="${WORK}/secret" _env_of 0)"
t_assert_contains "${out}" "SCCACHE_MULTILEVEL_CHAIN=disk,s3"
t_assert_contains "${out}" "AWS_SECRET_ACCESS_KEY=s3cret"
t_assert_eq "" "$(printf '%s\n' "${out}" | grep -E '^(PATH|LD_PRELOAD)=' || true)" "a name off the whitelist reached the server"

t_case "no secret or a partial one means no S3 level; a dead endpoint names its reason"
t_assert_eq "" "$(SCCACHE_S3_SECRET_FILE="${WORK}/absent" _env_of 0)" "a RUN without the secret must stay silent"
_secret SCCACHE_BUCKET=sccache SCCACHE_ENDPOINT=http://127.0.0.1:1
t_assert_contains "$(SCCACHE_S3_SECRET_FILE="${WORK}/secret" _env_of 0)" "has no AWS_ACCESS_KEY_ID -- no S3 level"
_secret "${FULL[@]}"
out="$(SCCACHE_S3_SECRET_FILE="${WORK}/secret" _env_of 1)"
t_assert_contains "${out}" "takes no TCP connection within 2 s"
t_assert_eq "" "$(printf '%s\n' "${out}" | grep '=' || true)" "an unreachable level still produced variables"

t_case "with no mount, a host reads its own key file; an explicit SCCACHE_S3_SECRET_FILE still wins"
HOSTF="${WORK}/host/sccache-s3.env"
mkdir -p "$(dirname "${HOSTF}")"
_secret "${FULL[@]}"
cp "${WORK}/secret" "${HOSTF}"
if [ -e /run/secrets/sccache_s3 ]; then
  printf '  SKIP [%s] /run/secrets/sccache_s3 exists here, so no host file is read\n' "$(basename "$0")"
else
  t_assert_contains "$(SCCACHE_S3_SECRET_FILE='' KATAGLYPHIS_SCCACHE_S3_FILE="${HOSTF}" _env_of 0)" "AWS_SECRET_ACCESS_KEY=s3cret" "a host's key file did not reach its server"
  t_assert_eq "" "$(SCCACHE_S3_SECRET_FILE="${WORK}/absent" KATAGLYPHIS_SCCACHE_S3_FILE="${HOSTF}" _env_of 0)" "the host file overrode an explicit SCCACHE_S3_SECRET_FILE"
  t_assert_eq "" "$(SCCACHE_S3_SECRET_FILE='' KATAGLYPHIS_SCCACHE_S3_FILE="${WORK}/none.env" _env_of 0)" "a host without a key file produced S3 variables"
fi

t_case "the TCP probe retries before a stage loses its S3 level"
t_assert_contains "$(t_fn_src "${LIB}" sccache_s3_endpoint_reachable)" 'for try in $(seq 1 "${SCCACHE_S3_PROBE_TRIES:-3}")' \
  "one 2 s connect lost a stage's level during a WireGuard re-handshake (2026-10-28)"

t_case "the TCP probe tells a listening port from a closed one"
t_listen_tcp
port="${T_PORT}"
t_assert_ok bash -c 'source "$1"; sccache_s3_endpoint_reachable "http://127.0.0.1:$2/"' _ "${LIB}" "${port}"
kill "${T_LISTENER}" 2>/dev/null; wait "${T_LISTENER}" 2>/dev/null
t_assert_fails bash -c 'source "$1"; sccache_s3_endpoint_reachable "http://127.0.0.1:$2"' _ "${LIB}" "${port}"

# _drain_out <socket>: the real drain on this case's state, with its output and rc=<status>.
_drain_out() {
  PATH="${WORK}/bin:${PATH}" TMPDIR="${WORK}/tmp" SCCACHE_S3_SECRET_FILE="${WORK}/secret" SCCACHE_SERVER_UDS="$1" bash "${LIB}" drain 2>&1; echo "rc=$?"
}

# _start_at <socket> <fake mode> [rc]: sccache_start_server on that socket, the endpoint reachable (rc 0, the default) or not; prints the log, then the build shell's key.
_start_at() {
  _fake_sccache "$2" '{}'
  _secret "${FULL[@]}"
  PATH="${WORK}/bin:${PATH}" TMPDIR="${WORK}/tmp" SCCACHE_S3_SECRET_FILE="${WORK}/secret" SCCACHE_SERVER_UDS="$1" env -u SCCACHE_MULTILEVEL_CHAIN bash -c \
    'source "$1"; _rc="$2"; sccache_s3_endpoint_reachable() { return "${_rc}"; }; sccache_start_server; echo "shell key=${AWS_ACCESS_KEY_ID:-none}"' _ "${LIB}" "${3:-0}" 2>&1
}

# _start <fake mode> [rc]: _start_at on a socket that does not exist yet, so the server starts fresh.
_start() {
  _start_at "${WORK}/no.sock" "$1" "${2:-0}"
}

t_case "the server gets the key; the build shell never does"
out="$(_start ok)"
t_assert_contains "${out}" "sccache levels: disk"
t_assert_contains "${out}" "shell key=none"
t_assert_eq "start uds=${WORK}/no.sock key=GKtest chain=disk,s3" "$(cat "${WORK}/calls")"

t_case "the S3 server logs opendal's warnings, where sccache 0.21 reports a failed write, and keeps a filter it was given"
_fake_sccache ok '{}'
sed -i '4i [ "$1" != --start-server ] || echo "log=${SCCACHE_LOG-unset}" >> "${DIR}/.log"' "${WORK}/bin/sccache"
_logvar() {
  rm -f "${WORK}/.log"
  PATH="${WORK}/bin:${PATH}" TMPDIR="${WORK}/tmp" SCCACHE_S3_SECRET_FILE="${WORK}/secret" SCCACHE_SERVER_UDS="${WORK}/no.sock" bash -c \
    'source "$1"; sccache_s3_endpoint_reachable() { return 0; }; sccache_start_server' _ "${LIB}" >/dev/null 2>&1
  tail -n 1 "${WORK}/.log" 2>/dev/null || echo "log=none"
}
_secret "${FULL[@]}"
t_assert_eq "log=error,opendal::services=warn" "$(unset SCCACHE_LOG; _logvar)" "unset: errors as before, plus opendal's warnings"
t_assert_eq "log=error,opendal::services=warn" "$(SCCACHE_LOG='' _logvar)" "empty: the same, not error-only"
t_assert_eq "log=sccache=debug,opendal::services=warn" "$(SCCACHE_LOG=sccache=debug _logvar)" "a debug filter gains opendal's warnings"
t_assert_eq "log=opendal=trace" "$(SCCACHE_LOG=opendal=trace _logvar)" "a filter that names opendal stays as given"
t_assert_eq "s3" "$(cat "${STATE}" 2>/dev/null)" "the drain learns the server took the S3 level"

t_case "a server that will not start with the S3 level is restarted on disk alone"
out="$(_start fail-with-s3)"
t_assert_contains "${out}" "did not start with the S3 level (sccache: error: Server startup failed: AccessDenied) -- starting it on disk alone"
t_assert_eq "start uds=${WORK}/no.sock key=GKtest chain=disk,s3|stop|start uds=${WORK}/no.sock key=none chain=none" "$(paste -sd'|' "${WORK}/calls")"
t_assert_eq "degraded the server did not start with it (sccache: error: Server startup failed: AccessDenied)" "$(cat "${STATE}" 2>/dev/null)" \
  "the drain learns why the server runs without its configured S3 level"

t_case "an endpoint this RUN cannot reach degrades the level, and the drain fails the RUN with its reason"
_start ok 1 >/dev/null
t_assert_eq "degraded http://127.0.0.1:1 takes no TCP connection from this RUN" "$(cat "${STATE}" 2>/dev/null)"
out="$(_drain_out "${WORK}/no.sock")"
t_assert_contains "${out}" "FAIL: the server runs without the S3 level: http://127.0.0.1:1 takes no TCP connection from this RUN"
t_assert_contains "${out}" "rc=1" "a RUN whose configured S3 level it cannot reach passed its drain"

t_case "without a socket (sccache < 0.14's TCP mode) the S3 level is never tried, and the drain learns it was left out"
_fake_sccache ok '{}'
rm -f "${STATE}"
PATH="${WORK}/bin:${PATH}" TMPDIR="${WORK}/tmp" SCCACHE_S3_SECRET_FILE="${WORK}/secret" env -u SCCACHE_MULTILEVEL_CHAIN bash -c 'unset SCCACHE_SERVER_UDS; source "$1"; sccache_start_server' _ "${LIB}" 2>/dev/null
t_assert_eq "start key=none chain=none" "$(cat "${WORK}/calls")"
t_assert_contains "$(cat "${STATE}" 2>/dev/null)" "degraded this server cannot chain levels"
rm -f "${STATE}"

# _drain <json> [timeout]: the drain's stderr against a fake server whose socket exists.
_drain() {
  _fake_sccache ok "$1"
  # Python startup crossing a wall-clock second must not change the drain fixture's verdict.
  printf '#!/usr/bin/env bash\nprintf "0\\n"\n' > "${WORK}/bin/date"
  chmod +x "${WORK}/bin/date"
  python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "${WORK}/s.sock" 2>/dev/null || true
  PATH="${WORK}/bin:${PATH}" TMPDIR="${WORK}/tmp" SCCACHE_SERVER_UDS="${WORK}/s.sock" bash "${LIB}" drain "${2:-}" 2>&1
}
level() { printf '{"name":"%s","writes":%d,"write_failures":%d}' "$1" "$2" "$3"; }

t_case "the drain reports a finished chain, waits out its limit on a stuck one, and skips a single level"
t_assert_contains "$(_drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 20 0),$(level 'L1 (s3)' 18 2)]}}")" \
  "every upload done after 0 s (L1 (s3): 18 written, 2 failed of 20)"
t_assert_contains "$(_drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 20 0),$(level 'L1 (s3)' 5 0)]}}" 0)" \
  "15 upload(s) still pending after 0 s"
t_assert_eq "sccache-stats| 0 requests, 0 hits, 0 misses, 0 errors, 0 not cacheable
sccache-s3-check| no S3 level configured for this RUN; disk only" "$(SCCACHE_S3_SECRET_FILE="${WORK}/absent" _drain '{"stats":{"multi_level":null}}')" \
  "a server without a chain has nothing to drain, but still reports its totals and that no S3 level was configured"

# _check <json> [state]: the drain against a RUN whose secret configures the S3 level; its stderr, then rc=<status>.
_check() {
  _secret "${FULL[@]}"
  if [ -n "${2:-}" ]; then printf '%s\n' "$2" > "${STATE}"; else rm -f "${STATE}"; fi
  SCCACHE_S3_SECRET_FILE="${WORK}/secret" _drain "$1"
  echo "rc=$?"
}
lv() { printf '{"name":"%s","hits":%d,"misses":%d,"writes":%d,"write_failures":%d}' "$@"; }
HEALTHY="{\"stats\":{\"compile_requests\":9,\"multi_level\":[$(lv 'L0 (disk)' 5 4 4 0),$(lv 'L1 (s3)' 1 3 4 0)]}}"

t_case "S3 check: a configured level the compiles used passes and names its tally"
out="$(_check "${HEALTHY}" s3)"
t_assert_contains "${out}" "sccache-s3-check| ok: L1 (s3): 1 hit(s), 3 miss(es), 4 written, 0 failed"
t_assert_contains "${out}" "rc=0"
t_assert_eq "" "$(ls "${STATE}" 2>/dev/null)" "the drain removes the state, which would otherwise land in the layer"

t_case "S3 check: a configured level fails a compiling RUN whose server reports no per-level stats"
out="$(_check '{"stats":{"compile_requests":9,"multi_level":null}}')"
t_assert_contains "${out}" "sccache-s3-check| FAIL: the server reports no per-level stats (no multi-level chain)"
t_assert_contains "${out}" "rc=1"

t_case "S3 check: unparseable stats fail a configured RUN"
out="$(_check 'sccache: not json at all')"
t_assert_contains "${out}" "sccache-s3-check| FAIL: the server stats do not parse"
t_assert_contains "${out}" "rc=1"

t_case "S3 check: a level 1 without reads and writes after level-0 misses fails"
out="$(_check "{\"stats\":{\"compile_requests\":9,\"multi_level\":[$(lv 'L0 (disk)' 0 3 0 0),$(lv 'L1 (s3)' 0 0 0 0)]}}" s3)"
t_assert_contains "${out}" "sccache-s3-check| FAIL: L1 (s3) shows no reads and no writes after 3 level-0 miss(es)"
t_assert_contains "${out}" "rc=1"
out="$(_check "{\"stats\":{\"compile_requests\":9,\"multi_level\":[$(lv 'L0 (disk)' 9 0 0 0),$(lv 'L1 (s3)' 0 0 0 0)]}}" s3)"
t_assert_contains "${out}" "rc=0" "a warm level 0 never asks level 1, so its silence is no fault"

t_case "S3 check: a chain without an S3 level, and a server the start left without it, fail"
out="$(_check "{\"stats\":{\"compile_requests\":9,\"multi_level\":[$(lv 'L0 (disk)' 0 3 3 0),$(lv 'L1 (webdav)' 0 3 3 0)]}}")"
t_assert_contains "${out}" "sccache-s3-check| FAIL: the server runs without the S3 level (levels: L0 (disk), L1 (webdav))"
out="$(_check '{"stats":{"compile_requests":9,"multi_level":null}}' 'degraded the server did not start with it (AccessDenied)')"
t_assert_contains "${out}" "FAIL: the server runs without the S3 level: the server did not start with it (AccessDenied)"
t_assert_contains "${out}" "rc=1"
rm -f "${WORK}/s.sock"
printf '%s\n' 'degraded this server cannot chain levels' > "${STATE}"
out="$(_drain_out "${WORK}/s.sock")"
t_assert_contains "${out}" "FAIL: the server runs without the S3 level: this server cannot chain levels (the server cannot be asked)"
t_assert_contains "${out}" "rc=1" "a server off the socket still fails the RUN the start left without its level"

t_case "S3 check: no compiles or no secret pass with a note; a degraded level fails"
out="$(_check '{"stats":{"compile_requests":0,"multi_level":null}}')"
t_assert_contains "${out}" "sccache-s3-check| no compiles in this RUN; nothing to check"
t_assert_contains "${out}" "rc=0"
out="$(_check '{"stats":{"compile_requests":9,"multi_level":null}}' 'degraded http://x:1 takes no TCP connection from this RUN')"
t_assert_contains "${out}" "FAIL: the server runs without the S3 level: http://x:1 takes no TCP connection from this RUN"
t_assert_contains "${out}" "rc=1"
out="$(SCCACHE_S3_SECRET_FILE="${WORK}/absent" _drain '{"stats":{"compile_requests":9,"multi_level":null}}'; echo "rc=$?")"
t_assert_contains "${out}" "sccache-s3-check| no S3 level configured for this RUN; disk only"
t_assert_contains "${out}" "rc=0"

t_case "S3 check: a former opt-out, in the environment or the secret, leaves the failure a failure"
out="$(KATAGLYPHIS_SCCACHE_S3_ENFORCE=0 _check '{"stats":{"compile_requests":9,"multi_level":null}}')"
t_assert_contains "${out}" "sccache-s3-check| FAIL: the server reports no per-level stats"
t_assert_contains "${out}" "rc=1" "KATAGLYPHIS_SCCACHE_S3_ENFORCE=0 is no opt-out"
_secret "${FULL[@]}" KATAGLYPHIS_SCCACHE_S3_ENFORCE=off
out="$(rm -f "${STATE}"; SCCACHE_S3_SECRET_FILE="${WORK}/secret" _drain '{"stats":{"compile_requests":9,"multi_level":null}}'; echo "rc=$?")"
t_assert_contains "${out}" "sccache-s3-check| FAIL: the server reports no per-level stats" "a secret line names no opt-out either"
t_assert_contains "${out}" "rc=1"

t_case "S3 check: write failures the re-upload cannot recover fail a configured RUN"
out="$(SCCACHE_S3_PROBE_TRIES=1 SCCACHE_ERROR_LOG="${WORK}/none.log" _check "{\"stats\":{\"compile_requests\":9,\"multi_level\":[$(lv 'L0 (disk)' 0 3 3 0),$(lv 'L1 (s3)' 0 3 1 2)]}}" s3)"
t_assert_contains "${out}" "sccache-s3-check| FAIL: 2 write(s) to the S3 level failed and the re-upload did not recover them all"
t_assert_contains "${out}" "rc=1"

t_case "the drain reports the RUN's compile totals and names why a write failed"
_stats='"compile_requests":414,"cache_hits":{"counts":{"C/C++":365}},"cache_misses":{"counts":{"C/C++":12}},"cache_errors":{"counts":{"C/C++":36}},"requests_not_cacheable":1,"non_cacheable_compilations":0'
t_assert_contains "$(_drain "{\"stats\":{${_stats},\"multi_level\":null}}")" \
  "sccache-stats| 414 requests, 365 hits, 12 misses, 36 errors, 1 not cacheable"
printf 'noise\nWARN level L1 (s3): PutObject failed: SlowDown\n' > "${WORK}/sccache.log"
_out="$(SCCACHE_ERROR_LOG="${WORK}/sccache.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 12 0),$(level 'L1 (s3)' 3 9)]}}")"
t_assert_contains "${_out}" "L1 (s3): 3 written, 9 failed of 12"
t_assert_contains "${_out}" "PutObject failed: SlowDown"
t_assert_contains "$(SCCACHE_ERROR_LOG="${WORK}/none.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 2 0),$(level 'L1 (s3)' 1 1)]}}")" \
  "says:
nothing about levels or S3"
t_assert_eq 0 "$(SCCACHE_ERROR_LOG="${WORK}/sccache.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 2 0),$(level 'L1 (s3)' 2 0)]}}" | grep -c 'failed writes')" \
  "a clean drain reads no log"
t_case "the drain reads the per-user log the launcher fell back to when the named one is not writable (CON187)"
mkdir -p "${WORK}/tmp" "${WORK}/log-is-a-dir"
printf 'WARN level L1 (s3): PutObject failed: per-user\n' > "${WORK}/tmp/sccache-$(id -u).log"
_fail2="{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 2 0),$(level 'L1 (s3)' 1 1)]}}"
t_assert_contains "$(SCCACHE_ERROR_LOG="${WORK}/log-is-a-dir" _drain "${_fail2}")" "PutObject failed: per-user" "a log the server could not open"
t_assert_contains "$(unset SCCACHE_ERROR_LOG; _drain "${_fail2}")" "PutObject failed: per-user" "no named log at all"
t_assert_contains "$(SCCACHE_ERROR_LOG="${WORK}/sccache.log" _drain "${_fail2}")" "PutObject failed: SlowDown" "a writable named log stays the one read"
rm -f "${WORK}/tmp/sccache-$(id -u).log"
t_case "a failed S3 write is re-put from the disk level (sccache does not retry; 3 of 232 GStreamer objects stayed local on 2026-10-29)"
_key="a33$(printf '%061d' 8)"
mkdir -p "${WORK}/disk/a/3" "${WORK}/disk/preprocessor/b/4/b" "${WORK}/s3"
printf 'object bytes' > "${WORK}/disk/a/3/${_key}"
printf 'preprocessor entry' > "${WORK}/disk/preprocessor/b/4/b/b4${_key:2}"
python3 - "${WORK}/s3" > "${WORK}/s3/port" 2>/dev/null <<'PY' &
import http.server
import sys

root = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_PUT(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        with open(root + "/put", "w") as f:
            f.write(f"{self.path} {self.headers.get('Authorization', '')} {body.decode()}\n")
        self.send_response(200); self.end_headers()
    def do_GET(self):
        if not self.path.endswith("/have.tgz"):
            self.send_response(404); self.end_headers(); return
        self.send_response(200); self.send_header("Content-Length", "9"); self.end_headers(); self.wfile.write(b"archive-9")
    def log_message(self, *a): pass
srv = http.server.HTTPServer(("127.0.0.1", 0), H)
print(srv.server_address[1], flush=True)
srv.serve_forever()
PY
_s3pid=$!
until [ -s "${WORK}/s3/port" ]; do sleep 0.1; done
_port="$(cat "${WORK}/s3/port")"
printf 'SCCACHE_BUCKET=sccache\nSCCACHE_ENDPOINT=http://127.0.0.1:%s\nSCCACHE_REGION=garage\nAWS_ACCESS_KEY_ID=GKtest\nAWS_SECRET_ACCESS_KEY=secret\n' "${_port}" > "${WORK}/secret-s3"
printf '[ERROR opendal::services] service=s3 name=sccache path=a/3/3/%s written=12: write close failed Unexpected (temporary) at write => send http request\n' "${_key}" > "${WORK}/sccache.log"
_out="$(SCCACHE_S3_SECRET_FILE="${WORK}/secret-s3" SCCACHE_DIR="${WORK}/disk" SCCACHE_ERROR_LOG="${WORK}/sccache.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 2 0),$(level 'L1 (s3)' 1 1)]}}")"
t_assert_contains "${_out}" "re-uploaded 1 of 1 failed write(s) from the disk level" "the drain re-puts it: ${_out}"
t_assert_contains "$(cat "${WORK}/s3/put" 2>/dev/null)" "/sccache/a/3/3/${_key} AWS4-HMAC-SHA256 Credential=GKtest/" "a SigV4 PUT of the S3 path, under the bucket"
t_assert_contains "$(cat "${WORK}/s3/put" 2>/dev/null)" "/garage/s3/aws4_request, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature=" "signed for the secret's region"
t_assert_contains "$(cat "${WORK}/s3/put" 2>/dev/null)" " object bytes" "with the disk level's bytes"
printf '[ERROR opendal::services] service=s3 name=sccache path=preprocessor/b/4/b/%s written=1: write close failed\n' "b4${_key:2}" >> "${WORK}/sccache.log"
printf '[ERROR opendal::services] service=s3 name=sccache path=f/f/f/%s written=1: write close failed\n' "ffff${_key:4}" >> "${WORK}/sccache.log"
_out="$(SCCACHE_S3_SECRET_FILE="${WORK}/secret-s3" SCCACHE_DIR="${WORK}/disk" SCCACHE_ERROR_LOG="${WORK}/sccache.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 4 0),$(level 'L1 (s3)' 1 3)]}}")"
t_assert_contains "${_out}" "re-upload: ffff${_key:4:8} is not on the disk level" "a key the disk level evicted is named, not invented"
t_assert_contains "${_out}" "re-uploaded 2 of 3 failed write(s)" "a compile object (k0/k1/key on disk, k0/k1/k2/key in S3) and a preprocessor entry (its full path on both) are both found"
t_assert_contains "$(cat "${WORK}/s3/put" 2>/dev/null)" "/sccache/preprocessor/b/4/b/b4${_key:2} " "the preprocessor entry went up under its S3 path"
t_case "sccache 0.21's warn line for a failed write is re-put; a missed read is not a failed write; naming fewer than the stats count fails"
_k2="c66$(printf '%061d' 7)"
mkdir -p "${WORK}/disk/c/6"
printf 'object two' > "${WORK}/disk/c/6/${_k2}"
rm -f "${WORK}/s3/put"
{
  printf '[2026-12-14T19:04:45Z WARN  opendal::services] service=s3 name=sccache path=c/6/6/%s range=0-: read failed NotFound (permanent) at read, context: { uri: http://h/sccache/c/6/6/%s }\n' "${_k2}" "${_k2}"
  printf '[2026-12-14T19:04:45Z WARN  opendal::services] service=s3 name=sccache path=0/0/0/%s range=0-: read failed NotFound (permanent) at read\n' "000$(printf '%061d' 1)"
  printf '[2026-12-14T19:06:15Z WARN  opendal::services] service=s3 name=sccache path=c/6/6/%s written=544: write close failed RateLimited (temporary) at write, context: { uri: http://h/sccache/c/6/6/%s, response: Parts { status: 503 }, service: s3, path: c/6/6/%s, written: 544 } => S3Error { code: "SlowDown" }\n' "${_k2}" "${_k2}" "${_k2}"
} > "${WORK}/sccache-021.log"
_out="$(SCCACHE_S3_SECRET_FILE="${WORK}/secret-s3" SCCACHE_DIR="${WORK}/disk" SCCACHE_ERROR_LOG="${WORK}/sccache-021.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 2 0),$(level 'L1 (s3)' 1 1)]}}")"
t_assert_contains "${_out}" "re-uploaded 1 of 1 failed write(s) from the disk level" "the WARN RateLimited line is found: ${_out}"
t_assert_contains "${_out}" "write close failed RateLimited" "the reason quotes the write line"
t_assert_eq 0 "$(grep -c 'read failed NotFound' <<<"${_out}")" "a missed read is not a reason"
t_assert_contains "$(cat "${WORK}/s3/put" 2>/dev/null)" "/sccache/c/6/6/${_k2} " "the object went up under its S3 path"
t_assert_eq 1 "$(wc -l < "${WORK}/s3/put" 2>/dev/null | tr -d ' ')" "one PUT: the two missed reads are not re-put"
_out="$(SCCACHE_S3_SECRET_FILE="${WORK}/secret-s3" SCCACHE_DIR="${WORK}/disk" SCCACHE_ERROR_LOG="${WORK}/sccache-021.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 4 0),$(level 'L1 (s3)' 1 3)]}}")"
t_assert_contains "${_out}" "the server log names 1 of 3 failed write(s)" "two failures the log does not name: ${_out}"
_secret "${FULL[@]}"
_out="$(printf 's3\n' > "${STATE}"; SCCACHE_S3_SECRET_FILE="${WORK}/secret-s3" SCCACHE_DIR="${WORK}/disk" SCCACHE_ERROR_LOG="${WORK}/sccache-021.log" _drain "{\"stats\":{\"compile_requests\":9,\"multi_level\":[$(lv 'L0 (disk)' 0 4 4 0),$(lv 'L1 (s3)' 0 4 1 3)]}}"; echo "rc=$?")"
t_assert_contains "${_out}" "FAIL: 3 write(s) to the S3 level failed and the re-upload did not recover them all" "re-putting the one named write does not pass three failures"
t_assert_contains "${_out}" "rc=1"
t_case "sccache_s3_fetch and sccache_s3_store move one object of the shared level with the RUN's secret"
_fetch() { SCCACHE_S3_SECRET_FILE="${WORK}/secret-s3" bash -c 'source "$1"; sccache_s3_fetch "$2" "$3"' _ "${LIB}" "$@" 2>&1; echo "rc=$?"; }
t_assert_contains "$(_fetch ccache/have.tgz "${WORK}/got.tgz")" "rc=0" "a present object is fetched"
t_assert_eq "archive-9" "$(cat "${WORK}/got.tgz" 2>/dev/null)" "byte for byte"
t_assert_contains "$(_fetch ccache/missing.tgz "${WORK}/none.tgz")" "rc=2" "an absent one says 2 (HTTP 404), the caller's cue to fill it"
t_assert_contains "$(SCCACHE_S3_SECRET_FILE="${WORK}/none" bash -c 'source "$1"; sccache_s3_store x "$2"' _ "${LIB}" "${WORK}/got.tgz" 2>&1; echo "rc=$?")" "rc=1" "no secret, no level: 1, nothing sent"
kill "${_s3pid}" 2>/dev/null || true
_out="$(SCCACHE_S3_SECRET_FILE="${WORK}/none" SCCACHE_DIR="${WORK}/disk" SCCACHE_ERROR_LOG="${WORK}/sccache.log" _drain "{\"stats\":{\"multi_level\":[$(level 'L0 (disk)' 2 0),$(level 'L1 (s3)' 1 1)]}}")"
t_assert_contains "${_out}" "no S3 level in this RUN, so nothing to re-upload" "without the secret the drain only reports"

rm -f "${WORK}/s.sock"
t_assert_eq "" "$(PATH="${WORK}/bin:${PATH}" TMPDIR="${WORK}/tmp" SCCACHE_SERVER_UDS="${WORK}/s.sock" bash "${LIB}" drain 2>&1)" "no socket, no server to ask"

# One pass over every Dockerfile RUN: "drain:" for a sccache RUN short of its secret, library or drain, "mounts:" for a compiling one without the sccache mount or with a dead ccache one.
bad="$(PYTHONPATH="${TESTS_DIR}" python3 - "${LINUX_DIR}" <<'EOF'
import glob, os, re, sys
from pathlib import Path
from dockerfile_runs import dockerfile_runs, dockerfile_script_map
for f in sorted(glob.glob(os.path.join(sys.argv[1], "Dockerfile.*"))):
    for s, b in dockerfile_runs(f):
        where = "%s:%d" % (os.path.basename(f), s)
        # Dockerfile.base only initialises the caches; nothing there compiles.
        if "target=/var/cache/sccache" in b and not f.endswith("Dockerfile.base"):
            lib = "source=linux/scripts/01-core," in b or "source=linux/scripts/01-core/sccache-s3-level.sh," in b
            if "--mount=type=bind,from=hub-scripts,source=/${HUB_SCRIPTS_KEY}/files,target=/opt/scripts,ro" in b:
                mapping = dockerfile_script_map(Path(sys.argv[1]).resolve().parent, Path(f).name)
                lib = mapping.get("/opt/scripts/core/sccache-s3-level.sh") == "linux/scripts/01-core/sccache-s3-level.sh"
            if not (lib and "type=secret,id=sccache_s3,required=false" in b and b.rstrip().endswith("sccache-s3-level.sh drain")):
                print("drain:" + where)
        if re.search(r"setup-dependencies\.sh\b[^;&|]*\b(vulkan|dockerfile-gcc|dockerfile-llvm|target-clang)\b", b):
            if "target=/var/cache/sccache" not in b or "target=/var/cache/ccache" in b:
                print("mounts:" + where)
EOF
)" || { printf 'Dockerfile cache scan failed\n' >&2; exit 1; }

t_case "every Dockerfile RUN on the sccache mount carries the secret, the library, and ends in the drain"
t_assert_eq "" "$(grep '^drain:' <<<"${bad}" || true)" "RUNs missing the secret mount, the library or the closing drain"

t_case "every RUN whose setup-dependencies.sh command compiles mounts sccache and no ccache"
t_assert_eq "" "$(grep '^mounts:' <<<"${bad}" || true)" "compiling RUNs without the compiler-cache mounts"

t_case "the runtime lane's wrapper build hands the secret over, since Dockerfile.torch mounts it"
# Lost 2026-10-21: two runs compiled HailoRT with 0 hits, 32 min a run on arm64 under QEMU.
wrap="$(t_fn_src "${TESTS_DIR}/../01-core/runtime-build-fns.sh" _runtime_build_wrapper)" || wrap=""
t_assert_contains "${wrap}" "_cross_build_append_sccache_s3_secret _wrapper_build_args_out"

# _drv <ok_at>: the chain's secret step against a host file; the endpoint answers from poll <ok_at> (0: never). Prints argv and the poll count.
_drv() {
  local fn
  fn="$(t_fn_src "${TESTS_DIR}/../01-core/cross-stage-build.sh" _cross_build_append_sccache_s3_secret)" || return 1
  fn+=$'\n'"$(t_fn_src "${TESTS_DIR}/../01-core/build-helpers.sh" host_secret_file_problem)" || return 1
  KATAGLYPHIS_SCCACHE_S3_FILE="${_FILE:-${WORK}/host.env}" bash -c 'source "$3"; source "$4"; eval "$1"; _ok_at="$2"; polls=0
    warn() { echo "WARN $*"; }; info() { echo "INFO $*"; }; sleep() { :; }
    sccache_s3_endpoint_reachable() { polls=$((polls + 1)); [ "${_ok_at}" -gt 0 ] && [ "${polls}" -ge "${_ok_at}" ]; }
    cmd=(build); _cross_build_append_sccache_s3_secret cmd; echo "argv=${cmd[*]} polls=${polls}"' _ "${fn}" "$1" \
    "${TESTS_DIR}/../01-core/sccache-s3-level.sh" "${TESTS_DIR}/../01-core/logging.sh" 2>&1
}
printf '%s\n' "${FULL[@]}" > "${WORK}/host.env"; chmod 600 "${WORK}/host.env"

t_case "a host file whose endpoint answers hands its secret to the build, also when the answer comes on a later poll"
t_assert_contains "$(_drv 1)" "argv=build --secret id=sccache_s3,src=${WORK}/host.env polls=1"
t_assert_contains "$(KATAGLYPHIS_SCCACHE_S3_HOST_WAIT=120 _drv 2)" "argv=build --secret id=sccache_s3,src=${WORK}/host.env polls=2" \
  "a level that answers on poll 2 must still get the secret"

t_case "a host file whose endpoint never answers stops the build: host:port, the wait, the opt-out, no build call, no key or URL"
out="$(KATAGLYPHIS_SCCACHE_S3_HOST_WAIT=0 _drv 0; echo "rc=$?")"
t_assert_contains "${out}" "rc=1"
t_assert_contains "${out}" "[ERROR] sccache S3: 127.0.0.1:1 takes no TCP connection from this host after 0 s (KATAGLYPHIS_SCCACHE_S3_HOST_WAIT). KATAGLYPHIS_SCCACHE_S3=off builds on disk alone."
t_assert_eq "" "$(grep -e 'argv=' <<<"${out}" || true)" "the build was called although its level never answered"
t_assert_eq "" "$(grep -e 'GKtest' -e 's3cret' -e 'http://' <<<"${out}" || true)" "a key or the full endpoint reached the output"

t_case "no host file is CI and every other host: no secret, no wait, no failure"
out="$(_FILE="${WORK}/absent.env" _drv 0; echo "rc=$?")"
t_assert_contains "${out}" "argv=build polls=0"
t_assert_contains "${out}" "rc=0"

t_case "a host file readable by others, or lacking a name, stops the build and names the fix"
chmod 644 "${WORK}/host.env"
out="$(_drv 1; echo "rc=$?")"
t_assert_contains "${out}" "rc=1"
t_assert_contains "${out}" "is readable by others (chmod 600 it); re-run linux/host-config/set-sccache-s3-level.sh to rewrite it"
printf '%s\n' SCCACHE_BUCKET=sccache SCCACHE_ENDPOINT=http://x:1 > "${WORK}/host.env"; chmod 600 "${WORK}/host.env"
out="$(_drv 1; echo "rc=$?")"
t_assert_contains "${out}" "rc=1"
t_assert_contains "${out}" "has no AWS_ACCESS_KEY_ID; re-run linux/host-config/set-sccache-s3-level.sh to rewrite it"

t_case "KATAGLYPHIS_SCCACHE_S3=off is the only opt-out: no secret, no wait, no failure, even with an endpoint that never answers"
printf '%s\n' "${FULL[@]}" > "${WORK}/host.env"; chmod 600 "${WORK}/host.env"
out="$(KATAGLYPHIS_SCCACHE_S3=off KATAGLYPHIS_SCCACHE_S3_HOST_WAIT=0 _drv 0; echo "rc=$?")"
t_assert_contains "${out}" "argv=build polls=0"
t_assert_contains "${out}" "rc=0"

t_case "a socket file with no server behind it still gets the S3 level"
python3 -c 'import socket, sys
s = socket.socket(socket.AF_UNIX)
s.bind(sys.argv[1])
s.close()' "${WORK}/stale.sock"
out="$(_start_at "${WORK}/stale.sock" ok)"
t_assert_contains "${out}" "sccache levels: disk"
t_assert_eq "start uds=${WORK}/stale.sock key=GKtest chain=disk,s3" "$(cat "${WORK}/calls")"

t_case "a server that accepts on its socket is left alone"
python3 -c 'import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.bind(sys.argv[1])
s.listen(1)
open(sys.argv[2], "w").close()
time.sleep(30)' "${WORK}/live.sock" "${WORK}/live.ready" &
_live=$!
for _ in $(seq 1 50); do [ -e "${WORK}/live.ready" ] && break; sleep 0.1; done
_start_at "${WORK}/live.sock" ok >/dev/null
kill "${_live}" 2>/dev/null; wait "${_live}" 2>/dev/null
t_assert_eq "" "$(cat "${WORK}/calls")" "a live server got a second start"

t_summary
