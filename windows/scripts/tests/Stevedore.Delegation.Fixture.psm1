#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest

function New-DelegationFixtureImage {
    param([string]$Tag, [string]$Digit)
    # Manifest and config must drift independently in selection tests.
    $config = ($Digit + '0') * 32
    [pscustomobject]@{ Tag = $Tag; Manifest = 'sha256:' + ($Digit * 64); Config = 'sha256:' + $config }
}

function New-DelegationFixtureDisposableRecord {
    param([string]$Id = ('5' * 64), [string]$Image = '')
    [pscustomobject]@{ Id = $Id; Image = $Image; Status = 'exited'; Running = $false; Disposable = $true; Kind = 'nerdctl' }
}

function Set-DelegationFixtureOneShotIdentity {
    param($Snapshot, [int]$ImageIndex = 0, [string]$Tag = '', [string]$Manifest = '', [string]$Config = '', [switch]$DockerIO)
    $identity = $Snapshot.Images[$ImageIndex]
    if (-not $Tag) { $Tag = $identity.Tag }
    if ($DockerIO) { $Tag = 'docker.io/' + $Tag }
    if (-not $Manifest) { $Manifest = $identity.Manifest }
    if (-not $Config) { $Config = $identity.Config }
    $Snapshot.OneShotImages = @([pscustomobject]@{ Tag = $Tag; Manifest = $Manifest; Config = $Config })
    return $identity
}

function New-DelegationFixtureReferrerSnapshot {
    $snapshot = New-DelegationFixtureSnapshot
    $snapshot.Containers += New-DelegationFixtureDisposableRecord
    $null = Set-DelegationFixtureOneShotIdentity $snapshot -ImageIndex 1
    return $snapshot
}

function New-DelegationFixtureReferencedSnapshot {
    param([ValidateSet('Config', 'Manifest')][string]$Reference = 'Config')
    $snapshot = New-DelegationFixtureSnapshot
    $identity = Set-DelegationFixtureOneShotIdentity $snapshot
    $snapshot.Containers[0].Image = if ($Reference -ceq 'Config') { $identity.Config } else { $identity.Manifest }
    return $snapshot
}

function New-DelegationFixtureMissingSnapshot {
    $snapshot = New-DelegationFixtureSnapshot
    $null = Set-DelegationFixtureOneShotIdentity $snapshot
    $snapshot.Images = @($snapshot.Images | Select-Object -Skip 1)
    return $snapshot
}

function New-DelegationFixtureSnapshot {
    $images = @(
        New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-core-onnx-nvidia' 'a'
        New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-core-ffmpeg-nvidia' 'b'
        New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-nvidia' 'c'
        New-DelegationFixtureImage 'local/kataglyphis:bk-winamd64-nvidia' 'd'
        New-DelegationFixtureImage 'local/kataglyphis:bk-windows-sdk-nvidia' 'e'
        New-DelegationFixtureImage 'example/other:bk-windows-media-core-onnx-nvidia' 'f'
        New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-core-onnx-arm64' '1'
    )
    $containers = @(
        [pscustomobject]@{ Id = '2' * 64; Image = $images[0].Config; Status = 'exited'; Running = $false; Disposable = $false; Kind = 'nerdctl' }
        [pscustomobject]@{ Id = '3' * 64; Image = $images[1].Config; Status = 'exited'; Running = $false; Disposable = $true; Kind = 'nerdctl' }
        [pscustomobject]@{ Id = '4' * 64; Image = $images[2].Config; Status = 'exited'; Running = $true; Disposable = $true; Kind = 'nerdctl' }
    )
    [pscustomobject]@{ Images = $images; Containers = $containers; CacheMounts = @('cache-one', 'cache-two'); FreeBytes = 50GB; UnusedPrivateRegularBytes = 1GB; Husks = @(); HusksListed = $true; OneShotImages = @() }
}

function New-DelegationFixtureTaskState {
    param([switch]$Running)
    $state = [pscustomobject]@{ Status = ''; Running = $false; Paused = $false; Restarting = $false; Pid = 0; ExitCode = 0; Error = ''; StartedAt = ''; FinishedAt = '' }
    if ($Running) { $state.Status = 'running'; $state.Running = $true; $state.Pid = 4242; $state.StartedAt = '2026-12-12T23:00:00Z' }
    return $state
}

