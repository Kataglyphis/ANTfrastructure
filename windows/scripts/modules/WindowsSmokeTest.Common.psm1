#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# Test-Container.ps1's assertion harness; run state is module state, as $script: never crosses the caller boundary.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') -ErrorAction Stop

$script:exitOnFirstFailure = $false

function Initialize-SmokeTestRun {
    <#
    .SYNOPSIS
        Reset counters and record run-level switches. Call once, before the first assertion.
    #>
    param([switch]$ExitOnFirstFailure)
    $script:passed = 0
    $script:failed = 0
    $script:skipped = 0
    $script:failureDetails = @()
    $script:abortRun = $false
    $script:exitOnFirstFailure = [bool]$ExitOnFirstFailure
    $script:sectionCounts = [ordered]@{}
    $script:currentSection = ''
    $script:sectionStartPassed = 0
}

function Get-SmokeTestSummary {
    <#
    .SYNOPSIS
        Counters for the caller's SUMMARY; its own $script:passed is a different, always-zero variable.
    #>
    [OutputType([pscustomobject])]
    param()
    Complete-SmokeSection
    [pscustomobject]@{
        Passed         = $script:passed
        Failed         = $script:failed
        Skipped        = $script:skipped
        Total          = $script:passed + $script:failed + $script:skipped
        Aborted        = $script:abortRun
        FailureDetails = @($script:failureDetails)
        # Per-section counts: a single MinPassed floor let whole subsystems vanish green.
        SectionPassed  = $script:sectionCounts
    }
}

function Complete-SmokeSection {
    if ($script:currentSection) {
        $script:sectionCounts[$script:currentSection] = $script:passed - $script:sectionStartPassed
    }
    $script:currentSection = ''
}

$script:passed = 0
$script:failed = 0
$script:skipped = 0
$script:failureDetails = @()
$script:sectionCounts = [ordered]@{}
$script:currentSection = ''
$script:sectionStartPassed = 0
# -ExitOnFirstFailure short-circuits rather than throws, which would skip the SUMMARY dump.
$script:abortRun = $false

function Skip-Test {
    # One home, so a skip can never be printed without being counted.
    param([Parameter(Mandatory)][string]$Reason)
    if ($script:abortRun) { return }
    Write-Host "  [SKIP] $Reason" -ForegroundColor Yellow
    $script:skipped++
}

function Write-TestHeader {
    param([string]$Title)
    Complete-SmokeSection
    # Keyed by the title's leading number ('8. ONNX Runtime' -> '8'), else the full title.
    $script:currentSection = if ($Title -match '^\s*(\d+)') { $Matches[1] } else { $Title }
    $script:sectionStartPassed = $script:passed
    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "  $Title" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor Cyan
}

function Assert-Test {
    param(
        [string]$Name,
        [scriptblock]$Condition,
        [string]$FailMessage = 'Assertion failed',
        [AllowEmptyCollection()][object[]]$Finding
    )

    if ($script:abortRun) { return }
    try {
        # An empty if/else result binds as $null, which @() would count as one finding.
        $result = if ($PSBoundParameters.ContainsKey('Finding')) { ($null -eq $Finding) -or @($Finding).Count -eq 0 } else { & $Condition }
        if ($result) {
            Write-Host "  [PASS] $Name" -ForegroundColor Green
            $script:passed++
        } else {
            Write-Host "  [FAIL] $Name : $FailMessage" -ForegroundColor Red
            $script:failed++
            $script:failureDetails += "[FAIL] $Name : $FailMessage"
            if ($script:exitOnFirstFailure) { Request-SmokeAbort }
        }
    } catch {
        Write-Host "  [FAIL] $Name : $($_.Exception.Message)" -ForegroundColor Red
        $script:failed++
        $script:failureDetails += "[FAIL] $Name : $($_.Exception.Message)"
        if ($script:exitOnFirstFailure) { Request-SmokeAbort }
    }
}

