#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Fake-daemon arguments and unit/wiring checks only; actual reclaimed bytes and privilege delegation need host receipts.

Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.Common.psm1') -ErrorAction Stop

Describe 'Stevedore selected reclaim' {
    BeforeAll {
    function Invoke-ReclaimFixture {
        param([object[]]$Targets, [bool]$Prune, [int]$TargetGB = 100, [bool]$Apply, [string]$Namespace = 'buildkit',
            [string]$Address = 'npipe://bk', [string]$ContainerdAddress = 'npipe://ctr', [switch]$AllUnused, [string]$ExpectedEvents = $null)
        Invoke-StevedoreReclaim -Targets $Targets -PruneRegular $Prune -TargetGB $TargetGB -DoApply $Apply -AllUnused:$AllUnused `
            -Nerdctl 'nerdctl' -Buildctl 'buildctl' -Namespace $Namespace -Address $Address -ContainerdAddress $ContainerdAddress
        if ($null -ne $ExpectedEvents) { Assert-Equal $ExpectedEvents ($script:events -join '|') }
    }
    function Assert-ReclaimDriftFixture {
        param([ValidateSet('Config', 'Manifest')][string]$Kind, [int]$ChangeAfter, [object[]]$Targets, [bool]$Prune, [string]$ExpectedEvents, [string]$Because = '')
        if ($Kind -ceq 'Config') {
            $digit = if ($ChangeAfter) { 'a' } else { 'b' }
            $script:currentImageId = 'sha256:' + ($digit * 64)
            $script:inspectionCount = 0
            $script:changeAfter = $ChangeAfter
        } else {
            $digit = if ($ChangeAfter) { 'c' } else { 'd' }
            $script:currentManifest = 'sha256:' + ($digit * 64)
            $script:manifestInspectionCount = 0
            $script:manifestChangeAfter = $ChangeAfter
        }
        Assert-Throws { Invoke-ReclaimFixture -Targets $Targets -Prune $Prune -Apply $true } -MessagePattern 'changed since review'
        Assert-Equal $ExpectedEvents ($script:events -join '|') $Because
    }
    function Assert-StevedoreTargetRefusal {
        param([string[]]$Tags, [object[]]$Ids, [object[]]$Manifests = $null, [switch]$Container, [Parameter(Mandatory)][string]$MessagePattern)
        $options = @{ Tags = $Tags; Ids = $Ids }
        if ($null -ne $Manifests) { $options.Manifests = $Manifests }
        if ($Container) { $options.Container = $true }
        Assert-Throws { Get-StevedoreTargets @options } -MessagePattern $MessagePattern
    }
    function Assert-StevedoreTargetRefusalCases {
        param([object[]]$Cases)
        foreach ($case in $Cases) {
            $options = $case.Clone()
            $null = $options.Remove('Group')
            Assert-StevedoreTargetRefusal @options
        }
    }
    function Get-StevedoreTargetRefusalCases {
        param([ValidateSet('Selector', 'Manifest')][string]$Group)
        $cases = @(
            @{ Group = 'Selector'; Tags = @('local/example:stage'); Ids = @(); MessagePattern = 'one expected' }
            @{ Group = 'Selector'; Tags = @('local/example:*'); Ids = @($script:currentImageId); MessagePattern = 'Invalid explicit' }
            @{ Group = 'Selector'; Tags = @('local/example:stage', 'local/example:stage'); Ids = @($script:currentImageId, $script:currentImageId); MessagePattern = 'Duplicate' }
            @{ Group = 'Selector'; Tags = @('local/example:stage'); Ids = @('sha256:abcd'); MessagePattern = 'full lowercase' }
            @{ Group = 'Manifest'; Tags = @('local/example:stage'); Ids = @($script:currentImageId); Manifests = @($script:currentManifest, $script:currentManifest); MessagePattern = 'One expected manifest' }
            @{ Group = 'Manifest'; Tags = @('local/example:stage'); Ids = @($script:currentImageId); Manifests = @('sha256:abcd'); MessagePattern = 'Expected image manifest' }
            @{ Group = 'Manifest'; Tags = @('a' * 64); Ids = @($script:currentImageId); Container = $true; Manifests = @($script:currentManifest); MessagePattern = 'One expected manifest' }
        )
        return @($cases | Where-Object Group -CEQ $Group)
    }
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Clear-DiskSpace.ps1' -FunctionName `
        'Get-StevedoreTargets', 'Assert-StevedoreTarget', 'Assert-StevedoreReclaimOptions', 'Invoke-StevedoreReclaim', 'Assert-StevedoreSelectors')

    function Get-StevedoreImageId { param($Store, $Tag) $script:inspectionCount++; if ($script:changeAfter -and $script:inspectionCount -gt $script:changeAfter) { return ('sha256:' + ('b' * 64)) }; return $script:currentImageId }
    function Get-StevedoreImageManifest { param($Store, $Tag) $script:manifestInspectionCount++; if ($script:manifestChangeAfter -and $script:manifestInspectionCount -gt $script:manifestChangeAfter) { return ('sha256:' + ('d' * 64)) }; return $script:currentManifest }
    function Assert-StevedoreAdmin { $script:events.Add('admin') }
    function Assert-StevedoreIdle { param($Buildctl, $Address) $script:events.Add("idle:$Address") }
    function Invoke-StevedoreRemoval { param($Store, $Tag) $script:events.Add("remove:$($Store.Address):$($Store.Namespace):$Tag") }
    function Invoke-StevedoreRegularPrune { param($Buildctl, $Address, $TargetGB, [switch]$AllUnused) $script:events.Add("prune:${Address}:${TargetGB}:$AllUnused") }
    function Write-HostMaintenanceMessage { param($Message) }
    }

    BeforeEach {
        $script:currentImageId = 'sha256:' + ('a' * 64)
        $script:currentManifest = 'sha256:' + ('c' * 64)
        $script:events = [Collections.Generic.List[string]]::new()
        $script:inspectionCount = 0
        $script:manifestInspectionCount = 0
        $script:changeAfter = 0
        $script:manifestChangeAfter = 0
        $script:target = @(Get-StevedoreTargets -Tags @('local/example:stage') -Ids @($script:currentImageId))
    }

    It 'rejects unmatched, wildcard, duplicate, and non-full image selectors' {
        Assert-StevedoreTargetRefusalCases @(Get-StevedoreTargetRefusalCases 'Selector')
    }

    It 'rejects daemon-only parameters instead of falling into general cleanup' {
        foreach ($name in @('ImageTag', 'ExpectedImageId', 'ExpectedImageManifest', 'ContainerId', 'ExpectedContainerImageId', 'RegularCache', 'StevedoreNamespace', 'BuildkitAddress', 'ContainerdAddress')) {
            Assert-Throws { Assert-StevedoreSelectors -Selected $false -BoundParameters @($name) } -MessagePattern 'requires -StevedoreOnly'
        }
        Assert-StevedoreSelectors -Selected $false -BoundParameters @('Apply')
        Assert-StevedoreSelectors -Selected $true -BoundParameters @('ContainerdAddress')
    }

    It 'previews, applies only selected operations, and stops on ID drift' {
        Invoke-ReclaimFixture -Targets $script:target -Prune $true -Apply $false -Address 'npipe:////./pipe/buildkitd' -ContainerdAddress 'npipe://containerd' -ExpectedEvents ''
        Invoke-ReclaimFixture -Targets $script:target -Prune $false -Apply $true -Namespace 'custom' -Address 'npipe:////./pipe/test' -ContainerdAddress 'npipe://containerd' -ExpectedEvents 'admin|idle:npipe:////./pipe/test|idle:npipe:////./pipe/test|remove:npipe://containerd:custom:local/example:stage'
        $script:events.Clear()
        Invoke-ReclaimFixture -Targets @() -Prune $true -TargetGB 120 -Apply $true -Namespace 'custom' -Address 'npipe:////./pipe/test' -ContainerdAddress 'npipe://containerd' -ExpectedEvents 'admin|idle:npipe:////./pipe/test|idle:npipe:////./pipe/test|prune:npipe:////./pipe/test:120:False'
        $script:events.Clear()
        Invoke-ReclaimFixture -Targets @() -Prune $true -TargetGB 120 -Apply $true -AllUnused -Namespace 'custom' -Address 'npipe:////./pipe/test' -ContainerdAddress 'npipe://containerd' -ExpectedEvents 'admin|idle:npipe:////./pipe/test|idle:npipe:////./pipe/test|prune:npipe:////./pipe/test:120:True'
        $script:events.Clear()
        Assert-ReclaimDriftFixture -Kind Config -ChangeAfter 0 -Targets $script:target -Prune $true -ExpectedEvents ''
        Assert-ReclaimDriftFixture -Kind Config -ChangeAfter 1 -Targets $script:target -Prune $true -ExpectedEvents 'admin|idle:npipe://bk|idle:npipe://bk'
        $script:events.Clear()
        $other = @(Get-StevedoreTargets -Tags @('local/example:other') -Ids @($script:currentImageId))
        Assert-ReclaimDriftFixture -Kind Config -ChangeAfter 3 -Targets @($script:target[0], $other[0]) -Prune $true -ExpectedEvents 'admin|idle:npipe://bk|idle:npipe://bk|remove:npipe://ctr:buildkit:local/example:stage|idle:npipe://bk'
    }

    It 'checks expected manifest and config independently through the final removal boundary' {
        $target = @(Get-StevedoreTargets -Tags @('local/example:stage') -Ids @($script:currentImageId) -Manifests @($script:currentManifest))
        Assert-Equal $script:currentManifest $target[0].Manifest
        Assert-StevedoreTargetRefusalCases @(Get-StevedoreTargetRefusalCases 'Manifest')
        Invoke-ReclaimFixture -Targets $target -Prune $false -Apply $true -ExpectedEvents 'admin|idle:npipe://bk|idle:npipe://bk|remove:npipe://ctr:buildkit:local/example:stage'
        $script:events.Clear()
        Assert-ReclaimDriftFixture -Kind Manifest -ChangeAfter 0 -Targets $target -Prune $false -ExpectedEvents ''
        Assert-ReclaimDriftFixture -Kind Manifest -ChangeAfter 1 -Targets $target -Prune $false -ExpectedEvents 'admin|idle:npipe://bk|idle:npipe://bk' -Because 'manifest-only drift stops before removal'
    }

    It 'rejects empty selections and option-shaped namespace or address' {
        Assert-Throws { Invoke-StevedoreReclaim -Targets @() -PruneRegular $false -TargetGB 100 -DoApply $false -Namespace buildkit -Address 'npipe://x' } -MessagePattern 'Select image'
        Assert-Throws { Invoke-StevedoreReclaim -Targets $script:target -PruneRegular $false -TargetGB 100 -DoApply $false -Namespace '-bad' -Address 'npipe://x' } -MessagePattern 'namespace'
        Assert-Throws { Invoke-StevedoreReclaim -Targets $script:target -PruneRegular $false -TargetGB 100 -DoApply $false -Namespace buildkit -Address '-bad' } -MessagePattern 'address'
        Assert-Throws { Invoke-StevedoreReclaim -Targets $script:target -PruneRegular $false -TargetGB 100 -DoApply $false -Namespace buildkit -Address 'npipe://x' -ContainerdAddress '-bad' } -MessagePattern 'containerd address'
    }
}