function New-DelegationFixtureContainer {
    param([switch]$TaskAbsent, [string]$Id = ('a' * 64), [string]$Image = ('sha256:' + ('b' * 64)), [ValidateSet('disposable', 'none', 'empty', 'absent')][string]$Labels = 'disposable')
    $state = if ($TaskAbsent) { New-DelegationFixtureTaskState } else { [pscustomobject]@{ Running = $false; Status = 'exited' } }
    $labelSet = switch ($Labels) {
        disposable { [pscustomobject]@{ 'org.kataglyphis.antfrastructure.disposable' = 'true' } }
        empty { [pscustomobject]@{} }
        none { $null }
    }
    # The live store gives a BuildKit step container a Config without any Labels member.
    $config = if ($Labels -eq 'absent') { [pscustomobject]@{ Hostname = ''; AttachStdin = $false; Env = @() } } else { [pscustomobject]@{ Labels = $labelSet } }
    [pscustomobject]@{ Id = $Id; Image = $Image; State = $state; Config = $config }
}

function New-DelegationFixtureStepContainer {
    param([switch]$Running, [ValidateSet('absent', 'none', 'empty')][string]$Labels = 'absent')
    $container = New-DelegationFixtureContainer -Id 'ng8a4fmpr5hmb23233igwrmfm' -Image '' -Labels $Labels
    $container.State = New-DelegationFixtureTaskState -Running:$Running
    return $container
}

function New-DelegationFixtureImageListing {
    param([string]$Name = 'example/store:current', [string]$Digest = ('sha256:' + ('a' * 64)), [switch]$Untagged)
    [pscustomobject]@{ Name = $(if ($Untagged) { '<none>' } else { $Name }); ID = $Digest;
        Repository = $(if ($Untagged) { '<none>' } else { 'example/store' }); Tag = $(if ($Untagged) { '<none>' } else { 'current' }) }
}

function Assert-DelegationPendingCompletion {
    param($State, [string]$Find = '', [string]$Replace = '')
    Invoke-DelegationModuleFixture -Kind Completion -State $State -Find $Find -Replace $Replace -Body {
        param($State)
        Assert-Equal $null (Read-MutDelegatedMaintenanceCompletion $State.Task fixture $State.Started $State.Instance) 'uncompleted receipts must remain pending'
    }
}

Export-ModuleMember -Function New-DelegationFixtureImageListing, Assert-DelegationPendingCompletion

function Assert-DelegationPropertyRefusals {
    param($Prototype, [hashtable[]]$Fault, [scriptblock]$Body, [string]$MessagePattern)
    foreach ($change in $Fault) {
        $changed = $Prototype.PSObject.Copy()
        foreach ($key in $change.Keys) { $changed.$key = $change[$key] }
        Assert-Throws { & $Body $changed } -MessagePattern $MessagePattern
    }
}

function Get-DelegationFixtureIdentityCases {
    param($Valid, $Foreign)
    @([pscustomobject]@{ Entries = @() }, [pscustomobject]@{ Entries = @($Valid, $Valid) }, [pscustomobject]@{ Entries = @($Foreign) })
}

Export-ModuleMember -Function Assert-DelegationPropertyRefusals, Get-DelegationFixtureIdentityCases

function New-DelegationFixtureCollection {
    $collection = [pscustomobject]@{ Entries = [Collections.Generic.List[object]]::new() }
    $collection | Add-Member -MemberType ScriptProperty -Name Count -Value { $this.Entries.Count }
    $collection | Add-Member -MemberType ScriptMethod -Name Item -Value { param($Index) $this.Entries[$Index - 1] }
    $collection | Add-Member -MemberType ScriptMethod -Name Create -Value {
        param($Type)
        if ($Type -ne 0) { throw 'Only a fixed execution action is expected.' }
        $action = [pscustomobject]@{ Path = ''; Arguments = ''; WorkingDirectory = '' }
        $this.Entries.Add($action)
        return $action
    }
    return $collection
}

function New-DelegationFixtureLayout {
    param([string]$Folder = '\Fixture')
    return [pscustomobject]@{ Root = 'C:\fixture'; Folder = $Folder; Task = 'ReclaimBuildStorage'; OneShotTask = 'ReclaimBuildStorageOneShot' }
}

function New-DelegationFixtureFolderService {
    param($Folder)
    $service = [pscustomobject]@{ Folder = $Folder }
    $service | Add-Member -MemberType ScriptMethod -Name GetFolder -Value { param($Path) $this.Folder }
    return $service
}

