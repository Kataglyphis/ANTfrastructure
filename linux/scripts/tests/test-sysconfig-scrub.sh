#!/usr/bin/env bash
# Fake sysconfig trees cover the scrub and the gate, not a real CPython install; the call site is checked by grep, not by a build.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/../02-toolchain/python/sysconfig-scrub.sh"

W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT
L="${W}/lib/python3.15"

make_dirty_tree() {
  rm -rf "${L}"
  mkdir -p "${L}/config-3.15-x86_64-linux-gnu" "${L}/__pycache__"
  cat > "${L}/_sysconfigdata__linux_x86_64-linux-gnu.py" <<'PY'
build_time_vars = {
    'BINDIR': '/home/u/.cache/kataglyphis/sccache-gaps-scratch/prefix/bin',
    'CC': 'sccache gcc',
    'CXX': '/usr/bin/g++',
    'LDSHARED': 'sccache gcc -shared',
    'LIBPYTHON': '',
    'LINKCC': '/usr/bin/sccache gcc',
}
PY
  printf '%s\n' '{"CC": "sccache gcc", "CXX": "/usr/bin/g++", "LIBPYTHON": "", "LINKCC": "/usr/bin/sccache gcc"}' > "${L}/_sysconfig_vars__linux_x86_64-linux-gnu.json"
  printf 'CC=\t\tsccache gcc\nLDSHARED=\t$(CC) -shared\nLIBPYTHON=\nSTATIC_LIBPYTHON=\t0\nCXX=\t\t/usr/bin/g++\n' > "${L}/config-3.15-x86_64-linux-gnu/Makefile"
  printf 'stale\0sccache gcc\0' > "${L}/__pycache__/_sysconfigdata__linux_x86_64-linux-gnu.cpython-315.pyc"
}

# Prints pass or fail for the gate on one tree.
gate_verdict() {
  if python_verify_sysconfig_clean "$1" 2>/dev/null; then printf 'pass\n'; else printf 'fail\n'; fi
}

t_case "the gate follows the scrub: dirty fails, text alone fails, scrubbed passes, empty fails"
make_dirty_tree
t_assert_eq fail "$(gate_verdict "${L}")" "a dirty tree fails the gate"
rm -f "${L}"/__pycache__/*.pyc
t_assert_eq fail "$(gate_verdict "${L}")" "the text files alone fail the gate"
python_scrub_sysconfig_cache "${L}"
t_assert_eq pass "$(gate_verdict "${L}")" "a scrubbed tree passes the gate"
mkdir -p "${W}/empty/lib"
t_assert_eq fail "$(gate_verdict "${W}/empty/lib")" "a tree with no sysconfig fails the gate"

t_case "a LIBPYTHON that is not empty fails the gate, whichever of the three files says it, and is named with its value"
for _spot in "_sysconfigdata__linux_x86_64-linux-gnu.py|'LIBPYTHON': '" '_sysconfig_vars__linux_x86_64-linux-gnu.json|"LIBPYTHON": "' \
  'config-3.15-x86_64-linux-gnu/Makefile|LIBPYTHON='; do
  make_dirty_tree
  python_scrub_sysconfig_cache "${L}"
  sed -i -E -e "s#(^|[^_])(${_spot#*|})#\1\2-lpython3.15#" "${L}/${_spot%%|*}"
  t_assert_eq fail "$(gate_verdict "${L}")" "${_spot%%|*}"
  t_assert_eq "ERROR: ${L}/${_spot%%|*} links libpython into everything built against it: ${_spot#*|}-lpython3.15" \
    "$(python_verify_sysconfig_clean "${L}" 2>&1)"
done

t_case "the scrub restores the compiler and leaves CXX and a scratch path alone"
make_dirty_tree
python_scrub_sysconfig_cache "${L}"
py="$(cat "${L}/_sysconfigdata__linux_x86_64-linux-gnu.py")"
t_assert_contains "${py}" "'CC': 'gcc'," "CC loses its launcher"
t_assert_contains "${py}" "'LDSHARED': 'gcc -shared'," "LDSHARED loses its launcher"
t_assert_contains "${py}" "'LINKCC': 'gcc'," "a path-form launcher is stripped too"
t_assert_contains "${py}" "'CXX': '/usr/bin/g++'," "CXX is not cache-prefixed and must not change"
t_assert_contains "${py}" "sccache-gaps-scratch/prefix/bin" "a path that only contains the name is not a launcher"
js="$(cat "${L}/_sysconfig_vars__linux_x86_64-linux-gnu.json")"
t_assert_contains "${js}" '"CC": "gcc"' "the JSON twin is scrubbed"
mk="$(cat "${L}/config-3.15-x86_64-linux-gnu/Makefile")"
t_assert_contains "${mk}" $'CC=\t\tgcc' "the config Makefile is scrubbed"
t_assert_eq 0 "$(find "${L}/__pycache__" -name '*.pyc' | wc -l | tr -d ' ')" "stale bytecode of the sysconfig module is removed"

t_case "build_python.sh sources the helper and runs scrub, then gate, after make altinstall"
BP="${TESTS_DIR}/../02-toolchain/python/build_python.sh"
t_assert_eq 1 "$([ "$(grep -cF '${SCRIPT_DIR}/sysconfig-scrub.sh' "${BP}")" -ge 1 ] && echo 1 || echo 0)" "the helper is sourced from the repo layout too"
# The native body only: the cross path and a comment name the same calls.
NATIVE="$(sed -n '/^python_build_native_variant() {/,/^}/p' "${BP}")"
alt="$(printf '%s\n' "${NATIVE}" | grep -nxF '  make altinstall' | head -n 1 | cut -d: -f1)"
scrub="$(printf '%s\n' "${NATIVE}" | grep -nF 'python_scrub_sysconfig_cache "${PY_PREFIX}' | head -n 1 | cut -d: -f1)"
gate="$(printf '%s\n' "${NATIVE}" | grep -nF 'python_verify_sysconfig_clean "${PY_PREFIX}' | head -n 1 | cut -d: -f1)"
t_assert_eq 1 "$([ -n "${alt}" ] && [ -n "${scrub}" ] && [ -n "${gate}" ] && [ "${alt}" -lt "${scrub}" ] && [ "${scrub}" -lt "${gate}" ] && echo 1 || echo 0)" "scrub and gate follow make altinstall in the native body"

t_summary
