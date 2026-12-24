# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
#requires -Version 7.0

<#
.SYNOPSIS
    Check that every static .patch under windows/scripts/patches/ still applies to its pinned upstream.

.DESCRIPTION
    Sparse-clones each pinned upstream and runs the build's own `git apply --check -p1 --ignore-whitespace`,
    then GNU patch's dry run, which is what Invoke-SourcePatch uses on a tarball (non-git) source.
    Needs network, git and patch.exe; run it before a version bump. See windows/scripts/patches/README.md.

.PARAMETER PatchRoot
    Root of the patch tree (default: windows/scripts/patches).

.PARAMETER Versions
    Hashtable overriding pinned refs; ONNXRUNTIME_SOURCE_COMMIT must match an overridden ONNXRUNTIME release.

.PARAMETER WorkDir
    Scratch dir for the clones (default: a temp dir, removed afterwards).

.EXAMPLE
    pwsh -File windows/scripts/tests/Test-PatchesApplyClean.ps1 -Versions @{ ONNXRUNTIME = 'v1.28.0' }
#>
[CmdletBinding()]
param(
    [string]$PatchRoot,
    [hashtable]$Versions = @{},
    [string]$WorkDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $PatchRoot) { $PatchRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'patches' }
if (-not (Test-Path $PatchRoot)) { throw "patch root not found: $PatchRoot" }
if (-not $WorkDir) { $WorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ("patchcheck_{0}" -f ([guid]::NewGuid().ToString('N'))) }

# Refs come only from versions.env and tool-pins.env: a literal here went stale behind every bump.
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force -DisableNameChecking
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsSourceBuild.Common.psm1') -ErrorAction Stop
$versionsFile = Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env'
function Get-PatchRefs {
    param([hashtable]$FileVersions = @{}, [hashtable]$Versions = @{})
    $refs = @{
        ONNXRUNTIME               = ''
        ONNXRUNTIME_SOURCE_COMMIT = ''
        ONNXRUNTIME_MIRROR        = ''
        OPENCV                    = ''
        FFMPEG                    = ''
        GSTREAMER                 = ''
        GST_PLUGINS_RS            = ''
        LLVM                      = ''
        HAILORT                   = ''
        MIGRAPHX                  = ''
        LITERT                    = ''
        LIBVPX                    = ''
        PYTORCH                   = ''
    }
    foreach ($entry in @(
            @{ Ref = 'ONNXRUNTIME'; Key = 'ONNXRUNTIME_VERSION' },
            @{ Ref = 'ONNXRUNTIME_SOURCE_COMMIT'; Key = 'ONNXRUNTIME_WINDOWS_SOURCE_COMMIT' },
            @{ Ref = 'ONNXRUNTIME_MIRROR'; Key = 'ONNXRUNTIME_MIRROR_REPO' },
            @{ Ref = 'OPENCV';      Key = 'OPENCV_VERSION' },
            @{ Ref = 'FFMPEG';      Key = 'FFMPEG_VERSION' },
            @{ Ref = 'GSTREAMER';   Key = 'GSTREAMER_VERSION' },
            # The tag Build-GstreamerFromSource.ps1 clones for its cargo plugins; patches/gst-plugins-rs applies there.
            @{ Ref = 'GST_PLUGINS_RS'; Key = 'GSTREAMER_VERSION'; Fmt = 'gstreamer-{0}' },
            @{ Ref = 'LLVM';        Key = 'LLVM_WINDOWS_VERSION'; Fmt = 'llvmorg-{0}' },
            # The tag Build-HailortFromSource.ps1 downloads (archive/refs/tags/v<ver>).
            @{ Ref = 'HAILORT';     Key = 'HAILORT_VERSION';      Fmt = 'v{0}' },
            # A commit, not a tag: the one Build-MigraphxFromSource.ps1 downloads (archive/<sha>).
            @{ Ref = 'MIGRAPHX';    Key = 'MIGRAPHX_WINDOWS_COMMIT' },
            # The tag Build-LitertWheelBazel.ps1 clones; its patches feed the ai-edge-litert wheel.
            @{ Ref = 'LITERT';      Key = 'LITERT_VERSION' },
            # The meson port commit GStreamer's vpx.wrap names; its patch lives beside GStreamer's because the wrap applies it.
            @{ Ref = 'LIBVPX';      Key = 'LIBVPX_MESON_COMMIT' },
            @{ Ref = 'PYTORCH';     Key = 'PYTORCH_VERSION' }
        )) {
        if ($fileVersions.Contains($entry.Key)) {
            $val = $fileVersions[$entry.Key]
            if ($entry.Contains('Fmt')) { $val = $entry.Fmt -f $val }
            $refs[$entry.Ref] = $val
        }
    }
    foreach ($k in $Versions.Keys) { $refs[$k] = $Versions[$k] }
    return $refs
}