function New-DelegationFixtureService {
    $definition = [pscustomobject]@{
        Principal = [pscustomobject]@{ UserId = ''; LogonType = 0; RunLevel = 0 }
        Settings = [pscustomobject]@{ Enabled = $true; Hidden = $false; MultipleInstances = 0; ExecutionTimeLimit = ''; AllowHardTerminate = $true; DisallowStartIfOnBatteries = $true; StopIfGoingOnBatteries = $true }
        Actions = New-DelegationFixtureCollection
        Triggers = New-DelegationFixtureCollection
    }
    $service = [pscustomobject]@{ Definition = $definition; RunningTasks = @() }
    $service | Add-Member -MemberType ScriptMethod -Name NewTask -Value { param($Flags) $this.Definition }
    $service | Add-Member -MemberType ScriptMethod -Name GetRunningTasks -Value {
        param($Flags)
        @($this.RunningTasks | Where-Object { $Flags -eq 1 -or -not $_.Hidden })
    }
    return $service
}

function New-DelegationFixtureTask {
    param($Definition, [string]$Sddl)
    $task = [pscustomobject]@{ Definition = $Definition; Sddl = $Sddl }
    $task | Add-Member -MemberType ScriptMethod -Name GetSecurityDescriptor -Value { param($Flags) $this.Sddl }
    return $task
}


