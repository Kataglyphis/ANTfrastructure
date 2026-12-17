# Copyright (c) 2025 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT

#requires -Version 7.0

Set-StrictMode -Version Latest

$sharedPath = Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1'
# No -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level.
Import-Module $sharedPath -ErrorAction Stop

$patchesPath = Join-Path $PSScriptRoot 'WindowsSourceBuild.Patches.psm1'
$cudaPath    = Join-Path $PSScriptRoot 'WindowsSourceBuild.Cuda.psm1'
$nativePath  = Join-Path $PSScriptRoot 'WindowsNative.Common.psm1'
$targetArchPath = Join-Path $PSScriptRoot 'WindowsTargetArch.Common.psm1'
# Optional like the two above: only the cp3XYt twin functions need it, and they throw by name without it.
$pythonWheelPath = Join-Path $PSScriptRoot 'WindowsPythonWheel.Common.psm1'
if (Test-Path $patchesPath) { Import-Module $patchesPath -ErrorAction Stop }
if (Test-Path $cudaPath) { Import-Module $cudaPath -ErrorAction Stop }
if (Test-Path $pythonWheelPath) { Import-Module $pythonWheelPath -ErrorAction Stop }
# Re-exported: every COPY list that carries this module must carry WindowsNative.Common.psm1 too.
if (Test-Path $nativePath) {
    Import-Module $nativePath -ErrorAction Stop
} else {
    function Invoke-ShieldedNative {
        throw 'Invoke-ShieldedNative unavailable: WindowsNative.Common.psm1 is not next to WindowsSourceBuild.Common.psm1 (incomplete modules COPY list)'
    }
}
# Re-exported on the same terms: every COPY list with this module needs WindowsTargetArch.Common.psm1.
if (Test-Path $targetArchPath) {
    Import-Module $targetArchPath -ErrorAction Stop
} else {
    # Throw, not a stub: Export-ModuleMember skips unmatched names, so the gap would surface much later.
    throw ("WindowsTargetArch.Common.psm1 is not next to WindowsSourceBuild.Common.psm1 " +
           "(looked at: $targetArchPath). This is an incomplete modules COPY list -- every " +
           'Dockerfile that COPYs WindowsSourceBuild.Common.psm1 must COPY the arch module too.')
}

function Get-SourceBuildVersion {
    param(
        [string]$Value = '',
        [string[]]$EnvironmentVariables = @(),
        [string]$DefaultValue = '',
        [switch]$StripVPrefix
    )

    $resolved = Resolve-BuildValue -Value $Value -EnvironmentVariables $EnvironmentVariables -DefaultValue $DefaultValue
    if ($StripVPrefix) { $resolved = $resolved -replace '^v', '' }
    return $resolved
}

function Get-MissingBuildChildPaths {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string[]]$RelativePath,
        [Parameter(Mandatory)][ValidateSet('Leaf', 'Container')][string]$PathType
    )
    if ($RelativePath.Count -eq 0) { throw 'required child path list is empty' }
    foreach ($relative in $RelativePath) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $relative) -PathType $PathType)) {
            $relative
        }
    }
}

function Reset-SourceBuildDirectory {
    # A BuildKit cache-mount target cannot be removed, only emptied.
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    if (-not (Test-Path $Path)) { return }
    try {
        Remove-Item $Path -Recurse -Force -ErrorAction Stop
    } catch {
        Write-Host "Reset-SourceBuildDirectory: cannot remove $Path (mount point?) - clearing contents instead"
        Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        if (@(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue).Count -ne 0) {
            throw "Reset-SourceBuildDirectory: $Path could be neither removed nor emptied"
        }
    }
}

function Get-GitCloneAttemptResult {
    param([string]$RepoUrl, [string]$SourceDir, [string]$Ref, [bool]$IsCommitHash, [switch]$Recursive, [switch]$TopLevelSubmodules, [int]$Depth)
        if ($isCommitHash) {
            # Full clone: the commit may not be reachable from a shallow default-branch tip.
            $cloneArgs = @('clone')
            if ($Recursive) { $cloneArgs += '--recursive' }
            $cloneArgs += $RepoUrl, $SourceDir
            $cloneOut = @(& git @cloneArgs 2>&1)
            $cloneExit = $LASTEXITCODE
            if ($cloneExit -eq 0 -and (Test-Path $SourceDir)) {
                $fetchOut = @(& git -C $SourceDir fetch --depth 1 origin $ref 2>&1)
                $fetchExit = $LASTEXITCODE
                if ($fetchExit -eq 0) {
                    $checkoutOut = @(& git -C $SourceDir checkout $ref 2>&1)
                    $cloneExit = $LASTEXITCODE
                    $cloneOut += $fetchOut + $checkoutOut
                } else {
                    # fetch by hash can fail on some servers; try a full fetch
                    $fullFetch = @(& git -C $SourceDir fetch origin 2>&1)
                    $cloneOut += $fullFetch
                    $checkoutOut = @(& git -C $SourceDir checkout $ref 2>&1)
                    $cloneExit = $LASTEXITCODE
                    $cloneOut += $checkoutOut
                }
                if ($Recursive -and $cloneExit -eq 0) {
                    $subOut = @(& git -C $SourceDir submodule update --init --recursive --depth 1 2>&1)
                    $cloneOut += $subOut
                    # A failed submodule init must fail the clone, or an incomplete tree passes as green.
                    $cloneExit = $LASTEXITCODE
                }
            }
        } else {
            $gitArgs = @('clone')
            if ($Recursive) { $gitArgs += '--recursive' }
            $gitArgs += '--branch', $ref
            $gitArgs += '--depth', $Depth
            $gitArgs += $RepoUrl, $SourceDir
            $cloneOut = @(& git @gitArgs 2>&1)
            $cloneExit = $LASTEXITCODE
        }
        if ($TopLevelSubmodules -and $cloneExit -eq 0) {
            $cloneOut += @(& git -C $SourceDir submodule update --init --depth 1 --jobs 4 2>&1)
            $cloneExit = $LASTEXITCODE
        }

    return [pscustomobject]@{ ExitCode = $cloneExit; Output = $cloneOut }
}

function Invoke-GitClone {
    param(
        [Parameter(Mandatory)]
        [string]$RepoUrl,
        [Parameter(Mandatory)]
        [string]$SourceDir,
        [string]$Branch = '',
        [string]$Tag = '',
        [switch]$Recursive,
        # Shallow, non-nested submodules: -Recursive pulls every nested submodule at full depth.
        [switch]$TopLevelSubmodules,
        [switch]$SkipOnFailure,
        [int]$Depth = 1,
        # The driver does not retry script failures, so the clone retries itself.
        [int]$MaxAttempts = 3,
        [int]$InitialDelaySeconds = 10
    )

    $ref = if ($Tag) { $Tag } else { $Branch }
    if ([string]::IsNullOrWhiteSpace($ref)) { throw 'Either -Branch or -Tag is required' }

    # `git clone --branch` rejects a commit hash, so a hash is fetched and checked out after the clone.
    $isCommitHash = $ref -match '^[0-9a-f]{7,40}$'

    $delay = $InitialDelaySeconds
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        # Wipe on every attempt: git refuses a non-empty directory.
        Reset-SourceBuildDirectory -Path $SourceDir

        $oldEAP = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $env:GIT_TERMINAL_PROMPT = '0'

        $result = Get-GitCloneAttemptResult -RepoUrl $RepoUrl -SourceDir $SourceDir -Ref $ref -IsCommitHash $isCommitHash -Recursive:$Recursive -TopLevelSubmodules:$TopLevelSubmodules -Depth $Depth
        $cloneOut = $result.Output
        $cloneExit = $result.ExitCode
        $ErrorActionPreference = $oldEAP

        if ($cloneExit -eq 0) { return $true }

        $tail = ($cloneOut | Select-Object -Last 10) -join [Environment]::NewLine
        if ($attempt -lt $MaxAttempts) {
            Write-Warning "git clone failed (exit $cloneExit, attempt $attempt/$MaxAttempts): $RepoUrl $ref - retrying in ${delay}s`n$tail"
            if ($delay -gt 0) { Start-Sleep -Seconds $delay }
            $delay = [Math]::Min($delay * 2, 30)
            continue
        }
        if ($SkipOnFailure) {
            Write-Warning "git clone failed (exit $cloneExit) after $MaxAttempts attempts - skipped: $tail"
            return $false
        }
        throw "git clone failed (exit $cloneExit) after $MaxAttempts attempts: $RepoUrl $ref`n$tail"
    }
}

function Get-GitPinnedFetchResult {
    param([string]$RepoUrl, [string]$SourceDir, [string]$Commit, [switch]$Recursive)
    $steps = @(
        @{ Arguments = @('init', $SourceDir) }
        @{ Arguments = @('-C', $SourceDir, 'remote', 'add', 'origin', $RepoUrl) }
        @{ Arguments = @('-C', $SourceDir, 'fetch', '--depth=1', '--no-tags', 'origin', $Commit) }
        @{ Arguments = @('-C', $SourceDir, 'checkout', '--detach', $Commit) }
    )
    if ($Recursive) { $steps += @{ Arguments = @('-C', $SourceDir, 'submodule', 'update', '--init', '--recursive', '--depth', '1') } }
    $output = [Collections.Generic.List[object]]::new()
    $code = 1
    foreach ($step in $steps) {
        $arguments = $step.Arguments
        $savedPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $lines = @(& git -c fetch.fsckObjects=true @arguments 2>&1)
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = $savedPreference }
        foreach ($line in $lines) { $output.Add($line) }
        if ($code -ne 0) { break }
    }
    return [pscustomobject]@{ ExitCode = $code; Output = $output.ToArray() }
}

function Assert-GitCommitPin {
    param([AllowEmptyString()][string]$ExpectedCommit)
    if ($ExpectedCommit -cnotmatch '^[0-9a-f]{40}$') { throw 'ONNXRUNTIME_WINDOWS_SOURCE_COMMIT must be a full lowercase Git commit.' }
}

function Assert-GitSourceCommit {
    param([string]$SourceDir, [string]$ExpectedCommit)
    $actual = @(& git -C $SourceDir rev-parse --verify HEAD 2>&1)
    if ($LASTEXITCODE -ne 0 -or $actual.Count -ne 1 -or $actual[0] -cne $ExpectedCommit) { throw "ONNX source commit mismatch: expected $ExpectedCommit, got $($actual -join ' ')." }
}

# Each fallback in order, by the pinned commit; the last failure is the one reported.
function Invoke-PinnedSourceFallback {
    param([Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string[]]$FallbackRepoUrl, [Parameter(Mandatory)][string]$ExpectedCommit)
    $fallback = $null
    foreach ($url in $FallbackRepoUrl) {
        Write-Warning "Fetching the pinned commit $ExpectedCommit from $url."
        Reset-SourceBuildDirectory -Path $SourceDir
        $fallback = Get-GitPinnedFetchResult -RepoUrl $url -SourceDir $SourceDir -Commit $ExpectedCommit -Recursive
        if ($fallback.ExitCode -eq 0) { return }
    }
    throw "Pinned ONNX fallback failed (exit $($fallback.ExitCode)): $(($fallback.Output | Select-Object -Last 10) -join [Environment]::NewLine)"
}

function Invoke-PinnedSourceClone {
    param([Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string]$RepoUrl,
        [Parameter(Mandatory)][string[]]$FallbackRepoUrl, [Parameter(Mandatory)][string]$Ref,
        [Parameter(Mandatory)][AllowEmptyString()][string]$ExpectedCommit,
        [Parameter(Mandatory)][int]$MaxAttempts, [Parameter(Mandatory)][int]$InitialDelaySeconds)
    Assert-GitCommitPin -ExpectedCommit $ExpectedCommit
    try {
        $null = Invoke-GitClone -RepoUrl $RepoUrl -Tag $Ref -SourceDir $SourceDir -Recursive `
            -MaxAttempts $MaxAttempts -InitialDelaySeconds $InitialDelaySeconds
    } catch {
        Write-Warning "Primary ONNX clone failed; trying $($FallbackRepoUrl.Count) fallback(s). Original failure: $($_.Exception.Message)"
        Invoke-PinnedSourceFallback -SourceDir $SourceDir -FallbackRepoUrl $FallbackRepoUrl -ExpectedCommit $ExpectedCommit
    }
    Assert-GitSourceCommit -SourceDir $SourceDir -ExpectedCommit $ExpectedCommit
    return $true
}

# Our mirror from tool-pins.env first, then the fork that served the pin before it existed (CON280).
function Get-OrtSourceFallbackRepoUrl {
    param([ValidateSet('onnxruntime', 'onnxruntime-genai', 'onnxruntime-extensions')][string]$Name = 'onnxruntime')
    $spec = @{
        'onnxruntime'            = @{ Key = 'ONNXRUNTIME_MIRROR_REPO'; Fork = 'https://github.com/ROCm/onnxruntime.git' }
        'onnxruntime-genai'      = @{ Key = 'ONNXRUNTIME_GENAI_MIRROR_REPO'; Fork = 'https://github.com/CodeLinaro/onnxruntime-genai.git' }
        'onnxruntime-extensions' = @{ Key = 'ONNXRUNTIME_EXTENSIONS_MIRROR_REPO'; Fork = 'https://github.com/CodeLinaro/onnxruntime-extensions.git' }
    }[$Name]
    $mirror = [Environment]::GetEnvironmentVariable($spec.Key)
    if ([string]::IsNullOrWhiteSpace($mirror)) { throw "$($spec.Key) is unset: the driver passes it from tool-pins.env" }
    return @($mirror, $spec.Fork)
}

function Assert-OrtSourcePin {
    param([string]$Version, [AllowEmptyString()][string]$ExpectedCommit)
    Assert-GitCommitPin -ExpectedCommit $ExpectedCommit
    if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw 'ONNX source version must be a release version.' }
}

function Assert-OrtSourceIdentity {
    param([string]$SourceDir, [string]$Version, [string]$ExpectedCommit,
        [ValidateSet('VERSION_NUMBER', 'VERSION_INFO')][string]$VersionFile = 'VERSION_NUMBER')
    Assert-GitSourceCommit -SourceDir $SourceDir -ExpectedCommit $ExpectedCommit
    $actualVersion = (Get-Content -LiteralPath (Join-Path $SourceDir $VersionFile) -Raw -ErrorAction Stop).Trim()
    if ($actualVersion -cne $Version) { throw "ONNX source version mismatch: expected $Version, got $actualVersion." }
}

function Invoke-OrtSourceClone {
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][AllowEmptyString()][string]$ExpectedCommit,
        [string]$RepoUrl = 'https://github.com/microsoft/onnxruntime.git',
        [string[]]$FallbackRepoUrl = (Get-OrtSourceFallbackRepoUrl),
        [ValidateSet('VERSION_NUMBER', 'VERSION_INFO')][string]$VersionFile = 'VERSION_NUMBER',
        [int]$MaxAttempts = 3, [int]$InitialDelaySeconds = 10
    )
    Assert-OrtSourcePin -Version $Version -ExpectedCommit $ExpectedCommit
    $null = Invoke-PinnedSourceClone -SourceDir $SourceDir -RepoUrl $RepoUrl -FallbackRepoUrl $FallbackRepoUrl `
        -Ref "v$Version" -ExpectedCommit $ExpectedCommit -MaxAttempts $MaxAttempts -InitialDelaySeconds $InitialDelaySeconds
    Assert-OrtSourceIdentity -SourceDir $SourceDir -Version $Version -ExpectedCommit $ExpectedCommit -VersionFile $VersionFile
    return $true
}

# One row of ORT's cmake/deps.txt (Name;URL;SHA1): exactly one, pinned by a SHA1. The callers judge the URL.
function Get-OrtDepsRow {
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$DepsLine, [Parameter(Mandatory)][string]$Name)
    $rows = @($DepsLine | Where-Object { $_ -match "^$([regex]::Escape($Name));" })
    if ($rows.Count -ne 1) { throw "ORT's cmake/deps.txt has $($rows.Count) '$Name;' rows, expected exactly one" }
    $null, $url, $sha1 = $rows[0].Trim() -split ';'
    if ($sha1 -notmatch '^[0-9a-f]{40}$') { throw "ORT's cmake/deps.txt pins $Name by '$sha1', not a SHA1" }
    return [pscustomobject]@{ Url = $url; Sha1 = $sha1 }
}

# ORT's cmake/deps.txt kleidiai row: the tarball ORT itself pins for onnxruntime_USE_KLEIDIAI.
function Get-OrtKleidiaiDepsEntry {
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$DepsLine)
    $entry = Get-OrtDepsRow -DepsLine $DepsLine -Name 'kleidiai'
    if ($entry.Url -notmatch '^https://github\.com/ARM-software/kleidiai/archive/refs/tags/v[\d.]+\.tar\.gz$') { throw "ORT's cmake/deps.txt fetches KleidiAI from '$($entry.Url)', not an ARM-software/kleidiai release tag" }
    return $entry
}

function Assert-OrtDependencyArchiveSha1 {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingBrokenHashAlgorithms', '', Justification = 'SHA1 is the pin ORT''s own deps.txt carries')]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Expected,
        [Parameter(Mandatory)][scriptblock]$FailureMessage)
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA1).Hash.ToLowerInvariant()
    if ($actual -ne $Expected) { throw (& $FailureMessage $actual $Expected) }
    return $actual
}

# The KleidiAI tarball an ORT tree's deps.txt names, held to that row's SHA1: the tree's commit pin vouches for the row.
function Save-OrtKleidiaiArchive {
    param([Parameter(Mandatory)][string]$OrtSourceDir, [Parameter(Mandatory)][string]$Destination)
    $entry = Get-OrtKleidiaiDepsEntry -DepsLine @(Get-Content -LiteralPath (Join-Path $OrtSourceDir 'cmake' 'deps.txt'))
    Invoke-DownloadWithRetry -Url $entry.Url -DestinationPath $Destination -Description 'KleidiAI (ORT deps.txt)'
    $sha1 = Assert-OrtDependencyArchiveSha1 -Path $Destination -Expected $entry.Sha1 -FailureMessage {
        param($actual, $expected)
        "KleidiAI archive SHA1 $actual is not ORT's deps.txt pin $expected"
    }
    return [pscustomobject]@{ Url = $entry.Url; Sha1 = $sha1; Archive = $Destination }
}

function Get-CMakeRocmIsolationArgs {
    # TheRock's bin is on PATH on the rocm lane, so CMake would take its flatbuffers/zlib for non-HIP builds.
    if ($env:GPU_TYPE -ne 'rocm') { return @() }
    $root = @($env:ROCM_PATH, $env:HIP_PATH) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if (-not $root) { return @() }
    return @("-DCMAKE_IGNORE_PREFIX_PATH=$($root -replace '\\', '/')")
}

function Get-SourceBuildSccache {
    param([bool]$RemoteConfigured = (Test-SccacheRemoteConfigured))
    if (-not $RemoteConfigured) { return $null }
    $command = Get-Command sccache.exe -ErrorAction SilentlyContinue
    if (-not $command) { return $null }
    if (-not $env:SCCACHE_MAX_JOBS) { $env:SCCACHE_MAX_JOBS = [Environment]::ProcessorCount.ToString() }
    return $command
}

function Get-SourceCmakeBaseArgs {
    param([string]$SourceDir, [string]$BuildDir, [string]$InstallPrefix, [string]$Generator,
        [string]$Platform, [string]$Toolset, [string]$BuildType, [string]$CCompiler,
        [string]$CxxCompiler, [string]$Linker, [string]$Archiver)
    $cmakeArgs = @('-S', $SourceDir, '-B', $BuildDir, "-DCMAKE_INSTALL_PREFIX=$InstallPrefix")
    if ($Generator) {
        $cmakeArgs += '-G', $Generator
        if ($Platform) { $cmakeArgs += '-A', $Platform }
        if ($Toolset) { $cmakeArgs += '-T', $Toolset }
    }
    if ($BuildType) { $cmakeArgs += "-DCMAKE_BUILD_TYPE=$BuildType" }
    if ($CCompiler) { $cmakeArgs += "-DCMAKE_C_COMPILER=$CCompiler" }
    if ($CxxCompiler) { $cmakeArgs += "-DCMAKE_CXX_COMPILER=$CxxCompiler" }
    if ($Linker) { $cmakeArgs += "-DCMAKE_LINKER=$Linker" }
    if ($Archiver) { $cmakeArgs += "-DCMAKE_AR=$Archiver" }
    return $cmakeArgs
}

function Get-SourceCmakeLauncherArgs {
    $remoteCacheConfigured = Test-SccacheRemoteConfigured
    if (-not $remoteCacheConfigured) {
        Write-Host 'sccache disabled (no remote backend configured; a container-local cache would only bloat layers)'
        return @()
    }
    $sccacheCmd = Get-SourceBuildSccache -RemoteConfigured $remoteCacheConfigured
    if (-not $sccacheCmd) { return @() }
    $cmakeArgs = @("-DCMAKE_C_COMPILER_LAUNCHER:FILEPATH=$($sccacheCmd.Source)",
        "-DCMAKE_CXX_COMPILER_LAUNCHER:FILEPATH=$($sccacheCmd.Source)")
    # The CUDA launcher stays opt-in (mozilla/sccache#2811); C/CXX are unconditional.
    if ($env:SCCACHE_CUDA_LAUNCHER -eq '1') {
        $cmakeArgs += "-DCMAKE_CUDA_COMPILER_LAUNCHER:FILEPATH=$($sccacheCmd.Source)"
        Write-Host "sccache enabled at: $($sccacheCmd.Source) (remote backend, max $env:SCCACHE_MAX_JOBS jobs; C/CXX launchers + CUDA OPT-IN ACTIVE - three-canary bar applies)"
    } else {
        Write-Host "sccache enabled at: $($sccacheCmd.Source) (remote backend, max $env:SCCACHE_MAX_JOBS jobs; C/CXX launchers; CUDA stays bare - miscompile verdict 2026-08-10)"
    }
    return $cmakeArgs
}

function Get-SourceCmakeTargetArgs {
    param([string]$TargetArch, [switch]$AllowRocmPrefix)
    # Cross args precede caller flags so the caller's later -D wins.
    $cmakeArgs = @(Get-CMakeCrossArgs -Arch $TargetArch)
    if ($cmakeArgs.Count -gt 0) {
        Write-Host "CMake cross-compiling for $(Get-WindowsTargetArch -Arch $TargetArch): $($cmakeArgs -join ' ')"
    }
    if (-not $AllowRocmPrefix) {
        $rocmIsolation = @(Get-CMakeRocmIsolationArgs)
        if ($rocmIsolation.Count -gt 0) {
            $cmakeArgs += $rocmIsolation
            Write-Host "CMake: ROCm tree isolated from package search ($($rocmIsolation -join ' '))"
        }
    }
    return $cmakeArgs
}

function Get-SourceCmakeIsaArgs {
    # The ISA floor as _FLAGS_INIT, for clang-cl only (`/clang:` is its spelling); a caller's own CMAKE_<LANG>_FLAGS replaces it.
    param([string]$TargetArch, [string]$CCompiler = 'clang-cl', [string]$CxxCompiler = 'clang-cl')
    $flags = Get-WindowsTargetSimdFlags -Arch $TargetArch
    if ([string]::IsNullOrWhiteSpace($flags)) { return @() }
    if ((Split-Path -Leaf $CCompiler) -notmatch '^clang-cl(\.exe)?$' -or (Split-Path -Leaf $CxxCompiler) -notmatch '^clang-cl(\.exe)?$') { return @() }
    return @("-DCMAKE_C_FLAGS_INIT=$flags", "-DCMAKE_CXX_FLAGS_INIT=$flags")
}

