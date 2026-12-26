#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest
foreach ($moduleFile in @('WindowsHostMaintenance.Common.psm1', 'WindowsStevedoreDelegation.Security.psm1', 'WindowsStevedoreDelegation.Inventory.psm1', 'WindowsStevedoreDelegation.Policy.psm1')) {
    Import-Module (Join-Path $PSScriptRoot $moduleFile) -ErrorAction Stop
}

function New-DelegatedMaintenanceTask {
    param($Service, [string]$Root, [switch]$ReportOnly, [string]$OneShotApprovalSha256 = '')
    $definition = $Service.NewTask(0)
    $definition.Principal.UserId = 'SYSTEM'
    $definition.Principal.LogonType = 5
    $definition.Principal.RunLevel = 1
    $definition.Settings.Enabled = $false
    $definition.Settings.Hidden = $true
    $definition.Settings.MultipleInstances = 2
    $definition.Settings.ExecutionTimeLimit = 'PT0S'
    $definition.Settings.AllowHardTerminate = $false
    $definition.Settings.DisallowStartIfOnBatteries = $false
    $definition.Settings.StopIfGoingOnBatteries = $false
    $action = $definition.Actions.Create(0)
    $action.Path = Join-Path $Root 'runtime\pwsh.exe'
    $action.Arguments = '-NoLogo -NoProfile -NonInteractive -File "' + (Join-Path $Root 'Invoke-StevedoreMaintenanceWorker.ps1') + '"'
    if ($ReportOnly) { $action.Arguments += ' -ReportOnly' }
    if ($OneShotApprovalSha256) {
        if ($ReportOnly -or $OneShotApprovalSha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'A one-shot task needs a full approval hash and cannot be a report.' }
        $action.Arguments += ' -OneShotApprovalSha256 ' + $OneShotApprovalSha256
    }
    $action.WorkingDirectory = $Root
    return $definition
}

function Assert-DelegatedMaintenanceTaskDefinition {
    param($Actual, $Expected)
    if ($actual.Principal.UserId -notin @('SYSTEM', 'S-1-5-18') -or $actual.Principal.LogonType -ne 5 -or $actual.Principal.RunLevel -ne 1) { throw 'Task principal differs.' }
    if ($actual.Actions.Count -ne 1 -or $actual.Triggers.Count -ne 0 -or $actual.Settings.MultipleInstances -ne 2) { throw 'Task action or trigger scope differs.' }
    if ($actual.Settings.AllowHardTerminate -or $actual.Settings.ExecutionTimeLimit -cne 'PT0S' -or $actual.Settings.StopIfGoingOnBatteries -or $actual.Settings.DisallowStartIfOnBatteries) { throw 'Task lifetime policy differs.' }
    $action = $actual.Actions.Item(1)
    $expectedAction = $Expected.Actions.Item(1)
    if ($action.Path -cne $expectedAction.Path -or $action.Arguments -cne $expectedAction.Arguments -or $action.WorkingDirectory -cne $expectedAction.WorkingDirectory) { throw 'Task command differs.' }
}

function Assert-DelegatedMaintenanceTask {
    param($Task, $Expected, [string]$ReaderSid, [switch]$OneShot)
    $actual = $Task.Definition
    Assert-DelegatedMaintenanceTaskDefinition $actual $Expected
    $descriptor = [Security.AccessControl.RawSecurityDescriptor]::new($Task.GetSecurityDescriptor(7))
    if ($descriptor.Owner.Value -cne 'S-1-5-32-544') { throw 'Task owner differs.' }
    $reader = @($descriptor.DiscretionaryAcl | Where-Object { $_.SecurityIdentifier.Value -ceq $ReaderSid })
    $readerRights = if ($OneShot) { @(0x120089, [int]0x80000000) } else { @(0x1200a9, [int]0xa0000000) }
    $delegationError = if ($OneShot) { 'One-shot task delegation differs; reader needs read-only GR without TASK_EXECUTE.' } else { 'Task delegation differs.' }
    if ($reader.Count -ne 1 -or $reader[0].AceType -ne 'AccessAllowed' -or $reader[0].AccessMask -notin $readerRights) { throw $delegationError }
    foreach ($ace in $descriptor.DiscretionaryAcl) {
        if ($ace.SecurityIdentifier.Value -notin @('S-1-5-18', 'S-1-5-32-544', $ReaderSid)) { throw 'Unexpected task principal.' }
    }
}

