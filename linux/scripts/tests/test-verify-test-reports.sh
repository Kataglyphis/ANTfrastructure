#!/usr/bin/env bash
# A green test command must carry nonempty JUnit runs, measured coverage when given, and with --no-skips no skipped case.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CHECK="${TESTS_DIR}/../02-toolchain/python/verify-test-reports.py"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_junit="${_work}/junit.xml"
_coverage="${_work}/coverage.xml"

_run() { python3 -I "${CHECK}" --junit "${_junit}" --coverage "${_coverage}" "$@"; }
_good_junit() { printf '<testsuite tests="2" failures="0" errors="0"><testcase name="pass"/><testcase name="skip"><skipped/></testcase></testsuite>\n' > "${_junit}"; }
_good_coverage() { printf '<coverage lines-valid="10" lines-covered="7"/>\n' > "${_coverage}"; }

t_case "a real passing test and covered package lines satisfy the report contract"
_good_junit; _good_coverage
t_assert_eq 0 "$(t_rc _run --min-coverage 70)"
t_assert_contains "$(t_out _run)" "1 passed; package coverage 70.00%"

t_case "a report of another source tree names that tree"
t_assert_contains "$(t_out _run --label benchmarks)" "1 passed; benchmarks coverage 70.00%"

t_case "the caller's line coverage floor is enforced"
t_assert_eq 1 "$(t_rc _run --min-coverage 70.01)"
t_assert_contains "$(t_out _run --min-coverage 70.01)" "below the 70.01% floor"

t_case "an invalid coverage floor is a configuration error"
t_assert_eq 1 "$(t_rc _run --min-coverage 101)"
t_assert_eq 1 "$(t_rc _run --min-coverage nan)"

t_case "a missing, empty, or malformed JUnit report cannot pass"
rm -f "${_junit}"
t_assert_eq 1 "$(t_rc _run)"
printf '<testsuite tests="0"/>' > "${_junit}"
t_assert_eq 1 "$(t_rc _run)"
printf '<testsuite' > "${_junit}"
t_assert_eq 1 "$(t_rc _run)"

t_case "an all-skipped run is not a test verdict"
printf '<testsuite tests="1"><testcase name="skip"><skipped/></testcase></testsuite>\n' > "${_junit}"
t_assert_eq 1 "$(t_rc _run)"

t_case "a failing case or a JUnit failure count cannot pass"
printf '<testsuite tests="1"><testcase name="fail"><failure/></testcase></testsuite>\n' > "${_junit}"
t_assert_eq 1 "$(t_rc _run)"
printf '<testsuite tests="1" failures="1"><testcase name="pass"/></testsuite>\n' > "${_junit}"
t_assert_eq 1 "$(t_rc _run)"

t_case "an empty or wrong-target coverage report cannot pass"
_good_junit
rm -f "${_coverage}"
t_assert_eq 1 "$(t_rc _run)"
printf '<coverage lines-valid="0" lines-covered="0"/>\n' > "${_coverage}"
t_assert_eq 1 "$(t_rc _run)"
printf '<coverage lines-valid="10" lines-covered="0"/>\n' > "${_coverage}"
t_assert_eq 1 "$(t_rc _run)"

t_case "without --coverage only the reports are checked, and a floor then has nothing to read"
_good_junit
t_assert_eq 0 "$(t_rc python3 -I "${CHECK}" --junit "${_junit}")"
t_assert_eq "test report check: 1 passed" "$(t_out python3 -I "${CHECK}" --junit "${_junit}")"
t_assert_eq 1 "$(t_rc python3 -I "${CHECK}" --junit "${_junit}" --min-coverage 50)"
t_assert_contains "$(t_out python3 -I "${CHECK}" --junit "${_junit}" --min-coverage 50)" "--min-coverage needs --coverage"

t_case "every repeated report is read and counted, and a broken one fails the leg"
_second="${_work}/second.xml"
printf '<testsuites><testsuite tests="2" failures="0"><testcase classname="py" name="a"/><testcase classname="py" name="b"/></testsuite></testsuites>\n' > "${_second}"
t_assert_eq "test report check: 3 passed in 2 reports" "$(t_out python3 -I "${CHECK}" --junit "${_junit}" --junit "${_second}")"
printf '<testsuite tests="0"/>' > "${_second}"
t_assert_eq 1 "$(t_rc python3 -I "${CHECK}" --junit "${_junit}" --junit "${_second}")"
t_assert_eq 1 "$(t_rc python3 -I "${CHECK}" --junit "${_second}" --junit "${_junit}")"

t_case "--no-skips fails on a skipped case and names it, which the default lets pass"
t_assert_eq 1 "$(t_rc python3 -I "${CHECK}" --junit "${_junit}" --no-skips)"
t_assert_contains "$(t_out python3 -I "${CHECK}" --junit "${_junit}" --no-skips)" "skipped: ${_junit}: skip"
t_assert_contains "$(t_out python3 -I "${CHECK}" --junit "${_junit}" --no-skips)" "1 testcase(s) skipped under --no-skips"

t_case "--no-skips names the cases of a report that skipped every one, which also fails as empty"
printf '<testsuite tests="1"><testcase classname="T" name="T.Races"><skipped/></testcase></testsuite>\n' > "${_second}"
_out="$(t_out python3 -I "${CHECK}" --junit "${_junit}" --junit "${_second}" --no-skips)"
t_assert_contains "${_out}" "skipped: ${_second}: T.T.Races"
t_assert_contains "${_out}" "every test was skipped or failed"

t_case "--no-skips reads ctest's status attribute, which carries no skipped element"
for _status in notrun disabled Skipped; do
  printf '<testsuite tests="2" failures="0"><testcase classname="ctest" name="ok" status="run"/><testcase classname="ctest" name="gone" status="%s"/></testsuite>\n' "${_status}" > "${_second}"
  t_assert_eq 1 "$(t_rc python3 -I "${CHECK}" --junit "${_second}" --no-skips)"
  t_assert_contains "$(t_out python3 -I "${CHECK}" --junit "${_second}" --no-skips)" "skipped: ${_second}: ctest.gone"
done
t_assert_eq "test report check: 1 passed" "$(t_out python3 -I "${CHECK}" --junit "${_second}")"

t_case "a report with every case run passes --no-skips and says so"
_good_coverage
printf '<testsuite tests="1" failures="0"><testcase classname="ctest" name="ok" status="run"/></testsuite>\n' > "${_second}"
t_assert_eq "test report check: 1 passed, none skipped; package coverage 70.00% (minimum 0%)" \
  "$(t_out python3 -I "${CHECK}" --junit "${_second}" --coverage "${_coverage}" --no-skips)"

t_summary
