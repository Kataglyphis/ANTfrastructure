#!/usr/bin/env bash
# Who installs a consumer's MSI and setup, read from the YAML; NOT covered: a runner, an installer, the script itself (its Pester suite does).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/workflow-lane-fixture.sh
source "${TESTS_DIR}/workflow-lane-fixture.sh"
workflow_lane_fixture_init .github/workflows/container-ci-windows.yml build build "${PREFLIGHT_PYTHON:-python3}" || exit 1

# _install_step <job> <step> <python over s, the step>: true in that job.
_install_step() {
  _WORKFLOW_FOCUS_JOB="$1" workflow_require_queries "(lambda s: $3)(next(s for s in steps if V.value(s,\"name\") == \"$2\"))"
}

_host_contract() {
  _install_step build "Install the packages on the host" \
    'V.value(s,"if") == "${{ inputs.target-arch == '"'amd64'"' && inputs.installed-run-command != '"''"' }}" and [V.value(V.value(s,"env"),k) for k in ("PACKAGES","INSTALLED_RUN_COMMAND")] == ["${{ inputs.artifact-dir }}/packages","${{ inputs.installed-run-command }}"]' || return 1
  workflow_require_queries '"          ./third_party/ANTfrastructure/windows/scripts/build/Test-InstalledPackages.ps1 -Path $env:PACKAGES -Arch amd64 -Command $env:INSTALLED_RUN_COMMAND @upgrade" in run_blocks("build").splitlines()' || return 1
  workflow_require_queries '(lambda n: n.index("Build in the container") < n.index("Install the packages on the host") < n.index("Upload the product"))([V.value(s,"name") for s in steps])'
}

_device_contract() {
  _install_step run-arm64 "Install the packages natively" 'V.value(s,"if") is None and V.value(s,"working-directory") == "product" and V.value(V.value(s,"env"),"INSTALLED_RUN_COMMAND") == "${{ inputs.installed-run-command }}"' || return 1
  grep -qF "antfrastructure-tools/windows/scripts/build/Test-InstalledPackages.ps1') -Path packages -Arch arm64 -Command \$env:INSTALLED_RUN_COMMAND" "${LANE}"
}

# On request only: the released MSI is the caller's own, and an older pin gets no parameter that it does not know.
_upgrade_contract() {
  local release='V.value(V.value(s,"env"),"UPGRADE_FROM") == "${{ inputs.upgrade-released-msi && github.repository || '"''"' }}"'
  _install_step build "Install the packages on the host" "${release}" || return 1
  _install_step run-arm64 "Install the packages natively" "${release}" || return 1
  workflow_require_queries '"          $upgrade = if ($env:UPGRADE_FROM) { @{ UpgradeFrom = $env:UPGRADE_FROM } } else { @{} }" in run_blocks("build").splitlines()' || return 1
  grep -qF -- "-Arch arm64 -Command \$env:INSTALLED_RUN_COMMAND -UpgradeFrom \$env:UPGRADE_FROM" "${LANE}"
}

_with_lane() { LANE="$1" "$2"; }

t_case "an amd64 product's installers run on the host only for a caller that names a command, and before the upload"
t_assert_ok _host_contract

t_case "an arm64 product's installers always run on the device"
t_assert_ok _device_contract

t_case "a caller that asks for it has the MSI of its latest release upgraded"
t_assert_ok _upgrade_contract

t_case "run-command and the installed command both have Assert-InstalledProgram"
t_assert_eq 1 "$(grep -c "Import-Module .*antfrastructure-tools/windows/scripts/modules/WindowsPackageInstall.Common.psm1" "${LANE}")"
t_assert_grep "${ROOT}/windows/scripts/build/Test-InstalledPackages.ps1" "^Import-Module .*WindowsPackageInstall\.Common\.psm1"

mkdir -p "${ROOT}/logs/code-quality"
work="$(t_mktemp -d "${ROOT}/logs/code-quality/installed-packages-workflow.XXXXXX")" || exit 1

t_case "a host step for every caller, a device step for some, or an upgrade nobody asked for breaks the contract"
sed "s/ && inputs.installed-run-command != ''//" "${LANE}" > "${work}/every-caller.yml"
t_assert_fails _with_lane "${work}/every-caller.yml" _host_contract
sed "/- name: Install the packages natively/a\\        if: \${{ inputs.installed-run-command != '' }}" "${LANE}" > "${work}/some-devices.yml"
t_assert_fails _with_lane "${work}/some-devices.yml" _device_contract
sed "s/inputs.upgrade-released-msi && //" "${LANE}" > "${work}/every-upgrade.yml"
t_assert_fails _with_lane "${work}/every-upgrade.yml" _upgrade_contract

t_summary
