#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT


param(
    [string]$VcpkgDir = 'C:\vcpkg',
    [string]$VcpkgRef = '',
    # Scoop's LLVM: the base image puts it on PATH only after this layer.
    [string]$LlvmBin = (Join-Path $env:USERPROFILE 'scoop\apps\llvm\current\bin'),
    [string[]]$Triplets = @('x64-windows', 'arm64-windows')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$ProgressPreference = 'SilentlyContinue'

# Shared assets sit beside this script in a flat container mount, one level up in the repo.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$installerModulePath = Join-Path $scriptAssetRoot 'modules\WindowsInstaller.Common.psm1'
if (-not (Test-Path $installerModulePath)) { throw "Required module not found: $installerModulePath" }
Import-Module $installerModulePath -Force

# The fallback mirrors versions.env and must stay >= 2026.06: older vcpkg-tool cannot see VS 18's v145 toolset.
if ([string]::IsNullOrWhiteSpace($VcpkgRef)) {
    $VcpkgRef = if ($env:VCPKG_REF) { $env:VCPKG_REF } else { '2026.10.16' }
}

function New-VcpkgClangTriplet {
    <# .SYNOPSIS Writes -Triplet as a clang-cl, lld-link and llvm-lib triplet; the stock name keeps installed\<triplet> where consumers look. #>
    param([Parameter(Mandatory)][ValidateSet('x64-windows', 'arm64-windows')][string]$Triplet, [Parameter(Mandatory)][string]$OutDir, [Parameter(Mandatory)][string]$LlvmBin)
    $targets = @{ 'x64-windows' = 'x64', 'x86_64-pc-windows-msvc'; 'arm64-windows' = 'arm64', 'aarch64-pc-windows-msvc' }
    $arch, $triple = $targets[$Triplet]
    $tool = @{}
    foreach ($name in 'clang-cl', 'lld-link', 'llvm-lib', 'llvm-rc') {
        $path = Join-Path $LlvmBin "$name.exe"
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "no $name.exe in $LlvmBin" }
        $tool[$name] = $path -replace '\\', '/'
    }
    # Absolute tools: vcpkg rebuilds PATH from vcvars, where CMake would find MSVC's cl.
    $options = "-DCMAKE_C_COMPILER=$($tool['clang-cl'])", "-DCMAKE_CXX_COMPILER=$($tool['clang-cl'])",
        "-DCMAKE_C_COMPILER_TARGET=$triple", "-DCMAKE_CXX_COMPILER_TARGET=$triple",
        "-DCMAKE_LINKER=$($tool['lld-link'])", "-DCMAKE_AR=$($tool['llvm-lib'])", "-DCMAKE_RC_COMPILER=$($tool['llvm-rc'])",
        # vcpkg's rc.exe code page flag; CMake hands RC flags to clang-cl's preprocessor too, which rejects it.
        '-DCMAKE_RC_FLAGS=/DWIN32'
    $quoted = ($options | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $null = New-Item -ItemType Directory -Force -Path $OutDir
    $lines = "set(VCPKG_TARGET_ARCHITECTURE $arch)", 'set(VCPKG_CRT_LINKAGE dynamic)', 'set(VCPKG_LIBRARY_LINKAGE dynamic)',
        "set(VCPKG_CMAKE_CONFIGURE_OPTIONS $quoted)"
    [IO.File]::WriteAllLines((Join-Path $OutDir "$Triplet.cmake"), [string[]]$lines)
}

function Assert-VcpkgClangCompiler {
    <# .SYNOPSIS Fails an install whose compiler detection did not find clang-cl. #>
    param([Parameter(Mandatory)][string]$Package, [string[]]$Output = @())
    $found = @(foreach ($line in $Output) { if ($line -match 'Compiler found: (.+)$') { $Matches[1].Trim() } })
    if (-not $found -or @($found | Where-Object { $_ -notmatch '[\\/]clang-cl\.exe$' })) {
        throw "vcpkg built $Package with $(if ($found) { $found -join ', ' } else { 'a compiler it did not name' }), not clang-cl"
    }
}

Write-Host "Setting up vcpkg ($VcpkgRef) at $VcpkgDir..."

if (-not (Test-Path (Join-Path $VcpkgDir 'vcpkg.exe'))) {
    Write-Host 'Downloading vcpkg (DNS workaround: HTTP download with retries instead of git clone)...'
    $vcpkgZip = Join-Path $env:TEMP 'vcpkg.zip'
    # No SHA: GitHub tag archives are not bit-stable; the PK magic check still rejects an HTML error page.
    Invoke-DownloadWithRetry -Url "https://github.com/microsoft/vcpkg/archive/refs/tags/$VcpkgRef.zip" -DestinationPath $vcpkgZip -Description "vcpkg (pinned tag $VcpkgRef)" -ExpectSignature PK
    $extracted = Expand-ArchiveSubdirectory -ArchivePath $vcpkgZip -DestinationPath $env:TEMP -Filter 'vcpkg-*'
    if (-not $extracted) { throw 'Failed to locate extracted vcpkg directory' }
    # A half-finished earlier run leaves $VcpkgDir behind, and Move-Item would nest into it instead of replacing it.
    if (Test-Path $VcpkgDir) { Remove-Item -Recurse -Force $VcpkgDir -ErrorAction SilentlyContinue }
    Move-Item -Path $extracted -Destination $VcpkgDir -Force
    Remove-Item $vcpkgZip -Force -ErrorAction SilentlyContinue

    Push-Location $VcpkgDir
    try {
        Write-Host 'Bootstrapping vcpkg...'
        # Captured, not discarded: on failure it is the only diagnostic.
        $bootstrapOut = .\bootstrap-vcpkg.bat 2>&1
        if ($LASTEXITCODE -ne 0) {
            $bootstrapOut | ForEach-Object { Write-Host $_ }
            throw "vcpkg bootstrap failed (exit $LASTEXITCODE)"
        }
    } finally {
        Pop-Location
    }
    Write-Host 'vcpkg installed successfully'
}

Write-Host 'Installing dependencies via vcpkg...'
# zlib feeds LiteRT-LM's protobuf; both triplets because one base image serves both target lanes.
$tripletDir = Join-Path $VcpkgDir 'clang-cl-triplets'
foreach ($triplet in $Triplets) {
    New-VcpkgClangTriplet -Triplet $triplet -OutDir $tripletDir -LlvmBin $LlvmBin
    $pkg = "zlib:$triplet"
    Write-Host "  Installing $pkg..."
    # Classic mode keeps an installed port whatever its triplet now says; a fresh install also names its compiler.
    $null = & "$VcpkgDir\vcpkg.exe" remove $pkg 2>&1
    $installOut = @(& "$VcpkgDir\vcpkg.exe" install $pkg --triplet $triplet "--overlay-triplets=$tripletDir" 2>&1 | ForEach-Object { "$_" })
    # A missing zlib otherwise surfaces much later as an opaque link error in a media build.
    if ($LASTEXITCODE -ne 0) {
        $installOut | ForEach-Object { Write-Host $_ }
        throw "vcpkg install $pkg failed (exit $LASTEXITCODE)"
    }
    Assert-VcpkgClangCompiler -Package $pkg -Output $installOut
    Write-Host "  $pkg installed successfully"
}

# Only installed\ is consumed downstream; the rest is multi-GB layer bloat.
Write-Host 'Pruning vcpkg intermediates (buildtrees, packages, downloads)...'
foreach ($sub in @('buildtrees', 'packages', 'downloads')) {
    $path = Join-Path $VcpkgDir $sub
    if (Test-Path $path) { Remove-Item -Recurse -Force $path -ErrorAction SilentlyContinue }
}
Write-Host 'vcpkg setup complete.'

