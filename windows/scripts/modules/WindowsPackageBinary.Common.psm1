#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Verifies exact finished-package bytes against an already-proven source file.

# PACKAGE_ORT_PROVIDER_SET_API=1
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'WindowsMsiLicense.Common.psm1') -DisableNameChecking -ErrorAction Stop

function Assert-PackageBinary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string[]]$Member,
        [Parameter(Mandatory)][string[]]$SourcePath,
        [string]$PythonPath = 'python',
        [string]$VerifierPath = (Join-Path $PSScriptRoot '../../../linux/scripts/verify_package_binary.py')
    )
    if (-not (Test-Path -LiteralPath $VerifierPath -PathType Leaf)) { throw "package binary verifier is missing: $VerifierPath" }
    if ($Member.Count -ne $SourcePath.Count) { throw 'package binary members and sources must have equal, nonzero counts' }
    $entries = @(if ($Path -like '*.msi') { Get-MsiCabinetPattern -Path $Path -FileId $Member } else { $Member })
    $rules = @(for ($i = 0; $i -lt $entries.Count; $i++) { '--require'; "$($entries[$i])=$($SourcePath[$i])" })
    & $PythonPath -I $VerifierPath $Path @rules
    if ($LASTEXITCODE -ne 0) { throw "package binary verification failed for '$($Member -join ', ')' (exit $LASTEXITCODE)" }
}

