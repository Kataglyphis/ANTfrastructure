#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# The only sanctioned host disk reclaim: allowlist only, report-only without -Apply; see docs/windows-builds.md § `Clear-DiskSpace.ps1`.

[CmdletBinding()]
param(
    # Actually delete. Without it this script only reports.
    [switch]$Apply,

    # Match the GiB units used by the build admission probes.
    [int]$KeepGB = 100,

    # Younger temp entries are left alone: a build in flight owns its temp.
    [ValidateRange(1, 3650)]
    [int]$TempOlderThanDays = 7,

    # Skip the "is a build running" refusal.
    [switch]$AllowDuringBuild,

    # Skip the daemon GC levers (container layers) and only handle files.
    [switch]$NoDaemonPrune,

    # Only renamed container stores; daemon GC is always disabled.
    [switch]$StoreHusksOnly,

    # Only what an unelevated user may delete: user temp, this checkout's scratch and -BuildTreeRoot; daemon GC is disabled.
    [switch]$UserScopeOnly,

    # Checkouts whose stale build trees go; ';' separates several, because -File binds a list as one string.
    [string[]]$BuildTreeRoot = @(),
    [string[]]$BuildTreeLeaf = @('build-clangcl-*'),
    [ValidateRange(1, 3650)]
    [int]$BuildTreeOlderThanDays = 3,

    # Folders whose idle children are agent scratch: each child goes only when every git tree in it is finished.
    [string[]]$ScratchRoot = @(),
    [ValidateRange(1, 3650)]
    [int]$ScratchOlderThanDays = 7,

    # With -UserScopeOnly: also finished agent work, that is <family folder>\_agents and the hub checkouts' git-ignored logs.
    [switch]$AgentWork,
    # The folders that hold the checkouts; without it the one around this checkout and the usual GitHub folders.
    [string[]]$FamilyFolder = @(),

    # With -StoreHusksOnly: delete only these reviewed husks; each must still be eligible.
    [string[]]$HuskPath = @(),

    # Also write the resolved plan to this JSON file, for the delegated storage report.
    [string]$PlanJson = '',

    # Restrict this run to explicitly selected Stevedore image tags and/or regular BuildKit cache.
    [switch]$StevedoreOnly,
    [string[]]$ImageTag = @(),
    [string[]]$ExpectedImageId = @(),
    [string[]]$ExpectedImageManifest = @(),
    [string[]]$ContainerId = @(),
    [string[]]$ExpectedContainerImageId = @(),
    [switch]$RegularCache,
    # With -RegularCache: prune every unused regular record instead of stopping at -KeepGB free.
    [switch]$AllUnusedCache,
    [string]$StevedoreNamespace = 'buildkit',
    [string]$BuildkitAddress = 'npipe:////./pipe/buildkitd',
    [string]$ContainerdAddress = '\\.\pipe\containerd-containerd'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$script:cleanupBoundParameters = @($PSBoundParameters.Keys)

$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsHostMaintenance.Common.psm1')
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsHostMaintenance.TreeDelete.psm1')
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsHostElevation.Common.psm1')
# The elevated task's sealed copy runs only these two modes and has no such module.
if (-not ($StoreHusksOnly -or $StevedoreOnly)) { foreach ($name in 'WindowsHostMaintenance.AgentWork', 'WindowsWslc.Common') { Import-Module (Join-Path $scriptAssetRoot "modules\$name.psm1") } }

# A renamed store is kept a week for recovery and must be owned by SYSTEM or Administrators: users can create look-alikes in ProgramData.
function Get-StoreHuskPolicy {
    return [pscustomobject]@{ RecoveryDays = 7; TrustedOwner = @('S-1-5-18', 'S-1-5-32-544') }
}

# The allowlist, root plus leaf pattern per rule, is the whole security boundary: adding a rule is a reviewed change.
function Get-ReclaimRules {
    param([int]$TempAgeDays = 7, [switch]$StoreHusksOnly, [switch]$UserScopeOnly,
        [string[]]$BuildTreeRoot = @(), [string[]]$BuildTreeLeaf = @('build-clangcl-*'), [int]$BuildTreeAgeDays = 3,
        [string[]]$ScratchRoot = @(), [int]$ScratchAgeDays = 7, [string[]]$LogsFamilyFolder = @())

    $repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
    $huskDays = (Get-StoreHuskPolicy).RecoveryDays

    $rules = @()
    if (-not $UserScopeOnly) {
        $rules += @(
        # --- dead container-store husks (renamed aside, never read again) ---
        @{ Root = 'C:\ProgramData'; Leaf = 'containerd.bak-*'; Kind = 'Directory'; MinAgeDays = $huskDays; Store = $true; What = 'containerd store husk' }
        @{ Root = 'C:\ProgramData'; Leaf = 'buildkitd.bak-*'; Kind = 'Directory'; MinAgeDays = $huskDays; Store = $true; What = 'buildkitd store husk' }
        @{ Root = 'C:\ProgramData'; Leaf = 'Docker.bak-*'; Kind = 'Directory'; MinAgeDays = $huskDays; Store = $true; What = 'docker store husk' }
        )
    }
    # The daily task's copy lies in no checkout, so the out folder above it is somebody else's.
    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot 'windows/scripts/host'))) { $repoRoot = '' }
    $out = if ($repoRoot) { Join-Path $repoRoot 'out' }
    $checkoutScratch = @(
        @{ Root = $out; Leaf = 'build-logs-*'; Kind = 'Any'; MinAgeDays = 3; What = 'archived build logs' }
        @{ Root = $out; Leaf = 'probe-*'; Kind = 'Directory'; MinAgeDays = 3; What = 'diagnostic probe scratch' }
    )
    # Session scratch and crash dumps have rules of their own, so the general temp rule leaves their folders alone.
    $userTemp = @{ Root = $env:TEMP; Leaf = '*'; Kind = 'Any'; MinAgeDays = $TempAgeDays; What = 'user temp'; Except = @('claude', 'wslc-crashes', 'wsl-crashes') }
    if ($UserScopeOnly) {
        $rules += @($userTemp) + $checkoutScratch
    } elseif (-not $StoreHusksOnly) {
        $rules += @(
        @{ Root = 'C:\ProgramData\kataglyphis'; Leaf = 'logs-*'; Kind = 'Any'; MinAgeDays = 7; What = 'rotated host-tool logs' }

        # --- temp: regenerable by definition, but AGE-GATED ---
        $userTemp
        @{ Root = 'C:\Windows\Temp'; Leaf = '*'; Kind = 'Any'; MinAgeDays = $TempAgeDays; What = 'Windows temp' }
        ) + $checkoutScratch
    }
    if (-not $StoreHusksOnly) { $rules += @(Get-SessionTempRule -Temp $env:TEMP -AgeDays $ScratchAgeDays) }
    foreach ($root in $BuildTreeRoot) {
        foreach ($leaf in $BuildTreeLeaf) { $rules += @{ Root = $root; Leaf = $leaf; Kind = 'Directory'; MinAgeDays = $BuildTreeAgeDays; What = 'stale build tree' } }
    }
    foreach ($root in $ScratchRoot) {
        $rules += New-AgentFolderRule -Root $root -AgeDays $ScratchAgeDays -What 'agent scratch'
    }
    if ($LogsFamilyFolder.Count) { $rules += @(Get-HubLogRule -FamilyFolder $LogsFamilyFolder) }

    # A rule without a root is dropped, never resolved against the current directory.
    return @($rules | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Root) })
}

