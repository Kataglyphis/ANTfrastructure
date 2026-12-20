#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'WindowsHostMaintenance.Common.psm1') -ErrorAction Stop

function ConvertTo-DelegatedImageTag {
    param([Parameter(Mandatory)][string]$Tag)
    return $Tag -creplace '^docker.io/', ''
}

function Test-DelegatedImageReferenced {
    param($Image, [AllowEmptyCollection()][object[]]$ProtectedContainers)
    $references = @($ProtectedContainers | ForEach-Object Image)
    return $Image.Config -cin $references -or $Image.Manifest -cin $references
}

function Get-DelegatedOneShotSelection {
    param([Parameter(Mandatory)]$Snapshot, [AllowEmptyCollection()][object[]]$ProtectedContainers = @())
    $identities = @()
    if ($Snapshot.PSObject.Properties['OneShotImages']) { $identities = @($Snapshot.OneShotImages) }
    foreach ($identity in $identities) {
        $normalizedTag = ConvertTo-DelegatedImageTag $identity.Tag
        $tagged = @($Snapshot.Images | Where-Object { (ConvertTo-DelegatedImageTag $_.Tag) -ceq $normalizedTag })
        if (-not $tagged.Count) { continue }
        if ($tagged.Count -ne 1 -or $tagged[0].Manifest -cne $identity.Manifest -or $tagged[0].Config -cne $identity.Config) {
            throw "Pinned one-shot identity changed: $($identity.Tag)"
        }
        if (Test-DelegatedImageReferenced $tagged[0] $ProtectedContainers) {
            throw "Pinned one-shot image is still referenced: $($identity.Tag)"
        }
        $tagged[0]
    }
}

function Test-DelegatedProtectedImageTag {
    # Final, parent and handoff tags stay out of the recurring selector.
    param([Parameter(Mandatory)][string]$Tag)
    $normalized = ConvertTo-DelegatedImageTag $Tag
    if ($normalized -cnotmatch '^local/kataglyphis:') { return $true }
    $protected = '^local/kataglyphis:bk-(?:winamd64|winarm64|windows-(?:base|sdk|tensorrt-sdk|toolchain|torch|media|media-(?:llama|migraphx)))(?:-(?:nvidia|rocm))?(?:-arm64)?$'
    return $normalized -cmatch $protected
}

function Get-DelegatedRecurringImageSelection {
    param([Parameter(Mandatory)]$Snapshot, [AllowEmptyCollection()][object[]]$ProtectedContainers = @())
    foreach ($image in $Snapshot.Images) {
        if (Test-DelegatedProtectedImageTag $image.Tag) { continue }
        $pattern = '^(?:docker.io/)?local/kataglyphis:bk-windows-(?:media-core(?:-(?:onnx|ffmpeg|opencv|hailo))?|media-litert|media-tvm)(?<lane>-(?:nvidia|rocm))?(?<arch>-arm64)?$'
        if ($image.Tag -cnotmatch $pattern) { continue }
        $merge = 'local/kataglyphis:bk-windows-media' + $Matches['lane'] + $Matches['arch']
        if (-not @($Snapshot.Images | Where-Object { (ConvertTo-DelegatedImageTag $_.Tag) -ceq $merge }).Count) { continue }
        if (Test-DelegatedImageReferenced $image $ProtectedContainers) { continue }
        $image
    }
}

function Get-DelegatedDiagImageSelection {
    param([Parameter(Mandatory)]$Snapshot, [AllowEmptyCollection()][object[]]$ProtectedContainers = @())
    # diag- tags name throwaway canaries and probes: nothing builds on them.
    return @($Snapshot.Images | Where-Object {
        $_.Tag -cmatch '^(?:docker.io/)?local/kataglyphis:diag-[a-z0-9][a-z0-9._-]*$' -and -not (Test-DelegatedImageReferenced $_ $ProtectedContainers)
    })
}