# The refs a patch checkout needs but the pin files left empty; the ORT commit and mirror are optional.
function Get-UnpinnedPatchRef {
    param([Parameter(Mandatory)][hashtable]$Refs)
    return @($Refs.Keys | Where-Object { $_ -notin 'ONNXRUNTIME_SOURCE_COMMIT', 'ONNXRUNTIME_MIRROR' -and -not $Refs[$_] } | Sort-Object)
}

function Get-PatchRepoMap {
    param([Parameter(Mandatory)][hashtable]$Refs)
    return @{
        # Our mirror first, then ROCm's fork; each must serve the pinned commit (CON280).
        'onnxruntime'    = @{ Url = 'https://github.com/microsoft/onnxruntime.git'; Ref = $Refs.ONNXRUNTIME; ExpectedCommit = $Refs.ONNXRUNTIME_SOURCE_COMMIT
            FallbackUrl = @(@($Refs.ONNXRUNTIME_MIRROR, 'https://github.com/ROCm/onnxruntime.git') | Where-Object { $_ }) }
        'opencv'         = @{ Url = 'https://github.com/opencv/opencv.git';           Ref = $Refs.OPENCV }
        'opencv_contrib' = @{ Url = 'https://github.com/opencv/opencv_contrib.git';   Ref = $Refs.OPENCV }
        'ffmpeg'         = @{ Url = 'https://github.com/FFmpeg/FFmpeg.git';           Ref = $Refs.FFMPEG }
        'gstreamer'      = @{ Url = 'https://github.com/gstreamer/gstreamer.git';     Ref = $Refs.GSTREAMER }
        'gst-plugins-rs' = @{ Url = 'https://github.com/GStreamer/gst-plugins-rs.git'; Ref = $Refs.GST_PLUGINS_RS }
        'llvm'           = @{ Url = 'https://github.com/llvm/llvm-project.git';       Ref = $Refs.LLVM }
        'hailo'          = @{ Url = 'https://github.com/hailo-ai/hailort.git';        Ref = $Refs.HAILORT }
        'migraphx'       = @{ Url = 'https://github.com/ROCm/AMDMIGraphX.git';        Ref = $Refs.MIGRAPHX }
        'litert'         = @{ Url = 'https://github.com/google-ai-edge/LiteRT.git';   Ref = $Refs.LITERT }
        'pytorch'        = @{ Url = 'https://github.com/pytorch/pytorch.git';        Ref = $Refs.PYTORCH }
        # Meson applies this patch to the wrap's port, though it sits with its consumer's patches.
        'libvpx'         = @{ Url = 'https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx.git'; Ref = $Refs.LIBVPX; Patches = @('002-libvpx-clangcl-simd-flags.patch') }
        # Pub packages, not a git tree: the lock pins each version and FletClient.Install.Tests.ps1 fails a patch the lock no longer pins.
        'flet-plugins'   = @{ CheckedBy = 'FletClient.Install.Tests.ps1 against flet-client.pubspec.lock' }
    }
}

$fileVersions = @{}
if (Test-Path $versionsFile) {
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsScripts.Shared.psm1') -Force
    $fileVersions = ConvertFrom-VersionsEnv -Path $versionsFile
    $toolPins = Join-Path (Split-Path $versionsFile -Parent) 'tool-pins.env'
    if (Test-Path -LiteralPath $toolPins) { $pins = ConvertFrom-VersionsEnv -Path $toolPins; foreach ($k in $pins.Keys) { $fileVersions[$k] = $pins[$k] } }
}
$defaultRefs = Get-PatchRefs -FileVersions $fileVersions -Versions $Versions
$unpinned = @(Get-UnpinnedPatchRef -Refs $defaultRefs)
if ($unpinned) { throw "versions.env and tool-pins.env pin no $($unpinned -join ', '); the drift gate has no fallback" }
$repoMap = Get-PatchRepoMap -Refs $defaultRefs

function Get-PatchTargetPaths {
    param([string]$PatchFile)
    # Pull the b/<path> side of every diff header; return the unique parent dirs for sparse-checkout.
    $paths = [System.Collections.Generic.List[string]]::new()
    $previous = ''
    foreach ($line in [System.IO.File]::ReadAllLines($PatchFile)) {
        # A file the patch creates (--- /dev/null) is not there to check out yet.
        if ($line -match '^\+\+\+ b/(.+?)\s*$' -and $previous -ne '--- /dev/null') { $paths.Add($Matches[1]) }
        $previous = $line
    }
    return $paths
}

