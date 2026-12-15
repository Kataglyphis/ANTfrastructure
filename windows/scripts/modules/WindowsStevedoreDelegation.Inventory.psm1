#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'WindowsHostMaintenance.Common.psm1') -ErrorAction Stop

function Invoke-DelegatedStoreCommand {
    param([string]$Tool, [string[]]$Arguments, [string]$LogRoot, [string]$Name)
    $output = @(& $Tool @Arguments 2> (Join-Path $LogRoot "$Name.stderr.log"))
    $raw = $LASTEXITCODE
    Set-Content -LiteralPath (Join-Path $LogRoot "$Name.stdout.log") -Value ($output -join "`n") -Encoding utf8
    Set-Content -LiteralPath (Join-Path $LogRoot "$Name.exitcode.log") -Value $raw -Encoding utf8
    if ($raw -ne 0) { throw "Stevedore probe failed: $Name ($raw)" }
    if ([IO.File]::ReadAllText((Join-Path $LogRoot "$Name.stderr.log")).Trim()) { throw "Stevedore probe diagnostics: $Name" }
    return $output
}

function Assert-DelegatedStoreIdle {
    param([object[]]$Usage, [string[]]$History)
    foreach ($row in $Usage) {
        if ($row.inUse -isnot [bool] -or $row.inUse -or -not $row.id -or -not $row.recordType) { throw 'BuildKit is active or unknown.' }
        if ($row.shared -isnot [bool] -or ($row.size -isnot [long] -and $row.size -isnot [int]) -or $row.size -lt 0) { throw 'BuildKit storage accounting is unknown.' }
    }
    foreach ($line in $History) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $historyEvent = $line | ConvertFrom-Json -ErrorAction Stop
        if (-not $historyEvent.record.CompletedAt -or $historyEvent.record.CompletedAt.seconds -lt $historyEvent.record.CreatedAt.seconds) { throw 'An unfinished BuildKit history remains.' }
    }
}

function Invoke-DelegatedDaemonCommand {
    param($Manifest, [ValidateSet('buildctl.exe', 'nerdctl.exe')][string]$Tool, [string[]]$Arguments, [string]$LogRoot, [string]$Name)
    $endpoint = if ($Tool -ceq 'buildctl.exe') { @('--addr', $Manifest.buildkit) } else { @('--address', $Manifest.containerd, '--namespace', 'buildkit') }
    Invoke-DelegatedStoreCommand ($Manifest.tools | Where-Object name -CEQ $Tool).path ($endpoint + $Arguments) $LogRoot $Name
}

function Invoke-DelegatedContainerdCommand {
    param($Manifest, [string[]]$Arguments, [string]$LogRoot, [string]$Name)
    Invoke-DelegatedDaemonCommand $Manifest 'nerdctl.exe' $Arguments $LogRoot $Name
}

function Read-DelegatedContainerdJson {
    param($Manifest, [string[]]$Arguments, [string]$LogRoot, [string]$Name)
    $raw = @(Invoke-DelegatedContainerdCommand $Manifest $Arguments $LogRoot $Name)
    return @($raw -join "`n" | ConvertFrom-Json -ErrorAction Stop)
}

function ConvertTo-DelegatedImageTags {
    param([string[]]$Listing)
    $tags = @(foreach ($line in $Listing) {
        if (-not $line.Trim()) { continue }
        $row = $line | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $row.PSObject.Properties['Name'] -or $null -eq $row.PSObject.Properties['ID']) { throw 'Image inventory identity is unknown.' }
        if ($row.Name -isnot [string] -or $row.Name -cnotmatch '^\S+$' -or $row.ID -isnot [string] -or $row.ID -cnotmatch '^sha256:[0-9a-f]{64}$') { throw 'Image inventory identity is unknown.' }
        if ($row.Repository -ceq '<none>' -or $row.Tag -ceq '<none>') { throw 'Untagged images require separate review.' }
        [pscustomobject]@{ Tag = $row.Name; Manifest = $row.ID }
    })
    if (@($tags | ForEach-Object Tag | Sort-Object -Unique).Count -ne $tags.Count) { throw 'Image inventory contains duplicate tags.' }
    return $tags
}

function ConvertTo-DelegatedContainerRecord {
    param($Item, [string[]]$Ids, [switch]$Tolerant)
    try {
        $record = ConvertTo-HostContainerRecord -Container $Item
        if ($record.Id -cnotin $Ids -or $record.Running -or $record.Status -cnotin @('created', 'exited', 'stopped', 'dead')) { throw 'Container state is active or unknown.' }
        return $record
    } catch {
        if (-not $Tolerant) { throw }
        $status = [string](Get-HostOptionalValue (Get-HostOptionalValue $Item 'State') 'Status')
        return [pscustomobject]@{ Id = [string]$Item.Id; Image = [string]$Item.Image; Status = $status; Running = $null; Disposable = $false; Kind = 'unknown'; Reason = $_.Exception.Message }
    }
}

