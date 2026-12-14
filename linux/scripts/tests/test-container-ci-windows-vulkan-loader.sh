#!/usr/bin/env bash
# The arm64 run job's opt-in Vulkan loader, read from the YAML; NOT covered: a windows-11-arm run, the download, a product that then starts.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/workflow-lane-fixture.sh
source "${TESTS_DIR}/workflow-lane-fixture.sh"
workflow_lane_fixture_init .github/workflows/container-ci-windows.yml build run-arm64 "${PREFLIGHT_PYTHON:-python3}" || exit 1

# Block scalars stay opaque to the loader, so the sparse paths and the run body are read from the raw step text.
_loader_contract() {
  workflow_require_queries \
    '[V.value(V.value(inputs,"vulkan-loader"),k) for k in ("type","default","required")] == ["boolean","false","false"]' \
    'any(V.value(s,"name") == "Get the Vulkan loader installer from the hub" and V.value(s,"if") == "${{ inputs.vulkan-loader }}" and str(V.value(s,"uses")).startswith("actions/checkout@") and [V.value(V.value(s,"with"),k) for k in ("repository","ref","path","persist-credentials")] == ["Kataglyphis/ANTfrastructure","develop","antfrastructure-tools","false"] for s in steps)' \
    'all("\n            " + p + "\n" in raw.split("- name: Get the Vulkan loader installer from the hub\n", 1)[1].split("- name: ", 1)[0] for p in ("windows/scripts/host","windows/scripts/modules","linux/scripts/01-core"))' \
    'any(V.value(s,"name") == "Install the Vulkan loader" and V.value(s,"if") == "${{ inputs.vulkan-loader }}" and V.value(s,"shell") == "pwsh" for s in steps)' \
    '(lambda run: "$loader = & antfrastructure-tools/windows/scripts/host/Install-LavapipeHost.ps1 -Arch arm64 -LoaderOnly\n" in run and "Add-Content -LiteralPath $env:GITHUB_PATH -Value $loader.LoaderDir\n" in run and "${{" not in run)(raw.split("- name: Install the Vulkan loader\n", 1)[1].split("- name: ", 1)[0].split("run: |", 1)[1])' \
    '(lambda n: n.index("Get the Vulkan loader installer from the hub") < n.index("Install the Vulkan loader") < n.index("Run it natively") < n.index("Install the setup .exe natively") < n.index("Test it natively"))([V.value(s,"name") for s in steps])' \
    '"sdk.lunarg.com" not in raw and "VulkanRT-" not in raw'
}

_mutated_loader_contract() { LANE="$1" _loader_contract; }

t_case "an opted-in arm64 run job installs the hub's pinned loader before run-command and puts it on PATH"
t_assert_ok _loader_contract

t_case "the job calls a hub installer that has -LoaderOnly"
t_assert_grep "${ROOT}/windows/scripts/host/Install-LavapipeHost.ps1" '^    \[switch\]\$LoaderOnly$'

mkdir -p "${ROOT}/logs/code-quality"
work="$(t_mktemp -d "${ROOT}/logs/code-quality/vulkan-loader-workflow.XXXXXX")" || exit 1

t_case "a loader on by default, or one that installs lavapipe too, breaks the contract"
sed '/^      vulkan-loader:$/,/^      test-artifact-dir:$/s/default: false/default: true/' "${LANE}" > "${work}/default-on.yml"
t_assert_fails _mutated_loader_contract "${work}/default-on.yml"
sed 's/ -Arch arm64 -LoaderOnly$/ -Arch arm64/' "${LANE}" > "${work}/full-install.yml"
t_assert_fails _mutated_loader_contract "${work}/full-install.yml"

t_case "a loader that misses later steps, or a checkout without versions.env, breaks the contract"
sed '/Add-Content -LiteralPath \$env:GITHUB_PATH -Value \$loader.LoaderDir/d' "${LANE}" > "${work}/off-path.yml"
t_assert_fails _mutated_loader_contract "${work}/off-path.yml"
sed '/^            linux\/scripts\/01-core$/d' "${LANE}" > "${work}/no-pins.yml"
t_assert_fails _mutated_loader_contract "${work}/no-pins.yml"

t_case "a loader installed after run-command, or a copied LunarG URL, breaks the contract"
awk '/^      # GITHUB_PATH reaches every later step/ { cut = 1 } /^      - name: Run it natively$/ { cut = 0 }
  cut { held = held $0 "\n"; next } /^      # NSIS has no arm64 stub/ { printf "%s", held } { print }' "${LANE}" > "${work}/late.yml"
t_assert_eq "$(wc -l < "${LANE}")" "$(wc -l < "${work}/late.yml")" "the step moves, nothing is lost"
t_assert_fails cmp -s "${LANE}" "${work}/late.yml"
t_assert_fails _mutated_loader_contract "${work}/late.yml"
{ cat "${LANE}"; printf '# https://sdk.lunarg.com/sdk/download\n'; } > "${work}/copied-url.yml"
t_assert_fails _mutated_loader_contract "${work}/copied-url.yml"

t_summary