# The hard no
function Get-ProtectedRoots {
    $repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
    return @(
        'C:\Program Files'
        'C:\Program Files (x86)'
        'C:\Windows'
        'C:\Users'
        'C:\ProgramData'
        'C:\ProgramData\Package Cache'
        $env:USERPROFILE
        $env:APPDATA
        $env:LOCALAPPDATA
        $repoRoot
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
}

function Test-Protected {
    # True when $Path is or contains a protected root; below one is fine, which keeps the TEMP rules legal.
    param([Parameter(Mandatory)][string]$Path)

    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    if ($full.Length -le 3) { return $true }          # any drive root, always

    foreach ($p in (Get-ProtectedRoots)) {
        $prot = [IO.Path]::GetFullPath($p).TrimEnd('\')
        if ($full -ieq $prot) { return $true }
        if ($prot.StartsWith($full + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Test-HasReparsePoint {
    # A junction or symlink lets a recursive delete tunnel out of the allowlist; cannot tell = unsafe.
    param([Parameter(Mandatory)][string]$Path)
    try {
        $self = Get-HostNonReparseItem -Path $Path
        if (-not $self.PSIsContainer) { return $false }
        $links = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -Attributes ReparsePoint -ErrorAction Stop)
        return ($links.Count -gt 0)
    } catch { return $true }
}

function Split-ReclaimList {
    # One value per entry, from repeated values and ';'-joined ones alike.
    param([AllowEmptyCollection()][string[]]$Values)
    $options = [StringSplitOptions]::RemoveEmptyEntries -bor [StringSplitOptions]::TrimEntries
    return @(($Values -join ';').Split(';', $options))
}

function Assert-ReclaimRoot {
    # A root on or above a protected folder, or off the system disk, would offer someone's data.
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$What)
    if (Test-Protected $Root) { throw "$What root is or holds a protected root: $Root" }
    $why = Get-ReclaimDiskRefusal -Path $Root
    if ($why) { throw "No reclaim outside the system disk: $why ($Root)" }
}

function Assert-BuildTreeRoots {
    # A build-tree root must be a checkout, or its build-* children are someone's data.
    param([AllowEmptyCollection()][string[]]$Roots)
    foreach ($root in $Roots) {
        Assert-ReclaimRoot -Root $root -What 'Build-tree'
        if (-not (Test-Path -LiteralPath (Join-Path $root '.git'))) { throw "Build-tree root is not a git checkout: $root" }
    }
}

function Assert-ScratchRoots {
    # A scratch root that is a checkout would offer its own source folders.
    param([AllowEmptyCollection()][string[]]$Roots)
    foreach ($root in $Roots) {
        Assert-ReclaimRoot -Root $root -What 'Scratch'
        if (Test-Path -LiteralPath (Join-Path $root '.git')) { throw "Scratch root is itself a git checkout: $root" }
    }
}

function Get-GitLines {
    # stdout lines of one git call, or $null when git fails: a failed probe reads as unfinished, never as clean.
    param([Parameter(Mandatory)][string]$Repo, [Parameter(Mandatory)][string[]]$Arguments)
    $lines = @(Invoke-ReclaimGit -Repo $Repo -Arguments $Arguments | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] })
    if ($LASTEXITCODE -ne 0) { return $null }
    return ,$lines
}

function Test-PathInFolder {
    # The trailing separator keeps C:\ab from counting as inside C:\a; NTFS paths compare case-insensitively.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Folder)
    $full = foreach ($p in $Path, $Folder) { [IO.Path]::GetFullPath($p).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar }
    return $full[0].StartsWith($full[1], [StringComparison]::OrdinalIgnoreCase)
}

function Get-UnfinishedRepoReason {
    # Why one git tree still holds work: changes, a stash, commits on no remote, or a worktree outside the folder.
    param([Parameter(Mandatory)][string]$Repo, [Parameter(Mandatory)][string]$Folder)
    if ((Get-GitLines -Repo $Repo -Arguments @('rev-parse', '--is-bare-repository')) -contains 'true') { return "a bare repository, whose branches may exist nowhere else: $Repo" }
    $checks = @(
        @{ Args = @('status', '--porcelain', '--untracked-files=normal', '--ignore-submodules=none'); Why = 'uncommitted or untracked changes' }
        @{ Args = @('stash', 'list'); Why = 'a stash' }
        @{ Args = @('rev-list', '-n', '1', '--branches', 'HEAD', '--not', '--remotes'); Why = 'commits on no remote' }
    )
    foreach ($check in $checks) {
        $lines = Get-GitLines -Repo $Repo -Arguments $check.Args
        if ($null -eq $lines) { return "git cannot read $Repo" }
        if ($lines.Count) { return "$($check.Why) in $Repo" }
    }
    $trees = Get-GitLines -Repo $Repo -Arguments @('worktree', 'list', '--porcelain')
    if ($null -eq $trees) { return "git cannot read $Repo" }
    foreach ($line in @($trees | Where-Object { $_ -like 'worktree *' })) {
        $tree = $line.Substring(9)
        if (-not (Test-PathInFolder -Path $tree -Folder $Folder)) { return "a worktree outside the folder: $tree" }
    }
    return ''
}

function Get-UnfinishedScratchReason {
    # '' when the folder may go: no running program inside it and every git tree in it finished.
    param([Parameter(Mandatory)][string]$Path, [string[]]$GitTree = (Get-ReclaimTreeFacts -Path $Path).GitTrees)
    # One read per program: its path is empty once it has exited.
    $running = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $_.Path } | Where-Object { $_ -and (Test-PathInFolder -Path $_ -Folder $Path) })
    if ($running.Count) { return "a running program: $($running[0])" }
    foreach ($tree in $GitTree) {
        $why = Get-UnfinishedRepoReason -Repo $tree -Folder $Path
        if ($why) { return $why }
    }
    if ($AllowDuringBuild) { return '' }
    return Get-WslUseReason -Path $Path
}