function Assert-DelegatedMaintenanceOverlap {
    $service = Connect-DelegatedMaintenanceScheduler
    foreach ($path in @('\ANTfrastructureMaintenance\RegularCache', '\ANTfrastructureMaintenance\IdleRecovery', '\ANTfrastructureMaintenanceV2\InspectBuildStorage', '\ANTfrastructureMaintenanceV2\ReclaimBuildStorage', '\ANTfrastructureMaintenanceV2\ReclaimBuildStorageOneShot')) {
        try { $task = $service.GetFolder((Split-Path $path -Parent)).GetTask((Split-Path $path -Leaf)) }
        catch { if ($_.Exception.HResult -eq -2147024894) { continue }; throw }
        if ((Test-DelegatedMaintenanceTaskActive $task) -and $path -cne $script:DelegatedCurrentTask) { throw 'Another maintenance task is active.' }
    }
}

function Invoke-DelegatedCanonicalReclaim {
    param([string]$Root, $Plan, [switch]$Apply)
    $script = Join-Path $Root 'Clear-DiskSpace.ps1'
    if ($Plan.Images.Count -or $Plan.Containers.Count -or $Plan.RegularCache) {
        $options = @{
            StevedoreOnly = $true
            ImageTag = @($Plan.Images | ForEach-Object Tag)
            ExpectedImageId = @($Plan.Images | ForEach-Object Config)
            ExpectedImageManifest = @($Plan.Images | ForEach-Object Manifest)
            ContainerId = @($Plan.Containers | ForEach-Object Id)
            ExpectedContainerImageId = @($Plan.Containers | ForEach-Object Image)
            RegularCache = [bool]$Plan.RegularCache
            AllUnusedCache = [bool]$Plan.RegularCache
            KeepGB = Get-DelegatedFreeTargetGB
        }
        & $script @options -Apply:$Apply
        if ($LASTEXITCODE -ne 0) { throw 'Canonical reclaim refused or failed; retain the complete transcript.' }
    }
    if ($Plan.Husks.Count) {
        & $script -StoreHusksOnly -HuskPath @($Plan.Husks | ForEach-Object Path) -Apply:$Apply
        if ($LASTEXITCODE -ne 0) { throw 'Store husk reclaim refused or failed; retain the complete transcript.' }
    }
}

function Invoke-DelegatedReclaimStep {
    param([string]$Root, $Manifest, $Plan, $Snapshot, [string]$LogRoot)
    Invoke-DelegatedCanonicalReclaim -Root $Root -Plan $Plan
    Assert-DelegatedMaintenanceOverlap
    $fresh = Get-DelegatedStoreSnapshot $Manifest $LogRoot "pre-$($Plan.Step)"
    $unchanged = [pscustomobject]@{ PreservedImages = $Snapshot.Images; PreservedContainers = $Snapshot.Containers; CacheMounts = $Snapshot.CacheMounts }
    Assert-DelegatedPreservation -Plan $unchanged -Snapshot $fresh
    Invoke-DelegatedCanonicalReclaim -Root $Root -Plan $Plan -Apply
    # The next leftovers step needs a fresh husk list after a one-shot.
    $huskSource = if ($Plan.Step -ceq 'one-shot') { $Root } else { '' }
    $after = Get-DelegatedStoreSnapshot $Manifest $LogRoot "after-$($Plan.Step)" -HuskSource $huskSource
    Assert-DelegatedPreservation -Plan $Plan -Snapshot $after
    Assert-DelegatedHuskOutcome -Plan $Plan
    return $after
}

function Copy-DelegatedLadderSnapshot {
    param($Snapshot, $Plan)
    # Later rows drop earlier selections; free space and newly private cache remain estimates.
    $copy = $Snapshot.PSObject.Copy()
    $copy.Images = @(Get-HostUnselectedRecords $Snapshot.Images $Plan.Images 'Tag')
    $copy.Containers = @(Get-HostUnselectedRecords $Snapshot.Containers $Plan.Containers 'Id')
    $copy.Husks = @(Get-HostUnselectedRecords $Snapshot.Husks $Plan.Husks 'Path')
    return $copy
}