function Get-DelegatedRetirementPlan {
    # A step selects only its own share; whatever the plan does not select is what the preservation check compares.
    param([Parameter(Mandatory)]$Snapshot, [ValidateSet('', 'one-shot', 'leftovers', 'cache', 'intermediates')][string]$Step = '')
    $containers = @($Snapshot.Containers | Where-Object {
        ($_.Disposable -or $_.Kind -ceq 'buildkit-step') -and -not $_.Running -and $_.Status -cin @('created', 'exited', 'stopped', 'dead')
    })
    $protectedContainers = @($Snapshot.Containers | Where-Object { $_.Id -cnotin @($containers | ForEach-Object Id) })
    $branchImages = @(Get-DelegatedRecurringImageSelection $Snapshot -ProtectedContainers $protectedContainers)
    $diagImages = @(Get-DelegatedDiagImageSelection $Snapshot -ProtectedContainers $protectedContainers)
    $images = switch ($Step) {
        '' { @($branchImages) + @($diagImages) }
        'one-shot' { @(Get-DelegatedOneShotSelection $Snapshot -ProtectedContainers $protectedContainers) }
        'leftovers' { $diagImages }
        'intermediates' { $branchImages }
        default { @() }
    }
    $images = @($images)
    $husks = @($Snapshot.Husks | Where-Object { $_.Store -and $_.Eligible })
    # The canonical worker removes only disposable referrers before images; kept references still refuse above.
    if ($Step -ceq 'one-shot') {
        $imageIds = @($images | ForEach-Object { $_.Config; $_.Manifest })
        $containers = @($containers | Where-Object { $_.Image -cin $imageIds })
    } elseif ($Step -and $Step -cne 'leftovers') { $containers = @() }
    if ($Step -and $Step -cne 'leftovers') { $husks = @() }
    [pscustomobject]@{
        Step = $Step; Images = $images; Containers = $containers; Husks = $husks; RegularCache = $Step -ceq 'cache'
        PreservedImages = @(Get-HostUnselectedRecords $Snapshot.Images $images 'Tag')
        PreservedContainers = @(Get-HostUnselectedRecords $Snapshot.Containers $containers 'Id')
        PreservedHusks = @(Get-HostUnselectedRecords $Snapshot.Husks $husks 'Path')
        CacheMounts = @($Snapshot.CacheMounts)
    }
}

# Exact one-shot identities go first so the following cache step sees their newly private records.
function Get-DelegatedReclaimSteps {
    return @('one-shot', 'leftovers', 'cache', 'intermediates')
}

function Get-DelegatedStepPlan {
    param([Parameter(Mandatory)][ValidateSet('one-shot', 'leftovers', 'cache', 'intermediates')][string]$Step, [Parameter(Mandatory)]$Snapshot)
    if ($Step -ceq 'leftovers' -and -not $Snapshot.HusksListed) { throw 'The leftovers step needs a snapshot that lists the store husks.' }
    return Get-DelegatedRetirementPlan $Snapshot -Step $Step
}

function Get-DelegatedFreeTargetGB {
    # A cold Dockerfile.base solve drains about 115 GB before its export; see docs/windows-stevedore-and-docker.md#the-reclaim-ladder.
    return 150
}

function Get-DelegatedStepSkipReason {
    param([Parameter(Mandatory)]$Plan, [Parameter(Mandatory)]$Snapshot, [long]$TargetBytes = (Get-DelegatedFreeTargetGB) * 1GB)
    if ($Plan.Step -ceq 'one-shot') {
        if ($Plan.Images.Count) { return '' }
        return 'No pinned one-shot identity remains.'
    }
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
    Assert-HostIdentityEqual $Plan.PreservedImages $Snapshot.Images @('Tag', 'Manifest', 'Config') 'Retained image identities differ.'
    Assert-HostIdentityEqual $Plan.PreservedContainers $Snapshot.Containers @('Id', 'Image', 'Status') 'Retained container identities differ.'
    if ((@($Plan.CacheMounts | Sort-Object) -join "`n") -cne (@($Snapshot.CacheMounts | Sort-Object) -join "`n")) { throw 'Compiler cache identities differ.' }
}

function Assert-DelegatedHuskOutcome {
    param([Parameter(Mandatory)]$Plan)
    foreach ($husk in $Plan.Husks) { if (Test-Path -LiteralPath $husk.Path) { throw "Selected store husk remains: $($husk.Path)" } }
    foreach ($husk in $Plan.PreservedHusks) { if (-not (Test-Path -LiteralPath $husk.Path)) { throw "Retained store husk disappeared: $($husk.Path)" } }
}

Export-ModuleMember -Function Get-DelegatedFreeTargetGB, Get-DelegatedRetirementPlan, Get-DelegatedReclaimSteps, Get-DelegatedStepPlan, Get-DelegatedStepSkipReason, Assert-DelegatedPreservation, Assert-DelegatedHuskOutcome
