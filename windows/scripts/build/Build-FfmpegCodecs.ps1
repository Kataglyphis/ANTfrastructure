# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

# dav1d/x264/x265 and Intel's libvpl as static libs linked into FFmpeg's DLLs, so none collides with GStreamer's; run by Build-FfmpegFromSource.ps1.

param(
    [Parameter(Mandatory)][string]$Prefix,
    [string]$WorkDir = 'C:\temp\ffmpeg-codecs-src',
    [string]$TargetArch = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# arm64 first needs GStreamer's meson cross file and aarch64 asm shim reproduced here.
if (Test-WindowsCrossTarget -Arch $TargetArch) {
    Write-Host "FFmpeg codecs: none on the $(Get-WindowsTargetArch -Arch $TargetArch) cross lane yet (dav1d/x264/x265/libvpl are amd64-only; GStreamer's own dav1d/x264 plugins still ship there)"
    return [pscustomobject]@{ ConfigureFlags = @(); PkgConfigDir = $null; ConfigSymbols = @(); Components = @() }
}

# dav1d and x264 pin the sources GStreamer's wraps build, so the image carries one version of each.
$dav1dVersion = Get-SourceBuildVersion -EnvironmentVariables @('DAV1D_VERSION') -DefaultValue '1.4.1'
$dav1dSha256 = Get-SourceBuildVersion -EnvironmentVariables @('DAV1D_SHA256') -DefaultValue '8d407dd5fe7986413c937b14e67f36aebd06e1fa5cfec679d10e548476f2d5f8'
$x264Branch = Get-SourceBuildVersion -EnvironmentVariables @('X264_MESON_BRANCH') -DefaultValue '164.3108-meson'
$x264Commit = Get-SourceBuildVersion -EnvironmentVariables @('X264_MESON_COMMIT') -DefaultValue 'ecc833a37945073a779b42b1a9f20c4454a62fbb'
$x265Version = Get-SourceBuildVersion -EnvironmentVariables @('X265_VERSION') -DefaultValue '4.2'
$x265Sha256 = Get-SourceBuildVersion -EnvironmentVariables @('X265_SHA256') -DefaultValue '40b1ea0453e0309f0eba934e0ddf533f8f6295966679e8894e8f1c1c8d5e1210'
# libvpl has no default: an unset pin means the build arg was not forwarded, never "take any version".
$vplPin = @{}
foreach ($key in 'LIBVPL_VERSION', 'LIBVPL_SHA256') {
    $vplPin[$key] = [Environment]::GetEnvironmentVariable($key)
    if (-not $vplPin[$key]) { throw "$key is not set (build arg not plumbed?); refusing an unpinned libvpl" }
}
$vplVersion, $vplSha256 = $vplPin['LIBVPL_VERSION'], $vplPin['LIBVPL_SHA256']

Reset-SourceBuildDirectory -Path $WorkDir
Reset-SourceBuildDirectory -Path $Prefix
$null = [System.IO.Directory]::CreateDirectory($WorkDir)
$libDir = Join-Path $Prefix 'lib'

# FFmpeg's msvc toolchain wants the .pc's -l<name> as <name>.lib, but meson installs lib<name>.a: read the name from the .pc.
function Copy-CodecStaticLib([string]$From, [string]$PcName) {
    $src = Join-Path $libDir $From
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { throw "codec build installed no $src" }
    $pc = Join-Path $libDir "pkgconfig\$PcName"
    if (-not (Test-Path -LiteralPath $pc -PathType Leaf)) { throw "codec build installed no $pc" }
    $libsLine = @(Get-Content -LiteralPath $pc | Where-Object { $_ -match '^Libs:' }) | Select-Object -First 1
    $names = @([regex]::Matches("$libsLine", '(?:^|\s)-l(\S+)') | ForEach-Object { $_.Groups[1].Value })
    if ($names.Count -ne 1) { throw "$pc names $($names.Count) -l librar(ies) in '$libsLine', expected exactly one" }
    # The two exceptions in FFmpeg n9.0.2's msvc flag filter: -lz -> zlib.lib, -lx264 -> libx264.lib.
    $libName = switch ($names[0]) { 'z' { 'zlib.lib' } 'x264' { 'libx264.lib' } default { "$($names[0]).lib" } }
    Copy-Item -LiteralPath $src -Destination (Join-Path $libDir $libName) -Force
    Write-Host "FFmpeg codecs: $From -> $libName (from $PcName)"
}

# A .pc's lines and the index of its one <Field> line; none or two is a broken .pc.
function Get-CodecPcField([string]$Pc, [string]$Field) {
    $lines = @(Get-Content -LiteralPath $Pc)
    $at = @(Find-TextLineIndexes -Lines $lines -Pattern "^$([regex]::Escape($Field))")
    if ($at.Count -ne 1) { throw "$Pc has $($at.Count) $Field line(s), expected exactly one" }
    return [pscustomobject]@{ Lines = $lines; Index = $at[0] }
}

# A static lib's system imports its .pc omits; FFmpeg's link test needs them on Libs: (msvc maps -l<name> to <name>.lib).
function Add-CodecPcSystemLib([string]$Pc, [string[]]$Name) {
    $pcFile = Get-CodecPcField -Pc $Pc -Field 'Libs:'
    $lines, $libs = $pcFile.Lines, $pcFile.Index
    foreach ($n in $Name) {
        if ($lines[$libs] -notmatch "(?:^|\s)-l$([regex]::Escape($n))(?:\s|$)") { $lines[$libs] += " -l$n" }
    }
    [System.IO.File]::WriteAllLines($Pc, [string[]]$lines)
    Write-Host "FFmpeg codecs: $(Split-Path $Pc -Leaf) Libs: $($lines[$libs])"
}

# libvpl's .pc resolves through ${pcfiledir}, which reaches configure's shell with backslashes; the others name a /-prefix.
function Set-CodecPcPrefix([string]$Pc, [string]$Prefix) {
    $pcFile = Get-CodecPcField -Pc $Pc -Field 'prefix='
    $lines = $pcFile.Lines
    $lines[$pcFile.Index] = "prefix=$($Prefix -replace '\\', '/')"
    $lines = @($lines | ForEach-Object { $_ -replace '^libdir=.*$', 'libdir=${prefix}/lib' -replace '^includedir=.*$', 'includedir=${prefix}/include' })
    $left = @($lines | Where-Object { $_ -match 'pcfiledir' })
    if ($left.Count -gt 0) { throw "$Pc still resolves through `${pcfiledir}: $($left -join '; ')" }
    [System.IO.File]::WriteAllLines($Pc, [string[]]$lines)
}

# This runs before GStreamer's stage, which is where meson normally arrives.
function Initialize-CodecMeson {
    if (Get-Command meson -ErrorAction SilentlyContinue) { return }
    $py = Initialize-ToolchainPythonEnvironment
    Install-CpythonPip -Python $py | Out-Host
    # truststore: meson's wraps verify through CryptoAPI, as Server Core's store lacks roots (CON88).
    Install-CpythonPipPin -Python $py -Name meson, truststore | Out-Host
    $scripts = (& $py.Exe -c "import sysconfig; print(sysconfig.get_path('scripts'))" | Select-Object -First 1)
    $scripts = @("$scripts".Trim(), (Join-Path (Split-Path $py.Exe -Parent) 'Scripts')) |
        Where-Object { $_ -and (Test-Path (Join-Path $_ 'meson.exe')) } | Select-Object -First 1
    if (-not $scripts) { throw 'meson.exe not found after pip install meson' }
    $env:PATH = "$scripts;$env:PATH"
    Write-Host "FFmpeg codecs: meson $(& meson --version) from $scripts"
}

# meson drops an sccache prefix for clang-cl (hub #182), so with a remote backend its compiler is the shim GStreamer uses.
function Get-CodecMesonCompiler($Sccache, [string]$ShimDir) {
    if (-not $Sccache) { return 'clang-cl' }
    return New-SccacheCompilerShim -Sccache $Sccache.Source -Compiler (Get-Command clang-cl.exe -ErrorAction Stop).Source -OutDir $ShimDir
}

# CMake 4 refuses a policy set OLD and a policy version below 3.5; x265 4.2 passes both, so a pin that fails them must not configure.
function Assert-X265CmakeCompatible([string]$CMakeLists) {
    $lines = @(Get-Content -LiteralPath $CMakeLists)
    $old = @($lines -match '^\s*cmake_policy\s*\(\s*SET\s+CMP\d+\s+OLD\s*\)')
    if ($old.Count -gt 0) { throw "x265 $CMakeLists sets a policy OLD, which CMake 4 refuses: $(($old | ForEach-Object Trim) -join '; ')" }
    $minimum = '^\s*cmake_minimum_required\s*\(\s*VERSION\s+(\d+(?:\.\d+)*)(?:\.\.\.(\d+(?:\.\d+)*))?'
    $req = @($lines -match $minimum)
    if ($req.Count -eq 0) { throw "x265 $CMakeLists has no cmake_minimum_required(VERSION ...)" }
    [void]($req[0] -match $minimum)
    $policy = if ($Matches[2]) { $Matches[2] } else { $Matches[1] }
    if ([version]($policy -replace '^(\d+)$', '$1.0') -lt [version]'3.5') {
        throw "x265 $CMakeLists asks for policy version $policy, below CMake 4's 3.5 floor; x265 4.2 declares 2.8.8...3.10"
    }
}

# One CMake project into the prefix: Ninja, the LLVM archiver, then install.
function Invoke-CodecCmake([string]$SourceDir, [string]$BuildDir, [string[]]$Options) {
    Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $BuildDir -InstallPrefix $Prefix -Generator 'Ninja' -ExtraArgs (@($Options) + @(Get-LlvmArchiverCmakeArg)) | Out-Host
    Invoke-NinjaBuildWithRetry -BuildDir $BuildDir -Install -InstallConfig 'Release' | Out-Host
}

# One meson project: release, NDEBUG, static, clang-cl and llvm-lib (meson would otherwise pick cl.exe and lib.exe).
function Invoke-CodecMeson([string]$Name, [string]$SourceDir, [string[]]$Options, [string]$Compiler = 'clang-cl') {
    $buildDir = Join-Path $WorkDir "$Name-build"
    # meson reads CFLAGS/CXXFLAGS for the native compiler: the amd64 floor (CON265); this script exits on a cross lane.
    $isa = Get-WindowsTargetSimdFlags -Arch amd64
    Invoke-WithProcessEnvironment -Environment @{ CC = $Compiler; CXX = $Compiler; AR = 'llvm-lib'; CFLAGS = $isa; CXXFLAGS = $isa } -ScriptBlock {
        $setup = @('setup', $buildDir, $SourceDir, "--prefix=$Prefix", '--libdir=lib',
            '--buildtype=release', '-Db_ndebug=true', '--default-library=static',
            # FFmpeg's DLLs link the static CRT, so meson's /MD default leaves __imp_ refs configure cannot resolve.
            '-Db_vscrt=mt') + $Options
        # Out-Host throughout: the result object must be this script's only pipeline output.
        & meson @setup | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "$Name meson setup failed ($LASTEXITCODE)" }
        & meson install -C $buildDir | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "$Name meson build/install failed ($LASTEXITCODE)" }
    }
}