function Get-DelegatedLadderPreview {
    param([Parameter(Mandatory)]$Snapshot)
    $current = $Snapshot
    foreach ($step in Get-DelegatedReclaimSteps) {
        $plan = Get-DelegatedStepPlan -Step $step -Snapshot $current
        [pscustomobject]@{ step = $step; skip = (Get-DelegatedStepSkipReason -Plan $plan -Snapshot $current); images = @($plan.Images | ForEach-Object Tag)
            containers = @($plan.Containers | ForEach-Object Id); husks = @($plan.Husks | ForEach-Object Path); regular_cache = $plan.RegularCache }
        $current = Copy-DelegatedLadderSnapshot $current $plan
    }
}

function Get-DelegatedMaintenanceCurrentInstance {
    param($Service, [string]$TaskPath)
    $instances = @($Service.GetRunningTasks(1) | Where-Object Path -CEQ $TaskPath)
    $identity = [guid]::Empty
    if ($instances.Count -ne 1) { throw 'The original scheduled-task instance is unknown.' }
    if (-not [guid]::TryParse([string]$instances[0].InstanceGuid, [ref]$identity) -or $identity -eq [guid]::Empty) { throw 'The scheduled-task instance identity is unknown.' }
    return $identity.ToString('B')
}

function Get-DelegatedMaintenanceTaskName {
    param($Layout, [switch]$Preview, [string]$OneShotApprovalSha256 = '')
    if ($Preview) { return 'InspectBuildStorage' }
    if ($OneShotApprovalSha256) { return $Layout.OneShotTask }
    return $Layout.Task
}

function Assert-DelegatedOneShotPreviewRunId {
    param([string]$RunId)
    if ($RunId -cnotmatch '^[0-9A-Za-z][0-9A-Za-z-]{0,127}$') { throw 'One-shot preview run ID is invalid.' }
}

function Get-DelegatedOneShotPreviewApprovalHash {
    param($Manifest, [string]$RunId)
    $identities = @(Get-DelegatedMaintenanceOneShotIdentities $Manifest)
    if (-not $identities.Count) { return '' }
    Assert-DelegatedOneShotPreviewRunId $RunId
    $canonical = Get-DelegatedOneShotApprovalHash $Manifest
    return ConvertTo-HostSha256Hex "$canonical`nRunId=$RunId"
}

