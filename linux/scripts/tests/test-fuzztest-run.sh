#!/usr/bin/env bash
# Tests for fuzztest-run.sh against a stub suite: arguments, the per-target corpus, minimising, and a finding failing the run.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
RUNNER="${TESTS_DIR}/../fuzztest-run.sh"

WORK="$(t_mktemp -d)"
# <dir> <suite> <targets...>: a suite that lists the targets, fails STUB_FAIL, and keeps one input when minimising.
make_suite() {
  local dir="$1" suite="$2"; shift 2
  mkdir -p "${dir}"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'targets=(%s)\n' "$*"
    cat <<'EOF'
case "$1" in
  --list_fuzz_tests) for t in "${targets[@]}"; do echo "[*] Fuzz test: ${t}"; done; exit 0 ;;
esac
target="${1#--fuzz=}"
if [ -n "${FUZZTEST_MINIMIZE_TESTSUITE_DIR:-}" ]; then
  first="$(find "${FUZZTEST_MINIMIZE_TESTSUITE_DIR}" -type f | sort | head -n 1)"
  [ -z "${first}" ] || cp "${first}" "${FUZZTEST_TESTSUITE_OUT_DIR}/"
  exit 0
fi
echo "${2:-}" > "${FUZZTEST_TESTSUITE_OUT_DIR}/${target}-a"
echo "${2:-}" > "${FUZZTEST_TESTSUITE_OUT_DIR}/${target}-b"
echo "${FUZZTEST_REPRODUCERS_OUT_DIR}" > "${FUZZTEST_TESTSUITE_OUT_DIR}/../reproducers-seen"
[ "${target}" != "${STUB_FAIL:-}" ]
EOF
  } > "${dir}/${suite}"
  chmod +x "${dir}/${suite}"
}
run() { (cd "${WORK}" && bash "${RUNNER}" --skip-build "$@"); }

t_case "a duration that is not <n>s, <n>m or <n>h is a usage error"
t_assert_rc 2 run --duration 3
t_assert_rc 2 run --duration 3d
t_assert_rc 2 run --duration ''

t_case "an unknown argument or a value-less option is a usage error"
t_assert_rc 2 run --bogus
t_assert_rc 2 run --suite

t_case "a missing suite fails and names the build directory"
out="$(run --build-dir nowhere 2>&1)"
t_assert_contains "${out}" "nowhere/fuzzTestSuite is missing"

t_case "a suite that lists no fuzz test fails: it was not built in fuzzing mode"
make_suite "${WORK}/empty" fuzzTestSuite
t_assert_rc 1 run --build-dir empty

t_case "every target runs for the duration into its own corpus directory, which is then minimised"
make_suite "${WORK}/build-fuzz" fuzzTestSuite A.One B.Two
out="$(run --duration 7s --corpus kept 2>&1)"
t_assert_contains "${out}" "2 targets, no finding"
t_assert_contains "${out}" "minimised: 2 -> 1 inputs"
t_assert_eq "1" "$(find "${WORK}/kept/A.One" -type f | wc -l | tr -d ' ')"
t_assert_eq "1" "$(find "${WORK}/kept/B.Two" -type f | wc -l | tr -d ' ')"
t_assert_eq "--fuzz_for=7s" "$(cat "${WORK}/kept/A.One/"*)"
t_assert_eq "${WORK}/logs/fuzz-reproducers" "$(cat "${WORK}/kept/reproducers-seen")"

t_case "a finding fails the run, names the target, and the other targets still run"
make_suite "${WORK}/other" mySuite A.One B.Two C.Three
out="$(cd "${WORK}" && STUB_FAIL=B.Two bash "${RUNNER}" --skip-build --build-dir other --suite mySuite --corpus c2 2>&1)"
rc=$?
t_assert_eq "1" "${rc}"
t_assert_contains "${out}" "::error title=Fuzzing found a failure::B.Two"
t_assert_eq "1" "$(find "${WORK}/c2/C.Three" -type f | wc -l | tr -d ' ')"

t_case "a caller's own FUZZTEST_REPRODUCERS_OUT_DIR wins"
make_suite "${WORK}/build-fuzz" fuzzTestSuite A.One
(cd "${WORK}" && FUZZTEST_REPRODUCERS_OUT_DIR=/elsewhere bash "${RUNNER}" --skip-build --corpus c3 >/dev/null 2>&1)
t_assert_eq "/elsewhere" "$(cat "${WORK}/c3/reproducers-seen")"

t_summary