function Initialize-SmokeScratch {
    <#
    .SYNOPSIS
        Scrub-then-create a scratch dir, so a previous section's leaked scratch cannot pose as fresh output.
    #>
    param([Parameter(Mandatory)][string]$Path)
    if (Test-Path $Path) { Remove-Item $Path -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -Path $Path -ItemType Directory -Force | Out-Null
}

function Assert-PythonSnippet {
    <#
    .SYNOPSIS
        Run `<-Python> -c $Code`; require exit 0 and every -ExpectMatch regex in the combined output.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Code,
        [Parameter(Mandatory)][string[]]$ExpectMatch,
        [Parameter(Mandatory)][string]$FailMessage,
        # The free-threaded twin is reached by path, not as `python`.
        [string]$Python = 'python'
    )
    Assert-SmokeCommandOutput -Name $Name -Command $Python -ArgumentList @('-c', $Code) -ExpectMatch $ExpectMatch -FailMessage $FailMessage
}

function Request-SmokeAbort {
    Write-Host '  [ABORT] -ExitOnFirstFailure: short-circuiting all remaining tests (summary follows)' -ForegroundColor Red
    $script:abortRun = $true
}

function Assert-CommandExists {
    param([string]$Name)
    # Captured under another name: Assert-Test's own $Name shadows this one under dynamic scoping.
    $commandName = $Name
    Assert-Test -Name "Command '$Name' on PATH" -Condition { $null -ne (Get-Command $commandName -ErrorAction SilentlyContinue) }.GetNewClosure() -FailMessage "$Name not found on PATH"
}

function Assert-FileExists {
    param([string]$Path, [string]$Description = $Path)
    Assert-Test -Name $Description -Condition { Test-Path $Path -PathType Leaf } -FailMessage "File not found: $Path"
}

function Assert-DirectoryExists {
    param([string]$Path, [string]$Description = $Path)
    Assert-Test -Name $Description -Condition { Test-Path $Path -PathType Container } -FailMessage "Directory not found: $Path"
}

function Assert-ArtifactPresent {
    # At least one $Filter match under $Root; with -Informational a miss is a SKIP, for optional artifacts.
    param(
        [string]$Root,
        [string]$Filter,
        [string]$Description,
        [string]$Subdir = '',
        [switch]$Informational
    )
    $searchRoot = if ($Subdir) { Join-Path $Root $Subdir } else { $Root }
    $count = @(Get-ChildItem -Path $searchRoot -Filter $Filter -Recurse -ErrorAction SilentlyContinue).Count
    if ($Informational) {
        if ($count -gt 0) {
            Write-Host "  [PASS] $Description ($count found)" -ForegroundColor Green
            $script:passed++
        } else {
            Skip-Test "$Description (none found -- optional)"
        }
        return
    }
    # GetNewClosure: Assert-Test's scope cannot see the function-local $count.
    Assert-Test -Name $Description -Condition { $count -gt 0 }.GetNewClosure() -FailMessage "No file matching '$Filter' found under $searchRoot"
}

function Test-TensorRtTreeStaged {
    # Set AND non-empty, like Resolve-TensorRtRoot: the optional C:\tensorrt exists empty on the zip-less lane.
    param([string]$Root = $env:TENSORRT_ROOT)
    if ([string]::IsNullOrWhiteSpace($Root)) { return $false }
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { return $false }
    return @(Get-ChildItem -LiteralPath $Root -Force -ErrorAction SilentlyContinue).Count -gt 0
}

function Get-TensorRtShipViolation {
    # Owner 2026-10-21: under the shipped root only runtime DLLs (current\bin) and licence texts; the SDK stays in the build stage.
    param([string]$Root = $env:TENSORRT_ROOT)
    if ([string]::IsNullOrWhiteSpace($Root) -or -not (Test-Path -LiteralPath $Root -PathType Container)) { return @() }
    $base = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\') + '\'
    return @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force -ErrorAction SilentlyContinue |
            ForEach-Object { $_.FullName.Substring($base.Length) } |
            Where-Object { $_ -notmatch '^current\\bin\\[^\\]+\.dll$' -and $_ -notmatch '^current\\licenses\\[^\\]+$' })
}