function Get-DelegatedOneShotPreviewReceiptHash {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-DelegatedOneShotOwnerApprovalPath {
    param([string]$Root, [string]$PreviewRunId)
    Assert-DelegatedOneShotPreviewRunId $PreviewRunId
    return Join-Path $Root ('logs\one-shot-approval-' + $PreviewRunId + '.json')
}

function Assert-DelegatedOneShotPreviewReceipt {
    param($Manifest, $Preview, [string]$ExpectedHash)
    if ($Preview.state -cne 'preview' -or $Preview.raw_exit -ne 0 -or -not $Preview.report_only -or
        -not $Preview.completed_utc -or $Preview.one_shot_approval_sha256 -cne $ExpectedHash) {
        throw 'One-shot approval needs a successful preview of the same identities.'
    }
    $installed = [datetimeoffset]$Manifest.installed_utc
    $started = [datetimeoffset]$Preview.started_utc
    if ($started.UtcDateTime -lt $installed.UtcDateTime) { throw 'One-shot preview predates the installed plan.' }
}

function Read-DelegatedOneShotPreviewApproval {
    param([string]$Root, $Manifest, [string]$ExpectedHash)
    $path = Join-Path $Root 'logs\latest-preview.json'
    if (-not (Test-Path -LiteralPath $path)) { throw 'One-shot Apply needs a successful preview first.' }
    $preview = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop
    Assert-DelegatedOneShotPreviewReceipt $Manifest $Preview $ExpectedHash
    return $path
}

function Assert-DelegatedOneShotOwnerApprovalTime {
    param($Manifest, $Preview, $Approval)
    $created = [datetimeoffset]$Approval.created_utc
    $expires = [datetimeoffset]$Approval.expires_utc
    $completed = [datetimeoffset]$Preview.completed_utc
    $installed = [datetimeoffset]$Manifest.installed_utc
    $now = [datetimeoffset]::UtcNow
    if ($expires -gt $created.AddMinutes(10)) { throw 'One-shot owner approval exceeds ten minutes.' }
    if ($created -lt $completed -or $created -lt $installed -or $created -gt $now -or $expires -le $created -or $expires -le $now) {
        throw 'One-shot owner approval is stale or predates the reviewed preview.'
    }
}

function Read-DelegatedOneShotOwnerApproval {
    param([string]$Root, $Manifest, $Preview, [string]$PreviewPath)
    $runId = [string]$Preview.run_id
    $path = Get-DelegatedOneShotOwnerApprovalPath $Root $runId
    if (-not (Test-Path -LiteralPath $path)) { throw 'One-shot Apply needs elevated owner approval first.' }
    Assert-DelegatedMaintenancePath $path -Trusted
    $approval = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop
    $previewHash = Get-DelegatedOneShotPreviewApprovalHash $Manifest $runId
    $identityHash = Get-DelegatedOneShotApprovalHash $Manifest
    $receiptHash = Get-DelegatedOneShotPreviewReceiptHash $PreviewPath
    if ($approval.schema -ne 1 -or $approval.preview_approval_sha256 -cne $previewHash -or
        $approval.identity_approval_sha256 -cne $identityHash -or $approval.preview_run_id -cne $runId -or
        $approval.preview_sha256 -cne $receiptHash -or $Preview.one_shot_preview_approval_sha256 -cne $previewHash) {
        throw 'One-shot owner approval does not match the reviewed preview.'
    }
    Assert-DelegatedOneShotOwnerApprovalTime $Manifest $Preview $approval
    return $path
}

function New-DelegatedOneShotOwnerApproval {
    param($Manifest, $Preview, [string]$PreviewPath, [string]$CreatedUtc, [string]$ExpiresUtc)
    $runId = [string]$Preview.run_id
    return [ordered]@{ schema = 1; preview_approval_sha256 = (Get-DelegatedOneShotPreviewApprovalHash $Manifest $runId);
        identity_approval_sha256 = (Get-DelegatedOneShotApprovalHash $Manifest); preview_run_id = $runId;
        preview_sha256 = (Get-DelegatedOneShotPreviewReceiptHash $PreviewPath); created_utc = $CreatedUtc; expires_utc = $ExpiresUtc }
}

function Write-DelegatedOneShotOwnerApproval {
    param([string]$Root, $Manifest, [string]$ApprovalSha256, [string]$PreviewRunId)
    if (-not $ApprovalSha256) { return }
    $identityHash = Get-DelegatedOneShotApprovalHash $Manifest
    $previewPath = Read-DelegatedOneShotPreviewApproval $Root $Manifest $identityHash
    $preview = Get-Content -LiteralPath $previewPath -Raw | ConvertFrom-Json -ErrorAction Stop
    if ($preview.run_id -cne $PreviewRunId) { throw 'One-shot approval names a different preview run.' }
    $expected = Get-DelegatedOneShotPreviewApprovalHash $Manifest $PreviewRunId
    if ($ApprovalSha256 -cne $expected) { throw 'One-shot approval does not match the reviewed preview.' }
    $path = Get-DelegatedOneShotOwnerApprovalPath $Root $PreviewRunId
    if (Test-Path -LiteralPath $path) {
        $null = Read-DelegatedOneShotOwnerApproval $Root $Manifest $preview $previewPath
        return $path
    }
    $now = [datetime]::UtcNow
    $approval = New-DelegatedOneShotOwnerApproval $Manifest $preview $previewPath $now.ToString('o') $now.AddMinutes(10).ToString('o')
    $stream = New-DelegatedMaintenanceFileStream $path $Manifest.reader_sid
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($approval | ConvertTo-Json))
        $stream.Write($bytes, 0, $bytes.Length)
    } finally { $stream.Dispose() }
    Assert-DelegatedMaintenancePath $path -Trusted
    return $path
}

