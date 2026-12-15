#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Writes the created stamp of local bk-* images to logs\bk-image-labels.txt, through the delegated inspect task, without admin.
.DESCRIPTION
    Read-only. A -PushOnly child needs the graded run's BUILD_DATE, which only the org.opencontainers.image.created label keeps.
    -CaseDir reads an existing InspectBuildStorage case instead of starting a new one.
#>
[CmdletBinding()]
param(
    [string]$Tag = 'bk-winamd64,bk-winamd64-nvidia',
    [string]$CaseDir = '',
    [string]$OutFile = (Join-Path $PSScriptRoot '..\..\..\logs\bk-image-labels.txt')
)

function Get-BkImageCreatedStamp {
    # One record per tag from the case's raw image inspect logs; a tag absent from them is reported, never guessed.
    param([Parameter(Mandatory)][string]$CaseDir, [Parameter(Mandatory)][string[]]$Tag)
    $images = @(Get-ChildItem -LiteralPath $CaseDir -File -Filter 'before-image-details-*.stdout.log' |
            ForEach-Object { @(Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json -DateKind String) })
    if (-not $images.Count) { throw "$CaseDir holds no image inspect log" }
    foreach ($t in $Tag) {
        $hit = @($images | Where-Object { @($_.RepoTags) -contains "local/kataglyphis:$t" })
        $created = if ($hit.Count -eq 1) { $hit[0].Config.Labels.'org.opencontainers.image.created' } else { $null }
        if ($created) { [pscustomobject]@{ tag = $t; created = $created } }
        else { [pscustomobject]@{ tag = $t; error = "$($hit.Count) image(s) carry this tag with a created label in $CaseDir" } }
    }
}

if ($MyInvocation.InvocationName -eq '.') { return }

$code = 1
$null = New-Item -ItemType Directory -Force -Path (Split-Path $OutFile -Parent)
try {
    if (-not $CaseDir) {
        $run = & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Invoke-StevedoreMaintenance.ps1') -WaitSeconds 900 | Out-String | ConvertFrom-Json
        if ($run.state -ne 'preview' -or -not $run.case) { throw "the delegated inspect did not finish: state '$($run.state)'" }
        $CaseDir = $run.case
    }
    $records = @(Get-BkImageCreatedStamp -CaseDir $CaseDir -Tag $Tag.Split(',', [StringSplitOptions]'RemoveEmptyEntries, TrimEntries'))
    Set-Content -LiteralPath $OutFile -Value @($records | ForEach-Object { $_ | ConvertTo-Json -Compress }) -Encoding utf8
    $code = if (@($records | Where-Object { $_.PSObject.Properties['error'] }).Count) { 1 } else { 0 }
} catch {
    Add-Content -LiteralPath $OutFile -Value "error: $_" -Encoding utf8
} finally {
    Add-Content -LiteralPath $OutFile -Value "=== DONE exit $code ===" -Encoding utf8
}
Get-Content -LiteralPath $OutFile
exit $code
