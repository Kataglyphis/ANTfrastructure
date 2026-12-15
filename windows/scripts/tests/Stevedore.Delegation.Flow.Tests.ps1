#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: live native commands, privileged scheduler state, filesystem ACLs, real husks or real free bytes.

function New-DelegationFlowSnapshot {
    param($From, [long]$FreeBytes, [string[]]$DropContainer = @(), [string[]]$DropImage = @())
    [pscustomobject]@{ Images = @($From.Images | Where-Object { $_.Tag -cnotin $DropImage }); Containers = @($From.Containers | Where-Object { $_.Id -cnotin $DropContainer })
        CacheMounts = @($From.CacheMounts); FreeBytes = $FreeBytes; UnusedPrivateRegularBytes = $From.UnusedPrivateRegularBytes; Husks = @(); HusksListed = $false }
}

function New-DelegationFlowState {
    # Without -FullLadder the target is reached, so idle cache still goes but media branches stay.
    param([switch]$FullLadder)
    $before = New-DelegationFixtureSnapshot
    $leftovers = New-DelegationFlowSnapshot $before $(if ($FullLadder) { 60GB } else { 160GB }) -DropContainer ('3' * 64)
    $cache = New-DelegationFlowSnapshot $leftovers $(if ($FullLadder) { 80GB } else { 165GB })
    $intermediates = New-DelegationFlowSnapshot $cache 170GB -DropImage 'local/kataglyphis:bk-windows-media-core-ffmpeg-nvidia'
    $snapshots = @{ 'pre-leftovers' = $before; 'after-leftovers' = $leftovers; 'pre-cache' = $leftovers; 'after-cache' = $cache
        'pre-intermediates' = $cache; 'after-intermediates' = $intermediates; 'after-noop' = $before }
    [pscustomobject]@{ Before = $before; Snapshots = $snapshots; Plan = Get-DelegatedRetirementPlan $before
        Calls = [Collections.Generic.List[string]]::new(); Policy = Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1'; OnApply = $null; Expected = ''; Verify = {} }
}

# Runs the worker over the state's snapshots; a set $State.Expected must fail the run, then $State.Verify reads the result.
function Invoke-DelegationFlowRun {
    param($State, [string]$Find = '', [string]$Replace = '')
    Invoke-DelegationModuleFixture -Kind Flow -State $State -Find $Find -Replace $Replace -Body {
        param($State)
        $result = New-DelegationFixtureResult $State
        $run = { Complete-MutDelegatedMaintenanceRun -Root fixture -Manifest @{} -Result $result -LogRoot fixture }
        if ($State.Expected) { Assert-Throws $run -MessagePattern $State.Expected } else { & $run }
        & $State.Verify $result
    }
}

function Invoke-DelegationCacheDrift {
    param([string]$Stage, [string]$Find = '', [string]$Replace = '')
    $state = New-DelegationFlowState
    $drift = New-DelegationFlowSnapshot $state.Snapshots[$Stage] 160GB
    $drift.CacheMounts = @(); $drift.UnusedPrivateRegularBytes = 0
    $state.Snapshots[$Stage] = $drift
    $state.Expected = 'cache identities differ'
    $state.Verify = { param($result) Assert-Equal 1 $result.raw_exit }
    Invoke-DelegationFlowRun $state -Find $Find -Replace $Replace
}

function Invoke-DelegationFlowResult {
    param($State)
    $result = New-DelegationFixtureResult $State
    Complete-MutDelegatedMaintenanceRun -Root fixture -Manifest @{} -Result $result -LogRoot fixture
    Assert-Equal 0 $result.raw_exit
    return $result
}

function Invoke-DelegationHuskOutcome {
    param([string[]]$Remove = @(), [string]$Expected = '', [string]$Find = '', [string]$Replace = '')
    Invoke-InTestDir -FixtureArgumentList @($Remove, $Expected, $Find, $Replace) {
        param($dir, $Remove, $Expected, $Find, $Replace)
        $state = New-DelegationFlowState
        $husks = @{ selected = (New-Item -ItemType Directory -Path (Join-Path $dir 'Docker.bak-20200101-000000')).FullName; kept = (New-Item -ItemType Directory -Path (Join-Path $dir 'containerd.bak-20261212-000000')).FullName }
        $state.Before.Husks = @((New-HostHuskRecord $husks.selected), (New-HostHuskRecord $husks.kept -Reason 'renamed 1 days ago; kept 7 days for recovery'))
        $state.OnApply = { foreach ($name in $Remove) { if ([IO.Directory]::Exists($husks[$name])) { [IO.Directory]::Delete($husks[$name]) } } }.GetNewClosure()
        $state.Expected = $Expected
        if (-not $Expected) { $state.Verify = { param($result) Assert-Equal 'applied|applied|skipped' (@($result.steps | ForEach-Object state) -join '|') } }
        Invoke-DelegationFlowRun $state -Find $Find -Replace $Replace
    }
}

function Invoke-DelegationPartialRun {
    param([string]$Find = '', [string]$Replace = '')
    $state = New-DelegationFlowState -FullLadder
    $null = $state.Snapshots.Remove('after-cache')
    $state.Expected = 'unexpected snapshot: after-cache'
    $state.Verify = {
        param($result)
        Assert-Equal 'leftovers=applied|cache=started' (@($result.steps | ForEach-Object { '{0}={1}' -f $_.step, $_.state }) -join '|') 'a failed run must still say what it applied'
        Assert-NotNull $result.after 'after must be the last verified snapshot'
        Assert-Equal 60GB $result.after.FreeBytes 'after must be the last verified snapshot'
        Assert-Equal 1 $result.raw_exit
    }
    Invoke-DelegationFlowRun $state -Find $Find -Replace $Replace
}

function Assert-DelegationFlowApply {
    param($State)
    $result = Invoke-DelegationFlowResult $State
    Assert-Equal 'preview:leftovers|idle|apply:leftovers|preview:cache|idle|apply:cache' ($State.Calls -join '|') 'apply must stay selected'
    Assert-Equal 'applied|applied|skipped' (($result.steps | ForEach-Object state) -join '|') 'idle cache goes even above the target'
    Assert-Match 'target already met' $result.steps[2].reason
    Assert-True $result.preservation_verified
    Assert-True $result.target_met
}

Describe 'Delegated maintenance execution flow' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        Import-Module (Join-Path $PSScriptRoot 'HostMaintenance.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Flow)
        $script:policyOnly = [pscustomobject]@{ Policy = Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1' }
    }

    It 'previews rechecks applies and verifies before reporting capacity' {
        Invoke-DelegationModuleFixture -Kind Flow -State (New-DelegationFlowState) -Body {
            param($State)
            Assert-DelegationFlowApply $State
        }
    }

    It 'climbs to cache and then media branches only while below the target' {
        Invoke-DelegationModuleFixture -Kind Flow -State (New-DelegationFlowState -FullLadder) -Body {
            param($State)
            $result = Invoke-DelegationFlowResult $State
            $expected = @('leftovers', 'cache', 'intermediates' | ForEach-Object { "preview:$_|idle|apply:$_" }) -join '|'
            Assert-Equal $expected ($State.Calls -join '|')
            Assert-Equal 'applied|applied|applied' (($result.steps | ForEach-Object state) -join '|')
            Assert-Equal 170GB $result.after.FreeBytes
            Assert-True $result.target_met
        }
    }

    It 'does not repeat exhausted pruning and does not promise the free-space target' {
        $state = New-DelegationFlowState
        $state.Before.Images = @(); $state.Before.Containers = @(); $state.Before.UnusedPrivateRegularBytes = 0
        $state.Plan = Get-DelegatedRetirementPlan $state.Before
        Invoke-DelegationModuleFixture -Kind Flow -State $state -Body {
            param($State)
            $result = Invoke-DelegationFlowResult $State
            Assert-Equal 0 $State.Calls.Count 'exhausted storage must not be pruned again'
            Assert-False $result.target_met
            Assert-Equal 0 $result.raw_exit
            Assert-Match 'No unused private regular cache' $result.steps[1].reason
            Assert-Match 'No media-branch image' $result.steps[2].reason
        }
    }

    It 'refuses changed cache identities before apply and after a partial operation' {
        foreach ($stage in @('pre-leftovers', 'after-leftovers')) {
            Invoke-DelegationCacheDrift $stage
        }
    }

    It 'hands husks to the reclaim script only as a reviewed selection and fails loudly on a refusal' {
        $exercise = {
            Invoke-InTestDir {
                param($dir)
                Set-Content -LiteralPath (Join-Path $dir 'Clear-DiskSpace.ps1') -Encoding utf8 -Value @'
param([switch]$StevedoreOnly, [string[]]$ImageTag, [string[]]$ExpectedImageId, [string[]]$ContainerId, [string[]]$ExpectedContainerImageId,
    [switch]$RegularCache, [switch]$AllUnusedCache, [int]$KeepGB, [switch]$StoreHusksOnly, [string[]]$HuskPath, [switch]$Apply)
$mode = if ($StoreHusksOnly) { 'husks' } else { 'store' }
Add-Content -LiteralPath (Join-Path $PSScriptRoot 'calls.log') -Value ('{0}:{1}:{2}:{3}:{4}' -f $mode, ((@($ContainerId) + @($HuskPath) | Where-Object { $_ }) -join ','), "$($RegularCache.IsPresent)$(if ($AllUnusedCache) { '+all' })", $Apply.IsPresent, $KeepGB)
exit ([int](Test-Path -LiteralPath (Join-Path $PSScriptRoot "refuse-$mode")))
'@
                $calls = Join-Path $dir 'calls.log'
                $husk = [pscustomobject]@{ Path = 'C:\ProgramData\Docker.bak-20260821-171434' }
                $plan = [pscustomobject]@{ Images = @(); Containers = @([pscustomobject]@{ Id = 'c1'; Image = '' }); Husks = @($husk); RegularCache = $false }
                Invoke-MutDelegatedCanonicalReclaim -Root $dir -Plan $plan
                Invoke-MutDelegatedCanonicalReclaim -Root $dir -Plan $plan -Apply
                Assert-Equal 'store:c1:False:False:150|husks:C:\ProgramData\Docker.bak-20260821-171434:False:False:0|store:c1:False:True:150|husks:C:\ProgramData\Docker.bak-20260821-171434:False:True:0' ((Get-Content -LiteralPath $calls) -join '|') 'the store reclaim aims at the delegated target'
                Set-Content -LiteralPath $calls -Value $null
                Invoke-MutDelegatedCanonicalReclaim -Root $dir -Plan ([pscustomobject]@{ Images = @(); Containers = @(); Husks = @(); RegularCache = $true })
                Invoke-MutDelegatedCanonicalReclaim -Root $dir -Plan ([pscustomobject]@{ Images = @(); Containers = @(); Husks = @(); RegularCache = $false })
                Assert-Equal 'store::True+all:False:150' (@(Get-Content -LiteralPath $calls | Where-Object { $_ }) -join '|') 'an empty plan must not call the reclaim script; a cache step prunes all unused cache'
                $null = New-Item -ItemType File -Path (Join-Path $dir 'refuse-husks')
                Assert-Throws { Invoke-MutDelegatedCanonicalReclaim -Root $dir -Plan $plan -Apply } -MessagePattern 'Store husk reclaim refused or failed'
            }
        }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' -FunctionName 'Invoke-DelegatedCanonicalReclaim' -Body $exercise -IncludeControl `
            -Prelude 'Import-Module $State.Policy -ErrorAction Stop' -FixtureState $script:policyOnly -Case @(
            @{ Find = "if (`$LASTEXITCODE -ne 0) { throw 'Store husk reclaim refused or failed; retain the complete transcript.' }"; Replace = ''; Expected = 'expected an exception' }
            @{ Find = '-HuskPath @($Plan.Husks | ForEach-Object Path) -Apply:$Apply'; Replace = '-HuskPath @($Plan.Husks | ForEach-Object Path)'; Expected = 'husks:C:.*:False:False:0\]' }
            @{ Find = 'KeepGB = Get-DelegatedFreeTargetGB'; Replace = 'KeepGB = 100'; Expected = 'aims at the delegated target' }
            @{ Find = 'if ($Plan.Husks.Count) {'; Replace = 'if ($true) {'; Expected = 'an empty plan must not call' }
            @{ Find = 'AllUnusedCache = [bool]$Plan.RegularCache'; Replace = 'AllUnusedCache = $false'; Expected = 'prunes all unused cache' }
        )
    }

    It 'fails a step whose reclaim left a selected husk or removed a kept one' {
        Invoke-DelegationHuskOutcome -Remove 'selected'
        Invoke-DelegationHuskOutcome -Expected 'Selected store husk remains'
        Invoke-DelegationHuskOutcome -Remove 'selected', 'kept' -Expected 'Retained store husk disappeared'
        Assert-Throws { Invoke-DelegationHuskOutcome -Expected 'Selected store husk remains' -Find 'Assert-DelegatedHuskOutcome -Plan $Plan' -Replace '' } -MessagePattern 'expected an exception'
    }

    It 'keeps the receipts of applied steps and of the step that failed in the result' {
        Invoke-DelegationPartialRun
        Assert-Throws { Invoke-DelegationPartialRun -Find '$Result.steps = $receipts' -Replace '' } -MessagePattern 'must still say what it applied'
        $perStep = "`$receipt.free_bytes = `$current.FreeBytes`n        `$Result.after = `$current"
        Assert-Throws { Invoke-DelegationPartialRun -Find $perStep -Replace '$receipt.free_bytes = $current.FreeBytes' } -MessagePattern 'last verified snapshot'
    }

    It 'reports in a preview whether the target is already met, and the worker takes that path' {
        $exercise = {
            param($State)
            # 120 GB lies below the 150 GB a cold Dockerfile.base needs, so it must not read as met.
            foreach ($free in 160GB, 120GB) {
                $snapshot = New-DelegationFixtureSnapshot
                $snapshot.FreeBytes = $free
                $result = @{ before = $snapshot; steps = @(); target_met = $false; state = 'failed'; raw_exit = 1 }
                Complete-MutDelegatedMaintenancePreview $result
                Assert-Equal ('{0}|preview|0|3' -f ($free -eq 160GB)) ('{0}|{1}|{2}|{3}' -f $result.target_met, $result.state, $result.raw_exit, @($result.steps).Count) 'a preview reports the target as its ladder sees it'
            }
        }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' -FunctionName 'Complete-DelegatedMaintenancePreview', 'Get-DelegatedLadderPreview' `
            -Prelude 'Import-Module $State.Policy -ErrorAction Stop' -FixtureState $script:policyOnly -IncludeControl -Body $exercise -Case @(
            @{ Find = '$Result.target_met = $Result.before.FreeBytes -ge (Get-DelegatedFreeTargetGB) * 1GB'; Replace = ''; Expected = 'reports the target as its ladder sees it' }
            @{ Find = '-ge (Get-DelegatedFreeTargetGB) * 1GB'; Replace = '-ge 100GB'; Expected = 'reports the target as its ladder sees it' }
        )
        $calls = @(Get-TestScriptCommands -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' -Name Complete-DelegatedMaintenancePreview)
        Assert-TestAstCommand -Command $calls -Text 'Complete-DelegatedMaintenancePreview $result'
    }

    It 'previews every ladder step with its selection or the reason it would be skipped' {
        $exercise = {
            param($State)
            $snapshot = New-DelegationFixtureSnapshot
            $snapshot.FreeBytes = 50GB
            $rows = @(Get-MutDelegatedLadderPreview $snapshot)
            Assert-Equal 'leftovers|cache|intermediates' (($rows | ForEach-Object step) -join '|')
            Assert-Equal '||' (($rows | ForEach-Object skip) -join '|')
            Assert-Equal ('3' * 64) ($rows[0].containers -join '|')
            Assert-Equal 'True' ([string]$rows[1].regular_cache)
            Assert-Equal $snapshot.Images[1].Tag ($rows[2].images -join '|')
            $snapshot.FreeBytes = 170GB
            Assert-Match 'target already met' @(Get-MutDelegatedLadderPreview $snapshot)[2].skip
        }
        Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' -FunctionName 'Get-DelegatedLadderPreview' -FixtureState $script:policyOnly `
            -Prelude 'Import-Module $State.Policy -ErrorAction Stop' -Body $exercise
    }

    It 'mutation-tests that apply, both preservation boundaries and the skip stay wired' {
        $state = New-DelegationFlowState
        $exercise = {
            param($State)
            Assert-DelegationFlowApply $State
        }
        Assert-Throws {
            Invoke-DelegationModuleFixture -Kind Flow -State $state -Body $exercise -Find 'Invoke-DelegatedCanonicalReclaim -Root $Root -Plan $Plan -Apply' -Replace 'Invoke-DelegatedCanonicalReclaim -Root $Root -Plan $Plan'
        } -MessagePattern 'apply must stay selected'
        Assert-Throws {
            Invoke-DelegationModuleFixture -Kind Flow -State (New-DelegationFlowState) -Body $exercise -Find 'if ($skip) {' -Replace 'if ($false) {'
        } -MessagePattern 'apply must stay selected|unexpected snapshot'
        foreach ($stage in @('pre-leftovers', 'after-leftovers')) {
            $anchor = if ($stage -ceq 'pre-leftovers') { 'Assert-DelegatedPreservation -Plan $unchanged -Snapshot $fresh' } else { 'Assert-DelegatedPreservation -Plan $Plan -Snapshot $after' }
            Assert-Throws { Invoke-DelegationCacheDrift $stage -Find $anchor -Replace '' } -MessagePattern 'expected an exception'
        }
    }
}