function Get-ReclaimKeepReason {
    # '' when an old entry may go; the cheap answers come first.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][Collections.IDictionary]$Rule, [Parameter(Mandatory)]$Facts)
    if ($Facts.Unreadable) { return "part of it cannot be read: $($Facts.Unreadable)" }
    if ($Facts.Linked) { return 'it holds a junction or symlink' }
    if ($Rule.Contains('Named')) {
        if ($null -eq $Rule.Named) { return 'git cannot tell which folders the documents name' }
        # The search can take minutes, and a folder may cross the age limit meanwhile.
        if ($Rule.Asked -notcontains (Split-Path -Leaf $Path)) { return 'the documents were not searched for it' }
        if ($Rule.Named -contains (Split-Path -Leaf $Path)) { return 'a document names it' }
    }
    if ($Facts.SavedWork) { return 'it holds a git bundle or a patch' }
    $why = if ($Rule.Contains('Live')) { Get-LiveSessionReason -Path $Path -Live $Rule.Live }
    if ($why) { return $why }
    # A git tree is somebody's work wherever it lies, in plain temp too.
    if ($Facts.GitTrees.Count -or $Rule.What -like 'agent *' -or $Rule.What -eq 'session scratch') { return Get-UnfinishedScratchReason -Path $Path -GitTree $Facts.GitTrees }
    return ''
}

function Get-StoreHuskStamp {
    param([Parameter(Mandatory)][string]$Name)
    $match = [regex]::Match($Name, '^(?:containerd|buildkitd|docker)\.bak-(\d{8}-\d{6})$', 'IgnoreCase')
    $stamp = [datetime]::MinValue
    if (-not $match.Success) { return $null }
    if (-not [datetime]::TryParseExact($match.Groups[1].Value, 'yyyyMMdd-HHmmss', [cultureinfo]::InvariantCulture, 'None', [ref]$stamp)) { return $null }
    return $stamp
}

function Get-StoreHuskOwner {
    param([Parameter(Mandatory)][string]$Path)
    try { return (Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value }
    catch { return 'unreadable' }
}

function Get-StoreHuskVolumes {
    # Listing the husk first fails loudly on an unreadable tree instead of reading as "no volumes".
    param([Parameter(Mandatory)][string]$Path)
    $folder = @(Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction Stop | Where-Object Name -EQ 'volumes')
    if (-not $folder.Count) { return @() }
    return @(Get-ChildItem -LiteralPath $folder[0].FullName -Directory -Force -ErrorAction Stop | ForEach-Object Name)
}

function New-StoreHuskVerdict {
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$Reason = '', [double]$AgeDays = -1)
    return [pscustomobject]@{ Path = $Path; Eligible = $Reason -ceq ''; Reason = $Reason; AgeDays = [math]::Round($AgeDays, 1) }
}

function Get-StoreHuskVerdict {
    param([Parameter(Mandatory)][string]$Path, [datetime]$Now = (Get-Date), [int]$MinAgeDays = (Get-StoreHuskPolicy).RecoveryDays,
        [string[]]$TrustedOwner = (Get-StoreHuskPolicy).TrustedOwner)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or -not $item.PSIsContainer) { return New-StoreHuskVerdict $Path 'a link or a file is never a store husk' }
    $stamp = Get-StoreHuskStamp $item.Name
    if ($null -eq $stamp) { return New-StoreHuskVerdict $Path 'the name carries no valid rename stamp' }
    $age = ($Now - $stamp).TotalDays
    if ($age -lt $MinAgeDays) { return New-StoreHuskVerdict $Path ('renamed {0:N1} days ago; kept {1} days for recovery' -f $age, $MinAgeDays) $age }
    $owner = Get-StoreHuskOwner $Path
    if ($owner -cnotin $TrustedOwner) { return New-StoreHuskVerdict $Path "owner '$owner' is not trusted" $age }
    try { $volumes = @(Get-StoreHuskVolumes $Path) }
    catch { return New-StoreHuskVerdict $Path ('contents unreadable: ' + $_.Exception.Message) $age }
    if ($volumes.Count) { return New-StoreHuskVerdict $Path ('holds named volumes: ' + ($volumes -join ', ')) $age }
    return New-StoreHuskVerdict $Path '' $age
}

function Remove-StoreHusk {
    # The verdict is taken again here: the plan may be minutes old.
    param([Parameter(Mandatory)][string]$Path, [datetime]$Now = (Get-Date), [string[]]$TrustedOwner = (Get-StoreHuskPolicy).TrustedOwner, [switch]$UseBackupPrivileges)
    $verdict = Get-StoreHuskVerdict -Path $Path -Now $Now -TrustedOwner $TrustedOwner
    if (-not $verdict.Eligible) { throw "Store husk is not eligible ($($verdict.Reason)): $Path" }
    return Remove-HostTreeNoFollow -Path $Path -UseBackupPrivileges:$UseBackupPrivileges
}