function Get-TensorRtEpGap {
    # The TensorRT DLLs ORT's TensorRT EP imports or LoadLibrary()s (nvinfer_plugin, a builder resource) that BinDir lacks.
    param([string[]]$EpImports = @(), [Parameter(Mandatory)][string]$BinDir)
    $nvinfer = @($EpImports -match '^nvinfer_\d+\.dll$')
    if ($nvinfer.Count -eq 0) { return @('nvinfer_<major>.dll (the EP imports no nvinfer)') }
    $major = $nvinfer[0] -replace '^nvinfer_(\d+)\.dll$', '$1'
    $present = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in @(Get-ChildItem -LiteralPath $BinDir -Filter '*.dll' -File -ErrorAction SilentlyContinue)) { $null = $present.Add($f.Name) }
    $gap = [System.Collections.Generic.List[string]]::new()
    foreach ($dll in @($EpImports -match '^nv(infer|onnxparser)') + "nvinfer_plugin_$major.dll") {
        if (-not $present.Contains($dll) -and -not $gap.Contains($dll)) { $gap.Add($dll) }
    }
    if (-not @($present | Where-Object { $_ -like "nvinfer_builder_resource*_$major.dll" })) { $gap.Add("nvinfer_builder_resource*_$major.dll") }
    return $gap.ToArray()
}

function Get-OrtPluginEpExportFinding {
    # A smoke without WindowsTargetArch.Common reports the exports as unread, never as a pass.
    param([Parameter(Mandatory)][string]$Path, [switch]$ForbidProviderBridge)
    if (-not (Get-Command -Name Get-OrtPluginEpExportGap -ErrorAction SilentlyContinue)) { return , 'Get-OrtPluginEpExportGap is unavailable (WindowsTargetArch.Common), so the exports are unread' }
    return @(Get-OrtPluginEpExportGap -Path $Path -ForbidProviderBridge:$ForbidProviderBridge)
}

function Get-OrtTreeDll {
    # Every copy under the chain ORT, wherever cmake or the wheel step put it.
    param([Parameter(Mandatory)][string]$OrtRoot, [Parameter(Mandatory)][string]$Name)
    return @(Get-ChildItem -LiteralPath $OrtRoot -Recurse -Filter $Name -File -ErrorAction SilentlyContinue)
}

function Get-TensorRtEpBinDir {
    # The arm64 bundle carries TensorRT beside the plugin EP; the x64 image puts it on PATH under TENSORRT_ROOT.
    param([switch]$Cross, [string]$TensorRtRoot = $env:TENSORRT_ROOT, [string]$EpRoot = $env:ORT_TENSORRT_EP_ROOT)
    if ($Cross) { return "$EpRoot" }
    if ($TensorRtRoot) { return Join-Path $TensorRtRoot 'current\bin' }
    return ''
}

function Get-OrtPluginDll {
    param([AllowEmptyString()][string]$EpRoot, [Parameter(Mandatory)][string]$Name)
    if ($EpRoot) { return Get-Item -LiteralPath (Join-Path $EpRoot $Name) -ErrorAction SilentlyContinue }
}

function Get-OrtNvidiaPluginFinding {
    # The CUDA plugin under the legacy name, the TensorRT plugin under its root, and no in-tree TensorRT EP left in the chain ORT.
    param([Parameter(Mandatory)][string]$OrtRoot, [AllowEmptyString()][string]$TensorRtEpRoot, [AllowEmptyString()][string]$TensorRtBinDir, [bool]$TensorRtStaged)
    $cuda = @(Get-OrtTreeDll -OrtRoot $OrtRoot -Name 'onnxruntime_providers_cuda.dll')
    $trt = Get-OrtPluginDll -EpRoot $TensorRtEpRoot -Name 'onnxruntime_ep_tensorrt.dll'
    return @(
        if ($cuda.Count -eq 0) { "no onnxruntime_providers_cuda.dll under $OrtRoot" }
        foreach ($dll in $cuda) { Get-OrtPluginEpExportFinding -Path $dll.FullName -ForbidProviderBridge }
        Get-OrtTreeDll -OrtRoot $OrtRoot -Name 'onnxruntime_providers_tensorrt.dll' | ForEach-Object { "$($_.FullName) is an in-tree TensorRT EP in the chain ORT" }
        if ($TensorRtStaged -and -not $trt) { "no onnxruntime_ep_tensorrt.dll under ORT_TENSORRT_EP_ROOT='$TensorRtEpRoot' although TensorRT is staged" }
        if (-not $TensorRtStaged -and $trt) { "$($trt.FullName) is staged although no TensorRT runtime is" }
        if ($TensorRtStaged -and $trt) {
            Get-OrtPluginEpExportFinding -Path $trt.FullName -ForbidProviderBridge
            Get-TensorRtEpGap -EpImports @(Get-PeImportNames -Path $trt.FullName -IncludeDelayLoad) -BinDir $TensorRtBinDir
        }
    )
}