# A SHA256-pinned release tarball, extracted under the work dir; returns the source root.
function Get-CodecTarball([string]$Name, [string]$Url, [string]$Sha256) {
    $archive = Join-Path $WorkDir ([IO.Path]::GetFileName($Url))
    $null = Invoke-DownloadWithRetry -Url $Url -DestinationPath $archive -ExpectedSha256 $Sha256 -Description $Name
    return Expand-SourceTarball -Archive $archive -Destination (Join-Path $WorkDir ($Name -replace '\s.*$', ''))
}

# What FFmpeg's source offer ships for one codec: its exact archive and the tree whose licence texts it carries.
function New-CodecComponent([string]$Name, [string]$Version, [string]$Url, [string]$Archive, [string]$NoticeDir, [string]$Revision = '', [string[]]$ExtraNotice = @()) {
    return @{ Name = $Name; Version = $Version; Revision = $Revision; Url = $Url; Archive = $Archive
        ArchiveName = [IO.Path]::GetFileName($Archive); NoticeDir = $NoticeDir; ExtraNotice = $ExtraNotice }
}

# What --enable-libvpl must turn on at n9.1: configure's libvpl probe enables qsv, and qsv the QSV codecs and filter.
function Get-CodecQsvConfigSymbol {
    return @('CONFIG_LIBVPL', 'CONFIG_QSV', 'CONFIG_H264_QSV_DECODER', 'CONFIG_H264_QSV_ENCODER', 'CONFIG_HEVC_QSV_DECODER',
        'CONFIG_HEVC_QSV_ENCODER', 'CONFIG_AV1_QSV_DECODER', 'CONFIG_AV1_QSV_ENCODER', 'CONFIG_VPP_QSV_FILTER')
}