function Get-ArchiveOrtProviderName {
    param([string]$Raw, [bool]$IsLink, [AllowEmptyString()][string]$Directory)
    $parts = @($Raw.Replace('\', '/') -split '/' | Where-Object { $_ -and $_ -ne '.' })
    if ($parts.Count -eq 0 -or $parts[-1] -in @('.', '..') -or $parts[-1] -inotmatch '^onnxruntime_providers_') { return }
    if ($parts -contains '..') { throw "unsafe provider archive path: $Raw" }
    $parent = if ($parts.Count -gt 1) { $parts[0..($parts.Count - 2)] -join '/' } else { '' }
    $expected = (Join-PackagePath -Directory $Directory -Leaf $parts[-1])
    if ($Raw -ceq $expected -and -not $IsLink) { return $parts[-1] }
    if ([StringComparer]::OrdinalIgnoreCase.Equals($parent, $Directory)) {
        throw "aliased or non-file provider archive member: $Raw"
    }
}

function Test-ZipEntryLink {
    param([IO.Compression.ZipArchiveEntry]$Entry)
    return (($Entry.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000
}

# An NSIS setup stores no links, so each installed path is a regular file.
function Get-PackageMemberRecords {
    param([string]$Path)
    if ([IO.Path]::GetExtension($Path) -ieq '.exe') {
        foreach ($name in @(Get-NsisSetupFileNames -Path $Path)) { [pscustomobject]@{ Name = $name; IsLink = $false } }
        return
    }
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try { foreach ($entry in $archive.Entries) { [pscustomobject]@{ Name = $entry.FullName; IsLink = (Test-ZipEntryLink $entry) } } }
    finally { $archive.Dispose() }
}

function Join-PackagePath {
    param([string]$Directory, [string]$Leaf)
    return (@($Directory, $Leaf) | Where-Object { $_ }) -join '/'
}

function Get-ArchiveOrtProviderNames {
    param([string]$Path, [AllowEmptyString()][string]$Directory)
    foreach ($record in @(Get-PackageMemberRecords -Path $Path)) { Get-ArchiveOrtProviderName -Raw $record.Name -IsLink $record.IsLink -Directory $Directory }
}

function New-OrtNameSet {
    param([string[]]$Names, [string]$Select, [string]$Valid, [string]$Invalid, [string]$Duplicate)
    $set = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $Names | Where-Object { $null -ne $_ -and $_ -imatch $Select } | ForEach-Object {
        if ($_ -cnotmatch $Valid) { throw ($Invalid -f $_) }
        if (-not $set.Add($_)) { throw ($Duplicate -f $_) }
    }
    return ,$set
}

function Get-ValidatedOrtProviderNames {
    param([string[]]$Names)
    $seen = New-OrtNameSet -Names $Names -Select '^onnxruntime_providers_' -Valid '^onnxruntime_providers_[a-z0-9_]+\.dll$' `
        -Invalid 'invalid ORT provider name: {0}' -Duplicate 'duplicate ORT provider name: {0}'
    return @($seen | Sort-Object)
}

function Resolve-SafePackagePath {
    param([string]$Path, [AllowEmptyString()][string]$Directory)
    if ($Directory -match '(^/|//|(^|/)\.{1,2}(/|$)|[:*?\[\]<>"|\x00-\x1f\\]|[ .](/|$))' -or $Directory.EndsWith('/')) {
        throw "unsafe package directory: $Directory"
    }
    return (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
}

function Get-PackageOrtProviderNames {
    <#
    .SYNOPSIS
        Enumerates the exact ORT provider DLL basenames in one installed package directory.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$Directory = '',
        [string]$RootDirectoryId = '', [string]$RootDirectoryName = '')
    $resolved = Resolve-SafePackagePath -Path $Path -Directory $Directory
    $extension = [IO.Path]::GetExtension($resolved)
    $names = if ($extension -ieq '.msi') {
        if (-not $RootDirectoryId) { throw 'MSI provider enumeration requires a root directory identifier' }
        @(Get-MsiDirectoryFileNames -Path $resolved -Directory $Directory -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName)
    } elseif ($extension -in @('.zip', '.msix', '.exe')) {
        @(Get-ArchiveOrtProviderNames -Path $resolved -Directory $Directory)
    } else { throw 'provider enumeration requires ZIP, MSIX, MSI or an NSIS setup' }
    return @(Get-ValidatedOrtProviderNames -Names $names)
}

function Assert-PackageOrtProviderSet {
    <#
    .SYNOPSIS
        Requires one package directory's ORT provider DLLs to equal the providers among the proven names, in any order.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$Directory = '',
        [Parameter(Mandatory)][string[]]$Expected, [Parameter(Mandatory)][string]$Label,
        [string]$RootDirectoryId = '', [string]$RootDirectoryName = '')
    $want = @(Get-ValidatedOrtProviderNames -Names $Expected)
    if ($want.Count -eq 0) { throw "$Label proven names carry no ORT provider" }
    $have = @(Get-PackageOrtProviderNames -Path $Path -Directory $Directory -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName)
    # Both sides leave the same validator sorted, so the joined text compares sets.
    if (($want -join "`n") -cne ($have -join "`n")) {
        $found = if ($have.Count) { $have -join ', ' } else { '(none)' }
        throw "$Label ORT providers differ from the proven set in ${Path}: expected $($want -join ', '); found $found"
    }
}

function Test-PackageOrtFamilyName {
    param([string]$Name)
    return $Name.TrimEnd(' ', '.') -imatch '^(onnxruntime.*\.dll|directml\.dll)$'
}

function New-PackageOrtFamilySet {
    param([string[]]$Name)
    $family = 'invalid or duplicate ORT family name: {0}'
    $allowed = New-OrtNameSet -Names $Name -Select '' -Valid '(?i)^(onnxruntime[^\\/:*?\[\]<>"|\x00-\x1f]*\.dll|directml\.dll)$' `
        -Invalid $family -Duplicate $family
    if ($allowed.Count -eq 0) { throw 'ORT family name list is empty' }
    return ,$allowed
}

function Add-PackageOrtFamilyName {
    param([string]$Name, $Allowed, $Seen, [string]$Context)
    $declared = $null
    if (-not $Allowed.TryGetValue($Name, [ref]$declared) -or $declared -cne $Name -or -not $Seen.Add($Name)) {
        throw "unexpected or duplicate $Context file: $Name"
    }
}

function Assert-DirectoryOrtFamily {
    param([string]$Path, [string]$Directory, $Allowed, $Seen)
    foreach ($file in @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction Stop)) {
        if (-not (Test-PackageOrtFamilyName $file.Name)) { continue }
        $relative = [IO.Path]::GetRelativePath($Path, $file.FullName).Replace('\', '/')
        $expected = (Join-PackagePath -Directory $Directory -Leaf $file.Name)
        if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint -or $relative -cne $expected) {
            throw "unexpected or nested ORT family file: $relative"
        }
        Add-PackageOrtFamilyName -Name $file.Name -Allowed $Allowed -Seen $Seen -Context 'ORT family bundle'
    }
}

function Assert-MsiOrtFamily {
    param([string]$Path, [string]$Directory, $Allowed, $Seen, [string]$RootDirectoryId, [string]$RootDirectoryName)
    if (-not $RootDirectoryId) { throw 'MSI family verification requires a root directory identifier' }
    foreach ($raw in @(Get-MsiInstalledFileNames -Path $Path)) {
        $parts = @($raw -split '\|', 2)
        $leaf = $parts[-1]
        if ($parts.Count -eq 2 -and (Test-PackageOrtFamilyName $parts[0]) -and $parts[0] -ine $leaf) {
            throw "aliased MSI ORT family file: $raw"
        }
        if (-not (Test-PackageOrtFamilyName $leaf)) { continue }
        Add-PackageOrtFamilyName -Name $leaf -Allowed $Allowed -Seen $Seen -Context 'MSI ORT family'
    }
    $relative = @($Allowed | ForEach-Object { Join-PackagePath -Directory $Directory -Leaf $_ })
    $null = Get-MsiInstalledFileId -Path $Path -RelativePath $relative -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName
}

function Assert-ArchiveOrtFamily {
    param([string]$Path, [string]$Directory, $Allowed, $Seen)
    foreach ($record in @(Get-PackageMemberRecords -Path $Path)) {
        $leaf = @($record.Name -split '[/\\]')[-1]
        if (-not $leaf -or -not (Test-PackageOrtFamilyName $leaf)) { continue }
        $expected = (Join-PackagePath -Directory $Directory -Leaf $leaf)
        if ($record.Name -cne $expected -or $record.IsLink) {
            throw "unexpected, nested or linked ORT family archive file: $($record.Name)"
        }
        Add-PackageOrtFamilyName -Name $leaf -Allowed $Allowed -Seen $Seen -Context 'ORT family archive'
    }
}

function Assert-PackageOrtFamily {
    <#
    .SYNOPSIS
        Requires exactly the declared ORT-family DLLs throughout a bundle or package.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$Directory = '',
        [Parameter(Mandatory)][string[]]$Name, [string]$RootDirectoryId = '', [string]$RootDirectoryName = '')
    $resolved = Resolve-SafePackagePath -Path $Path -Directory $Directory
    $allowed = New-PackageOrtFamilySet -Name $Name
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if (Test-Path -LiteralPath $resolved -PathType Container) {
        Assert-DirectoryOrtFamily -Path $resolved -Directory $Directory -Allowed $allowed -Seen $seen
    } elseif ([IO.Path]::GetExtension($resolved) -ieq '.msi') {
        Assert-MsiOrtFamily -Path $resolved -Directory $Directory -Allowed $allowed -Seen $seen -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName
    } elseif ([IO.Path]::GetExtension($resolved) -in @('.zip', '.msix', '.exe')) {
        Assert-ArchiveOrtFamily -Path $resolved -Directory $Directory -Allowed $allowed -Seen $seen
    } else { throw 'ORT family verification requires a bundle, ZIP, MSIX, MSI or an NSIS setup' }
    if ($seen.Count -ne $allowed.Count) { throw 'package is missing a required ORT family file' }
}

function Assert-PackagePayload {
    <#
    .SYNOPSIS
        Fails unless a finished ZIP, MSIX or MSI holds every given file unchanged and no other ONNX Runtime DLL.
    .PARAMETER File
        Path in the program's folder -> the proven source file.
    .PARAMETER Prefix
        What an archive puts before the program's folder, such as 'app-1.0/'.
    .PARAMETER MsiRoot
        The MSI's Directory row of the program's folder, which must have the name MsiRootName if that is given.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][Collections.IDictionary]$File, [string]$Prefix = '',
        [string]$MsiRoot = '', [string]$MsiRootName = '')
    $installed = [string[]]@($File.Keys)
    $family = @($installed | Where-Object { Test-PackageOrtFamilyName ($_ -split '/')[-1] })
    $folder = @($family -replace '/?[^/]*$', '' | Sort-Object -Unique)
    if ($folder.Count -ne 1) { throw "the files for $Path must name its ONNX Runtime DLLs, all in one folder" }
    $root = @{ RootDirectoryId = $MsiRoot; RootDirectoryName = $MsiRootName }
    Assert-PackageOrtFamily -Path $Path -Directory "$Prefix$($folder[0])".TrimEnd('/') -Name @($family -replace '^.*/', '') @root
    $member = @(if ([IO.Path]::GetExtension($Path) -ieq '.msi') { Get-MsiInstalledFileId -Path $Path -RelativePath $installed @root }
        else { $installed | ForEach-Object { "$Prefix$_" } })
    Assert-PackageBinary -Path $Path -Member $member -SourcePath @($File.Values)
}

Export-ModuleMember -Function Assert-PackageBinary, Get-PackageOrtProviderNames, Assert-PackageOrtProviderSet, Assert-PackageOrtFamily, Assert-PackagePayload
