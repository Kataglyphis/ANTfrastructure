#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: containerd behavior, real writable-layer contents, volume preservation or operating-system privileges.

Describe 'Canonical stopped container retirement' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Containers)
        # The inspection reads whatever container a test last put in $script:container.
        function Invoke-StevedoreRead { param($Store, $Arguments, $FailureMessage) ConvertTo-Json -InputObject @($script:container) -Depth 6 }
        function ConvertFrom-StevedoreJson { param($Raw, $Context) $Raw | ConvertFrom-Json }
    }

    It 'requires full unique container and expected image identities' {
        $id = 'a' * 64
        $image = 'sha256:' + ('b' * 64)
        Assert-Equal 1 @(Get-StevedoreTargets -Container @($id) @($image)).Count
        Assert-Throws { Get-StevedoreTargets -Container @($id) @() } -MessagePattern 'expected image'
        Assert-Throws { Get-StevedoreTargets -Container @('short') @($image) } -MessagePattern 'Full container'
        Assert-Throws { Get-StevedoreTargets -Container @($id, $id) @($image, $image) } -MessagePattern 'Duplicate'
    }

    It 'recognizes the explicit disposable label without treating missing labels as permission' {
        $item = New-DelegationFixtureContainer
        Assert-True (ConvertTo-HostContainerRecord $item).Disposable
        $item.Config.Labels = $null
        Assert-False (ConvertTo-HostContainerRecord $item).Disposable
        $item.State.Running = 'false'
        Assert-Throws { ConvertTo-HostContainerRecord $item } -MessagePattern 'running state'
    }

    It 'refuses active unmarked changed and unknown container state' {
        $script:container = New-DelegationFixtureContainer
        $target = @(Get-StevedoreTargets -Container @($script:container.Id) @($script:container.Image))[0]
        Assert-StevedoreContainerTarget -Store @{} -Target $target
        foreach ($case in @('running', 'unmarked', 'changed', 'unknown')) {
            $script:container = New-DelegationFixtureContainer
            switch ($case) {
                running { $script:container.State.Running = $true }
                unmarked { $script:container.Config.Labels = $null }
                changed { $script:container.Image = 'sha256:' + ('c' * 64) }
                unknown { $script:container.State.Status = 'unknown' }
            }
            Assert-Throws { Assert-StevedoreContainerTarget -Store @{} -Target $target } -MessagePattern 'Container'
        }
    }

    It 'classifies a BuildKit build-step leftover only by its exact shape' {
        $step = New-DelegationFixtureStepContainer
        $record = ConvertTo-HostContainerRecord $step
        Assert-Equal 'buildkit-step|created|False|False' ('{0}|{1}|{2}|{3}' -f $record.Kind, $record.Status, $record.Running, $record.Disposable)
        foreach ($labels in 'none', 'empty') { Assert-Equal 'buildkit-step' (ConvertTo-HostContainerRecord (New-DelegationFixtureStepContainer -Labels $labels)).Kind $labels }
        Assert-Equal 'nerdctl' (ConvertTo-HostContainerRecord (New-DelegationFixtureContainer)).Kind
        $faults = @(
            @{ Id = 'NG8A4FMPR5HMB23233IGWRMFM' }
            @{ Id = 'ng8a4fmpr5hmb23233igwrmfmx' }
            @{ Image = 'sha256:' + ('b' * 64) }
            @{ Image = $null }
            @{ Config = [pscustomobject]@{ Labels = [pscustomobject]@{ 'nerdctl/name' = 'probe' } } }
        )
        Assert-DelegationPropertyRefusals -Prototype $step -Fault $faults -MessagePattern 'identity is unknown' -Body { param($changed) ConvertTo-HostContainerRecord $changed }
    }

    It 'retires a stopped build-step leftover only with its empty image identity' {
        $id = 'ng8a4fmpr5hmb23233igwrmfm'
        Assert-Equal '' @(Get-StevedoreTargets -Container @($id) @(''))[0].Image
        Assert-Throws { Get-StevedoreTargets -Container @($id) @('sha256:' + ('b' * 64)) } -MessagePattern 'Full container'
        Assert-Throws { Get-StevedoreTargets -Container @('a' * 64) @('') } -MessagePattern 'Full container'
        $script:container = New-DelegationFixtureStepContainer
        $target = @(Get-StevedoreTargets -Container @($id) @(''))[0]
        Assert-StevedoreContainerTarget -Store @{} -Target $target
        $script:container = New-DelegationFixtureStepContainer -Running
        Assert-Throws { Assert-StevedoreContainerTarget -Store @{} -Target $target } -MessagePattern 'Container'
    }

    It 'does not force removal or remove volumes' {
        Assert-DelegationFixtureRemovalCommand
    }
}
