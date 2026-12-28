#requires -Version 7.0
# One-time win-1 OpenSSH setup: DefaultShell + ACL fix. Run via SSH.
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
Import-Module (Join-Path $repoRoot 'windows/scripts/modules/WindowsStevedoreDelegation.Security.psm1') -ErrorAction Stop
$layout = Get-DelegatedMaintenanceLayout
# OpenSSH needs a stable protected pwsh 7; a versioned MSIX path can disappear after an update.
$shell = Join-Path $layout.Root 'runtime\pwsh.exe'
if (-not (Test-Path -LiteralPath $shell)) {
    throw "Protected pwsh 7 runtime is missing at $shell; install the delegated maintenance runtime first"
}
Assert-DelegatedMaintenancePath $shell -Trusted
Assert-DelegatedMaintenanceRuntimeReady $layout.Root
if (-not (Test-Path 'HKLM:\SOFTWARE\OpenSSH')) { New-Item -Path 'HKLM:\SOFTWARE\OpenSSH' -Force | Out-Null }
Set-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -Value $shell
Write-Output "DefaultShell = $shell"

# Correct ACL on the administrators_authorized_keys (SIDs, locale-independent).
$file = "$env:ProgramData\ssh\administrators_authorized_keys"
if (Test-Path $file) {
    icacls $file /inheritance:r /grant '*S-1-5-32-544:F' /grant '*S-1-5-18:F'
} else {
    Write-Output "WARN: $file not found"
}

# Sanity: sshd_config must reference the administrators file.
$cfg = Get-Content "$env:ProgramData\ssh\sshd_config" -Raw
if ($cfg -notmatch 'administrators_authorized_keys') {
    Write-Output 'WARN: administrators_authorized_keys not configured in sshd_config'
}
Write-Output 'DONE'