function Get-OrtQnnPluginFinding {
    # Qualcomm's plugin EP beside its QAIRT backends, and no in-tree QNN EP in the chain ORT it replaces.
    param([AllowEmptyString()][string]$EpRoot, [string]$OrtRoot)
    $plugin = Get-OrtPluginDll -EpRoot $EpRoot -Name 'onnxruntime_providers_qnn.dll'
    if (-not $plugin) { return , "no onnxruntime_providers_qnn.dll under ORT_QNN_EP_ROOT='$EpRoot'" }
    return @(
        Get-OrtPluginEpExportFinding -Path $plugin.FullName
        if (-not (Get-ChildItem -LiteralPath $plugin.DirectoryName -Filter 'Qnn*.dll' -File)) { "no QAIRT backend DLL (Qnn*.dll) beside the plugin in $EpRoot" }
        Get-OrtTreeDll -OrtRoot $OrtRoot -Name 'onnxruntime_providers_qnn.dll' | ForEach-Object { "$($_.FullName) is an in-tree QNN EP in the chain ORT" }
    )
}

function Test-OrtAmdgpuPluginExpected {
    # The gate's lane args decide; a run outside the gate takes MIGRAPHX_ROOT, which Test-RocmImage grades against them.
    param([AllowEmptyString()][string]$ExpectRocm, [AllowEmptyString()][string]$ExpectSpikes, [AllowEmptyString()][string]$MigraphxRoot)
    if ($ExpectRocm -eq '1') { return $ExpectSpikes -eq '1' }
    if ($ExpectRocm -eq '0') { return $false }
    return [bool]$MigraphxRoot
}

function Get-OrtAmdgpuProvenanceFinding {
    # provenance.txt as the Linux plugin roots write it: the EP commit, then the source archive's SHA256.
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return , "$Path is missing" }
    $lines = @([IO.File]::ReadAllLines($Path))
    if ($lines.Count -ne 2 -or $lines[0] -cnotmatch '^onnxruntime-ep-amdgpu [0-9a-f]{40}$' -or $lines[1] -cnotmatch '^source-sha256 [0-9a-f]{64}$') {
        return , "$Path holds [$($lines -join ' | ')], not 'onnxruntime-ep-amdgpu <commit>' and 'source-sha256 <sha256>'"
    }
}

function Get-OrtAmdgpuPluginFinding {
    # AMD's plugin MIGraphX EP under its Windows contract (docs/consumer-image-contract.md § AMD's plugin MIGraphX EP); no in-tree MIGraphX EP anywhere.
    param([AllowEmptyString()][string]$EpRoot, [Parameter(Mandatory)][string]$OrtRoot, [bool]$Expected)
    $inTree = @(Get-OrtTreeDll -OrtRoot $OrtRoot -Name 'onnxruntime_providers_migraphx.dll' | ForEach-Object { "$($_.FullName) is an in-tree MIGraphX EP in the chain ORT" })
    if (-not $Expected) {
        return @($inTree + @(if ($EpRoot) { "ORT_AMDGPU_EP_ROOT='$EpRoot' is set, but this image carries no MIGraphX plugin EP" }))
    }
    if (-not $EpRoot -or -not [IO.Path]::IsPathFullyQualified($EpRoot)) {
        return @($inTree + "ORT_AMDGPU_EP_ROOT='$EpRoot' is not an absolute directory, but this rocm image carries the MIGraphX plugin EP")
    }
    $plugin = Get-OrtPluginDll -EpRoot $EpRoot -Name 'migraphx-ep.dll'
    return @(
        $inTree
        if (-not $plugin) { "no migraphx-ep.dll under ORT_AMDGPU_EP_ROOT='$EpRoot' (Windows keeps it at the root, not under lib\)" }
        else { Get-OrtPluginEpExportFinding -Path $plugin.FullName -ForbidProviderBridge }
        foreach ($rel in 'LICENSE', 'licenses\AMDMIGraphX\LICENSE') {
            if (-not (Test-Path -LiteralPath (Join-Path $EpRoot $rel) -PathType Leaf)) { "$rel is missing under $EpRoot" }
        }
        Get-OrtAmdgpuProvenanceFinding -Path (Join-Path $EpRoot 'provenance.txt')
    )
}

