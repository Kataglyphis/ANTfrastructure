#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: actual daemons, task registration, ACL enforcement, physical reclamation or concurrent engine mutations.

Describe 'Delegated Stevedore retention' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        Import-Module (Join-Path $PSScriptRoot 'HostMaintenance.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Policy)
        $script:helperPrelude = Get-DelegationHelperPrelude
        function Assert-DelegationReferrerPlan {
            param($Plan, [string]$SelectedMessage, [string]$PreservedMessage)
            Assert-True (('5' * 64) -cin @($Plan.PreservedContainers | ForEach-Object Id)) $PreservedMessage
            Assert-Equal ('3' * 64) (($Plan.Containers | ForEach-Object Id) -join '|') $SelectedMessage
            Assert-Equal 3 $Plan.PreservedContainers.Count
        }
        function Assert-DelegationOneShotImagePlan {
            param($Snapshot, $Identity)
            $plan = Get-DelegatedStepPlan -Step one-shot -Snapshot $Snapshot
            Assert-Equal $Identity.Tag (($plan.Images | ForEach-Object Tag) -join '|')
            return $plan
        }
        function Assert-DelegationOneShotDriftRefusal {
            param($Snapshot, [ValidateSet('Manifest', 'Config')][string]$Field, [Parameter(Mandatory)][scriptblock]$Selection)
            $drift = 'sha256:' + ('f' * 64)
            if ($Field -ceq 'Manifest') { $null = Set-DelegationFixtureOneShotIdentity $Snapshot -Manifest $drift }
            else { $null = Set-DelegationFixtureOneShotIdentity $Snapshot -Config $drift }
            Assert-Throws { & $Selection $Snapshot } -MessagePattern 'Pinned one-shot identity changed'
        }
        function Invoke-DelegationPolicyMutation {
            param([string[]]$FunctionName = @('ConvertTo-DelegatedImageTag', 'Test-DelegatedImageReferenced', 'Test-DelegatedProtectedImageTag', 'Get-DelegatedOneShotSelection', 'Get-DelegatedRecurringImageSelection', 'Get-DelegatedDiagImageSelection', 'Get-DelegatedRetirementPlan'), [Parameter(Mandatory)][scriptblock]$Body, [object[]]$Case)
            Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1' -FunctionName $FunctionName `
                -Prelude $script:helperPrelude -IncludeControl -Body $Body -Case $Case
        }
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
        Invoke-DelegationPolicyMutation -Body $diagRetirement -Case @(
            @{ Find = "'leftovers' { `$diagImages }"; Replace = "'leftovers' { @() }"; Expected = 'only unused diag- tags' }
            @{ Find = "'intermediates' { `$branchImages }"; Replace = "'intermediates' { @(`$branchImages) + @(`$diagImages) }"; Expected = 'not media branches' }
            @{ Find = '-and -not (Test-DelegatedImageReferenced $_ $ProtectedContainers)'; Replace = ''; Expected = 'only unused diag- tags' }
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
        Invoke-DelegationPolicyMutation -Body $exercise -Case @(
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

    It 'splits the plan into one-shot, leftovers, cache and media-branch steps' {
        Assert-Equal 'one-shot|leftovers|cache|intermediates' ((Get-DelegatedReclaimSteps) -join '|')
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

    It 'selects one-shot identities exactly and refuses drift or kept references' {
        $snapshot = New-DelegationFixtureSnapshot
        $snapshot.Containers = @()
        $identity = Set-DelegationFixtureOneShotIdentity $snapshot
        $plan = Assert-DelegationOneShotImagePlan $snapshot $identity
        Assert-Equal '' (Get-DelegatedStepSkipReason -Plan $plan -Snapshot $snapshot)

        $disposable = New-DelegationFixtureReferrerSnapshot
        $identity = $disposable.Images[1]
        $plan = Assert-DelegationOneShotImagePlan $disposable $identity
        Assert-DelegationReferrerPlan $plan 'the worker removes a disposable referrer first' 'an unrelated disposable container stays for leftovers'

        $absent = New-DelegationFixtureMissingSnapshot
        $plan = Get-DelegatedStepPlan -Step one-shot -Snapshot $absent
        Assert-Equal 0 $plan.Images.Count 'an absent pinned identity is already complete'
        Assert-Match 'No pinned one-shot identity remains' (Get-DelegatedStepSkipReason -Plan $plan -Snapshot $absent)

        $drift = New-DelegationFixtureSnapshot
        $drift.Containers = @()
        Assert-DelegationOneShotDriftRefusal $drift Manifest { param($Snapshot) Get-DelegatedStepPlan -Step one-shot -Snapshot $Snapshot }
        $configDrift = New-DelegationFixtureSnapshot
        $configDrift.Containers = @()
        Assert-DelegationOneShotDriftRefusal $configDrift Config { param($Snapshot) Get-DelegatedStepPlan -Step one-shot -Snapshot $Snapshot }

        $prefix = New-DelegationFixtureSnapshot
        $prefix.Containers = @()
        $identity = Set-DelegationFixtureOneShotIdentity $prefix -ImageIndex 1 -DockerIO
        Assert-Equal $identity.Tag ((Get-DelegatedStepPlan -Step one-shot -Snapshot $prefix).Images[0].Tag) 'a plan prefix matches the raw inventory tag'
        $prefixInverse = New-DelegationFixtureSnapshot
        $prefixInverse.Containers = @()
        $identity = Set-DelegationFixtureOneShotIdentity $prefixInverse -ImageIndex 1
        $prefixInverse.Images[1].Tag = 'docker.io/' + $identity.Tag
        Assert-Equal $prefixInverse.Images[1].Tag ((Get-DelegatedStepPlan -Step one-shot -Snapshot $prefixInverse).Images[0].Tag) 'an inventory prefix remains the removal selector'
        $duplicate = New-DelegationFixtureSnapshot
        $duplicate.Containers = @()
        $identity = Set-DelegationFixtureOneShotIdentity $duplicate
        $alias = $identity.PSObject.Copy()
        $alias.Tag = 'docker.io/' + $identity.Tag
        $duplicate.Images += $alias
        Assert-Throws { Get-DelegatedStepPlan -Step one-shot -Snapshot $duplicate } -MessagePattern 'Pinned one-shot identity changed'

        $referenced = New-DelegationFixtureReferencedSnapshot
        Assert-Throws { Get-DelegatedStepPlan -Step one-shot -Snapshot $referenced } -MessagePattern 'Pinned one-shot image is still referenced'
        $manifestReferenced = New-DelegationFixtureReferencedSnapshot -Reference Manifest
        Assert-Throws { Get-DelegatedStepPlan -Step one-shot -Snapshot $manifestReferenced } -MessagePattern 'Pinned one-shot image is still referenced'
    }

    It 'mutation-tests exact one-shot identities, references and disposable referrers' {
        $exercise = {
            $source = New-DelegationFixtureSnapshot
            $identity = Set-DelegationFixtureOneShotIdentity $source -ImageIndex 1
            $selected = @(Get-MutDelegatedOneShotSelection $source -ProtectedContainers @($source.Containers[0], $source.Containers[2]))
            Assert-Equal $identity.Tag (($selected | ForEach-Object Tag) -join '|') 'exact identity'
            $prefix = New-DelegationFixtureSnapshot
            $identity = Set-DelegationFixtureOneShotIdentity $prefix -ImageIndex 1 -DockerIO
            $selected = @(Get-MutDelegatedOneShotSelection $prefix)
            Assert-Equal $identity.Tag (($selected | ForEach-Object Tag) -join '|') 'prefix-normalized identity'
            $missing = New-DelegationFixtureMissingSnapshot
            Assert-Equal 0 @(Get-MutDelegatedOneShotSelection $missing).Count 'missing identity stays complete'
            $drift = New-DelegationFixtureSnapshot
            Assert-DelegationOneShotDriftRefusal $drift Manifest { param($Snapshot) Get-MutDelegatedOneShotSelection $Snapshot }
            $configDrift = New-DelegationFixtureSnapshot
            Assert-DelegationOneShotDriftRefusal $configDrift Config { param($Snapshot) Get-MutDelegatedOneShotSelection $Snapshot }
            $referenced = New-DelegationFixtureReferencedSnapshot
            Assert-Throws { Get-MutDelegatedOneShotSelection $referenced -ProtectedContainers @($referenced.Containers[0]) } -MessagePattern 'Pinned one-shot image is still referenced'
            $manifestReferenced = New-DelegationFixtureReferencedSnapshot -Reference Manifest
            Assert-Throws { Get-MutDelegatedOneShotSelection $manifestReferenced -ProtectedContainers @($manifestReferenced.Containers[0]) } -MessagePattern 'Pinned one-shot image is still referenced'
        }
        Invoke-DelegationPolicyMutation -Body $exercise -Case @(
            @{ Find = '(ConvertTo-DelegatedImageTag $_.Tag) -ceq $normalizedTag'; Replace = '$false'; Expected = 'exact identity' },
            @{ Find = '(ConvertTo-DelegatedImageTag $_.Tag) -ceq $normalizedTag'; Replace = '$_.Tag -ceq $identity.Tag'; Expected = 'prefix-normalized identity' },
            @{ Find = "return `$Tag -creplace '^docker.io/', ''"; Replace = 'return $Tag'; Expected = 'prefix-normalized identity' },
            @{ Find = 'if (-not $tagged.Count) { continue }'; Replace = 'if ($false) { continue }'; Expected = 'Pinned one-shot identity changed' },
            @{ Find = 'if ($tagged.Count -ne 1 -or $tagged[0].Manifest -cne $identity.Manifest -or $tagged[0].Config -cne $identity.Config)'; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = '$tagged[0].Manifest -cne $identity.Manifest'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = '$tagged[0].Config -cne $identity.Config'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = 'if (Test-DelegatedImageReferenced $tagged[0] $ProtectedContainers)'; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = '$Image.Config -cin $references'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = '-or $Image.Manifest -cin $references'; Replace = ''; Expected = 'expected an exception' }
        )
        $containerExercise = {
            $snapshot = New-DelegationFixtureReferrerSnapshot
            $plan = Get-MutDelegatedRetirementPlan $snapshot -Step one-shot
            Assert-DelegationReferrerPlan $plan 'disposable referrers stay selected' 'unrelated disposable stays for leftovers'
        }
        Invoke-DelegationPolicyMutation -Body $containerExercise -Case @(
            @{ Find = '$containers = @($containers | Where-Object { $_.Image -cin $imageIds })'; Replace = '$containers = @()'; Expected = 'disposable referrers stay selected' },
            @{ Find = '$containers = @($containers | Where-Object { $_.Image -cin $imageIds })'; Replace = '$containers = @($containers | Where-Object { $true })'; Expected = 'unrelated disposable stays for leftovers' }
        )
    }

    It 'mutation-tests the recurring protected-tag boundary' {
        $exercise = {
            Assert-True (Test-MutDelegatedProtectedImageTag 'local/kataglyphis:bk-windows-torch-rocm') 'protected final'
            Assert-True (Test-MutDelegatedProtectedImageTag 'local/kataglyphis:bk-winarm64') 'protected arm64 final'
            Assert-True (Test-MutDelegatedProtectedImageTag 'local/kataglyphis:bk-winarm64-nvidia') 'protected arm64 nvidia final'
            Assert-True (Test-MutDelegatedProtectedImageTag 'example/other:bk-windows-media-core-onnx-nvidia') 'unrelated registry'
            Assert-False (Test-MutDelegatedProtectedImageTag 'local/kataglyphis:bk-windows-media-core-onnx-nvidia') 'branch remains selectable'
        }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1' -FunctionName 'ConvertTo-DelegatedImageTag', 'Test-DelegatedProtectedImageTag' -IncludeControl -Body $exercise -Case @(
            @{ Find = 'if ($normalized -cnotmatch ''^local/kataglyphis:'') { return $true }'; Replace = 'if ($false) { return $true }'; Expected = 'unrelated registry' },
            @{ Find = 'winamd64|winarm64|windows-'; Replace = 'winamd64|windows-'; Expected = 'protected arm64 final' },
            @{ Find = 'return $normalized -cmatch $protected'; Replace = 'return $false'; Expected = 'protected final' },
            @{ Find = 'return $normalized -cmatch $protected'; Replace = 'return $true'; Expected = 'branch remains selectable' }
        )
    }

    It 'keeps final parent handoff and unrelated tags out of the recurring selector' {
        foreach ($tag in @(
            'local/kataglyphis:bk-winamd64-rocm', 'local/kataglyphis:bk-winarm64',
            'local/kataglyphis:bk-winarm64-nvidia', 'local/kataglyphis:bk-windows-torch-rocm',
            'local/kataglyphis:bk-windows-media-rocm', 'local/kataglyphis:bk-windows-sdk-nvidia',
            'local/kataglyphis:bk-windows-tensorrt-sdk-nvidia', 'local/kataglyphis:bk-windows-toolchain-rocm',
            'local/kataglyphis:bk-windows-base', 'local/kataglyphis:bk-windows-media-llama-rocm',
            'local/kataglyphis:bk-windows-media-migraphx-rocm', 'example/other:bk-windows-media-core-onnx-nvidia'
        )) {
            Assert-True (Test-DelegatedProtectedImageTag $tag) $tag
        }
        Assert-False (Test-DelegatedProtectedImageTag 'local/kataglyphis:bk-windows-media-core-onnx-nvidia')
        $snapshot = New-DelegationFixtureEmptySnapshot 50GB
        $snapshot.Images = @(
            New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-core-onnx-nvidia' 'a'
            New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-nvidia' 'b'
            New-DelegationFixtureImage 'local/kataglyphis:bk-windows-torch-rocm' 'c'
            New-DelegationFixtureImage 'local/kataglyphis:bk-winamd64-rocm' 'd'
            New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-llama-rocm' 'e'
            New-DelegationFixtureImage 'example/other:bk-windows-media-core-onnx-nvidia' 'f'
        )
        $plan = Get-DelegatedRetirementPlan $snapshot
        Assert-Equal 1 $plan.Images.Count
        Assert-Equal $snapshot.Images[0].Tag $plan.Images[0].Tag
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
            Assert-Match 'No pinned one-shot identity remains' (Get-MutDelegatedStepSkipReason (Get-DelegatedStepPlan -Step one-shot -Snapshot $empty) $empty)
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
            New-DelegationFixtureMutation "if (`$Plan.Step -ceq 'one-shot') {" 'if ($false) {' 'No pinned one-shot identity remains'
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
            @{ Find = "Assert-HostIdentityEqual `$Plan.PreservedImages `$Snapshot.Images @('Tag', 'Manifest', 'Config') 'Retained image identities differ.'"; Replace = ''; Expected = 'expected an exception' ; Field = 'image' }
            @{ Find = "Assert-HostIdentityEqual `$Plan.PreservedContainers `$Snapshot.Containers @('Id', 'Image', 'Status') 'Retained container identities differ.'"; Replace = ''; Expected = 'expected an exception'; Field = 'container' }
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
            Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Policy.psm1' -FunctionName 'Assert-DelegatedPreservation' -Prelude $script:helperPrelude `
                -BodyArgumentList @($case.Field) -IncludeControl -Find $case.Find -Replace $case.Replace -Expected $case.Expected -Body $exercise
        }
    }
}