function Invoke-CmakeConfigure {
    param(
        [Parameter(Mandatory)]
        [string]$SourceDir,
        [Parameter(Mandatory)]
        [string]$BuildDir,
        [Parameter(Mandatory)]
        [string]$InstallPrefix,
        [string]$Generator = 'Ninja',
        [string]$Platform = '',
        # The alias keeps `-T` unambiguous if another T-prefixed parameter is added.
        [Alias('T')]
        [string]$Toolset = '',
        [string]$BuildType = 'Release',
        [string]$CCompiler = 'clang-cl',
        [string]$CxxCompiler = 'clang-cl',
        [string]$Linker = 'lld-link',
        [string]$Archiver = 'llvm-lib',
        [string[]]$ExtraArgs = @(),
        # A host-tool configure also needs Invoke-WithHostArchLibraryEnvironment; this alone is not enough.
        [string]$TargetArch = '',
        # A HIP consumer (find_package(hip) from TheRock) opts out of the rocm-lane prefix isolation.
        [switch]$AllowRocmPrefix,
        [switch]$SkipOnFailure,
        # Configures twice: CMake 4.4's Ninja generator writes `\` paths on a tree's first configure and `/` on every later one.
        [switch]$Settle
    )

    New-Item -Path $BuildDir -ItemType Directory -Force | Out-Null
    New-Item -Path $InstallPrefix -ItemType Directory -Force | Out-Null

    $cmakeArgs = @(Get-SourceCmakeBaseArgs -SourceDir $SourceDir -BuildDir $BuildDir -InstallPrefix $InstallPrefix `
        -Generator $Generator -Platform $Platform -Toolset $Toolset -BuildType $BuildType -CCompiler $CCompiler `
        -CxxCompiler $CxxCompiler -Linker $Linker -Archiver $Archiver)
    $cmakeArgs += @(Get-SourceCmakeLauncherArgs)
    $cmakeArgs += @(Get-SourceCmakeTargetArgs -TargetArch $TargetArch -AllowRocmPrefix:$AllowRocmPrefix)
    $cmakeArgs += @(Get-SourceCmakeIsaArgs -TargetArch $TargetArch -CCompiler $CCompiler -CxxCompiler $CxxCompiler)
    if ($ExtraArgs.Count -gt 0) { $cmakeArgs += $ExtraArgs }

    Write-Host "CMake configure: $($cmakeArgs -join ' ')"
    & cmake @cmakeArgs
    # A tree re-configured later (a cp3XYt twin) would otherwise recompile everything for the changed spelling (measured 2026-10-07).
    if ($LASTEXITCODE -eq 0 -and $Settle) {
        Write-Host 'CMake configure again (-Settle): a re-configure keeps these command lines'
        & cmake @cmakeArgs
    }
    if ($LASTEXITCODE -ne 0) {
        if ($SkipOnFailure) {
            Write-Warning "CMake configuration failed - skipped"
            return $false
        }
        throw "CMake configuration failed"
    }
    Assert-CmakeArgsConsumed -BuildDir $BuildDir -PassedArgs $ExtraArgs
    return $true
}

function Invoke-CmakeConfigureLogged {
    # The configure teed into a log on the persistent mount, which outlives a failed solve; returns the log's path.
    param([Parameter(Mandatory)][string]$LogName, [Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$InstallPrefix, [string]$BuildType = 'Release', [string[]]$ExtraArgs = @())
    $log = Get-PersistentBuildLogPath -Name $LogName -FallbackDir (Split-Path -Parent $BuildDir)
    Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $BuildDir -InstallPrefix $InstallPrefix -BuildType $BuildType -ExtraArgs $ExtraArgs 2>&1 |
        Tee-Object -FilePath $log | Out-Host
    return $log
}

function Assert-CmakeArgsConsumed {
    # CMake caches an undeclared -DNAME= as UNINITIALIZED but a typed -DNAME:BOOL= as declared: pass feature flags untyped.
    param(
        [Parameter(Mandatory)][string]$BuildDir,
        [string[]]$PassedArgs = @()
    )
    $cache = Join-Path $BuildDir 'CMakeCache.txt'
    if (-not (Test-Path $cache)) { return }
    $names = @($PassedArgs |
        ForEach-Object { if ($_ -match '^-D([A-Za-z0-9_]+)(:[A-Za-z]+)?=') { $matches[1] } } |
        Sort-Object -Unique)
    if ($names.Count -eq 0) { return }
    $text = Get-Content $cache -Raw
    $ignored = @($names | Where-Object { $text -match "(?m)^$([regex]::Escape($_)):UNINITIALIZED=" })
    if ($ignored.Count -gt 0) {
        Write-Warning ("CMake IGNORED $($ignored.Count) caller-supplied variable(s) - the project never " +
            "declares them, so whatever they were meant to enable is OFF: $($ignored -join ', '). " +
            'Either the option name is wrong for this upstream pin, or the feature does not exist there.')
    }
}

# Source-build readers share the same indexed line scan; see docs/windows-builds.md under Shared Windows behavior.
function Find-TextLineIndexes {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines,
        [Parameter(Mandatory)][string]$Pattern
    )
    $indexes = [Collections.Generic.List[int]]::new()
    for ($index = 0; $index -lt $Lines.Count; $index++) {
        if ($Lines[$index] -match $Pattern) { $indexes.Add($index) }
    }
    return $indexes.ToArray()
}

function Get-CmakeCacheEntries {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    foreach ($line in ($Text -split '\r?\n')) {
        if ($line -notmatch '^(?<key>[^/#\s][^=]*?)=(?<value>.*)$') { continue }
        $key = $Matches['key']
        $value = $Matches['value']
        $name = $null
        $type = $null
        if ($key -match '^(?<name>[A-Za-z_][\w.+-]*)(?::(?<type>[A-Za-z_]+))?$') {
            $name = $Matches['name']
            $type = $Matches['type']
        }
        [pscustomobject]@{ Name = $name; Type = $type; Value = $value; Line = $line }
    }
}

# Test-SccacheRemoteConfigured lives in WindowsScripts.Shared.psm1 and is re-exported here.

function Write-SccacheStats {
    # -RequireRemote: without a remote backend a stats query would spawn a local server.
    param([string]$Label = 'build')
    $lines = Get-SccacheStatsText -RequireRemote
    if ($null -eq $lines) { return }
    Write-Host "`n=== sccache stats ($Label) ==="
    $lines | ForEach-Object { Write-Host $_ }
}

