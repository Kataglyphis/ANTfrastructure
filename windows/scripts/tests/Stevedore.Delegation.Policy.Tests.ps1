#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: actual daemons, task registration, ACL enforcement, physical reclamation or concurrent engine mutations.

Describe 'Delegated Stevedore retention' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        Import-Module (Join-Path $PSScriptRoot 'HostMaintenance.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Policy)
    }

    It 'selects only completed branch tags and marked stopped containers' {
        $snapshot = New-DelegationFixtureSnapshot
        $plan = Get-DelegatedRetirementPlan $snapshot
        Assert-DelegationFixtureSelection $plan $snapshot
    }

    It 'retires stopped build-step leftovers and keeps a running one' {
        $snapshot = New-DelegationFixtureSnapshot
        $snapshot.Containers += [pscustomobject]@{ Id = 'ng8a4fmpr5hmb23233igwrmfm'; Image = ''; Status = 'created'; Running = $false; Disposable = $false; Kind = 'buildkit-step' }
        $snapshot.Containers += [pscustomobject]@{ Id = '89y98ecxpe6yzbbdtdi60jpxm'; Image = ''; Status = 'running'; Running = $true; Disposable = $false; Kind = 'buildkit-step' }
        $plan = Get-DelegatedRetirementPlan $snapshot
        Assert-Equal (('3' * 64) + '|ng8a4fmpr5hmb23233igwrmfm') (($plan.Containers | ForEach-Object Id) -join '|')
        Assert-True ('89y98ecxpe6yzbbdtdi60jpxm' -cin @($plan.PreservedContainers | ForEach-Object Id)) 'a running step belongs to a build'
        Assert-Equal 1 $plan.Images.Count 'an empty step image must not protect or select an image'
    }

    It 'retires unused diag- images as leftovers and keeps lookalikes and images a kept container runs' {
        $diagRetirement = {
            # Selected, selected, held by a kept container, then four lookalikes: another prefix, registry, repo, and a bare stem.
            $tags = 'docker.io/local/kataglyphis:diag-canary-onnx', 'local/kataglyphis:diag-probe-build-copy', 'local/kataglyphis:diag-held',
                'local/kataglyphis:bk-windows-diag-x', 'ghcr.io/kataglyphis/kataglyphis_beschleuniger:diag-x', 'local/other:diag-x', 'local/kataglyphis:diag-'
            $snapshot = New-DelegationFixtureEmptySnapshot 170GB
            $snapshot.Images = @(for ($i = 0; $i -lt $tags.Count; $i++) { New-DelegationFixtureImage $tags[$i] ([string]'abcdef1'[$i]) })
            $snapshot.Containers = @([pscustomobject]@{ Id = 'kept'; Image = 'sha256:' + ('c' * 64); Status = 'exited'; Running = $false; Disposable = $false; Kind = '' })
            $leftovers = Get-MutDelegatedRetirementPlan $snapshot -Step leftovers
            Assert-Equal 'docker.io/local/kataglyphis:diag-canary-onnx|local/kataglyphis:diag-probe-build-copy' (($leftovers.Images | ForEach-Object Tag) -join '|') 'only unused diag- tags of the local repo retire'
            Assert-Equal 0 (Get-MutDelegatedRetirementPlan $snapshot -Step intermediates).Images.Count 'diag- images are leftovers, not media branches'
            Assert-Equal 0 (Get-MutDelegatedRetirementPlan $snapshot -Step cache).Images.Count 'the cache step removes no image'
            Assert-Equal 2 (Get-MutDelegatedRetirementPlan $snapshot).Images.Count 'the whole plan carries the diag- images'
        }
        $policy = 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1'
        Invoke-TestFunctionMutations -Body $diagRetirement -FunctionName 'Get-DelegatedRetirementPlan' -ScriptPath $policy -IncludeControl -Case @(
            @{ Find = "'leftovers' { `$diagImages }"; Replace = "'leftovers' { @() }"; Expected = 'only unused diag- tags' }
            @{ Find = "'intermediates' { `$branchImages }"; Replace = "'intermediates' { @(`$branchImages) + @(`$diagImages) }"; Expected = 'not media branches' }
            @{ Find = '-and $_.Config -cnotin $inUse -and $_.Manifest -cnotin $inUse'; Replace = ''; Expected = 'only unused diag- tags' }
            @{ Find = ':diag-[a-z0-9][a-z0-9._-]*$'; Replace = ':diag-'; Expected = 'only unused diag- tags' }
            @{ Find = "'^(?:docker.io/)?local/kataglyphis:diag-"; Replace = "'diag-"; Expected = 'only unused diag- tags' }
            @{ Find = "'' { @(`$branchImages) + @(`$diagImages) }"; Replace = "'' { `$branchImages }"; Expected = 'carries the diag- images' }
        )
    }

    It 'pairs a branch tag carrying both a lane and an arch only with its own merged image' {
        $exercise = {
            $snapshot = New-DelegationFixtureSnapshot
            $snapshot.Containers = @()
            $snapshot.Images = @(
                New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-core-onnx-nvidia-arm64' '5'
                New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-tvm-rocm-arm64' '6'
                New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-nvidia-arm64' '7'
                New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-rocm' '8'
            )
            $selected = @((Get-MutDelegatedRetirementPlan $snapshot).Images | ForEach-Object Tag) -join '|'
            Assert-Equal 'local/kataglyphis:bk-windows-media-core-onnx-nvidia-arm64' $selected 'a lane-and-arch branch retires only beside its own merge'
        }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1' -FunctionName 'Get-DelegatedRetirementPlan' -IncludeControl -Body $exercise -Case @(
            @{ Find = '(?<lane>-(?:nvidia|rocm))?(?<arch>-arm64)?$'; Replace = '(?:(?<lane>-(?:nvidia|rocm))|(?<arch>-arm64))?$'; Expected = 'retires only beside its own merge' }
            @{ Find = "+ `$Matches['lane'] + `$Matches['arch']"; Replace = "+ `$Matches['lane']"; Expected = 'retires only beside its own merge' }
        )
    }

    It 'handles a fresh empty store and normalized registry spelling' {
        $empty = New-DelegationFixtureEmptySnapshot 100GB
        $plan = Get-DelegatedRetirementPlan $empty
        Assert-Equal 0 $plan.Images.Count
        Assert-Equal 0 $plan.Containers.Count
        $snapshot = New-DelegationFixtureSnapshot
        $snapshot.Images[2].Tag = 'docker.io/' + $snapshot.Images[2].Tag
        Assert-Equal 1 (Get-DelegatedRetirementPlan $snapshot).Images.Count
    }

    It 'reclaims to 150 GB free, the room a cold Dockerfile.base solve needs, and skips media branches only at that target' {
        Assert-Equal 150 (Get-DelegatedFreeTargetGB)
        $plan = Get-DelegatedStepPlan -Step 'intermediates' -Snapshot (New-DelegationFixtureSnapshot)
        foreach ($case in @(@{ Free = 149GB; Skip = '' }, @{ Free = 150GB; Skip = 'Capacity target already met.' })) {
            $snapshot = New-DelegationFixtureSnapshot
            $snapshot.FreeBytes = $case.Free
            Assert-Equal $case.Skip (Get-DelegatedStepSkipReason -Plan $plan -Snapshot $snapshot) "free $($case.Free / 1GB) GB"
        }
    }

    It 'splits the plan into leftovers, cache and media-branch steps' {
        Assert-Equal 'leftovers|cache|intermediates' ((Get-DelegatedReclaimSteps) -join '|')
        $snapshot = New-DelegationFixtureSnapshot
        $snapshot.Husks = @(
            New-HostHuskRecord 'C:\ProgramData\Docker.bak-20260821-171434'
            New-HostHuskRecord 'C:\ProgramData\containerd.bak-20261212-000000' -Reason 'kept for recovery'
        )
        $leftovers = Get-DelegatedStepPlan -Step leftovers -Snapshot $snapshot
        Assert-Equal ('3' * 64) (($leftovers.Containers | ForEach-Object Id) -join '|')
        Assert-Equal 'C:\ProgramData\Docker.bak-20260821-171434' (($leftovers.Husks | ForEach-Object Path) -join '|')
        Assert-Equal 'C:\ProgramData\containerd.bak-20261212-000000' (($leftovers.PreservedHusks | ForEach-Object Path) -join '|')
        Assert-Equal '0|7|False' ('{0}|{1}|{2}' -f $leftovers.Images.Count, $leftovers.PreservedImages.Count, $leftovers.RegularCache)
        $cache = Get-DelegatedStepPlan -Step cache -Snapshot $snapshot
        Assert-Equal '0|0|0|True' ('{0}|{1}|{2}|{3}' -f $cache.Images.Count, $cache.Containers.Count, $cache.Husks.Count, $cache.RegularCache)
        $intermediates = Get-DelegatedStepPlan -Step intermediates -Snapshot $snapshot
        Assert-Equal $snapshot.Images[1].Tag (($intermediates.Images | ForEach-Object Tag) -join '|')
        Assert-Equal '0|0|3' ('{0}|{1}|{2}' -f $intermediates.Containers.Count, $intermediates.Husks.Count, $intermediates.PreservedContainers.Count)
        $unlisted = New-DelegationFixtureSnapshot
        $unlisted.HusksListed = $false
        Assert-Throws { Get-DelegatedStepPlan -Step leftovers -Snapshot $unlisted } -MessagePattern 'lists the store husks'
    }

    It 'runs leftovers and idle cache whenever present and media branches only below the target' {
        $exercise = {
            $snapshot = New-DelegationFixtureSnapshot
            $plans = @{}
            foreach ($step in @('leftovers', 'cache', 'intermediates')) { $plans[$step] = Get-DelegatedStepPlan -Step $step -Snapshot $snapshot }
            $snapshot.FreeBytes = 170GB
            Assert-Equal '' (Get-MutDelegatedStepSkipReason $plans.leftovers $snapshot) 'leftovers go even above the target'
            Assert-Equal '' (Get-MutDelegatedStepSkipReason $plans.cache $snapshot) 'idle cache goes even above the target'
            Assert-Match 'target already met' (Get-MutDelegatedStepSkipReason $plans.intermediates $snapshot)
            $snapshot.FreeBytes = 50GB
            Assert-Equal '' (Get-MutDelegatedStepSkipReason $plans.cache $snapshot)
            $snapshot.UnusedPrivateRegularBytes = 0
            Assert-Match 'No unused private regular cache' (Get-MutDelegatedStepSkipReason $plans.cache $snapshot)
            $empty = New-DelegationFixtureEmptySnapshot 50GB
            Assert-Match 'No diag- image, no stopped build-step' (Get-MutDelegatedStepSkipReason (Get-DelegatedStepPlan -Step leftovers -Snapshot $empty) $empty)
            Assert-Match 'No media-branch image' (Get-MutDelegatedStepSkipReason (Get-DelegatedStepPlan -Step intermediates -Snapshot $empty) $empty)
            $huskOnly = New-DelegationFixtureEmptySnapshot 170GB -Husks (New-HostHuskRecord 'C:\ProgramData\Docker.bak-20200101-000000')
            $huskPlan = Get-DelegatedStepPlan -Step leftovers -Snapshot $huskOnly
            foreach ($free in 170GB, 50GB) {
                $huskOnly.FreeBytes = $free
                Assert-Equal '' (Get-MutDelegatedStepSkipReason $huskPlan $huskOnly) 'an eligible husk alone is a leftover'
            }
            $diagOnly = New-DelegationFixtureEmptySnapshot 170GB
            $diagOnly.Images = @(New-DelegationFixtureImage 'local/kataglyphis:diag-canary-onnx' 'd')
            Assert-Equal '' (Get-MutDelegatedStepSkipReason (Get-DelegatedStepPlan -Step leftovers -Snapshot $diagOnly) $diagOnly) 'a diag- image alone is a leftover'
        }
        $cases = @(
            New-DelegationFixtureMutation "if (`$Plan.Step -ceq 'intermediates' -and `$Snapshot.FreeBytes -ge `$TargetBytes)" 'if ($false)' 'target already met'
            New-DelegationFixtureMutation "`$Plan.Step -ceq 'intermediates' -and `$Snapshot.FreeBytes" '$Snapshot.FreeBytes' 'idle cache goes even above the target'
            New-DelegationFixtureMutation 'if ($Plan.RegularCache -and $Snapshot.UnusedPrivateRegularBytes -le 0)' 'if ($false)' 'No unused private regular cache'
            New-DelegationFixtureMutation "if (`$Plan.Step -ceq 'intermediates' -and -not `$Plan.Images.Count)" 'if ($false)' 'No media-branch image'
            New-DelegationFixtureMutation 'if ($Plan.Images.Count -or $Plan.Containers.Count -or $Plan.Husks.Count) { return '''' }' '' 'leftovers go even above the target'
            New-DelegationFixtureMutation '$Plan.Containers.Count -or $Plan.Husks.Count' '$Plan.Containers.Count' 'an eligible husk alone is a leftover'
            New-DelegationFixtureMutation '$Plan.Images.Count -or $Plan.Containers.Count' '$Plan.Containers.Count' 'a diag- image alone is a leftover'
        )
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1' -FunctionName 'Get-DelegatedStepSkipReason', 'Get-DelegatedFreeTargetGB' `
            -Case $cases -IncludeControl -Body $exercise
    }

    It 'proves selected husks are gone and retained husks remain' {
        Invoke-InTestDir {
            param($dir)
            $gone = Join-Path $dir 'Docker.bak-20200101-000000'
            $kept = New-Item -ItemType Directory -Path (Join-Path $dir 'containerd.bak-20261212-000000')
            $plan = [pscustomobject]@{ Husks = @([pscustomobject]@{ Path = $gone }); PreservedHusks = @([pscustomobject]@{ Path = $kept.FullName }) }
            Assert-DelegatedHuskOutcome $plan
            $null = New-Item -ItemType Directory -Path $gone
            Assert-Throws { Assert-DelegatedHuskOutcome $plan } -MessagePattern 'Selected store husk remains'
            [IO.Directory]::Delete($gone)
            [IO.Directory]::Delete($kept.FullName)
            Assert-Throws { Assert-DelegatedHuskOutcome $plan } -MessagePattern 'Retained store husk disappeared'
        }
    }

    It 'detects unrelated image container and compiler cache drift' {
        $snapshot = New-DelegationFixtureSnapshot
        $plan = Get-DelegatedRetirementPlan $snapshot
        $after = New-DelegationFixtureRetainedSnapshot $plan
        Assert-DelegatedPreservation $plan $after
        $cases = @(
            @{ Find = 'if (($before -join "`n") -cne ($after -join "`n"))'; Replace = 'if ($false)'; Expected = 'expected an exception' ; Field = 'image' }
            @{ Find = 'if (($beforeContainers -join "`n") -cne ($afterContainers -join "`n"))'; Replace = 'if ($false)'; Expected = 'expected an exception'; Field = 'container' }
            @{ Find = 'if ((@($Plan.CacheMounts | Sort-Object) -join "`n") -cne (@($Snapshot.CacheMounts | Sort-Object) -join "`n"))'; Replace = 'if ($false)'; Expected = 'expected an exception'; Field = 'cache' }
        )
        foreach ($case in $cases) {
            $exercise = {
                param($field)
                $source = New-DelegationFixtureSnapshot
                $keep = Get-DelegatedRetirementPlan $source
                $changed = New-DelegationFixtureRetainedSnapshot $keep
                if ($field -eq 'image') { $changed.Images = @($changed.Images | Select-Object -Skip 1) }
                if ($field -eq 'container') { $changed.Containers = @() }
                if ($field -eq 'cache') { $changed.CacheMounts = @('cache-one') }
                Assert-Throws { Assert-MutDelegatedPreservation $keep $changed } -MessagePattern 'differ'
            }
            Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1' -FunctionName 'Assert-DelegatedPreservation' `
                -BodyArgumentList @($case.Field) -IncludeControl -Find $case.Find -Replace $case.Replace -Expected $case.Expected -Body $exercise
        }
    }
}