# The image's patch.exe is Git for Windows' GNU patch; Strawberry Perl's patch 2.5.9 (first on the dev host's PATH) asserts on every patch.
function Resolve-GnuPatchExe {
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    $candidates = @(
        if ($git) { Join-Path (Split-Path (Split-Path $git.Source -Parent) -Parent) 'usr\bin\patch.exe' }
        Get-Command patch.exe -All -ErrorAction SilentlyContinue | ForEach-Object Source
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    foreach ($c in $candidates) {
        if ("$(& $c --version 2>&1 | Select-Object -First 1)" -match '^GNU patch ') { return $c }
    }
    throw "no GNU patch.exe found (tried: $($candidates -join ', ')): Invoke-SourcePatch applies tarball patches with it, so this gate must too."
}

function Get-PatchCheckout {
    param([hashtable]$Spec, [string]$Clone)
    $refArgs = @(if ($Spec.Ref -match '^[0-9a-f]{40}$') { "--revision=$($Spec.Ref)" } else { '--branch', $Spec.Ref })
    # Three tries: a refused clone is often transient, and the warning keeps git's last line.
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        # GitHub answers 429 for a while, so a try right after the refusal meets the same answer.
        if ($attempt -gt 1) { Start-Sleep -Seconds (30 * ($attempt - 1)) }
        if (Test-Path -LiteralPath $Clone) { Remove-Item -LiteralPath $Clone -Recurse -Force }
        $output = @(& git clone --config core.autocrlf=false --depth 1 @refArgs --filter=blob:none --sparse $Spec.Url $Clone 2>&1)
        if ($LASTEXITCODE -eq 0) { return [pscustomobject]@{ Path = $Clone; Error = '' } }
    }
    $gitLine = $output | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -Last 1
    Write-Warning "clone of $($Spec.Url) at $($Spec.Ref) failed three times; last git line: $gitLine"
    $failure = if (Test-UpstreamGone -Url $Spec.Url) { 'NOT CHECKED (upstream answers 404)' } else { 'FAIL (clone)' }
    return [pscustomobject]@{ Path = ''; Error = $failure }
}

function Get-OrtPatchCheckout {
    param([hashtable]$Spec, [string]$Clone)
    try {
        $version = $Spec.Ref -replace '^v', ''
        Assert-OrtSourcePin -Version $version -ExpectedCommit $Spec.ExpectedCommit
        $result = Get-PatchCheckout -Spec $Spec -Clone $Clone
        foreach ($url in @($Spec.FallbackUrl)) {
            if (-not $result.Error) { break }
            Write-Warning "ONNX patch source failed ($($result.Error)); fetching the pinned commit from $url."
            Reset-SourceBuildDirectory -Path $Clone
            $fallback = @{ Url = $url; Ref = $Spec.ExpectedCommit }
            $result = Get-PatchCheckout -Spec $fallback -Clone $Clone
        }
        if ($result.Error) { return $result }
        Assert-OrtSourceIdentity -SourceDir $Clone -Version $version -ExpectedCommit $Spec.ExpectedCommit
        return $result
    } catch { return [pscustomobject]@{ Path = ''; Error = "FAIL (verified ONNX clone: $($_.Exception.Message))" } }
}

# A clone that failed because the upstream repository answers 404 (CON280: microsoft/onnxruntime since 2026-11-17).
function Test-UpstreamGone {
    param([string]$Url)
    try { $null = Invoke-WebRequest -Uri ($Url -replace '\.git$', '') -Method Head -MaximumRedirection 5 -ErrorAction Stop; return $false }
    catch {
        $response = $_.Exception.PSObject.Properties['Response']
        return [bool]($response -and $response.Value -and [int]$response.Value.StatusCode -eq 404)
    }
}

function Get-PatchClone {
    param([string]$RepoKey, [hashtable]$Spec, [hashtable]$Clones, [string]$WorkDir)
    $cacheKey = "$RepoKey|$($Spec.Ref)"
    if ($Clones[$cacheKey]) { return [pscustomobject]@{ Path = $Clones[$cacheKey]; Error = '' } }
    $clone = Join-Path $WorkDir $cacheKey.Replace('|', '_').Replace('/', '_')
    Write-Host "  clone $RepoKey @ $($Spec.Ref) (sparse)..." -ForegroundColor DarkGray
    $result = if ($RepoKey -eq 'onnxruntime') { Get-OrtPatchCheckout -Spec $Spec -Clone $clone }
    else { Get-PatchCheckout -Spec $Spec -Clone $clone }
    if ($result.Error) { return $result }
    $Clones[$cacheKey] = $clone
    return $result
}