function Assert-DelegatedWorkerOneShotApproval {
    param([string]$Root, $Manifest, [switch]$ReportOnly, [string]$OneShotApprovalSha256 = '')
    $identities = @(Get-DelegatedMaintenanceOneShotIdentities $Manifest)
    if ($ReportOnly) {
        if ($OneShotApprovalSha256) { throw 'A preview cannot carry one-shot approval.' }
        return $null
    }
    if (-not $OneShotApprovalSha256) {
        if ($identities.Count) { throw 'The recurring worker refuses an installed one-shot plan.' }
        return $null
    }
    if (-not $identities.Count) { throw 'The one-shot task has no installed plan.' }
    $expected = Get-DelegatedOneShotApprovalHash $Manifest
    if ($OneShotApprovalSha256 -cnotmatch '^[0-9a-f]{64}$' -or $OneShotApprovalSha256 -cne $expected) {
        throw 'One-shot task approval does not match the installed identities.'
    }
    $previewPath = Read-DelegatedOneShotPreviewApproval $Root $Manifest $expected
    $preview = Get-Content -LiteralPath $previewPath -Raw | ConvertFrom-Json -ErrorAction Stop
    return Read-DelegatedOneShotOwnerApproval $Root $Manifest $preview $previewPath
}

function Move-DelegatedOneShotPreview {
    param($Result, [string]$Root, $Manifest, [string]$ExpectedHash, [string]$LogRoot)
    if (-not $ExpectedHash) { return }
    # Revalidate both receipts under the maintenance lock so substitution cannot consume unapproved work.
    $previewPath = Read-DelegatedOneShotPreviewApproval $Root $Manifest $ExpectedHash
    $preview = Get-Content -LiteralPath $previewPath -Raw | ConvertFrom-Json -ErrorAction Stop
    $approvalPath = Read-DelegatedOneShotOwnerApproval $Root $Manifest $preview $previewPath
    Move-Item -LiteralPath $approvalPath -Destination (Join-Path $LogRoot 'owner-approval.json') -ErrorAction Stop
    Move-Item -LiteralPath $previewPath -Destination (Join-Path $LogRoot 'approval-preview.json') -ErrorAction Stop
    $Result.one_shot_approval_consumed = $true
    $Result.one_shot_preview_approval_sha256 = Get-DelegatedOneShotPreviewApprovalHash $Manifest $preview.run_id
    $Result.one_shot_preview_run_id = $preview.run_id
}

