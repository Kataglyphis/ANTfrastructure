#requires -Version 7.0
# A preflight gate silently added to or dropped from Build-Buildkit.ps1 fails here.


Describe 'driver preflight contract (Build-Buildkit.ps1)' {

    $windowsDir = Split-Path $PSScriptRoot -Parent | Split-Path -Parent
    $bk = Get-Content (Join-Path $windowsDir 'Build-Buildkit.ps1') -Raw

    # Every gate the surviving driver must wire. Dropping one is the regression.
    $requiredPreflights = @(
        'Assert-SccacheEndpoint',
        'Assert-DiskHeadroom',
        'Assert-Rdna4DriverFloor',
        'Assert-StageDiskHeadroom',
        # containerd/buildkitd infrastructure — BK lane only, and now the only lane.
        'Assert-BuildkitdStepLogEnv',
        # The history gate on every exported image, in Invoke-BkHistoryGate.
        'Assert-ImageConfigPublishable',
        # No nvidia mode=max cache, which carries the TensorRT SDK, in the public package (CON136).
        'Assert-BkCacheExportRef',
        # A ROCm subset cannot inherit a stale post-media parent.
        'Assert-BkRocmStageClosure',
        # A -PushOnly child must not skip the gates or push another ref.
        'Assert-BkPushOnlyRequest',
        # A canary output must never replace a stage image.
        'Assert-BkCanaryArgs'
    )

    It 'wires every required preflight' {
        foreach ($gate in $requiredPreflights) {
            Assert-True ($bk -match [regex]::Escape($gate)) "Build-Buildkit.ps1 must call $gate"
        }
    }

    It 'offers the gate-specific RDNA4 override (backlog #18)' {
        Assert-True ($bk -match '\$SkipRdna4Gate') 'the driver must accept -SkipRdna4Gate'
        Assert-True ($bk -match 'SkipHostChecks -or \$SkipRdna4Gate') 'the RDNA4 driver-floor gate must honor either override'
    }

    It 'catches a NEW Assert-* preflight that was never added to the contract' {
        $called = @([regex]::Matches($bk, '(?m)^\s*(Assert-[A-Za-z0-9]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $unknown = @($called | Where-Object { $_ -notin $requiredPreflights })
        Assert-Equal 0 $unknown.Count "Build-Buildkit.ps1 calls unlisted preflight(s): $($unknown -join ', ') - add it to the contract above"
    }
}