function Get-DelegationFixtureFunctions {
    param([ValidateSet('Policy', 'Containers', 'Flow', 'Manifest', 'Task', 'Inventory')][string]$Kind)
    $entries = switch ($Kind) {
        Inventory { @('modules/WindowsStevedoreDelegation.Inventory.psm1', @('Assert-DelegatedStoreIdle', 'ConvertTo-DelegatedImageTags', 'ConvertTo-DelegatedImageInventory')) }
        Policy { @('modules/WindowsStevedoreDelegation.Policy.psm1', @('Get-DelegatedFreeTargetGB', 'ConvertTo-DelegatedImageTag', 'Test-DelegatedImageReferenced', 'Get-DelegatedOneShotSelection', 'Test-DelegatedProtectedImageTag', 'Get-DelegatedRecurringImageSelection', 'Get-DelegatedDiagImageSelection', 'Get-DelegatedRetirementPlan', 'Assert-DelegatedPreservation', 'Get-DelegatedReclaimSteps', 'Get-DelegatedStepPlan', 'Get-DelegatedStepSkipReason', 'Assert-DelegatedHuskOutcome')) }
        Containers { @('modules/WindowsHostMaintenance.Common.psm1', @('Assert-HostIdentityPairs', 'Get-HostDisposableContainerLabel', 'Assert-HostTaskAbsentState', 'Get-HostContainerStatus', 'Get-HostOptionalValue', 'Get-HostContainerKind', 'ConvertTo-HostContainerRecord')); @('host/Clear-DiskSpace.ps1', @('Get-StevedoreTargets', 'Get-StevedoreInspection', 'Assert-StevedoreContainerTarget', 'Invoke-StevedoreRemoval')) }
        Flow { @('tests/Stevedore.Delegation.Flow.Tests.ps1', @('New-DelegationFlowSnapshot', 'New-DelegationPreviewResult', 'New-DelegationFlowState', 'Invoke-DelegationCacheDrift', 'Assert-DelegationFlowReceipt', 'Assert-DelegationFlowApply', 'Assert-DelegationRemainingSkips', 'Assert-DelegationPreviewSelection', 'Invoke-DelegationPreviewMutation', 'Invoke-DelegationFlowResult', 'Invoke-DelegationFlowRun', 'Invoke-DelegationHuskOutcome', 'Invoke-DelegationPartialRun')); @('modules/WindowsStevedoreDelegation.Policy.psm1', @('Get-DelegatedFreeTargetGB', 'ConvertTo-DelegatedImageTag', 'Test-DelegatedImageReferenced', 'Get-DelegatedOneShotSelection', 'Test-DelegatedProtectedImageTag', 'Get-DelegatedRecurringImageSelection', 'Get-DelegatedDiagImageSelection', 'Get-DelegatedRetirementPlan')) }
        Manifest { @('tests/Stevedore.Delegation.Manifest.Tests.ps1', @('New-DelegationManifestState', 'New-DelegationManifestIdentity', 'Set-DelegationManifestPlanJson', 'Set-DelegationManifestPayloadFile', 'Get-DelegationManifestHash', 'Get-DelegationManifestCases', 'Assert-DelegationManifestRefusal', 'Assert-DelegationManifestMutation')); @('modules/WindowsStevedoreDelegation.Security.psm1', @('Get-DelegatedMaintenancePayload', 'Get-DelegatedMaintenanceOneShotIdentities', 'Get-DelegatedMaintenanceOneShotFile', 'Assert-DelegatedMaintenanceOneShotPolicy', 'Assert-DelegatedMaintenanceOneShotIdentities', 'Read-DelegatedMaintenanceOneShotPlan')) }
        Task { @('tests/Stevedore.Delegation.Task.Tests.ps1', @('Assert-DelegationCallOrder', 'Assert-DelegationOneShotTask', 'Write-DelegationApprovalFixture', 'Update-DelegationApprovalReceiptHash', 'Assert-DelegatedWorkerApprovalBoundary', 'Assert-DelegatedOwnerApprovalWriteBoundary', 'Assert-DelegatedPreviewConsumptionBoundary', 'Invoke-DelegationOwnerApprovalMutation')); @('modules/WindowsStevedoreDelegation.Security.psm1', @('Get-DelegatedMaintenanceSddl', 'Get-DelegatedMaintenanceLayout', 'Get-DelegatedMaintenanceOneShotIdentities')); @('modules/WindowsStevedoreDelegation.Task.psm1', @('New-DelegatedMaintenanceTask', 'Assert-DelegatedMaintenanceTaskDefinition', 'Assert-DelegatedMaintenanceTask', 'Get-DelegatedMaintenanceTaskName', 'Read-DelegatedMaintenanceCompletion', 'Get-DelegatedOneShotApprovalHash', 'Assert-DelegatedOneShotPreviewRunId', 'Get-DelegatedOneShotPreviewApprovalHash', 'Get-DelegatedOneShotPreviewReceiptHash', 'Get-DelegatedOneShotOwnerApprovalPath', 'New-DelegatedOneShotOwnerApproval', 'Read-DelegatedOneShotOwnerApproval', 'Write-DelegatedOneShotOwnerApproval', 'Assert-DelegatedOneShotApproval')) }
    }
    $entries += @('modules/WindowsHostMaintenance.Common.psm1', @('ConvertTo-HostSha256Hex', 'ConvertTo-HostIdentityLines', 'Assert-HostIdentityEqual', 'Get-HostUnselectedRecords', 'ConvertTo-HostImageListing'))
    $parts = for ($i = 0; $i -lt $entries.Count; $i += 2) {
        Get-ScriptFunctionDefinition -ScriptPath ('windows/scripts/' + $entries[$i]) -FunctionName $entries[$i + 1]
    }
    return [scriptblock]::Create(($parts -join "`n"))
}

function Get-DelegationHelperPrelude {
    $parts = @(
        Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/modules/WindowsHostMaintenance.Common.psm1' -FunctionName 'ConvertTo-HostSha256Hex', 'ConvertTo-HostIdentityLines', 'Assert-HostIdentityEqual', 'Get-HostUnselectedRecords', 'ConvertTo-HostImageListing'
        Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Security.psm1' -FunctionName 'Get-DelegatedMaintenanceOneShotIdentities', 'Get-DelegatedMaintenanceOneShotFile'
    )
    return (($parts | ForEach-Object ToString) -join "`n")
}

function Get-DelegationApprovalFunctionSets {
    return @{
        Client = @('Get-DelegatedMaintenanceTaskName', 'Get-DelegatedOneShotApprovalHash', 'Assert-DelegatedOneShotPreviewRunId', 'Assert-DelegatedOneShotApproval', 'Start-DelegatedMaintenance')
        Owner = @('Get-DelegatedOneShotApprovalHash', 'Assert-DelegatedOneShotPreviewRunId', 'Get-DelegatedOneShotPreviewApprovalHash', 'Get-DelegatedOneShotPreviewReceiptHash', 'Get-DelegatedOneShotOwnerApprovalPath', 'New-DelegatedOneShotOwnerApproval', 'Assert-DelegatedOneShotPreviewReceipt', 'Read-DelegatedOneShotPreviewApproval', 'Assert-DelegatedOneShotOwnerApprovalTime', 'Read-DelegatedOneShotOwnerApproval')
    }
}

