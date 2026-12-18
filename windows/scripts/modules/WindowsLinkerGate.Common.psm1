#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The image-wide Rich-header gate: see docs/windows-clang-cl.md § The image-wide Rich-header gate

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'WindowsTargetArch.Common.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'WindowsSitePackages.Common.psm1') -DisableNameChecking

<#
.SYNOPSIS
    Every file the RECORD of a distribution named in -DistName lists, under each -SitePackages, as a full path.
#>
function Get-OwnWheelFile {
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$SitePackages, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$DistName)
    $own = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if (-not $DistName.Count) { return , $own }
    foreach ($sp in $SitePackages) {
        foreach ($row in @(Get-DistRecordRow -SitePackages $sp -Distribution $DistName -RequireRecord)) {
            [void]$own.Add([System.IO.Path]::GetFullPath((Join-Path $sp $row.Path)))
        }
    }
    return , $own
}

# The site-packages directory each -File lies in, once each; NTFS spells a directory in any case.
function Get-SitePackagesRoot {
    param([AllowEmptyCollection()][string[]]$File = @())
    $marker = "$([System.IO.Path]::DirectorySeparatorChar)site-packages$([System.IO.Path]::DirectorySeparatorChar)"
    $roots = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($path in $File) {
        $at = $path.IndexOf($marker, [StringComparison]::OrdinalIgnoreCase)
        if ($at -ge 0) { [void]$roots.Add($path.Substring(0, $at + $marker.Length - 1)) }
    }
    return , [string[]]@($roots)
}

# Distribution names of the wheels in -WheelDir, the ones the chain built.
function Get-WheelDistName {
    param([string[]]$WheelDir = @())
    $names = foreach ($dir in @($WheelDir | Where-Object { Test-Path -LiteralPath $_ -PathType Container })) {
        Get-ChildItem -LiteralPath $dir -Filter '*.whl' -File -Recurse | ForEach-Object { ($_.Name -split '-', 2)[0] }
    }
    return @($names | Sort-Object -Unique)
}

# Whether a -Prebuilt entry excuses -File.
function Test-PrebuiltEntry {
    param([Parameter(Mandatory)][string]$File, [AllowEmptyCollection()][object[]]$Entries, [bool]$IsOwn)
    return [bool]@($Entries | Where-Object { $File -like $_['Path'] -and (-not $IsOwn -or $_['InOwnWheel']) }).Count
}

<#
.SYNOPSIS
    One line per PE under -Root that MSVC's link.exe linked and no -Prebuilt entry names; empty when every one is accounted for.
.DESCRIPTION
    A -Prebuilt entry is @{ Path = '<-like pattern>'; Origin = '...' }; one with Arch counts only for that -Arch, and only one
    with InOwnWheel = $true may name a file of a wheel in -WheelDir, the wheels the chain built. An unreadable PE is a finding too.
#>
function Get-RichHeaderFinding {
    param([Parameter(Mandatory)][string[]]$Root, [string[]]$Skip = @(), [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Prebuilt,
        [string[]]$WheelDir = @(), [Parameter(Mandatory)][string]$Arch)
    $entries = @($Prebuilt | Where-Object { -not $_['Arch'] -or $_['Arch'] -eq $Arch })
    $rich = [System.Collections.Generic.List[string]]::new()
    $findings = [System.Collections.Generic.List[string]]::new()
    foreach ($file in @(Get-PeFileUnder -Root $Root -Skip $Skip)) {
        try { if (Test-PeRichHeader -Path $file) { $rich.Add($file) } } catch { $findings.Add("${file}: unreadable as a PE ($($_.Exception.Message))") }
    }
    $own = Get-OwnWheelFile -SitePackages (Get-SitePackagesRoot -File $rich.ToArray()) -DistName @(Get-WheelDistName -WheelDir $WheelDir)
    foreach ($file in $rich) {
        $isOwn = $own.Contains($file)
        if (Test-PrebuiltEntry -File $file -Entries $entries -IsOwn $isOwn) { continue }
        $findings.Add($(if ($isOwn) { "${file}: part of a wheel the chain built, and MSVC's link.exe linked it" } else { "${file}: MSVC's link.exe linked it, and no prebuilt entry names its origin" }))
    }
    # Unrolled, so the smoke gate's @() of a clean image counts 0; a wrapped empty array would count as one finding.
    return $findings.ToArray()
}

Export-ModuleMember -Function Get-OwnWheelFile, Get-RichHeaderFinding
