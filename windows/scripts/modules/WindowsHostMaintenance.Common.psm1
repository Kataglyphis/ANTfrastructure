#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Host-maintenance plumbing; what a script restores and whether it then throws stays in the script on purpose.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') -ErrorAction Stop

function New-HostMaintenanceLog {
    <#
    .SYNOPSIS
        Transcript context: an in-memory line list and the log path (default <repo>\logs\host\<name>.log).
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$RepoRoot = (Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent),
        [string]$LogPath = ''
    )
    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        $LogPath = Join-Path $RepoRoot ('logs\host\' + $Name + '.log')
    }
    return [pscustomobject]@{
        Lines   = [System.Collections.Generic.List[string]]::new()
        LogPath = $LogPath
    }
}

function Write-HostStep {
    param(
        [Parameter(Mandatory)]$Log,
        [string]$Message = '',
        [string]$Color = 'Gray'
    )
    Write-HostMaintenanceMessage -Message $Message -Color $Color -Log $Log
}

function Write-HostMaintenanceMessage {
    param([string]$Message = '', [string]$Color = 'Gray', $Log = $null)
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message
    if ($null -ne $Log) { $Log.Lines.Add($line) }
    Write-Host $line -ForegroundColor $Color
}

function Save-HostMaintenanceLog {
    param([Parameter(Mandatory)]$Log)
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $Log.LogPath -Parent) | Out-Null
        Set-Content -Path $Log.LogPath -Value ($Log.Lines -join [Environment]::NewLine) -Encoding UTF8
        Write-Host "log: $($Log.LogPath)" -ForegroundColor DarkGray
    } catch {
        Write-Warning "could not write log to $($Log.LogPath): $($_.Exception.Message)"
    }
}

function Stop-HostServices {
    <#
    .SYNOPSIS
        Best-effort stop; returns the names actually stopped, so the restore starts only those.
    #>
    param(
        [Parameter(Mandatory)]$Log,
        [Parameter(Mandatory)][string[]]$Service
    )
    Write-HostStep $Log '--- stopping services ---'
    $stopped = [System.Collections.Generic.List[string]]::new()
    foreach ($s in $Service) {
        try {
            Stop-Service $s -Force -ErrorAction Stop
            $stopped.Add($s)
            Write-HostStep $Log "$s stopped"
        } catch {
            Write-HostStep $Log ('{0} STOP ERROR: {1}' -f $s, $_.Exception.Message) 'Yellow'
        }
    }
    Start-Sleep -Seconds 3
    # A real array: [array]::Reverse() on a List reverses a converted copy, a silent no-op.
    return , $stopped.ToArray()
}

function Start-HostServices {
    <#
    .SYNOPSIS
        Starts what Stop-HostServices stopped, in reverse order; a failure is a red line, never silence.
    #>
    param(
        [Parameter(Mandatory)]$Log,
        [Parameter(Mandatory)][string[]]$Service
    )
    Write-HostStep $Log '--- starting services ---'
    $ordered = @($Service)
    [array]::Reverse($ordered)
    foreach ($s in $ordered) {
        try {
            Start-Service $s -ErrorAction Stop
            Write-HostStep $Log ('{0} : {1}' -f $s, (Get-Service $s).Status)
        } catch {
            Write-HostStep $Log ('{0} START ERROR: {1}' -f $s, $_.Exception.Message) 'Red'
        }
    }
}

function Write-HostMaintenanceError {
    param([Parameter(Mandatory)]$Log, [Parameter(Mandatory)][Management.Automation.ErrorRecord]$ErrorRecord,
        [Parameter(Mandatory)][string]$Template, [string]$Color = 'Red')
    Write-HostStep -Log $Log ($Template -f $ErrorRecord.Exception.Message) $Color
}

function Invoke-HostMaintenanceTask {
    param([Parameter(Mandatory)]$Log, [Parameter(Mandatory)][scriptblock]$Operation,
        [Parameter(Mandatory)][string]$FailureTemplate, [string]$FailureColor = 'Yellow')
    try { & $Operation }
    catch { Write-HostMaintenanceError -Log $Log -ErrorRecord $_ -Template $FailureTemplate -Color $FailureColor }
}