function Get-DelegationTaskStubPrelude {
    param([switch]$RecordAssertion, [switch]$Worker)
    $assertion = if ($RecordAssertion) { '$Task | Add-Member -NotePropertyName AssertedOneShot -NotePropertyValue $OneShot.IsPresent' } else { '' }
    $workerText = @'
function Read-DelegatedMaintenanceManifest { param($Root) [pscustomobject]@{} }
function Get-DelegatedMaintenanceLayout { New-DelegationFixtureLayout }
function Get-DelegatedMaintenanceTaskName { param($Layout, [switch]$Preview, [string]$OneShotApprovalSha256 = '') 'ReclaimBuildStorage' }
function Get-DelegatedOneShotApprovalHash { param($Manifest) '' }
function Get-DelegatedOneShotPreviewApprovalHash { param($Manifest, $RunId) '' }
function Assert-DelegatedWorkerOneShotApproval { param($Root, $Manifest, [switch]$ReportOnly, [string]$OneShotApprovalSha256 = '') $State.Calls.Add('approval') }
function Open-ExclusiveFile {
    param($LiteralPath, $Mode)
    if ($State.FailLock) { $State.Calls.Add('lock-failed'); throw 'lock busy' }
    $State.Current = $true; $State.Calls.Add('lock')
    $lock = [pscustomobject]@{}
    $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { $State.Current = $false; $State.Calls.Add('unlock') }
    return $lock
}
function Start-Transcript { [CmdletBinding()] param($LiteralPath) }
function Stop-Transcript { [CmdletBinding()] param() }
function Connect-DelegatedMaintenanceScheduler { }
function Get-DelegatedMaintenanceCurrentInstance { param($Service, $Task) '{fixture}' }
function Assert-DelegatedMaintenanceOverlap { $State.Calls.Add('idle') }
function Invoke-DelegatedLeakRelease { param($Manifest, $LogRoot) $State.Calls.Add('release'); $true }
function Get-DelegatedStoreSnapshot { param($Manifest, $LogRoot, $Name, $HuskSource, [switch]$Tolerant) $State.Calls.Add('snapshot:' + $Name + ':' + $Tolerant); [pscustomobject]@{} }
function Get-DelegatedRetirementPlan { param($Snapshot) }
function Complete-DelegatedMaintenancePreview { param($Result) $State.Calls.Add('preview') }
function Complete-DelegatedMaintenanceRun { param($Root, $Manifest, $Result, $LogRoot) $State.Calls.Add('run') }
function Set-Content {
    [CmdletBinding()] param([string]$LiteralPath, [Parameter(ValueFromPipeline)]$Value, [string]$Encoding)
    $name = [IO.Path]::GetFileName($LiteralPath)
    if ($name -ceq 'result.json') { $name = 'result' } elseif ($name.EndsWith('.tmp')) { $name = 'temporary' }
    $State.Calls.Add('write:' + $name + ':' + $State.Current)
}
function Move-Item { [CmdletBinding()] param([string]$LiteralPath, [string]$Destination, [switch]$Force) $State.Calls.Add('move:' + [IO.Path]::GetFileName($Destination) + ':' + $State.Current) }
'@
    if (-not $Worker) { $workerText = '' }
    return @"
function New-DelegatedMaintenanceTask { param(`$Service, `$Root, [switch]`$ReportOnly, [string]`$OneShotApprovalSha256 = '') [pscustomobject]@{ ReportOnly = `$ReportOnly.IsPresent; Approval = `$OneShotApprovalSha256 } }
function Assert-DelegatedMaintenanceTask { param(`$Task, `$Definition, `$ReaderSid, [switch]`$OneShot) $assertion }
$workerText
"@
}

function New-DelegationFixtureEmptySnapshot {
    param([long]$FreeBytes, [object[]]$Husks = @())
    [pscustomobject]@{ Images = @(); Containers = @(); CacheMounts = @(); FreeBytes = $FreeBytes; UnusedPrivateRegularBytes = 0; Husks = $Husks; HusksListed = $true; OneShotImages = @() }
}

function New-DelegationFixtureRetainedSnapshot {
    param($Plan)
    [pscustomobject]@{ Images = @($Plan.PreservedImages); Containers = @($Plan.PreservedContainers); CacheMounts = @($Plan.CacheMounts); FreeBytes = 160GB }
}