function Enter-VsDevCmdEnvironment {
    # -HostArch stays amd64: no arm64 Windows base image exists.
    param(
        [string]$Arch = '',
        [string]$HostArch = 'amd64',
        [string]$VsDevCmdPath = ''
    )

    if ([string]::IsNullOrWhiteSpace($Arch)) { $Arch = Get-VsDevCmdArch }

    if ([string]::IsNullOrWhiteSpace($VsDevCmdPath)) {
        $vsPath = Get-VisualStudioInstallPath
        $VsDevCmdPath = Join-Path $vsPath 'Common7\Tools\VsDevCmd.bat'
    }
    if (-not (Test-Path $VsDevCmdPath)) { throw "VsDevCmd.bat not found at: $VsDevCmdPath" }

    # VsDevCmd can print an error banner and still exit 0, so a sentinel variable is checked too.
    $vsDevOut = @(cmd /c """$VsDevCmdPath"" -arch=$Arch -host_arch=$HostArch && set" 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $tail = ($vsDevOut | Select-Object -Last 10) -join [Environment]::NewLine
        throw "VsDevCmd.bat failed (exit $LASTEXITCODE): $tail"
    }
    $applied = 0
    foreach ($line in $vsDevOut) {
        if ($line -match '^(.*?)=(.*)$') {
            Set-Item -Path "Env:$($Matches[1])" -Value $Matches[2] -ErrorAction SilentlyContinue
            $applied++
        }
    }
    if ($applied -eq 0 -or [string]::IsNullOrWhiteSpace($env:VCToolsInstallDir)) {
        $tail = ($vsDevOut | Select-Object -Last 10) -join [Environment]::NewLine
        throw "VsDevCmd.bat produced no usable environment (parsed $applied vars, VCToolsInstallDir unset): $tail"
    }
}

function Invoke-WithHostArchLibraryEnvironment {
    # lld-link reads only LIB and a second VsDevCmd appends to it, so a host-tool pass swaps the lib dirs.
    param([Parameter(Mandatory)][scriptblock]$ScriptBlock)
    $hostDir   = (Get-WindowsTargetArchInfo -Arch (Get-WindowsHostArch)).MsvcTargetLibDir
    $targetDir = (Get-WindowsTargetArchInfo).MsvcTargetLibDir
    if ($hostDir -eq $targetDir) { return (& $ScriptBlock) }
    $environment = @{}
    foreach ($name in 'LIB', 'LIBPATH') {
        $value = [Environment]::GetEnvironmentVariable($name, 'Process')
        $environment[$name] = if ([string]::IsNullOrWhiteSpace($value)) { $value } else {
            @($value -split ';' | ForEach-Object { $_ -replace "\\$targetDir(\\|$)", "\$hostDir`$1" }) -join ';'
        }
    }
    Invoke-WithProcessEnvironment -Environment $environment -ScriptBlock {
        Write-Host "Host-arch library environment: LIB/LIBPATH \$targetDir -> \$hostDir for the duration of the host-tool pass"
        & $ScriptBlock
    }.GetNewClosure()
}

function Get-MsvcToolsRoot {
    # @() is load-bearing: with one toolset the flattened return is a string and [0] its first letter.
    return @(Get-MsvcToolsRoots)[0]
}

function Resolve-LlvmToolPath {
    param([Parameter(Mandatory)][string]$Name)
    $toolPath = (Get-Command $Name -ErrorAction SilentlyContinue).Source
    if (-not $toolPath) { $toolPath = (Get-Command "$Name.exe" -ErrorAction SilentlyContinue).Source }
    return $toolPath
}

function Resolve-LlvmArchiver {
    return Resolve-LlvmToolPath -Name 'llvm-lib'
}

function Copy-SourceBuildFileIfAbsent {
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$DestinationPath
    )
    if ((Test-Path $SourcePath) -and -not (Test-Path $DestinationPath)) {
        Copy-Item $SourcePath $DestinationPath -Force
        return $true
    }
    return $false
}

function Copy-CpythonPyConfigHeader {
    param(
        [string]$CpythonDir = ''
    )
    if ([string]::IsNullOrWhiteSpace($CpythonDir)) { $CpythonDir = Join-Path $env:TEMP_DIR 'cpython' }
    $src = Join-Path $CpythonDir 'PC\pyconfig.h'
    $dst = Join-Path $CpythonDir 'Include\pyconfig.h'
    if (Copy-SourceBuildFileIfAbsent -SourcePath $src -DestinationPath $dst) {
        Write-Host "Copied pyconfig.h to Include/ (from $src)"
    }
}

function Select-CpythonImportLib {
    # The GIL and free-threaded builds each link only their own pythonXY[t].lib; python3[t].lib is the stable-ABI stub.
    param(
        [Parameter(Mandatory)][string]$LibDir,
        [switch]$FreeThreaded
    )
    $pattern = if ($FreeThreaded) { '^python3\d+t\.lib$' } else { '^python3\d+\.lib$' }
    return Get-ChildItem -LiteralPath $LibDir -Filter 'python3*.lib' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $pattern } | Sort-Object Name | Select-Object -First 1
}

function Get-CpythonFreeThreadedRoot {
    # The image's free-threaded install; PYTHON_FREETHREADED_BIN is the Dockerfile.toolchain-builder ENV that puts it on PATH.
    if ($env:PYTHON_FREETHREADED_BIN) { return $env:PYTHON_FREETHREADED_BIN }
    return 'C:\python-freethreaded'
}

function Get-CpythonFreeThreadedExeName {
    # PC\layout names the free-threaded entry point python<X.Y>t.exe and ships no python.exe beside it.
    param([string]$Version = $env:PYTHON_VERSION)
    if ([string]::IsNullOrWhiteSpace($Version)) { $Version = (Get-PinnedPythonVersion).Version }
    return 'python{0}t.exe' -f ((@($Version -split '\.') | Select-Object -First 2) -join '.')
}

function Get-CpythonFreeThreadedBuildDir {
    # Py_OutDir of the free-threaded build without -Arch; with it, that arch's binaries, in <arch>t where python.props says so (3.15+).
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [string]$Arch = ''
    )
    $root = Join-Path $SourceDir 'PCbuild\freethreaded'
    if ([string]::IsNullOrWhiteSpace($Arch)) { return $root }
    $leaf = Get-CpythonOutputDir -Arch $Arch
    $props = Join-Path $SourceDir 'PCbuild\python.props'
    if ((Test-Path -LiteralPath $props -PathType Leaf) -and [IO.File]::ReadAllText($props) -match '<BuildPath64t\b') { $leaf += 't' }
    return Join-Path $root $leaf
}

function Get-CpythonPcbuildArguments {
    <#
    .SYNOPSIS
        PCbuild\build.bat's arguments, MSBuild properties last; -FreeThreaded adds --disable-gil and its own output and object trees.
    .DESCRIPTION
        The free-threaded binaries land outside PCbuild\<arch>, so the GIL tree on PATH never carries a python3XYt.exe whose
        site-packages it would share.
    #>
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [string]$Platform = 'x64',
        [switch]$FreeThreaded,
        [string[]]$ExtraArguments = @()
    )
    $argv = @('-e', '-p', $Platform, '-c', 'Release')
    if ($FreeThreaded) {
        # Quoted, or cmd splits /p:Name=Value at the '='; no trailing backslash, which would escape the closing quote.
        $argv += @('--disable-gil',
            ('"/p:Py_OutDir={0}"' -f (Get-CpythonFreeThreadedBuildDir -SourceDir $SourceDir)),
            ('"/p:Py_IntDir={0}"' -f (Join-Path $SourceDir 'PCbuild\obj\freethreaded')))
    }
    return @($argv + $ExtraArguments)
}

function Invoke-CpythonPcbuild {
    # Through cmd, which keeps the quoted /p: arguments whole; logs the build's wall time.
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [string]$Platform = 'x64',
        [switch]$FreeThreaded,
        [string[]]$ExtraArguments = @()
    )
    $buildArgs = Get-CpythonPcbuildArguments -SourceDir $SourceDir -Platform $Platform -FreeThreaded:$FreeThreaded -ExtraArguments $ExtraArguments
    $kind = if ($FreeThreaded) { 'free-threaded' } else { 'GIL' }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    # The ClangCL toolset otherwise compiles and links with VS's own LLVM, not the image's pinned one.
    $llvm = Get-ClangClToolsetEnvironment -Label 'CPython'
    Write-Host "$kind CPython build: ClangCL toolset on $($llvm.LLVMInstallDir) (LLVM $($llvm.LLVMToolsVersion))"
    Invoke-WithProcessEnvironment -Environment $llvm -ScriptBlock { & cmd /c "cd /d $SourceDir && PCbuild\build.bat $($buildArgs -join ' ')" | Out-Host }
    if ($LASTEXITCODE -ne 0) { throw "CPython build.bat ($kind, -p $Platform) failed (exit $LASTEXITCODE)" }
    Write-Host ('{0} CPython build (-p {1}): {2:N0}s' -f $kind, $Platform, $clock.Elapsed.TotalSeconds)
}

function Install-CpythonFreeThreadedLayout {
    <#
    .SYNOPSIS
        Lays the free-threaded build of -SourceDir out as an install at -Destination with CPython's own PC\layout.
    .DESCRIPTION
        Its own prefix, so the GIL tree's later site-packages (pip, cpXY wheels, the platform shim) never reaches the
        free-threaded interpreter. -LayoutPython runs PC\layout, which refuses a source tree of another version than its own.
    #>
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$LayoutPython,
        [string]$Arch = 'amd64'
    )
    $buildDir = Get-CpythonFreeThreadedBuildDir -SourceDir $SourceDir -Arch $Arch
    $layout = Join-Path $SourceDir 'PC\layout'
    foreach ($required in @($LayoutPython, (Join-Path $layout 'main.py'), $buildDir)) {
        if (-not (Test-Path -LiteralPath $required)) { throw "Free-threaded CPython layout: $required is missing" }
    }
    # PC\layout copies Lib as it finds it, so a package here would be a GIL-built one inside the free-threaded install.
    $installed = @(Get-ChildItem -LiteralPath (Join-Path $SourceDir 'Lib\site-packages') -Force -ErrorAction SilentlyContinue |
            Where-Object Name -ne 'README.txt' | ForEach-Object Name)
    if ($installed.Count -gt 0) {
        throw "Free-threaded CPython layout: $SourceDir\Lib\site-packages already holds $($installed -join ', '); lay out before the GIL tree gets packages"
    }
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Recurse -Force }
    & $LayoutPython $layout --source $SourceDir --build $buildDir --temp (Join-Path $SourceDir 'PCbuild\obj\layout-freethreaded') `
        --copy $Destination --include-freethreaded --include-dev --include-venv --include-stable | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Free-threaded CPython layout: PC\layout exited $LASTEXITCODE" }
    if (Test-Path -LiteralPath (Join-Path $Destination 'python.exe')) {
        throw "Free-threaded CPython layout: $Destination\python.exe exists, so a GIL request could resolve to the free-threaded build"
    }
    if (-not (Select-CpythonImportLib -LibDir (Join-Path $Destination 'libs') -FreeThreaded)) {
        throw "Free-threaded CPython layout: no python3XYt.lib in $Destination\libs, so no extension could link against it"
    }
    return $Destination
}

function Install-CpythonInTreeImportLib {
    <#
    .SYNOPSIS
        Copies the in-tree GIL build's python3XY.lib and python3.lib into -SourceDir\libs and returns that directory.
    .DESCRIPTION
        setuptools links an extension against sys.base_exec_prefix\libs; its PCbuild\<arch> entry follows a venv's prefix,
        so without this every sdist with a C extension fails to link in a venv of the image's Python (CON93).
    #>
    param([Parameter(Mandatory)][string]$SourceDir, [string]$Arch = 'amd64')
    $buildDir = Join-Path $SourceDir "PCbuild\$(Get-CpythonOutputDir -Arch $Arch)"
    $gilLib = Select-CpythonImportLib -LibDir $buildDir
    $stableLib = Join-Path $buildDir 'python3.lib'
    if (-not $gilLib -or -not (Test-Path -LiteralPath $stableLib -PathType Leaf)) {
        throw "CPython import libs: $buildDir lacks python3XY.lib or python3.lib, so no extension could link against the in-tree build"
    }
    $libs = Join-Path $SourceDir 'libs'
    New-Item -ItemType Directory -Force -Path $libs | Out-Null
    Copy-Item -LiteralPath $gilLib.FullName, $stableLib -Destination $libs -Force
    Write-Host "CPython import libs: $($gilLib.Name), python3.lib -> $libs"
    return $libs
}

function Assert-CpythonInterpreter {
    <#
    .SYNOPSIS
        Throws unless -Exe starts, imports its stdlib extensions, keeps the -ArchMarker and has the GIL state -FreeThreaded names.
    #>
    param(
        [Parameter(Mandatory)][string]$Exe,
        [switch]$FreeThreaded,
        [string]$ExpectedVersion = '',
        [string]$ArchMarker = 'AMD64'
    )
    if (-not (Test-Path -LiteralPath $Exe)) { throw "CPython interpreter missing: $Exe" }
    $kind = if ($FreeThreaded) { 'free-threaded' } else { 'GIL' }
    # -I keeps PYTHON_GIL and user site-packages out of the answer; single quotes only inside the code.
    $code = 'import sys, sysconfig, ssl, sqlite3, zlib, ctypes, bz2, lzma, hashlib, socket; ' +
        "print(sys.version.split()[0], sys._is_gil_enabled(), sysconfig.get_config_var('Py_GIL_DISABLED'), '$ArchMarker' in sys.version)"
    $out = @(& $Exe -I -c $code 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
    if ($LASTEXITCODE -ne 0) { throw "$Exe failed to start or to import its stdlib extensions (exit $LASTEXITCODE): $($out -join ' | ')" }
    $fields = @("$($out | Select-Object -Last 1)" -split '\s+')
    if ($fields.Count -ne 4) { throw "$Exe printed '$($out -join ' | ')', not its version, GIL state, Py_GIL_DISABLED and arch marker" }
    if ($ExpectedVersion -and $fields[0] -ne $ExpectedVersion) { throw "$Exe is CPython $($fields[0]), not the pinned $ExpectedVersion" }
    # sys._is_gil_enabled() and Py_GIL_DISABLED, as printed.
    $gilState = $fields[1..2] -join ' '
    if ($gilState -ne $(if ($FreeThreaded) { 'False 1' } else { 'True 0' })) {
        throw "$Exe is not a $kind build: sys._is_gil_enabled() and Py_GIL_DISABLED print '$gilState'"
    }
    # sysconfig.get_platform() reads the architecture out of sys.version; without it uv and pip resolve win32 wheels.
    if ($fields[3] -ne 'True') { throw "$Exe's sys.version lost '$ArchMarker': $($out -join ' | ')" }
    Write-Host "CPython $($fields[0]) ($kind) verified: $Exe"
}

function Assert-CpythonTargetExeMachine {
    param([string]$BuildDir, [string]$ExeName, [string]$Arch, [string]$Label)
    $tgtExe = Join-Path $BuildDir $ExeName
    # The target interpreter cannot run on the build host, so its PE header is the first arch proof.
    $machine = Get-PeFileMachine -Path $tgtExe
    $wantMachine = Get-PeMachineType -Arch $Arch
    if ($machine -ne $wantMachine) {
        throw ('{0}: {1} machine is 0x{2:X4}, expected 0x{3:X4} -- the {4} platform build produced a host-arch binary (PreferredToolArchitecture / toolset resolution went wrong)' -f $Label, $ExeName, $machine, $wantMachine, $Arch)
    }
    Write-Host ('{0}: {1} PE machine 0x{2:X4} verified' -f $Label, $ExeName, $machine)
    return $wantMachine
}

function Copy-CpythonTargetExecutables {
    param([string]$BuildDir, [string]$Root, [string]$ExeName, [switch]$FreeThreaded, [string]$Label)
    # The arch gate scans this python.org-style install root.
    foreach ($d in @($Root, "$Root\DLLs", "$Root\libs", "$Root\include")) { New-Item -Path $d -ItemType Directory -Force | Out-Null }
    Copy-Item "$BuildDir\python*.exe" $Root -Force
    Copy-Item "$BuildDir\python*.dll" $Root -Force
    Copy-Item "$BuildDir\*.pyd" "$Root\DLLs" -Force -ErrorAction SilentlyContinue
    Get-ChildItem $BuildDir -Filter '*.dll' -File | Where-Object { $_.Name -notmatch '^python' } |
        ForEach-Object { Copy-Item $_.FullName "$Root\DLLs" -Force }
    if ($FreeThreaded) {
        # PCbuild may copy each free-threaded exe under a plain name too.
        foreach ($plainName in 'python.exe', 'pythonw.exe') {
            $twinName = $ExeName -replace '^python', ($plainName -replace '\.exe$', '')
            $plain = Join-Path $Root $plainName
            $twin = Join-Path $Root $twinName
            if ((Test-Path -LiteralPath $plain) -and (Test-Path -LiteralPath $twin) -and
                ((Get-FileHash -LiteralPath $plain).Hash -eq (Get-FileHash -LiteralPath $twin).Hash)) {
                Remove-Item -LiteralPath $plain -Force
                Write-Host "${Label}: dropped $plainName, the byte-identical twin of $twinName"
            }
        }
    }
    if ($FreeThreaded -and (Test-Path (Join-Path $Root 'python.exe'))) {
        throw "${Label}: $Root\python.exe exists, so a GIL request could resolve to the free-threaded build"
    }
}

function Repair-CpythonTargetPeFiles {
    param([string]$Root, [string]$RedistDir, [uint16]$WantMachine, [string]$Arch, [string]$Label)
    # MSBuild can place host-arch CRT DLLs in the target output.
    foreach ($staged in (Get-ChildItem -Path $Root -Recurse -Include '*.dll', '*.exe', '*.pyd' -File)) {
        $m = Get-PeFileMachine -Path $staged.FullName
        if ($m -eq $WantMachine) { continue }
        $replacement = if ($RedistDir) { Join-Path $RedistDir $staged.Name } else { $null }
        if ($replacement -and (Test-Path $replacement) -and ((Get-PeFileMachine -Path $replacement) -eq $WantMachine)) {
            Copy-Item $replacement $staged.FullName -Force
            Write-Host ('{0}: replaced host-arch {1} (0x{2:X4}) with the VS {3} redist copy' -f $Label, $staged.Name, $m, $Arch)
        } elseif ($staged.Name -ieq 'vcruntime140_1.dll' -and (Test-Path (Join-Path $staged.DirectoryName 'vcruntime140.dll')) -and ((Get-PeFileMachine -Path (Join-Path $staged.DirectoryName 'vcruntime140.dll')) -eq $WantMachine)) {
            # vcruntime140_1.dll has no ARM64 edition; see docs/windows-cross-builds.md § The target CPython is built from source.
            Remove-Item $staged.FullName -Force
            Write-Host ('{0}: dropped {1} (0x{2:X4}) -- no {3} edition of this DLL exists; vcruntime140.dll (target-arch) carries its role' -f $Label, $staged.Name, $m, $Arch)
        } else {
            throw ('{0}: staged {1} is machine 0x{2:X4}, expected 0x{3:X4}, and no {4} redist replacement was found -- refusing to ship a host-arch binary in the bundle' -f $Label, $staged.FullName, $m, $WantMachine, $Arch)
        }
    }
}

function Install-CpythonTargetStdlib {
    param([string]$BuildDir, [string]$SourceDir, [string]$Root, [object]$TargetLib,
        [switch]$FreeThreaded, [uint16]$WantMachine, [string]$Label)
    Copy-Item $TargetLib.FullName "$Root\libs" -Force
    if ($FreeThreaded) {
        # IREE's cross twin requires the stable-ABI import library beside the versioned one.
        $stableLib = Join-Path $BuildDir 'python3t.lib'
        if (-not (Test-Path -LiteralPath $stableLib)) { throw "${Label}: no python3t.lib stable-ABI import library in $BuildDir" }
        Copy-Item -LiteralPath $stableLib "$Root\libs" -Force
    }
    # PC\pyconfig.h selects the architecture through compiler macros.
    Copy-Item "$SourceDir\Include\*" "$Root\include" -Recurse -Force
    Copy-Item "$SourceDir\PC\pyconfig.h" "$Root\include" -Force
    Copy-Item "$SourceDir\Lib" "$Root\Lib" -Recurse -Force
    $sitePackages = Join-Path $Root 'Lib\site-packages'
    if (Test-Path $sitePackages) { Get-ChildItem -LiteralPath $sitePackages -Force | Remove-Item -Recurse -Force }
    New-Item -Path $sitePackages -ItemType Directory -Force | Out-Null
    if ($FreeThreaded) {
        # Without a python.exe, uv venv needs these launchers at PC\layout's path.
        $venvScripts = New-Item -Path (Join-Path $Root 'Lib\venv\scripts\nt') -ItemType Directory -Force
        foreach ($launcher in 'venvlaunchert.exe', 'venvwlaunchert.exe') {
            $src = Join-Path $BuildDir $launcher
            if (-not (Test-Path $src)) { throw "${Label}: $src was not produced, so neither uv nor venv could make an environment from this tree" }
            if ((Get-PeFileMachine -Path $src) -ne $WantMachine) { throw "${Label}: $src is not target-arch -- refusing to stage it" }
            Copy-Item $src $venvScripts.FullName -Force
        }
    }
    return $sitePackages
}

function Copy-CpythonTargetCrt {
    param([string]$Root, [string]$RedistDir, [string]$BundleBin, [uint16]$WantMachine,
        [string]$ExeName, [string]$Arch, [string]$Label)
    # DLLs\ is a Python search path the Windows loader never sees (0xC0000135).
    $crtNames = @('vcruntime140.dll', 'vcruntime140_threads.dll', 'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll', 'msvcp140_atomic_wait.dll', 'msvcp140_codecvt_ids.dll', 'concrt140.dll', 'vccorlib140.dll')
    if ($BundleBin) { New-Item -Path $BundleBin -ItemType Directory -Force | Out-Null }
    $crtStaged = 0
    foreach ($crt in $crtNames) {
        $src = if (Test-Path (Join-Path "$Root\DLLs" $crt)) { Join-Path "$Root\DLLs" $crt } elseif ($RedistDir -and (Test-Path (Join-Path $RedistDir $crt))) { Join-Path $RedistDir $crt } else { $null }
        if (-not $src) { continue }
        if ((Get-PeFileMachine -Path $src) -ne $WantMachine) { throw "${Label}: CRT candidate $src is not target-arch -- refusing to stage it" }
        Copy-Item $src (Join-Path $Root $crt) -Force
        if ($BundleBin) { Copy-Item $src (Join-Path $BundleBin $crt) -Force }
        $crtStaged++
    }
    if (-not (Test-Path (Join-Path $Root 'vcruntime140.dll'))) {
        throw "${Label}: vcruntime140.dll (target-arch) could not be staged beside $ExeName -- neither the build output nor the VS $Arch redist tree ($RedistDir) had it; the interpreter would not start on a clean device"
    }
    Write-Host "${Label}: staged $crtStaged CRT DLL(s) beside $ExeName$(if ($BundleBin) { " and in $BundleBin" }) (loader-visible; #124)"
}

function Install-CpythonTargetTree {
    <#
    .SYNOPSIS
        Stages one cross-target PCbuild output as a python.org-style tree in -Destination; returns its Root, Exe, Lib and Files.
    .DESCRIPTION
        The target interpreter never runs here, so its PE checks are the only proof; see docs/windows-cross-builds.md
        § The target CPython is built from source (#120 step 1). -FreeThreaded stages the python3.XYt build, without a python.exe.
    #>
    param(
        [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$Arch,
        [switch]$FreeThreaded,
        # VS's <arch>\Microsoft.VC*.CRT, the replacement for host-arch CRT DLLs; empty when the image has none.
        [string]$RedistDir = '',
        # Also receives the CRT, so every bundle DLL finds it; empty stages it beside the exe only.
        [string]$BundleBin = '',
        # Writes the DLL-directory sitecustomize.py credited to this text; empty keeps site-packages empty.
        [string]$ShimWrittenBy = ''
    )
    # A module function does not inherit the calling script's preference.
    $ErrorActionPreference = 'Stop'
    $label = if ($FreeThreaded) { 'Target CPython (free-threaded)' } else { 'Target CPython' }
    $exeName = if ($FreeThreaded) { Get-CpythonFreeThreadedExeName } else { 'python.exe' }
    $tgtExe = Join-Path $BuildDir $exeName
    if (-not (Test-Path $tgtExe)) { throw "${label}: $tgtExe was not produced" }
    $tgtLib = Select-CpythonImportLib -LibDir $BuildDir -FreeThreaded:$FreeThreaded
    if (-not $tgtLib) { throw "${label}: no python3XY$(if ($FreeThreaded) { 't' }).lib import library in $BuildDir" }
    $wantMachine = Assert-CpythonTargetExeMachine -BuildDir $BuildDir -ExeName $exeName -Arch $Arch -Label $label
    Copy-CpythonTargetExecutables -BuildDir $BuildDir -Root $Destination -ExeName $exeName -FreeThreaded:$FreeThreaded -Label $label
    Repair-CpythonTargetPeFiles -Root $Destination -RedistDir $RedistDir -WantMachine $wantMachine -Arch $Arch -Label $label
    $tgtSitePackages = Install-CpythonTargetStdlib -BuildDir $BuildDir -SourceDir $SourceDir -Root $Destination `
        -TargetLib $tgtLib -FreeThreaded:$FreeThreaded -WantMachine $wantMachine -Label $label
    Copy-CpythonTargetCrt -Root $Destination -RedistDir $RedistDir -BundleBin $BundleBin -WantMachine $wantMachine `
        -ExeName $exeName -Arch $Arch -Label $label
    if ($ShimWrittenBy) {
        # The target shim excludes host-only platform and EXT_SUFFIX patches.
        $tgtShim = Write-PythonDllDirectoryShim -SitePackages $tgtSitePackages -OpenCvArchDir (Get-OpenCvArchDir -Arch $Arch) -WrittenBy $ShimWrittenBy
        Write-Host "${label}: wrote the DLL-directory sitecustomize shim for the target interpreter: $tgtShim"
    }
    # The device gets pip offline from ensurepip's bundled wheel.
    $ensurepipWheel = Get-ChildItem -Path (Join-Path $Destination 'Lib\ensurepip\_bundled') -Filter 'pip-*.whl' -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $ensurepipWheel) { throw "${label}: Lib\ensurepip\_bundled\pip-*.whl missing -- the device would have no way to install the staged wheels" }
    Write-Host "${label}: ensurepip bundle present ($($ensurepipWheel.Name)) -- $exeName -m ensurepip works offline on the device"
    $fileCount = @(Get-ChildItem $Destination -Recurse -File).Count
    Write-Host "${label}: staged $fileCount files -> $Destination (interpreter + CRT + import lib + headers + stdlib$(if ($FreeThreaded) { ' + venv launchers' })$(if ($ShimWrittenBy) { ' + shim' }))"
    return [pscustomobject]@{ Root = $Destination; Exe = (Join-Path $Destination $exeName); Lib = (Join-Path $Destination "libs\$($tgtLib.Name)"); Files = $fileCount }
}

function Get-SourceBuildPython {
    # Host-pinned because callers execute .Exe; target link inputs come from Get-TargetBuildPython.
    param(
        [string]$CpythonDir = '',
        # The free-threaded install instead of the in-tree GIL build.
        [switch]$FreeThreaded,
        [string]$FreeThreadedRoot = ''
    )
    if ($FreeThreaded) {
        if ([string]::IsNullOrWhiteSpace($FreeThreadedRoot)) { $FreeThreadedRoot = Get-CpythonFreeThreadedRoot }
        $ftLibDir = Join-Path $FreeThreadedRoot 'libs'
        $ftLib = Select-CpythonImportLib -LibDir $ftLibDir -FreeThreaded
        return @{
            Exe     = Join-Path $FreeThreadedRoot (Get-CpythonFreeThreadedExeName)
            Include = Join-Path $FreeThreadedRoot 'include'
            LibDir  = $ftLibDir
            Lib     = if ($ftLib) { $ftLib.FullName } else { Join-Path $ftLibDir 'python3t.lib' }
        }
    }
    if ([string]::IsNullOrWhiteSpace($CpythonDir)) { $CpythonDir = Join-Path $env:TEMP_DIR 'cpython' }
    $hostOutDir = Get-CpythonOutputDir -Arch (Get-WindowsHostArch)
    $exe = Join-Path $CpythonDir "PCbuild\$hostOutDir\python.exe"
    $include = Join-Path $CpythonDir 'Include'
    $libDir = Join-Path $CpythonDir "PCbuild\$hostOutDir"
    $gilLib = Select-CpythonImportLib -LibDir $libDir
    $lib = if ($gilLib) { $gilLib.FullName } else { Join-Path $libDir 'python3.lib' }
    return @{ Exe = $exe; Include = $include; LibDir = $libDir; Lib = $lib }
}

function Get-TargetBuildPython {
    # Callers must honour .Available: -ResumeFrom can skip Build-TargetCpython.ps1.
    param(
        [string]$CpythonDir = '',
        # The host's free-threaded install runs, the target's python3XYt.lib links (docs/windows-builds.md#the-free-threaded-wheels).
        [switch]$FreeThreaded,
        [string]$TargetFreeThreadedRoot = 'C:\runtime\python-freethreaded'
    )
    if ($FreeThreaded) {
        $ftPy = Get-SourceBuildPython -FreeThreaded
        if (-not (Test-WindowsCrossTarget)) {
            return @{ Exe = $ftPy.Exe; Include = $ftPy.Include; LibDir = $ftPy.LibDir; Lib = $ftPy.Lib; Available = (Test-Path $ftPy.Lib) }
        }
        $tgtLibDir = Join-Path $TargetFreeThreadedRoot 'libs'
        $tgtFtLib = Select-CpythonImportLib -LibDir $tgtLibDir -FreeThreaded
        return @{
            Exe = $ftPy.Exe; Include = $ftPy.Include; LibDir = $tgtLibDir
            Lib = if ($tgtFtLib) { $tgtFtLib.FullName } else { Join-Path $tgtLibDir 'python3t.lib' }
            Available = [bool]$tgtFtLib
        }
    }
    if ([string]::IsNullOrWhiteSpace($CpythonDir)) { $CpythonDir = Join-Path $env:TEMP_DIR 'cpython' }
    $hostPy = Get-SourceBuildPython -CpythonDir $CpythonDir
    if (-not (Test-WindowsCrossTarget)) {
        return @{ Exe = $hostPy.Exe; Include = $hostPy.Include; LibDir = $hostPy.LibDir; Lib = $hostPy.Lib
                  Available = (Test-Path $hostPy.Lib) }
    }
    $tgtOutDir = Join-Path $CpythonDir "PCbuild\$(Get-CpythonOutputDir)"
    $tgtLib = Select-CpythonImportLib -LibDir $tgtOutDir
    return @{
        Exe       = $hostPy.Exe
        Include   = $hostPy.Include
        LibDir    = $tgtOutDir
        Lib       = if ($tgtLib) { $tgtLib.FullName } else { Join-Path $tgtOutDir ('python{0}.lib' -f (Get-PinnedPythonVersion).AbiTag.Substring(2)) }
        Available = [bool]$tgtLib
    }
}

function Initialize-SourceBuildEnvironment {
    param(
        [string]$InstallDir = ''
    )
    # No Set-StrictMode/$ErrorActionPreference: inside a module function they only affect this scope.
    if ([string]::IsNullOrWhiteSpace($InstallDir)) { $InstallDir = 'C:\runtime' }
    # sccache does not create its error log's parent dir, and its server spawns on the first compile.
    if ($env:SCCACHE_ERROR_LOG) {
        $errLogDir = Split-Path $env:SCCACHE_ERROR_LOG -Parent
        if ($errLogDir -and -not (Test-Path $errLogDir)) {
            $null = New-Item -ItemType Directory -Force -Path $errLogDir -ErrorAction SilentlyContinue
        }
    }
    # Keeps Windows Update from dropping an .msu into the image layer.
    Disable-ContainerWindowsUpdate
    return $InstallDir
}

function Resolve-SourceBuildLeafModule {
    param(
        [Parameter(Mandatory)][string]$AssetRoot,
        [Parameter(Mandatory)][string]$Name,
        [string[]]$Directory = @('modules', 'ortmods')
    )
    foreach ($folder in $Directory) {
        $path = Join-Path $AssetRoot $folder $Name
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    throw "$Name is not mounted under $AssetRoot (searched $($Directory -join ', '))"
}

function Initialize-SourceBuildScript {
    # Scripts with work between these two steps call them directly.
    param(
        [string]$InstallDir = '',
        [string]$ScriptRoot = ''
    )
    $resolved = Initialize-SourceBuildEnvironment -InstallDir $InstallDir
    Import-CanonicalVersions -ScriptRoot $ScriptRoot
    return $resolved
}

function Install-PortableZipTool {
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$ZipPath,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Description,
        # Returns the tool's path/item when present, $null/empty otherwise.
        [Parameter(Mandatory)][scriptblock]$Probe,
        [ValidateSet('', 'PK')][string]$ExpectSignature = 'PK',
        [switch]$RemoveArchive,
        [switch]$QuietDownload,
        [string]$FailureMessage = ''
    )
    $found = & $Probe
    if ($found) { return $found }
    if (-not $QuietDownload) { Write-Host "Downloading $Description from $Url" }
    Invoke-DownloadWithRetry -Url $Url -DestinationPath $ZipPath -Description $Description -ExpectSignature $ExpectSignature
    Expand-Archive -Path $ZipPath -DestinationPath $Destination -Force
    if ($RemoveArchive) { Remove-Item $ZipPath -Force -ErrorAction SilentlyContinue }
    $found = & $Probe
    if (-not $found) {
        if ($FailureMessage) { throw $FailureMessage }
        throw "Failed to obtain $Description under $Destination"
    }
    return $found
}

function Install-ProtobufCompiler {
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$WorkDir,
        [AllowEmptyString()][string]$Description = "version-matched protoc v$Version",
        [ValidateSet('', 'PK')][string]$ExpectSignature = 'PK',
        [switch]$RemoveArchive,
        [switch]$QuietDownload,
        [scriptblock]$FailureMessage
    )
    $destination = Join-Path $WorkDir "protoc-$Version"
    $compiler = Join-Path $destination 'bin\protoc.exe'
    $failure = if ($FailureMessage) { & $FailureMessage $compiler } else { '' }
    Install-PortableZipTool -Url "https://github.com/protocolbuffers/protobuf/releases/download/v$Version/protoc-$Version-win64.zip" `
        -ZipPath (Join-Path $WorkDir "protoc-$Version-win64.zip") -Destination $destination -Description $Description `
        -Probe { if (Test-Path $compiler) { $compiler } } -ExpectSignature $ExpectSignature -RemoveArchive:$RemoveArchive `
        -QuietDownload:$QuietDownload -FailureMessage $failure
}

function Install-CpythonPip {
    param(
        [hashtable]$Python = $null
    )
    if (-not $Python) { $Python = Get-SourceBuildPython }
    if (-not (Test-Path $Python.Exe)) { throw "Source-built Python not found at $($Python.Exe)" }
    cmd.exe /c """$($Python.Exe)"" -m pip --version >nul 2>&1"
    if ($LASTEXITCODE -eq 0) { Write-Host 'pip already installed'; return }
    Write-Host 'Bootstrapping pip via get-pip.py...'
    $pipScript = Join-Path $env:TEMP 'get-pip.py'
    Invoke-DownloadWithRetry -Url 'https://bootstrap.pypa.io/get-pip.py' -DestinationPath $pipScript
    cmd.exe /c """$($Python.Exe)"" ""$pipScript"" --quiet 2>&1" | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'get-pip.py failed' }
    Remove-Item $pipScript -Force -ErrorAction SilentlyContinue
}

function Get-PipPin {
    <#
    .SYNOPSIS
        '<name>==<PY_<NAME>_VERSION>' per -Name, from versions.env; throws for a package without a pin, so no build installs a floating version (CON89).
    #>
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string[]]$Name)
    foreach ($n in $Name) {
        $key = 'PY_{0}_VERSION' -f ($n.ToUpperInvariant() -replace '[-.]', '_')
        $v = [Environment]::GetEnvironmentVariable($key)
        if ([string]::IsNullOrWhiteSpace($v)) { throw "$key is not set: refusing a floating pip install of $n (versions.env pins every build-time package)" }
        "$n==$v"
    }
}

function Install-CpythonPipPin {
    <#
    .SYNOPSIS
        pip install --quiet of -Name at their versions.env pins (Get-PipPin), -Option first; -Optional only warns on failure.
    #>
    param([Parameter(Mandatory)][hashtable]$Python, [Parameter(Mandatory)][string[]]$Name, [string[]]$Option = @(), [switch]$Optional)
    Invoke-CpythonPip -Python $Python -Arguments (@('install', '--quiet') + $Option + @(Get-PipPin -Name $Name)) -Optional:$Optional
}

function Invoke-CpythonPip {
    param(
        [Parameter(Mandatory)][hashtable]$Python,
        [Parameter(Mandatory)][string[]]$Arguments,
        [switch]$Optional
    )
    if (-not (Test-Path $Python.Exe)) { throw "Source-built Python not found at $($Python.Exe)" }
    $argLine = $Arguments -join ' '
    # pip's lines on the output stream would turn a caller's return value into an array.
    cmd.exe /c """$($Python.Exe)"" -m pip $argLine 2>&1" | Out-Host
    $exit = if (Test-Path Variable:\LASTEXITCODE) { $LASTEXITCODE } else { 0 }
    if ($exit -ne 0) {
        $msg = "pip $argLine failed (exit $exit)"
        if ($Optional) { Write-Warning "$msg -- continuing"; return }
        throw $msg
    }
}

function Get-RequiredBuildArtifact {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Filter,
        [switch]$Recurse,
        [int]$MinimumCount = 1,
        [int]$MaximumCount = [int]::MaxValue,
        [Parameter(Mandatory)][scriptblock]$FailureMessage
    )
    $files = @(Get-ChildItem -Path $Root -Filter $Filter -File -Recurse:$Recurse -ErrorAction SilentlyContinue)
    if ($files.Count -lt $MinimumCount -or $files.Count -gt $MaximumCount) { throw (& $FailureMessage $files) }
    return $files
}

function Get-UniqueBuildArtifact {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Filter,
        [string]$Description = $Filter, [string]$Context = '')
    $files = @(Get-RequiredBuildArtifact -Root $Root -Filter $Filter -Recurse -MaximumCount 1 -FailureMessage {
            param($found)
            $prefix = if ($Context) { "${Context}: " } else { '' }
            "${prefix}expected exactly one $Description under $Root, found $($found.Count): $(($found | ForEach-Object Name) -join ', ')"
        })
    return $files[0]
}

function Copy-SourceBuildFileTree {
    param(
        [Parameter(Mandatory)][string]$SourceRoot,
        [Parameter(Mandatory)][string]$DestinationRoot,
        [Parameter(Mandatory)][AllowEmptyCollection()][IO.FileSystemInfo[]]$File
    )
    $source = [IO.Path]::GetFullPath($SourceRoot)
    $copied = 0
    foreach ($item in $File) {
        $relative = [IO.Path]::GetRelativePath($source, $item.FullName)
        if ([IO.Path]::IsPathRooted($relative) -or $relative -match '^\.\.([\\/]|$)') {
            throw "Source file '$($item.FullName)' is outside $SourceRoot"
        }
        $destination = Join-Path $DestinationRoot $relative
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        Copy-Item -LiteralPath $item.FullName -Destination $destination -Force -ErrorAction Stop
        $copied++
    }
    return $copied
}

function Copy-BuildArtifact {
    param(
        [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$InstallDir,
        [Parameter(Mandatory)][object[]]$Map,
        [switch]$Recurse
    )
    foreach ($entry in $Map) {
        $destDir = Join-Path $InstallDir $entry.Dest
        New-Item -Path $destDir -ItemType Directory -Force | Out-Null
        $count = 0
        foreach ($filter in @($entry.Filter)) {
            Get-ChildItem -Path $BuildDir -Filter $filter -Recurse:$Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
                Copy-Item $_.FullName -Destination $destDir -Force -ErrorAction SilentlyContinue
                $count++
            }
        }
        Write-Host ("Staged {0} {1} -> {2}" -f $count, (@($entry.Filter) -join '/'), $destDir)
    }
}

<#
.SYNOPSIS
    Appends per-TU flags to the build.ninja FLAGS lines a selector picks; returns the tagged count.
.DESCRIPTION
    -Select returns the flags for each `build` line, or nothing. Below -Floor the file stays untouched and the
    call throws, because a selector that matches nothing would otherwise succeed silently.
#>
function Get-NinjaFeatureFlag {
    param([Parameter(Mandatory)][string]$Line, [Parameter(Mandatory)][System.Collections.IDictionary]$FeatureMap,
        [Parameter(Mandatory)][string]$TokenPattern)
    foreach ($token in $FeatureMap.Keys) {
        if ($Line -match $TokenPattern.Replace('{0}', [regex]::Escape([string]$token))) {
            $feature = $FeatureMap[$token]
            if ($feature) { return "/clang:-march=armv8.2-a+$feature" }
            return ''
        }
    }
    return ''
}

function Add-NinjaArmFeatureFlags {
    param([Parameter(Mandatory)][string]$NinjaFile, [Parameter(Mandatory)][string]$Label, [Parameter(Mandatory)][int]$Floor,
        [Parameter(Mandatory)][System.Collections.IDictionary]$FeatureMap, [Parameter(Mandatory)][string]$TokenPattern,
        [Parameter(Mandatory)][scriptblock]$Include)
    $featureSelector = Get-Command Get-NinjaFeatureFlag
    Add-NinjaPerTuFlags -NinjaFile $NinjaFile -Label $Label -Floor $Floor -AlreadyTaggedPattern 'armv8\.2-a' -Select {
        param($line)
        if (& $Include $line) { return & $featureSelector -Line $line -FeatureMap $FeatureMap -TokenPattern $TokenPattern }
        return ''
    }.GetNewClosure()
}

