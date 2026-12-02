#!/usr/bin/env bash
# Runs sccache-s3-evict's own text with its tools stubbed. Out of scope: Garage's real log and listing formats, its GC, journald rate limits.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
EVICT="${TESTS_DIR}/../../../linux/sccache-s3/sccache-s3-evict"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
BIN="${WORK}/bin"
mkdir -p "${BIN}"
# Every host path is rewritten, so a run without STATE_DIR cannot touch a live server's state or key.
sed -e "s#/etc/garage#${WORK}#g" -e "s#/var/lib/sccache-evict#${WORK}/state#g" "${EVICT}" > "${WORK}/evict"
printf 'Key ID: GKtest\nSecret key: secret\n' > "${WORK}/evict-key.txt"
printf '[s3_api]\napi_bind_addr = "127.0.0.1:1"\n[admin]\nadmin_token = "token"\n' > "${WORK}/garage.toml"

cat > "${BIN}/curl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *alert.invalid*) printf '%s\n' "$*" >> "${STUB_DIR}/alerts" ;;
  *) printf '{"bytes": %s}\n' "${STUB_BUCKET_BYTES}" ;;
esac
EOF
cat > "${BIN}/s5cmd" <<'EOF'
#!/usr/bin/env bash
for last; do :; done
case "$*" in
  *" ls "*) : > "${STUB_DIR}/listed"; cat "${STUB_DIR}/listing" ;;
  *" run "*) cp "${last}" "${STUB_DIR}/ran" ;;
  *) exit 9 ;;
esac
EOF
# Without -a the real journalctl hides a line with ANSI codes as blob data; reading empties the journal like a cursor.
cat > "${BIN}/journalctl" <<'EOF'
#!/usr/bin/env bash
[ -n "${STUB_JOURNAL_FAIL:-}" ] && exit 1
case " $* " in
  *" -a "*) cat "${STUB_DIR}/journal" 2>/dev/null ;;
  *) [ -s "${STUB_DIR}/journal" ] && echo '2026-10-03T00:00:00+00:00 vps garage[1]: [97B blob data]' ;;
esac
: > "${STUB_DIR}/journal"
EOF
cat > "${BIN}/df" <<'EOF'
#!/usr/bin/env bash
printf 'Avail\n%s\n' "${STUB_AVAIL}"
EOF
cat > "${BIN}/garage" <<'EOF'
#!/usr/bin/env bash
printf '  resync queue length:   %s\n' "${STUB_QUEUE}"
EOF
cat > "${BIN}/logger" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_DIR}/logged"
EOF
chmod +x "${BIN}/curl" "${BIN}/s5cmd" "${BIN}/journalctl" "${BIN}/logger" "${BIN}/df" "${BIN}/garage"

# Far more output after the cut than a pipe buffer holds, or an early awk exit would not reach sort.
OBJECTS=300000 NEW=1000 SIZE=10240
awk -v n="${OBJECTS}" -v new="${NEW}" -v size="${SIZE}" 'BEGIN {
  for (i = 1; i <= new; i++) printf "2026/10/02 00:00:00 %d new-%d\n", size, i
  for (i = 1; i <= n - new; i++) printf "2026/10/01 00:00:00 %d old-%d\n", size, i
}' > "${WORK}/listing"
USED=$(( OBJECTS * SIZE ))
TARGET=$(( 1024 ** 3 * 9 / 10 ))
EXPECTED=$(( (USED - TARGET + SIZE - 1) / SIZE ))
GIB=$(( 1024 ** 3 ))

export STUB_QUEUE=0
_evict() {
  STUB_DIR="${WORK}" STATE_DIR="${WORK}/state" STUB_BUCKET_BYTES="$1" STUB_AVAIL="${AVAIL:-$(( 1024 ** 4 ))}" \
    CAP_GB="${CAP_GB:-1}" MIN_FREE_GB=25 FLOOR_GB="${FLOOR_GB:-1}" PATH="${BIN}:${PATH}" bash "${WORK}/evict"
}
_reset() { rm -rf "${WORK}/state" "${WORK}/listed" "${WORK}/ran" "${WORK}/logged" "${WORK}/alerts" "${WORK}/journal"; }
_absent() { [ -e "$1" ] && echo present || echo absent; }
_lines() { if [ -f "$1" ]; then wc -l < "$1" | tr -d ' '; else echo missing; fi; }

