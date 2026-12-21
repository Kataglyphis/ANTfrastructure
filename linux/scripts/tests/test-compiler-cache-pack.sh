#!/usr/bin/env bash
# compiler-cache-pack's pack.sh and pack.py on made-up entries, and that all three callers use it; not covered: actions/cache and a real sccache.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
GITHUB="${TESTS_DIR}/../../../.github"
PACK="${GITHUB}/actions/compiler-cache-pack/pack.sh"
STREAM=compiler-cache.tar.zst
PY="${PREFLIGHT_PYTHON:-python3}"
declare out rc
_run() { out="$(PACK_PYTHON="${PACK_PYTHON:-${PY}}" bash "${PACK}" "$@" 2>&1)"; rc=$?; }
# <dir> <copies>: files of 1 MB; copies of one random block shrink in a stream, and 0 copies means every file is its own.
_fill() {
  mkdir -p "$1"
  "${PY}" - "$1" "$2" <<'PY'
import pathlib
import random
import sys

for index in range(8):
    seed = 7 if int(sys.argv[2]) else index
    pathlib.Path(sys.argv[1], f"f{index}").write_bytes(random.Random(seed).randbytes(1 << 20))
PY
}
_sums() { (cd "$1" && find . -type f -exec sha256sum {} + | sort); }

t_case "pack.py keeps every entry and refuses a damaged stream"
_out="$("${PY}" "${TESTS_DIR}/compiler_cache_pack_tests.py" 2>&1)"
t_assert_eq 0 "$?" "${_out}"

t_case "a cache that shrinks is swapped for one stream, and comes back"
_fill "${_work}/a" 1
before="$(_sums "${_work}/a")"
_run pack "${_work}/a"
t_assert_eq "0 ${STREAM}" "${rc} $(ls -A "${_work}/a")" "${out}"
_run unpack "${_work}/a"
t_assert_eq "0 ${before}" "${rc} $(_sums "${_work}/a")" "${out}"
t_assert_eq "" "$(find "${_work}" -name "*${STREAM}")" "no stream is left behind"

t_case "a cache that hardly shrinks is saved as it is"
_fill "${_work}/b" 0
before="$(_sums "${_work}/b")"
_run pack "${_work}/b"
t_assert_eq "0 ${before}" "${rc} $(_sums "${_work}/b")"
t_assert_contains "${out}" "too little to pay for the unpacking"

t_case "an unpacked, an empty and a missing cache are left alone"
_run unpack "${_work}/b"
t_assert_eq "0 ${before}" "${rc} $(_sums "${_work}/b")"
mkdir "${_work}/empty"
_run pack "${_work}/empty"
t_assert_eq "0 " "${rc} $(ls -A "${_work}/empty")"
_run pack "${_work}/missing"
t_assert_eq 0 "${rc}"

t_case "a damaged stream leaves an empty cache and a green step"
mkdir "${_work}/c"
echo damaged > "${_work}/c/${STREAM}"
_run unpack "${_work}/c"
t_assert_eq "0 " "${rc} $(ls -A "${_work}/c")"
t_assert_contains "${out}" "::warning::could not unpack"

t_case "without zstd in Python, pack saves the cache as it is"
mkdir "${_work}/bin"
printf '#!/bin/sh\nexit 1\n' > "${_work}/bin/python"
chmod +x "${_work}/bin/python"
PATH="${_work}/bin:${PATH}" PACK_PYTHON="${_work}/bin/python" _run pack "${_work}/b"
t_assert_eq "0 ${before}" "${rc} $(_sums "${_work}/b")"
t_assert_contains "${out}" "no Python 3.14 here"

t_case "every lane unpacks after its restore and packs before its save"
# <file> <first> <second>: ok when both patterns match and the first comes first.
_before() { awk -v a="$2" -v b="$3" 'index($0, a) && !x { x = NR } index($0, b) { y = NR } END { print (x && y && x < y) ? "ok" : "wrong order" }' "$1"; }
restore="${GITHUB}/actions/compiler-cache-restore/action.yml"
save="${GITHUB}/actions/compiler-cache-save/action.yml"
windows="${GITHUB}/workflows/container-ci-windows.yml"
t_assert_eq ok "$(_before "${restore}" "actions/cache/restore@" 'pack.sh" unpack')"
t_assert_eq ok "$(_before "${restore}" 'pack.sh" unpack' "chmod -R a+rwX")"
t_assert_eq ok "$(_before "${save}" 'pack.sh" pack' "actions/cache/save@")"
t_assert_eq ok "$(_before "${windows}" "actions/cache/restore@" "mode: unpack")"
t_assert_eq ok "$(_before "${windows}" "mode: pack" "actions/cache/save@")"

t_summary