function Add-NinjaPerTuFlags {
    param(
        [Parameter(Mandatory)][string]$NinjaFile,
        [Parameter(Mandatory)][scriptblock]$Select,
        [Parameter(Mandatory)][int]$Floor,
        [Parameter(Mandatory)][string]$Label,
        [string]$AlreadyTaggedPattern = ''
    )
    if (-not (Test-Path -LiteralPath $NinjaFile)) { throw "Add-NinjaPerTuFlags ($Label): $NinjaFile not found -- configure did not run?" }
    $lines = @(Get-Content -LiteralPath $NinjaFile)
    $tagged = 0
    $pending = $null
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^build ') {
            $pending = & $Select $line
            if ([string]::IsNullOrWhiteSpace("$pending")) { $pending = $null }
        } elseif ($null -ne $pending -and $line -match '^\s+FLAGS = ') {
            if ($AlreadyTaggedPattern -and $line -match $AlreadyTaggedPattern) { $tagged++ }
            else { $lines[$i] = $line + ' ' + "$pending".Trim(); $tagged++ }
            $pending = $null
        }
    }
    if ($tagged -lt $Floor) {
        throw ("build.ninja: tagged only $tagged $Label TU(s), expected >= $Floor. The ninja layout or filename convention " +
               "changed and the per-TU flags would silently go missing; the file was left untouched ($NinjaFile).")
    }
    Set-Content -LiteralPath $NinjaFile -Value $lines
    Write-Host "build.ninja: per-TU flags on $tagged $Label TU FLAGS line(s) (floor $Floor)"
    return $tagged
}

<#
.SYNOPSIS
    Writes the ABSENT-ON-<ARCH>.txt marker for a component a cross branch cannot build; returns its path.
.DESCRIPTION
    Also creates the empty directories the merge's unconditional COPY expects; the marker ships in the bundle.
#>
function Write-AbsentOnCrossMarker {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Component,
        [Parameter(Mandatory)][string[]]$Reason,
        [string[]]$EnsureDirs = @(),
        [string]$FileName = ''
    )
    if (-not $FileName) { $FileName = "ABSENT-ON-$((Get-WindowsTargetArch).ToUpperInvariant()).txt" }
    foreach ($d in @($Root) + @($EnsureDirs | ForEach-Object { Join-Path $Root $_ })) { New-Item -Path $d -ItemType Directory -Force | Out-Null }
    $marker = Join-Path $Root $FileName
    $body = @("$Component is intentionally ABSENT from the Windows $(Get-WindowsTargetArch) bundle.") + @($Reason) + @('See docs/windows-cross-builds.md.')
    Set-Content -Path $marker -Encoding ASCII -Value $body
    Write-Host "$Component`: named ABSENT for $(Get-WindowsTargetArch) at $marker"
    return $marker
}

function Write-CompilerAbsentMarker {
    <#
    .SYNOPSIS
        Names a cross-built ML compiler ABSENT on arm64; an empty -PythonShipped says the python packages were not built.
    #>
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Component,
        [Parameter(Mandatory)][string]$CompilerReason,
        [Parameter(Mandatory)][string]$Shipped,
        [string]$PythonShipped = ''
    )
    $python = if ($PythonShipped) { $PythonShipped } else { 'The python packages were not built on this pass (no target CPython import lib or -SkipPython).' }
    Write-AbsentOnCrossMarker -Root $Root -Component $Component -FileName 'COMPILER-ABSENT-ON-ARM64.txt' -Reason @($CompilerReason, $python, $Shipped)
}

<#
.SYNOPSIS
    Composes the CMake FindPython hints per prefix: the host interpreter to run, the target import lib to link.
.DESCRIPTION
    Prefixes are not interchangeable: ORT uses Python, GenAI Python and PYTHON, OpenCV PYTHON3 with forward slashes.
#>
function Get-PythonCMakeHintArgs {
    param(
        [Parameter(Mandatory)]$Python,
        [Parameter(Mandatory)][string[]]$Prefix,
        [switch]$ForwardSlash,
        [string]$NumPyIncludeDir = ''
    )
    $fmt = { param($p) if ($ForwardSlash) { "$p" -replace '\\', '/' } else { "$p" } }
    $args_ = @()
    foreach ($p in $Prefix) {
        $args_ += "-D${p}_EXECUTABLE=$(& $fmt $Python.Exe)"
        $args_ += "-D${p}_INCLUDE_DIR=$(& $fmt $Python.Include)"
        $args_ += "-D${p}_LIBRARY=$(& $fmt $Python.Lib)"
    }
    if ($NumPyIncludeDir) { $args_ += "-D$($Prefix[0])_NumPy_INCLUDE_DIR=$(& $fmt $NumPyIncludeDir)" }
    return $args_
}

<#
.SYNOPSIS
    Builds a host-tool tree with the host target and host LIB/LIBPATH; returns the bin dir (-Install) or build dir.
#>
function Invoke-HostToolCmakeBuild {
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$InstallPrefix,
        [string[]]$ExtraArgs = @(),
        [string[]]$Targets = @(),
        [switch]$Install,
        [string]$InstallConfig = 'Release',
        [string]$LogName = 'host-tools-build.log',
        [int]$MemGBPerJob = 2,
        [string]$Label = 'host tools'
    )
    Write-Host "$Label`: native $(Get-WindowsHostArch) configure + build into $BuildDir"
    # `| Out-Host` is load-bearing: the block's output would otherwise leak into the return value.
    Invoke-WithHostArchLibraryEnvironment {
        Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $BuildDir -InstallPrefix $InstallPrefix -ExtraArgs $ExtraArgs -TargetArch (Get-WindowsHostArch) | Out-Null
        $log = Get-PersistentBuildLogPath -Name $LogName -FallbackDir $BuildDir
        Invoke-NinjaBuildWithRetry -BuildDir $BuildDir -RetryJobs 1 -MemGBPerJob $MemGBPerJob -LogFile $log -Targets $Targets -Install:$Install -InstallConfig $InstallConfig
    } | Out-Host
    if ($Install) { return (Join-Path $InstallPrefix 'bin') }
    return $BuildDir
}

<#
.SYNOPSIS
    Extracts and verifies a hand-staged QAIRT ("QNN") SDK zip; returns @{ Home; LibDir; CmakeArgs } or $null.
.DESCRIPTION
    No zip ($null) is the supported default. Throws on two zips, a hash mismatch, a non-SDK zip or a missing
    backend set.
#>
function Get-QnnCommunityZipUrl {
    param([Parameter(Mandatory)][string]$Version)
    "https://softwarecenter.qualcomm.com/api/download/software/sdks/Qualcomm_AI_Runtime_Community/All/$Version/v$Version.zip"
}

<#
.SYNOPSIS
    The pinned "Qualcomm AI Runtime Community" zip in the cache dir, fetched when absent or unverified; $null without a pin or under -Source drop.
#>
function Get-QnnCommunityZip {
    param(
        [string]$Version = '',
        [string]$ExpectedSha256 = '',
        [Parameter(Mandatory)][string]$CacheDir,
        [string]$Source = 'community',
        # <url> <destination> <sha256>: the real fetch is Invoke-DownloadWithRetry; tests hand in a copy.
        [scriptblock]$Fetch = $null
    )
    if ($Source -ne 'community') { Write-Host "QNN: QNN_SDK_SOURCE=$Source -- the pinned Community zip is not fetched"; return $null }
    if (-not $Version) { Write-Host 'QNN: QNN_SDK_VERSION empty -- nothing to fetch'; return $null }
    if (-not "$ExpectedSha256".Trim()) { throw "QNN: QNN_SDK_VERSION=$Version without QNN_SDK_ZIP_SHA256 -- a pin moves with its sha (bump_versions.py spec_qnn_sdk)" }
    $dest = Join-Path $CacheDir "qairt-$Version.zip"
    if ((Test-Path -LiteralPath $dest) -and (Test-FileSha256 -Path $dest -Expected $ExpectedSha256)) {
        Write-Host "QNN: pinned Community zip $Version already in $CacheDir"
        return $dest
    }
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force }
    if (-not $Fetch) {
        $Fetch = { param($Url, $Destination, $Sha) Invoke-DownloadWithRetry -Url $Url -DestinationPath $Destination -ExpectSignature 'PK' -ExpectedSha256 $Sha -Description "QAIRT Community zip $Version" }
    }
    Write-Host "QNN: fetching the pinned Community zip $Version into $CacheDir"
    New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
    & $Fetch (Get-QnnCommunityZipUrl -Version $Version) $dest $ExpectedSha256
    if (-not (Test-Path -LiteralPath $dest)) { throw "QNN: the Community zip $Version was not written to $dest" }
    return $dest
}

<#
.SYNOPSIS
    The staged zip in -DropDir, else the pinned Community zip; verified, extracted and anchored. $null = QNN off.
#>
# The Community-zip settings the RUN's environment provides; a caller (a test) overrides any of them.
function Get-QnnCommunitySetting {
    param([hashtable]$Override = @{})
    $setting = @{
        Version  = "$env:QNN_SDK_VERSION"
        CacheDir = 'C:\qnn-sdk-cache'
        Source   = if ($env:QNN_SDK_SOURCE) { "$env:QNN_SDK_SOURCE" } else { 'community' }
        Fetch    = $null
    }
    foreach ($k in $Override.Keys) { $setting[$k] = $Override[$k] }
    return $setting
}

function Resolve-QnnSdk {
    param(
        [Parameter(Mandatory)][string]$DropDir,
        [string]$ExpectedSha256 = '',
        [string]$ExtractDir = '',
        [string]$Arch = '',
        [hashtable]$Community = @{}
    )
    $zips = @(Get-ChildItem -Path $DropDir -Filter '*.zip' -File -ErrorAction SilentlyContinue)
    if ($zips.Count -gt 1) { throw "QNN: exactly one SDK zip may sit in $DropDir (found $($zips.Count)): $($zips.Name -join ', ')" }
    # The settings hashtable's keys are Get-QnnCommunityZip's parameters, so it splats.
    $community = Get-QnnCommunitySetting -Override $Community
    $zip = if ($zips.Count -eq 1) { $zips[0].FullName } else { Get-QnnCommunityZip @community -ExpectedSha256 $ExpectedSha256 }
    if (-not $zip) { return $null }
    # A mismatch is fatal, an empty pin only warns: Assert-FileSha256 owns that policy.
    Assert-FileSha256 -Path $zip -Expected $ExpectedSha256 -Label 'QNN SDK zip' -PinName 'QNN_SDK_ZIP_SHA256'
    if (-not $ExtractDir) { $ExtractDir = Join-Path $env:TEMP_DIR 'qnn-sdk-extract' }
    if (Test-Path $ExtractDir) { Remove-Item $ExtractDir -Recurse -Force }
    Expand-Archive -Path $zip -DestinationPath $ExtractDir -Force
    $anchor = Get-ChildItem -Path $ExtractDir -Recurse -Filter 'QnnInterface.h' -File | Where-Object { $_.Directory.Name -eq 'QNN' } | Select-Object -First 1
    if (-not $anchor) { throw "QNN: include\QNN\QnnInterface.h not found under the extracted SDK ($ExtractDir) -- not a QAIRT SDK zip?" }
    $home_ = $anchor.Directory.Parent.Parent.FullName
    $libDir = Join-Path $home_ "lib\$(Get-QnnSdkLibDirName -Arch $Arch)"
    if (-not (Test-Path (Join-Path $libDir 'QnnCpu.dll'))) { throw "QNN: $libDir\QnnCpu.dll missing -- the SDK carries no $(Get-QnnSdkLibDirName -Arch $Arch) backend set for this target" }
    # QNN_OP_STFT (API 2.25+) is the canary for an SDK too old for this ORT: QNN goes off instead of failing.
    $opDef = Join-Path $home_ 'include\QNN\QnnOpDef.h'
    if (Test-Path $opDef) {
        $opDefs = Get-Content $opDef -Raw
        if ($opDefs -notmatch 'QNN_OP_STFT') {
            $apiVer = "$([regex]::Match($opDefs, 'QNN_API_VERSION_MAJOR\s+(\d+)').Groups[1].Value).$([regex]::Match($opDefs, 'QNN_API_VERSION_MINOR\s+(\d+)').Groups[1].Value)"
            Write-Warning "QNN: SDK API version $apiVer is too old for this ORT build (QNN_OP_STFT missing) -- QNN EP OFF. Stage a newer QAIRT SDK (2.25+ API) to enable it."
            return $null
        }
    }
    return @{
        Home   = $home_
        LibDir = $libDir
    }
}

<#
.SYNOPSIS
    Stages the QNN backend DLLs and hexagon-v* skel dirs beside the install's DLLs; returns the DLL count.
