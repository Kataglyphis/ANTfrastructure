#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Builds clang/LLVM at LLVM_WINDOWS_VERSION with the AArch64 size fixes llvm#219275 and llvm#219276.

.DESCRIPTION
    Unpatched, clang-cl aborts on OpenCV/protobuf aarch64 sources (docs/windows-refactor-backlog.md, #135).
    The pinned release, not main: Test-Toolchain.ps1's provenance gate checks the banner version.

.PARAMETER InstallPrefix
    Where the toolchain lands; it must precede the scoop shims on PATH, as scripts resolve compilers by bare name.

.PARAMETER SkipIfPresent
    Do nothing when a patched clang is already installed at the prefix.
#>
[CmdletBinding()]
param(
    [string]$LlvmVersion = '',
    [string]$InstallPrefix = 'C:\llvm-patched',
    [string]$SourceRoot = 'C:\temp\llvm-src',
    [switch]$SkipIfPresent
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Shared assets sit beside this script in the flat container mount, one level up in the repo.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$modulePath = Join-Path $scriptAssetRoot 'modules\WindowsSourceBuild.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsTargetArch.Common.psm1') -DisableNameChecking

$LlvmVersion = Get-SourceBuildVersion -EnvironmentVariables @('LLVM_WINDOWS_VERSION') -DefaultValue '23.1.7'
Write-Host "=== clang/LLVM $LlvmVersion source build (AArch64 instruction-size fixes) ==="

# WU spool writes land in the layer and kill its finalize; no-op outside a container (#158).
Disable-ContainerWindowsUpdate

# Fail-open: a GitHub blip must not kill the LLVM layer, and the GStreamer self-heal is the fallback.
function Install-TargetCompilerRt {
    param([Parameter(Mandatory)][string]$Prefix, [Parameter(Mandatory)][string]$Version)
    $existing = @(Find-InstalledCompilerRtLibrary -LlvmRoot $Prefix)
    if ($existing.Count -gt 0) { Write-Host "aarch64 compiler-rt already staged ($($existing[0].FullName))."; return }
    $hostLib = @(Find-InstalledCompilerRtLibrary -LlvmRoot $Prefix -LibraryName 'clang_rt.builtins-x86_64.lib')
    if ($hostLib.Count -eq 0) { Write-Warning 'clang_rt.builtins-x86_64.lib not found - cannot place the aarch64 lib; merge-stage self-heal will cover the cross lane.'; return }
    # The baked env, else the bind-mounted versions.env: this RUN bakes no env for the key.
    $rtSha = "$env:LLVM_WINDOWS_AARCH64_RT_SHA256".Trim()
    if (-not $rtSha) {
        $envFile = Join-Path $PSScriptRoot 'versions.env'
        if (Test-Path $envFile) {
            $m = [regex]::Match((Get-Content $envFile -Raw), '(?m)^LLVM_WINDOWS_AARCH64_RT_SHA256=(\S+)\s*$')
            if ($m.Success) { $rtSha = $m.Groups[1].Value }
        }
    }
    try {
        Write-Host "Staging aarch64 compiler-rt from the LLVM $Version release archive..."
        $staged = Install-AArch64CompilerRt `
            -Url "https://github.com/llvm/llvm-project/releases/download/llvmorg-$Version/clang%2Bllvm-$Version-aarch64-pc-windows-msvc.tar.xz" `
            -DestinationDir $hostLib[0].Directory.FullName -ExpectedSha256 $rtSha
        Write-Host "aarch64 compiler-rt staged -> $staged"
    } catch {
        Write-Warning "aarch64 compiler-rt staging failed: $($_.Exception.Message) - the merge-stage self-heal still covers the cross lane."
    }
}

function Get-PeTimeDateStamp {
    # The COFF header's TimeDateStamp, 8 bytes past the 'PE\0\0' signature that e_lfanew points at.
    param([Parameter(Mandatory)][string]$Path)
    $head = [byte[]]::new(4096)
    $fs = [IO.File]::OpenRead($Path)
    try { $null = $fs.Read($head, 0, $head.Length) } finally { $fs.Dispose() }
    $pe = [BitConverter]::ToInt32($head, 0x3C)
    if ($pe -lt 0 -or $pe + 12 -gt $head.Length -or [BitConverter]::ToUInt32($head, $pe) -ne 0x00004550) { throw "Get-PeTimeDateStamp: $Path is not a PE file" }
    return [BitConverter]::ToUInt32($head, $pe + 8)
}

function Assert-ReproducibleLink {
    # /Brepro writes a content hash where the link time would go, so a stamp within a day of $Now means it did not apply.
    param([Parameter(Mandatory)][string]$Path, [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow)
    $stamp = Get-PeTimeDateStamp -Path $Path
    if ([Math]::Abs(($Now - [DateTimeOffset]::FromUnixTimeSeconds($stamp)).TotalHours) -lt 24) {
        throw ("$(Split-Path $Path -Leaf) carries a link-time PE stamp (0x{0:X8}): /Brepro did not apply, so its next relink empties the media lane's sccache (hub #180)." -f $stamp)
    }
}

function Assert-ClangDefaultLinker {
    # lld-link writes no Rich header and MSVC's link.exe always does, so the header names the linker clang-cl picked itself.
    param([Parameter(Mandatory)][string]$ClangCl, [Parameter(Mandatory)][string]$WorkDir)
    $null = New-Item -ItemType Directory -Force -Path $WorkDir
    $src = Join-Path $WorkDir 'default-linker.c'
    $exe = Join-Path $WorkDir 'default-linker.exe'
    [IO.File]::WriteAllText($src, "int main(void) { return 0; }`n")
    & $ClangCl /nologo $src "/Fe$exe" "/Fo$(Join-Path $WorkDir 'default-linker.obj')" 2>&1 | ForEach-Object { Write-Host "  default-linker| $_" }
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) { throw "clang-cl could not link a test program on its own (exit $LASTEXITCODE)" }
    if (Test-PeRichHeader -Path $exe) { throw "clang-cl linked with MSVC's link.exe: CLANG_DEFAULT_LINKER=lld did not take" }
    Write-Host 'clang-cl links with lld-link by default'
}

function Assert-LlvmSourcePatches {
    param([Parameter(Mandatory)][string]$SourceDir)

    # An unapplied patch would rebuild the bug, resurfacing hours later as an unattributable MC error.
    $instrInfo = Join-Path $SourceDir 'llvm\lib\Target\AArch64\AArch64InstrInfo.cpp'
    $text = [System.IO.File]::ReadAllText($instrInfo)
    if ($text -notmatch 'eh-asynch') {
        throw ("AArch64InstrInfo.cpp carries no eh-asynch check after patching - the EH_LABEL fix did not " +
            "apply (llvm#219275). Without it OpenCV's protobuf TUs abort with 'value evaluated as <N> is out of range'.")
    }
    if ($text -notmatch 'isSEHInstruction\(MI\)\s*\)?\s*\r?\n?\s*return 0;') {
        Write-Warning 'The SEH sizing patch (llvm#219276) may not have applied - check the patch against this LLVM version.'
    }
}

$clangCl = Join-Path $InstallPrefix 'bin\clang-cl.exe'
if ($SkipIfPresent -and (Test-Path $clangCl)) {
    # Not a bare return: an older cached prefix lacks the aarch64 builtins and would never gain them.
    Write-Host "Patched clang already present at $clangCl - verifying the aarch64 compiler-rt staging."
    Install-TargetCompilerRt -Prefix $InstallPrefix -Version $LlvmVersion
    return
}

# The pins live in Get-LlvmSourceTarball, shared with TVM's mini-LLVM, so a bump cannot land in one place only.
$srcDir = (Get-LlvmSourceTarball -Version $LlvmVersion -DestinationRoot $SourceRoot).SourceDir

# Through the shared patch helper, so a drifted patch fails loudly here.
$patchDir = Join-Path $scriptAssetRoot 'patches\llvm'
foreach ($p in @('001-aarch64-ehlabel-size.patch', '002-aarch64-seh-pseudo-size.patch')) {
    Invoke-SourcePatch -PatchFile (Join-Path $patchDir $p) -SourceDir $srcDir `
        -Description "llvm: $p" -IgnoreWhitespace
}

Assert-LlvmSourcePatches -SourceDir $srcDir

Enter-VsDevCmdEnvironment

# The base image's pinned clang-cl, never CMake's default cl: LLVM adds /Brepro only for a Clang compiler, and without it every relink re-keys sccache (hub #180).
$bootstrapClangCl = Join-Path "$env:LLVM_USER_BIN" 'clang-cl.exe'
if (-not $env:LLVM_USER_BIN -or -not (Test-Path -LiteralPath $bootstrapClangCl)) {
    throw "No pinned clang-cl at '$bootstrapClangCl' (LLVM_USER_BIN) to build LLVM with; refusing CMake's default MSVC cl."
}

$buildDir = Join-Path $SourceRoot 'build'
$null = New-Item -ItemType Directory -Force -Path $buildDir

# X86 stays: this is the host compiler for the cross lane and the amd64 lane's compiler too.
$cmakeArgs = @(
    '-G', 'Ninja',
    '-S', (Join-Path $srcDir 'llvm'),
    '-B', $buildDir,
    '-DCMAKE_BUILD_TYPE=Release',
    "-DCMAKE_C_COMPILER=$bootstrapClangCl",
    "-DCMAKE_CXX_COMPILER=$bootstrapClangCl",
    # A host tool, so always the amd64 floor (CON265); this cmake call bypasses Invoke-CmakeConfigure.
    "-DCMAKE_C_FLAGS_INIT=$(Get-WindowsTargetSimdFlags -Arch amd64)",
    "-DCMAKE_CXX_FLAGS_INIT=$(Get-WindowsTargetSimdFlags -Arch amd64)",
    # Only a clang-tidy from this tree reads this clang's BMIs, which record its (empty) repository string.
    '-DLLVM_ENABLE_PROJECTS=clang;lld;clang-tools-extra',
    '-DCLANG_ENABLE_CLANGD=OFF',
    '-DLLVM_ENABLE_RUNTIMES=compiler-rt',
    # clang-cl otherwise calls MSVC's link.exe whenever it links itself; docs/windows-cross-builds.md § clang-cl everywhere.
    '-DCLANG_DEFAULT_LINKER=lld',
    '-DLLVM_TARGETS_TO_BUILD=AArch64;X86',
    "-DCMAKE_INSTALL_PREFIX=$InstallPrefix",
    '-DLLVM_ENABLE_ASSERTIONS=OFF',
    '-DLLVM_INCLUDE_TESTS=OFF',
    '-DLLVM_INCLUDE_BENCHMARKS=OFF',
    '-DLLVM_INCLUDE_EXAMPLES=OFF',
    # FileCheck, not and yaml2obj from this release, not IREE's (BACKLOG CON71).
    '-DLLVM_INSTALL_UTILS=ON',
    '-DLLVM_ENABLE_PDB=OFF',
    # DIA needs ATL, absent from the container's Build Tools, and only symbolises PDBs.
    '-DLLVM_ENABLE_DIA_SDK=OFF',
    # Builtins for lld-link, sanitizers for the /fsanitize=address smoke, profile for coverage; this LLVM has no AMDGPU.
    '-DCOMPILER_RT_BUILD_BUILTINS=ON',
    '-DCOMPILER_RT_BUILD_LIBFUZZER=ON',
    '-DCOMPILER_RT_BUILD_PROFILE=ON',
    '-DCOMPILER_RT_BUILD_PROFILE_ROCM=OFF',
    '-DCOMPILER_RT_BUILD_SANITIZERS=ON',
    '-DCOMPILER_RT_BUILD_ORC=OFF',
    '-DCOMPILER_RT_BUILD_MEMPROF=OFF',
    '-DCOMPILER_RT_BUILD_XRAY=OFF',
    '-DCOMPILER_RT_BUILD_CTX_PROFILE=OFF'
)
# Remote backend only: a container-local cache dies with the layer.
Start-SccacheServerSession
if (Get-SourceBuildSccache) {
    $cmakeArgs += '-DCMAKE_C_COMPILER_LAUNCHER=sccache', '-DCMAKE_CXX_COMPILER_LAUNCHER=sccache'
    Write-Host "sccache launcher enabled for the LLVM build (remote backend, max $env:SCCACHE_MAX_JOBS jobs)"
} else {
    Write-Host 'sccache disabled for the LLVM build (no remote backend configured or sccache.exe missing)'
}

Write-Host 'Configuring clang/LLVM...'
& cmake @cmakeArgs
if ($LASTEXITCODE -ne 0) { throw "LLVM cmake configure failed ($LASTEXITCODE)" }

Write-Host 'Building clang/LLVM (this is the expensive one; it caches as a layer)...'
& cmake --build $buildDir --target install
if ($LASTEXITCODE -ne 0) { throw "LLVM build/install failed ($LASTEXITCODE)" }
# Hit-rate evidence on STDERR -- survives the step-log clip (repo priority 1).
Write-SccacheStatsToStderr -Advanced -RequireRemote
Complete-SccacheServerSession

if (-not (Test-Path $clangCl)) { throw "clang-cl.exe not found at $clangCl after install." }
Assert-ReproducibleLink -Path $clangCl
$banner = (& $clangCl --version | Select-Object -First 1)
Write-Host "Installed: $banner"
# Test-Toolchain.ps1's provenance gate rejects a banner without the pinned version.
if ($banner -notmatch [regex]::Escape($LlvmVersion)) {
    throw "Built clang reports '$banner' but LLVM_WINDOWS_VERSION is $LlvmVersion - the provenance gate would fail."
}
Install-TargetCompilerRt -Prefix $InstallPrefix -Version $LlvmVersion
Assert-ClangDefaultLinker -ClangCl $clangCl -WorkDir (Join-Path $SourceRoot 'default-linker')

# What consumers take from this build must exist, and the 7 GB source and build tree must not ship.
$consumed = @('bin\clang-tidy.exe', 'bin\clang-apply-replacements.exe', 'bin\FileCheck.exe',
    "lib\clang\$($LlvmVersion.Split('.')[0])\lib\windows\clang_rt.profile-x86_64.lib")
$absent = $consumed.Where({ -not [IO.File]::Exists((Join-Path $InstallPrefix $_)) })
if ($absent) { throw "The patched LLVM in $InstallPrefix lacks $($absent -join ', ')." }
Remove-Item -LiteralPath $SourceRoot -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "Patched clang installed to $InstallPrefix - put its bin\ ahead of the scoop shims on PATH."