function Get-PatchApplyStatus {
    param([string]$Clone, [string[]]$Targets, [string]$PatchFile, [string]$PatchExe)
    $sparseOutput = & git -C $Clone sparse-checkout set --no-cone -- @Targets 2>&1
    if ($LASTEXITCODE -ne 0) { return "FAIL (sparse-checkout: $($sparseOutput | Select-Object -First 1))" }
    $missing = @($Targets | Where-Object { -not (Test-Path (Join-Path $Clone $_)) })
    if ($missing.Count -gt 0) { return "FAIL (target not checked out: $($missing[0]))" }
    $applyOutput = & git -C $Clone apply --check -p1 --ignore-whitespace $PatchFile 2>&1
    if ($LASTEXITCODE -ne 0) {
        $reason = ($applyOutput | Where-Object { $_ -match 'error:' } | Select-Object -First 1)
        if (-not $reason) { $reason = ($applyOutput | Select-Object -First 1) }
        return "FAIL ($reason)"
    }
    $gnuOutput = & $PatchExe -p1 --dry-run --force -d $Clone -i $PatchFile 2>&1
    if ($LASTEXITCODE -eq 0) { return 'OK' }
    $reason = ($gnuOutput | Where-Object { $_ -match 'FAILED|exists|malformed|reversed|can.t find' } | Select-Object -First 1)
    if (-not $reason) { $reason = ($gnuOutput | Select-Object -First 1) }
    return "FAIL (GNU patch: $reason)"
}

function Get-StaticPatchResult {
    param([IO.FileInfo]$Patch, [hashtable]$RepoMap, [hashtable]$Clones, [string]$WorkDir, [string]$PatchExe)
    $repoKey = $RepoMap.Keys | Where-Object { $RepoMap[$_].ContainsKey('Patches') -and $RepoMap[$_]['Patches'] -contains $Patch.Name } | Select-Object -First 1
    if (-not $repoKey) { $repoKey = Split-Path (Split-Path $Patch.FullName -Parent) -Leaf }
    $spec = $RepoMap[$repoKey]
    if (-not $spec) {
        return [pscustomobject]@{ Patch = $Patch.Name; Repo = $repoKey; Ref = '?'; Status = 'FAIL (no repo mapping - add it to $repoMap)' }
    }
    if ($spec.ContainsKey('CheckedBy')) {
        return [pscustomobject]@{ Patch = $Patch.Name; Repo = $repoKey; Ref = '-'; Status = "SKIP (checked by $($spec.CheckedBy))" }
    }
    $targets = @(Get-PatchTargetPaths -PatchFile $Patch.FullName)
    if (-not $targets) {
        return [pscustomobject]@{ Patch = $Patch.Name; Repo = $repoKey; Ref = $spec.Ref; Status = 'SKIP (no +++ b/ headers)' }
    }
    $checkout = Get-PatchClone -RepoKey $repoKey -Spec $spec -Clones $Clones -WorkDir $WorkDir
    $status = if ($checkout.Error) { $checkout.Error } else {
        Get-PatchApplyStatus -Clone $checkout.Path -Targets $targets -PatchFile $Patch.FullName -PatchExe $PatchExe
    }
    return [pscustomobject]@{ Patch = $Patch.Name; Repo = $repoKey; Ref = $spec.Ref; Status = $status }
}

# Missing patch evidence must keep the required gate red, including an unavailable upstream.
function Get-PatchDriftExitCode {
    param([object[]]$Results)
    $byKind = $Results | Group-Object { ($_.Status -split ' ')[0] } -AsHashTable
    if ($byKind -and $byKind.ContainsKey('NOT')) {
        $repos = @($byKind['NOT'] | ForEach-Object Repo | Sort-Object -Unique) -join ', '
        Write-Host "::error::$(@($byKind['NOT']).Count) patch(es) not checked: their upstream answers 404 ($repos); BACKLOG CON280"
        return 1
    }
    if ($byKind -and $byKind.ContainsKey('FAIL')) {
        Write-Host "$(@($byKind['FAIL']).Count) patch(es) FAILED to apply -- regenerate them against the new pinned upstream." -ForegroundColor Red
        return 1
    }
    Write-Host "All mapped patches apply cleanly." -ForegroundColor Green
    return 0
}

$patchExe = Resolve-GnuPatchExe

# @(): a -PatchRoot holding one patch yields a scalar, and StrictMode refuses .Count on it.
$patches = @(Get-ChildItem -Path $PatchRoot -Recurse -Filter '*.patch' | Sort-Object FullName)
if (-not $patches) { Write-Host 'No .patch files found.'; return }

Write-Host "Checking $($patches.Count) patch(es) against pinned upstreams..." -ForegroundColor Cyan
$results = [System.Collections.Generic.List[object]]::new()
$clones = @{}   # repoKey|ref -> clone dir (reused across patches for the same repo)

try {
    foreach ($patch in $patches) {
        $results.Add((Get-StaticPatchResult -Patch $patch -RepoMap $repoMap -Clones $clones -WorkDir $WorkDir -PatchExe $patchExe))
    }
}
finally {
    if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir -ErrorAction SilentlyContinue }
}

Write-Host ''
$results | Format-Table -AutoSize | Out-String | Write-Host
exit (Get-PatchDriftExitCode -Results $results)

