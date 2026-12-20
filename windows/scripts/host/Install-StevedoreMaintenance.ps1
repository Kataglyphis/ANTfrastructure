#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
[CmdletBinding()]
param(
    [switch]$Apply,
    # Archive an existing installation first, so one elevated command upgrades it.
    [switch]$Replace,
    # Optional reviewed identities; -Replace without this parameter clears an earlier plan.
    [string]$OneShotPlanPath = '',
    [string]$ReaderSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
    [string]$ExpectedBundleSha256 = '',
    [string]$StoreRoot = (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'buildkitd')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$scriptRoot = Split-Path $PSScriptRoot -Parent
foreach ($moduleFile in @('WindowsHostMaintenance.Common.psm1', 'WindowsStevedoreDelegation.Security.psm1', 'WindowsStevedoreDelegation.Task.psm1')) {
    Import-Module (Join-Path $scriptRoot "modules\$moduleFile") -ErrorAction Stop
}

function Get-InstallSourceFile {
    param([string]$ScriptRoot)
    foreach ($payload in Get-DelegatedMaintenancePayload) {
        $relative = if ($payload -like 'modules\*') { $payload } else { Join-Path 'host' $payload }
        $source = Join-Path $ScriptRoot $relative
        Assert-DelegatedMaintenancePath $source
        [pscustomobject]@{ path = $payload; source = $source; sha256 = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant() }
    }
}

function Get-InstallOneShotFile {
    param([string]$Path)
    if (-not $Path) { return }
    $source = [IO.Path]::GetFullPath($Path)
    Assert-DelegatedMaintenancePath $source
    $identities = @(Read-DelegatedMaintenanceOneShotPlan $source)
    if (-not $identities.Count) { throw 'One-shot plan is empty.' }
    [pscustomobject]@{ path = 'one-shot-images.json'; source = $source; identities = $identities
        sha256 = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant() }
}

function Get-InstallBundleSha {
    param([object[]]$Files)
    $bundle = (@($Files | ForEach-Object { "$($_.path) $($_.sha256)" }) -join "`n")
    return ConvertTo-HostSha256Hex $bundle
}

function New-InstallManifest {
    param([string]$ReaderSid, [string]$StoreRoot, [string]$BundleSha, [object[]]$OneShotIdentities, [object[]]$InstalledFiles, [object[]]$Tools)
    return [ordered]@{ schema = 3; installed_utc = [datetime]::UtcNow.ToString('o'); reader_sid = $ReaderSid;
        keep_gib = 150; namespace = 'buildkit'; buildkit = 'npipe:////./pipe/buildkitd'; containerd = '\\.\pipe\containerd-containerd';
        store_root = $StoreRoot; one_shot = $OneShotIdentities; source_bundle_sha256 = $BundleSha; files = $InstalledFiles; tools = $Tools }
}

function Get-InstallTool {
    param([string]$ToolsRoot)
    foreach ($name in @('buildctl.exe', 'nerdctl.exe')) {
        $path = Join-Path $ToolsRoot $name
        Assert-DelegatedMaintenancePath $path -Trusted
        [pscustomobject]@{ name = $name; path = $path; sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
    }
}

function Get-InstallCarryOver {
    param($Layout, [bool]$Replace, [Collections.IDictionary]$Bound)
    $path = Join-Path $Layout.Root 'installed.json'
    $carried = [ordered]@{}
    if (-not $Replace -or -not (Test-Path -LiteralPath $path)) { return $carried }
    Assert-DelegatedMaintenancePath $path -Trusted
    $previous = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop
    foreach ($pair in @(@('ReaderSid', 'reader_sid'), @('StoreRoot', 'store_root'))) {
        if ($Bound.ContainsKey($pair[0]) -or -not $previous.PSObject.Properties[$pair[1]]) { continue }
        $carried[$pair[0]] = [string]$previous.($pair[1])
    }
    return $carried
}

function Get-InstallRuntimeFile {
    foreach ($file in Get-DelegatedMaintenanceRuntimeFiles) {
        Assert-DelegatedMaintenancePath $file.FullName -Trusted
        $relative = Join-Path 'runtime' ([IO.Path]::GetRelativePath($PSHOME, $file.FullName))
        [pscustomobject]@{ path = $relative; source = $file.FullName; sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
    }
}

function Get-InstallPreview {
    param($Layout, [string]$BundleSha, [string]$ReaderSid, [string]$StoreRoot, [string[]]$CarriedOver, [bool]$Replace,
        [int]$OneShotCount, [string]$OneShotSha256)
    $existing = Test-Path -LiteralPath $Layout.Root
    [ordered]@{ state = 'preview-not-installed'; bundle_sha256 = $BundleSha; reader_sid = $ReaderSid; store_root = $StoreRoot; carried_over = $CarriedOver
        root = $Layout.Root; existing = $existing; one_shot_images = $OneShotCount; one_shot_sha256 = $OneShotSha256
        replaces_existing = ($Replace -and $existing); keep_gib = 150
        ladder = 'exact one-shot identities first; leftovers and unused regular cache always; media branches only below the target'
        image_policy = 'seven media branch families; Final/Torch/merged Media/SDK/TensorRT/toolchain/base/handoffs and unrelated tags protected'
        container_policy = 'stopped and explicitly disposable, or stopped BuildKit build-step leftovers'
        husk_policy = 'renamed stores older than 7 days, owned by SYSTEM or Administrators, without named volumes, deleted without following links'
        timers = $false; images_removed = 0; containers_removed = 0 }
}

function Initialize-InstallTarget {
    param($Layout, [bool]$Replace)
    Assert-DelegatedMaintenanceAdministrator 'One-time installation requires an actual Administrator PowerShell 7.'
    if ($Replace -and (Test-Path -LiteralPath $Layout.Root)) { $null = Revoke-DelegatedMaintenance -Apply }
    if (Test-Path -LiteralPath $Layout.Root) { throw 'Installation already exists; re-run with -Replace to archive it and install the reviewed code.' }
    $service = Connect-DelegatedMaintenanceScheduler
    if ($null -ne (Get-DelegatedMaintenanceFolder $service $Layout.Folder)) { throw 'Task folder already exists; do not replace another installation.' }
    return $service
}

function Copy-InstallPayload {
    param($Layout, [object[]]$Files, [string]$ReaderSid)
    New-DelegatedMaintenanceDirectory $Layout.Root $ReaderSid
    foreach ($file in $Files) {
        Copy-DelegatedMaintenanceFile $file.source (Join-Path $Layout.Root $file.path) $ReaderSid $file.sha256
        [pscustomobject]@{ path = $file.path; sha256 = $file.sha256 }
    }
    New-DelegatedMaintenanceDirectory (Join-Path $Layout.Root 'logs') $ReaderSid
}

function Register-InstallTask {
    param($Service, $Layout, [string]$ReaderSid, [string]$OneShotApprovalSha256 = '')
    $folderSddl = Get-DelegatedMaintenanceSddl $ReaderSid -Task
    $folder = $Service.GetFolder('\').CreateFolder($Layout.Folder.TrimStart('\'), $folderSddl)
    $names = @('InspectBuildStorage', $Layout.Task)
    if ($OneShotApprovalSha256) { $names += $Layout.OneShotTask }
    $registered = @(
        foreach ($name in $names) {
            $oneShot = $name -ceq $Layout.OneShotTask
            $approval = if ($oneShot) { $OneShotApprovalSha256 } else { '' }
            $taskSddl = if ($oneShot) { Get-DelegatedMaintenanceSddl $ReaderSid -Task -OneShot } else { $folderSddl }
            $definition = New-DelegatedMaintenanceTask $Service $Layout.Root -ReportOnly:($name -ceq 'InspectBuildStorage') -OneShotApprovalSha256 $approval
            $task = $folder.RegisterTaskDefinition($name, $definition, 18, 'SYSTEM', $null, 5, $taskSddl)
            $task.SetSecurityDescriptor($taskSddl, 16)
            Assert-DelegatedMaintenanceTask $task $definition $ReaderSid -OneShot:$oneShot
            $task
        }
    )
    Set-DelegatedMaintenanceTasksEnabled $registered $true
    return $registered
}

$layout = Get-DelegatedMaintenanceLayout
$carried = Get-InstallCarryOver $layout $Replace.IsPresent $PSBoundParameters
if ($carried.Contains('ReaderSid')) { $ReaderSid = $carried.ReaderSid }
if ($carried.Contains('StoreRoot')) { $StoreRoot = $carried.StoreRoot }
$null = Get-DelegatedMaintenanceSddl $ReaderSid
$files = @(Get-InstallSourceFile $scriptRoot)
$oneShot = Get-InstallOneShotFile $OneShotPlanPath
$oneShotIdentities = @()
$oneShotSha256 = ''
if ($null -ne $oneShot) {
    $files += $oneShot
    $oneShotIdentities = @($oneShot.identities)
    $oneShotSha256 = $oneShot.sha256
}
$oneShotApprovalSha256 = Get-DelegatedOneShotApprovalHash ([pscustomobject]@{ one_shot = $oneShotIdentities })
$bundleSha = Get-InstallBundleSha $files
if ($ExpectedBundleSha256 -and $bundleSha -cne $ExpectedBundleSha256) { throw 'The reviewed source bundle changed.' }
$StoreRoot = [IO.Path]::GetFullPath($StoreRoot)
Assert-DelegatedMaintenancePath $StoreRoot
$tools = @(Get-InstallTool $layout.Tools)
# Resolved before anything is revoked, so an untrusted runtime fails the preview and leaves an old installation in place.
$runtimeFiles = @(Get-InstallRuntimeFile)
if (-not $Apply) {
    Get-InstallPreview $layout $bundleSha $ReaderSid $StoreRoot @($carried.Keys) $Replace.IsPresent $oneShotIdentities.Count $oneShotSha256 | ConvertTo-Json
    exit 0
}
$service = Initialize-InstallTarget $layout $Replace.IsPresent
$installedFiles = @(Copy-InstallPayload $layout ($files + $runtimeFiles) $ReaderSid)
$manifest = New-InstallManifest -ReaderSid $ReaderSid -StoreRoot $StoreRoot -BundleSha $bundleSha `
    -OneShotIdentities $oneShotIdentities -InstalledFiles $installedFiles -Tools $tools
Write-DelegatedMaintenanceManifest $layout.Root $ReaderSid $manifest
$null = Read-DelegatedMaintenanceManifest $layout.Root
Assert-DelegatedMaintenanceRuntimeReady $layout.Root
$registered = @(Register-InstallTask $service $layout $ReaderSid $oneShotApprovalSha256)
[ordered]@{ state = 'installed-not-run'; bundle_sha256 = $bundleSha; reader_sid = $ReaderSid; root = $layout.Root; one_shot_images = $oneShotIdentities.Count;
    tasks = @($registered | ForEach-Object Name); no_cleanup_started = $true; normal_user_acceptance_still_required = $true } | ConvertTo-Json
exit 0