function Get-DelegatedContainerdInventory {
    param($Manifest, [string]$LogRoot, [string]$Name, [ValidateSet('image', 'container')][string]$Kind, [switch]$Tolerant)
    $arguments = if ($Kind -ceq 'image') { @('images', '--no-trunc', '--format', '{{json .}}') } else { @('ps', '--all', '--quiet', '--no-trunc') }
    $listing = @(Invoke-DelegatedContainerdCommand $Manifest $arguments $LogRoot "$Name-$Kind-list")
    $tags = @(if ($Kind -ceq 'image') { ConvertTo-DelegatedImageTags $listing })
    $ids = @(if ($Kind -ceq 'image') { $tags | ForEach-Object Tag } else { $listing | Where-Object { $_.Trim() } })
    if (-not $ids.Count) { return @() }
    # containerd's identifier grammar keeps an id from ever reading as a command-line option.
    if ($Kind -ceq 'container') { foreach ($id in $ids) { if ($id -cnotmatch '^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+)*$' -or $id.Length -gt 76) { throw 'Container identity is unknown.' } } }
    if ($Kind -ceq 'image') {
        $details = @(Get-DelegatedImageIdentities $Manifest $tags $LogRoot $Name)
        return @(ConvertTo-DelegatedImageInventory $tags $details)
    }
    $details = @(Read-DelegatedContainerdJson $Manifest (@($Kind, 'inspect') + $ids) $LogRoot "$Name-$Kind-details")
    if ($details.Count -ne $ids.Count) { throw 'Container inspection is incomplete.' }
    if ((@($details | ForEach-Object Id | Sort-Object -Unique) -join '|') -cne (@($ids | Sort-Object -Unique) -join '|')) { throw 'Container inspection identities differ.' }
    foreach ($item in $details) { ConvertTo-DelegatedContainerRecord -Item $item -Ids $ids -Tolerant:$Tolerant }
}

function Get-DelegatedImageIdentities {
    param($Manifest, [object[]]$Tags, [string]$LogRoot, [string]$Name)
    $index = 0
    foreach ($digest in @($Tags | ForEach-Object Manifest | Sort-Object -Unique)) {
        $details = @(Read-DelegatedContainerdJson $Manifest @('image', 'inspect', $digest) $LogRoot "$Name-image-details-$index")
        if ($details.Count -ne 1 -or $null -eq $details[0].PSObject.Properties['Id']) { throw 'Image inspection identity is unknown.' }
        [pscustomobject]@{ Manifest = $digest; Config = $details[0].Id }
        $index++
    }
}

function ConvertTo-DelegatedImageInventory {
    param([object[]]$Tags, [object[]]$Details)
    foreach ($tag in $Tags) {
        $found = @($Details | Where-Object Manifest -CEQ $tag.Manifest)
        if ($found.Count -ne 1) { throw 'Image configuration identity is unknown.' }
        if ($found[0].Config -isnot [string] -or $found[0].Config -cnotmatch '^sha256:[0-9a-f]{64}$') { throw 'Image configuration identity is unknown.' }
        [pscustomobject]@{ Tag = $tag.Tag; Manifest = $tag.Manifest; Config = $found[0].Config }
    }
}

function Get-DelegatedHuskInventory {
    # The reclaim script's own plan lists the husks, so the report and the delete share one allowlist and one verdict.
    param([Parameter(Mandatory)][string]$Root, [string]$LogRoot, [string]$Name)
    $json = Join-Path $LogRoot "$Name-husks.json"
    & (Join-Path $Root 'Clear-DiskSpace.ps1') -StoreHusksOnly -PlanJson $json *> (Join-Path $LogRoot "$Name-husks.log")
    if ($LASTEXITCODE -ne 0) { throw "Store husk inventory failed ($LASTEXITCODE)." }
    return @(Get-Content -LiteralPath $json -Raw | ConvertFrom-Json -ErrorAction Stop)
}

function Get-DelegatedUsageSummary {
    param([AllowEmptyCollection()][object[]]$Usage)
    foreach ($group in @($Usage | Group-Object recordType | Sort-Object Name)) {
        $rows = @($group.Group)
        $unused = @($rows | Where-Object { -not $_.shared -and -not $_.inUse })
        [pscustomobject]@{ type = $group.Name; records = $rows.Count; bytes = [long](Measure-HostSum $rows size)
            private_unused_bytes = [long](Measure-HostSum $unused size) }
    }
}

function Invoke-DelegatedSnapshotPart {
    # A report lists what it cannot classify; a reclaim run stops on it.
    param([Collections.Generic.List[string]]$SnapshotIssues, [bool]$SnapshotTolerant, [scriptblock]$SnapshotPart)
    try { & $SnapshotPart }
    catch { if (-not $SnapshotTolerant) { throw }; $SnapshotIssues.Add($_.Exception.Message) }
}

