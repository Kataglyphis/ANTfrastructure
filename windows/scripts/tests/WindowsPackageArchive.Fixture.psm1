#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Small stand-ins for finished packages, which the real verifiers read.

Set-StrictMode -Version Latest

function New-TestPackageArchive {
    <#
    .SYNOPSIS
        Packs the files below Root into the ZIP or MSIX Path and returns it.
    .PARAMETER Prefix
        Goes before every member name.
    .PARAMETER Drop
        The file below Root to leave out, '/'-separated.
    #>
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Path, [string]$Prefix = '', [string]$Drop = '')
    Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
    try {
        foreach ($file in Get-ChildItem -LiteralPath $Root -Recurse -File) {
            $member = [IO.Path]::GetRelativePath($Root, $file.FullName).Replace('\', '/')
            if ($member -eq $Drop) { continue }
            # MakeAppx percent-encodes part names.
            if ($Path -like '*.msix') { $member = $member.Replace('@', '%40') }
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, "$Prefix$member")
        }
    } finally { $zip.Dispose() }
    return $Path
}

Export-ModuleMember -Function New-TestPackageArchive