function Get-StoreHuskSizeGB {
    param([Parameter(Mandatory)][string]$Path)
    try { return [math]::Round((Measure-HostTreeNoFollow -Path $Path -UseBackupPrivileges:(Test-Elevated)).Bytes / 1GB, 3) }
    catch { return 0.0 }
}

function New-ReclaimPlanEntry {
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][Collections.IDictionary]$Rule, [datetime]$Now)
    if ($Rule['Store']) {
        $verdict = Get-StoreHuskVerdict -Path $Item.FullName -Now $Now -MinAgeDays $Rule.MinAgeDays
        return [pscustomobject]@{ Path = $Item.FullName; What = $Rule.What; AgeDays = $verdict.AgeDays; SizeGB = Get-StoreHuskSizeGB $Item.FullName
            Linked = $false; Store = $true; Eligible = $verdict.Eligible; Reason = $verdict.Reason }
    }
    # Aged by the newest write anywhere inside: work goes on deep in a tree while its top folder keeps an old date.
    $facts = Get-ReclaimTreeFacts -Path $Item.FullName -YoungerThan $Now.AddDays(-$Rule.MinAgeDays)
    if ($facts.Young) { return }
    $reason = Get-ReclaimKeepReason -Path $Item.FullName -Rule $Rule -Facts $facts
    [pscustomobject]@{ Path = $Item.FullName; What = $Rule.What; AgeDays = [math]::Round(($Now.ToUniversalTime() - $facts.NewestUtc).TotalDays, 1)
        SizeGB = [math]::Round($facts.Bytes / 1GB, 3); Linked = $facts.Linked; Store = $false; Eligible = -not $reason; Reason = $reason }
}

function Get-ReclaimPlan {
    # Resolves the given rule table into candidates, so tests can pass their own.
    param([Parameter(Mandatory)][object[]]$Rules)

    $now = Get-Date
    $plan = @()
    foreach ($rule in $Rules) {
        if (-not (Test-Path -LiteralPath $rule.Root)) { continue }
        $why = if (-not $rule['Store']) { Get-ReclaimDiskRefusal -Path $rule.Root }
        if ($why) { Write-HostMaintenanceMessage ('KEEP - {0}: {1}' -f $why, $rule.Root) 'Yellow'; continue }
        Write-HostMaintenanceMessage ('reading {0}: {1}' -f $rule.What, $rule.Root) 'DarkGray'

        $params = @{ LiteralPath = $rule.Root; Filter = $rule.Leaf; Force = $true; ErrorAction = 'SilentlyContinue' }
        if ($rule.Kind -in 'Directory', 'File') { $params[$rule.Kind] = $true }
        foreach ($h in @(Get-ChildItem @params | Where-Object Name -NotIn @($rule['Except']))) { $plan += @(New-ReclaimPlanEntry -Item $h -Rule $rule -Now $now) }
    }
    return @($plan)
}

function Select-StoreHuskPlan {
    param([AllowEmptyCollection()][object[]]$Plan = @(), [AllowEmptyCollection()][string[]]$HuskPath = @())
    if (-not $HuskPath.Count) { return $Plan }
    Assert-HostDistinct $HuskPath 'Duplicate store husk selection.'
    foreach ($path in $HuskPath) {
        $entry = @($Plan | Where-Object { $_.Store -and $_.Path -ieq $path })
        if ($entry.Count -ne 1) { throw "Selected path is not an allow-listed store husk: $path" }
        if (-not $entry[0].Eligible) { throw "Selected store husk is not eligible ($($entry[0].Reason)): $path" }
        $entry[0]
    }
}

function Write-ReclaimPlanJson {
    param([AllowEmptyCollection()][object[]]$Plan, [Parameter(Mandatory)][string]$Path)
    $rows = @($Plan | Select-Object Path, What, Store, Eligible, Reason, AgeDays, SizeGB)
    ConvertTo-Json -InputObject $rows -Depth 4 | Set-Content -LiteralPath $Path -Encoding utf8 -ErrorAction Stop
}

function Write-ReclaimPlanSummary {
    param([AllowEmptyCollection()][object[]]$Plan)
    if ($plan.Count -eq 0) {
        Write-HostMaintenanceMessage 'no allow-listed candidates on this host - nothing for the file half to do.' 'Green'
    } else {
        $plan | Sort-Object SizeGB -Descending | Select-Object -First 40 | Format-Table -AutoSize @(
            @{ n = 'GB'; e = { $_.SizeGB } }
            @{ n = 'age(d)'; e = { $_.AgeDays } }
            @{ n = 'verdict'; e = { if ($_.Eligible) { 'delete' } else { 'KEEP' } } }
            @{ n = 'path'; e = { $_.Path } }
            @{ n = 'what'; e = { $_.What } }
        ) | Out-String | Write-Host
        if ($plan.Count -gt 40) { Write-HostMaintenanceMessage ('... and {0} more (not truncated at delete time)' -f ($plan.Count - 40)) 'DarkGray' }

        foreach ($kept in ($plan | Where-Object { -not $_.Eligible })) {
            Write-HostMaintenanceMessage ('KEEP - {0}: {1}' -f $kept.Reason, $kept.Path) 'Yellow'
        }
        $deletable = @($plan | Where-Object { $_.Eligible })
        Write-HostMaintenanceMessage ('total allow-listed: {0} GB across {1} entries ({2} kept)' -f
            [math]::Round((Measure-HostSum $deletable SizeGB), 2), $deletable.Count,
            ($plan.Count - $deletable.Count)) 'Yellow'
    }

}

function Get-BuildkitFreeTargetMB {
    # Buildctl uses decimal MB while PowerShell disk admission uses GiB.
    param([int]$GiB)
    return [long][math]::Ceiling(([decimal]$GiB * 1GB) / 1000000)
}

