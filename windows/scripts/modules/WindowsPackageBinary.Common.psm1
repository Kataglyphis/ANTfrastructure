#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Verifies exact finished-package bytes against an already-proven source file.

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

# GenAI is a package of its own, so a Python environment keeps its DLLs in another folder than ONNX Runtime's.
function Test-PackageGenAiName {
    param([string]$Name)
    return $Name -like 'onnxruntime-genai*'
}

function Get-PackageOrtFamilyPath {
    param([Collections.IDictionary]$Directory, [string]$Leaf)
    return Join-PackagePath -Directory ((Test-PackageGenAiName $Leaf) ? $Directory.GenAi : $Directory.Ort) -Leaf $Leaf
}

function Resolve-SafePackagePath {
    param([string]$Path, [AllowEmptyString()][string[]]$Directory)
    foreach ($folder in $Directory) {
        if ($folder -match '(^/|//|(^|/)\.{1,2}(/|$)|[:*?\[\]<>"|\x00-\x1f\\]|[ .](/|$))' -or $folder.EndsWith('/')) {
            throw "unsafe package directory: $folder"
        }
    }
    return (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
}

function Test-PackageOrtFamilyName {
    param([string]$Name)
    return $Name.TrimEnd(' ', '.') -imatch '^(onnxruntime.*\.dll|directml\.dll)$'
}

function New-PackageOrtFamilySet {
    param([string[]]$Name)
    $allowed = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $wrong = @($Name | Where-Object { $_ -notmatch '^(onnxruntime[^\\/:*?\[\]<>"|\x00-\x1f]*\.dll|directml\.dll)$' -or -not $allowed.Add($_) })
    if ($wrong.Count) { throw "invalid or duplicate ORT family name: $($wrong -join ', ')" }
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
    param([string]$Path, [Collections.IDictionary]$Directory, $Allowed, $Seen)
    foreach ($file in @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction Stop)) {
        if (-not (Test-PackageOrtFamilyName $file.Name)) { continue }
        $relative = [IO.Path]::GetRelativePath($Path, $file.FullName).Replace('\', '/')
        $expected = Get-PackageOrtFamilyPath -Directory $Directory -Leaf $file.Name
        if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint -or $relative -cne $expected) {
            throw "unexpected or nested ORT family file: $relative"
        }
        Add-PackageOrtFamilyName -Name $file.Name -Allowed $Allowed -Seen $Seen -Context 'ORT family bundle'
    }
}

function Assert-MsiOrtFamily {
    param([string]$Path, [Collections.IDictionary]$Directory, $Allowed, $Seen, [string]$RootDirectoryId, [string]$RootDirectoryName)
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
    $relative = @($Allowed | ForEach-Object { Get-PackageOrtFamilyPath -Directory $Directory -Leaf $_ })
    $null = Get-MsiInstalledFileId -Path $Path -RelativePath $relative -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName
}

function Assert-ArchiveOrtFamily {
    param([string]$Path, [Collections.IDictionary]$Directory, $Allowed, $Seen)
    foreach ($record in @(Get-PackageMemberRecords -Path $Path)) {
        $leaf = @($record.Name -split '[/\\]')[-1]
        if (-not $leaf -or -not (Test-PackageOrtFamilyName $leaf)) { continue }
        $expected = Get-PackageOrtFamilyPath -Directory $Directory -Leaf $leaf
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
    .PARAMETER GenAiDirectory
        The folder of the onnxruntime-genai DLLs, if it is not Directory.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$Directory = '',
        [Parameter(Mandatory)][string[]]$Name, [string]$RootDirectoryId = '', [string]$RootDirectoryName = '',
        [AllowEmptyString()][string]$GenAiDirectory = $Directory)
    $resolved = Resolve-SafePackagePath -Path $Path -Directory $Directory, $GenAiDirectory
    $folders = @{ Ort = $Directory; GenAi = $GenAiDirectory }
    $allowed = New-PackageOrtFamilySet -Name $Name
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if (Test-Path -LiteralPath $resolved -PathType Container) {
        Assert-DirectoryOrtFamily -Path $resolved -Directory $folders -Allowed $allowed -Seen $seen
    } elseif ([IO.Path]::GetExtension($resolved) -ieq '.msi') {
        Assert-MsiOrtFamily -Path $resolved -Directory $folders -Allowed $allowed -Seen $seen -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName
    } elseif ([IO.Path]::GetExtension($resolved) -in @('.zip', '.msix', '.exe')) {
        Assert-ArchiveOrtFamily -Path $resolved -Directory $folders -Allowed $allowed -Seen $seen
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
    $genAi, $ort = $family.Where({ Test-PackageGenAiName ($_ -split '/')[-1] }, 'Split')
    $folder = @($ort -replace '/?[^/]*$', '' | Sort-Object -Unique)
    if ($folder.Count -ne 1) { throw "the files for $Path must name its ONNX Runtime DLLs, all in one folder" }
    $genAiFolder = @($genAi -replace '/?[^/]*$', '' | Sort-Object -Unique)
    if ($genAiFolder.Count -gt 1) { throw "the files for $Path must name the GenAI DLLs in one folder" }
    $directory = @{ Directory = "$Prefix$($folder[0])".TrimEnd('/'); GenAiDirectory = "$Prefix$(@($genAiFolder + $folder)[0])".TrimEnd('/') }
    $root = @{ RootDirectoryId = $MsiRoot; RootDirectoryName = $MsiRootName }
    Assert-PackageOrtFamily -Path $Path -Name @($family -replace '^.*/', '') @directory @root
    $member = @(if ([IO.Path]::GetExtension($Path) -ieq '.msi') { Get-MsiInstalledFileId -Path $Path -RelativePath $installed @root }
        else { $installed | ForEach-Object { "$Prefix$_" } })
    Assert-PackageBinary -Path $Path -Member $member -SourcePath @($File.Values)
}

Export-ModuleMember -Function Assert-PackageBinary, Assert-PackageOrtFamily, Assert-PackagePayload
