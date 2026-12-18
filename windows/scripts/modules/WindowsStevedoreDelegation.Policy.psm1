#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest

function Get-DelegatedRetirementPlan {
    # A step selects only its own share; whatever the plan does not select is what the preservation check compares.
    param([Parameter(Mandatory)]$Snapshot, [ValidateSet('', 'leftovers', 'cache', 'intermediates')][string]$Step = '')
    $containers = @($Snapshot.Containers | Where-Object {
        ($_.Disposable -or $_.Kind -ceq 'buildkit-step') -and -not $_.Running -and $_.Status -cin @('created', 'exited', 'stopped', 'dead')
    })
    $protectedContainers = @($Snapshot.Containers | Where-Object { $_.Id -cnotin @($containers | ForEach-Object Id) })
    $inUse = @($protectedContainers | ForEach-Object Image)
    $branchImages = @(foreach ($image in $Snapshot.Images) {
        $pattern = '^(?:docker.io/)?local/kataglyphis:bk-windows-(?:media-core(?:-(?:onnx|ffmpeg|opencv|hailo))?|media-litert|media-tvm)(?<lane>-(?:nvidia|rocm))?(?<arch>-arm64)?$'
        if ($image.Tag -cnotmatch $pattern) { continue }
        $merge = 'local/kataglyphis:bk-windows-media' + $Matches['lane'] + $Matches['arch']
        if (-not @($Snapshot.Images | Where-Object { ($_.Tag -creplace '^docker.io/', '') -ceq $merge }).Count) { continue }
        if ($image.Config -cin $inUse -or $image.Manifest -cin $inUse) { continue }
        $image
    })
    # diag- tags name throwaway canaries and probes (Test-BuildCopy.ps1, the -CanaryTag runs): nothing builds on them.
    $diagImages = @($Snapshot.Images | Where-Object {
        $_.Tag -cmatch '^(?:docker.io/)?local/kataglyphis:diag-[a-z0-9][a-z0-9._-]*$' -and $_.Config -cnotin $inUse -and $_.Manifest -cnotin $inUse
    })
    $images = switch ($Step) { '' { @($branchImages) + @($diagImages) } 'leftovers' { $diagImages } 'intermediates' { $branchImages } default { @() } }
    $images = @($images)
    $husks = @($Snapshot.Husks | Where-Object { $_.Store -and $_.Eligible })
    if ($Step -and $Step -cne 'leftovers') { $containers = @(); $husks = @() }
    [pscustomobject]@{
        Step = $Step; Images = $images; Containers = $containers; Husks = $husks; RegularCache = $Step -ceq 'cache'
        PreservedImages = @($Snapshot.Images | Where-Object { $_.Tag -cnotin @($images | ForEach-Object Tag) })
        PreservedContainers = @($Snapshot.Containers | Where-Object { $_.Id -cnotin @($containers | ForEach-Object Id) })
        PreservedHusks = @($Snapshot.Husks | Where-Object { $_.Path -cnotin @($husks | ForEach-Object Path) })
        CacheMounts = @($Snapshot.CacheMounts)
    }
}

# Cheapest first: leftovers hold nothing anyone needs, cache is rebuilt on demand, and media branches cost a rebuild to resume from.
function Get-DelegatedReclaimSteps {
    return @('leftovers', 'cache', 'intermediates')
}

function Get-DelegatedStepPlan {
    param([Parameter(Mandatory)][ValidateSet('leftovers', 'cache', 'intermediates')][string]$Step, [Parameter(Mandatory)]$Snapshot)
    if ($Step -ceq 'leftovers' -and -not $Snapshot.HusksListed) { throw 'The leftovers step needs a snapshot that lists the store husks.' }
    return Get-DelegatedRetirementPlan $Snapshot -Step $Step
}

function Get-DelegatedFreeTargetGB {
    # A cold Dockerfile.base solve drains about 115 GB before its export; see docs/windows-stevedore-and-docker.md#the-reclaim-ladder.
    return 150
}

function Get-DelegatedStepSkipReason {
    param([Parameter(Mandatory)]$Plan, [Parameter(Mandatory)]$Snapshot, [long]$TargetBytes = (Get-DelegatedFreeTargetGB) * 1GB)
    if ($Plan.Step -ceq 'leftovers') {
        if ($Plan.Images.Count -or $Plan.Containers.Count -or $Plan.Husks.Count) { return '' }
        return 'No diag- image, no stopped build-step container and no eligible store husk.'
    }
    # Owner policy: idle cache always goes; only media branches, hours to rebuild, wait for the target.
    if ($Plan.Step -ceq 'intermediates' -and $Snapshot.FreeBytes -ge $TargetBytes) { return 'Capacity target already met.' }
    if ($Plan.RegularCache -and $Snapshot.UnusedPrivateRegularBytes -le 0) { return 'No unused private regular cache; no exhausted prune repeated.' }
    if ($Plan.Step -ceq 'intermediates' -and -not $Plan.Images.Count) { return 'No media-branch image whose merged image exists.' }
    return ''
}

function Assert-DelegatedPreservation {
    param([Parameter(Mandatory)]$Plan, [Parameter(Mandatory)]$Snapshot)
    $before = @($Plan.PreservedImages | ForEach-Object { "$($_.Tag) $($_.Manifest) $($_.Config)" } | Sort-Object)
    $after = @($Snapshot.Images | ForEach-Object { "$($_.Tag) $($_.Manifest) $($_.Config)" } | Sort-Object)
    if (($before -join "`n") -cne ($after -join "`n")) { throw 'Retained image identities differ.' }
    $beforeContainers = @($Plan.PreservedContainers | ForEach-Object { "$($_.Id) $($_.Image) $($_.Status)" } | Sort-Object)
    $afterContainers = @($Snapshot.Containers | ForEach-Object { "$($_.Id) $($_.Image) $($_.Status)" } | Sort-Object)
    if (($beforeContainers -join "`n") -cne ($afterContainers -join "`n")) { throw 'Retained container identities differ.' }
    if ((@($Plan.CacheMounts | Sort-Object) -join "`n") -cne (@($Snapshot.CacheMounts | Sort-Object) -join "`n")) { throw 'Compiler cache identities differ.' }
}

function Assert-DelegatedHuskOutcome {
    param([Parameter(Mandatory)]$Plan)
    foreach ($husk in $Plan.Husks) { if (Test-Path -LiteralPath $husk.Path) { throw "Selected store husk remains: $($husk.Path)" } }
    foreach ($husk in $Plan.PreservedHusks) { if (-not (Test-Path -LiteralPath $husk.Path)) { throw "Retained store husk disappeared: $($husk.Path)" } }
}

Export-ModuleMember -Function Get-DelegatedFreeTargetGB, Get-DelegatedRetirementPlan, Get-DelegatedReclaimSteps, Get-DelegatedStepPlan, Get-DelegatedStepSkipReason, Assert-DelegatedPreservation, Assert-DelegatedHuskOutcome