function Get-FfmpegSmokeListingCheck {
    param([switch]$Nvidia, [switch]$CrossTarget, [switch]$Rocm)
    $nativeDefault = -not $CrossTarget -and -not $Rocm
    if ($Nvidia -or $nativeDefault) {
        @{ Listing = '-encoders'; Expect = @('h264_nvenc', 'hevc_nvenc'); Name = 'ffmpeg NVENC encoders present (h264_nvenc + hevc_nvenc)'; Failure = 'ffmpeg -encoders did not list h264_nvenc/hevc_nvenc (NVENC not built -- nv-codec-headers step skipped?)' }
        @{ Listing = '-decoders'; Expect = @('h264_cuvid'); Name = 'ffmpeg CUVID/NVDEC decoders present (h264_cuvid)'; Failure = 'ffmpeg -decoders did not list h264_cuvid (NVDEC/CUVID not built)' }
    }
    if ($nativeDefault) {
        @{ Listing = '-encoders'; Expect = @('h264_amf', 'hevc_amf'); Name = 'ffmpeg AMF encoders present (h264_amf + hevc_amf)'; Failure = 'ffmpeg -encoders did not list h264_amf/hevc_amf (AMF headers not fetched, or --enable-amf dropped)' }
    }
    # libvpl is one of Build-FfmpegCodecs.ps1's static codecs, built on every native amd64 lane, rocm included.
    if (-not $CrossTarget) {
        @{ Listing = '-encoders'; Expect = @('h264_qsv', 'hevc_qsv', 'av1_qsv'); Name = 'ffmpeg Intel QSV encoders present (h264_qsv + hevc_qsv + av1_qsv)'; Failure = 'ffmpeg -encoders did not list the QSV encoders (libvpl not built, or --enable-libvpl dropped)' }
        @{ Listing = '-decoders'; Expect = @('h264_qsv', 'hevc_qsv'); Name = 'ffmpeg Intel QSV decoders present (h264_qsv + hevc_qsv)'; Failure = 'ffmpeg -decoders did not list h264_qsv/hevc_qsv (libvpl not built, or --enable-libvpl dropped)' }
    }
}

function Get-SmokeInstallRoot {
    param([Parameter(Mandatory)][string]$Name)
    $root = [Environment]::GetEnvironmentVariable($Name)
    if ($root) { Assert-DirectoryExists -Path $root -Description $Name }
    else { Skip-Test "$Name not set" }
    return $root
}

function Get-SmokeExistingInstallRoot {
    param([Parameter(Mandatory)][string]$Name)
    $root = [Environment]::GetEnvironmentVariable($Name)
    if ($root -and (Test-Path $root)) { return $root }
    return $null
}

function Set-SmokeSourceFiles {
    param([Parameter(Mandatory)][string]$Directory, [Parameter(Mandatory)][System.Collections.IDictionary]$Files)
    foreach ($name in $Files.Keys) { Set-Content -LiteralPath (Join-Path $Directory $name) -Value $Files[$name] -Encoding ASCII }
}

function Find-SmokeArtifact {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Filter)
    Get-ChildItem -Path $Root -Filter $Filter -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
}

function Get-SmokeArtifactDirectory {
    param([Parameter(Mandatory)][string]$EnvironmentName, [Parameter(Mandatory)][string]$Filter)
    $root = [Environment]::GetEnvironmentVariable($EnvironmentName)
    if (-not $root) { return $null }
    $artifact = Find-SmokeArtifact -Root $root -Filter $Filter
    if ($artifact) { return $artifact.DirectoryName }
    return $null
}

function Resolve-SmokeCompanion {
    param([Parameter(Mandatory)][string]$ScriptRoot, [Parameter(Mandatory)][string]$Name)
    @((Join-Path $ScriptRoot $Name), (Join-Path 'C:\temp\scripts' $Name)) | Where-Object { Test-Path $_ } | Select-Object -First 1
}

