#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest
foreach ($moduleFile in @('WindowsScripts.Shared.psm1', 'WindowsHostMaintenance.Common.psm1')) {
    Import-Module (Join-Path $PSScriptRoot $moduleFile) -ErrorAction Stop
}

function Assert-DelegatedMaintenanceAdministrator {
    param([string]$Reason)
    if (-not (Test-Elevated)) { throw $Reason }
}

function Get-DelegatedMaintenanceFolder {
    param($Service, [string]$Path)
    try { return $Service.GetFolder($Path) }
    catch { if ($_.Exception.HResult -ne -2147024894) { throw }; return $null }
}

function Set-DelegatedMaintenanceTasksEnabled {
    param([object[]]$Tasks, [bool]$Enabled)
    foreach ($task in $Tasks) { $task.Enabled = $Enabled }
}

function Test-DelegatedMaintenanceTaskActive {
    param($Task)
    return $Task.State -notin @(1, 3) -or $Task.GetInstances(0).Count -gt 0
}

function Connect-DelegatedMaintenanceScheduler {
    $service = New-Object -ComObject Schedule.Service
    $service.Connect()
    return $service
}

function Get-DelegatedMaintenanceLayout {
    $programFiles = [Environment]::GetFolderPath('ProgramFiles')
    [pscustomobject]@{
        Root = Join-Path $programFiles 'ANTfrastructure Maintenance v2'
        Tools = Join-Path $programFiles 'Stevedore\bin'
        Folder = '\ANTfrastructureMaintenanceV2'
        Task = 'ReclaimBuildStorage'
        OneShotTask = 'ReclaimBuildStorageOneShot'
    }
}

function Get-DelegatedMaintenanceSddl {
    param([Parameter(Mandatory)][string]$ReaderSid, [switch]$Directory, [switch]$Task, [switch]$OneShot)
    if ($ReaderSid -cnotmatch '^S-1-(?:5-21-\d+-\d+-\d+-\d+|12-1-\d+-\d+-\d+-\d+)$') {
        throw 'A specific local, domain or Entra user SID is required.'
    }
    if ($OneShot -and -not $Task) { throw 'A one-shot ACL is task-only.' }
    $inherit = if ($Directory) { 'OICI' } else { '' }
    # The one-shot reader can inspect status but lacks TASK_EXECUTE (0x20); only an elevated owner can start it.
    $rights = if ($OneShot) { 'GR' } elseif ($Task) { 'GRGX' } else { '0x1200a9' }
    $full = if ($Task) { 'GA' } else { 'FA' }
    return "O:BAG:BAD:P(A;$inherit;$full;;;SY)(A;$inherit;$full;;;BA)(A;$inherit;$rights;;;$ReaderSid)"
}

function Assert-DelegatedMaintenancePath {
    param([Parameter(Mandatory)][string]$Path, [switch]$Trusted)
    $trustedOwners = @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    $write = [Security.AccessControl.FileSystemRights]'Write, Delete, DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership'
    $current = [IO.Path]::GetFullPath($Path)
    while ($current) {
        $null = Get-HostNonReparseItem -Path $current
        $parent = Split-Path -Path $current -Parent
        if ($Trusted -and $parent) {
            $acl = Get-Acl -LiteralPath $current -ErrorAction Stop
            if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trustedOwners) { throw "Untrusted owner: $current" }
            foreach ($ace in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
                if ($ace.AccessControlType -ne 'Allow' -or ($ace.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)) { continue }
                if (($ace.FileSystemRights -band $write) -and $ace.IdentityReference.Value -notin $trustedOwners) { throw "Untrusted writer: $current" }
            }
        }
        if (-not $parent -or $parent -eq $current) { break }
        $current = $parent
    }
}

function New-DelegatedMaintenanceDirectory {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$ReaderSid)
    if (Test-Path -LiteralPath $Path) { Assert-DelegatedMaintenancePath $Path -Trusted; return }
    $parent = Split-Path -Path $Path -Parent
    if (-not (Test-Path -LiteralPath $parent)) { New-DelegatedMaintenanceDirectory $parent $ReaderSid }
    Assert-DelegatedMaintenancePath $parent -Trusted
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetSecurityDescriptorSddlForm((Get-DelegatedMaintenanceSddl $ReaderSid -Directory))
    $null = [IO.FileSystemAclExtensions]::Create([IO.DirectoryInfo]::new($Path), $acl)
    Assert-DelegatedMaintenancePath $Path -Trusted
}