function Write-DaemonPruneAdvice {
    param([bool]$DaemonPrune, [int]$KeepGB)
    if ($daemonPrune) {
        Write-HostMaintenanceMessage '== unused container layers (the big lever) ==' 'Cyan'
        try {
            $df = & docker system df 2>&1
            if ($LASTEXITCODE -eq 0) { $df | ForEach-Object { Write-Host ('  ' + $_) } }
            else { Write-HostMaintenanceMessage '  docker reachable but `system df` failed - run it in an elevated shell for the layer report.' 'DarkGray' }
        } catch { Write-HostMaintenanceMessage '  docker not on PATH in this shell - no layer report (the prune levers below still apply).' 'DarkGray' }
        Write-HostMaintenanceMessage ('levers: buildctl prune --free-storage {0}  |  docker image prune -f' -f (Get-BuildkitFreeTargetMB -GiB $KeepGB))
        Write-HostMaintenanceMessage 'Cache hits do not refresh lastUsedAt, so a size or age prune can evict a warm chain''s base. See docs\failure-modes.md.'
        Write-HostMaintenanceMessage 'The file allowlist excludes compile caches; daemon GC is separate. Use -StoreHusksOnly to disable it.' 'DarkGray'
    }

}

function Invoke-ReclaimDaemonPrune {
    param([bool]$DaemonPrune, [int]$KeepGB)
    if ($daemonPrune) {
        Write-HostMaintenanceMessage '== pruning unused container layers ==' 'Cyan'
        $freeTargetMB = Get-BuildkitFreeTargetMB -GiB $KeepGB
        try {
            & buildctl prune --free-storage $freeTargetMB
            Write-HostMaintenanceMessage ('  buildctl exit: ' + $LASTEXITCODE)
        } catch { Write-HostMaintenanceMessage ('  buildctl unavailable: ' + $_.Exception.Message) 'Yellow' }
        try {
            & docker image prune -f
            Write-HostMaintenanceMessage ('  docker image prune exit: ' + $LASTEXITCODE)
        } catch { Write-HostMaintenanceMessage ('  docker unavailable: ' + $_.Exception.Message) 'Yellow' }
    }

}

# Main
function Get-StevedoreTargets {
    param([string[]]$Tags, [string[]]$Ids, [switch]$Container, [string[]]$Manifests = @())
    $kind = if ($Container) { 'container' } else { 'image tag' }
    Assert-HostIdentityPairs -Values $Tags -ExpectedIds $Ids -Kind $kind
    if ($Manifests.Count -and ($Container -or $Manifests.Count -ne $Tags.Count)) { throw 'One expected manifest per image tag is required.' }
    for ($i = 0; $i -lt $Tags.Count; $i++) {
        if ($Container) {
            $nerdctl = $Tags[$i] -cmatch '^[0-9a-f]{64}$' -and $Ids[$i] -cmatch '^sha256:[0-9a-f]{64}$'
            $buildStep = $Tags[$i] -cmatch '^[0-9a-z]{25}$' -and $Ids[$i] -ceq ''
            if (-not ($nerdctl -or $buildStep)) { throw 'Full container and image IDs are required.' }
            [pscustomobject]@{ Id = $Tags[$i]; Image = $Ids[$i] }
        } else {
            if ($Tags[$i] -cnotmatch '^[a-z0-9][a-z0-9._:/-]*:[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$') { throw "Invalid explicit image tag: $($Tags[$i])" }
            if ($Ids[$i] -cnotmatch '^sha256:[0-9a-f]{64}$') { throw 'Expected image ID must be a full lowercase sha256 ID.' }
            $target = [pscustomobject]@{ Tag = $Tags[$i]; Id = $Ids[$i] }
            if ($Manifests.Count) {
                if ($Manifests[$i] -cnotmatch '^sha256:[0-9a-f]{64}$') { throw 'Expected image manifest must be a full lowercase sha256 ID.' }
                $target | Add-Member -MemberType NoteProperty -Name Manifest -Value $Manifests[$i]
            }
            $target
        }
    }
}

function Get-StevedoreInspection {
    param($Store, [string]$Kind, [string]$Value)
    $raw = @(Invoke-StevedoreRead -Store $Store -Arguments @($Kind, 'inspect', $Value) -FailureMessage "$Kind inspection failed: $Value")
    $items = @(ConvertFrom-StevedoreJson -Raw $raw -Context "$Kind inspection")
    if ($items.Count -ne 1) { throw "$Kind inspection is incomplete." }
    return $items[0]
}

function Assert-StevedoreContainerTarget {
    param($Store, $Target)
    $record = ConvertTo-HostContainerRecord -Container (Get-StevedoreInspection -Store $Store -Kind 'container' -Value $Target.Id)
    $retirable = $record.Disposable -or $record.Kind -ceq 'buildkit-step'
    if ($record.Id -cne $Target.Id -or $record.Image -cne $Target.Image -or $record.Running -or -not $retirable -or $record.Status -cnotin @('created', 'exited', 'stopped', 'dead')) {
        throw 'Container changed, is active, or is not explicitly disposable.'
    }
}


function ConvertFrom-StevedoreJson {
    param([string[]]$Raw, [string]$Context)
    try { $Raw | ConvertFrom-Json -ErrorAction Stop } catch { throw "Invalid $Context response." }
}

function Assert-BuildkitIdle {
    param([string]$Buildctl, [string]$Address)
    foreach ($record in @(Get-BuildkitUsageRecords -Buildctl $Buildctl -Address $Address)) {
        if ($null -eq $record.PSObject.Properties['inUse'] -or $record.inUse -isnot [bool]) {
            throw 'BuildKit usage response has no valid inUse value.'
        }
        if ($record.inUse) { throw 'BuildKit has in-use records; refusing cleanup.' }
    }
}

function Get-ContainerClient {
    # The programs that stop every delete while one runs.
    @(Get-Process -Name docker, nerdctl, buildctl -ErrorAction SilentlyContinue)
}