function Assert-DelegationFixtureSelection {
    param($Plan, $Snapshot)
    Assert-Equal 1 $Plan.Images.Count 'only the unreferenced branch with a merge may retire'
    Assert-Equal $Snapshot.Images[1].Tag $Plan.Images[0].Tag
    Assert-Equal 1 $Plan.Containers.Count 'only marked stopped containers may retire'
    Assert-Equal ('3' * 64) $Plan.Containers[0].Id
    Assert-Equal 6 $Plan.PreservedImages.Count
    Assert-Equal 2 $Plan.PreservedContainers.Count
    Assert-Equal 'cache-one|cache-two' ($Plan.CacheMounts -join '|')
}

function New-DelegationFixtureMutation {
    param([string]$Find, [string]$Replace, [string]$Expected)
    return @{ Find = $Find; Replace = $Replace; Expected = $Expected }
}

function New-DelegationFixtureResult {
    param($State)
    return @{ before = $State.Before; plan = $State.Plan; after = $null; steps = @(); preservation_verified = $false; target_met = $false; state = 'failed'; raw_exit = 1 }
}

function New-DelegationApprovalManifest {
    param([string]$Tag = 'local/kataglyphis:bk-windows-torch-rocm', [string]$Digit = 'a')
    $identity = New-DelegationFixtureImage $Tag $Digit
    return [pscustomobject]@{ installed_utc = '2026-12-19T00:00:00Z'; one_shot = @($identity); reader_sid = 'S-1-5-21-1-2-3-1001' }
}

function New-DelegationFixturePreviewReceipt {
    param([string]$Hash, [int]$RawExit = 0, [string]$StartedUtc = '2026-12-19T00:30:00Z', [string]$RunId = 'preview-one')
    return [ordered]@{ state = 'preview'; raw_exit = $RawExit; report_only = $true; run_id = $RunId; started_utc = $StartedUtc;
        completed_utc = '2026-12-19T01:00:00Z'; one_shot_approval_sha256 = $Hash; one_shot_preview_approval_sha256 = '' }
}

function Write-DelegationFixtureOwnerApproval {
    param([string]$Path, $Approval)
    $Approval | ConvertTo-Json | Set-Content -LiteralPath $Path
}

function Write-DelegationFixturePreviewReceipt {
    param([string]$Path, $Receipt)
    $Receipt | ConvertTo-Json | Set-Content -LiteralPath $Path
}

function New-DelegationCompletionState {
    param([ValidateSet('none', 'missing', 'active', 'stale', 'foreign', 'scheduler-running')][string]$Fault = 'none')
    $task = [pscustomobject]@{ ActiveInstances = 0; LastTaskResult = 0; State = 3 }
    $task | Add-Member -MemberType ScriptMethod -Name GetInstances -Value { param($Flags) [pscustomobject]@{ Count = $this.ActiveInstances } }
    $state = [pscustomobject]@{ Task = $task; Exists = $true; ProbeMode = ''; Started = [datetimeoffset]::Parse('2026-11-20T00:00:00Z').UtcDateTime; Instance = 'instance-one';
        Result = [pscustomobject]@{ started_utc = '2026-11-20T00:00:01Z'; task_instance = 'instance-one'; raw_exit = 0 } }
    switch ($Fault) {
        missing { $state.Exists = $false }
        active { $state.Task.ActiveInstances = 1 }
        stale { $state.Result.started_utc = '2026-11-19T00:00:00Z' }
        foreign { $state.Result.task_instance = 'another-instance' }
        scheduler-running { $state.Task.LastTaskResult = 267009 }
    }
    return $state
}