#>
function Copy-QnnRuntime {
    param(
        [Parameter(Mandatory)]$Sdk,            # Resolve-QnnSdk result
        [Parameter(Mandatory)][string]$OrtInstallDir
    )
    # GenAI, LiteRT, TVM and IREE have no onnxruntime.dll, so fall back to any DLL's directory.
    $ortDll = Get-ChildItem -Path $OrtInstallDir -Recurse -Filter 'onnxruntime.dll' -File | Select-Object -First 1
    if (-not $ortDll) {
        $anyDll = @(Get-ChildItem -Path $OrtInstallDir -Recurse -Filter '*.dll' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
        if (-not $anyDll) {
            $binOut = Join-Path $OrtInstallDir 'bin'
            if (-not (Test-Path $binOut)) { New-Item -Path $binOut -ItemType Directory -Force | Out-Null }
        } else {
            $binOut = $anyDll.DirectoryName
        }
    } else {
        $binOut = $ortDll.DirectoryName
    }
    $staged = @(Get-ChildItem -Path $Sdk.LibDir -Filter '*.dll' -File)
    foreach ($d in $staged) { Copy-Item $d.FullName -Destination $binOut -Force }
    foreach ($skel in @(Get-ChildItem -Path (Join-Path $Sdk.Home 'lib') -Directory -Filter 'hexagon-v*' -ErrorAction SilentlyContinue)) {
        Copy-Item $skel.FullName -Destination (Join-Path $binOut $skel.Name) -Recurse -Force
    }
    Write-Host "QNN: staged $($staged.Count) backend DLL(s) from $($Sdk.LibDir) + hexagon skel dirs to $binOut"
    return $staged.Count
}

function Initialize-FreeThreadedWheelBuild {
    param($Python, [string]$ModuleName, [string]$Distribution, [string]$WorkingDir, [string]$DistDir)
    if (-not ($Python -is [hashtable] -and $Python['FreeThreaded'])) { throw "python wheel ($ModuleName) -FreeThreaded needs New-FreeThreadedBuildPython's interpreter, not $($Python.Exe)" }
    if (-not $Distribution) { throw "python wheel ($ModuleName) -FreeThreaded needs -Distribution, the name the proof looks up" }
    if (-not $DistDir) { $DistDir = Join-Path $WorkingDir 'dist' }
    # A previous GIL wheel in dist would make twin selection ambiguous.
    if (Test-Path -LiteralPath $DistDir) { Get-ChildItem -LiteralPath $DistDir -Filter '*.whl' -File | Remove-Item -Force }
    return $DistDir
}

function Get-PythonWheelCrossPlan {
    param([string]$Arguments, [string]$ModuleName, [switch]$CrossStage, [switch]$FreeThreaded, [switch]$StageOnly)
    if (($CrossStage -or $FreeThreaded) -and (Test-WindowsCrossTarget)) {
        if ($Arguments -match '\bbdist_wheel\b' -and $Arguments -notmatch '--plat-name') { $Arguments = "$Arguments --plat-name $(Get-PythonWheelTag)" }
        if ($CrossStage) {
            $StageOnly = $true
            Write-Host "python wheel ($ModuleName): cross lane -- building for $(Get-PythonWheelTag), staging only (never installed or imported here)"
        }
    }
    return [pscustomobject]@{ Arguments = $Arguments; StageOnly = [bool]$StageOnly }
}

function Invoke-PythonWheelBuild {
    # Through cmd.exe: setup.py logs to stderr, which EAP=Stop would turn into an error.
    param(
        [Parameter(Mandatory)] $Python,           # Get-SourceBuildPython object
        [Parameter(Mandatory)] [string]$WorkingDir,
        [Parameter(Mandatory)] [string]$Arguments, # e.g. 'setup.py bdist_wheel'
        [Parameter(Mandatory)] [string]$ModuleName,
        [string]$DistDir = '',
        [switch]$NoDeps,
        # A cross wheel cannot be imported here, so its PE members are machine-checked instead.
        [switch]$StageOnly,
        # Cross lane: implies -StageOnly and adds `--plat-name`; a no-op on the native lane.
        [switch]$CrossStage,
        # -Python is New-FreeThreadedBuildPython's: the one cp3XYt wheel is gated, proved and stored apart, never installed; `--plat-name` on cross.
        [switch]$FreeThreaded,
        [string]$Distribution = ''
    )
    if ($FreeThreaded) {
        $DistDir = Initialize-FreeThreadedWheelBuild -Python $Python -ModuleName $ModuleName -Distribution $Distribution -WorkingDir $WorkingDir -DistDir $DistDir
    }
    $crossPlan = Get-PythonWheelCrossPlan -Arguments $Arguments -ModuleName $ModuleName -CrossStage:$CrossStage -FreeThreaded:$FreeThreaded -StageOnly:$StageOnly
    $Arguments = $crossPlan.Arguments
    $stageOnlyEffective = $crossPlan.StageOnly
    if (-not $DistDir) { $DistDir = Join-Path $WorkingDir 'dist' }
    Push-Location $WorkingDir
    try {
        # To the host: callers drop or index the output, which hid each failing setup.py's own error (2026-10-15).
        cmd.exe /c """$($Python.Exe)"" $Arguments 2>&1" | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) { throw "python wheel build failed (exit $LASTEXITCODE): $Arguments" }
    } finally { Pop-Location }
    if ($FreeThreaded) {
        $twin = Select-FreeThreadedWheel -Wheels @(Get-ChildItem -LiteralPath $DistDir -Filter '*.whl' -File -ErrorAction SilentlyContinue) -AbiTag (Get-FreeThreadedAbiTag)
        if (-not $twin) { throw "free-threaded: the $Distribution build left a pure wheel, so there is no cp3XYt twin to store" }
        return Save-FreeThreadedWheel -Wheel $twin.FullName -Distribution $Distribution
    }
    if ($stageOnlyEffective) {
        $staged = @(Save-PythonWheel -SourceDir $DistDir -Required)
        foreach ($w in $staged) { Assert-WheelTargetArch -WheelPath $w }
        return $staged[0]
    }
    return Install-StagedPythonWheel -Python $Python -SourceDir $DistDir -ModuleName $ModuleName -NoDeps:$NoDeps
}

function Test-PythonExtensionHostTag {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$TargetTag)
    return $Name -match '\.cp\d+t?-win_(amd64|arm64)\.pyd$' -and $Name -notmatch [regex]::Escape($TargetTag)
}

function Assert-WheelTargetArch {
    # A wheel tagged for the wrong platform installs fine and then fails at import.
    param([Parameter(Mandatory)][string]$WheelPath, [switch]$LldLinked)
    $wantTag = Get-PythonWheelTag
    $wantMachine = Get-PeMachineType
    $name = Split-Path $WheelPath -Leaf
    if ($name -notmatch [regex]::Escape($wantTag)) {
        throw "wheel $name does not carry the target platform tag '$wantTag' -- pass --plat-name $wantTag to bdist_wheel"
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("wheelcheck-" + [guid]::NewGuid().ToString('N'))
    New-Item -Path $tmp -ItemType Directory -Force | Out-Null
    try {
        [System.IO.Compression.ZipFile]::ExtractToDirectory($WheelPath, $tmp)
        $pe = @(Get-ChildItem -Path $tmp -Recurse -File -Include '*.pyd', '*.dll', '*.exe')
        if ($pe.Count -eq 0) { throw "wheel $name contains no native modules at all -- the binding was not built" }
        foreach ($f in $pe) {
            # The target interpreter only loads its own EXT_SUFFIX tag, whatever the PE machine field says.
            if (Test-PythonExtensionHostTag -Name $f.Name -TargetTag $wantTag) {
                throw "wheel ${name}: member $($f.Name) carries a host EXT_SUFFIX tag, expected '$wantTag' -- the target interpreter would never import it (the sitecustomize shim pins EXT_SUFFIX to the target; is it active?)"
            }
            $m = Get-PeFileMachine -Path $f.FullName
            if ($m -ne $wantMachine) {
                throw ('wheel {0}: member {1} is machine 0x{2:X4}, expected 0x{3:X4} -- a host-arch binary inside a {4} wheel' -f $name, $f.Name, $m, $wantMachine, $wantTag)
            }
        }
        if ($LldLinked) { Assert-LldLinkedModule -BuildDir $tmp -Label "wheel $name" -Include '*.pyd', '*.dll', '*.exe' }
        # Names, not just a count: consumers need to know what the wheel embeds.
        $names = @($pe | ForEach-Object { $_.FullName.Substring($tmp.Length).TrimStart('\', '/') } | Sort-Object)
        Write-Host ('Wheel arch check OK: {0} -- {1} native member(s), all 0x{2:X4}: {3}' -f $name, $pe.Count, $wantMachine, (($names | Select-Object -First 60) -join ', ') + $(if ($names.Count -gt 60) { ", ... (+$($names.Count - 60))" } else { '' }))
    } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

function Get-FreeThreadedWheelStore {
    # The cp3XYt twins' own store (image ENV PYTHON_WHEELS_FREE_THREADED, else the older PYTHON_WHEELS_CP314T), apart from PYTHON_WHEELS.
    [OutputType([string])]
    param()
    if ($env:PYTHON_WHEELS_FREE_THREADED) { return $env:PYTHON_WHEELS_FREE_THREADED }
    if ($env:PYTHON_WHEELS_CP314T) { return $env:PYTHON_WHEELS_CP314T }
    return 'C:\runtime\wheels-free-threaded'
}

function Get-FreeThreadedAbiTag {
    # PYTHON_VERSION's free-threaded wheel ABI tag (cpXYt); the pin when -Version is empty.
    [OutputType([string])]
    param([string]$Version = $env:PYTHON_VERSION)
    if ([string]::IsNullOrWhiteSpace($Version)) { return (Get-PinnedPythonVersion).FreeThreadedAbiTag }
    return (Get-FreeThreadedTarget -PythonVersion $Version).AbiTag
}

function Get-FreeThreadedTwinPlan {
    <#
    .SYNOPSIS
        Whether this build makes -Distribution's cp3XYt twin and the one log line why; throws for an unlisted distribution or a missing interpreter.
    #>
    param(
        [Parameter(Mandatory)][string]$Distribution,
        # Get-TargetBuildPython -FreeThreaded's default: Build-TargetCpython.ps1's staged tree.
        [string]$TargetFreeThreadedRoot = 'C:\runtime\python-freethreaded'
    )
    $row = Get-FreeThreadedTwinRow -Distribution $Distribution
    if (-not $row) { throw "free-threaded: $Distribution is not in Get-FreeThreadedTwinTable (linux/scripts/03-media/free-threaded-twins.txt)" }
    $abi = Get-FreeThreadedAbiTag
    $skip = { param([string]$Why) [pscustomobject]@{ Build = $false; Reason = "free-threaded: no $abi twin of ${Distribution}: $Why" } }
    if ($row.Verdict -cne 'twin') { return & $skip "$($row.Verdict), $($row.Evidence)" }
    $cross = Test-WindowsCrossTarget
    # The GIL cross wheels skip a missing target CPython with a log line; its twin follows them.
    if ($cross -and -not (Get-TargetBuildPython).Available) { return & $skip "the $(Get-WindowsTargetArch) cross build has no target CPython, so it builds no GIL wheel either" }
    # The host's free-threaded install runs the build; the target's python3XYt.lib is what the twin links.
    foreach ($need in @((Get-SourceBuildPython -FreeThreaded).Exe, (Get-TargetBuildPython -FreeThreaded -TargetFreeThreadedRoot $TargetFreeThreadedRoot).Lib)) {
        if (-not (Test-Path -LiteralPath $need)) { throw "free-threaded: $Distribution needs a $abi twin, and this image has no $need to build it with" }
    }
    $for = if ($cross) { " for $(Get-PythonWheelTag)" } else { '' }
    return [pscustomobject]@{ Build = $true; Reason = "free-threaded: building the $abi twin of $Distribution$for ($($row.Evidence))" }
}

function Assert-NinjaFreeThreadedDefine {
    # PC\pyconfig.h leaves Py_GIL_DISABLED undefined (3.14 and 3.15.0 alike): compile lines without it build a GIL module. Returns the line count.
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Label)
    $ninja = Join-Path $BuildDir 'build.ninja'
    $hits = @(Select-String -LiteralPath $ninja -Pattern '(^|\s)[-/]DPy_GIL_DISABLED=1(\s|$)')
    if ($hits.Count -eq 0) { throw "free-threaded ${Label}: no line of $ninja defines Py_GIL_DISABLED=1, so its modules would build against the GIL ABI" }
    Write-Host "free-threaded ${Label}: Py_GIL_DISABLED=1 on $($hits.Count) build.ninja line(s)"
    return $hits.Count
}

function New-FreeThreadedBuildPython {
    <#
    .SYNOPSIS
        A uv venv of the free-threaded install holding -Package at -GilPython's versions; Get-SourceBuildPython's shape plus FreeThreaded and Venv.
    .DESCRIPTION
        'name==version' passes as given. Exe is the venv's; Include, LibDir and Lib are Get-TargetBuildPython -FreeThreaded's, so CMake and
        setuptools link the target's python3XYt.lib. On a cross lane the venv's sitecustomize pins EXT_SUFFIX to the target's
        .cp3XYt-<tag>.pyd, as Initialize-PythonPlatformTag does for the GIL build interpreter.
    #>
    param(
        [Parameter(Mandatory)][hashtable]$GilPython,
        [Parameter(Mandatory)][string]$VenvDir,
        [string[]]$Package = @()
    )
    return New-CrossBuildPython -GilPython $GilPython -VenvDir $VenvDir -Package $Package -FreeThreaded
}

function Get-SourceBuildHostPythonExe {
    param([Parameter(Mandatory)][hashtable]$GilPython, [switch]$FreeThreaded)
    if ($FreeThreaded) { return (Get-SourceBuildPython -FreeThreaded).Exe }
    return $GilPython.Exe
}

function New-CrossBuildPython {
    <#
    .SYNOPSIS
        New-FreeThreadedBuildPython's venv, or with no -FreeThreaded its GIL twin: a venv of -GilPython linking Get-TargetBuildPython's library.
    .PARAMETER LibDir
        The target library directory instead of Get-TargetBuildPython's, such as a shipped image's C:
untime\python\libs.
    #>
    param(
        [Parameter(Mandatory)][hashtable]$GilPython,
        [Parameter(Mandatory)][string]$VenvDir,
        [string[]]$Package = @(),
        [switch]$FreeThreaded,
        [string]$LibDir = ''
    )
    $base = Get-SourceBuildHostPythonExe -GilPython $GilPython -FreeThreaded:$FreeThreaded
    $link = Get-TargetBuildPython -FreeThreaded:$FreeThreaded
    if ($LibDir) {
        $lib = Select-CpythonImportLib -LibDir $LibDir -FreeThreaded:$FreeThreaded
        $link = @{ Include = $link.Include; LibDir = $LibDir; Lib = $(if ($lib) { $lib.FullName } else { $LibDir }) }
    }
    $label = if ($FreeThreaded) { 'free-threaded' } else { 'GIL' }
    $requirements = @(foreach ($p in $Package) {
            if ($p -match '[=<>!~]') { $p; continue }
            $ver = "$(& $GilPython.Exe -I -c 'import importlib.metadata as m, sys; print(m.version(sys.argv[1]))' $p 2>$null)".Trim()
            if ($LASTEXITCODE -ne 0 -or -not $ver) { throw "${label}: the GIL build interpreter $($GilPython.Exe) has no $p, so the build venv has no version to match" }
            "$p==$ver"
        })
    [void](Invoke-ShieldedNative -Label "uv venv ($label build)" -CommandLine "uv venv --clear --no-cache --quiet --python ""$base"" ""$VenvDir""")
    $exe = Join-Path $VenvDir 'Scripts\python.exe'
    if ($requirements.Count -gt 0) {
        [void](Invoke-ShieldedNative -Label "uv pip install ($label build)" -CommandLine "uv pip install --no-cache --quiet --python ""$exe"" $($requirements -join ' ')")
    }
    # After the installs, which resolve host wheels: the pin changes EXT_SUFFIX only, get_platform() stays the host's.
    if (Test-WindowsCrossTarget) {
        $shim = Write-PythonDllDirectoryShim -SitePackages (Join-Path $VenvDir 'Lib\site-packages') -OpenCvArchDir (Get-OpenCvArchDir) `
            -CrossExtTag (Get-PythonWheelTag) -WrittenBy 'New-CrossBuildPython (cross build venv)'
        Write-Host "${label}: $shim names this venv's modules for $(Get-PythonWheelTag); they link $($link.Lib)"
    }
    Write-Host "${label}: build venv $VenvDir on $base with $(if ($requirements.Count) { $requirements -join ' ' } else { 'no packages' })"
    return @{ Exe = $exe; Include = $link.Include; LibDir = $link.LibDir; Lib = $link.Lib; FreeThreaded = [bool]$FreeThreaded; Venv = $VenvDir }
}

function Invoke-CrossWheelBuild {
    <#
    .SYNOPSIS
        A cross lane's -AbiTag wheel of -Source, built by -Python against -LibDir and gated statically; the wheel, or $null when the build is pure.
    .DESCRIPTION
        DIST_EXTRA_CONFIG gives every build_ext the target platform and libs, and bdist_wheel the platform
        (docs/python-ci.md § The arm64 cross lane's free-threaded wheel). The gates: a cp3XYt wheel's tags, every module importing
        python3XY[t].dll, every PE member the target's machine. -Python is the build venv, which must pin EXT_SUFFIX to the target.
    #>
    [OutputType([IO.FileInfo])]
    param(
        [Parameter(Mandatory)][string]$Python,
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$LibDir,
        [Parameter(Mandatory)][string]$AbiTag,
        [Parameter(Mandatory)][string]$WorkDir
    )
    $tag = Get-PythonWheelTag
    $cfg = Join-Path $WorkDir 'cross.cfg'
    [IO.File]::WriteAllLines($cfg, [string[]]@('[build_ext]', "plat_name = $($tag -replace '_', '-')", "library_dirs = $LibDir",
            '[bdist_wheel]', "plat_name = $tag"))
    $env:DIST_EXTRA_CONFIG = $cfg
    $dist = Join-Path $WorkDir 'dist'
    & uv build --wheel --no-build-isolation --python $Python --out-dir $dist $Source
    if ($LASTEXITCODE -ne 0) { throw "the $AbiTag $tag build of $Source failed (exit $LASTEXITCODE)" }
    $wheel = Select-FreeThreadedWheel -Wheels @(Get-ChildItem -LiteralPath $dist -Filter '*.whl' -File) -AbiTag $AbiTag
    if (-not $wheel) { return $null }
    $findings = @(if ($AbiTag.EndsWith('t')) { Get-FreeThreadedWheelFinding -Path $wheel.FullName -PlatformTag $tag }) +
        @(Get-FreeThreadedWheelImportFinding -Path $wheel.FullName -AbiTag $AbiTag)
    if ($findings.Count -gt 0) { throw "$($wheel.Name) fails the $AbiTag gates:`n  $($findings -join "`n  ")" }
    # setuptools links with MSVC's link.exe unless the caller put Enable-ClangClSdistShim's link first on PATH.
    Assert-WheelTargetArch -WheelPath $wheel.FullName -LldLinked
    return $wheel
}

function Invoke-FreeThreadedTwinWheel {
    <#
    .SYNOPSIS
        A setup.py or pip-wheel twin: when the plan says so, -Arguments run by a build venv of -Package in -WorkingDir; the stored path, else $null.
    .PARAMETER CleanPath
        Build leftovers of the GIL pass to remove first, such as setup.py's build\.
    #>
    param(
        [Parameter(Mandatory)][hashtable]$GilPython,
        [Parameter(Mandatory)][string]$Distribution,
        [Parameter(Mandatory)][string]$ModuleName,
        [Parameter(Mandatory)][string]$WorkingDir,
        [Parameter(Mandatory)][string]$Arguments,
        [string[]]$Package = @(),
        [string]$DistDir = '',
        [string[]]$CleanPath = @()
    )
    $plan = Get-FreeThreadedTwinPlan -Distribution $Distribution
    Write-Host $plan.Reason
    if (-not $plan.Build) { return $null }
    $venv = Join-Path ([IO.Path]::GetTempPath()) "ft-venv-$Distribution"
    try {
        $ftPy = New-FreeThreadedBuildPython -GilPython $GilPython -VenvDir $venv -Package $Package
        foreach ($stale in $CleanPath) { Remove-Item -LiteralPath $stale -Recurse -Force -ErrorAction SilentlyContinue }
        return Invoke-PythonWheelBuild -Python $ftPy -WorkingDir $WorkingDir -DistDir $DistDir -Arguments $Arguments `
            -ModuleName $ModuleName -FreeThreaded -Distribution $Distribution
    } finally {
        Remove-Item -LiteralPath $venv -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Get-FreeThreadedWheelImportFinding {
    <#
    .SYNOPSIS
        Why -Path's modules are no cp3XYt build: a .pyd importing another Python runtime than python3XYt.dll, or none importing it; none = it passes.
    .DESCRIPTION
        The static half of the proof, for a cross wheel this host cannot load: a module built against the GIL ABI imports pythonXY.dll or python3.dll.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [string]$AbiTag = (Get-FreeThreadedAbiTag))
    $name = [IO.Path]::GetFileName($Path)
    $want = "python$($AbiTag -replace '^cp', '').dll"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('ft-imports-' + [guid]::NewGuid().ToString('N'))
    $hits = 0
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        foreach ($entry in @($zip.Entries | Where-Object { $_.Name -like '*.pyd' })) {
            $file = Join-Path $tmp ([guid]::NewGuid().ToString('N') + '.pyd')
            $null = New-Item -ItemType Directory -Force -Path $tmp
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file)
            $runtimes = @(Get-PeImportNames -Path $file -IncludeDelayLoad | Where-Object { $_ -match '^python\d+t?(_d)?\.dll$' })
            if ($runtimes -contains $want) { $hits++ }
            foreach ($other in @($runtimes | Where-Object { $_ -ne $want })) { "$($entry.FullName) imports $other, not $want" }
        }
    } finally {
        $zip.Dispose()
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($hits -eq 0) { "no module of $name imports $want" }
}

function Save-FreeThreadedWheel {
    <#
    .SYNOPSIS
        Gates -Wheel's cp3XYt tags and imports, proves it alone in a fresh free-threaded venv, then copies it to -Store; returns the stored path.
    .DESCRIPTION
        Nothing unproved is stored; Invoke-FreeThreadedWheelVenvProof registers the image's DLL homes for the proof. A cross
        twin cannot load here, so its PE members are machine-checked instead and Test-Arm64Bundle.ps1 proves it on the device.
    #>
    param(
        [Parameter(Mandatory)][string]$Wheel,
        [Parameter(Mandatory)][string]$Distribution,
        [string]$Store = (Get-FreeThreadedWheelStore),
        [string]$Helper = ''
    )
    $name = Split-Path $Wheel -Leaf
    $findings = @(Get-FreeThreadedWheelFinding -Path $Wheel -PlatformTag (Get-PythonWheelTag))
    if ($findings.Count -gt 0) { throw "free-threaded: $name fails the cp3XYt tag gate:`n  $($findings -join "`n  ")" }
    $findings = @(Get-FreeThreadedWheelImportFinding -Path $Wheel)
    if ($findings.Count -gt 0) { throw "free-threaded: $name fails the cp3XYt import gate:`n  $($findings -join "`n  ")" }
    if (Test-WindowsCrossTarget) {
        Assert-WheelTargetArch -WheelPath $Wheel
        Write-Host "free-threaded: ${name}: tags, imports and PE machine checked; the $(Get-PythonWheelTag) device proves it (Test-Arm64Bundle.ps1)"
    } else {
        $verdict = Invoke-FreeThreadedWheelVenvProof -Interpreter (Get-SourceBuildPython -FreeThreaded).Exe -Wheel $Wheel -Distribution $Distribution `
            -DllDirectory (Get-PythonDllHome -OpenCvArchDir (Get-OpenCvArchDir)) -Helper $Helper
        Write-Host "free-threaded: ${name}: $verdict"
    }
    New-Item -Path $Store -ItemType Directory -Force | Out-Null
    Copy-Item -LiteralPath $Wheel -Destination $Store -Force
    Write-Host "free-threaded: stored $name in $Store"
    return (Join-Path $Store $name)
}

function Get-FreeThreadedStoreFinding {
    <#
    .SYNOPSIS
        Why the twins' store does not mirror -GilStore; none = every twin-verdict GIL wheel has one tag-clean cp3XYt twin of its version.
    .DESCRIPTION
        For a cross lane's merge, where smoke section 20 cannot run; there every twin pairs a GIL wheel. A native image ships
        apache-tvm-ffi's twin alone, so section 20 checks the table's exact set there instead.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Store, [Parameter(Mandatory)][string]$GilStore, [Parameter(Mandatory)][string]$PlatformTag)
    $describe = { param([IO.FileInfo]$Wheel)
        $f = $Wheel.BaseName.Split('-')
        [pscustomobject]@{ Name = $Wheel.Name; Dist = (ConvertTo-PythonDistributionName -Name $f[0]); Version = $f[1]; Abi = $f[-2]; Row = (Get-FreeThreadedTwinRow -Distribution $f[0]) }
    }
    $twins = @(Get-ChildItem -LiteralPath $Store -Filter '*.whl' -File -ErrorAction SilentlyContinue | ForEach-Object { & $describe $_ })
    $gil = @(Get-ChildItem -LiteralPath $GilStore -Filter '*.whl' -File -ErrorAction SilentlyContinue | ForEach-Object { & $describe $_ })
    foreach ($g in @($gil | Where-Object Abi -Match '^cp\d+t$')) { "$($g.Name) is free-threaded and sits in the GIL store $GilStore" }
    foreach ($t in $twins) {
        if (-not $t.Row -or $t.Row.Verdict -cne 'twin') { "$($t.Name) is in $Store, but Get-FreeThreadedTwinTable gives $($t.Dist) no twin" }
        elseif (-not @($gil | Where-Object Dist -CEQ $t.Dist).Count) { "$($t.Name) has no GIL wheel in $GilStore to pair with" }
        Get-FreeThreadedWheelFinding -Path (Join-Path $Store $t.Name) -PlatformTag $PlatformTag
    }
    foreach ($g in @($gil | Where-Object { $_.Abi -notmatch '^cp\d+t$' -and $_.Row -and $_.Row.Verdict -ceq 'twin' })) {
        $mine = @($twins | Where-Object Dist -CEQ $g.Dist)
        if ($mine.Count -eq 0) { "$($g.Name) has no cp3XYt twin in $Store" }
        elseif ($mine.Count -gt 1) { "$($g.Dist) has $($mine.Count) twins in ${Store}: $($mine.Name -join ', ')" }
        elseif ($mine[0].Version -cne $g.Version) { "$($mine[0].Name) is version $($mine[0].Version), its GIL wheel $($g.Name) $($g.Version)" }
    }
}

function Complete-SourceBuild {
    <#
    .SYNOPSIS
        Build-script epilogue: optional cleanup, the banner verbatim (log-watchers grep it), then `exit 0`.
    .DESCRIPTION
        Never returns. The explicit exit matters: pwsh -File otherwise propagates the last native exit code.
    #>
    param(
        [Parameter(Mandatory)][string]$Banner,
        [string]$SourceDir = ''
    )
    if ($SourceDir) { Remove-SourceBuildTree -Path $SourceDir }
    Write-Host $Banner
    exit 0
}

function Remove-SourceBuildTree {
    param(
        [Parameter(Mandatory)]
        [string[]]$Path
    )
    if ($env:KEEP_BUILD_ARTIFACTS -eq '1') {
        Write-Host "KEEP_BUILD_ARTIFACTS=1 - keeping: $($Path -join ', ')"
        # This call must not leak an exit code on any path.
        $global:LASTEXITCODE = 0
        return
    }
    # Daemons holding handles leave pending-delete files that break the BuildKit snapshot finalize.
    Stop-LingeringBuildProcess
    foreach ($p in $Path) {
        if ([string]::IsNullOrWhiteSpace($p) -or -not (Test-Path $p)) { continue }
        if ((Get-Location).Path -like "$p*") { Set-Location (Split-Path $p -Parent) }
        Write-Host "Removing build tree: $p"
        & cmd.exe /c "rd /s /q ""$p""" 2>$null
        if (Test-Path $p) { Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
    # Best-effort cleanup: a failing `rd` must not fail a green stage.
    $global:LASTEXITCODE = 0
}

# Build phases: markers, not scriptblocks, because a function-invoked body would drop every assignment.
function Start-BuildPhase {
    param(
        [Parameter(Mandatory)][string]$Name
    )
    if (-not (Test-Path 'Variable:script:BuildPhaseTable')) { $script:BuildPhaseTable = [System.Collections.Generic.List[object]]::new() }
    $phase = [pscustomobject]@{ Name = $Name; Started = Get-Date; Seconds = $null; Failed = $false }
    $script:BuildPhaseTable.Add($phase)
    Write-Host ""
    Write-Host ("=== PHASE: {0} ({1:HH:mm:ss}) ===" -f $Name, $phase.Started) -ForegroundColor Cyan
    return $phase
}

function Switch-BuildPhase {
    <#
    .SYNOPSIS
        Completes the open phase (if any) and starts a new one; pair with Complete-CurrentBuildPhase in catch/finally.
    #>
    param([Parameter(Mandatory)][string]$Name)
    Complete-CurrentBuildPhase
    $script:CurrentBuildPhase = Start-BuildPhase $Name
}

function Complete-CurrentBuildPhase {
    # A no-op when no phase is open, so catch/finally can call it unconditionally.
    param($ErrorRecord = $null)
    if (-not (Test-Path 'Variable:script:CurrentBuildPhase')) { return }
    if ($null -eq $script:CurrentBuildPhase) { return }
    Complete-BuildPhase $script:CurrentBuildPhase -ErrorRecord $ErrorRecord
    $script:CurrentBuildPhase = $null
}

function Complete-BuildPhase {
    param(
        [Parameter(Mandatory)]$Phase,
        # Marks the phase failed so the chain log names the phase, not just the line.
        $ErrorRecord = $null
    )
    $Phase.Seconds = [math]::Round(((Get-Date) - $Phase.Started).TotalSeconds, 1)
    if ($null -ne $ErrorRecord) {
        $Phase.Failed = $true
        Write-Host ("=== PHASE FAILED: {0} after {1}s - {2} ===" -f $Phase.Name, $Phase.Seconds, $ErrorRecord.Exception.Message) -ForegroundColor Red
    } else {
        Write-Host ("=== PHASE OK: {0} ({1}s) ===" -f $Phase.Name, $Phase.Seconds) -ForegroundColor Cyan
    }
}

function Write-BuildPhaseSummary {
    param([string]$Label = '')
    if (-not (Test-Path 'Variable:script:BuildPhaseTable')) { return }
    Write-Host ""
    Write-Host ("=== phase summary{0} ===" -f $(if ($Label) { " ($Label)" } else { '' }))
    foreach ($p in $script:BuildPhaseTable) {
        $mark = if ($p.Failed) { 'FAIL' } elseif ($null -eq $p.Seconds) { '....' } else { ' ok ' }
        Write-Host ("  [{0}] {1,-38} {2,8}s" -f $mark, $p.Name, $(if ($null -ne $p.Seconds) { $p.Seconds } else { '-' }))
    }
    $script:BuildPhaseTable = [System.Collections.Generic.List[object]]::new()
}

<#
.SYNOPSIS
    Closes the failed phase and emits its caller-labeled summary before the caller rethrows.
#>
function Complete-SourceBuildFailure {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord
    )
    Complete-CurrentBuildPhase -ErrorRecord $ErrorRecord
    Write-BuildPhaseSummary -Label $Label
}

function Get-WarningNoiseSuppressionFlags {
    # One list for every clang-cl CMake build: these five classes bury the genuine warnings.
    return '-Wno-unused-parameter -Wno-documentation-unknown-command -Wno-deprecated-copy -Wno-undef -Wno-missing-field-initializers'
}

function Get-BuildJobCount {
    param(
        [int]$MemGBPerJob = 4
    )
    if ($env:BUILD_JOBS -match '^\d+$') { return [int]$env:BUILD_JOBS }
    $cores = [Environment]::ProcessorCount
    $memGB = 0
    if ($env:MEMORY_LIMIT_GB -match '^\d+$') {
        $memGB = [int]$env:MEMORY_LIMIT_GB
    } elseif ($env:SCCACHE_WEBDAV_ENDPOINT) {
        # A scheduling knob must not be image ENV/ARG (both are cache keys), so the driver publishes it to webdav.
        if (-not (Test-Path 'Variable:script:WebdavMemoryLimitGb')) {
            $script:WebdavMemoryLimitGb = ''
            try {
                $resp = & (Join-Path $env:SystemRoot 'System32\curl.exe') -sf --max-time 5 "$($env:SCCACHE_WEBDAV_ENDPOINT)/preseed/memory-limit-gb.txt" 2>$null
                if ("$resp".Trim() -match '^\d+$') { $script:WebdavMemoryLimitGb = "$resp".Trim() }
            } catch {
                # Fails open: the webdav budget is an optimisation and the CIM branch below takes over.
                Write-Debug ("webdav memory-limit probe failed ({0}) -- falling back to CIM" -f $_.Exception.Message)
            }
            $global:LASTEXITCODE = 0
        }
        if ($script:WebdavMemoryLimitGb -match '^\d+$') { $memGB = [int]$script:WebdavMemoryLimitGb }
    }
    if ($memGB -le 0) {
        try {
            $memGB = [int][Math]::Floor((Get-CimInstance Win32_OperatingSystem).TotalVisibleMemorySize / 1MB)
        } catch { $memGB = 0 }
    }
    if ($memGB -le 0) { return $cores }
    return [Math]::Max(2, [Math]::Min($cores, [int][Math]::Floor($memGB / $MemGBPerJob)))
}

function Start-SccacheStallGuard {
    # A quiet fleet only pre-filters; a timed --show-stats probe confirms the deadlock, and $MarkerPath tells the retry ladder.
    param([int]$SampleSeconds = 60, [string]$MarkerPath = '', [int]$ProbeTimeoutMs = 15000)
    if (-not (Get-Command sccache.exe -ErrorAction SilentlyContinue)) { return $null }
    if (-not (Test-SccacheRemoteConfigured)) { return $null }
    return Start-Job -ScriptBlock {
        $sampleSeconds = $using:SampleSeconds
        $markerPath = $using:MarkerPath
        $probeTimeoutMs = $using:ProbeTimeoutMs
        $sccacheExe = (Get-Command sccache.exe -ErrorAction SilentlyContinue).Source
        $fleet = @('ninja', 'cl', 'clang-cl', 'nvcc', 'cicc', 'ptxas', 'cudafe++', 'link', 'lld-link', 'sccache')
        $prev = -1.0
        while ($true) {
            Start-Sleep -Seconds $sampleSeconds
            $procs = @(Get-Process -Name $fleet -ErrorAction SilentlyContinue)
            $scc = @($procs | Where-Object { $_.ProcessName -eq 'sccache' })
            if ($procs.Count -eq 0 -or $scc.Count -eq 0) { $prev = -1.0; continue }
            $cpu = 0.0
            foreach ($p in $procs) {
                # A process can exit between enumeration and this read.
                try { $cpu += $p.TotalProcessorTime.TotalSeconds } catch { continue }
            }
            $delta = if ($prev -ge 0) { $cpu - $prev } else { -1.0 }
            $prev = $cpu
            if ($delta -lt 0 -or $delta -ge 2.0) { continue }  # pre-filter: fleet is visibly working
            # Touch .Handle before WaitForExit, or a -PassThru process reports a wrong ExitCode.
            $probe = Start-Process -FilePath $sccacheExe -ArgumentList '--show-stats' `
                -WindowStyle Hidden -PassThru -RedirectStandardOutput ([System.IO.Path]::GetTempFileName())
            $null = $probe.Handle
            if ($probe.WaitForExit($probeTimeoutMs)) { continue }  # server answered: healthy idle
            Stop-Process -Id $probe.Id -Force -ErrorAction SilentlyContinue
            $msg = ("sccache server failed to answer --show-stats within {0}s while the fleet sat at {1:N1} CPU-s/{2}s - DEADLOCK confirmed, killing sccache (ninja retry resumes incrementally)" -f ($probeTimeoutMs / 1000), $delta, $sampleSeconds)
            $recorded = $false
            if ($markerPath) {
                try {
                    Add-Content -Path $markerPath -Value ("{0} {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) -ErrorAction Stop
                    $recorded = $true
                } catch { $recorded = $false }
            }
            if (-not $recorded) {
                # A kill must never be invisible, so fall back to the job stream.
                Write-Output ("MARKER WRITE FAILED - " + $msg)
            }
            $scc | Stop-Process -Force -ErrorAction SilentlyContinue
            $prev = -1.0
        }
    }
}

function Stop-SccacheStallGuard {
    param($Guard)
    if (-not $Guard) { return }
    $msgs = @(Receive-Job -Job $Guard -ErrorAction SilentlyContinue)
    Stop-Job -Job $Guard -ErrorAction SilentlyContinue
    Remove-Job -Job $Guard -Force -ErrorAction SilentlyContinue
    foreach ($m in $msgs) { Write-Host "[sccache-stall-guard] $m" -ForegroundColor Yellow }
}

function Get-PersistentBuildLogPath {
    # See docs/windows-build-invariants.md § A build log written inside the build dir dies with the solve
    param(
        [Parameter(Mandatory)][string]$Name,
        # Used when no persistent cache mount is available.
        [Parameter(Mandatory)][string]$FallbackDir
    )
    # Never $env:SCCACHE_DIR: rotating logs through sccache's LRU index made its cache writes fail.
    $logRoot = if ($env:SCCACHE_ERROR_LOG) { Split-Path $env:SCCACHE_ERROR_LOG -Parent } else { '' }
    $logDir = if ($logRoot -and (Test-Path $logRoot)) { $logRoot } else { $FallbackDir }
    $null = New-Item -ItemType Directory -Force -Path $logDir
    $logPath = Join-Path $logDir $Name
    # Copy+Remove, not Move-Item: the cache mount is rename-hostile.
    if (Test-Path $logPath) {
        Copy-Item -Path $logPath -Destination "$logPath.prev" -Force -ErrorAction SilentlyContinue
        Remove-Item -Path $logPath -Force -ErrorAction SilentlyContinue
    }
    return $logPath
}

function Assert-NinjaBuildSucceeded {
    param([int]$ExitCode, [string]$LogFile)
    if ($ExitCode -eq 0) { return }
    if ($LogFile -and (Test-Path $LogFile)) {
        Write-Host "`n=== BUILD FAILED - last 50 lines ==="
        Get-Content $LogFile -Tail 50 | ForEach-Object { Write-Host $_ }
    }
    throw "Build failed (exit $ExitCode)"
}

function Invoke-NinjaInstall {
    param([switch]$Install, [string]$BuildDir, [string]$InstallConfig)
    if (-not $Install) { return }
    Write-Host "Installing..."
    & cmake --install $BuildDir --config $InstallConfig
    if ($LASTEXITCODE -ne 0) { throw "Install failed" }
}

function Invoke-NinjaBuildWithRetry {
    # A guard-kill is not OOM-shaped, so it retries at full -j; only a compile failure drops to -j$RetryJobs once.
    param(
        [Parameter(Mandatory)]
        [string]$BuildDir,
        [int]$RetryJobs = 1,
        [int]$MemGBPerJob = 4,
        [string]$LogFile = '',
        [switch]$Install,
        [string]$InstallConfig = 'Release',
        [int]$StallRetries = 3,
        # Injectable for tests; default lives beside the build dir.
        [string]$StallMarkerPath = '',
        # Explicit ninja targets (default: the whole graph), passed on every retry.
        [string[]]$Targets = @()
    )
    $env:NINJA_STATUS = "[%f/%t] "
    $jobs = Get-BuildJobCount -MemGBPerJob $MemGBPerJob
    $ninjaKeep = if ($env:NINJA_KEEP_GOING -eq '1') { @('-k', '0') } else { @() }
    if (-not $StallMarkerPath) { $StallMarkerPath = Join-Path $BuildDir '.sccache-stall-guard.marker' }
    Remove-Item -Path $StallMarkerPath -Force -ErrorAction SilentlyContinue
    # Reset once here; every invocation below appends.
    if ($LogFile) { Remove-Item -Path $LogFile -Force -ErrorAction SilentlyContinue }

    $invokeNinja = {
        param($jobCount)
        # Truncate before each attempt so kills are attributed to this attempt only.
        Remove-Item -Path $StallMarkerPath -Force -ErrorAction SilentlyContinue
        if ($LogFile) { ninja -j $jobCount @ninjaKeep -C $BuildDir @Targets 2>&1 | Tee-Object -FilePath $LogFile -Append }
        else { ninja -j $jobCount @ninjaKeep -C $BuildDir @Targets 2>&1 }
    }

    Write-Host "Building with ninja -j$jobs..."
    $guard = Start-SccacheStallGuard -MarkerPath $StallMarkerPath
    try {
        & $invokeNinja $jobs
        # Guard-kill retries: full parallelism, bounded, only while this attempt's marker shows a kill.
        for ($attempt = 1; $attempt -le $StallRetries -and $LASTEXITCODE -ne 0; $attempt++) {
            $kills = @(Get-Content $StallMarkerPath -ErrorAction SilentlyContinue)
            if ($kills.Count -eq 0) { break }
            foreach ($k in $kills) { Write-Host "[sccache-stall-guard] $k" -ForegroundColor Yellow }
            Write-Host "ninja -j$jobs failed after $($kills.Count) stall-guard kill(s) this attempt - full-speed retry $attempt/$StallRetries (compiled objects are cache hits)..." -ForegroundColor Yellow
            & $invokeNinja $jobs
        }
        if ($LASTEXITCODE -ne 0 -and $jobs -gt $RetryJobs) {
            # Loud and bounded to one attempt: a repeating downgrade is a crash signature.
            Write-Warning ("#75 JOB-DOWNGRADE: ninja -j$jobs failed (exit $LASTEXITCODE) - ONE bounded incremental retry at -j$RetryJobs. " +
                'If this pattern repeats across runs at ~the same runtime, it is a crash signature (sccache server, OOM killer) - investigate, do not re-run the stage.')
            $incrementalStart = Get-Date
            & $invokeNinja $RetryJobs
            if ($LASTEXITCODE -eq 0) {
                $incMin = [math]::Round(((Get-Date) - $incrementalStart).TotalMinutes, 1)
                Write-Warning "#75 JOB-DOWNGRADE: build completed ONLY via the -j$RetryJobs fallback (+$incMin min serial) - green, but the -j$jobs failure above still needs a root cause."
            }
        }
    } finally {
        Stop-SccacheStallGuard $guard
        if (Test-Path $StallMarkerPath) {
            Get-Content $StallMarkerPath -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "[sccache-stall-guard] $_" -ForegroundColor Yellow }
        }
    }
    Assert-NinjaBuildSucceeded -ExitCode $LASTEXITCODE -LogFile $LogFile
    Invoke-NinjaInstall -Install:$Install -BuildDir $BuildDir -InstallConfig $InstallConfig
}

function Get-SevenZipSkippedLink {
    # An exit 2 made only of 7-Zip's in-tree link refusals; any other error fails the extraction.
    param(
        # 7-Zip prints blank lines.
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Output,
        [Parameter(Mandatory)][int]$ExitCode,
        [Parameter(Mandatory)][string]$Archive
    )
    if ($ExitCode -eq 0) { return }
    $errors = @($Output -match '^ERROR: ')
    $links = @($errors -match '^ERROR: Dangerous link path was ignored : ' | ForEach-Object { ($_ -split ' : ')[1] })
    if ($ExitCode -ne 2 -or $errors.Count -eq 0 -or $links.Count -ne $errors.Count) {
        $why = if ($errors.Count) { $errors } else { $Output | Select-Object -Last 5 }
        throw "7z extraction of '$Archive' failed (exit $ExitCode): $($why -join '; ')"
    }
    return $links
}

function Get-OrtPluginEpCmakeArgs {
    # The ORT C++ API throws, so retain exceptions while aligning warning policy with the chain.
    param([Parameter(Mandatory)][string]$Python)
    $cxx = (@('/EHsc', '/WX-', '/clang:-Wno-invalid-specialization', '/clang:-Wno-unused-value', (Get-WarningNoiseSuppressionFlags)) | Where-Object { $_ }) -join ' '
    $py = $Python -replace '\\', '/'
    return @("-DCMAKE_CXX_FLAGS:STRING=$cxx", '-DCMAKE_COMPILE_WARNING_AS_ERROR=OFF', '-DCMAKE_POLICY_VERSION_MINIMUM:STRING=3.5',
        "-DPython_EXECUTABLE:FILEPATH=$py", "-DPython3_EXECUTABLE:FILEPATH=$py")
}

function Get-OrtChainPrefixFile {
    # A plugin EP stage runs after ORT in the same RUN, so a missing chain file means that stage did not run.
    param([Parameter(Mandatory)][string]$OrtPrefix, [Parameter(Mandatory)][string]$Name)
    $hit = @('bin', 'lib' | ForEach-Object { Join-Path $OrtPrefix "$_\$Name" } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    if ($hit.Count -eq 0) { throw "the chain ORT at $OrtPrefix holds no $Name (Build-OnnxFromSource.ps1 runs first)" }
    return $hit[0]
}

function Save-VerifiedSourceArchive {
    # A pin (Name, Version, Url, Sha256) downloaded, checked and extracted; returns the source root.
    param([Parameter(Mandatory)]$Pin, [Parameter(Mandatory)][string]$Archive, [Parameter(Mandatory)][string]$Destination, [scriptblock]$SkippedLinkResolver)
    # Invoke-DownloadWithRetry reads an empty hash as no check.
    if ("$($Pin.Sha256)" -notmatch '^[0-9A-Fa-f]{64}$') { throw "$($Pin.Name) $($Pin.Version) has no 64-hex SHA256: refusing to fetch it unverified" }
    Invoke-DownloadWithRetry -Url $Pin.Url -DestinationPath $Archive -Description "$($Pin.Name) $($Pin.Version)" -ExpectedSha256 $Pin.Sha256
    $extract = @{ Archive = $Archive; Destination = $Destination; RemoveIntermediateTar = $true }
    if ($SkippedLinkResolver) { $extract['SkippedLinkResolver'] = $SkippedLinkResolver }
    $root = Expand-SourceTarball @extract
    Remove-Item -LiteralPath $Archive -Force
    return $root
}

function Expand-SourceTarball {
    param(
        [Parameter(Mandatory)][string]$Archive,
        [Parameter(Mandatory)][string]$Destination,
        [scriptblock]$SkippedLinkResolver,
        [switch]$RemoveIntermediateTar
    )
    $skipped = @()
    foreach ($pass in 1, 2) {
        $from = if ($pass -eq 1) { $Archive } else { Get-ChildItem -Path $Destination -Filter '*.tar' | Select-Object -First 1 -ExpandProperty FullName }
        if (-not $from) { break }
        $output = @(& 7z x "$from" -o"$Destination" -y -bd 2>&1 | ForEach-Object { "$_" })
        if ($SkippedLinkResolver) {
            $skipped += @(& $SkippedLinkResolver -Output $output -ExitCode $LASTEXITCODE -Archive $from)
        } elseif ($LASTEXITCODE -ne 0) {
            $kind = if ($pass -eq 1) { 'extraction' } else { 'tar extraction' }
            throw "7z $kind of '$from' failed (exit $LASTEXITCODE): $(($output | Select-Object -Last 5) -join '; ')"
        }
        # G2 rejects leftover ORT-named tar files; other callers preserve their existing archive policy.
        if ($pass -eq 2 -and $RemoveIntermediateTar) { Remove-Item -LiteralPath $from -Force }
    }
    if ($skipped.Count) { Write-Warning "7-Zip left $($skipped.Count) in-tree link(s) of $(Split-Path $Archive -Leaf) unextracted: $($skipped -join ', ')" }
    $srcDir = Get-ChildItem -Path $Destination -Directory | Select-Object -First 1 -ExpandProperty FullName
    if (-not $srcDir) { throw "Failed to locate extracted source directory under $Destination" }
    return $srcDir
}

function Initialize-ExtractedGitRepo {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    cmd.exe /c "git -C ""$Path"" init >nul 2>&1"
}

function Import-CanonicalVersions {
    param(
        [string]$ScriptRoot = ''
    )
    if ([string]::IsNullOrWhiteSpace($ScriptRoot)) { $ScriptRoot = Split-Path $PSScriptRoot -Parent }
    $versionsScript = Join-Path $ScriptRoot 'Import-Versions.ps1'
    if (Test-Path $versionsScript) { & $versionsScript }
}

function Get-LlvmArchiverCmakeArg {
    $llvmLib = Resolve-LlvmArchiver
    if ($llvmLib) { return @("-DCMAKE_AR:FILEPATH=$llvmLib") }
    return @()
}

# llvm-ml replaces ml64.exe, the last MSVC tool; unlike the archiver, a missing one throws (see Get-LlvmMasmCmakeArg).
function Resolve-LlvmMasm {
    return Resolve-LlvmToolPath -Name 'llvm-ml'
}
function Get-LlvmMasmCmakeArg {
    # Forward slashes: the value is also expanded inside CMake strings (IREE's custom command).
    $llvmMl = Resolve-LlvmMasm
    if (-not $llvmMl) { throw 'llvm-ml not found on PATH -- the pinned LLVM ships it (bin\llvm-ml.exe); without it the MASM sources would silently fall back to ml64 (#123)' }
    return @("-DCMAKE_ASM_MASM_COMPILER:FILEPATH=$($llvmMl -replace '\\', '/')")
}

<#
.SYNOPSIS
    The one SHA256 pin table for the llvm-project source tarball; returns the pin for -Version.
.DESCRIPTION
    Throws for an unpinned version rather than return empty: an empty -ExpectedSha256 is an unverified download.
    LLVM_WINDOWS_SRC_SHA256 overrides the entry for the version being built.
#>
function Get-LlvmSourceSha256 {
    param(
        [Parameter(Mandatory)][string]$Version
    )
    $pins = @{
        '22.1.8' = '922f1817a0df7b1489272d18134ee0087a8b068828f87ac63b9861b1a9965888'
        '23.1.0' = 'ab1f0e3ec52448c33e8782eaf0422504b87c7b016b22514653ee0d8fcee479ff'
        '23.1.3' = 'c44186a7762ed28954be72e5ff6df9808e0779d4f1bf014ecc4e7e211d31ee34'
        '23.1.5' = 'fb50b1eac93ddeb3aa8dab4cfe324dff74f4a9c2bdee6160c9e36188f8d06a6e'
        '23.1.7' = 'dad1251bcc0b96000c6dc68097b571b7de9794cb77c30c0adbd35d297de6923c'
    }
    if ($env:LLVM_WINDOWS_SRC_SHA256) { $pins[$Version] = $env:LLVM_WINDOWS_SRC_SHA256 }
    if (-not $pins.ContainsKey($Version)) {
        throw ("No SHA256 pin for the llvm-project-$Version source tarball - add it to the table in " +
            "Get-LlvmSourceSha256 (windows\scripts\modules\WindowsSourceBuild.Common.psm1), which is the " +
            "ONE place it lives for every consumer. Refusing an unpinned download (backlog #47).")
    }
    return $pins[$Version]
}

<#
.SYNOPSIS
    Fetches and extracts the pin-verified llvm-project source tarball; returns @{ Tarball; SourceDir }.
.DESCRIPTION
    Uses System32 bsdtar: git's GNU tar lacks xz and parses C:\ as a remote host. An existing tree is left
    alone, so Tarball may not exist.
#>
function Get-LlvmSourceTarball {
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$DestinationRoot
    )
    $sha = Get-LlvmSourceSha256 -Version $Version
    $null = New-Item -ItemType Directory -Force -Path $DestinationRoot
    $tarball = Join-Path $DestinationRoot "llvm-project-$Version.src.tar.xz"
    $srcDir = Join-Path $DestinationRoot "llvm-project-$Version.src"
    if (-not (Test-Path $srcDir)) {
        Invoke-DownloadWithRetry `
            -Url "https://github.com/llvm/llvm-project/releases/download/llvmorg-$Version/llvm-project-$Version.src.tar.xz" `
            -DestinationPath $tarball -ExpectedSha256 $sha `
            -Description "llvm-project $Version source tarball (backlog #47)"
        $tarExe = Get-PreferredToolPath -CommandName 'tar' -CandidatePaths @("$env:SystemRoot\System32\tar.exe")
        if (-not $tarExe) { throw 'No tar.exe found to extract the LLVM source tarball (#47).' }
        & $tarExe -xf $tarball -C $DestinationRoot
        if ($LASTEXITCODE -ne 0) { throw "Extracting $tarball failed (tar exit $LASTEXITCODE) (#47)." }
        if (-not (Test-Path $srcDir)) { throw "LLVM source did not extract to $srcDir - upstream archive layout changed." }
    }
    return @{ Tarball = $tarball; SourceDir = $srcDir }
}

function Initialize-PythonPlatformTag {
    # Clang-built CPython misreports win32; the tag follows the host (pip resolves with it), EXT_SUFFIX the target.
    param(
        [string]$CpythonDir = '',
        [string]$Arch = '',
        # The staged OpenCV tree is the target's on a cross lane; -Arch only steers the platform tag.
        [string]$StagedOpenCvArch = ''
    )
    if ([string]::IsNullOrWhiteSpace($Arch)) { $Arch = Get-WindowsHostArch }
    if ([string]::IsNullOrWhiteSpace($StagedOpenCvArch)) { $StagedOpenCvArch = Get-WindowsTargetArch }
    if ([string]::IsNullOrWhiteSpace($CpythonDir)) { $CpythonDir = Join-Path $env:TEMP_DIR 'cpython' }
    $platformName = Get-PythonPlatformName -Arch $Arch
    $openCvArchDir = Get-OpenCvArchDir -Arch $StagedOpenCvArch
    $crossExtTag = if (Test-WindowsCrossTarget) { Get-PythonWheelTag } else { '' }
    $sitePackages = Join-Path $CpythonDir 'Lib\site-packages'
    $shim = Write-PythonDllDirectoryShim -SitePackages $sitePackages -OpenCvArchDir $openCvArchDir `
        -PlatformName $platformName -CrossExtTag $crossExtTag -WrittenBy 'Initialize-PythonPlatformTag (HOST build interpreter)'
    Write-Host "Wrote python platform-tag ($platformName) + dll-directory shim: $shim"
    return $shim
}

<#
.SYNOPSIS
    Writes the sitecustomize.py shim that registers the bundle's DLL directories; returns its path.
.DESCRIPTION
    Python >= 3.8 ignores PATH for extension-module dependencies. The here-string expands, so the Python body
    must contain no '$' and no backtick.
.PARAMETER SitePackages
    Directory that receives sitecustomize.py (created if missing).
.PARAMETER OpenCvArchDir
    The opencv5\<arch>\vc18\bin directory the bundle staged.
.PARAMETER PlatformName
    When set, patches sysconfig.get_platform() from 'win32' to this value (host interpreter only).
.PARAMETER CrossExtTag
    When set, pins sysconfig EXT_SUFFIX to this wheel tag (host interpreter on a cross lane only).
#>
function Get-PythonDllHome {
    # The bundle's native DLL homes, which Python >= 3.8 never finds on PATH; the shim and the cp3XYt proof register them.
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$OpenCvArchDir)
    return @(
        "C:\runtime\lib\opencv5\$OpenCvArchDir\vc18\bin",
        'C:\runtime\lib\onnxruntime-source\bin',
        'C:\runtime\lib\onnxruntime-source\lib',
        'C:\runtime\lib\onnxruntime-genai-source\lib',
        'C:\runtime\lib\tvm\lib',
        'C:\runtime\ffmpeg\bin',
        'C:\runtime\bin'
    )
}

function Write-PythonDllDirectoryShim {
    param(
        [Parameter(Mandatory)][string]$SitePackages,
        [Parameter(Mandatory)][string]$OpenCvArchDir,
        [string]$PlatformName = '',
        [string]$CrossExtTag = '',
        [string]$WrittenBy = 'WindowsSourceBuild.Common.psm1'
    )
    New-Item -Path $SitePackages -ItemType Directory -Force | Out-Null
    $shim = Join-Path $SitePackages 'sitecustomize.py'
    $homes = @(Get-PythonDllHome -OpenCvArchDir $OpenCvArchDir | ForEach-Object { "        r'$_'," }) -join [Environment]::NewLine
    Set-Content -Path $shim -Encoding ASCII -Value @"
# Written by $WrittenBy.
# 1) HOST build interpreter only (empty name = nothing happens): clang-built
#    CPython lacks the "64 bit (AMD64)" marker in sys.version, so
#    sysconfig.get_platform() misreports win32 -> pip resolves 32-bit wheels and
#    locally-built wheels get mis-tagged.
# 2) Python 3.8+ ignores PATH when resolving extension-module dependencies;
#    register this bundle's native DLL homes (CUDA 13 keeps its runtime libs in
#    bin\x64, cuDNN 9 likewise) so cv2/onnxruntime/av/tvm pyds import cleanly.
import os
import sys
import sysconfig
_platform_name = '$PlatformName'
if _platform_name and sysconfig.get_platform() == 'win32' and sys.maxsize > 2**32:
    sysconfig.get_platform = lambda: _platform_name
# 3) HOST cross build only (empty tag = nothing happens): extension modules
#    BUILT by this interpreter are for the TARGET interpreter, and setuptools /
#    OpenCV / pybind11 take the .pyd filename tag from this interpreter's
#    EXT_SUFFIX. Pin it to the target so the module is named for the machine
#    that will import it. get_platform() above stays HOST on purpose: pip
#    resolves downloads with it. Importing this interpreter's OWN extensions is
#    unaffected (the import system reads the C-level suffix list, not
#    sysconfig). sysconfig.get_config_vars() returns the live cache, so
#    get_config_var('EXT_SUFFIX') sees the pin too. A free-threaded build
#    interpreter keeps its 't': .cpXYt-<tag>.pyd.
_target_tag = '$CrossExtTag'
if _target_tag:
    _abi = 't' if sysconfig.get_config_var('Py_GIL_DISABLED') else ''
    _ext = '.cp%d%d%s-%s.pyd' % (sys.version_info[0], sys.version_info[1], _abi, _target_tag)
    _cv = sysconfig.get_config_vars()
    _cv['EXT_SUFFIX'] = _ext
    _cv['SO'] = _ext
if os.name == 'nt' and hasattr(os, 'add_dll_directory'):
    _dirs = []
    for _env in ('CUDA_PATH', 'CUDNN_ROOT'):
        _root = os.environ.get(_env) or ''
        if _root:
            _dirs += [os.path.join(_root, 'bin'), os.path.join(_root, 'bin', 'x64')]
    _trt = os.environ.get('TENSORRT_ROOT') or ''
    if _trt and os.path.isdir(_trt):
        for _n in os.listdir(_trt):
            if _n.startswith('TensorRT-'):
                _dirs.append(os.path.join(_trt, _n, 'lib'))
    _dirs += [
$homes
    ]
    for _d in _dirs:
        if os.path.isdir(_d):
            try:
                os.add_dll_directory(_d)
            except OSError:
                pass
"@
    return $shim
}

function Test-PythonImport {
    # Through cmd.exe, judged by exit code only: a stderr-noisy success must not read as a failure.
    param(
        [Parameter(Mandatory)][hashtable]$Python,
        [Parameter(Mandatory)][string]$ModuleName,
        [string]$VersionExpression = ''
    )
    # -I keeps a same-named source dir in CWD from shadowing the wheel; single quotes only, PS 5.1 strips double ones.
    if (-not $VersionExpression) { $VersionExpression = "getattr($ModuleName, '__version__', 'imported')" }
    $out = cmd.exe /c """$($Python.Exe)"" -I -c ""import $ModuleName; print($VersionExpression)"" 2>&1"
    $code = if (Test-Path Variable:\LASTEXITCODE) { $LASTEXITCODE } else { 0 }
    $tail = if ($out) { (@($out) | Select-Object -Last 1).ToString().Trim() } else { '' }
    if ($code -ne 0) { throw "import $ModuleName failed right after install (exit $code): $tail" }
    Write-Host "$ModuleName python binding OK ($tail)"
}

function Install-StagedPythonWheel {
    # -NoDeps is for wheels whose metadata is unsatisfiable by design.
    param(
        [Parameter(Mandatory)][hashtable]$Python,
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$ModuleName,
        [string]$WheelDir = 'C:\runtime\wheels',
        [switch]$NoDeps
    )
    $staged = @(Save-PythonWheel -SourceDir $SourceDir -WheelDir $WheelDir -Required)
    if (-not (Test-Path $staged[0])) { throw "staged wheel path invalid: '$($staged[0])'" }
    $pipArgs = @('install', '--quiet', '--only-binary', ':all:')
    if ($NoDeps) { $pipArgs += '--no-deps' }
    Invoke-CpythonPip -Python $Python -Arguments ($pipArgs + @($staged[0]))
    Test-PythonImport -Python $Python -ModuleName $ModuleName
    return $staged[0]
}

function Copy-SelectedBuildArtifacts {
    param([Parameter(Mandatory)][object[]]$Artifact, [Parameter(Mandatory)][string]$Destination,
        [string]$LogPrefix = '')
    foreach ($file in $Artifact) {
        Copy-Item $file.FullName -Destination $Destination -Force
        if ($LogPrefix) { Write-Host "$LogPrefix $($file.Name) -> $Destination" }
    }
}

function Save-PythonWheel {
    # The final image exposes C:\runtime\wheels as PYTHON_WHEELS.
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [string]$Filter = '*.whl',
        [string]$WheelDir = 'C:\runtime\wheels',
        [switch]$Required
    )
    New-Item -Path $WheelDir -ItemType Directory -Force | Out-Null
    $wheels = @(Get-ChildItem -Path $SourceDir -Filter $Filter -File -Recurse -ErrorAction SilentlyContinue)
    if ($wheels.Count -eq 0) {
        if ($Required) { throw "no wheel matching '$Filter' under $SourceDir" }
        Write-Warning "no wheel matching '$Filter' under $SourceDir -- skipping"
        return @()
    }
    # A cp3XYt wheel here would reach every GIL install of the store; Save-FreeThreadedWheel stores the twins apart.
    $twins = @($wheels | Where-Object { $_.Name -match '-cp\d+-cp\d+t-[^-]+\.whl$' })
    if ($twins.Count -gt 0) { throw "Save-PythonWheel: $($twins.Name -join ', ') is free-threaded and never goes into $WheelDir; Save-FreeThreadedWheel stores it in $(Get-FreeThreadedWheelStore)" }
    Copy-SelectedBuildArtifacts -Artifact $wheels -Destination $WheelDir -LogPrefix 'Staged wheel:'
    return @($wheels | ForEach-Object { Join-Path $WheelDir $_.Name })
}

function Initialize-ToolchainPythonEnvironment {
    # -Arch defaults to empty: Enter-VsDevCmdEnvironment resolves the target arch only from an empty string.
    param(
        [string]$Arch = '',
        [string]$HostArch = 'amd64'
    )
    Enter-VsDevCmdEnvironment -Arch $Arch -HostArch $HostArch
    Copy-CpythonPyConfigHeader
    # -Arch is not forwarded: the platform-tag shim configures the host interpreter.
    Initialize-PythonPlatformTag | Out-Null
    return Get-SourceBuildPython
}

# sccache server session: best-effort, a missing or dead server must never fail a green build.

function Resolve-SccacheServerPath {
    param([string]$SccachePath = '')
    if ($SccachePath) { return $SccachePath }
    $command = Get-Command sccache.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    return ''
}

function Invoke-SccacheServerCommand {
    param([Parameter(Mandatory)][string]$SccachePath, [Parameter(Mandatory)][string[]]$ArgumentList,
        [Parameter(Mandatory)][string]$LogPrefix, [switch]$Quiet)
    $output = @(& $SccachePath @ArgumentList 2>&1 | ForEach-Object { if (-not $Quiet) { Write-Host "  ${LogPrefix}| $_" }; "$_" })
    $code = $LASTEXITCODE
    [pscustomobject]@{ ExitCode = $code; Output = $output }
}

# Lets a second completion of the same session see that the first one stopped the server.
$script:SccacheSessionCompleted = $false

function Start-SccacheServerSession {
    # sccache reads SCCACHE_ERROR_LOG only at server start, so start a fresh server before the first compile.
    [CmdletBinding()]
    param(
        [string]$SccachePath = ''
    )
    $SccachePath = Resolve-SccacheServerPath -SccachePath $SccachePath
    $script:SccacheSessionCompleted = $false
    if (-not $SccachePath) { return }
    Write-Host "Starting the sccache server from a STABLE working directory (backlog #99)..."
    try {
        # Stop first so this start wins; a fresh container has no server, so its refusal is expected, not an error.
        $stop = Invoke-SccacheServerCommand -SccachePath $SccachePath -ArgumentList '--stop-server' -LogPrefix sccache-prologue -Quiet
        if ($stop.Output -match "couldn't connect to server") { Write-Host '  sccache-prologue| no server was running to stop (expected in a fresh container)' }
        else { $stop.Output | ForEach-Object { Write-Host "  sccache-prologue| $_" } }

        # The sccache-logs mount is append-only, so without truncation the epilogue replays old failures.
        if ($env:SCCACHE_ERROR_LOG) {
            try {
                $errDir = Split-Path $env:SCCACHE_ERROR_LOG -Parent
                if ($errDir -and -not (Test-Path $errDir)) {
                    $null = New-Item -ItemType Directory -Force -Path $errDir -ErrorAction Stop
                }
                Set-Content -Path $env:SCCACHE_ERROR_LOG -Value $null -Force -ErrorAction Stop
                Write-Host "  sccache-prologue| truncated $($env:SCCACHE_ERROR_LOG) (per-stage attribution)"
            } catch {
                Write-Host "  sccache-prologue| WARNING: could not truncate the error log: $($_.Exception.Message)"
                Write-Host "  sccache-prologue| WARNING: the epilogue dump may contain entries from EARLIER runs."
            }
        }

        # $true when the server came up; the client gives up after 10 s, which is what a stalled level costs.
        $startServer = {
            $result = Invoke-SccacheServerCommand -SccachePath $SccachePath -ArgumentList '--start-server' -LogPrefix sccache-prologue
            return ($result.ExitCode -eq 0 -and -not (($result.Output -join "`n") -match 'Timed out waiting for server startup|Server startup failed'))
        }
        Push-Location 'C:\'
        try {
            # One level that fails its startup check stops the whole server (multilevel.rs), so a dead bucket would leave every compile uncached.
            if (-not (& $startServer) -and (Remove-SccacheS3Level -Reason 'the server did not start with it')) {
                # The bucket is gone after the drop, so the session's S3 check learns from here that one was configured.
                $env:KATAGLYPHIS_SCCACHE_S3_DROPPED = 'the server did not start with it'
                $null = Invoke-SccacheServerCommand -SccachePath $SccachePath -ArgumentList '--stop-server' -LogPrefix sccache-prologue
                if (-not (& $startServer)) { Write-Warning 'sccache: the server did not start without the S3 level either; compiles run uncached' }
            }
        } finally { Pop-Location }
    } catch {
        Write-Verbose "sccache prologue skipped: $($_.Exception.Message)"
    }
    $global:LASTEXITCODE = 0
}

function Wait-SccacheUploadDrain {
    <#
    .SYNOPSIS
        Waits until every level-0 write of a multi-level chain has reached the slower levels, or until -TimeoutSec.
    .DESCRIPTION
        sccache writes level 0 in the compile and every slower level in a background task, which a stopping server drops.
        Each level-0 write starts one write per slower level, so a level has drained when its writes plus failures reach
        level 0's writes. docs/windows-build-resources.md § Two cache levels
    .OUTPUTS
        [long] - the uploads still pending when it returned; 0 when drained, or when there is no chain to wait for.
    #>
    param(
        [Parameter(Mandatory)][string]$SccachePath,
        [int]$TimeoutSec = 600,
        [int]$PollSec = 2
    )
    if ("$env:SCCACHE_MULTILEVEL_CHAIN" -notmatch ',') { return 0 }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $reportedAt = -30
    while ($true) {
        try {
            $levels = @((((& $SccachePath --show-stats --stats-format json 2>$null) -join "`n") | ConvertFrom-Json).stats.multi_level)
        } catch { $levels = @() }
        if ($levels.Count -lt 2) {
            Write-Host '  sccache-drain| no per-level counters from the server; not waiting'
            return 0
        }
        $pending = [long]0
        foreach ($level in $levels[1..($levels.Count - 1)]) {
            $pending = [Math]::Max($pending, [long]$levels[0].writes - [long]$level.writes - [long]$level.write_failures)
        }
        $elapsed = [int]$clock.Elapsed.TotalSeconds
        $tally = ($levels[1..($levels.Count - 1)] | ForEach-Object { "$($_.name): $($_.writes) written, $($_.write_failures) failed" }) -join '; '
        if ($pending -le 0 -or $elapsed -ge $TimeoutSec) {
            [Console]::Error.WriteLine("sccache-levels| $(Format-SccacheLevelHits -Levels $levels)")
        }
        if ($pending -le 0) {
            Write-Host "  sccache-drain| every upload done after $elapsed s ($tally of $($levels[0].writes))"
            return 0
        }
        if ($elapsed -ge $TimeoutSec) {
            Write-Warning "sccache: $pending upload(s) still pending after $TimeoutSec s ($tally of $($levels[0].writes)); the stop drops them, and a later build uploads them again"
            return $pending
        }
        if ($elapsed - $reportedAt -ge 30) {
            Write-Host "  sccache-drain| $pending upload(s) pending after $elapsed s ($tally of $($levels[0].writes))"
            $reportedAt = $elapsed
        }
        Start-Sleep -Seconds $PollSec
    }
}

function Format-SccacheLevelHits {
    # Which level served each hit: the shared S3 level's hits are compiles another host paid for.
    [OutputType([string])]
    param([Parameter(Mandatory)][object[]]$Levels)
    # Absent counters read 0: the line is evidence, and a drain must never fail on it under strict mode.
    $n = { param($Level, $Name) [long]$Level.PSObject.Properties[$Name]?.Value }
    return ($Levels | ForEach-Object {
            "$($_.name): $(& $n $_ 'hits') hit(s), $(& $n $_ 'misses') miss(es), backfills_from $(& $n $_ 'backfills_from'), backfills_to $(& $n $_ 'backfills_to')"
        }) -join '; '
}

function Get-SccacheStatCount {
    # A counter is a number, or an object of per-language counts in the stats that split them.
    [OutputType([long])]
    param([AllowNull()][object]$Object, [Parameter(Mandatory)][string]$Name)
    $value = $Object.PSObject.Properties[$Name]?.Value
    if ($null -eq $value) { return 0 }
    if ($value.PSObject.Properties['counts']) { return [long](@($value.counts.PSObject.Properties.Value) | Measure-Object -Sum).Sum }
    return [long]$value
}

function Get-SccacheS3Verdict {
    <#
    .SYNOPSIS
        The S3 level's verdict from the server's JSON stats, the same as sccache-s3-level.sh's: Status idle, ok or fail, and its Message.
    .DESCRIPTION
        -DropReason is why this process took a configured S3 level out. docs/windows-build-resources.md § Two cache levels
    #>
    [OutputType([hashtable])]
    param([AllowEmptyString()][string]$Json = '', [string]$DropReason = '')
    $verdict = Get-SccacheS3StatsVerdict -Json $Json
    if ($verdict.Status -eq 'fail' -and $DropReason) {
        $verdict.Message = "the server runs without the S3 level: $DropReason ($($verdict.Message))"
    }
    return $verdict
}

function Get-SccacheS3StatsVerdict {
    # The stats half of Get-SccacheS3Verdict.
    [OutputType([hashtable])]
    param([AllowEmptyString()][string]$Json = '')
    try { $stats = ($Json | ConvertFrom-Json -ErrorAction Stop).stats } catch { $stats = $null }
    if ($null -eq $stats) { return @{ Status = 'fail'; Message = 'the server stats do not parse' } }
    if ((Get-SccacheStatCount $stats 'compile_requests') -eq 0) { return @{ Status = 'idle'; Message = 'no compiles in this RUN; nothing to check' } }
    $levels = @($stats.PSObject.Properties['multi_level']?.Value | Where-Object { $null -ne $_ })
    if ($levels.Count -lt 2) { return @{ Status = 'fail'; Message = 'the server reports no per-level stats (no multi-level chain)' } }
    $s3 = @($levels[1..($levels.Count - 1)] | Where-Object { "$($_.name)" -like '*(s3)*' })
    if ($s3.Count -eq 0) { return @{ Status = 'fail'; Message = "the server runs without the S3 level (levels: $(($levels | ForEach-Object { $_.name }) -join ', '))" } }
    $l1 = $s3[0]
    $misses = Get-SccacheStatCount $levels[0] 'misses'
    $activity = (Get-SccacheStatCount $l1 'hits') + (Get-SccacheStatCount $l1 'misses') + (Get-SccacheStatCount $l1 'writes') + (Get-SccacheStatCount $l1 'write_failures')
    if ($misses -gt 0 -and $activity -eq 0) { return @{ Status = 'fail'; Message = "$($l1.name) shows no reads and no writes after $misses level-0 miss(es)" } }
    $failed = Get-SccacheStatCount $l1 'write_failures'
    $tally = "$($l1.name): $(Get-SccacheStatCount $l1 'hits') hit(s), $(Get-SccacheStatCount $l1 'misses') miss(es), $(Get-SccacheStatCount $l1 'writes') written, $failed failed"
    if ($failed -gt 0) { return @{ Status = 'fail'; Message = "$failed write(s) to the S3 level failed"; WriteFailures = $failed; Tally = $tally } }
    return @{ Status = 'ok'; Message = $tally }
}

function Get-SccacheS3FailedPath {
    # The S3 keys the server log names in failed writes, each once.
    param([AllowNull()][AllowEmptyCollection()][string[]]$Line)
    return @(@($Line) | ForEach-Object { [regex]::Matches("$_", 'service=s3 name=\S+ path=([A-Za-z0-9_./-]+)') } |
        ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
}

function ConvertTo-LowerHex {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    return [Convert]::ToHexString($Bytes).ToLowerInvariant()
}

function New-SccacheS3Request {
    <#
    .SYNOPSIS
        One S3 request from the RUN's secret, SigV4-signed as sccache-s3-level.sh signs it: its Uri and Headers.
    #>
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][ValidateSet('GET', 'PUT')][string]$Method, [Parameter(Mandatory)][string]$Path,
        [byte[]]$Body = [byte[]]@(), [datetime]$Now = [datetime]::UtcNow)
    $endpoint = "$env:SCCACHE_ENDPOINT".TrimEnd('/')
    if ($endpoint -notmatch '://') {
        $ssl = $null -eq $env:SCCACHE_S3_USE_SSL -or "$env:SCCACHE_S3_USE_SSL".ToLowerInvariant() -eq 'true'
        $endpoint = "$(if ($ssl) { 'https' } else { 'http' })://$endpoint"
    }
    $region = if ($env:SCCACHE_REGION) { $env:SCCACHE_REGION } else { 'us-east-1' }
    $utf8 = [Text.Encoding]::UTF8
    $amz = $Now.ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'", [Globalization.CultureInfo]::InvariantCulture)
    $day = $amz.Substring(0, 8)
    $sha = [Security.Cryptography.SHA256]
    $digest = ConvertTo-LowerHex $sha::HashData($Body)
    $canonical = @($Method, "/$env:SCCACHE_BUCKET/$Path", '', "host:$(($endpoint -split '://', 2)[1])", "x-amz-content-sha256:$digest",
        "x-amz-date:$amz", '', 'host;x-amz-content-sha256;x-amz-date', $digest) -join "`n"
    $scope = "$day/$region/s3/aws4_request"
    $toSign = @('AWS4-HMAC-SHA256', $amz, $scope,
        (ConvertTo-LowerHex $sha::HashData($utf8.GetBytes($canonical)))) -join "`n"
    $key = $utf8.GetBytes("AWS4$env:AWS_SECRET_ACCESS_KEY")
    foreach ($part in $day, $region, 's3', 'aws4_request') { $key = [Security.Cryptography.HMACSHA256]::HashData($key, $utf8.GetBytes($part)) }
    $signature = ConvertTo-LowerHex ([Security.Cryptography.HMACSHA256]::HashData($key, $utf8.GetBytes($toSign)))
    return @{ Uri = "$endpoint/$env:SCCACHE_BUCKET/$Path"; Headers = @{ 'x-amz-content-sha256' = $digest; 'x-amz-date' = $amz
        Authorization = "AWS4-HMAC-SHA256 Credential=$env:AWS_ACCESS_KEY_ID/$scope, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature=$signature" } }
}

function Invoke-SccacheS3Reupload {
    <#
    .SYNOPSIS
        Re-PUTs each named object from the webdav level, which sccache wrote first and never retries from; returns Named and Recovered.
    #>
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][string[]]$Path = @(), [string]$WebdavEndpoint = "$env:SCCACHE_WEBDAV_ENDPOINT")
    $recovered = 0
    $file = [IO.Path]::GetTempFileName()
    try {
        foreach ($p in $Path) {
            try {
                $null = Invoke-WebRequest -Uri "$($WebdavEndpoint.TrimEnd('/'))/$p" -Method Get -OutFile $file -TimeoutSec 600
                $body = [IO.File]::ReadAllBytes($file)
                $request = New-SccacheS3Request -Method PUT -Path $p -Body $body
                $null = Invoke-WebRequest -Uri $request.Uri -Method Put -Headers $request.Headers -Body $body -TimeoutSec 600
                $recovered++
            } catch {
                [Console]::Error.WriteLine("sccache-drain| re-upload: $p`: $($_.Exception.Message)")
            }
        }
    } finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
    [Console]::Error.WriteLine("sccache-drain| re-uploaded $recovered of $($Path.Count) failed write(s) from the webdav level")
    return @{ Named = $Path.Count; Recovered = $recovered }
}

function Resolve-SccacheS3WriteFailure {
    # Failed S3 writes pass only when every one the server log names is re-put, as in sccache-s3-level.sh.
    [OutputType([hashtable])]
    param([AllowNull()][hashtable]$Check, [string]$LogPath = '')
    if ($null -eq $Check -or $Check.Status -ne 'fail' -or -not $Check['WriteFailures']) { return $Check }
    $lines = if ($LogPath -and (Test-Path -LiteralPath $LogPath)) { @(Get-Content -LiteralPath $LogPath) } else { @() }
    $result = Invoke-SccacheS3Reupload -Path (Get-SccacheS3FailedPath -Line $lines)
    if ($result.Named -gt 0 -and $result.Recovered -eq $result.Named) {
        return @{ Status = 'ok'; Message = "$($Check.Tally), $($result.Recovered) re-uploaded from the webdav level" }
    }
    return @{ Status = 'fail'; Message = "$($Check.WriteFailures) write(s) to the S3 level failed and the re-upload did not recover them all" }
}

function Get-SccacheS3Check {
    <#
    .SYNOPSIS
        The S3 check for this RUN's server; Status off when no S3 level was configured: a bucket in this process, or one a drop recorded.
    #>
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][string]$SccachePath)
    $drop = "$env:KATAGLYPHIS_SCCACHE_S3_DROPPED"
    if (-not $env:SCCACHE_BUCKET -and -not $drop) { return @{ Status = 'off'; Message = 'no S3 level configured for this RUN; webdav only' } }
    # A bucket without a chain is the server's only backend, which keeps no per-level counters to compare.
    if (-not $drop -and "$env:SCCACHE_MULTILEVEL_CHAIN" -notmatch ',') { return @{ Status = 'off'; Message = 'the S3 level is the only level; nothing to compare' } }
    $json = try { (& $SccachePath --show-stats --stats-format json 2>$null) -join "`n" } catch { '' }
    return Get-SccacheS3Verdict -Json $json -DropReason $drop
}

function Assert-SccacheS3Check {
    # Fails the RUN on a failed check; a $null check (no sccache) passes.
    [CmdletBinding()]
    param([AllowNull()][hashtable]$Check)
    if ($null -eq $Check) { return }
    if ($Check.Status -ne 'fail') {
        [Console]::Error.WriteLine("sccache-s3-check| $(if ($Check.Status -eq 'ok') { 'ok: ' })$($Check.Message)")
        return
    }
    throw "sccache-s3-check| FAIL: $($Check.Message) (KATAGLYPHIS_SCCACHE_S3=off on the host leaves the S3 level out)"
}

function Complete-SccacheServerSession {
    # With SCCACHE_IDLE_TIMEOUT=0 the server never exits, so stop it to flush its error log and webdav tail.
    [CmdletBinding()]
    param(
        [string]$SccachePath = ''
    )
    # The failing phase completes here and again from its catch; a second pass would restart the stopped server.
    if ($script:SccacheSessionCompleted) { $global:LASTEXITCODE = 0; return }
    $SccachePath = Resolve-SccacheServerPath -SccachePath $SccachePath
    $s3Check = $null
    if ($SccachePath) {
        $null = Wait-SccacheUploadDrain -SccachePath $SccachePath
        # Read before the stop, which takes the counters with it; fail after the log dump, which names the cause.
        $s3Check = Get-SccacheS3Check -SccachePath $SccachePath
        Write-Host 'Stopping the sccache server so its error log + webdav tail flush before the layer closes...'
        try {
            $null = Invoke-SccacheServerCommand -SccachePath $SccachePath -ArgumentList '--stop-server' -LogPrefix sccache
        } catch {
            Write-Warning "sccache --stop-server failed (non-fatal): $($_.Exception.Message)"
        }
        # Set after the stop: a failure before it leaves the catch's pass to stop the server.
        $script:SccacheSessionCompleted = $true
    }

    # Dump the server log into this run's log: a later build's --no-cache empties the mount first.
    $errLog = $env:SCCACHE_ERROR_LOG
    if ($errLog -and (Test-Path $errLog)) {
        $lines = @(Get-Content $errLog -ErrorAction SilentlyContinue)
        Write-Host "`n=== sccache server log ($($lines.Count) lines, $errLog) ==="
        # Failures in full; otherwise only a tail, not a debug-level flood.
        $failures = @($lines | Select-String -Pattern 'ERROR|WARN|failed|denied|refused' -SimpleMatch:$false)
        if ($failures.Count -gt 0) {
            Write-Host "--- $($failures.Count) error/warn line(s) ---"
            $failures | Select-Object -Last 60 | ForEach-Object { Write-Host "  sccache-log| $_" }
        } else {
            Write-Host '--- no error/warn lines; tail follows ---'
            $lines | Select-Object -Last 20 | ForEach-Object { Write-Host "  sccache-log| $_" }
        }
        Write-Host '=== end sccache server log ==='
    } elseif ($errLog) {
        Write-Host "sccache server log NOT written ($errLog) - the server never opened it."
    }
    $global:LASTEXITCODE = 0
    # After the stop, which flushes the log that names the failed writes.
    $s3Check = Resolve-SccacheS3WriteFailure -Check $s3Check -LogPath $errLog
    Assert-SccacheS3Check -Check $s3Check
}

function Invoke-SourceBuildChain {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][object[]]$Stages,
        [string]$InstallDir = 'C:\runtime',
        [string]$ScriptDir  = 'C:\temp\scripts',
        # Skip the stages before this one; an unknown name throws so a typo cannot rebuild from the start.
        [string]$StartAt = '',
        # Stop after this stage (inclusive) so the BuildKit lane can split a chain across RUN layers.
        [string]$Until = ''
    )
    $ErrorActionPreference = 'Stop'
    $names = @($Stages | ForEach-Object { $_.Name })
    if ($StartAt -and ($names -notcontains $StartAt)) {
        throw "Invoke-SourceBuildChain: -StartAt '$StartAt' is not a stage of '$Label' (stages: $($names -join ', '))"
    }
    if ($Until -and ($names -notcontains $Until)) {
        throw "Invoke-SourceBuildChain: -Until '$Until' is not a stage of '$Label' (stages: $($names -join ', '))"
    }
    Start-SccacheServerSession

    $skipping = [bool]$StartAt
    foreach ($stage in $Stages) {
        if ($skipping) {
            if ($stage.Name -eq $StartAt) {
                $skipping = $false
            } else {
                Write-Host "`n=== $Label stage: $($stage.Name) — SKIPPED (resuming at $StartAt) ==="
                continue
            }
        }
        Write-Host "`n=== $Label stage: $($stage.Name) ($([string]::Format('{0:HH:mm:ss}', (Get-Date)))) ==="
        # An Invoke scriptblock wraps a script whose signature differs from the chain contract.
        if ($stage.ContainsKey('Invoke')) {
            & $stage.Invoke $ScriptDir $InstallDir
        } else {
            & (Join-Path $ScriptDir $stage.Script) -SourceDir $stage.SourceDir -InstallDir $InstallDir
        }
        $exitCode = if (Test-Path Variable:\LASTEXITCODE) { $LASTEXITCODE } else { 0 }
        if ($exitCode) { throw "$($stage.Name) build failed (exit $exitCode)" }
        if ($Until -and ($stage.Name -eq $Until)) {
            Write-Host "`n=== $Label chain: stopped after '$Until' (-Until) — remaining stages run in a later layer ==="
            break
        }
    }
    # The counters die with the container, so this is the last chance to log them.
    Write-SccacheStats -Label $Label
    Stop-LingeringBuildProcess
}

# BuildKit warm/materialize handoff: heavy-churn containers cannot finalize, and cache mounts reject renames.

function New-BuildHandoffContext {
    param([Parameter(Mandatory)][string]$Name, [string]$Endpoint, [Parameter(Mandatory)][string]$CallerName)
    if ([string]::IsNullOrWhiteSpace($Endpoint)) { throw "${CallerName}: no -Endpoint and SCCACHE_WEBDAV_ENDPOINT is unset" }
    [pscustomobject]@{
        Name = $Name
        Url = "$Endpoint/bkhandoff/$Name.tar"
        TarFile = Join-Path $env:TEMP "handoff-$Name.tar"
        ListFile = Join-Path $env:TEMP "handoff-$Name.list"
    }
}

function Invoke-BuildHandoffTransfer {
    param([Parameter(Mandatory)]$Context, [switch]$Upload)
    $transferArguments = @('-sf', '--retry', '3', '--retry-delay', '5', '--retry-all-errors')
    $transferArguments += if ($Upload) { @('-T', $Context.TarFile) } else { @('-o', $Context.TarFile) }
    & (Join-Path $env:SystemRoot 'System32\curl.exe') @transferArguments $Context.Url
    $code = $LASTEXITCODE
    if ($Upload) {
        if ($code -ne 0) { throw "Export-BuildHandoff: upload to $($Context.Url) failed (exit $code)" }
    } elseif ($code -ne 0 -or -not (Test-Path $Context.TarFile)) {
        throw "Import-BuildHandoff: download $($Context.Url) failed - did the warm solve run?"
    }
}

function Export-BuildHandoff {
    # WebDAV, not a cache mount: BuildKit clones a locked cache mount, so two solves may see different copies.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][datetime]$Since,
        [Parameter(Mandatory)][string]$Name,
        [string]$Endpoint = $env:SCCACHE_WEBDAV_ENDPOINT,
        [string[]]$Roots = @('C:\runtime', 'C:\temp\cpython\Lib\site-packages')
    )
    $handoff = New-BuildHandoffContext -Name $Name -Endpoint $Endpoint -CallerName Export-BuildHandoff
    $listFile = $handoff.ListFile
    $tarFile = $handoff.TarFile
    $entries = foreach ($root in $Roots) {
        if (-not (Test-Path $root)) { continue }
        Get-ChildItem -Path $root -Recurse -Force -File -ErrorAction SilentlyContinue |
            Where-Object { $_.CreationTime -gt $Since -or $_.LastWriteTime -gt $Since } |
            ForEach-Object { ($_.FullName.Substring(3) -replace '\\', '/') }  # relative to C:\
    }
    $entries = @($entries)
    if ($entries.Count -eq 0) { throw "Export-BuildHandoff: nothing to hand off for '$Name' (Since=$Since)" }
    Set-Content -Path $listFile -Value $entries -Encoding UTF8
    # System32 paths: scoop's git puts MSYS tar on PATH, which parses a drive path as a remote host.
    & (Join-Path $env:SystemRoot 'System32\tar.exe') -cf $tarFile -C C:\ -T $listFile
    if ($LASTEXITCODE -ne 0) { throw "Export-BuildHandoff: tar failed (exit $LASTEXITCODE)" }
    Invoke-BuildHandoffTransfer -Context $handoff -Upload
    $sizeMb = [math]::Round((Get-Item $tarFile).Length / 1MB, 1)
    Remove-Item $tarFile, $listFile -Force -ErrorAction SilentlyContinue
    Write-Host "Export-BuildHandoff: $($entries.Count) files ($sizeMb MB) -> $Endpoint/bkhandoff/$Name.tar"
    $global:LASTEXITCODE = 0
}

function Import-BuildHandoff {
    # Runs as the only work of a calm RUN layer.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$Endpoint = $env:SCCACHE_WEBDAV_ENDPOINT
    )
    $handoff = New-BuildHandoffContext -Name $Name -Endpoint $Endpoint -CallerName Import-BuildHandoff
    $tarFile = $handoff.TarFile
    Invoke-BuildHandoffTransfer -Context $handoff
    # The tar holds files only, and bsdtar's long-path mode does not create missing parents.
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    & $tarExe -tf $tarFile |
        ForEach-Object { Split-Path $_ -Parent } | Sort-Object -Unique |
        ForEach-Object { if ($_) {
            $abs = Join-Path 'C:\' $_
            if (-not (Test-Path $abs)) { New-Item -ItemType Directory -Path $abs -Force | Out-Null }
        } }
    & $tarExe -xf $tarFile -C C:\
    if ($LASTEXITCODE -ne 0) { throw "Import-BuildHandoff: tar extract failed (exit $LASTEXITCODE)" }
    $sizeMb = [math]::Round((Get-Item $tarFile).Length / 1MB, 1)
    Remove-Item $tarFile -Force -ErrorAction SilentlyContinue
    Write-Host "Import-BuildHandoff: $Name.tar ($sizeMb MB) extracted to C:\"
    $global:LASTEXITCODE = 0
}

function Clear-BuildScratch {
    # Unused SDK platforms can exhaust the Windows layer importer.
    [CmdletBinding()]
    param()
    if (-not [string]::IsNullOrWhiteSpace($env:TEMP_DIR)) {
        if (-not [IO.Path]::IsPathFullyQualified($env:TEMP_DIR)) { throw 'TEMP_DIR must be absolute before scrubbing QNN SDK extraction.' }
        $qnnExtract = Join-Path $env:TEMP_DIR 'qnn-sdk-extract'
        if (Test-Path -LiteralPath $qnnExtract) {
            foreach ($scratchPath in @($env:TEMP_DIR, $qnnExtract)) {
                if ((Get-Item -LiteralPath $scratchPath -Force -ErrorAction Stop).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    throw "QNN SDK scratch must not be a reparse point: $scratchPath"
                }
            }
            Remove-Item -LiteralPath $qnnExtract -Recurse -Force -ErrorAction Stop
            if (Test-Path -LiteralPath $qnnExtract) { throw "QNN SDK extraction remains after cleanup: $qnnExtract" }
        }
    }
    $targets = @(
        ($env:TEMP + '\*'),
        'C:\Windows\Temp\*',
        'C:\ProgramData\Microsoft\VisualStudio\Telemetry',
        ($env:LOCALAPPDATA + '\Microsoft\VSApplicationInsights'),
        ($env:LOCALAPPDATA + '\pip\cache'),
        ($env:LOCALAPPDATA + '\Microsoft\MSBuild'),
        ($env:USERPROFILE + '\.nuget'),
        ($env:LOCALAPPDATA + '\NuGet'),
        ($env:LOCALAPPDATA + '\Microsoft\Windows\INetCache')
    )
    foreach ($p in $targets) {
        if (Test-Path $p) { Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
    Write-Host 'Clear-BuildScratch: scrubbed package/temp scratch'
    $global:LASTEXITCODE = 0
}

function Disable-ContainerWindowsUpdate {
    # An .msu spooled during a RUN kills the layer finalize; host-guarded so it never touches a developer's updates.
    [CmdletBinding()]
    param([switch]$Force)
    if (-not $Force -and -not (Get-Service -Name 'cexecsvc' -ErrorAction SilentlyContinue)) {
        Write-Host 'Disable-ContainerWindowsUpdate: not inside a Windows container (no cexecsvc) -- skipped'
        return
    }
    $touched = @()
    foreach ($svc in @('wuauserv', 'UsoSvc')) {
        $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
        if (-not $s) { continue }
        try {
            if ($s.Status -ne 'Stopped') { Stop-Service -Name $svc -Force -ErrorAction Stop }
            Set-Service -Name $svc -StartupType Disabled -ErrorAction Stop
            $touched += $svc
        } catch { Write-Warning "Disable-ContainerWindowsUpdate: could not disable $svc -- $($_.Exception.Message)" }
    }
    try {
        $au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
        if (-not (Test-Path $au)) { New-Item -Path $au -Force | Out-Null }
        New-ItemProperty -Path $au -Name 'NoAutoUpdate' -Value 1 -PropertyType DWord -Force | Out-Null
    } catch { Write-Warning "Disable-ContainerWindowsUpdate: could not set the NoAutoUpdate policy -- $($_.Exception.Message)" }
    # Informational: only a file written during this RUN lands in the layer diff.
    $spool = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
    $spoolItems = if (Test-Path $spool) { @(Get-ChildItem -LiteralPath $spool -Force -ErrorAction SilentlyContinue).Count } else { 0 }
    Write-Host ("Disable-ContainerWindowsUpdate: services disabled [{0}], NoAutoUpdate=1; spool holds {1} item(s) at RUN start (inherited -- only files written during this RUN can poison the layer)" -f ($touched -join ', '), $spoolItems)
    $global:LASTEXITCODE = 0
}

function Stop-LingeringBuildProcess {
    # MSVC daemons still holding sandbox handles fail the snapshot finalize; sccache lingers harmlessly, so it is not listed.
    [CmdletBinding()]
    param(
        # Kill even outside a container (tests use this with fake process names).
        [switch]$Force
    )
    # Host guard (cexecsvc exists only in Windows containers): never kill a developer's live VS session.
    if (-not $Force -and -not (Get-Service -Name 'cexecsvc' -ErrorAction SilentlyContinue)) {
        $global:LASTEXITCODE = 0
        return
    }
    foreach ($name in 'mspdbsrv', 'vctip', 'VBCSCompiler', 'MSBuild', 'Tracker') {
        foreach ($proc in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            try {
                Write-Host "Stopping lingering build process: $name (pid $($proc.Id))"
                $proc.Kill()
                $null = $proc.WaitForExit(5000)
            } catch {
                Write-Warning "could not stop $name (pid $($proc.Id)): $_"
            }
        }
    }
    # best-effort contract: a failed kill or a race must not fail the build step
    $global:LASTEXITCODE = 0
}

function Copy-SidecarDll {
    param(
        [Parameter(Mandatory)][string]$SidecarName,
        [Parameter(Mandatory)][string]$SearchDir,
        [scriptblock]$SidecarFilter,
        [string]$BesidePrimary,
        [string]$InstallDir,
        [string]$Destination,
        [string]$Reason = 'the dependent DLL may fail to load at runtime'
    )
    if ($BesidePrimary) {
        $primary = Get-ChildItem -Path $InstallDir -Filter $BesidePrimary -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $primary) {
            # Loud: a missing primary means the upstream install step failed.
            Write-Warning "Copy-SidecarDll: primary '$BesidePrimary' not found under $InstallDir -- skipping $SidecarName staging ($Reason)"
            return
        }
        $Destination = $primary.DirectoryName
    }
    if ([string]::IsNullOrWhiteSpace($Destination)) { throw 'Copy-SidecarDll: need -Destination or -BesidePrimary/-InstallDir' }

    $sidecar = Get-ChildItem -Path $SearchDir -Filter $SidecarName -Recurse -File -ErrorAction SilentlyContinue
    if ($SidecarFilter) { $sidecar = $sidecar | Where-Object $SidecarFilter }
    $sidecar = $sidecar | Select-Object -First 1
    if ($sidecar) {
        Copy-Item -LiteralPath $sidecar.FullName -Destination $Destination -Force
        Write-Host "Staged $SidecarName ($($sidecar.FullName)) -> $Destination"
    } else {
        Write-Warning "$SidecarName not found under $SearchDir -- $Reason"
    }
}

# The test suites consume the export list too (Save-PythonWheel, Get-CudaRoot, Resolve-TensorRtRoot, sccache).
function Complete-SourceBuildChain {
    # Scrub here, not downstream: layers are additive, so a later delete only adds a whiteout.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Label,
        [switch]$ScrubAfter
    )
    Write-Host "`n=== $Label chain completed ==="

    Complete-SccacheServerSession

    if ($ScrubAfter) { Clear-BuildScratch }
    # Callers still end with `exit 0`: pwsh -File otherwise propagates the last native exit code.
    $global:LASTEXITCODE = 0
}

Export-ModuleMember -Function @(
    'Get-SourceBuildVersion',
    'Get-MissingBuildChildPaths',
    'Get-PersistentBuildLogPath',
    'Invoke-SourceBuildChain',
    'Complete-SourceBuildChain',
    'Start-SccacheServerSession',
    'Complete-SccacheServerSession',
    'Wait-SccacheUploadDrain',
    # Stop-LingeringBuildProcess stays internal.
    'Export-BuildHandoff',
    'Import-BuildHandoff',
    'Clear-BuildScratch',
    'Disable-ContainerWindowsUpdate',
    'Invoke-ShieldedNative',
    'Get-OrtPluginRegistrationPython',
    'Get-OrtPluginRegistrationFinding',
    'Invoke-GitClone',
    'Invoke-OrtSourceClone',
    'Get-OrtSourceFallbackRepoUrl',
    'Invoke-PinnedSourceClone',
    'Assert-OrtSourcePin',
    'Assert-OrtSourceIdentity',
    'Get-OrtDepsRow',
    'Get-OrtKleidiaiDepsEntry',
    'Assert-OrtDependencyArchiveSha1',
    'Save-OrtKleidiaiArchive',
    'Reset-SourceBuildDirectory',
    'Invoke-CmakeConfigure',
    'Get-SourceCmakeIsaArgs',
    'Invoke-CmakeConfigureLogged',
    'Get-SourceBuildSccache',
    'Get-CMakeRocmIsolationArgs',
    'Assert-CmakeArgsConsumed',
    'Get-CmakeCacheEntries',
    'Find-TextLineIndexes',
    'Test-SccacheRemoteConfigured',
    # Re-exported from WindowsScripts.Shared: scripts cannot see nested-module exports.
    'Get-SccacheStatsText',
    'Write-SccacheStatsToStderr',
    'Write-SccacheStats',
    'Save-PythonWheel',
    'Copy-SelectedBuildArtifacts',
    'Get-CudaRoot',
    'Resolve-TensorRtRoot',
    'Resolve-TensorRtSdkRoot',
    'Enter-VsDevCmdEnvironment',
    'Get-MsvcToolsRoot',
    'Copy-CpythonPyConfigHeader',
    'Copy-SourceBuildFileIfAbsent',
    'Select-CpythonImportLib',
    'Get-CpythonFreeThreadedRoot',
    'Get-CpythonFreeThreadedExeName',
    'Get-CpythonFreeThreadedBuildDir',
    'Get-CpythonPcbuildArguments',
    'Invoke-CpythonPcbuild',
    'Install-CpythonInTreeImportLib',
    'Install-CpythonFreeThreadedLayout',
    'Assert-CpythonInterpreter',
    'Install-CpythonTargetTree',
    'Get-SourceBuildPython',
    'Get-TargetBuildPython',
    'Get-PythonDllHome',
    'Write-PythonDllDirectoryShim',
    'Invoke-WithHostArchLibraryEnvironment',
    'Invoke-WithProcessEnvironment',
    'Get-NinjaFeatureFlag',
    'Add-NinjaArmFeatureFlags',
    'Add-NinjaPerTuFlags',
    'Get-QnnCommunityZipUrl',
    'Get-QnnCommunityZip',
    'Get-QnnCommunitySetting',
    'Resolve-QnnSdk',
    'Copy-QnnRuntime',
    'Write-AbsentOnCrossMarker',
    'Write-CompilerAbsentMarker',
    'Get-PythonCMakeHintArgs',
    'Invoke-HostToolCmakeBuild',
    'Assert-PeTargetMachine',
    'Assert-DirectoryTargetArch',
    'Assert-PythonExtensionTag',
    'Get-PeImportNames',
    'Get-DllDependencyGraph',
    'Assert-WheelTargetArch',
    'Test-PythonExtensionHostTag',
    'Get-PeFileMachine',
    'Edit-CppKeywordAlternatives',
    'Update-NinjaFile',
    'Invoke-SourcePatch',
    'Invoke-OnnxDmlClangClPatch',
    'Invoke-RequiredSourcePatch',
    'Invoke-SourcePatchWithFallback',
    'Invoke-InlineRegexPatch',
    'Invoke-SourceFilePatchSet',
    'Edit-SourceStaticLibraryReferences',
    'Assert-SourceFileContent',
    'Invoke-VerifiedSourceFilePatch',
    'Add-FileBlockOnce',
    'Edit-SourceFile',
    'Add-SourceRegexGuard',
    'Edit-SourceRegexText',
    'Invoke-NinjaBuildWithRetry',
    'Get-SevenZipSkippedLink',
    'Save-VerifiedSourceArchive',
    'Get-OrtChainPrefixFile',
    'Get-OrtPluginEpCmakeArgs',
    'Expand-SourceTarball',
    'Initialize-ExtractedGitRepo',
    'Import-CanonicalVersions',
    'Get-GpuEnvironment',
    'Get-CudaArchitectureList',
    'Get-CudaToolkitRootArg',
    'Get-CudnnLibraryDir',
    'Get-CudnnLibrary',
    'Test-CudaWindowsArm64Payload',
    'Test-CudaTargetUsable',
    'Get-NvccHostCompilerPath',
    'Get-LlvmArchiverCmakeArg',
    # Called directly by Build-LlvmFromSource.ps1 and Build-TvmFromSource.ps1.
    'Get-LlvmSourceSha256',
    'Get-LlvmSourceTarball',
    # Re-exported from WindowsScripts.Shared for the source-build callers.
    'Install-AArch64CompilerRt',
    'Find-FirstTreeFile',
    'Invoke-NativeMarkerCheck',
    'Initialize-BuildDirectory',
    'Find-InstalledCompilerRtLibrary',
    'Resolve-LlvmMasm',
    'Get-LlvmMasmCmakeArg',
    'Initialize-SourceBuildEnvironment',
    'Initialize-SourceBuildScript',
    'Resolve-SourceBuildLeafModule',
    'Initialize-ToolchainPythonEnvironment',
    'Initialize-PythonPlatformTag',
    'Install-StagedPythonWheel',
    'Invoke-PythonWheelBuild',
    'Get-FreeThreadedWheelStore',
    'Get-FreeThreadedAbiTag',
    'Get-FreeThreadedTwinPlan',
    'Assert-NinjaFreeThreadedDefine',
    'New-FreeThreadedBuildPython',
    'Get-SourceBuildHostPythonExe',
    'New-CrossBuildPython',
    'Invoke-CrossWheelBuild',
    'Invoke-FreeThreadedTwinWheel',
    'Get-FreeThreadedWheelImportFinding',
    'Save-FreeThreadedWheel',
    'Get-FreeThreadedStoreFinding',
    # Re-exported from WindowsPythonWheel.Common for the build scripts' same-build and wheel-member checks, and the pin.
    'Get-WheelMemberDifference',
    'Get-WheelEntryHash',
    'Get-PinnedPythonVersion',
    'Test-PythonImport',
    'Remove-SourceBuildTree',
    'Complete-SourceBuild',
    'Get-BuildJobCount',
    'Get-WarningNoiseSuppressionFlags',
    'Start-BuildPhase',
    'Switch-BuildPhase',
    'Complete-CurrentBuildPhase',
    'Complete-SourceBuildFailure',
    'Complete-BuildPhase',
    'Write-BuildPhaseSummary',
    'Install-CpythonPip',
    'Install-PortableZipTool',
    'Install-ProtobufCompiler',
    'Get-PipPin',
    'Install-CpythonPipPin',
    'Invoke-CpythonPip',
    'Copy-BuildArtifact',
    'Copy-SourceBuildFileTree',
    'Get-RequiredBuildArtifact',
    'Get-UniqueBuildArtifact',
    'Copy-SidecarDll',
    'Get-NvccCudaCmakeArgs',
    'Get-WindowsTargetArch',
    'Get-WindowsTargetArchInfo',
    'Get-WindowsHostArch',
    'Test-WindowsCrossTarget',
    'Get-ClangTargetTriple',
    'Get-VsDevCmdArch',
    'Get-PeMachineType',
    'Get-VcpkgTriplet',
    'Get-MsvcTargetBinDir',
    'Get-MsvcTargetLibDir',
    'Get-VulkanLibDirName',
    'Get-VulkanBinDirName',
    'Get-PythonWheelTag',
    'Get-QnnSdkLibDirName',
    'Get-PythonPlatformName',
    'Get-CpythonBuildPlatform',
    'Get-CpythonOutputDir',
    'Get-RustTargetTriple',
    'Get-OpenCvArchDir',
    'Get-WindowsRuntimeIdentifier',
    'Get-WindowsTargetTagSuffix',
    'Get-FfmpegTargetArch',
    'Get-LibMachineArg',
    'Get-WindowsTargetSimdFlags',
    'Get-WindowsTargetKernelSimdFlags',
    'Get-WindowsTargetRustFlags',
    'Get-MlasKernelTuPattern',
    'Get-MlasKernelTuMinimum',
    'Get-CMakeCrossArgs',
    # Called directly by Build-GstreamerFromSource.ps1; Modules.ScriptCallClosure.Tests.ps1 gates it.
    'Resolve-BuildMachineMsvcTool',
    'Find-ChildDirectoryFile',
    'Resolve-DirectoryPath',
    'New-Timestamp',
    'ConvertTo-ParameterList',
    'Invoke-DownloadWithRetry',
    # Re-exported so Build-LlvmFromSource.ps1 needs no second module import.
    'Assert-FileSha256',
    # Called directly by Build-LlvmFromSource.ps1 and Build-GstreamerFromSource.ps1.
    'Get-PreferredToolPath',
    # Called directly by Build-GstreamerFromSource.ps1.
    'Start-SccacheStallGuard',
    'Stop-SccacheStallGuard'
)

