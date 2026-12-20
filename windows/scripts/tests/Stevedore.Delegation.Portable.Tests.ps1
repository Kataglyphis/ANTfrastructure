#requires -Version 7.0
# NOT covered: live daemons, SYSTEM tasks, ACL enforcement, concurrent changes or physical storage reclamation.
Set-StrictMode -Version Latest

Describe 'Portable delegated maintenance controls' {
    It 'holds an exclusive file lock and rejects a sharing mutation' {
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsHostMaintenance.Common.psm1' -FunctionName 'Open-ExclusiveFile' `
            -Find '[IO.FileShare]::None' -Replace '[IO.FileShare]::ReadWrite' -IncludeControl -Expected 'expected an exception' -Body {
                Invoke-InTestDir {
                    param($dir)
                    $path = Join-Path $dir 'maintenance.lock'
                    $lock = Open-MutExclusiveFile -LiteralPath $path -Mode OpenOrCreate
                    try { Assert-Throws { $probe = Open-MutExclusiveFile -LiteralPath $path -Mode Open; $probe.Dispose() } }
                    finally { $lock.Dispose() }
                }
            }
    }

    It 'accepts empty image and container inventories under strict mode' {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        $prelude = (Get-DelegationHelperPrelude) + "`n" + 'function Invoke-DelegatedContainerdCommand { param($Manifest,$Arguments,$LogRoot,$Name) return @() }'
        Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Inventory.psm1' `
            -FunctionName 'Get-DelegatedContainerdInventory', 'ConvertTo-DelegatedImageTags' -Prelude $prelude -Body {
                Set-StrictMode -Version Latest
                foreach ($kind in @('image', 'container')) {
                    Assert-Equal 0 @(Get-MutDelegatedContainerdInventory @{} fixture empty -Kind $kind).Count
                }
            }
    }

    It 'keeps final images retained container references and compiler caches' {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Policy)
        $snapshot = New-DelegationFixtureSnapshot
        $plan = Get-DelegatedRetirementPlan $snapshot
        Assert-DelegationFixtureSelection $plan $snapshot
        $after = New-DelegationFixtureRetainedSnapshot $plan
        Assert-DelegatedPreservation $plan $after
        $after.CacheMounts = @('missing')
        Assert-Throws { Assert-DelegatedPreservation $plan $after } -MessagePattern 'Compiler cache'
        $snapshot.Containers[0].Image = $snapshot.Images[0].Manifest
        Assert-Equal 1 (Get-DelegatedRetirementPlan $snapshot).Images.Count 'manifest references remain protected'
        $snapshot.Images[2].Tag = 'local/kataglyphis:bk-windows-media-rocm'
        Assert-Equal 0 (Get-DelegatedRetirementPlan $snapshot).Images.Count 'a different lane does not prove a merge'
    }

    It 'keeps final SDK and unrelated tags out of the recurring selector' {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Policy)
        $snapshot = New-DelegationFixtureEmptySnapshot 50GB
        $snapshot.Images = @(
            New-DelegationFixtureImage 'local/kataglyphis:bk-windows-sdk-nvidia' 's'
            New-DelegationFixtureImage 'local/kataglyphis:bk-windows-media-nvidia' 'm'
            New-DelegationFixtureImage 'local/kataglyphis:bk-windows-unrelated-nvidia' 'u'
        )
        Assert-Equal 0 (Get-DelegatedRetirementPlan $snapshot).Images.Count 'final SDK and unrelated tags remain protected'
    }

    It 'requires an exact disposable marker and known full container identities' {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Containers)
        $item = New-DelegationFixtureContainer
        Assert-True (ConvertTo-HostContainerRecord $item).Disposable
        foreach ($value in @('TRUE', 'false', '')) {
            $item.Config.Labels = [pscustomobject]@{ 'org.kataglyphis.antfrastructure.disposable' = $value }
            Assert-False (ConvertTo-HostContainerRecord $item).Disposable 'marker value must be exact'
        }
        $item.Config.Labels = [pscustomobject]@{ 'ORG.KATAGLYPHIS.ANTFRASTRUCTURE.DISPOSABLE' = 'true' }
        Assert-False (ConvertTo-HostContainerRecord $item).Disposable 'marker name must be exact'
        $item.State.Running = 'false'
        Assert-Throws { ConvertTo-HostContainerRecord $item } -MessagePattern 'running state'
        Assert-Throws { Get-StevedoreTargets -Container @('short') @($item.Image) } -MessagePattern 'Full container'
        Assert-Throws { Get-StevedoreTargets -Container @($item.Id) @() } -MessagePattern 'expected image'
        Assert-Throws { Get-StevedoreTargets -Container @($item.Id, $item.Id) @($item.Image, $item.Image) } -MessagePattern 'Duplicate'
    }

    It 'retains plain removal without force or volumes' {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        Assert-DelegationFixtureRemovalCommand
    }

    It 'refuses active or unknown accounting and unfinished history' {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Inventory)
        $usage = New-DelegationFixtureUsageRow
        $history = Get-DelegationFixtureHistory
        Assert-DelegatedStoreIdle @($usage) @($history)
        Assert-DelegationPropertyRefusals -Prototype $usage -Fault @(@{inUse=$true}, @{inUse='false'}, @{shared='false'}, @{size=-1}, @{recordType=''}) -MessagePattern 'active|unknown' -Body {
            param($changed)
            Assert-DelegatedStoreIdle @($changed) @($history)
        }
        Assert-Throws { Assert-DelegatedStoreIdle @($usage) @(Get-DelegationFixtureHistory -Open) } -MessagePattern 'unfinished'
    }
}