function Wait-DelegatedStoreClients {
    $deadline = [datetime]::UtcNow.AddSeconds(30)
    while (@(Get-Process -Name buildctl, docker, nerdctl -ErrorAction SilentlyContinue).Count) {
        if ([datetime]::UtcNow -ge $deadline) { throw 'Container clients remain active.' }
        Start-Sleep -Milliseconds 250
    }
}


function Read-DelegatedBuildkitState {
    param($Manifest, [string]$LogRoot, [string]$Name)
    $history = @(Invoke-DelegatedDaemonCommand $Manifest buildctl.exe @('debug', 'histories', '--format', '{{json .}}') $LogRoot "$Name-history")
    $raw = @(Invoke-DelegatedDaemonCommand $Manifest buildctl.exe @('du', '--format', '{{json .}}') $LogRoot "$Name-usage")
    if (-not $raw.Count) { throw 'BuildKit usage is missing.' }
    [pscustomobject]@{ History = $history; Usage = @($raw -join "`n" | ConvertFrom-Json -ErrorAction Stop) }
}

function Test-DelegatedLeakedHolds {
    # With every build finished, a held record is a ref a failed layer mount leaked; see docs/windows-stevedore-and-docker.md#leaked-buildkit-holds.
    param([object[]]$Usage, [string[]]$History)
    if (-not @($Usage | Where-Object { $_.inUse -is [bool] -and $_.inUse }).Count) { return $false }
    $released = @(foreach ($row in $Usage) { $copy = $row.PSObject.Copy(); if ($copy.inUse -is [bool]) { $copy.inUse = $false }; $copy })
    try { Assert-DelegatedStoreIdle -Usage $released -History $History } catch { return $false }
    return $true
}

function Wait-DelegatedBuildkitReady {
    param($Manifest, [string]$LogRoot)
    $deadline = [datetime]::UtcNow.AddSeconds(120)
    while ($true) {
        try { $null = Invoke-DelegatedDaemonCommand $Manifest buildctl.exe @('debug', 'workers') $LogRoot 'release-ready'; return }
        catch { if ([datetime]::UtcNow -ge $deadline) { throw 'BuildKit did not answer after its restart.' } }
        Start-Sleep -Seconds 1
    }
}

function Invoke-DelegatedLeakRelease {
    param($Manifest, [string]$LogRoot)
    Wait-DelegatedStoreClients
    $buildkit = Read-DelegatedBuildkitState $Manifest $LogRoot 'release'
    if (-not (Test-DelegatedLeakedHolds -Usage $buildkit.Usage -History $buildkit.History)) { return $false }
    Restart-Service -Name buildkitd -Force -ErrorAction Stop
    Wait-DelegatedBuildkitReady $Manifest $LogRoot
    return $true
}

function Get-DelegatedStoreSnapshot {
    param($Manifest, [string]$LogRoot, [string]$Name, [string]$HuskSource = '', [switch]$Tolerant)
    $issues = [Collections.Generic.List[string]]::new()
    Invoke-DelegatedSnapshotPart $issues $Tolerant { Wait-DelegatedStoreClients }
    $buildkit = Read-DelegatedBuildkitState $Manifest $LogRoot $Name
    $usage = $buildkit.Usage
    Invoke-DelegatedSnapshotPart $issues $Tolerant { Assert-DelegatedStoreIdle -Usage $usage -History $buildkit.History }
    $containers = @(Invoke-DelegatedSnapshotPart $issues $Tolerant { Get-DelegatedContainerdInventory $Manifest $LogRoot $Name -Kind container -Tolerant:$Tolerant })
    $images = @(Invoke-DelegatedSnapshotPart $issues $Tolerant { Get-DelegatedContainerdInventory $Manifest $LogRoot $Name -Kind image })
    $husks = @(if ($HuskSource) { Invoke-DelegatedSnapshotPart $issues $Tolerant { Get-DelegatedHuskInventory $HuskSource $LogRoot $Name } })
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Manifest.store_root))
    $free = $drive.AvailableFreeSpace
    if (-not $drive.IsReady -or $free -lt 0) { throw 'Free disk measurement is unknown.' }
    $summary = @(Get-DelegatedUsageSummary $usage)
    $regularBytes = [long](Measure-HostSum @($summary | Where-Object type -CEQ 'regular') private_unused_bytes)
    [pscustomobject]@{ Images = $images; Containers = $containers; CacheMounts = @($usage | Where-Object recordType -CEQ 'exec.cachemount' | ForEach-Object id); FreeBytes = $free; UnusedPrivateRegularBytes = $regularBytes
        Husks = $husks; HusksListed = [bool]$HuskSource; TotalBytes = $drive.TotalSize; Usage = $summary; Issues = $issues.ToArray() }
}

Export-ModuleMember -Function Invoke-DelegatedStoreCommand, Assert-DelegatedStoreIdle, Get-DelegatedStoreSnapshot, Get-DelegatedUsageSummary, Invoke-DelegatedLeakRelease