function Get-DelegationModuleArguments {
    param([ValidateSet('Flow', 'Manifest', 'Completion', 'ImageInventory', 'ContainerInventory')][string]$Kind, $State)
    switch ($Kind) {
        ContainerInventory {
            $module = 'WindowsStevedoreDelegation.Inventory.psm1'
            $names = @('Get-DelegatedContainerdInventory', 'ConvertTo-DelegatedContainerRecord')
            $prelude = @'
Import-Module (Join-Path $State.Modules 'WindowsHostMaintenance.Common.psm1') -ErrorAction Stop
function Invoke-DelegatedContainerdCommand { param($Manifest,$Arguments,$LogRoot,$Name) $State.Calls.Add(($Arguments -join ' ')); $State.Ids }
function Read-DelegatedContainerdJson { param($Manifest,$Arguments,$LogRoot,$Name) $State.Calls.Add(($Arguments -join ' ')); $State.Details }
'@
        }
        Flow {
            $module = 'WindowsStevedoreDelegation.Task.psm1'
            $names = @('Complete-DelegatedMaintenanceRun', 'Invoke-DelegatedReclaimStep')
            $prelude = @'
Import-Module $State.Policy -ErrorAction Stop
function Invoke-DelegatedCanonicalReclaim { param($Root,$Plan,[switch]$Apply) $State.Calls.Add($(if($Apply){'apply'}else{'preview'}) + ':' + $Plan.Step); if ($Apply -and $State.OnApply) { & $State.OnApply } }
function Assert-DelegatedMaintenanceOverlap { $State.Calls.Add('idle') }
function Get-DelegatedStoreSnapshot { param($Manifest,$LogRoot,$Name,[string]$HuskSource='') if (-not $State.Snapshots.ContainsKey($Name)) { throw "unexpected snapshot: $Name" }; if ($HuskSource) { $State.Calls.Add("husks:$Name") }; return $State.Snapshots[$Name] }
'@
        }
        Manifest {
            $module = 'WindowsStevedoreDelegation.Security.psm1'
            $names = @('Read-DelegatedMaintenanceManifest', 'Assert-DelegatedMaintenancePolicy', 'Assert-DelegatedMaintenanceOneShotPolicy', 'Get-DelegatedMaintenancePayload', 'Get-DelegatedMaintenanceSddl', 'Assert-DelegatedMaintenanceOneShotIdentities', 'Read-DelegatedMaintenanceOneShotPlan')
            $prelude = @'
Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.Common.psm1') -ErrorAction Stop
function Get-DelegatedMaintenanceLayout { [pscustomobject]@{Root=$State.Root;Tools=$State.ToolsRoot} }
function Assert-DelegatedMaintenancePath { param($Path,[switch]$Trusted) }
function Get-Content { param($LiteralPath,[switch]$Raw) if ($LiteralPath -like '*one-shot-images.json') { return $State.OneShotJson }; $State.Manifest | ConvertTo-Json -Depth 12 }
function Get-FileHash {
    param($LiteralPath,$Algorithm)
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes([string]$LiteralPath))).ToLowerInvariant()
    [pscustomobject]@{Hash=$hash}
}
'@
        }
        Completion {
            $module = 'WindowsStevedoreDelegation.Task.psm1'
            $names = @('Read-DelegatedMaintenanceCompletion')
            $prelude = @'
function Test-Path { param($LiteralPath) $State.Exists }
function Get-Content { param($LiteralPath,[switch]$Raw) $State.Result | ConvertTo-Json }
'@
        }
        ImageInventory {
            $module = 'WindowsStevedoreDelegation.Inventory.psm1'
            $names = @('Get-DelegatedContainerdInventory', 'ConvertTo-DelegatedImageTags', 'ConvertTo-DelegatedImageInventory', 'Get-DelegatedImageIdentities')
            $prelude = @'
function Invoke-DelegatedContainerdCommand {
    param($Manifest,$Arguments,$LogRoot,$Name)
    if ($Arguments -contains '--format') {
        foreach ($ref in $State.Names) { New-DelegationFixtureImageListing $ref $State.Manifest | ConvertTo-Json -Compress }
    } else {
        'example/store current ' + $State.Manifest + ' 1 GB'
        'local/kataglyphis arm64-acceptance-fixture ' + $State.Manifest + ' 1 GB'
    }
}
function Read-DelegatedContainerdJson {
    param($Manifest,$Arguments,$LogRoot,$Name)
    if (($Arguments -join '|') -cne ('image|inspect|' + $State.Manifest)) { throw 'no such image: reconstructed display tag' }
    return $State.Details
}
'@
        }
    }
    $prelude = (Get-DelegationHelperPrelude) + "`n" + $prelude
    return @{ ScriptPath = 'windows/scripts/modules/' + $module; FunctionName = $names; FixtureState = $State; Prelude = $prelude }
}