Initialize-CodecMeson
$codecCc = Get-CodecMesonCompiler -Sccache (Get-SourceBuildSccache) -ShimDir (Join-Path $WorkDir 'sccache-shim')
Write-Host "FFmpeg codecs: meson compiles with $codecCc"

# ── dav1d: AV1 decode (x86 asm through nasm) ─────────────────────────────────
$dav1dUrl = "https://download.videolan.org/pub/videolan/dav1d/$dav1dVersion/dav1d-$dav1dVersion.tar.xz"
$dav1dSrc = Get-CodecTarball -Name "dav1d $dav1dVersion" -Sha256 $dav1dSha256 -Url $dav1dUrl
Invoke-CodecMeson -Name 'dav1d' -SourceDir $dav1dSrc -Options @('-Denable_tools=false', '-Denable_tests=false', '-Denable_asm=true') -Compiler $codecCc
Copy-CodecStaticLib -From 'libdav1d.a' -PcName 'dav1d.pc'

# ── x264: H.264 encode (GStreamer's meson port; x86 asm through nasm) ─────────
$x264Src = Join-Path $WorkDir 'x264'
Invoke-GitClone -RepoUrl 'https://gitlab.freedesktop.org/gstreamer/meson-ports/x264.git' -Branch $x264Branch -SourceDir $x264Src -Depth 1 | Out-Null
$x264Head = (& git -C $x264Src rev-parse HEAD).Trim()
if ($x264Head -ne $x264Commit) { throw "x264 meson port branch $x264Branch is at $x264Head, not the pinned $x264Commit -- re-derive X264_MESON_COMMIT from GStreamer's subprojects/x264.wrap" }
# A clone has no release archive, so the offer ships git's archive of the pinned commit.
$x264Archive = Join-Path $WorkDir "x264-$x264Commit.tar.gz"
& git -C $x264Src archive --format=tar.gz "--prefix=x264-$x264Commit/" -o $x264Archive $x264Commit
if ($LASTEXITCODE -ne 0) { throw "git archive of x264 $x264Commit failed ($LASTEXITCODE)" }
Invoke-CodecMeson -Name 'x264' -SourceDir $x264Src -Options @('-Dcli=false') -Compiler $codecCc
Copy-CodecStaticLib -From 'libx264.a' -PcName 'x264.pc'