function Invoke-WithSmokeScratch {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Body)
    $directory = [IO.Directory]::CreateTempSubdirectory("kataglyphis-smoke-$Name-").FullName
    try { & $Body $directory } finally { Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction Stop }
}

function Test-SmokeNativeSection {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$TargetArch, [switch]$CrossTarget)
    if (-not $CrossTarget) { return $true }
    Skip-Test "section $Name skipped on the $TargetArch cross lane: it executes the aarch64 payload, impossible on an x64 host"
    return $false
}

function Assert-SmokeCommandOutput {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Command,
        [string[]]$ArgumentList = @(),
        [string[]]$ExpectMatch = @(),
        [Parameter(Mandatory)][string]$FailMessage
    )
    $outputTest = Get-Command Test-SmokeCommandOutput
    Assert-Test -Name $Name -FailMessage $FailMessage -Condition {
        & $outputTest -Command $Command -ArgumentList $ArgumentList -ExpectMatch $ExpectMatch
    }.GetNewClosure()
}

function Test-SmokeCommandOutput {
    param([Parameter(Mandatory)][string]$Command, [string[]]$ArgumentList = @(), [string[]]$ExpectMatch = @())
    $output = & $Command @ArgumentList 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { return $false }
    foreach ($pattern in $ExpectMatch) { if ($output -notmatch $pattern) { return $false } }
    return $true
}

function Test-SmokeCompiledArtifact {
    param([Parameter(Mandatory)][string]$Compiler, [string[]]$ArgumentList = @(), [Parameter(Mandatory)][string]$OutputPath)
    & $Compiler @ArgumentList 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $OutputPath -PathType Leaf)) { return $false }
    return (Get-Item -LiteralPath $OutputPath).Length -gt 0
}

function Invoke-SmokeCompilation {
    param(
        [Parameter(Mandatory)][string]$WorkName,
        [Parameter(Mandatory)][string]$SourceName,
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$OutputName,
        [Parameter(Mandatory)][string]$Compiler,
        [string[]]$ArgumentList = @(),
        [string[]]$AfterArgument = @()
    )
    $artifactTest = Get-Command Test-SmokeCompiledArtifact
    Invoke-WithSmokeScratch -Name $WorkName -Body { param($directory)
        $sourcePath = Join-Path $directory $SourceName
        $outputPath = Join-Path $directory $OutputName
        [IO.File]::WriteAllText($sourcePath, $Source, [Text.Encoding]::ASCII)
        $compileArgs = @($ArgumentList) + @($sourcePath, '-o', $outputPath) + @($AfterArgument)
        return & $artifactTest -Compiler $Compiler -ArgumentList $compileArgs -OutputPath $outputPath
    }.GetNewClosure()
}

function Assert-NativeLinkRun {
    # Compile, link and run a tiny TU: existence checks miss dependent DLLs, CRT mismatches and ABI breaks.
    param(
        [string]$Name,
        [string]$WorkName,        # unique temp-dir suffix
        [string]$Source,          # C++ source text
        [string[]]$IncludeDirs,
        [string]$LibDir,
        [string]$LibName,
        [string]$DllDir,          # prepended to PATH so the DLL resolves at run
        [string]$ExpectMatch,     # regex the program's stdout must match
        [string]$FailMessage,
        # Cross lane: assert the exe's PE machine instead of running it, as an aarch64 exe cannot run here.
        [switch]$CrossLinkOnly
    )
    $work = $WorkName; $body = $Source; $incs = $IncludeDirs
    $ldir = $LibDir; $lname = $LibName; $ddir = $DllDir; $expect = $ExpectMatch
    $cross = $CrossLinkOnly.IsPresent
    $targetFlag = if ($cross) { "/clang:--target=$(Get-ClangTargetTriple)" } else { $null }
    $expectMachine = if ($cross) { Get-PeMachineType } else { 0 }
    $withEnvironment = Get-Command Invoke-WithProcessEnvironment
    Assert-Test -Name $Name -Condition {
        $d = Join-Path $env:TEMP "kataglyphis-smoke-$work"
        New-Item -Path $d -ItemType Directory -Force | Out-Null
        $src = Join-Path $d 'main.cpp'
        Set-Content -Path $src -Value $body -Encoding ASCII
        $exe = Join-Path $d 'main.exe'
        $clangArgs = @($src, '/std:c++17', '/EHsc', '/nologo')
        if ($targetFlag) { $clangArgs += $targetFlag }
        foreach ($i in $incs) { $clangArgs += "/I$i" }
        $clangArgs += @("/Fe$exe", '/link', "/LIBPATH:$ldir", $lname)
        & clang-cl @clangArgs 2>&1 | Out-Null
        $ok = $false
        if (($LASTEXITCODE -eq 0) -and (Test-Path $exe)) {
            if ($cross) {
                try { $ok = ((Get-PeFileMachine -Path $exe) -eq $expectMachine) } catch { $ok = $false }
            } else {
                $result = & $withEnvironment -Environment @{ PATH = "$ddir;$env:PATH" } -ScriptBlock {
                    $out = (& $exe 2>&1 | Out-String)
                    [pscustomobject]@{ Output = $out; ExitCode = $LASTEXITCODE }
                }.GetNewClosure()
                $ok = ($result.ExitCode -eq 0) -and ($result.Output -match $expect)
            }
        }
        Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue
        return $ok
    }.GetNewClosure() -FailMessage $FailMessage
}

