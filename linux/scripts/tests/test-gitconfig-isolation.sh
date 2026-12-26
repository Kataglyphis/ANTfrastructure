#!/usr/bin/env bash
# No test run may grow the host's global git config; see docs/cross-build-verification.md#the-linuxscriptstests-suites
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/02-toolchain/python/free-threaded-wheel.py
{ read -r REPO_ROOT; read -r _work; } < <(t_suite_init)
FAKE_HOME="${_work}/home"
mkdir -p "${FAKE_HOME}"
printf '[user]\n\tname = sentinel\n' > "${FAKE_HOME}/.gitconfig"
cp "${FAKE_HOME}/.gitconfig" "${_work}/gitconfig.before"

# _as_host <cmd...>: the command as a host shell runs it, its global config the fake HOME's file.
_as_host() { env -u GIT_CONFIG_GLOBAL HOME="${FAKE_HOME}" "$@"; }
_home_untouched() { t_assert_ok cmp -s "${_work}/gitconfig.before" "${FAKE_HOME}/.gitconfig"; }

t_case "the fake HOME is live: a bare git config --global writes it, so the cases below can see a leak"
_as_host bash -c 'git config --global --add safe.directory /probe' >/dev/null 2>&1
t_assert_eq "/probe" "$(git config --file "${FAKE_HOME}/.gitconfig" --get-all safe.directory)"
cp "${_work}/gitconfig.before" "${FAKE_HOME}/.gitconfig"

t_case "a suite sourcing the harness writes its global config to a private file, and git starts no background maintenance"
cat > "${_work}/test-fixture.sh" <<EOF
source "${TESTS_DIR}/test-harness.sh"
t_case leak
t_assert_ok git config --global --add safe.directory /fixture/ws
t_assert_eq /fixture/ws "\$(git config --global --get-all safe.directory)"
t_assert_eq false "\$(git config --get maintenance.auto)"
t_summary
EOF
_out="$(_as_host bash "${_work}/test-fixture.sh" 2>&1)"
t_assert_contains "${_out}" "3 assertion(s) passed"
_home_untouched

t_case "run-tests.sh hands a suite that skips the harness its own global config, without background maintenance"
mkdir -p "${_work}/rt/scripts/tests"
cp "${TESTS_DIR}/run-tests.sh" "${_work}/rt/scripts/tests/"
cp "${TESTS_DIR}/../lib-ordered-jobs.sh" "${_work}/rt/scripts/"
printf '%s\n' 'git config --global --add safe.directory /fixture/plain || exit 1' \
  '[ "$(git config --get maintenance.auto)" = false ] || exit 1' \
  'printf "  1 assertion(s) passed\n"' > "${_work}/rt/scripts/tests/test-plain.sh"
_out="$(_as_host env TMPDIR="${_work}" RUN_TESTS_JOBS=1 bash "${_work}/rt/scripts/tests/run-tests.sh" 2>&1)"
t_assert_contains "${_out}" "All linux script test suites passed (1 suites, 1 assertions)"
_home_untouched

t_case "a directory the host trusts stays trusted in both private configs, so a mounted checkout still answers"
git config --file "${FAKE_HOME}/.gitconfig" --add safe.directory /mounted/checkout
cp "${FAKE_HOME}/.gitconfig" "${_work}/gitconfig.trusting"
_probe='git config --global --get-all safe.directory'
t_assert_eq /mounted/checkout "$(_as_host bash -c "source '${TESTS_DIR}/test-harness.sh'; ${_probe}")"
printf '%s\n' "[ \"\$(${_probe})\" = /mounted/checkout ] || exit 1" 'printf "  1 assertion(s) passed\n"' > "${_work}/rt/scripts/tests/test-plain.sh"
_out="$(_as_host env TMPDIR="${_work}" RUN_TESTS_JOBS=1 bash "${_work}/rt/scripts/tests/run-tests.sh" 2>&1)"
t_assert_contains "${_out}" "All linux script test suites passed (1 suites, 1 assertions)"
t_assert_ok cmp -s "${_work}/gitconfig.trusting" "${FAKE_HOME}/.gitconfig"
cp "${_work}/gitconfig.before" "${FAKE_HOME}/.gitconfig"

t_case "verify_mutations.py runs a recipe's test with its own global config"
_out="$(unset GIT_CONFIG_GLOBAL; export HOME="${FAKE_HOME}" PYTHONPATH="${REPO_ROOT}/docs/scripts"
  t_gate_probe "${REPO_ROOT}/docs/scripts/verify_mutations.py" <<PY 2>&1
rc, timed_out, out = g._run_test("git config --global --add safe.directory /fixture/mutant", "${_work}", 60)
print(f"rc={rc} timed_out={timed_out} {out.strip()}")
PY
)"
t_assert_contains "${_out}" "rc=0 timed_out=False"
_home_untouched

t_case "the suites that leaked leave the host's global config untouched"
for _suite in test-python-static-analysis.sh test-wheel-smoke.sh; do
  _out="$(_as_host env TMPDIR="${_work}" bash "${TESTS_DIR}/${_suite}" 2>&1)"
  t_assert_contains "${_out}" "assertion(s) passed" "${_suite}: ${_out: -400}"
  _home_untouched
done

t_summary