t_case "a bucket over the cap is cut to 90 %, oldest first, with far more listed than deleted"
_reset
t_assert_rc 0 _evict "${USED}"
t_assert_eq "${EXPECTED}" "$(_lines "${WORK}/ran")" "deleted objects"
t_assert_eq 0 "$(grep -c 'new-' "${WORK}/ran" 2>/dev/null)" "newer objects deleted"
t_assert_eq 1 "$(grep -c "was ${USED} bytes" "${WORK}/logged")" "logged size"
t_assert_eq 1 "$(grep -c 'kept every object used since 2026/10/01T00:00:00' "${WORK}/logged")" "logged retention window"
t_assert_eq 1 "$(grep -c 'no reads recorded' "${WORK}/logged")" "warning without reads"

ANSI=$'\e[32m INFO\e[0m garage_api_common::generic_server:'
_journal_line() { printf '2026-10-03T00:00:00+00:00 vps garage[1]: %s 10.0.0.2:5000 (key GKx) %s\n' "${ANSI}" "$1"; }

t_case "a read moves an object's age to the read, and only the survivors' reads are kept"
_reset
{
  _journal_line 'GET /sccache/old-1'
  _journal_line 'HEAD /sccache/old-2'
  _journal_line 'GET /sccache?list-type=2'
  _journal_line 'PUT /sccache/old-3'
} > "${WORK}/journal"
t_assert_rc 0 _evict "${USED}"
t_assert_eq "${EXPECTED}" "$(_lines "${WORK}/ran")" "deleted objects"
t_assert_eq 0 "$(grep -cE '/(old-1|old-2|new-[0-9]+)"' "${WORK}/ran" 2>/dev/null)" "recently read or written objects deleted"
t_assert_eq "2026/10/03T00:00:00 old-1|2026/10/03T00:00:00 old-2" "$(sort "${WORK}/state/reads" | paste -sd '|')" "kept reads"
t_assert_eq 0 "$(grep -c 'no reads recorded' "${WORK}/logged")" "warning with reads"

t_case "an unreadable request log still evicts, by upload order, and says so"
_reset
STUB_JOURNAL_FAIL=1 t_assert_rc 0 _evict "${USED}"
t_assert_eq "${EXPECTED}" "$(_lines "${WORK}/ran")" "deleted objects"
t_assert_eq 1 "$(grep -c 'request log is unreadable' "${WORK}/logged")" "warning"

t_case "a bucket under the cap is not even listed, and its reads are still recorded"
_reset
_journal_line 'GET /sccache/old-7' > "${WORK}/journal"
t_assert_rc 0 _evict 1024
t_assert_eq absent "$(_absent "${WORK}/listed")" "listing"
t_assert_eq absent "$(_absent "${WORK}/ran")" "deletes"
t_assert_eq "2026/10/03T00:00:00 old-7" "$(cat "${WORK}/state/reads")" "recorded reads"

_case_low_disk() {
  _reset
  AVAIL=$(( 24 * GIB )) STUB_QUEUE="$1" CAP_GB=10 FLOOR_GB="$2" t_assert_rc 0 _evict "${USED}"
}

t_case "under the cap with low free space, the bucket shrinks by the shortfall and a margin"
_case_low_disk 0 1
# 3072000000 bytes under a 10 GiB cap; 1 GiB short plus the 5 GiB margin leaves nothing above a 1 GiB floor.
t_assert_eq "$(( (USED - GIB + SIZE - 1) / SIZE ))" "$(_lines "${WORK}/ran")" "deleted down to the floor"

t_case "space a resync is still freeing is not deleted for twice"
_case_low_disk 1001 1
t_assert_eq absent "$(_absent "${WORK}/ran")" "deletes while the resync backlog is high"

t_case "a bucket at the floor is left alone however low free space is"
_case_low_disk 0 10
t_assert_eq absent "$(_absent "${WORK}/ran")" "deletes at the floor"

t_case "low free space alerts ALERT_URL once per ALERT_EVERY_H and warns in the journal"
_reset
_alert() { AVAIL=$(( 24 * GIB )) ALERT_URL=http://alert.invalid/topic ALERT_EVERY_H=6 t_assert_rc 0 _evict 1024; }
_alert
_alert
t_assert_eq 1 "$(_lines "${WORK}/alerts")" "alerts sent"
t_assert_eq 1 "$(grep -c 'GiB free on /srv/garage' "${WORK}/logged")" "journal warnings"

t_summary