function Invoke-DelegatedMaintenanceWorker {
    param([Parameter(Mandatory)][string]$Root, [switch]$ReportOnly, [string]$OneShotApprovalSha256 = '')
    $manifest = Read-DelegatedMaintenanceManifest $Root
    $layout = Get-DelegatedMaintenanceLayout
    $taskName = Get-DelegatedMaintenanceTaskName $layout -Preview:$ReportOnly -OneShotApprovalSha256 $OneShotApprovalSha256
    $script:DelegatedCurrentTask = $layout.Folder + '\' + $taskName
    $run = [datetime]::UtcNow.ToString('yyyyMMddTHHmmssfffffffZ') + '-' + [guid]::NewGuid().ToString('N')
    $logRoot = Join-Path $Root ('logs\' + $run)
    $null = New-Item -ItemType Directory -Path $logRoot -ErrorAction Stop
    $previewApproval = if ($ReportOnly) { Get-DelegatedOneShotPreviewApprovalHash $manifest $run } else { '' }
    $result = [ordered]@{ state = 'failed'; raw_exit = 1; run_id = $run; started_utc = [datetime]::UtcNow.ToString('o'); completed_utc = $null;
        report_only = $ReportOnly.IsPresent; worker_pid = $PID; task_instance = $null; case = $logRoot; before = $null; after = $null;
        plan = $null; steps = @(); preservation_verified = $false; target_met = $false; buildkit_restarted = $false;
        one_shot_approval_sha256 = Get-DelegatedOneShotApprovalHash $manifest; one_shot_preview_approval_sha256 = $previewApproval;
        one_shot_preview_run_id = $null; one_shot_approval_consumed = $false; ladder_estimate = $false; error = $null }
    $transcript = $false
    $lock = $null
    try {
        $lock = Open-ExclusiveFile -LiteralPath (Join-Path $Root 'maintenance.lock') -Mode OpenOrCreate
        $null = Assert-DelegatedWorkerOneShotApproval -Root $Root -Manifest $manifest -ReportOnly:$ReportOnly -OneShotApprovalSha256 $OneShotApprovalSha256
        $null = Start-Transcript -LiteralPath (Join-Path $logRoot 'console.log') -ErrorAction Stop
        $transcript = $true
        $service = Connect-DelegatedMaintenanceScheduler
        $result.task_instance = Get-DelegatedMaintenanceCurrentInstance $service $script:DelegatedCurrentTask
        Assert-DelegatedMaintenanceOverlap
        if (-not $ReportOnly) { $result.buildkit_restarted = Invoke-DelegatedLeakRelease $manifest $logRoot }
        $result.before = Get-DelegatedStoreSnapshot $manifest $logRoot 'before' -HuskSource $Root -Tolerant:$ReportOnly
        $result.plan = Get-DelegatedRetirementPlan $result.before
        if ($ReportOnly) { Complete-DelegatedMaintenancePreview $result }
        else {
            Move-DelegatedOneShotPreview $result $Root $manifest $result.one_shot_approval_sha256 $logRoot
            Complete-DelegatedMaintenanceRun -Root $Root -Manifest $manifest -Result $result -LogRoot $logRoot
        }
    } catch { $result.error = $_.Exception.Message; Write-Host ($_ | Out-String) }
    finally {
        try {
            if ($transcript) { try { $null = Stop-Transcript -ErrorAction Stop } catch { $result.state = 'failed'; $result.raw_exit = 1; $result.error = 'Transcript finalization failed.' } }
            $result.completed_utc = [datetime]::UtcNow.ToString('o')
            $json = $result | ConvertTo-Json -Depth 12
            $json | Set-Content -LiteralPath (Join-Path $logRoot 'result.json') -Encoding utf8 -ErrorAction Stop
            # A worker without the lock must not replace a valid preview; publication stays inside the critical section.
            if ($null -ne $lock) {
                $latest = if ($ReportOnly) { 'latest-preview.json' } else { 'latest.json' }
                $temporary = Join-Path $Root ('logs\' + $run + '.tmp')
                $json | Set-Content -LiteralPath $temporary -Encoding utf8 -ErrorAction Stop
                Move-Item -LiteralPath $temporary -Destination (Join-Path $Root "logs\$latest") -Force -ErrorAction Stop
            }
        } finally {
            if ($null -ne $lock) { $lock.Dispose() }
        }
    }
    return [pscustomobject]$result
}

function Complete-DelegatedMaintenancePreview {
    param($Result)
    $Result.steps = @(Get-DelegatedLadderPreview $Result.before)
    $Result.ladder_estimate = $true
    $Result.target_met = $Result.before.FreeBytes -ge (Get-DelegatedFreeTargetGB) * 1GB
    $Result.state = 'preview'
    $Result.raw_exit = 0
}

function Complete-DelegatedMaintenanceRun {
    param([string]$Root, $Manifest, $Result, [string]$LogRoot)
    $current = $Result.before
    # Live in the result, so a step that throws still leaves the receipts before it, and its own start, in result.json.
    $receipts = [Collections.Generic.List[object]]::new()
    $Result.steps = $receipts
    foreach ($step in Get-DelegatedReclaimSteps) {
        $plan = Get-DelegatedStepPlan -Step $step -Snapshot $current
        $skip = Get-DelegatedStepSkipReason -Plan $plan -Snapshot $current
        if ($skip) { $receipts.Add([pscustomobject]@{ step = $step; state = 'skipped'; reason = $skip }); continue }
        $receipt = [pscustomobject]@{ step = $step; state = 'started'; images = $plan.Images.Count; containers = $plan.Containers.Count; husks = $plan.Husks.Count; free_bytes = $null }
        $receipts.Add($receipt)
        $current = Invoke-DelegatedReclaimStep -Root $Root -Manifest $Manifest -Plan $plan -Snapshot $current -LogRoot $LogRoot
        $receipt.state = 'applied'
        $receipt.free_bytes = $current.FreeBytes
        $Result.after = $current
    }
    if (-not @($receipts | Where-Object state -CEQ 'applied').Count) {
        $current = Get-DelegatedStoreSnapshot $Manifest $LogRoot 'after-noop'
        $unchanged = [pscustomobject]@{ PreservedImages = $Result.before.Images; PreservedContainers = $Result.before.Containers; CacheMounts = $Result.before.CacheMounts }
        Assert-DelegatedPreservation -Plan $unchanged -Snapshot $current
        $Result.after = $current
    }
    $Result.preservation_verified = $true
    $Result.target_met = $Result.after.FreeBytes -ge (Get-DelegatedFreeTargetGB) * 1GB
    $Result.state = 'completed'
    $Result.raw_exit = 0
}

function Get-DelegatedMaintenanceConnection {
    $layout = Get-DelegatedMaintenanceLayout
    $manifest = Read-DelegatedMaintenanceManifest $layout.Root
    [pscustomobject]@{ Layout = $layout; Manifest = $manifest; Service = Connect-DelegatedMaintenanceScheduler }
}

function Read-DelegatedMaintenanceCompletion {
    param($Task, [string]$Latest, [datetime]$Started, [string]$InstanceGuid)
    if ($task.State -eq 3 -and $task.GetInstances(0).Count -eq 0 -and (Test-Path -LiteralPath $latest)) {
        $result = Get-Content -LiteralPath $latest -Raw | ConvertFrom-Json -ErrorAction Stop
        if (([datetimeoffset]$result.started_utc).UtcDateTime -ge $started -and $result.task_instance -ieq $InstanceGuid) {
            if ($task.LastTaskResult -ne 267009) {
                if ($task.LastTaskResult -ne $result.raw_exit) { throw 'Scheduler and worker raw results differ.' }
                return $result
            }
        }
    }
    return $null
}

function Get-DelegatedOneShotApprovalHash {
    param($Manifest)
    $identities = @(Get-DelegatedMaintenanceOneShotIdentities $Manifest)
    if (-not $identities.Count) { return '' }
    # The approval binds exact tuples, not JSON formatting or the plan path.
    $canonical = @($identities | ForEach-Object { "Tag=$($_.Tag)`nManifest=$($_.Manifest)`nConfig=$($_.Config)" } | Sort-Object -CaseSensitive)
    $payload = "schema=1`n" + ($canonical -join "`n")
    return ConvertTo-HostSha256Hex $payload
}

function Assert-DelegatedOneShotApproval {
    param($Manifest, [switch]$Apply, [switch]$RecurringOnly, [string]$ApprovalSha256 = '', [string]$PreviewRunId = '')
    $identities = @(Get-DelegatedMaintenanceOneShotIdentities $Manifest)
    $hasApproval = [bool]($ApprovalSha256 -or $PreviewRunId)
    if ($RecurringOnly -and $identities.Count) { throw 'Recurring-only reclaim refuses an installed one-shot plan; review its preview and Apply explicitly.' }
    if ($RecurringOnly -and $hasApproval) { throw 'RecurringOnly cannot be combined with one-shot approval.' }
    if ($ApprovalSha256 -and $ApprovalSha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'One-shot approval hash is malformed.' }
    if ($PreviewRunId) { Assert-DelegatedOneShotPreviewRunId $PreviewRunId }
    if (-not $Apply) {
        if ($hasApproval) { throw 'One-shot approval requires Apply.' }
        return
    }
    if (-not $identities.Count) {
        if ($hasApproval) { throw 'One-shot approval was supplied without an installed plan.' }
        return
    }
    if (-not $ApprovalSha256 -or -not $PreviewRunId) { throw 'An installed one-shot requires -OneShotApprovalSha256 and -OneShotPreviewRunId from its reviewed preview.' }
}

function Start-DelegatedMaintenance {
    param([switch]$Apply, [switch]$RecurringOnly, [string]$OneShotApprovalSha256 = '', [string]$OneShotPreviewRunId = '', [ValidateRange(0, 3600)][int]$WaitSeconds = 300)
    $connection = Get-DelegatedMaintenanceConnection
    $layout = $connection.Layout
    $manifest = $connection.Manifest
    Assert-DelegatedOneShotApproval -Manifest $manifest -Apply:$Apply -RecurringOnly:$RecurringOnly -ApprovalSha256 $OneShotApprovalSha256 -PreviewRunId $OneShotPreviewRunId
    if ($OneShotApprovalSha256) { Assert-DelegatedMaintenanceAdministrator 'One-shot Apply requires an elevated Owner PowerShell 7.' }
    $service = $connection.Service
    $name = Get-DelegatedMaintenanceTaskName $layout -Preview:(-not $Apply) -OneShotApprovalSha256 $OneShotApprovalSha256
    $task = $service.GetFolder($layout.Folder).GetTask($name)
    $taskApproval = Get-DelegatedOneShotApprovalHash $manifest
    # Report actions never carry one-shot approval; only the Apply action does.
    if (-not $Apply) { $taskApproval = '' }
    $definition = New-DelegatedMaintenanceTask $service $layout.Root -ReportOnly:(-not $Apply) -OneShotApprovalSha256 $taskApproval
    Assert-DelegatedMaintenanceTask $task $definition $manifest.reader_sid -OneShot:([bool]$OneShotApprovalSha256)
    if (-not $task.Enabled -or $task.State -ne 3 -or $task.GetInstances(0).Count) { throw 'Maintenance task is disabled or already active.' }
    if ($OneShotApprovalSha256) { $null = Write-DelegatedOneShotOwnerApproval $layout.Root $manifest $OneShotApprovalSha256 $OneShotPreviewRunId }
    $started = [datetime]::UtcNow
    $instance = $task.Run($null)
    $deadline = $started.AddSeconds($WaitSeconds)
    $latest = Join-Path $layout.Root ('logs\' + $(if ($Apply) { 'latest.json' } else { 'latest-preview.json' }))
    do {
        $result = Read-DelegatedMaintenanceCompletion -Task $task -Latest $latest -Started $started -InstanceGuid $instance.InstanceGuid
        if ($null -ne $result) { return $result }
        if ([datetime]::UtcNow -ge $deadline) { break }
        Start-Sleep -Seconds 2
    } while ($true)
    if ($task.GetInstances(0).Count -eq 0 -and $task.State -notin @(2, 4)) {
        return [pscustomobject]@{ state = 'failed-without-fresh-receipt'; raw_exit = 1; task_instance = $instance.InstanceGuid; scheduler_raw_result = $task.LastTaskResult; logs = Join-Path $layout.Root 'logs' }
    }
    return [pscustomobject]@{ state = 'submitted-not-completed'; task_instance = $instance.InstanceGuid; task = $layout.Folder + '\' + $name; logs = Join-Path $layout.Root 'logs' }
}

function Get-DelegatedMaintenanceStatus {
    $connection = Get-DelegatedMaintenanceConnection
    $names = @('InspectBuildStorage', $connection.Layout.Task)
    if (Get-DelegatedOneShotApprovalHash $connection.Manifest) { $names += $connection.Layout.OneShotTask }
    foreach ($name in $names) {
        $task = $connection.Service.GetFolder($connection.Layout.Folder).GetTask($name)
        $latest = Join-Path $connection.Layout.Root ('logs\' + $(if ($name -ceq 'InspectBuildStorage') { 'latest-preview.json' } else { 'latest.json' }))
        $result = if (Test-Path -LiteralPath $latest) { Get-Content -LiteralPath $latest -Raw | ConvertFrom-Json -ErrorAction Stop } else { $null }
        [pscustomobject]@{ task = $name; state = $task.State; active_instances = $task.GetInstances(0).Count; scheduler_raw_result = $task.LastTaskResult; result = $result }
    }
}

Export-ModuleMember -Function New-DelegatedMaintenanceTask, Assert-DelegatedMaintenanceTask, Start-DelegatedMaintenance, Invoke-DelegatedMaintenanceWorker, Get-DelegatedMaintenanceStatus, Get-DelegatedOneShotApprovalHash