function New-DelegatedMaintenanceFileStream {
    param([string]$Destination, [string]$ReaderSid)
    New-DelegatedMaintenanceDirectory (Split-Path $Destination -Parent) $ReaderSid
    $acl = [Security.AccessControl.FileSecurity]::new()
    $acl.SetSecurityDescriptorSddlForm((Get-DelegatedMaintenanceSddl $ReaderSid))
    return [IO.FileSystemAclExtensions]::Create([IO.FileInfo]::new($Destination), [IO.FileMode]::CreateNew,
        [Security.AccessControl.FileSystemRights]::FullControl, [IO.FileShare]::None, 65536, [IO.FileOptions]::None, $acl)
}

function Copy-DelegatedMaintenanceFile {
    param([string]$Source, [string]$Destination, [string]$ReaderSid, [string]$ExpectedHash)
    $inputStream = $null
    $outputStream = $null
    try {
        $inputStream = [IO.File]::OpenRead($Source)
        $outputStream = New-DelegatedMaintenanceFileStream $Destination $ReaderSid
        $inputStream.CopyTo($outputStream)
    } finally {
        if ($null -ne $outputStream) { $outputStream.Dispose() }
        if ($null -ne $inputStream) { $inputStream.Dispose() }
    }
    Assert-DelegatedMaintenancePath $Destination -Trusted
    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash.ToLowerInvariant() -cne $ExpectedHash) { throw 'Installed file hash differs.' }
}

function Write-DelegatedMaintenanceManifest {
    param([string]$Root, [string]$ReaderSid, $Manifest)
    $stream = New-DelegatedMaintenanceFileStream (Join-Path $Root 'installed.json') $ReaderSid
    try { $stream.Write([Text.Encoding]::UTF8.GetBytes(($Manifest | ConvertTo-Json -Depth 8))) }
    finally { $stream.Dispose() }
}

function Get-DelegatedMaintenanceRuntimeFiles {
    Assert-DelegatedMaintenancePath $PSHOME -Trusted
    $runtimeFiles = @(Get-ChildItem -LiteralPath $PSHOME -Recurse -File -Force -ErrorAction Stop)
    if (-not $runtimeFiles.Count) { throw 'PowerShell runtime is empty.' }
    foreach ($item in Get-ChildItem -LiteralPath $PSHOME -Recurse -Force -ErrorAction Stop) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'PowerShell runtime contains a reparse point.' }
    }
    return $runtimeFiles
}

