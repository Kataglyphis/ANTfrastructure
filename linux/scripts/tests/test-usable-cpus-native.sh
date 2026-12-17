#!/usr/bin/env bash
# shared/native/usable_cpus.hpp against every case of shared/contracts/usable-cpus.json and fake cgroup trees.
set -u
# test-deps: shared/native/usable_cpus.hpp
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
# shellcheck source=linux/scripts/tests/native-driver-fixture.sh
source "${TESTS_DIR}/native-driver-fixture.sh"
declare ROOT work
t_fixture_workspace_init work ROOT || exit 1

driver="${work}/usable-cpus-driver"
t_native_driver_compile c++17 "${ROOT}/shared/native/tests/usable_cpus_test.cpp" "${driver}"

# One tab-separated line a case, so the driver needs no JSON reader; a new contract case runs without an edit here.
"${PREFLIGHT_PYTHON:-python3}" -I - "${ROOT}/shared/contracts/usable-cpus.json" >"${work}/cases.tsv" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as contract:
    cases = json.load(contract)["cases"]
for case in cases:
    levels = ["-" if text is None else text for text in case["cpu_max"]]
    print("\t".join([case["name"], str(case["affinity"]), str(case["expect"]["usable"]), *levels]))
PY

t_case 'every contract case gives its usable count'
t_assert_rc 0 "${driver}" contract <"${work}/cases.tsv"

scenario() { t_native_scenario "${driver}" "$1"; }

t_case 'the walk reads from the own cgroup up to the root'
t_assert_rc 0 scenario walk
t_case 'a cgroup outside the namespace reads only its root'
t_assert_rc 0 scenario outside
t_case 'no cgroup v2 line and no proc file read nothing'
t_assert_rc 0 scenario v1
t_case 'a zero period or a malformed text sets no limit'
t_assert_rc 0 scenario malformed
t_case 'the running process has at least one usable CPU'
t_assert_rc 0 scenario self

t_summary
