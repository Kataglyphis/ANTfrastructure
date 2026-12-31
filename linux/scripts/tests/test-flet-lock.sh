#!/usr/bin/env bash
# docs/scripts/flet_lock.py, the sweep's lock step: current or stale, the pinned uv only, and a lock written only when it verifies. Offline: a fake uv stands in for the real one.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
# test-deps: docs/scripts/flet_lock.py

_repo="$(cd "${TESTS_DIR}/../../.." && pwd)"
_w="$(mktemp -d)"
trap 'rm -rf "${_w}"' EXIT
_lock_src="${_repo}/linux/scripts/06-packaging/flet-build.requirements.txt"
_env_src="${_repo}/linux/scripts/01-core/versions.env"

# A versions.env whose FLET_BUILD_VERSION is $1; every other pin is the repository's.
_mkenv() { sed "s/^FLET_BUILD_VERSION=.*/FLET_BUILD_VERSION=$1/" "${_env_src}" > "$2"; }

# A stand-in uv: --version answers FAKE_UV_VERSION; pip compile logs its input and writes FAKE_LOCK to -o.
_fake="${_w}/uv"
cat > "${_fake}" <<'FAKE_UV'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then echo "uv ${FAKE_UV_VERSION} (x86_64-unknown-linux-gnu)"; exit 0; fi
args=("$@"); out=""; src=""
for i in "${!args[@]}"; do
  if [ "${args[$i]}" = "-o" ]; then out="${args[$((i + 1))]}"; src="${args[$((i - 1))]}"; fi
done
{ printf 'argv: %s\n' "$*"; cat "${src}"; } >> "${FAKE_UV_LOG}"
cp "${FAKE_LOCK}" "${out}"
FAKE_UV
chmod +x "${_fake}"

# The flet_lock module with the fixture's versions.env and lock: _run <env> <lock> <uv> <mode...>
_run() {
  local env="$1" lock="$2" uv="$3"; shift 3
  python3 -I - "${_repo}/docs/scripts" "${env}" "${lock}" "${uv}" "$@" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import flet_lock as fl

fl.VERSIONS_ENV = Path(sys.argv[2])
fl.LOCK = Path(sys.argv[3])
sys.exit(fl.main(["--uv", sys.argv[4]] + sys.argv[5:]))
PY
}

# A --write over the committed lock: the lock is copied back first; the run's output and status land in _out and _rc.
_write_over_original() {
  cp "${_w}/original.txt" "${_lock}"
  _out="$(_run "${_env_new}" "${_lock}" "${_fake}" --write 2>&1)"; _rc=$?
}

_lock="${_w}/flet-build.requirements.txt"
cp "${_lock_src}" "${_lock}"
cp "${_lock_src}" "${_w}/original.txt"
_cur="$(sed -n 's/^flet-cli==\([0-9.]*\) .*/\1/p' "${_lock_src}")"
_env_same="${_w}/same.env"; _mkenv "${_cur}" "${_env_same}"
_env_new="${_w}/new.env"; _mkenv 1.3.0 "${_env_new}"
_log="${_w}/uv.log"; : > "${_log}"
export FAKE_UV_LOG="${_log}" FAKE_UV_VERSION=0.14.0
sed "s/${_cur//./\\.}/1.3.0/g" "${_lock_src}" > "${_w}/relocked.txt"
export FAKE_LOCK="${_w}/relocked.txt"

t_case "a lock that names the pinned flet-cli is current, and --write then calls no uv"
_out="$(_run "${_env_same}" "${_lock}" "${_fake}" --write 2>&1)"; _rc=$?
t_assert_eq 0 "${_rc}" "current lock exits 0"
t_assert_contains "${_out}" "flet lock: current, flet-cli ${_cur}" "the current flet-cli is named"
t_assert_eq 0 "$(wc -c < "${_log}")" "no uv ran for a current lock"

t_case "--check names a stale lock and exits 1; --write on a stale lock with the pinned uv re-locks and verifies"
_out="$(_run "${_env_new}" "${_lock}" "${_fake}" --check 2>&1)"; _rc=$?
t_assert_eq 1 "${_rc}" "a stale lock makes --check exit 1"
t_assert_contains "${_out}" "flet lock: STALE, names flet-cli ${_cur}, FLET_BUILD_VERSION is 1.3.0" "the stale lock names both versions"
_out="$(_run "${_env_new}" "${_lock}" "${_fake}" --write 2>&1)"; _rc=$?
t_assert_eq 0 "${_rc}" "the pinned uv re-locks the stale lock"
t_assert_contains "${_out}" "re-locked flet-cli ${_cur} -> 1.3.0 with uv 0.14.0, 38 entries" "the write names the versions, the uv and the entry count"
t_assert_eq "" "$(cmp -s "${_lock}" "${_w}/relocked.txt" || echo differs)" "the lock is the verified output"
t_assert_contains "$(cat "${_log}")" "argv: pip compile --generate-hashes --universal --python-version 3.15 --no-header --no-annotate" "uv compiles with the pinned options and Python's minor"
t_assert_contains "$(cat "${_log}")" "flet-cli==1.3.0" "the input names the new flet-cli"
_out="$(_run "${_env_new}" "${_lock}" "${_fake}" --write 2>&1)"; _rc=$?
t_assert_eq 0 "${_rc}" "a second --write finds the lock current"
t_assert_contains "${_out}" "flet lock: current, flet-cli 1.3.0" "after a write the lock is current"

t_case "a uv other than the pinned one is refused before any lock is written"
export FAKE_UV_VERSION=0.13.5
_write_over_original
t_assert_eq 2 "${_rc}" "a wrong uv exits 2"
t_assert_contains "${_out}" "refusing: ${_fake} is uv 0.13.5, FLET_LOCK_UV_VERSION pins 0.14.0" "the refusal names both uv versions"
t_assert_eq "" "$(cmp -s "${_lock}" "${_w}/original.txt" || echo changed)" "the committed lock is untouched"
export FAKE_UV_VERSION=0.14.0

t_case "a relocked file with comment lines or unhashed entries is refused and the lock is kept"
_bad="${_w}/bad.txt"
{ echo "# uv pip compile"; cat "${_w}/relocked.txt"; } > "${_bad}"
export FAKE_LOCK="${_bad}"
_write_over_original
t_assert_eq 1 "${_rc}" "a file with comment lines exits 1"
t_assert_contains "${_out}" "the lock carries comment lines" "the refusal names the comment lines"
t_assert_eq "" "$(cmp -s "${_lock}" "${_w}/original.txt" || echo changed)" "the lock is kept"
grep -v -- '--hash=' "${_w}/relocked.txt" | sed 's/ \\$//' > "${_bad}"
export FAKE_LOCK="${_bad}"
_out="$(_run "${_env_new}" "${_lock}" "${_fake}" --write 2>&1)"; _rc=$?
t_assert_eq 1 "${_rc}" "a file without hashes exits 1"
t_assert_contains "${_out}" "entries without a hash" "the refusal names the unhashed entries"
export FAKE_LOCK="${_w}/relocked.txt"

t_summary