# ── x265: HEVC encode (CMake; x86 asm through nasm) ───────────────────────────
$x265Url = "https://bitbucket.org/multicoreware/x265_git/downloads/x265_$x265Version.tar.gz"
$x265Root = Get-CodecTarball -Name "x265 $x265Version" -Sha256 $x265Sha256 -Url $x265Url
Assert-X265CmakeCompatible (Join-Path $x265Root 'source\CMakeLists.txt')
# The static CRT, like dav1d/x264 above and FFmpeg itself: x265's own switch rewrites /MD to /MT.
$x265Build = Join-Path $WorkDir 'x265-build'
# x265's -Wall is clang-cl's -Weverything (27,423 -Wunsafe-buffer-usage lines); CL, not _CL_, which lands after CMake's `--` (hub #183).
$callerCl = $env:CL
$env:CL = '/w'
try {
    Invoke-CodecCmake -SourceDir (Join-Path $x265Root 'source') -BuildDir $x265Build `
        -Options '-DENABLE_SHARED=OFF', '-DENABLE_CLI=OFF', '-DENABLE_ASSEMBLY=ON', '-DSTATIC_LINK_CRT=ON'
} finally { if ($null -eq $callerCl) { Remove-Item Env:CL -ErrorAction SilentlyContinue } else { $env:CL = $callerCl } }
Copy-CodecStaticLib -From 'x265-static.lib' -PcName 'x265.pc'
# 4.2's threadpool.cpp reads the CPU frequency from the registry (RegOpenKeyExA), and x265.pc does not say so.
Add-CodecPcSystemLib -Pc (Join-Path $libDir 'pkgconfig\x265.pc') -Name 'advapi32'

# ── libvpl: Intel QSV dispatcher (CMake); it loads Intel's runtime from the driver at run time ──
$vplUrl = "https://github.com/intel/libvpl/archive/refs/tags/v$vplVersion.tar.gz"
$vplRoot = Get-CodecTarball -Name "libvpl $vplVersion" -Sha256 $vplSha256 -Url $vplUrl
$vplBuild = Join-Path $WorkDir 'libvpl-build'
# libvpl's cmake_policy(SET CMP0091 NEW) runs before project(), where MSVC is unset, so its /MT option is ignored without this default.
Invoke-CodecCmake -SourceDir $vplRoot -BuildDir $vplBuild -Options '-DBUILD_SHARED_LIBS=OFF', '-DUSE_MSVC_STATIC_RUNTIME=ON', '-DCMAKE_POLICY_DEFAULT_CMP0091=NEW', '-DBUILD_TESTS=OFF', '-DINSTALL_EXAMPLES=OFF'
if (-not (Test-Path -LiteralPath (Join-Path $libDir 'vpl.lib') -PathType Leaf)) { throw "libvpl installed no $(Join-Path $libDir 'vpl.lib')" }
$vplPc = Join-Path $libDir 'pkgconfig\vpl.pc'
Set-CodecPcPrefix -Pc $vplPc -Prefix $Prefix
# The dispatcher reads the registry and formats GUIDs (StringFromGUID2); vpl.pc names neither import library.
Add-CodecPcSystemLib -Pc $vplPc -Name 'advapi32', 'ole32'

# Each .pc was read by Copy-CodecStaticLib or Set-CodecPcPrefix above, which throw on a missing one.
$pkgConfigDir = Join-Path $libDir 'pkgconfig'
Write-Host "FFmpeg codecs: dav1d $dav1dVersion, x264 $x264Branch@$($x264Commit.Substring(0, 8)), x265 $x265Version, libvpl $vplVersion -> $Prefix (static)"
return [pscustomobject]@{
    ConfigureFlags = @('--enable-libdav1d', '--enable-libx264', '--enable-libx265', '--enable-libvpl')
    PkgConfigDir   = $pkgConfigDir
    ConfigSymbols  = @('CONFIG_LIBDAV1D', 'CONFIG_LIBX264', 'CONFIG_LIBX265') + @(Get-CodecQsvConfigSymbol)
    Components     = @(
        (New-CodecComponent -Name 'dav1d' -Version $dav1dVersion -Url $dav1dUrl -Archive (Join-Path $WorkDir ([IO.Path]::GetFileName($dav1dUrl))) -NoticeDir $dav1dSrc),
        (New-CodecComponent -Name 'x264' -Version $x264Branch -Revision $x264Commit -Url 'https://gitlab.freedesktop.org/gstreamer/meson-ports/x264.git' -Archive $x264Archive -NoticeDir $x264Src),
        (New-CodecComponent -Name 'x265' -Version $x265Version -Url $x265Url -Archive (Join-Path $WorkDir ([IO.Path]::GetFileName($x265Url))) -NoticeDir $x265Root),
        (New-CodecComponent -Name 'libvpl' -Version $vplVersion -Url $vplUrl -Archive (Join-Path $WorkDir ([IO.Path]::GetFileName($vplUrl))) -NoticeDir $vplRoot -ExtraNotice 'third-party-programs.txt'))
}