function Write-HostMaintenanceProbe {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Command, [string[]]$ArgumentList = @(),
        [Parameter(Mandatory)][string]$Pattern, [string]$UnavailableMessage = '', [string]$UnavailableColor = 'Yellow')
    if ($Command) {
        & $Command @ArgumentList 2>&1 | Select-String -Pattern $Pattern | ForEach-Object { $_.Line } | Write-Host
    } elseif ($UnavailableMessage) {
        Write-Host $UnavailableMessage -ForegroundColor $UnavailableColor
    }
}

function Write-HostMaintenanceFailure {
    param([Parameter(Mandatory)]$Log, [Parameter(Mandatory)][string]$Phase,
        [Parameter(Mandatory)][string]$Message, [string[]]$Advice = @())
    Write-HostStep -Log $Log ("${Phase} FAILED: $Message") 'Red'
    foreach ($line in $Advice) { Write-HostStep -Log $Log $line 'Yellow' }
}

function Get-HostMaintenanceProcess {
    param([Parameter(Mandatory)][string[]]$Name, [switch]$Force, $Log,
        [Parameter(Mandatory)][string]$FailureTemplate)
    $live = @(Get-Process -Name $Name -ErrorAction SilentlyContinue)
    if ($live.Count -gt 0 -and -not $Force) {
        if ($null -ne $Log) { Save-HostMaintenanceLog -Log $Log }
        throw ($FailureTemplate -f $live.Count,
            (($live | ForEach-Object ProcessName | Sort-Object -Unique) -join ', '),
            (($live | ForEach-Object Id) -join ', '))
    }
    return $live
}

function Get-HostMaintenanceTreeStats {
    param([Parameter(Mandatory)][string]$Root, [string[]]$ExcludeDir = @())
    $bytes = [long]0; $files = 0; $errors = 0
    $ev = $null
    # Omit -FollowSymlink so size probes remain inside the selected tree.
    $items = Get-ChildItem -LiteralPath $Root -Recurse -File -Force -ErrorAction SilentlyContinue -ErrorVariable ev
    if ($ExcludeDir.Count -gt 0) {
        $items = @($items | Where-Object {
                $parts = $_.FullName.Split([char]'\')
                -not ($ExcludeDir | Where-Object { $parts -contains $_ })
            })
    }
    foreach ($file in $items) { $bytes += $file.Length; $files++ }
    if ($ev) { $errors = @($ev).Count }
    return [pscustomobject]@{ Bytes = $bytes; Files = $files; Errors = $errors }
}

function Get-HostMaintenanceVhdxSnapshot {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Drive)
    return [pscustomobject]@{
        PhysicalBytes = (Get-Item $Path).Length
        HostFreeBytes = (Get-PSDrive $Drive).Free
    }
}

function Test-HostMaintenanceVerifyPath {
    param([Parameter(Mandatory)]$Log, [Parameter(Mandatory)][string]$Path)
    $exists = Test-Path $Path
    Write-HostStep -Log $Log ("verify path {0}: {1}" -f $Path, $exists) $(if ($exists) { 'Green' } else { 'Red' })
    return $exists
}

function Get-HostMaintenanceBuildCtlPath {
    param([switch]$SearchPath, [switch]$IncludeCProgramFilesFallback)
    $candidates = @("$env:ProgramFiles\Stevedore\bin\buildctl.exe", 'D:\Stevedore\bin\buildctl.exe')
    if ($IncludeCProgramFilesFallback) { $candidates = @($candidates[0], 'C:\Program Files\Stevedore\bin\buildctl.exe', $candidates[1]) }
    if ($SearchPath) { return Get-PreferredToolPath -CommandName 'buildctl.exe' -CandidatePaths $candidates }
    foreach ($candidate in $candidates) { if (Test-Path $candidate) { return $candidate } }
    return $null
}