function Assert-DelegatedMaintenanceRuntimeReady {
    param([string]$Root)
    $runtime = @(& (Join-Path $Root 'runtime\pwsh.exe') -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()')
    if ($LASTEXITCODE -ne 0 -or $runtime.Count -ne 1 -or $runtime[0] -notmatch '^7\.') { throw 'Protected PowerShell runtime cannot start.' }
}

function Get-DelegatedMaintenancePayload {
    return @(
        'Clear-DiskSpace.ps1', 'Invoke-StevedoreMaintenanceWorker.ps1',
        'modules\WindowsStevedoreDelegation.Security.psm1', 'modules\WindowsStevedoreDelegation.Policy.psm1',
        'modules\WindowsStevedoreDelegation.Inventory.psm1', 'modules\WindowsStevedoreDelegation.Task.psm1',
        'modules\WindowsHostMaintenance.Common.psm1', 'modules\WindowsHostMaintenance.TreeDelete.psm1', 'modules\WindowsScripts.Shared.psm1',
        'modules\WindowsHostElevation.Common.psm1'
    )
}

function Assert-DelegatedMaintenanceOneShotIdentities {
    param([AllowEmptyCollection()][object[]]$Identities)
    if ($Identities.Count -gt 64) { throw 'One-shot plan has too many identities.' }
    $tags = @()
    foreach ($identity in $Identities) {
        if ($null -eq $identity) { throw 'One-shot identity is null.' }
        foreach ($name in 'Tag', 'Manifest', 'Config') {
            if ($null -eq $identity.PSObject.Properties[$name]) { throw "One-shot identity lacks $name." }
        }
        if ($identity.Tag -isnot [string] -or $identity.Tag -cnotmatch '^[a-z0-9][a-z0-9._:/-]*:[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$') { throw 'One-shot image tag is invalid.' }
        if ($identity.Manifest -isnot [string] -or $identity.Manifest -cnotmatch '^sha256:[0-9a-f]{64}$') { throw 'One-shot manifest ID is invalid.' }
        if ($identity.Config -isnot [string] -or $identity.Config -cnotmatch '^sha256:[0-9a-f]{64}$') { throw 'One-shot config ID is invalid.' }
        $tags += $identity.Tag -creplace '^docker.io/', ''
    }
    if (@($tags | Group-Object -CaseSensitive | Where-Object { $_.Count -ne 1 }).Count) { throw 'One-shot plan contains duplicate tags.' }
}

function Read-DelegatedMaintenanceOneShotPlan {
    param([Parameter(Mandatory)][string]$Path)
    $plan = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -ErrorAction Stop
    if ($null -eq $plan.PSObject.Properties['schema'] -or $plan.schema -ne 1 -or
        $null -eq $plan.PSObject.Properties['images'] -or $plan.images -isnot [Array]) { throw 'One-shot plan schema differs.' }
    $identities = @($plan.images)
    $null = Assert-DelegatedMaintenanceOneShotIdentities $identities
    return $identities
}

function Get-DelegatedMaintenanceOneShotIdentities {
    param($Manifest)
    if ($null -eq $Manifest.PSObject.Properties['one_shot']) { return @() }
    return @($Manifest.one_shot)
}

function Get-DelegatedMaintenanceOneShotFile {
    param($Manifest)
    return @($Manifest.files | Where-Object { $_.path -ceq 'one-shot-images.json' })
}

function Assert-DelegatedMaintenanceOneShotPolicy {
    param($Manifest)
    if ($null -eq $manifest.PSObject.Properties['one_shot'] -or $manifest.one_shot -isnot [Array]) { throw 'Installed one-shot policy differs.' }
    $identities = @(Get-DelegatedMaintenanceOneShotIdentities $Manifest)
    $null = Assert-DelegatedMaintenanceOneShotIdentities $identities
    $oneShotFiles = @(Get-DelegatedMaintenanceOneShotFile $Manifest)
    if ($oneShotFiles.Count -gt 1 -or ($identities.Count -gt 0 -and $oneShotFiles.Count -ne 1) -or
        ($identities.Count -eq 0 -and $oneShotFiles.Count -ne 0)) { throw 'Installed one-shot payload differs.' }
}

function Assert-DelegatedMaintenancePolicy {
    param($Manifest)
    if ($manifest.schema -lt 3) { throw "Installed maintenance schema $($manifest.schema) is older; reinstall it with Install-StevedoreMaintenance.ps1 -Apply -Replace." }
    if ($manifest.schema -ne 3 -or $manifest.keep_gib -ne 150 -or $manifest.namespace -cne 'buildkit') { throw 'Installed maintenance policy differs.' }
    if ($manifest.buildkit -cne 'npipe:////./pipe/buildkitd' -or $manifest.containerd -cne '\\.\pipe\containerd-containerd') { throw 'Installed daemon endpoints differ.' }
    if ($manifest.files.Count -le @(Get-DelegatedMaintenancePayload).Count -or $manifest.tools.Count -ne 2) { throw 'Installed closure is incomplete.' }
    if ((@($manifest.tools | ForEach-Object name | Sort-Object) -join '|') -cne 'buildctl.exe|nerdctl.exe') { throw 'Installed tool names differ.' }
    $null = Assert-DelegatedMaintenanceOneShotPolicy $manifest
}

function Revoke-DelegatedMaintenance {
    # Archives instead of deleting, so the receipts of every earlier run survive a reinstall.
    param([switch]$Apply)
    $layout = Get-DelegatedMaintenanceLayout
    Assert-DelegatedMaintenanceAdministrator 'Revoking a SYSTEM task requires an actual Administrator PowerShell 7.'
    Assert-DelegatedMaintenancePath $layout.Root -Trusted
    $service = Connect-DelegatedMaintenanceScheduler
    $folder = Get-DelegatedMaintenanceFolder $service $layout.Folder
    $tasks = if ($null -ne $folder) { @($folder.GetTasks(1)) } else { @() }
    if (@($tasks | Where-Object { $_.Name -cnotin @('InspectBuildStorage', $layout.Task, $layout.OneShotTask) }).Count) { throw 'Unexpected tasks exist; no revocation performed.' }
    foreach ($task in $tasks) { if (Test-DelegatedMaintenanceTaskActive $task) { throw 'Maintenance is active; nothing stopped or removed.' } }
    $archive = $layout.Root + '.revoked-' + [datetime]::UtcNow.ToString('yyyyMMddTHHmmssfffffffZ')
    if ((Split-Path $archive -Parent) -cne (Split-Path $layout.Root -Parent) -or (Test-Path -LiteralPath $archive)) { throw 'Revocation archive target differs.' }
    if (-not $Apply) { return [ordered]@{ state = 'preview'; archive = $archive; logs_preserved = $true; no_deletion = $true } }
    Set-DelegatedMaintenanceTasksEnabled $tasks $false
    foreach ($task in $tasks) { if (Test-DelegatedMaintenanceTaskActive $task) { throw 'Maintenance started before disabling; task retained.' }; $folder.DeleteTask($task.Name, 0) }
    if ($null -ne $folder) { $service.GetFolder('\').DeleteFolder($layout.Folder.TrimStart('\'), 0) }
    Move-Item -LiteralPath $layout.Root -Destination $archive -ErrorAction Stop
    return [ordered]@{ state = 'revoked-and-archived'; archive = $archive; logs_preserved = $true; files_deleted = 0 }
}

function Read-DelegatedMaintenanceManifest {
    param([Parameter(Mandatory)][string]$Root)
    $layout = Get-DelegatedMaintenanceLayout
    if ($Root -cne $layout.Root) { throw 'Maintenance root differs from the fixed installation.' }
    $path = Join-Path $Root 'installed.json'
    Assert-DelegatedMaintenancePath $path -Trusted
    $manifest = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop
    Assert-DelegatedMaintenancePolicy $manifest
    $paths = @($manifest.files | ForEach-Object path)
    Assert-HostDistinct $paths 'Installed closure contains duplicates.'
    foreach ($required in Get-DelegatedMaintenancePayload) {
        if ($required -cnotin $paths) { throw 'A required maintenance payload is missing.' }
    }
    $null = Get-DelegatedMaintenanceSddl $manifest.reader_sid
    foreach ($file in $manifest.files) {
        $target = [IO.Path]::GetFullPath((Join-Path $Root $file.path))
        if (-not $target.StartsWith($Root.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Installed file escapes the maintenance root.' }
        Assert-DelegatedMaintenancePath $target -Trusted
        if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -cne $file.sha256) { throw "Installed maintenance file changed: $($file.path)" }
    }
    $oneShotFile = @(Get-DelegatedMaintenanceOneShotFile $Manifest)
    if ($oneShotFile.Count -eq 1) {
        $identities = @(Read-DelegatedMaintenanceOneShotPlan (Join-Path $Root $oneShotFile[0].path))
        Assert-HostIdentityEqual @(Get-DelegatedMaintenanceOneShotIdentities $manifest) $identities @('Tag', 'Manifest', 'Config') 'Installed one-shot plan and manifest differ.'
    }
    foreach ($tool in $manifest.tools) {
        if ($tool.path -cne (Join-Path $layout.Tools $tool.name)) { throw 'Installed tool location differs.' }
        Assert-DelegatedMaintenancePath $tool.path -Trusted
        if ((Get-FileHash -LiteralPath $tool.path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $tool.sha256) { throw 'Installed Stevedore tool changed; reinstall after review.' }
    }
    return $manifest
}

function Register-DelegatedMaintenanceTask {
    param($Folder, [string]$Name, $Definition, [string]$Sddl, [int]$Flags = 18)
    $task = $Folder.RegisterTaskDefinition($Name, $Definition, $Flags, 'SYSTEM', $null, 5, $Sddl)
    $task.SetSecurityDescriptor($Sddl, 16)
    return $task
}

Export-ModuleMember -Function *-DelegatedMaintenance*
