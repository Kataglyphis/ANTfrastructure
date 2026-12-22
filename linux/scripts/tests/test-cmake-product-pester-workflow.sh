#!/usr/bin/env bash
# The reusable Pester lane read from the YAML; NOT covered: a windows-2025 run, or what each suite then finds.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/workflow-lane-fixture.sh
source "${TESTS_DIR}/workflow-lane-fixture.sh"
workflow_lane_fixture_init .github/workflows/cmake-product-pester.yml pester pester "${PREFLIGHT_PYTHON:-python3}" || exit 1

# The checks a caller opts into, each step gated by its own input, in the order the lane runs them.
_lane_contract() {
  workflow_require_queries \
    '[V.value(V.value(inputs,n),"default") for n in ("suites","formatter-wiring","generated-artifacts","cmake-presets","pester-version","runs-on")] == ["scripts/windows/tests","false","false","false","","windows-2025"]' \
    '(lambda s: V.value(V.value(s,"with"),"submodules") == "true")(next(s for s in steps if V.value(s,"name") == "Check out"))' \
    '[V.value(s,"if") for s in steps[1:]] == ["${{ inputs.formatter-wiring }}", "${{ inputs.suites != '"''"' }}", "${{ inputs.generated-artifacts }}", "${{ inputs.cmake-presets }}"]' \
    'all(V.value(V.value(s,"with"),"version") == "${{ inputs.pester-version }}" for s in steps[2:])' \
    '[V.value(V.value(s,"with"),"path") for s in steps[2:]] == ["${{ inputs.suites }}", "third_party/ANTfrastructure/shared/windows/tests/Repo.GeneratedArtifacts.Tests.ps1", "third_party/ANTfrastructure/shared/windows/tests/CMakePresets.Integrity.Tests.ps1"]' \
    '"(Join-Path $PWD " in str(V.value(steps[1],"run"))' \
    '"\n      actions: " not in raw and "\n      contents: write" not in raw'
}

_mutated_lane_contract() { LANE="$1" _lane_contract; }

t_case "each opted-in check runs as its own gated step, every suite at the caller's Pester version"
t_assert_ok _lane_contract

t_case "the shared suites ship in the hub at the paths the lane runs"
for suite in Repo.GeneratedArtifacts.Tests.ps1 CMakePresets.Integrity.Tests.ps1 Test-CmakeUvProjectWiring.ps1; do
  t_assert_ok test -f "${ROOT}/shared/windows/tests/${suite}"
done

mkdir -p "${ROOT}/logs/code-quality"
work="$(t_mktemp -d "${ROOT}/logs/code-quality/cmake-product-pester.XXXXXX")" || exit 1

t_case "a check that always runs, a suite at another Pester, or a relative script path breaks the contract"
sed '/- name: Run the hub.s CMake presets suite/,/uses:/{/if: /d}' "${LANE}" > "${work}/ungated.yml"
t_assert_fails _mutated_lane_contract "${work}/ungated.yml"
sed '0,/version: \${{ inputs.pester-version }}/s//version: '"'"'6.2.0'"'"'/' "${LANE}" > "${work}/pinned.yml"
t_assert_fails _mutated_lane_contract "${work}/pinned.yml"
sed 's/-ScriptPath (Join-Path \$PWD /-ScriptPath (/' "${LANE}" > "${work}/relative.yml"
t_assert_fails _mutated_lane_contract "${work}/relative.yml"

t_summary