Describe 'Stevedore daemon calls' {
    BeforeAll {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/modules/WindowsHostMaintenance.Common.psm1' -FunctionName 'Get-BuildkitUsageRecords', 'Invoke-StevedoreRead')
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Clear-DiskSpace.ps1' -FunctionName `
        'Get-BuildkitFreeTargetMB', 'ConvertFrom-StevedoreJson', 'Assert-BuildkitIdle', 'Assert-StevedoreIdle', 'Get-StevedoreInspection', 'Get-StevedoreImageId', 'Get-StevedoreImageManifest', 'Invoke-StevedoreRemoval', 'Invoke-StevedoreRegularPrune')

    function Invoke-FakeDaemon {
        $script:calls.Add(($args -join '|'))
        $global:LASTEXITCODE = if ($args -contains '--namespace') { $script:nerdctlExit } else { $script:buildctlExit }
        if ($args -contains 'ps') { if ($script:running) { 'container1' }; return }
        if ($args -contains 'images') { '{"Name":"local/example:tag","ID":"sha256:' + ('c' * 64) + '"}'; return }
        if ($args -contains 'inspect') {
            '['
            '  {'
            '    "Id": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"'
            '  }'
            ']'
        }
        if ($args -contains 'du') { $script:usage }
    }
    }

    BeforeEach {
        $script:calls = [Collections.Generic.List[string]]::new()
        $script:nerdctlExit = 0
        $script:buildctlExit = 0
        $script:running = $false
        $script:usage = '[{"inUse":false}]'
        $script:store = [pscustomobject]@{ Tool = 'Invoke-FakeDaemon'; Namespace = 'custom'; Address = 'npipe://ctr' }
    }


    It 'routes inspections, removals, and regular-only pruning to explicit endpoints' {
        $id = Get-StevedoreImageId -Store $script:store -Tag 'local/example:tag'
        Assert-Equal ('sha256:' + ('a' * 64)) $id
        Invoke-StevedoreRemoval -Store $script:store -Tag 'local/example:tag'
        Invoke-StevedoreRegularPrune -Buildctl Invoke-FakeDaemon -Address 'npipe://bk' -TargetGB 100
        Assert-Equal '--address|npipe://ctr|--namespace|custom|image|inspect|local/example:tag' $script:calls[0]
        Assert-Equal '--address|npipe://ctr|--namespace|custom|rmi|local/example:tag' $script:calls[1]
        Assert-Equal '--addr|npipe://bk|prune|--filter|type==regular|--free-storage|107375' $script:calls[2]
        Invoke-StevedoreRegularPrune -Buildctl Invoke-FakeDaemon -Address 'npipe://bk' -TargetGB 100 -AllUnused
        Assert-Equal '--addr|npipe://bk|prune|--filter|type==regular' $script:calls[3] 'all unused cache drops the free-space limit'
        Assert-Equal ('sha256:' + ('c' * 64)) (Get-StevedoreImageManifest -Store $script:store -Tag 'local/example:tag')
        Assert-Equal '--address|npipe://ctr|--namespace|custom|images|--no-trunc|--format|{{json .}}' $script:calls[4]
        Assert-Throws { Get-StevedoreImageManifest -Store $script:store -Tag 'local/example:other' } -MessagePattern 'manifest is unknown or changed'
    }

    It 'refuses active containers, in-use records, invalid usage, and native errors' {
        Mock Get-Process { }
        Assert-StevedoreIdle -Store $script:store -Buildctl Invoke-FakeDaemon -Address 'npipe://bk'
        Assert-Equal '--address|npipe://ctr|--namespace|custom|ps|--quiet|--no-trunc' $script:calls[0]
        $script:running = $true
        Assert-Throws { Assert-StevedoreIdle -Store $script:store -Buildctl Invoke-FakeDaemon -Address 'npipe://bk' } -MessagePattern 'containers are running'
        $script:running = $false
        $script:usage = '[{"inUse":true}]'
        Assert-Throws { Assert-StevedoreIdle -Store $script:store -Buildctl Invoke-FakeDaemon -Address 'npipe://bk' } -MessagePattern 'in-use'
        $script:usage = '[{}]'
        Assert-Throws { Assert-StevedoreIdle -Store $script:store -Buildctl Invoke-FakeDaemon -Address 'npipe://bk' } -MessagePattern 'no valid inUse'
        $script:nerdctlExit = 1
        Assert-Throws { Assert-StevedoreIdle -Store $script:store -Buildctl Invoke-FakeDaemon -Address 'npipe://bk' } -MessagePattern 'Cannot inspect Stevedore containers'
        Assert-Throws { Invoke-StevedoreRemoval -Store $script:store -Tag 'local/example:tag' } -MessagePattern 'removal failed'
        $script:buildctlExit = 1
        Assert-Throws { Invoke-StevedoreRegularPrune -Buildctl Invoke-FakeDaemon -Address 'npipe://bk' -TargetGB 100 } -MessagePattern 'prune failed'
    }
}