function Assert-StevedoreIdle {
    param([string]$Buildctl, [string]$Address, $Store)
    if (@(Get-Process -Name docker,nerdctl,buildctl -ErrorAction SilentlyContinue).Count) {
        throw 'A container client is running; refusing Stevedore cleanup.'
    }
    $running = @(Invoke-StevedoreRead -Store $Store -Arguments @('ps', '--quiet', '--no-trunc') `
        -FailureMessage 'Cannot inspect Stevedore containers.')
    if (@($running | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count) {
        throw 'Stevedore containers are running; refusing cleanup.'
    }
    Assert-BuildkitIdle -Buildctl $Buildctl -Address $Address
}

function Get-StevedoreImageId {
    param($Store, [string]$Tag)
    $item = Get-StevedoreInspection -Store $Store -Kind 'image' -Value $Tag
    if ($null -eq $item.PSObject.Properties['Id']) { throw "Unexpected image inspection: $Tag" }
    return $item.Id
}

function Get-StevedoreImageManifest {
    param($Store, [string]$Tag)
    $raw = @(Invoke-StevedoreRead -Store $Store -Arguments @('images', '--no-trunc', '--format', '{{json .}}') -FailureMessage "Image listing failed: $Tag")
    $rows = @(ConvertTo-HostImageListing $raw 'image listing')
    $matched = @($rows | Where-Object { $_.Name -ceq $Tag })
    if ($matched.Count -ne 1 -or $matched[0].ID -isnot [string] -or $matched[0].ID -cnotmatch '^sha256:[0-9a-f]{64}$') {
        throw "Image manifest is unknown or changed: $Tag"
    }
    return $matched[0].ID
}

function Assert-StevedoreTarget {
    param($Store, $Target)
    if ((Get-StevedoreImageId -Store $Store -Tag $Target.Tag) -cne $Target.Id) {
        throw "Image changed since review: $($Target.Tag)"
    }
    $manifest = $Target.PSObject.Properties['Manifest']
    if ($null -ne $manifest -and $manifest.Value -and (Get-StevedoreImageManifest -Store $Store -Tag $Target.Tag) -cne $manifest.Value) {
        throw "Image changed since review: $($Target.Tag)"
    }
}

function Invoke-StevedoreRemoval {
    param($Store, [string]$Tag, [switch]$Container)
    $command = if ($Container) { 'rm' } else { 'rmi' }
    & $Store.Tool --address $Store.Address --namespace $Store.Namespace $command $Tag | Write-Host
    if ($LASTEXITCODE -ne 0) { throw "Selected $command removal failed: $Tag" }
}

function Invoke-StevedoreRegularPrune {
    param([string]$Buildctl, [string]$Address, [int]$TargetGB, [switch]$AllUnused)
    $limit = @(if (-not $AllUnused) { '--free-storage'; Get-BuildkitFreeTargetMB -GiB $TargetGB })
    & $Buildctl --addr $Address prune --filter 'type==regular' @limit | Write-Host
    if ($LASTEXITCODE -ne 0) { throw 'Regular BuildKit cache prune failed.' }
}

function Assert-StevedoreAdmin {
    Assert-HostAdministrator -Message 'Administrator rights are required.'
}

function Assert-StevedoreReclaimOptions {
    param([object[]]$Targets, [object[]]$Containers, [bool]$PruneRegular, [int]$TargetGB, [string]$Namespace, [string]$Address, [string]$ContainerdAddress)
    if (-not $Targets.Count -and -not $PruneRegular -and -not $Containers.Count) { throw 'Select image tags or -RegularCache.' }
    if ($TargetGB -lt 1 -or $TargetGB -gt 2097151) { throw 'KeepGB is outside the supported range.' }
    if ($Namespace -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9_.-]*$') { throw 'Invalid Stevedore namespace.' }
    if ($Address -notmatch '^(npipe|unix|tcp)://\S+$') { throw 'Invalid BuildKit address.' }
    if ($ContainerdAddress -notmatch '^(?:(npipe|unix|tcp)://\S+|\\\\\.\\pipe\\[^\s]+)$') { throw 'Invalid containerd address.' }
}

function Invoke-StevedoreReclaim {
    param([object[]]$Targets, [bool]$PruneRegular, [int]$TargetGB, [bool]$DoApply, [bool]$AllUnused = $false,
        [string]$Nerdctl, [string]$Buildctl, [string]$Namespace, [string]$Address, [string]$ContainerdAddress, [object[]]$Containers = @())
    Assert-StevedoreReclaimOptions -Targets $Targets -Containers $Containers -PruneRegular $PruneRegular -TargetGB $TargetGB -Namespace $Namespace -Address $Address -ContainerdAddress $ContainerdAddress
    $store = New-StevedoreStore -Tool $Nerdctl -Namespace $Namespace -Address $ContainerdAddress
    foreach ($container in $Containers) { Assert-StevedoreContainerTarget -Store $store -Target $container }
    foreach ($target in $Targets) {
        Assert-StevedoreTarget -Store $store -Target $target
        Write-HostMaintenanceMessage ("Stevedore tag: {0} ({1})" -f $target.Tag, $target.Id)
    }
    if ($PruneRegular) { Write-HostMaintenanceMessage ($(if ($AllUnused) { 'Unused regular BuildKit cache: all of it; cache mounts excluded.' } else { "Unused regular BuildKit cache: free-space target {0} GiB; cache mounts excluded." -f $TargetGB })) }
    if (-not $DoApply) { Write-HostMaintenanceMessage 'REPORT ONLY. Re-run with -Apply after review.'; return }
    Assert-StevedoreAdmin
    Assert-StevedoreIdle -Buildctl $Buildctl -Address $Address -Store $store
    foreach ($container in $Containers) {
        Assert-StevedoreIdle -Buildctl $Buildctl -Address $Address -Store $store
        Assert-StevedoreContainerTarget -Store $store -Target $container
        Invoke-StevedoreRemoval -Store $store -Tag $container.Id -Container
    }
    foreach ($target in $Targets) {
        Assert-StevedoreIdle -Buildctl $Buildctl -Address $Address -Store $store
        Assert-StevedoreTarget -Store $store -Target $target
        Invoke-StevedoreRemoval -Store $store -Tag $target.Tag
    }
    if ($PruneRegular) {
        Assert-StevedoreIdle -Buildctl $Buildctl -Address $Address -Store $store
        Invoke-StevedoreRegularPrune -Buildctl $Buildctl -Address $Address -TargetGB $TargetGB -AllUnused:$AllUnused
    }
}

function Assert-StevedoreSelectors {
    param([bool]$Selected, [string[]]$BoundParameters)
    if (-not $Selected) {
        foreach ($name in @('ImageTag', 'ExpectedImageId', 'ExpectedImageManifest', 'ContainerId', 'ExpectedContainerImageId', 'RegularCache', 'AllUnusedCache', 'StevedoreNamespace', 'BuildkitAddress', 'ContainerdAddress')) {
            if ($name -in $BoundParameters) { throw "$name requires -StevedoreOnly." }
        }
    }
}

function Invoke-StevedoreOnlyMode {
    if ($AllowDuringBuild -or $NoDaemonPrune -or $StoreHusksOnly -or $HuskPath.Count -or $PlanJson -or $UserScopeOnly -or $BuildTreeRoot.Count -or $ScratchRoot.Count) { throw 'StevedoreOnly cannot be combined with other cleanup selectors.' }
    $targets = @(Get-StevedoreTargets -Tags $ImageTag -Ids $ExpectedImageId -Manifests $ExpectedImageManifest)
    $containers = @(Get-StevedoreTargets -Tags $ContainerId -Ids $ExpectedContainerImageId -Container)
    $bin = Join-Path $env:ProgramFiles 'Stevedore\bin'
    if ($AllUnusedCache -and -not $RegularCache) { throw 'AllUnusedCache requires -RegularCache.' }
    Invoke-StevedoreReclaim -Targets $targets -PruneRegular ([bool]$RegularCache) -TargetGB $KeepGB -DoApply ([bool]$Apply) -AllUnused ([bool]$AllUnusedCache) `
        -Nerdctl (Join-Path $bin 'nerdctl.exe') -Buildctl (Join-Path $bin 'buildctl.exe') `
        -Namespace $StevedoreNamespace -Address $BuildkitAddress -ContainerdAddress $ContainerdAddress -Containers $containers
    return 0
}

function Remove-ReclaimStoreHusk {
    param([Parameter(Mandatory)]$Entry, [Parameter(Mandatory)]$Result)
    if (-not $Entry.Eligible) { Write-HostMaintenanceMessage ('KEEP ({0}): {1}' -f $Entry.Reason, $Entry.Path) 'Yellow'; return }
    try {
        $stats = Remove-StoreHusk -Path $Entry.Path -UseBackupPrivileges
        $Result.FreedGB += [math]::Round($stats.Bytes / 1GB, 3)
        Write-HostMaintenanceMessage ('deleted {0}: {1} files, {2} directories, {3} links unlinked, never followed' -f $Entry.Path, $stats.Files, $stats.Directories, $stats.Links)
    } catch {
        $Result.Failed++
        Write-HostMaintenanceMessage ('FAILED to delete store husk {0}: {1}' -f $Entry.Path, $_.Exception.Message) 'Red'
    }
}

function Test-ReclaimTargetRefused {
    # The plan check and the delete loop both ask, so a target that reaches the loop unchecked is still refused.
    param([Parameter(Mandatory)]$Entry, [Parameter(Mandatory)][string]$Message)
    if (-not (Test-Protected $Entry.Path)) { return $false }
    Write-HostMaintenanceMessage ($Message + $Entry.Path) 'Red'
    return $true
}

function Move-ReclaimFolderAside {
    # Returns the new path. Windows refuses the rename while anything inside is open, so a folder in use stays whole instead of half gone.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][datetime]$PlannedAt)
    $name = Split-Path -Leaf $Path
    $aside = "$Path.reclaim-$PID"
    Rename-Item -LiteralPath $Path -NewName "$name.reclaim-$PID" -ErrorAction Stop
    $facts = Get-ReclaimTreeFacts -Path $aside -YoungerThan $PlannedAt
    if ($facts.Young -or $facts.Linked -or $facts.Unreadable) {
        Rename-Item -LiteralPath $aside -NewName $name -ErrorAction Stop
        throw 'it changed after the plan was made'
    }
    return $aside
}

function Get-FreshKeepReason {
    # Asked again at delete time: work can land in agent folders, or their session can come back, between the plan and the delete.
    param([Parameter(Mandatory)]$Entry)
    if ($Entry.What -eq 'session scratch') {
        $why = Get-LiveSessionReason -Path $Entry.Path -Live (Get-LiveSession)
        if ($why) { return $why }
    }
    if ($Entry.What -in 'agent scratch', 'agent logs', 'session scratch') { return Get-UnfinishedScratchReason -Path $Entry.Path }
    return ''
}

function Invoke-ReclaimDeletion {
    param([AllowEmptyCollection()][object[]]$Plan, [datetime]$PlannedAt = (Get-Date))
    $result = [pscustomobject]@{ FreedGB = 0.0; Failed = 0 }
    foreach ($t in $Plan) {
        if (Test-ReclaimTargetRefused $t 'SKIP (protected): ') { continue }
        if ($t.Store) { Remove-ReclaimStoreHusk -Entry $t -Result $result; continue }
        if ($t.Linked -or (Test-HasReparsePoint $t.Path)) { Write-HostMaintenanceMessage ('SKIP (junction/symlink or unreadable tree): ' + $t.Path) 'Yellow'; continue }
        if (-not $t.Eligible) { continue }
        $why = Get-FreshKeepReason -Entry $t
        if ($why) { Write-HostMaintenanceMessage ('SKIP ({0}): {1}' -f $why, $t.Path) 'Yellow'; continue }
        $aside = "$($t.Path).reclaim-$PID"
        try {
            if (Test-Path -LiteralPath $t.Path -PathType Container) { $t.Path = Move-ReclaimFolderAside -Path $t.Path -PlannedAt $PlannedAt }
            Remove-Item -LiteralPath $t.Path -Recurse -Force -ErrorAction Stop
            $result.FreedGB += $t.SizeGB
        } catch {
            if (-not (Test-Path -LiteralPath $aside)) { Write-HostMaintenanceMessage ('left in place ({0}): {1}' -f $_.Exception.Message, $t.Path) 'DarkGray'; continue }
            # Set aside and still there: only a part of it may be left.
            $result.Failed++
            Write-HostMaintenanceMessage ('FAILED ({0}); the rest is in {1}' -f $_.Exception.Message, $aside) 'Red'
        }
    }
    return $result
}

# 2 when the switches or the build-tree and scratch roots refuse the run, $null when it may go on.
function Get-ReclaimArgumentRefusal {
    param([AllowEmptyCollection()][string[]]$BuildRoots, [AllowEmptyCollection()][string[]]$ScratchRoots)
    if ($HuskPath.Count -and -not $StoreHusksOnly) { throw 'HuskPath requires -StoreHusksOnly.' }
    if (($AgentWork -or $FamilyFolder.Count) -and -not $UserScopeOnly) { throw 'AgentWork and FamilyFolder require -UserScopeOnly.' }
    if ($StoreHusksOnly -and $UserScopeOnly) {
        Write-HostMaintenanceMessage 'StoreHusksOnly and UserScopeOnly select different rules; pick one.' 'Red'
        return 2
    }
    try { Assert-BuildTreeRoots -Roots $BuildRoots; Assert-ScratchRoots -Roots $ScratchRoots } catch {
        Write-HostMaintenanceMessage ('REFUSING THE WHOLE RUN: ' + $_.Exception.Message) 'Red'
        return 2
    }
    return $null
}

function Invoke-FreeDiskSpace {
    Assert-StevedoreSelectors -Selected ([bool]$StevedoreOnly) -BoundParameters $script:cleanupBoundParameters
    if ($StevedoreOnly) { return (Invoke-StevedoreOnlyMode) }
    $buildRoots = @(Split-ReclaimList -Values $BuildTreeRoot)
    $families = @(if ($AgentWork) { Get-FamilyFolder -Given (Split-ReclaimList -Values $FamilyFolder) })
    $scratchRoots = @(Split-ReclaimList -Values $ScratchRoot)
    $refusal = Get-ReclaimArgumentRefusal -BuildRoots $buildRoots -ScratchRoots $scratchRoots
    if ($null -ne $refusal) { return $refusal }
    # A found folder is no caller's mistake: a checkout is passed over here, a link by the plan, and the rest still runs.
    $agentRoots = @($families | ForEach-Object { Join-Path $_ '_agents' } | Where-Object { (Test-Path -LiteralPath $_) -and -not (Test-Path -LiteralPath (Join-Path $_ '.git')) })
    $scratchRoots = @($scratchRoots + $agentRoots | Sort-Object -Unique)
    Write-HostMaintenanceMessage '== resolving the allowlist ==' 'Cyan'
    $daemonPrune = -not ($NoDaemonPrune -or $StoreHusksOnly -or $UserScopeOnly)
    $plannedAt = Get-Date
    $resolved = @(Get-ReclaimPlan -Rules (Get-ReclaimRules -TempAgeDays $TempOlderThanDays -StoreHusksOnly:$StoreHusksOnly `
        -UserScopeOnly:$UserScopeOnly -BuildTreeRoot $buildRoots -BuildTreeLeaf (Split-ReclaimList -Values $BuildTreeLeaf) `
        -BuildTreeAgeDays $BuildTreeOlderThanDays -ScratchRoot $scratchRoots -ScratchAgeDays $ScratchOlderThanDays -LogsFamilyFolder $families))
    $plan = @(Select-StoreHuskPlan -Plan $resolved -HuskPath $HuskPath)

    # Fail closed: one target on a protected root means the resolution is wrong, so nothing runs.
    foreach ($t in $plan) {
        if (Test-ReclaimTargetRefused $t 'REFUSING THE WHOLE RUN: a resolved target lands on a protected root -> ') {
            Write-HostMaintenanceMessage 'The allowlist resolution is wrong. Fix the rule; do not bypass this.' 'Red'
            return 2
        }
    }

    Write-ReclaimPlanSummary -Plan $plan
    if ($PlanJson) { Write-ReclaimPlanJson -Plan $plan -Path $PlanJson }

    # ----------------------------------------------------- daemon levers ----
    Write-DaemonPruneAdvice -DaemonPrune $daemonPrune -KeepGB $KeepGB

    # ------------------------------------------------------- the delete -----
    $clients = @(if (-not $AllowDuringBuild) { Get-ContainerClient })
    if ($clients.Count) { Write-HostMaintenanceMessage "a container client runs ($($clients.Name -join ', ')): while it does, -Apply deletes nothing." 'Red' }
    if (-not $Apply) {
        Write-Host ''
        Write-HostMaintenanceMessage 'REPORT ONLY. Re-run with -Apply to delete the entries listed above.' 'Green'
        Write-HostMaintenanceMessage 'Nothing outside that list will EVER be touched by this script.' 'Green'
        return 0
    }

    if ($clients.Count) { return 1 }

    Invoke-ReclaimDaemonPrune -DaemonPrune $daemonPrune -KeepGB $KeepGB

    Write-HostMaintenanceMessage '== deleting allow-listed entries ==' 'Cyan'
    $deleted = Invoke-ReclaimDeletion -Plan $plan -PlannedAt $plannedAt

    Write-Host ''
    Write-HostMaintenanceMessage ('done - {0} GB returned from allow-listed entries.' -f [math]::Round($deleted.FreedGB, 2)) 'Green'
    Get-PSDrive C, D -ErrorAction SilentlyContinue |
        ForEach-Object { Write-HostMaintenanceMessage ('{0}: {1} GB free' -f $_.Name, [int]($_.Free / 1GB)) }
    if ($deleted.Failed) { Write-HostMaintenanceMessage ('{0} deletion(s) failed; see above.' -f $deleted.Failed) 'Red'; return 1 }
    return 0
}

# Dot-sourced (by the test suite) = definitions only, nothing runs.
if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-FreeDiskSpace)
}
