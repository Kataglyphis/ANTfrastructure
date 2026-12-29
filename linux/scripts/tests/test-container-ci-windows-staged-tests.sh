#!/usr/bin/env bash
# The staged tests' upload on both arches, read from the YAML; NOT covered: a run of the lane, or the caller's jobs that download them.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/workflow-lane-fixture.sh
source "${TESTS_DIR}/workflow-lane-fixture.sh"
workflow_lane_fixture_init .github/workflows/container-ci-windows.yml build build "${PREFLIGHT_PYTHON:-python3}" || exit 1

_upload_contract() {
  workflow_require_queries \
    'any(V.value(s,"name") == "Upload the tests" and V.value(s,"if") == "${{ inputs.test-artifact-dir != '"''"' }}" and V.value(V.value(s,"with"),"name") == "${{ inputs.artifact-name }}-tests" and V.value(V.value(s,"with"),"if-no-files-found") == "error" for s in steps)'
}
_mutated_upload_contract() { LANE="$1" _upload_contract; }

t_case "a staged test directory is uploaded on amd64 and on arm64"
t_assert_ok _upload_contract

mkdir -p "${ROOT}/logs/code-quality"
work="$(t_mktemp -d "${ROOT}/logs/code-quality/staged-tests-workflow.XXXXXX")" || exit 1

t_case "an upload for one arch only, or one that may be empty, breaks the contract"
sed "s/if: \${{ inputs.test-artifact-dir != '' }}/if: \${{ inputs.target-arch == 'arm64' \&\& inputs.test-artifact-dir != '' }}/" "${LANE}" > "${work}/arm64-only.yml"
t_assert_fails cmp -s "${LANE}" "${work}/arm64-only.yml"
t_assert_fails _mutated_upload_contract "${work}/arm64-only.yml"
sed 's/if-no-files-found: error/if-no-files-found: warn/' "${LANE}" > "${work}/may-be-empty.yml"
t_assert_fails _mutated_upload_contract "${work}/may-be-empty.yml"

t_summary