# One superset definition: an Add-Type type is session-global, so the first definition loaded would win.
function Initialize-KataNativeProbe {
    if ('KataNativeProbe' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class KataNativeProbe {
    [DllImport("kernel32", SetLastError=true, CharSet=CharSet.Unicode)] public static extern IntPtr LoadLibraryW(string p);
    [DllImport("kernel32", SetLastError=true)] public static extern bool FreeLibrary(IntPtr h);
    [DllImport("kernel32", SetLastError=true)] public static extern IntPtr GetProcAddress(IntPtr h, string n);
}
'@
}

function Invoke-SmokeDllProbe {
    param([string]$Path, [string[]]$DependencyDirs = @(), [string]$Export = '')
    Invoke-WithProcessEnvironment -Environment @{ PATH = ((@((Split-Path $Path)) + $DependencyDirs) -join ';') + ';' + $env:PATH } -ScriptBlock {
        $h = [KataNativeProbe]::LoadLibraryW($Path)
        if ($h -eq [IntPtr]::Zero) {
            return [pscustomobject]@{ Loaded = $false; ExportPresent = $false; ErrorCode = [Runtime.InteropServices.Marshal]::GetLastWin32Error() }
        }
        $exportPresent = -not $Export -or ([KataNativeProbe]::GetProcAddress($h, $Export) -ne [IntPtr]::Zero)
        [void][KataNativeProbe]::FreeLibrary($h)
        return [pscustomobject]@{ Loaded = $true; ExportPresent = $exportPresent; ErrorCode = 0 }
    }.GetNewClosure()
}

function Assert-DllLoads {
    # LoadLibrary proves the whole dependent-DLL chain resolves, for libs whose headers are awkward to compile against.
    param(
        [string]$Name,
        [string]$DllPath,
        [string[]]$DependencyDirs = @(),
        [string]$Export = '',
        [string]$FailMessage
    )
    $dllPath = $DllPath; $depDirs = $DependencyDirs; $export = $Export
    $probeDll = Get-Command Invoke-SmokeDllProbe
    # Outside the closure: GetNewClosure's dynamic module cannot see this module's private functions.
    Initialize-KataNativeProbe
    Assert-Test -Name $Name -Condition {
        if (-not (Test-Path $dllPath)) { return $false }
        $result = & $probeDll -Path $dllPath -DependencyDirs $depDirs -Export $export
        return $result.Loaded -and $result.ExportPresent
    }.GetNewClosure() -FailMessage $FailMessage
}

function Assert-EnvVarSet {
    param([string]$Name, [string]$ExpectedPrefix = '')
    # Renamed captures: Assert-Test's own $Name shadows this one under dynamic scoping.
    $envName = $Name
    $envPrefix = $ExpectedPrefix
    Assert-Test -Name "Env var $Name" -Condition {
        $val = [Environment]::GetEnvironmentVariable($envName)
        if ([string]::IsNullOrWhiteSpace($val)) { return $false }
        if ($envPrefix) { return $val -like "$envPrefix*" }
        return $true
    }.GetNewClosure() -FailMessage "$Name is not set or doesn't match expected prefix"
}

function Assert-AllDllsLoad {
    # Every shipped DLL, not a sample: only a load test catches a broken dependency chain; -Allow lists by-design failures.
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Root,
        [string[]]$DependencyDirs = @(),
        [string[]]$Allow = @(),
        [int]$MinimumChecked = 1
    )
    # Probed here, not in the condition: -FailMessage is evaluated at call time and would miss the results.
    Initialize-KataNativeProbe
    $problems = @()
    $checked = 0
    if (-not (Test-Path $Root)) {
        $problems += "root not found: $Root"
    } else {
        $dlls = @(Get-ChildItem -LiteralPath $Root -Recurse -Filter '*.dll' -File -ErrorAction SilentlyContinue)
        # Rot guard, counted after -Allow, so an empty or fully allow-listed root cannot pass vacuously.
        $candidates = @($dlls | Where-Object { $Allow -notcontains $_.Name })
        if ($candidates.Count -lt $MinimumChecked) {
            $problems += "only $($candidates.Count) non-allow-listed DLL(s) under $Root (of $($dlls.Count) found), expected at least $MinimumChecked - wrong root, or over-broad -Allow?"
        } else {
            foreach ($d in $dlls) {
                if ($Allow -contains $d.Name) { continue }
                $checked++
                # Each DLL's own dir leads: a full-path LoadLibraryW does not search it for dependents.
                $result = Invoke-SmokeDllProbe -Path $d.FullName -DependencyDirs (@($Root) + $DependencyDirs)
                if (-not $result.Loaded) { $problems += ("{0} (Win32 {1})" -f $d.Name, $result.ErrorCode) }
            }
        }
    }
    $ok = ($problems.Count -eq 0)
    if ($ok) { Write-Host "    ($checked DLLs loaded under $Root)" -ForegroundColor DarkGray }
    Assert-Test -Name $Name -Condition { $ok }.GetNewClosure() `
        -FailMessage ("DLL load failures under {0}: {1}" -f $Root, (($problems | Select-Object -First 12) -join '; '))
}

function Get-MsixArchiveInfo {
    param([Parameter(Mandatory)][string]$Path)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entry = $zip.GetEntry('AppxManifest.xml')
        if (-not $entry) { throw "MSIX has no AppxManifest.xml: $Path" }
        $reader = [System.IO.StreamReader]::new($entry.Open())
        try { [xml]$manifest = $reader.ReadToEnd() } finally { $reader.Dispose() }
        [pscustomobject]@{ Manifest = $manifest; Entries = @($zip.Entries | ForEach-Object FullName) }
    } finally { $zip.Dispose() }
}

Export-ModuleMember -Function @(
    'Assert-AllDllsLoad'
    'Get-MsixArchiveInfo'
    'Initialize-SmokeTestRun'
    'Get-SmokeTestSummary'
    'Skip-Test'
    'Write-TestHeader'
    'Assert-Test'
    'Assert-PythonSnippet'
    'Initialize-SmokeScratch'
    'Request-SmokeAbort'
    'Assert-CommandExists'
    'Assert-FileExists'
    'Assert-DirectoryExists'
    'Assert-ArtifactPresent'
    'Test-TensorRtTreeStaged'
    'Get-TensorRtShipViolation'
    'Get-TensorRtEpGap'
    'Get-TensorRtEpBinDir'
    'Get-OrtPluginEpExportFinding'
    'Get-OrtNvidiaPluginFinding'
    'Get-OrtQnnPluginFinding'
    'Test-OrtAmdgpuPluginExpected'
    'Get-OrtAmdgpuPluginFinding'
    'Get-FfmpegSmokeListingCheck'
    'Get-SmokeInstallRoot'
    'Get-SmokeExistingInstallRoot'
    'Set-SmokeSourceFiles'
    'Find-SmokeArtifact'
    'Get-SmokeArtifactDirectory'
    'Resolve-SmokeCompanion'
    'Invoke-WithSmokeScratch'
    'Test-SmokeNativeSection'
    'Assert-SmokeCommandOutput'
    'Test-SmokeCommandOutput'
    'Test-SmokeCompiledArtifact'
    'Invoke-SmokeCompilation'
    'Assert-NativeLinkRun'
    'Assert-DllLoads'
    'Assert-EnvVarSet'
)
