#!/usr/bin/env bash
# apt_update_retry outlives a mirror sync; see docs/linux-cross-failures.md#apt-get-update-fails-with-mirror-sync-in-progress
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
RETRY_SH="${TESTS_DIR}/../01-core/ubuntu-mirror.sh"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT

# A fake apt-get that fails with apt's mirror-sync error for its first <fails> calls, then succeeds.
cat > "${_work}/apt-get" <<'EOF'
#!/usr/bin/env bash
echo "apt-get $*" >> "${WORK}/argv"
if [ "$(wc -l < "${WORK}/argv")" -le "${FAILS}" ]; then
  echo "E: Failed to fetch https://archive.ubuntu.com/ubuntu/dists/resolute-security/main/binary-i386/Packages.gz  File has unexpected size (381659 != 381664). Mirror sync in progress?" >&2
  echo "E: Some index files failed to download. They have been ignored, or old ones used instead." >&2
  exit 100
fi
echo "Reading package lists..."
EOF
chmod +x "${_work}/apt-get"

# _run <fails>: the helper in a clean shell; sleep only records its waits.
_run() {
  rm -f "${_work}/argv" "${_work}/sleeps"
  WORK="${_work}" FAILS="$1" PATH="${_work}:${PATH}" bash -c '
    sleep() { echo "$1" >> "${WORK}/sleeps"; }
    source "$1"
    apt_update_retry apt-get update -qq
    echo "rc=$?"' _ "${RETRY_SH}" 2>&1
}

# _expect <fails> <rc> <calls> <waits>: the helper's status, how often apt-get ran, and the waits; its output lands in out.
_expect() {
  _run "$1" > "${_work}/out"
  t_assert_contains "$(cat "${_work}/out")" "rc=$2"
  t_assert_eq "$3" "$(wc -l < "${_work}/argv")" "apt-get update ran $3 time(s)"
  t_assert_eq "$4" "$(cat "${_work}/sleeps" 2>/dev/null)" "the waits between attempts"
}

t_case "a mirror sync that clears after two failures passes on the third attempt"
_expect 2 0 3 $'30\n60'
t_assert_contains "$(cat "${_work}/out")" "attempt 1/5"
t_assert_eq "apt-get update -qq" "$(head -n 1 "${_work}/argv")" "the update keeps its arguments"

t_case "a first success makes no retry and no wait"
_expect 0 0 1 ""

t_case "a mirror that never recovers fails loudly with apt's code after five attempts"
_expect 99 100 5 $'30\n60\n120\n240'
t_assert_contains "$(cat "${_work}/out")" "ERROR: apt_update_retry"
t_assert_contains "$(cat "${_work}/out")" "failed 5 times"

t_case "the chain's apt modules route their updates through the helper"
for _f in 01-core/base-image.sh 02-toolchain/android-sdk.sh; do
  t_assert_eq 0 "$(grep -cE '^[[:space:]]*apt-get update' "${TESTS_DIR}/../${_f}")" "${_f} has no bare apt-get update"
done
t_assert_contains "$(cat "${TESTS_DIR}/../01-core/common.sh")" "apt_update_retry run_priv apt-get update -qq"
# The two selector paths stay bare: apt-update-selection-tests.py freezes their call shape.
t_assert_eq 2 "$(grep -cE '^[[:space:]]*apt_update_retry apt-get update' "${TESTS_DIR}/../01-core/cross-apt.sh")" "cross-apt.sh routes its install-path updates"

t_case "the apt-update-retry gate passes on the hub"
t_assert_eq 0 "$(python3 "${TESTS_DIR}/../verify_apt_update_routing.py" >/dev/null 2>&1; echo $?)" "verify_apt_update_routing.py exits 0"

# _gate <exceptions-json> <file> <body>: the gate's findings for one planted file in a fresh git tree.
_gate() {
  local tree; tree="$(mktemp -d "${_work}/tree.XXXXXX")"
  mkdir -p "$(dirname "${tree}/$2")"; printf '%s\n' "$3" > "${tree}/$2"
  git -C "${tree}" init -q && git -C "${tree}" add -A
  python3 -c 'import json, sys; sys.path.insert(0, sys.argv[1]); import verify_apt_update_routing as g
print("\n".join(g.scan(sys.argv[2], {k: tuple(v) for k, v in json.loads(sys.argv[3]).items()})) or "CLEAN")' \
    "${TESTS_DIR}/.." "${tree}" "$1"
}

t_case "the gate reds a bare update in a script and in a Dockerfile RUN"
t_assert_contains "$(_gate '{}' linux/scripts/a.sh $'set -e\napt-get update -qq')" "a.sh:2: apt-get update without apt_update_retry"
t_assert_contains "$(_gate '{}' linux/Dockerfile.x $'RUN set -e; \\\n    apt-get update; \\\n    true')" "Dockerfile.x:1: apt-get update without"
t_assert_contains "$(_gate '{}' linux/scripts/a.sh 'apt_update_retry apt-get update && apt-get update')" "a.sh:1:"

t_case "the gate passes the helper, comments and messages"
t_assert_eq CLEAN "$(_gate '{}' linux/scripts/a.sh $'# apt-get update\napt_update_retry run_priv apt-get update -qq || warn "apt-get update failed"\nif apt_update_retry apt-get update; then :; fi')" "routed and quoted updates pass"
t_assert_eq CLEAN "$(_gate '{}' linux/Dockerfile.x "RUN bash -c '. m.sh && apt_update_retry apt-get update'")" "a routed update inside bash -c passes"
t_assert_eq CLEAN "$(_gate '{}' linux/scripts/tests/t.sh 'apt-get update')" "test fixtures are out of scope"

t_case "an exception row must match its file's count exactly"
t_assert_eq CLEAN "$(_gate '{"linux/scripts/a.sh": [1, "host"]}' linux/scripts/a.sh 'sudo apt-get update')" "a matching row passes"
t_assert_contains "$(_gate '{"linux/scripts/a.sh": [2, "host"]}' linux/scripts/a.sh 'sudo apt-get update')" "holds 1 bare update(s), its exception allows exactly 2"
t_assert_contains "$(_gate '{"linux/scripts/gone.sh": [1, "host"]}' linux/scripts/a.sh 'true')" "gone.sh: holds 0"

t_summary