function Open-ExclusiveFile {
    param([Parameter(Mandatory)][string]$LiteralPath, [IO.FileMode]$Mode = [IO.FileMode]::Open)
    return [IO.File]::Open($LiteralPath, $Mode, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
}

function Get-HostNonReparseItem {
    param([Parameter(Mandatory)][string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point refused: $Path" }
    return $item
}

function Assert-HostIdentityPairs {
    param([string[]]$Values, [string[]]$ExpectedIds, [string]$Kind)
    if ($Values.Count -ne $ExpectedIds.Count) { throw "Each $Kind needs one expected image ID." }
    $seen = @{}
    foreach ($value in $Values) {
        if ($seen.ContainsKey($value)) { throw "Duplicate ${Kind}: $value" }
        $seen[$value] = $true
    }
}

function Get-HostDisposableContainerLabel {
    return 'org.kataglyphis.antfrastructure.disposable'
}

function Assert-HostTaskAbsentState {
    param($State)
    foreach ($name in @('Running', 'Paused', 'Restarting')) {
        if ($State.$name -isnot [bool] -or $State.$name) { throw 'Container task absence is unknown.' }
    }
    foreach ($name in @('Pid', 'ExitCode')) {
        if (($State.$name -isnot [int] -and $State.$name -isnot [long]) -or $State.$name -ne 0) { throw 'Container task absence is unknown.' }
    }
    foreach ($name in @('Error', 'StartedAt', 'FinishedAt')) {
        if ($State.$name -isnot [string] -or $State.$name -cne '') { throw 'Container task absence is unknown.' }
    }
}

function Get-HostContainerStatus {
    param($State)
    if ($State.Status -isnot [string]) { throw 'Container status is unknown.' }
    $status = $State.Status
    if ($status -ceq '') {
        Assert-HostTaskAbsentState $State
        $status = 'created'
    }
    if ($status -cnotin @('created', 'exited', 'stopped', 'dead', 'running', 'paused', 'restarting')) { throw 'Container status is unknown.' }
    return $status
}

function Get-HostOptionalValue {
    # StrictMode throws on a missing member, and BuildKit's step containers carry no Labels at all.
    param($Object, [Parameter(Mandatory)][string]$Name)
    if ($null -eq $Object) { return $null }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return , $property.Value
}

function Assert-HostDistinct {
    # Sort-Object -Unique folds case, as Windows compares these paths.
    param([AllowEmptyCollection()][object[]]$Value, [Parameter(Mandatory)][string]$Message)
    if (@($Value | Sort-Object -Unique).Count -ne @($Value).Count) { throw $Message }
}

function Get-HostContainerKind {
    param([Parameter(Mandatory)]$Container)
    if ($Container.Id -cmatch '^[0-9a-f]{64}$' -and $Container.Image -cmatch '^sha256:[0-9a-f]{64}$') { return 'nerdctl' }
    $labels = Get-HostOptionalValue (Get-HostOptionalValue $Container 'Config') 'Labels'
    $unlabeled = $null -eq $labels -or @($labels.PSObject.Properties).Count -eq 0
    # BuildKit's containerd executor gives a build step only an OCI spec: see docs/windows-stevedore-and-docker.md § Retention policy.
    if ($Container.Id -cmatch '^[0-9a-z]{25}$' -and $Container.Image -is [string] -and $Container.Image -ceq '' -and $unlabeled) { return 'buildkit-step' }
    throw 'Container identity is unknown.'
}

function ConvertTo-HostContainerRecord {
    param([Parameter(Mandatory)]$Container)
    $kind = Get-HostContainerKind $Container
    if ($Container.State.Running -isnot [bool]) { throw 'Container running state is unknown.' }
    $status = Get-HostContainerStatus $Container.State
    $labels = Get-HostOptionalValue (Get-HostOptionalValue $Container 'Config') 'Labels'
    $label = if ($null -ne $labels) { $labels.PSObject.Properties[(Get-HostDisposableContainerLabel)] } else { $null }
    [pscustomobject]@{ Id = $Container.Id; Image = $Container.Image; Status = $status; Kind = $kind;
        Running = $Container.State.Running; Disposable = ($null -ne $label -and $label.Name -ceq (Get-HostDisposableContainerLabel) -and $label.Value -ceq 'true') }
}

function New-StevedoreStore {
    # The containerd endpoint every Stevedore read and removal names explicitly, never the client default.
    param([Parameter(Mandatory)][string]$Tool, [Parameter(Mandatory)][string]$Namespace, [Parameter(Mandatory)][string]$Address)
    return [pscustomobject]@{ Tool = $Tool; Namespace = $Namespace; Address = $Address }
}

function Invoke-StevedoreRead {
    param($Store, [string[]]$Arguments, [string]$FailureMessage)
    $output = @(& $Store.Tool --address $Store.Address --namespace $Store.Namespace @Arguments 2>&1)
    $raw = $LASTEXITCODE
    $diagnostics = @($output | Where-Object { $_ -is [Management.Automation.ErrorRecord] })
    if ($raw -ne 0 -or $diagnostics.Count) { throw "$FailureMessage (exit ${raw}): $($diagnostics -join "`n")" }
    return $output
}
function Get-BuildkitUsageRecords {
    # One reader for buildctl du, so the cleanup's idle check and the prune estimate see the same records.
    param([Parameter(Mandatory)][string]$Buildctl, [Parameter(Mandatory)][string]$Address)
    $raw = @(& $Buildctl --addr $Address du --format '{{json .}}')
    if ($LASTEXITCODE -ne 0 -or -not $raw.Count) { throw 'Cannot inspect BuildKit usage.' }
    try { return @(($raw -join "`n") | ConvertFrom-Json -ErrorAction Stop) } catch { throw 'Invalid BuildKit usage response.' }
}

function Measure-HostSum {
    # Measure-Object -Sum yields no Sum for an empty input under StrictMode, and a full prune leaves exactly that.
    param([AllowEmptyCollection()][AllowNull()][object[]]$InputObject, [string]$Property = '')
    $total = 0
    foreach ($item in @($InputObject)) { $total += $(if ($Property) { $item.$Property } else { $item }) }
    return $total
}

function ConvertTo-HostSha256Hex {
    # Hash receipts must use the same UTF-8 bytes and lowercase hex on every caller.
    param([AllowEmptyString()][string]$Text)
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant()
}

function ConvertTo-HostIdentityLines {
    param([AllowEmptyCollection()][object[]]$InputObject, [Parameter(Mandatory)][string[]]$Property)
    $lines = foreach ($item in @($InputObject)) {
        $values = foreach ($name in $Property) { $item.$name }
        $values -join '|'
    }
    return @($lines | Sort-Object)
}

function Assert-HostIdentityEqual {
    param([AllowEmptyCollection()][object[]]$Expected, [AllowEmptyCollection()][object[]]$Actual, [Parameter(Mandatory)][string[]]$Property, [Parameter(Mandatory)][string]$Message)
    $expectedLines = @(ConvertTo-HostIdentityLines $Expected $Property)
    $actualLines = @(ConvertTo-HostIdentityLines $Actual $Property)
    if (($expectedLines -join "`n") -cne ($actualLines -join "`n")) { throw $Message }
}

function Get-HostUnselectedRecords {
    param([AllowEmptyCollection()][object[]]$InputObject, [AllowEmptyCollection()][object[]]$Selected, [Parameter(Mandatory)][string]$Property)
    $selectedValues = @($Selected | ForEach-Object { $_.$Property })
    return @($InputObject | Where-Object { $_.$Property -cnotin $selectedValues })
}

function ConvertTo-HostImageListing {
    param([AllowEmptyCollection()][string[]]$Listing, [Parameter(Mandatory)][string]$Context)
    $rows = foreach ($line in @($Listing)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $row = $line | ConvertFrom-Json -ErrorAction Stop } catch { throw "Invalid $Context response." }
        if ($null -eq $row -or $null -eq $row.PSObject.Properties['Name'] -or $null -eq $row.PSObject.Properties['ID']) { throw "$Context identity is unknown." }
        $row
    }
    return @($rows)
}

Export-ModuleMember -Function @(
    'Measure-HostSum', 'ConvertTo-HostSha256Hex', 'ConvertTo-HostIdentityLines', 'Assert-HostIdentityEqual', 'Get-HostUnselectedRecords', 'ConvertTo-HostImageListing',
    'Open-ExclusiveFile', 'Get-HostNonReparseItem', 'Assert-HostIdentityPairs', 'Get-HostDisposableContainerLabel', 'Get-HostOptionalValue', 'Assert-HostDistinct', 'Get-HostContainerKind', 'ConvertTo-HostContainerRecord',
    'New-HostMaintenanceLog',
    'Write-HostStep',
    'Write-HostMaintenanceMessage',
    'Save-HostMaintenanceLog',
    'Stop-HostServices',
    'Start-HostServices',
    'Get-HostMaintenanceProcess',
    'Get-HostMaintenanceTreeStats',
    'Get-HostMaintenanceVhdxSnapshot',
    'Test-HostMaintenanceVerifyPath',
    'Get-HostMaintenanceBuildCtlPath',
    'Write-HostMaintenanceFailure',
    'Write-HostMaintenanceError',
    'Invoke-HostMaintenanceTask',
    'Write-HostMaintenanceProbe',
    'Test-Elevated',
    'Assert-Elevated',
    'Get-PreferredToolPath',
    'Get-BuildkitUsageRecords',
    'Invoke-StevedoreRead',
    'New-StevedoreStore'
)