function Invoke-DelegationModuleFixture {
    param([ValidateSet('Flow', 'Manifest', 'Completion', 'ImageInventory', 'ContainerInventory')][string]$Kind, $State, [scriptblock]$Body, [string]$Find = '', [string]$Replace = '')
    $options = Get-DelegationModuleArguments -Kind $Kind -State $State
    Invoke-WithFunctionModule @options -Body $Body -Find $Find -Replace $Replace
}

Export-ModuleMember -Function Get-DelegationModuleArguments

function New-DelegationFixtureUsageRow {
    param([bool]$InUse = $false)
    [pscustomobject]@{ id = 'regular-one'; inUse = $InUse; recordType = 'regular'; shared = $false; size = 0 }
}

function Get-DelegationFixtureHistory {
    param([switch]$Open)
    if ($Open) { return '{"record":{"CreatedAt":{"seconds":1},"CompletedAt":null}}' }
    return '{"record":{"CreatedAt":{"seconds":1},"CompletedAt":{"seconds":2}}}'
}

function Assert-DelegationCalls {
    param([Parameter(Mandatory)]$State, [string]$Expected, [string]$Because)
    Assert-Equal $Expected ($State.Calls -join '|') $Because
}

function Invoke-DelegationCallFixture {
    # Each -Record stub only adds its label to $State.Calls; mutations.json proves the call assertions bite.
    param([Parameter(Mandatory)][string]$Module, [Parameter(Mandatory)][string[]]$FunctionName, [Collections.IDictionary]$Record = @{}, [string]$Prelude = '',
        [Parameter(Mandatory)][scriptblock]$Body)
    $state = [pscustomobject]@{ Calls = [Collections.Generic.List[string]]::new(); Current = $null }
    $recorders = @(foreach ($name in $Record.Keys) { "function $name { `$State.Calls.Add('$($Record[$name])') }" })
    Invoke-WithFunctionModule -ScriptPath "windows/scripts/modules/WindowsStevedoreDelegation.$Module.psm1" -FunctionName $FunctionName `
        -Prelude ((@(Get-DelegationHelperPrelude) + $recorders + $Prelude) -join "`n") -FixtureState $state -Body $Body
}function Assert-DelegationFixtureRemovalCommand {
    $ast = Get-TestScriptAst -ScriptPath (Join-Path (Get-RepoRoot) 'windows/scripts/host/Clear-DiskSpace.ps1')
    $function = @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-StevedoreRemoval' }, $true))[0]
    $bodyAst = ConvertTo-TestScriptAst -Text $function.Body.Extent.Text -ErrorLabel 'selected removal body'
    $calls = @($bodyAst.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] -and $node.Extent.Text -match '\$Store.Tool' }, $true))
    Assert-Equal 1 $calls.Count
    Assert-TestAstCommand -Command $calls -Text '& $Store.Tool --address $Store.Address --namespace $Store.Namespace $command $Tag' -Unconditional
    Assert-Match ([regex]::Escape("$" + "command = if (`$Container) { 'rm' } else { 'rmi' }")) $function.Body.Extent.Text
}

Export-ModuleMember -Function Assert-DelegationCalls, New-DelegationFixtureUsageRow, Get-DelegationFixtureHistory, Invoke-DelegationCallFixture, New-DelegationCompletionState, New-DelegationApprovalManifest, New-DelegationFixturePreviewReceipt, Write-DelegationFixturePreviewReceipt, Write-DelegationFixtureOwnerApproval, Invoke-DelegationModuleFixture, Assert-DelegationFixtureRemovalCommand, Get-DelegationFixtureFunctions, New-DelegationFixtureRetainedSnapshot, New-DelegationFixtureEmptySnapshot, Assert-DelegationFixtureSelection, New-DelegationFixtureMutation, New-DelegationFixtureResult, New-DelegationFixtureImage, New-DelegationFixtureSnapshot, New-DelegationFixtureContainer, New-DelegationFixtureTaskState, New-DelegationFixtureStepContainer, New-DelegationFixtureService, New-DelegationFixtureLayout, New-DelegationFixtureFolderService, New-DelegationFixtureTask, New-DelegationFixtureDisposableRecord, Set-DelegationFixtureOneShotIdentity, New-DelegationFixtureReferrerSnapshot, New-DelegationFixtureReferencedSnapshot, New-DelegationFixtureMissingSnapshot, Get-DelegationHelperPrelude, Get-DelegationApprovalFunctionSets, Get-DelegationTaskStubPrelude
