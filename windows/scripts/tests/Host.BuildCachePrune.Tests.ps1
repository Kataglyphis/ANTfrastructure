#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Describe 'Invoke-BuildCachePrune: the explicit target and -Apply reach Clear-DiskSpace' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Invoke-BuildCachePrune.ps1' -FunctionName 'Get-BuildCachePruneArgs')

    It 'sends the explicit target as KeepGB, report-only by default, with explicit daemon addresses' {
        $splat = Get-BuildCachePruneArgs -TargetGiB 56
        Assert-Equal 56 $splat.KeepGB 'the target is the free-space goal, not the 100 GiB default'
        Assert-True $splat.StevedoreOnly 'the prune stays inside -StevedoreOnly'
        Assert-True $splat.RegularCache 'the regular-cache prune is what runs'
        Assert-False $splat.Apply 'a call without -Apply reports only'
        Assert-Equal 'npipe:////./pipe/buildkitd' $splat.BuildkitAddress 'the daemon address is explicit'
    }

    It 'passes -Apply through when asked' {
        $splat = Get-BuildCachePruneArgs -TargetGiB 56 -Apply
        Assert-True $splat.Apply 'the removal needs an explicit -Apply'
    }

    It 'refuses a zero or out-of-range target' {
        foreach ($bad in 0, 2097152) {
            $refused = $false
            try { $null = Get-BuildCachePruneArgs -TargetGiB $bad } catch { $refused = $true }
            Assert-True $refused "a target of $bad is refused, never sent on"
        }
    }
}

Describe 'Invoke-BuildCachePrune: the plan takes unused, non-shared, least-recently-used regular records' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Invoke-BuildCachePrune.ps1' -FunctionName 'Get-BuildCachePrunePlan')
    Import-Module (Join-Path $PSScriptRoot 'HostMaintenance.Fixture.psm1') -ErrorAction Stop
    $records = @(
        New-HostBuildCacheRecord a 2GB '2026-10-21T08:00:00.123456789Z'
        New-HostBuildCacheRecord b 3GB '2026-10-20T08:00:00Z'
        New-HostBuildCacheRecord c 50GB '2026-10-01T08:00:00Z' -InUse
        New-HostBuildCacheRecord d 40GB '2026-10-02T08:00:00Z' -Shared
        New-HostBuildCacheRecord e 9GB '2026-10-03T08:00:00Z' -Type exec.cachemount
        New-HostBuildCacheRecord f 4GB '2026-10-22T08:00:00Z'
    )

    It 'skips in-use, shared and non-regular records, and stops once the gap is closed' {
        # 52 GiB free against a 56 GiB target: a 4 GiB gap.
        $plan = Get-BuildCachePrunePlan -Records $records -FreeBytes (52GB) -TargetGiB 56
        Assert-Equal 2 $plan.Selected.Count 'only b and a are needed: b is older, a closes the 4 GiB gap'
        Assert-Equal 'b' $plan.Selected[0].id 'the least-recently-used record goes first'
        Assert-Equal 'a' $plan.Selected[1].id 'the 9-digit timestamp of a sorts after b'
        Assert-Equal 5GB $plan.SelectedBytes 'the selection stops at the first sum that covers the gap'
        Assert-True $plan.Enough 'the gap is covered'
    }

    It 'selects nothing when the target is already met' {
        $plan = Get-BuildCachePrunePlan -Records $records[0] -FreeBytes (56GB) -TargetGiB 56
        Assert-Equal 0 $plan.Selected.Count 'no gap, nothing to prune'
        Assert-True $plan.Enough 'a met target counts as covered'
    }

    It 'reports a shortfall when every candidate cannot close the gap' {
        $plan = Get-BuildCachePrunePlan -Records $records[0..1] -FreeBytes (10GB) -TargetGiB 56
        Assert-Equal 2 $plan.Selected.Count 'every candidate is listed when the gap cannot be closed'
        Assert-False $plan.Enough 'the shortfall is stated, not hidden'
    }
}
