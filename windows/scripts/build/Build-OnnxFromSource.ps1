# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

param(
    [string]$SourceDir = 'C:\temp\onnx-src',
    [string]$InstallDir = '',
    [string]$OnnxVersion = '',
    # rocm-lane WebGPU spike only: the Dawn tree and the DXC release, removed after the wheel.
    [string]$WebGpuWorkDir = 'C:\temp\ort-webgpu'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'  # fail-fast before module import

# Shared assets sit beside this script in a flat container mount, one level up in the repo.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$modulePath = Join-Path $scriptAssetRoot 'modules\WindowsSourceBuild.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }
Import-Module (Resolve-SourceBuildLeafModule -AssetRoot $scriptAssetRoot -Name 'WindowsNativeProvenance.Common.psm1') -DisableNameChecking
# Get-OrtPluginEpExportGap is not re-exported through WindowsSourceBuild.Common.
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsTargetArch.Common.psm1') -DisableNameChecking

# rocm-lane WebGPU EP spike; see docs/windows-rocm.md § ONNX Runtime WebGPU EP (rocm lane, spike).
function Get-OrtWebGpuPlan {
    param([Parameter(Mandatory)][hashtable]$GpuEnv, [bool]$Cross, [AllowEmptyString()][string]$SpikeFlag)
    if ($SpikeFlag -notin @('', '0', '1')) { throw "ORT_WEBGPU must be '0' or '1', got '$SpikeFlag'" }
    $onLane = [bool]($GpuEnv.HasRocm -and -not $Cross)
    if ($SpikeFlag -eq '1' -and -not $onLane) {
        throw "ORT_WEBGPU=1 but GPU_TYPE is '$($GpuEnv.GpuType)'$(if ($Cross) { ' on the cross lane' }): the WebGPU EP spike is rocm-lane only"
    }
    return [pscustomobject]@{ OnLane = $onLane; WebGpu = ($onLane -and $SpikeFlag -eq '1') }
}

# Shape-checked: a stage solved without the driver sees the valueless ARGs empty and must refuse.
function Get-OrtWebGpuPin {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Source)
    $shape = [ordered]@{
        DAWN_VERSION = '^v\d{8}\.\d{6}$'; DAWN_SHA256 = '^[0-9a-fA-F]{64}$'
        DXC_VERSION = '^v\d+\.\d+\.\d+(\.\d+)?$'; DXC_ASSET = '^dxc_\d{4}_\d{2}_\d{2}\.zip$'; DXC_SHA256 = '^[0-9a-fA-F]{64}$'
    }
    $pin = [ordered]@{}
    foreach ($name in $shape.Keys) {
        $value = "$($Source["ORT_WEBGPU_WINDOWS_$name"])".Trim()
        if ($value -notmatch $shape[$name]) {
            throw "ORT_WEBGPU_WINDOWS_$name is '$value' (want $($shape[$name])): the driver forwards the pins on -Variant rocm (Get-BkRocmStageArg)"
        }
        $pin[$name] = $value
    }
    return [pscustomobject]$pin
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

# ORT's cmake/deps.txt dawn row: it must fetch exactly the pinned tag, and its SHA1 is ORT's own pin.
function Get-OrtDawnDepsEntry {
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$DepsLine, [Parameter(Mandatory)][string]$DawnVersion)
    $entry = Get-OrtDepsRow -DepsLine $DepsLine -Name 'dawn'
    $want = "https://github.com/google/dawn/archive/refs/tags/$DawnVersion.zip"
    if ($entry.Url -ne $want) { throw "ORT's cmake/deps.txt fetches Dawn from '$($entry.Url)', not '$want': re-derive ORT_WEBGPU_WINDOWS_DAWN_* for this ORT" }
    return $entry
}

# ORT's cmake/deps.txt kleidiai row: the tarball ORT itself pins for onnxruntime_USE_KLEIDIAI.
function Get-OrtKleidiaiDepsEntry {
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$DepsLine)
    $entry = Get-OrtDepsRow -DepsLine $DepsLine -Name 'kleidiai'
    if ($entry.Url -notmatch '^https://github\.com/ARM-software/kleidiai/archive/refs/tags/v[\d.]+\.tar\.gz$') { throw "ORT's cmake/deps.txt fetches KleidiAI from '$($entry.Url)', not an ARM-software/kleidiai release tag" }
    return $entry
}

# Every arm64 kernel's GNU twin, KleidiAI's and MLAS's, minus the ELF-only .type/.size: docs/windows-clang-cl.md § Arm64 assembly with clang.
function Get-GnuArm64AsmWrapper {
    param([Parameter(Mandatory)][string]$Triple)
    # Every extension any arm64 kernel uses; -march only gates what assembles, the encodings stay the same.
    $march = 'armv9.2-a+sve2p1+sme2+i8mm+bf16+fp16+dotprod'
    return (@(
            '#requires -Version 7.0',
            'param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Object)',
            "& clang --target=$Triple -E -P -x assembler-with-cpp -U_MSC_VER -o `"`$Object.i`" `$Source",
            'if ($LASTEXITCODE) { exit $LASTEXITCODE }',
            '[IO.File]::WriteAllLines("$Object.s", ([IO.File]::ReadAllLines("$Object.i") -replace ''(^|;)\s*\.(type|size)\s[^;]*'', ''$1''))',
            "& clang --target=$Triple '-march=$march' -c `"`$Object.s`" -o `$Object",
            'exit $LASTEXITCODE'
        ) -join "`n") + "`n"
}

function Write-GnuArm64AsmWrapper {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Triple)
    $null = [System.IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    [System.IO.File]::WriteAllText($Path, (Get-GnuArm64AsmWrapper -Triple $Triple), [System.Text.Encoding]::ASCII)
    return $Path
}

# A vendor line that moved or doubled must fail the patch, not let it edit the wrong site.
function Edit-SoleRegexMatch {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$Pattern,
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$What,
        [Parameter(Mandatory)][scriptblock]$Replace
    )
    $found = [regex]::Matches($Text, $Pattern)
    if ($found.Count -ne 1) { throw "$Source has $($found.Count) $What, expected exactly one" }
    $m = $found[0]
    return $Text.Substring(0, $m.Index) + (& $Replace $m) + $Text.Substring($m.Index + $m.Length)
}

# ORT runs MSVC's cl /P, then armasm64, on each arm64 kernel; this rule assembles the kernel's GNU twin under aarch64/.
function Edit-MlasArm64AsmRule {
    param(
        [Parameter(Mandatory)][string]$CMakeText,
        [Parameter(Mandatory)][string]$WrapperPath
    )
    if ($CMakeText -match 'asm_gnu_filename') { throw 'onnxruntime_mlas.cmake already maps arm64 kernels to their GNU twins: patch a fresh clone' }
    $commands = '(?m)^(?<indent>[ \t]*)cl\.exe \$\{PREPROCESS_ARMASM_FLAGS\} /P \$\{asm_filename\} /Fi\$\{preprocess_filename\}[ \t]*\r?\n[ \t]*COMMAND[ \t]*\r?\n[ \t]*armasm64\.exe \$\{ARMASM_FLAGS\} \$\{preprocess_filename\} \$\{obj_filename\}[ \t]*(?=\r?$)'
    $base = '(?m)^(?<indent>[ \t]*)get_filename_component\(asm_filename_base \$\{asm_filename\} NAME_WLE\)[ \t]*(?=\r?$)'
    $eol = if ($CMakeText.Contains("`r`n")) { "`r`n" } else { "`n" }
    $command = "pwsh -NoProfile -NonInteractive -File $($WrapperPath -replace '\\', '/') `${asm_gnu_filename} `${obj_filename}"
    $text = Edit-SoleRegexMatch -Text $CMakeText -Pattern $commands -Source 'onnxruntime_mlas.cmake' -What "matches for /$commands/" -Replace { param($m) $m.Groups['indent'].Value + $command }
    return Edit-SoleRegexMatch -Text $text -Pattern $base -Source 'onnxruntime_mlas.cmake' -What "matches for /$base/" -Replace {
        param($m)
        $i = $m.Groups['indent'].Value
        (@($m.Value,
            ($i + 'string(REGEX REPLACE "/arm64/([^/]+)\\.asm$" "/aarch64/\\1.S" asm_gnu_filename "${asm_filename}")'),
            ($i + 'if(NOT EXISTS "${asm_gnu_filename}")'),
            ($i + '  message(FATAL_ERROR "MLAS kernel ${asm_filename} has no GNU twin at ${asm_gnu_filename}")'),
            ($i + 'endif()')) -join $eol)
    }
}

function Initialize-OrtMlasArm64Asm {
    param([Parameter(Mandatory)][string]$OrtSourceDir, [Parameter(Mandatory)][string]$Wrapper)
    $cml = Join-Path $OrtSourceDir 'cmake\onnxruntime_mlas.cmake'
    [System.IO.File]::WriteAllText($cml, (Edit-MlasArm64AsmRule -CMakeText ([System.IO.File]::ReadAllText($cml)) -WrapperPath $Wrapper))
    Write-Host "MLAS arm64 kernels -> their aarch64/*.S twins through $Wrapper"
}

# The configure output: no armasm64 left, and MLAS's kernels and KleidiAI's .S both go through the wrapper.
function Assert-OrtArm64AsmRoute {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Wrapper, [Parameter(Mandatory)][string]$ConfigureLog)
    $ninja = Join-Path $BuildDir 'build.ninja'
    $rules = Join-Path $BuildDir 'CMakeFiles\rules.ninja'
    $leaf = Split-Path -Leaf $Wrapper
    $routes = @(
        @{ In = @($ninja, $rules); Pattern = 'armasm64'; Present = $false; Fail = '{0} Ninja line(s) still run armasm64, first: {1}' },
        @{ In = @($rules); Pattern = [regex]::Escape($leaf); Present = $true; Fail = "KleidiAI's ASM_MARMASM rule in $rules is not $Wrapper`: FETCHCONTENT_SOURCE_DIR_KLEIDIAI or the rule patch did not take" },
        @{ In = @($ninja); Pattern = "$([regex]::Escape($leaf)).*[/\\]aarch64[/\\]\w+\.S"; Present = $true; Fail = "build.ninja assembles no MLAS kernel through $leaf`: the onnxruntime_mlas.cmake rule did not take" }
    )
    foreach ($route in $routes) {
        $lines = @(Select-String -LiteralPath $route.In -Pattern $route.Pattern)
        $first = if ($lines.Count) { $lines[0].Line.Trim() } else { '' }
        if (($lines.Count -gt 0) -ne $route.Present) { throw (($route.Fail -f $lines.Count, $first) + " -- see $ConfigureLog") }
    }
    Write-Host "ORT: MLAS's arm64 kernels and KleidiAI assemble with clang through $leaf; no armasm64"
}

# Set right after KleidiAI's enable_language(ASM_MARMASM), which replaces a -D or a rules override.
function Edit-KleidiaiMarmasmRule {
    param(
        [Parameter(Mandatory)][string]$CMakeText,
        [Parameter(Mandatory)][string]$WrapperPath
    )
    # A fresh extract only: a second pass would stack a second rule and hide which one CMake reads.
    if ($CMakeText -match 'CMAKE_ASM_MARMASM_COMPILE_OBJECT') { throw 'KleidiAI CMakeLists.txt already sets CMAKE_ASM_MARMASM_COMPILE_OBJECT: patch a fresh extract, or upstream now sets its own rule -- re-check before overriding it' }
    # The match stops BEFORE the line ending, so the rule goes in after the anchor's own \r\n or \n.
    $anchor = '(?m)^(?<indent>[ \t]*)enable_language\(ASM_MARMASM\)[ \t]*(?=\r?$)'
    $command = "pwsh -NoProfile -NonInteractive -File $($WrapperPath -replace '\\', '/') <SOURCE> <OBJECT>"
    return Edit-SoleRegexMatch -Text $CMakeText -Pattern $anchor -Source 'KleidiAI CMakeLists.txt' -What 'enable_language(ASM_MARMASM) lines' -Replace {
        param($m)
        $end = $m.Index + $m.Length
        $eol = if ($end -lt $CMakeText.Length -and $CMakeText[$end] -eq "`r") { "`r`n" } else { "`n" }
        "$($m.Value)$eol$($m.Groups['indent'].Value)set(CMAKE_ASM_MARMASM_COMPILE_OBJECT `"$command`")"
    }
}

function Assert-OrtDependencyArchiveSha1 {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingBrokenHashAlgorithms', '', Justification = 'SHA1 is the pin ORT''s own deps.txt carries')]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Expected,
        [Parameter(Mandatory)][scriptblock]$FailureMessage)
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA1).Hash.ToLowerInvariant()
    if ($actual -ne $Expected) { throw (& $FailureMessage $actual $Expected) }
    return $actual
}

# ORT's own KleidiAI tarball, rule-patched for FETCHCONTENT_SOURCE_DIR_KLEIDIAI.
function Initialize-OrtKleidiaiSource {
    param(
        [Parameter(Mandatory)][string]$OrtSourceDir,
        [Parameter(Mandatory)][string]$WorkDir,
        [Parameter(Mandatory)][string]$Wrapper
    )
    $entry = Get-OrtKleidiaiDepsEntry -DepsLine @(Get-Content -LiteralPath (Join-Path $OrtSourceDir 'cmake\deps.txt'))
    Reset-SourceBuildDirectory -Path $WorkDir
    $null = [System.IO.Directory]::CreateDirectory($WorkDir)
    $archive = Join-Path $WorkDir 'kleidiai.tar.gz'
    Invoke-DownloadWithRetry -Url $entry.Url -DestinationPath $archive -Description 'KleidiAI (ORT deps.txt)'
    $sha1 = Assert-OrtDependencyArchiveSha1 -Path $archive -Expected $entry.Sha1 -FailureMessage {
        param($actual, $expected)
        "KleidiAI archive SHA1 $actual is not ORT's deps.txt pin $expected"
    }
    $root = Expand-SourceTarball -Archive $archive -Destination (Join-Path $WorkDir 'src')
    $cml = Join-Path $root 'CMakeLists.txt'
    [System.IO.File]::WriteAllText($cml, (Edit-KleidiaiMarmasmRule -CMakeText ([System.IO.File]::ReadAllText($cml)) -WrapperPath $Wrapper))
    Write-Host "KleidiAI $($entry.Url) (SHA1 $sha1) -> $root, ASM_MARMASM rule -> $Wrapper"
    return [pscustomobject]@{ SourceDir = $root; Wrapper = $Wrapper }
}

# ORT's own Dawn patches in its PATCH_COMMAND order, read from the pinned ORT rather than restated.
function Get-OrtDawnPatchName {
    param([Parameter(Mandatory)][string]$ExternalDepsText)
    $names = @([regex]::Matches($ExternalDepsText, '\$\{PROJECT_SOURCE_DIR\}/patches/dawn/([A-Za-z0-9_.-]+\.patch)') | ForEach-Object { $_.Groups[1].Value })
    if ($names.Count -eq 0) { throw 'onnxruntime_external_deps.cmake names no patches/dawn/*.patch: ORT''s Dawn PATCH_COMMAND moved' }
    return $names
}

# The Dawn DEPS entries a D3D12-only, prebuilt-DXC configure reads; Dawn's own fetcher would take 19.
function Get-OrtDawnRequiredDep {
    return @('third_party/jinja2', 'third_party/markupsafe', 'third_party/spirv-headers/src', 'third_party/spirv-tools/src')
}

# DEPS is Python: evaluated exactly as Dawn's tools/fetch_dawn_dependencies.py does, prints {path: url@commit}.
function Get-OrtDawnDepsProbeSource {
    return @'
import json, sys
class Var:
    def __init__(self, name): self.name = name
    def __add__(self, text): return self.name + text
    def __radd__(self, text): return text + self.name
scope = {}
with open(sys.argv[1], encoding="utf-8") as f:
    exec(f.read(), {"Var": Var, "Str": str}, scope)
deps, variables = scope.get("deps") or {}, scope.get("vars") or {}
out = {}
for path in sys.argv[2:]:
    entry = deps.get(path)
    url = entry.get("url") if isinstance(entry, dict) else entry
    out[path] = url.format(**variables) if isinstance(url, str) else ""
print(json.dumps(out))
'@
}

# Dawn DEPS -> {path: url@commit} for $Path: the probe above, fed to the build's Python on stdin.
function Invoke-OrtDawnDepsProbe {
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$DepsFile, [Parameter(Mandatory)][string[]]$Path)
    $json = @(Get-OrtDawnDepsProbeSource | & $Python - $DepsFile @Path) | Select-Object -Last 1
    if ($LASTEXITCODE -ne 0 -or -not "$json".StartsWith('{')) { throw "the Dawn DEPS probe exited $LASTEXITCODE without a report: $json" }
    return ConvertFrom-Json -InputObject $json -AsHashtable
}

# $Resolved is the probe's {path: url@commit}; each named path must resolve to an https URL and a full commit.
function ConvertTo-OrtDawnDepPin {
    param([Parameter(Mandatory)][AllowNull()][System.Collections.IDictionary]$Resolved, [Parameter(Mandatory)][string[]]$Path)
    $pins = [ordered]@{}
    foreach ($p in $Path) {
        $spec = if ($null -ne $Resolved) { "$($Resolved[$p])" } else { '' }
        if ($spec -notmatch '^(?<url>https://[^@\s]+)@(?<commit>[0-9a-f]{40})$') { throw "Dawn DEPS pins $p as '$spec', not https-url@40-hex-commit" }
        $pins[$p] = [pscustomobject]@{ Url = $Matches.url; Commit = $Matches.commit }
    }
    return $pins
}

# One DEPS entry, shallow-fetched by commit; the checkout must BE that commit, or the build stops.
function Save-OrtDawnDep {
    param(
        [Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$Commit,
        [int]$MaxAttempts = 3, [int]$DelaySeconds = 10
    )
    $git = "git -C ""$Dir"""
    $head = ''
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        Reset-SourceBuildDirectory -Path $Dir
        [void](New-Item -ItemType Directory -Force -Path $Dir)
        [void](Invoke-ShieldedNative -Optional -Quiet -Label "fetch $Url" -CommandLine "$git init -q 2>&1 && $git fetch -q --depth 1 ""$Url"" $Commit 2>&1 && $git checkout -q --detach FETCH_HEAD")
        $head = "$(Invoke-ShieldedNative -Optional -Quiet -Label 'rev-parse' -CommandLine "$git rev-parse HEAD" | Select-Object -Last 1)".Trim()
        if ($head -eq $Commit) { Write-Host "  [dawn dep] $Url @ $Commit"; return }
        if ($attempt -lt $MaxAttempts -and $DelaySeconds -gt 0) { Start-Sleep -Seconds $DelaySeconds }
    }
    throw "Dawn dependency $Url@$Commit is at '$head' after $MaxAttempts attempt(s)"
}

# $Map turns an entry name into a relative path, or $null to skip; nothing may land outside $Destination.
function Expand-OrtZipMember {
    param([Parameter(Mandatory)][string]$Zip, [Parameter(Mandatory)][string]$Destination, [Parameter(Mandatory)][scriptblock]$Map)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $root = [System.IO.Path]::GetFullPath($Destination).TrimEnd('\') + '\'
    $written = [System.Collections.Generic.List[string]]::new()
    $archive = [System.IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName -replace '\\', '/'
            if ($name.EndsWith('/')) { continue }
            $rel = & $Map $name
            if (-not $rel) { continue }
            $out = [System.IO.Path]::GetFullPath((Join-Path $root $rel))
            if (-not $out.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { throw "zip member '$name' of $Zip would land outside $Destination" }
            [void](New-Item -ItemType Directory -Force -Path ([System.IO.Path]::GetDirectoryName($out)))
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $out, $true)
            $written.Add($name)
        }
    } finally { $archive.Dispose() }
    return @($written)
}

# The DXC release's x64 dxcompiler.dll, the import lib Dawn's target links and the licence texts; all five must exist.
function Expand-OrtWebGpuDxc {
    param([Parameter(Mandatory)][string]$Zip, [Parameter(Mandatory)][string]$Destination)
    $members = [ordered]@{
        'bin/x64/dxcompiler.dll' = 'dxcompiler.dll'; 'lib/x64/dxcompiler.lib' = 'dxcompiler.lib'
        'LICENSE-LLVM.txt' = 'licenses\LICENSE-LLVM.txt'; 'LICENSE-MS.txt' = 'licenses\LICENSE-MS.txt'; 'LICENCE-MIT.txt' = 'licenses\LICENCE-MIT.txt'
    }
    $got = @(Expand-OrtZipMember -Zip $Zip -Destination $Destination -Map { param($n) $members[$n] }.GetNewClosure())
    $missing = @($members.Keys | Where-Object { $got -notcontains $_ })
    if ($missing.Count -gt 0) { throw "the DXC zip $Zip lacks $($missing -join ', ')" }
}

# The Dawn archive minus its top directory and test/ (70k files ORT also deletes).
function Expand-OrtDawnArchive {
    param([Parameter(Mandatory)][string]$Zip, [Parameter(Mandatory)][string]$Destination)
    $got = @(Expand-OrtZipMember -Zip $Zip -Destination $Destination -Map {
            param($n)
            $rel = ($n -split '/', 2)[1]
            if ($rel -and $rel -notmatch '^test/') { $rel }
        })
    if (@($got | Where-Object { $_ -match '^[^/]+/CMakeLists\.txt$' }).Count -eq 0) { throw "the Dawn archive $Zip has no top-level CMakeLists.txt" }
}

# Building DXC needs ATL, which the image lacks; DAWN_USE_BUILT_DXC stays ON so Dawn keeps its DXC path.
function Invoke-DawnPrebuiltDxcPatch {
    param([Parameter(Mandatory)][string]$DawnSrc)
    $cmake = @'
if (DAWN_USE_BUILT_DXC AND DAWN_PREBUILT_DXC_DIR)
    # [ANTfrastructure prebuilt DXC] the pinned release's dxcompiler.dll stands in for a DXC build.
    message(STATUS "Dawn: prebuilt DXC from ${DAWN_PREBUILT_DXC_DIR}")
    add_library(dxcompiler SHARED IMPORTED GLOBAL)
    set_target_properties(dxcompiler PROPERTIES
        IMPORTED_LOCATION "${DAWN_PREBUILT_DXC_DIR}/dxcompiler.dll"
        IMPORTED_IMPLIB "${DAWN_PREBUILT_DXC_DIR}/dxcompiler.lib")
elseif (DAWN_USE_BUILT_DXC)
    AddSubdirectoryDXC()
endif()
'@
    $path = Join-Path $DawnSrc 'third_party\CMakeLists.txt'
    $applied = Invoke-InlineRegexPatch -Path $path -Require -Description 'Dawn: prebuilt DXC targets' `
        -SkipIfMatch 'ANTfrastructure prebuilt DXC' `
        -Pattern '(?m)^if \(DAWN_USE_BUILT_DXC\)\r?\n[ \t]+AddSubdirectoryDXC\(\)\r?\nendif\(\)' `
        -Replacement $cmake.TrimEnd() `
        -AssertGone '(?m)^if \(DAWN_USE_BUILT_DXC\)\r?\n[ \t]+AddSubdirectoryDXC\(\)'
    if (-not $applied) { throw "$path : the 'if (DAWN_USE_BUILT_DXC) AddSubdirectoryDXC() endif()' block moved; re-derive Invoke-DawnPrebuiltDxcPatch" }
}

# ORT applies its Dawn patches with GNU patch, fuzz included (five of the six need fuzz at v1.31.0, which git apply lacks).
function Resolve-GnuPatchExe {
    $onPath = Get-Command patch.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onPath) { return $onPath.Source }
    $core = "$(& git --exec-path 2>$null)".Trim()
    if ($core) {
        $candidate = Join-Path (Split-Path (Split-Path (Split-Path $core -Parent) -Parent) -Parent) 'usr\bin\patch.exe'
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    throw 'GNU patch.exe is neither on PATH nor in <git>\usr\bin: ORT''s Dawn patches need it'
}

# Every WebGPU input is pinned (Dawn, ORT's patches, four DEPS commits, DXC); nothing else is fetched.
function Initialize-OrtWebGpuInput {
    param([Parameter(Mandatory)][string]$OrtSourceDir, [Parameter(Mandatory)][string]$WorkDir, [Parameter(Mandatory)][string]$Python)
    $pin = Get-OrtWebGpuPin -Source ([Environment]::GetEnvironmentVariables())
    $entry = Get-OrtDawnDepsEntry -DepsLine @(Get-Content -LiteralPath (Join-Path $OrtSourceDir 'cmake\deps.txt')) -DawnVersion $pin.DAWN_VERSION
    Reset-SourceBuildDirectory -Path $WorkDir
    [void](New-Item -ItemType Directory -Force -Path $WorkDir)
    $zip = Join-Path $WorkDir 'dawn.zip'
    Invoke-DownloadWithRetry -Url $entry.Url -DestinationPath $zip -ExpectedSha256 $pin.DAWN_SHA256 -ExpectSignature 'PK' -Description "Dawn $($pin.DAWN_VERSION)"
    [void](Assert-OrtDependencyArchiveSha1 -Path $zip -Expected $entry.Sha1 -FailureMessage {
        param($actual, $expected)
        "Dawn archive SHA1 $actual is not ORT's deps.txt $expected, yet its SHA256 matched: re-measure ORT_WEBGPU_WINDOWS_DAWN_SHA256"
    })
    $dawnSrc = Join-Path $WorkDir 'dawn'
    Expand-OrtDawnArchive -Zip $zip -Destination $dawnSrc
    $patchExe = Resolve-GnuPatchExe
    $depsCmake = [System.IO.File]::ReadAllText((Join-Path $OrtSourceDir 'cmake\external\onnxruntime_external_deps.cmake'))
    foreach ($name in (Get-OrtDawnPatchName -ExternalDepsText $depsCmake)) {
        $patch = Join-Path $OrtSourceDir "cmake\patches\dawn\$name"
        [void](Invoke-ShieldedNative -Label "ORT Dawn patch $name" -CommandLine "cd /d ""$dawnSrc"" && ""$patchExe"" --batch --binary --ignore-whitespace -p1 -i ""$patch""")
    }
    Invoke-DawnPrebuiltDxcPatch -DawnSrc $dawnSrc
    $required = Get-OrtDawnRequiredDep
    $deps = ConvertTo-OrtDawnDepPin -Resolved (Invoke-OrtDawnDepsProbe -Python $Python -DepsFile (Join-Path $dawnSrc 'DEPS') -Path $required) -Path $required
    foreach ($p in $deps.Keys) { Save-OrtDawnDep -Dir (Join-Path $dawnSrc ($p -replace '/', '\')) -Url $deps[$p].Url -Commit $deps[$p].Commit }
    $dxcZip = Join-Path $WorkDir $pin.DXC_ASSET
    Invoke-DownloadWithRetry -Url "https://github.com/microsoft/DirectXShaderCompiler/releases/download/$($pin.DXC_VERSION)/$($pin.DXC_ASSET)" `
        -DestinationPath $dxcZip -ExpectedSha256 $pin.DXC_SHA256 -ExpectSignature 'PK' -Description "DXC $($pin.DXC_VERSION)"
    $dxcDir = Join-Path $WorkDir 'dxc'
    Expand-OrtWebGpuDxc -Zip $dxcZip -Destination $dxcDir
    Remove-Item -LiteralPath $zip, $dxcZip -Force
    return [pscustomobject]@{ Pin = $pin; DawnSrc = $dawnSrc; DxcDir = $dxcDir }
}

# Appended only on the spike: @() leaves every other lane's configure line untouched.
function Get-OrtWebGpuCmakeArgs {
    param([Parameter(Mandatory)]$Plan, [string]$DawnSrc = '', [string]$DxcDir = '')
    if (-not $Plan.WebGpu) { return @() }
    # The plugin EP linked into onnxruntime.dll: it registers itself as WebGpuExecutionProvider, so GenAI needs no registration call.
    return @('-Donnxruntime_USE_WEBGPU=ON', '-Donnxruntime_USE_EP_API_ADAPTERS=ON', '-Donnxruntime_WEBGPU_STATIC_PLUGIN=ON',
        '-Donnxruntime_ENABLE_DAWN_BACKEND_D3D12=ON', '-Donnxruntime_ENABLE_DAWN_BACKEND_VULKAN=OFF',
        "-Donnxruntime_CUSTOM_DAWN_SRC_PATH=$($DawnSrc -replace '\\', '/')", "-DDAWN_PREBUILT_DXC_DIR:PATH=$($DxcDir -replace '\\', '/')")
}

# One finding per CMakeCache key whose value is not the wanted one; an absent key reads <unset>.
function Get-OrtCacheValueFinding {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$CacheText, [Parameter(Mandatory)][System.Collections.IDictionary]$Want, [Parameter(Mandatory)][string]$Label)
    foreach ($k in $Want.Keys) {
        $m = [regex]::Match($CacheText, "(?m)^$k(?::[A-Z]+)?=(.*?)\r?$")
        $got = if ($m.Success) { $m.Groups[1].Value.Trim() } else { '<unset>' }
        if ($got -ne $Want[$k]) { "${Label}: CMakeCache has $k=$got, want $($Want[$k])" }
    }
}

# After configure: the spike's switches took, the prebuilt-DXC branch ran, and Dawn fetched nothing itself.
function Get-OrtWebGpuConfigureFinding {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$CacheText, [Parameter(Mandatory)][AllowEmptyString()][string]$LogText)
    $want = [ordered]@{ onnxruntime_USE_WEBGPU = 'ON'; onnxruntime_USE_EP_API_ADAPTERS = 'ON'; onnxruntime_WEBGPU_STATIC_PLUGIN = 'ON'
        DAWN_FETCH_DEPENDENCIES = 'OFF'; DAWN_USE_BUILT_DXC = 'ON'; DAWN_ENABLE_D3D12 = 'ON'; DAWN_ENABLE_VULKAN = 'OFF' }
    Get-OrtCacheValueFinding -CacheText $CacheText -Want $want -Label 'WebGPU EP'
    if ($LogText -notmatch 'Dawn: prebuilt DXC from ') { 'WebGPU EP: the configure never took the prebuilt-DXC branch (Dawn would build DXC, which needs ATL)' }
    if ($LogText -match 'Running fetch_dawn_dependencies') { 'WebGPU EP: Dawn ran fetch_dawn_dependencies, a fetch this build does not pin' }
}

# cmake --install skips Dawn's dxcompiler.dll; onnxruntime.dll must load it at run time, as upstream does.
function Install-OrtWebGpuRuntime {
    param([Parameter(Mandatory)][string]$DxcDir, [Parameter(Mandatory)][string]$OrtInstallDir)
    $bin = Join-Path $OrtInstallDir 'bin'
    $ortDll = Join-Path $bin 'onnxruntime.dll'
    if (-not (Test-Path -LiteralPath $ortDll -PathType Leaf)) { throw "WebGPU EP: $ortDll missing after the install" }
    $linked = @(Get-PeImportNames -Path $ortDll -IncludeDelayLoad | Where-Object { $_ -in @('dxcompiler.dll', 'dxil.dll') })
    if ($linked.Count -gt 0) { throw "onnxruntime.dll imports $($linked -join ', '): Dawn must open DXC at run time, not at load time" }
    Copy-Item -LiteralPath (Join-Path $DxcDir 'dxcompiler.dll') -Destination $bin -Force
    $sha = @{ 'dxcompiler.dll' = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $bin 'dxcompiler.dll')).Hash.ToLowerInvariant() }
    $licences = Join-Path $OrtInstallDir 'licenses\directx-shader-compiler'
    [void](New-Item -ItemType Directory -Force -Path $licences)
    Copy-Item -Path (Join-Path $DxcDir 'licenses\*') -Destination $licences -Force
    return $sha
}

# The installed wheel (native lane): does it list the EP, is capi's dxcompiler.dll the staged one, does it carry DXC's notice?
function Get-OrtWebGpuWheelFinding {
    param([AllowNull()][hashtable]$Report, [Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$DllSha256)
    if ($null -eq $Report) { return 'WebGPU EP: the wheel probe printed no report' }
    if ($Report['error']) { return "WebGPU EP: the installed wheel does not import: $($Report['error'])" }
    Get-OrtPluginRegistrationFinding -Report $Report | ForEach-Object { "WebGPU EP: $_" }
    $capi = if ($Report['dlls'] -is [System.Collections.IDictionary]) { $Report['dlls'] } else { @{} }
    $want = "$($DllSha256['dxcompiler.dll'])"
    if ($want -cnotmatch '^[0-9a-f]{64}$') { "WebGPU EP: the staged dxcompiler.dll hash is '$want', not a SHA256: nothing to hold capi's copy to" }
    elseif ("$($capi['dxcompiler.dll'])" -cne $want) { "WebGPU EP: onnxruntime\capi\dxcompiler.dll is '$($capi['dxcompiler.dll'])', the staged dxcompiler.dll is $want" }
    # Since ORT v1.31.0 Dawn takes the validator from dxcompiler.dll, so a dxil.dll in capi is a leftover.
    if ($capi.Contains('dxil.dll')) { 'WebGPU EP: onnxruntime\capi carries dxil.dll, which nothing loads since ORT v1.31.0' }
    if ($Report['dxc_notice'] -ne $true) { "WebGPU EP: the wheel's ThirdPartyNotices.txt lacks '$(Get-OrtDxcNoticeTitle)'" }
}

# The ThirdPartyNotices.txt entry title for DXC: ORT's own notices cover Dawn/Tint, not DXC.
function Get-OrtDxcNoticeTitle { return 'DirectXShaderCompiler (onnxruntime/capi/dxcompiler.dll)' }

# Appends a component's licence texts to the notices file the wheel packs, so a wheel copied out keeps them. Idempotent.
function Add-OrtWheelNotice {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Label, [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][AllowEmptyCollection()][IO.FileInfo[]]$Text)
    $notices = Join-Path $BuildDir 'onnxruntime\ThirdPartyNotices.txt'
    if (-not (Test-Path -LiteralPath $notices -PathType Leaf)) { throw "${Label}: $notices missing: ORT's POST_BUILD copy moved, the wheel would ship $Title without its licence" }
    if ([System.IO.File]::ReadAllText($notices).Contains($Title)) { return }
    if ($Text.Count -eq 0) { throw "${Label}: no licence texts to append for $Title" }
    $body = ($Text | Sort-Object Name | ForEach-Object { "--- $($_.Name) ---`n`n$([System.IO.File]::ReadAllText($_.FullName).TrimEnd())" }) -join "`n`n"
    [System.IO.File]::AppendAllText($notices, "`n_____`n`n$Title $Version`n`n$Url`n`n$body`n")
}

function Add-OrtWebGpuWheelNotice {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$DxcDir, [Parameter(Mandatory)][string]$DxcVersion)
    $texts = @(Get-ChildItem -LiteralPath (Join-Path $DxcDir 'licenses') -File -ErrorAction SilentlyContinue)
    Add-OrtWheelNotice -BuildDir $BuildDir -Label 'WebGPU EP' -Title (Get-OrtDxcNoticeTitle) -Version $DxcVersion -Url 'https://github.com/microsoft/DirectXShaderCompiler' -Text $texts
}

# The installed wheel's own view, one JSON line on stdout: providers, the SHA256 of capi's DXC DLLs, DXC's notice.
function Get-OrtWebGpuWheelReport {
    param([Parameter(Mandatory)][string]$Python)
    $probe = (Get-OrtPluginRegistrationPython) + "`n" + @'
import hashlib, json, os, sys
try:
    import onnxruntime
    capi = os.path.join(os.path.dirname(onnxruntime.__file__), "capi")
    report = {"providers": onnxruntime.get_available_providers(), "dlls": {}, "dxc_notice": False}
    for name in ("dxcompiler.dll", "dxil.dll"):
        if os.path.isfile(os.path.join(capi, name)):
            with open(os.path.join(capi, name), "rb") as f:
                report["dlls"][name] = hashlib.sha256(f.read()).hexdigest()
    notices = os.path.join(os.path.dirname(capi), "ThirdPartyNotices.txt")
    if os.path.isfile(notices):
        with open(notices, encoding="utf-8", errors="replace") as f:
            report["dxc_notice"] = sys.argv[1] in f.read()
    report["registered"] = ort_plugin_registered("WebGpuExecutionProvider")
except Exception as exc:
    report = {"error": "%s: %s" % (type(exc).__name__, exc)}
print(json.dumps(report))
'@
    $line = @($probe | & $Python - (Get-OrtDxcNoticeTitle) 2>$null) | Select-Object -Last 1
    if ("$line".StartsWith('{')) { return ConvertFrom-Json -InputObject $line -AsHashtable }
}

# Read by windows\scripts\build\rocm-checks\OrtWebGpu.ps1: what this rocm-lane ORT build shipped.
function Get-OrtWebGpuFeatureMarker {
    param([Parameter(Mandatory)]$Plan, $Pin = $null, [hashtable]$DllSha256 = @{})
    $lines = @('# Written by Build-OnnxFromSource.ps1 on the rocm lane; read by rocm-checks\OrtWebGpu.ps1.'
        "ORT_WEBGPU=$(if ($Plan.WebGpu) { '1' } else { '0' })")
    if ($Plan.WebGpu) {
        $lines += "DAWN_VERSION=$($Pin.DAWN_VERSION)", "DXC_VERSION=$($Pin.DXC_VERSION)",
            "DXCOMPILER_SHA256=$($DllSha256['dxcompiler.dll'])"
    }
    return $lines
}

# The post-configure build.ninja edits; CMake rewrites the file on every configure, so the twin's reconfigure runs them again.
function Update-OrtNinjaFile {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$SourceDir, [bool]$Cross)
    # Strip MSVC-only flags from build.ninja
    Update-NinjaFile -NinjaFile "$BuildDir\build.ninja" -OrtMsvcOnlyFlags -StripPatterns @(
        '/arch:\S+',
        '(?<!-Xcompiler\s)/bigobj',
        '--threads \d+'
    )

    # Per-TU SIMD for MLAS kernels, as global flags crash AVX2-only hosts; see docs/windows-cross-builds.md § SIMD: the failure that hides inside a green build.
    $targetArch    = Get-WindowsTargetArch
    $mlasArchFlags = Get-WindowsTargetKernelSimdFlags -Arch $targetArch
    $mlasTuPattern = Get-MlasKernelTuPattern -Arch $targetArch
    # On cross, every MLAS source including fp16_common.h joins the pattern, since guessed names missed some.
    if ($Cross) {
        $mlasLibDir = Join-Path $SourceDir 'onnxruntime\core\mlas\lib'
        $fp16Consumers = @(
            Get-ChildItem $mlasLibDir -Recurse -Filter '*.cpp' -File -ErrorAction SilentlyContinue |
                Where-Object { (Get-Content -LiteralPath $_.FullName -Raw -ErrorAction SilentlyContinue) -match 'fp16_common\.h' } |
                ForEach-Object { [regex]::Escape($_.Name) }
        )
        if ($fp16Consumers.Count -gt 0) {
            $mlasTuPattern = '(' + $mlasTuPattern + ')|(' + ($fp16Consumers -join '|') + ')'
            Write-Host "MLAS: $($fp16Consumers.Count) source(s) include fp16_common.h - unioned into the per-TU flag pattern"
        } else {
            Write-Warning "MLAS: no source under $mlasLibDir includes fp16_common.h - the tree layout changed; falling back to the name pattern alone"
        }
    }
    $mlasTuMinimum = Get-MlasKernelTuMinimum -Arch $targetArch
    # Marks a FLAGS line already tagged, so a re-run does not append twice; 'avx512' is x86-only.
    $mlasTaggedMarker = if ($targetArch -eq 'amd64') { 'avx512' } else { 'dotprod' }

    # The floor is the guard: a pattern matching nothing succeeds and silently strips the kernels' SIMD.
    [void](Add-NinjaPerTuFlags -NinjaFile "$BuildDir\build.ninja" -Label "MLAS $targetArch kernel (pattern: $mlasTuPattern)" -Floor $mlasTuMinimum -AlreadyTaggedPattern $mlasTaggedMarker -Select {
        param($line)
        if ($line -match 'onnxruntime_mlas\.dir' -and $line -match $mlasTuPattern) { $mlasArchFlags } else { '' }
    }.GetNewClosure())
}

# Custom commands (gen_def.py & co.) keep -To, so the twin relinks no onnxruntime.dll for a changed interpreter path; returns the count.
function Set-OrtNinjaCommandPython {
    param([Parameter(Mandatory)][string]$NinjaFile, [Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$To)
    $count = [ref]0
    $text = [regex]::Replace([IO.File]::ReadAllText($NinjaFile), '(?m)^  COMMAND = .*$', {
            param($m) if ($m.Value.Contains($From)) { $count.Value++ }; $m.Value.Replace($From, $To) })
    [IO.File]::WriteAllText($NinjaFile, $text)
    return $count.Value
}

# The cp3XYt twin: the GIL tree reconfigured for the free-threaded interpreter, then only its pybind module rebuilt and packed.
function Invoke-OrtFreeThreadedTwin {
    param(
        [Parameter(Mandatory)][hashtable]$GilPython,
        [Parameter(Mandatory)][string]$GilWheel,
        [Parameter(Mandatory)][string[]]$CmakeArgs,
        [Parameter(Mandatory)][string]$CmakeSrc,
        [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$InstallPrefix,
        # The GIL pass's per-TU MLAS flags differ on cross; other flags would recompile MLAS and relink onnxruntime.dll.
        [bool]$Cross = $false,
        [string]$VenvDir = 'C:\temp\ft-venv-onnx'
    )
    $ftPy = New-FreeThreadedBuildPython -GilPython $GilPython -VenvDir $VenvDir -Package numpy, setuptools, wheel, packaging
    $numpyInc = (Invoke-ShieldedNative -Label 'numpy include probe (free-threaded)' -CommandLine """$($ftPy.Exe)"" -c ""import numpy; print(numpy.get_include())""" | Select-Object -Last 1)
    $ftArgs = @($CmakeArgs) + @('-Donnxruntime_ENABLE_PYTHON=ON') + @(Get-PythonCMakeHintArgs -Python $ftPy -Prefix 'Python' -NumPyIncludeDir $numpyInc)
    Invoke-CmakeConfigure -SourceDir $CmakeSrc -BuildDir $BuildDir -InstallPrefix $InstallPrefix -ExtraArgs $ftArgs |
        Tee-Object -FilePath (Get-PersistentBuildLogPath -Name 'onnxruntime-configure-ft.log' -FallbackDir $BuildDir) | Out-Host
    Update-OrtNinjaFile -BuildDir $BuildDir -SourceDir $SourceDir -Cross $Cross
    $kept = Set-OrtNinjaCommandPython -NinjaFile (Join-Path $BuildDir 'build.ninja') -From $ftPy.Exe -To $GilPython.Exe
    Write-Host "free-threaded onnxruntime: $kept custom command(s) keep $($GilPython.Exe)"
    [void](Assert-NinjaFreeThreadedDefine -BuildDir $BuildDir -Label 'onnxruntime')
    # The target alone: the core libraries and provider DLLs the GIL wheel packed stay the GIL pass's bytes.
    Invoke-NinjaBuildWithRetry -BuildDir $BuildDir -RetryJobs 2 -MemGBPerJob 2 -Targets @('onnxruntime_pybind11_state') `
        -LogFile (Get-PersistentBuildLogPath -Name 'onnx-ninja-ft.log' -FallbackDir $BuildDir)
    $twin = Invoke-PythonWheelBuild -Python $ftPy -WorkingDir $BuildDir -Arguments """$SourceDir\setup.py"" bdist_wheel" `
        -ModuleName 'onnxruntime' -FreeThreaded -Distribution 'onnxruntime'
    # One build, two wheels: every DLL the twin packs is byte-identical to the GIL wheel's; only the .pyd may differ.
    $drift = @(Get-WheelMemberDifference -Reference $GilWheel -Candidate $twin -Include @('*.dll'))
    if ($drift.Count -gt 0) { throw "free-threaded onnxruntime: $(Split-Path $twin -Leaf) is not the GIL wheel's build:`n  $($drift -join "`n  ")" }
    Write-Host "free-threaded onnxruntime: $(Split-Path $twin -Leaf) packs the GIL wheel's DLLs byte for byte"
    Remove-Item -LiteralPath $VenvDir -Recurse -Force -ErrorAction SilentlyContinue
    return $twin
}

$InstallDir = Initialize-SourceBuildScript -InstallDir $InstallDir -ScriptRoot $PSScriptRoot

function Invoke-OrtSourcePatches {
    param([string]$SourceDir, [string]$scriptAssetRoot)
    # Inline patch (kept inline, NOT a .patch file): llvm-rc rejects non-ASCII bytes, and a byte filter is no diff.
    $bytes = [System.IO.File]::ReadAllBytes("$SourceDir\onnxruntime\core\dll\onnxruntime.rc")
    [System.IO.File]::WriteAllBytes("$SourceDir\onnxruntime\core\dll\onnxruntime.rc", [byte[]]@($bytes | Where-Object { $_ -le 127 }))

    # DirectML EP clang-cl fixes (llvm #57700): the .patch first, Invoke-OnnxDmlClangClPatch as the drift fallback.
    $null = Invoke-SourcePatchWithFallback -PatchFile (Join-Path $scriptAssetRoot 'patches\onnxruntime\003-dml-clangcl-compat.patch') -SourceDir $SourceDir `
        -FallbackNote 'falling back to inline regex patcher' `
        -Fallback { Invoke-OnnxDmlClangClPatch -SourceDir $SourceDir; $true }
    # DirectML's MatMul returns a wrong answer with no error without this.
    Invoke-RequiredSourcePatch -PatchFile (Join-Path $scriptAssetRoot 'patches\onnxruntime\006-dml-matmul-1d-rhs.patch') -SourceDir $SourceDir
    # Upstream only prints that it enables free-threading; a cross configure gets no define from anywhere else, and the module must not build against the GIL ABI.
    Invoke-RequiredSourcePatch -PatchFile (Join-Path $scriptAssetRoot 'patches\onnxruntime\007-pybind-free-threaded-define.patch') -SourceDir $SourceDir

    # Ninja is case-sensitive, and upstream spells the DirectML redist dir both arm64-win and ARM64-win.
    $dmlProviders = Join-Path $SourceDir 'cmake\onnxruntime_providers_dml.cmake'
    if (Test-Path $dmlProviders) {
        # Two edits, so an upstream move of either fails loudly; -SkipIfMatch keeps a re-run idempotent.
        [void](Invoke-InlineRegexPatch -Path $dmlProviders `
                -SkipIfMatch 'onnxruntime_dml_redist_platform' `
                -Guard 'if \(NOT onnxruntime_USE_CUSTOM_DIRECTML\)' `
                -Pattern '(?m)^(\s*)if \(NOT onnxruntime_USE_CUSTOM_DIRECTML\)' `
                -Replacement "`${1}string(TOLOWER `"`${onnxruntime_target_platform}`" onnxruntime_dml_redist_platform)`n`${1}if (NOT onnxruntime_USE_CUSTOM_DIRECTML)" `
                -Description 'onnxruntime DML: lower-case the redist platform dir (define)')
        [void](Invoke-InlineRegexPatch -Path $dmlProviders `
                -Guard 'bin/\$\{onnxruntime_target_platform\}-win' `
                -Pattern 'bin/\$\{onnxruntime_target_platform\}-win' `
                -Replacement 'bin/${onnxruntime_dml_redist_platform}-win' `
                -AssertGone 'bin/\$\{onnxruntime_target_platform\}-win' `
                -Description 'onnxruntime DML: lower-case the redist platform dir (consumers)')
        if ((Get-Content -LiteralPath $dmlProviders -Raw) -notmatch 'string\(TOLOWER') {
            throw "onnxruntime_providers_dml.cmake: the redist platform lower-casing define is missing after patching (upstream layout changed?). Re-check $dmlProviders."
        }
    }
}

function Assert-OrtConfiguredFeatures {
    param([bool]$onnxCross, [string]$ortCfgLog, [string]$buildDir, [string[]]$ltoArgs, [string[]]$kleidiArgs, $kleidiSrc, $webgpuPlan, [string[]]$cpuEpArgs = @())
    if (-not $onnxCross) {
        # Anything but ml64 is toolchain drift worth stopping on now.
        $masmLines = @(Get-Content $ortCfgLog | Where-Object { $_ -match 'ASM_MASM|Found assembler' })
        if ($masmLines.Count -eq 0 -or -not ($masmLines -join "`n" | Select-String -Pattern 'ml64' -Quiet)) {
            throw "ORT configure did not report ml64 as the ASM_MASM assembler (#123: MLAS needs MSVC's MASM, llvm-ml 22 cannot assemble it). ASM_MASM lines: $(if ($masmLines.Count) { $masmLines -join ' | ' } else { '<none>' }) -- see $ortCfgLog"
        }
        Write-Host "ASM_MASM assembler (#123, MSVC ml64 by design): $($masmLines -join ' | ')"
    }
    if ($ltoArgs.Count -gt 0) {
        # CMP0069 fails configure without IPO support; this proves the property became compile flags.
        $ltoLines = @(Select-String -LiteralPath (Join-Path $buildDir 'build.ninja') -Pattern '-flto' -SimpleMatch)
        if ($ltoLines.Count -eq 0) { throw "onnxruntime_ENABLE_LTO=ON, yet no compile line in build.ninja carries -flto -- see $ortCfgLog" }
        Write-Host "ORT: ThinLTO reaches $($ltoLines.Count) build.ninja line(s)"
    }
    if ($kleidiArgs.Count -gt 0) {
        # ORT only warns when KleidiAI is unsupported and builds plain MLAS, so fail here and prove the target exists.
        $kaiDropped = @(Get-Content $ortCfgLog | Where-Object { $_ -match 'KleidiAI (is not supported|requires MSVC)|onnxruntime_USE_KLEIDIAI was set but it is not supported' })
        if ($kaiDropped.Count -gt 0) { throw "ORT configure dropped KleidiAI: $($kaiDropped -join ' | ') -- see $ortCfgLog" }
        $ninjaFile = Join-Path $buildDir 'build.ninja'
        if (-not (Select-String -LiteralPath $ninjaFile -Pattern 'kleidiai' -SimpleMatch -Quiet)) { throw "onnxruntime_USE_KLEIDIAI=ON, yet $ninjaFile has no kleidiai target -- see $ortCfgLog" }
        Assert-OrtArm64AsmRoute -BuildDir $buildDir -Wrapper $kleidiSrc.Wrapper -ConfigureLog $ortCfgLog
        Write-Host 'ORT: KleidiAI in MLAS ON for the arm64 bundle (configure kept it; build.ninja carries the kleidiai target)'
    }
    if ($cpuEpArgs.Count -gt 0) {
        $cpuEpCfg = @(Get-OrtCpuEpConfigureFinding -CacheText ([System.IO.File]::ReadAllText((Join-Path $buildDir 'CMakeCache.txt'))) -CpuEpArgs $cpuEpArgs)
        if ($cpuEpCfg.Count -gt 0) { throw "CPU EP configure check:`n  $($cpuEpCfg -join "`n  ")" }
    }
    if ($webgpuPlan.WebGpu) {
        $webgpuCfg = @(Get-OrtWebGpuConfigureFinding -CacheText ([System.IO.File]::ReadAllText((Join-Path $buildDir 'CMakeCache.txt'))) -LogText ([System.IO.File]::ReadAllText($ortCfgLog)))
        if ($webgpuCfg.Count -gt 0) { throw "WebGPU EP configure check:`n  $($webgpuCfg -join "`n  ")" }
    }
}

function Invoke-OrtDependencyPatches {
    param([string]$buildDir, [bool]$cudaUsable)
    # INVALID_HANDLE_VALUE is no valid template argument under clang, so an interface-identical RAII class replaces the alias.
$scopedHandleFix = @'
// [clang-cl compat, ANTfrastructure] INVALID_HANDLE_VALUE ((HANDLE)(LONG_PTR)-1)
// is not a valid non-type template argument under clang (reinterpret_cast in a
// constant expression; MSVC permits it as an extension). Interface-identical
// RAII type with the sentinel held at runtime instead.
class ScopedHandle {
  HANDLE val_;

 public:
  explicit ScopedHandle(HANDLE v) : val_(v) {}
  ~ScopedHandle() {
    if (val_ != INVALID_HANDLE_VALUE) {
      close_handle(val_);
    }
  }
  HANDLE get() const {
    return val_;
  }
  HANDLE release() {
    HANDLE tmp = val_;
    val_ = INVALID_HANDLE_VALUE;
    return tmp;
  }
  ScopedHandle(const ScopedHandle&) = delete;
  ScopedHandle& operator=(const ScopedHandle&) = delete;
};
'@
    $onnxScoped = "$buildDir\_deps\onnx-src\onnx\common\scoped_resource.h"
    if (Test-Path $onnxScoped) {
        Invoke-InlineRegexPatch -Path $onnxScoped `
            -Pattern 'using ScopedHandle = ScopedResource<INVALID_HANDLE_VALUE, close_handle>;' `
            -Replacement $scopedHandleFix `
            -WarnMessage "onnx scoped_resource.h: ScopedHandle alias not found — upstream may have fixed or reshaped it; verify clang-cl still compiles checker.cc." | Out-Null
    }

    # CUTLASS's SHA follows ORT's pointer, so no static .patch; guarded like the CUDA branch above.
    if ($cudaUsable) {
        # CUTLASS headers: clang-cl can't handle `not`/`and`/`or` keyword alternatives.
        $cutlassInclude = "$buildDir\_deps\cutlass-src\include"
        if (Test-Path $cutlassInclude) {
            Get-ChildItem $cutlassInclude -Recurse -Filter '*.hpp' | ForEach-Object { Edit-CppKeywordAlternatives -Path $_.FullName }
        }
        # Disable the MSVC-only _udiv128 guard for clang-cl, never rename the call: udiv128 would then call itself.
        $cut = "$buildDir\_deps\cutlass-src\include\cutlass\uint128.h"
        # The pattern prefixes its own replacement, so a resumed tree would re-append it.
        if ((Test-Path $cut) -and ((Get-Content -Raw $cut) -match '!defined\(__clang__\)')) {
            Write-Host 'cutlass/uint128.h: __clang__ guard already applied (resumed tree) - skipping'
        } else {
            Invoke-InlineRegexPatch -Path $cut `
                -Pattern '#if _MSC_VER >= 1920 && !defined\(__CUDA_ARCH__\)' `
                -Replacement '#if _MSC_VER >= 1920 && !defined(__CUDA_ARCH__) && !defined(__clang__)' `
                -WarnMessage "cutlass/uint128.h: the _MSC_VER>=1920 intrinsic guard was not found; if CUTLASS reshaped it, clang-cl will fail on _udiv128 (or worse, self-recurse). Verify $cut." | Out-Null
        }
        # CUTLASS cute/array_subbyte: suppressed via -Wno-invalid-specialization above
    }
}

function ConvertTo-OrtCudaStandardText {
    # The pinned cache parser treats nvcc's separated long-standard value as another input.
    param([Parameter(Mandatory)][string]$Text)
    $fixed = $Text.Replace('SHELL:--std c++20', 'SHELL:-std=c++20')
    if ([regex]::Matches($fixed, 'SHELL:-std=c\+\+20>').Count -ne 2 -or $fixed -match 'SHELL:--std\b') { throw 'ORT CUDA C++20 standard options are not verified.' }
    return $fixed
}

function Get-OrtCudaArgs {
    param($gpuEnv, [bool]$onnxCross, [bool]$cudaUsable, [string]$SourceDir, [string]$scriptAssetRoot)
    $gpuArgs = @()
    if ($cudaUsable) {
        Write-Host 'NVIDIA GPU detected: enabling the CUDA plugin EP + cuDNN'
        $null = Edit-SourceFile -Path (Join-Path $SourceDir 'cmake/onnxruntime_providers_cuda_plugin.cmake') -Require -Quiet -Description 'ORT CUDA standard option' -Transform ${function:ConvertTo-OrtCudaStandardText}
        $cudaRoot = $gpuEnv.CudaRoot
        $cudnnRoot = $gpuEnv.CudnnRoot
        # Shared cuDNN import-lib finder (prefers cudnn.lib over the 9.x split sub-libs); $null when absent.
        $cudnnLib = Get-CudnnLibrary -CudnnRoot $cudnnRoot

        # clang-cl reports CXX_COMPILER_ID Clang, so upstream's MSVC test hands it GCC's -include, which it reads as a second input.
        $null = Invoke-OrtRegexPatchWithFallback -PatchFile (Join-Path $scriptAssetRoot 'patches\onnxruntime\008-cuda-plugin-clangcl-force-include.patch') -SourceDir $SourceDir `
            -RelativePath 'cmake\onnxruntime_providers_cuda_plugin.cmake' -Pattern '\$<CXX_COMPILER_ID:MSVC>' -Replacement '$$<CXX_COMPILER_FRONTEND_VARIANT:MSVC>' `
            -FallbackNote 'falling back to the inline frontend-variant rewrite' `
            -WarnMessage "onnxruntime_providers_cuda_plugin.cmake: no `$<CXX_COMPILER_ID:MSVC> force-include test found; clang-cl will receive -include. Verify $SourceDir\cmake\onnxruntime_providers_cuda_plugin.cmake."
        # The CUDA includes define ERROR/VERBOSE despite -DNOGDI, which paste into a nonexistent Severity::k0.
        $null = Invoke-OrtRegexPatchWithFallback -PatchFile (Join-Path $scriptAssetRoot 'patches\onnxruntime\004-tunable-severity-macro-collision.patch') -SourceDir $SourceDir `
            -RelativePath 'onnxruntime\core\framework\tunable.h' -Pattern '(#include "core/framework/tuning_context\.h")' `
            -Replacement ('$1' + "`n`n#ifdef ERROR`n#undef ERROR`n#endif`n#ifdef VERBOSE`n#undef VERBOSE`n#endif") `
            -FallbackNote 'falling back to inline #undef insertion' `
            -WarnMessage "tunable.h: tuning_context include anchor not found; LOGS_DEFAULT(ERROR) will fail as Severity::k0. Verify $(Join-Path $SourceDir 'onnxruntime\core\framework\tunable.h')."

        # sccache's nvcc decomposition can drop HAS_SM80_OR_LATER in the host pass, and we always target sm80+.
        $null = Invoke-OrtRegexPatchWithFallback -PatchFile (Join-Path $scriptAssetRoot 'patches\onnxruntime\005-xqa-host-stub-sccache.patch') -SourceDir $SourceDir `
            -RelativePath 'onnxruntime\contrib_ops\cuda\bert\xqa\xqa_impl_gen.cuh' -Pattern '#elif defined\(HAS_SM80_OR_LATER\) \|\| !defined\(__CUDACC__\)' `
            -Replacement '#else' -FallbackNote 'falling back to inline guard rewrite' `
            -WarnMessage "xqa_impl_gen.cuh: host-stub guard anchor not found; XQA host stubs may fail as C2039 smemSize/kernelType. Verify $(Join-Path $SourceDir 'onnxruntime\contrib_ops\cuda\bert\xqa\xqa_impl_gen.cuh')."

        # Undefined fused_moe/QkvToContext symbols point at the mozilla/sccache#2811 series, not at a bare-nvcc exception.

            # clang-cl rejects the `and`/`or`/`not` keyword alternatives; .patch first, Edit-CppKeywordAlternatives on drift.
            $null = Invoke-SourcePatchWithFallback -PatchFile (Join-Path $scriptAssetRoot 'patches\onnxruntime\001-softmax-clangcl-keywords.patch') -SourceDir $SourceDir `
                -FallbackNote 'falling back to keyword-alternatives in softmax sources' `
                -Fallback {
                    foreach ($sf in @('softmax.cc', 'softmax.h')) {
                        $sfp = Join-Path $SourceDir 'onnxruntime\core\providers\cuda\math' $sf
                        if (Test-Path $sfp) { Edit-CppKeywordAlternatives -Path $sfp }
                    }
                    $true
                }

        # The plugin replaces the in-tree CUDA EP under the same DLL and EP name; TensorRT is its own plugin stage.
        $gpuArgs += '-Donnxruntime_USE_CUDA=ON', '-Donnxruntime_BUILD_CUDA_EP_AS_PLUGIN=ON', '-Donnxruntime_USE_TENSORRT=OFF'
        # nvcc's host is MSVC cl.exe, as nvcc rejects clang-cl; /wd4067 is ORT-specific.
        $gpuArgs += Get-NvccCudaCmakeArgs -CudaRoot $cudaRoot -CudaStandard '17' -ExtraCudaFlags '-Xcompiler=/wd4067'
        $cudnnLibDir = Get-CudnnLibraryDir -CudnnRoot $cudnnRoot
        if (-not $cudnnLibDir) {
            throw "ONNX: cuDNN import lib dir not found under $cudnnRoot (lib\x64 natively, lib\arm64 on the cross lane) -- refusing to configure a CUDA build with no cuDNN."
        }
        $gpuArgs += "-DCUDNN_ROOT=$cudnnRoot", "-DCUDNN_INCLUDE_DIR=$cudnnRoot\include"
        $gpuArgs += "-DCMAKE_LIBRARY_PATH=$cudnnLibDir", "-DCUDNN_LIBRARY=$cudnnLib"
        $gpuArgs += "-Donnxruntime_CUDNN_HOME=$cudnnRoot", "-Donnxruntime_CUDA_HOME=$cudaRoot"
    } elseif ($gpuEnv.HasRocm) {
        # ORT >= 1.23 has no ROCm EP (onnxruntime_USE_ROCM is gone): cpu flags, plus the WebGPU spike below.
        Write-Host 'ROCm layer present: CPU+DML ORT'
    } else {
        Write-Host 'No GPU layer detected: CPU-only build'
    }
    return $gpuArgs
}

function Get-OrtPythonArgs {
    param([bool]$onnxCross, $tpy)
    $pythonArgs = if ($onnxCross -and -not $tpy.Available) {
        Write-Warning "ONNX: python bindings OFF -- no target CPython import lib at $($tpy.Lib) (Build-TargetCpython.ps1 did not run?)"
        @('-Donnxruntime_ENABLE_PYTHON=OFF')
    } else {
        # `Python_*`: ORT's unversioned find_package ignores `Python3_*`; numpy's arch-neutral headers come from the host.
        $numpyInc = (Invoke-ShieldedNative -Label 'numpy include probe' -CommandLine """$($tpy.Exe)"" -c ""import numpy; print(numpy.get_include())""" | Select-Object -Last 1)
        if (-not $numpyInc -or -not (Test-Path (Join-Path $numpyInc 'numpy\arrayobject.h'))) {
            throw "ONNX: numpy include dir not usable ('$numpyInc') -- numpy must be importable by the build interpreter $($tpy.Exe) before configure"
        }
        @('-Donnxruntime_ENABLE_PYTHON=ON') + @(Get-PythonCMakeHintArgs -Python $tpy -Prefix 'Python' -NumPyIncludeDir $numpyInc)
    }
    if ($onnxCross -and $tpy.Available) { Write-Host "ONNX: python bindings ON for the cross lane (#120 step 2) -- host interpreter $($tpy.Exe), TARGET import lib $($tpy.Lib)" }
    return $pythonArgs
}

# XNNPACK and oneDNN, as the Linux chain builds them; amd64 only, as oneDNN is x86-tuned and XNNPACK's arm64 asm is unproven under clang-cl.
function Get-OrtCpuEpArgs {
    param([Parameter(Mandatory)][string]$Arch)
    if ($Arch -ne 'amd64') { return @() }
    return @('-Donnxruntime_USE_XNNPACK=ON', '-Donnxruntime_USE_DNNL=ON')
}

# Each onnxruntime_USE_*=ON the CPU EP args asked for must still read ON in CMakeCache.
function Get-OrtCpuEpConfigureFinding {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$CacheText, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$CpuEpArgs)
    $want = [ordered]@{}
    foreach ($arg in $CpuEpArgs) { if ($arg -match '^-D(onnxruntime_USE_[A-Z]+)=ON$') { $want[$Matches[1]] = 'ON' } }
    Get-OrtCacheValueFinding -CacheText $CacheText -Want $want -Label 'CPU EP'
}

function Get-OrtDnnlNoticeTitle { return 'oneDNN (onnxruntime/capi/dnnl.dll)' }

# Shape-checked before the build: ORT clones oneDNN by tag with no checksum, so versions.env holds the tag and its commit.
function Get-OrtDnnlPin {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Source)
    $tag = "$($Source['ORT_DNNL_WINDOWS_VERSION'])".Trim()
    if ($tag -cnotmatch '^v\d+\.\d+(\.\d+)?$') { throw "ORT_DNNL_WINDOWS_VERSION is '$tag' (want vX.Y[.Z]): DNNL_TAG in ORT's cmake/external/dnnl.cmake at ONNXRUNTIME_WINDOWS_SOURCE_COMMIT" }
    $commit = "$($Source['ORT_DNNL_WINDOWS_COMMIT'])".Trim()
    if ($commit -cnotmatch '^[0-9a-f]{40}$') { throw "ORT_DNNL_WINDOWS_COMMIT is '$commit' (want a full lowercase commit): git ls-remote https://github.com/uxlfoundation/oneDNN refs/tags/$tag" }
    return [pscustomobject]@{ Version = $tag; Commit = $commit }
}

# ORT's dnnl.cmake must clone the pinned tag, refused before the build rather than after it.
function Assert-OrtDnnlTag {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$DnnlCmakeText, [Parameter(Mandatory)]$Pin)
    $tags = @([regex]::Matches($DnnlCmakeText, '(?m)^\s*set\(DNNL_TAG\s+([^\s)]+)\s*\)') | ForEach-Object { $_.Groups[1].Value })
    if ($tags.Count -ne 1 -or $tags[0] -cne $Pin.Version) {
        throw "DNNL EP: ORT's cmake/external/dnnl.cmake sets DNNL_TAG '$($tags -join "', '")', versions.env pins ORT_DNNL_WINDOWS_VERSION=$($Pin.Version): re-derive both oneDNN pins"
    }
}

# ORT's ExternalProject clones oneDNN under build\dnnl; its checkout is the one tree there with LICENSE, THIRD-PARTY-PROGRAMS and .git.
function Get-OrtDnnlSource {
    param([Parameter(Mandatory)][string]$DnnlRoot)
    $trees = @(Get-ChildItem -LiteralPath $DnnlRoot -Filter 'THIRD-PARTY-PROGRAMS' -File -Recurse -Depth 5 -ErrorAction SilentlyContinue |
            Where-Object { (Test-Path -LiteralPath (Join-Path $_.DirectoryName 'LICENSE') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $_.DirectoryName '.git')) })
    if ($trees.Count -ne 1) { throw "DNNL EP: expected one oneDNN checkout under $DnnlRoot, found $($trees.Count)" }
    $dir = $trees[0].DirectoryName
    $revision = "$(& git -C $dir rev-parse HEAD)".Trim()
    if ($LASTEXITCODE -ne 0 -or $revision -notmatch '^[0-9a-f]{40}$') { throw "DNNL EP: cannot read the oneDNN commit in $dir ('$revision')" }
    $version = "$(& git -C $dir describe --tags --always)".Trim()
    $url = "$(& git -C $dir config --get remote.origin.url)".Trim()
    if ($url -notmatch '^https://') { throw "DNNL EP: oneDNN's origin in $dir is '$url', not an https URL" }
    return [pscustomobject]@{ Dir = $dir; Revision = $revision; Version = $version; Url = $url
        Notices = @('LICENSE', 'THIRD-PARTY-PROGRAMS' | ForEach-Object { Get-Item -LiteralPath (Join-Path $dir $_) }) }
}

# cmake --install skips the ExternalProject's dnnl.dll, which onnxruntime_providers_dnnl.dll imports from its own directory.
function Install-OrtDnnlRuntime {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$OrtInstallDir, [Parameter(Mandatory)]$Pin)
    $bin = Join-Path $OrtInstallDir 'bin'
    $provider = Join-Path $bin 'onnxruntime_providers_dnnl.dll'
    if (-not (Test-Path -LiteralPath $provider -PathType Leaf)) { throw "DNNL EP: $provider was not installed beside onnxruntime.dll" }
    $dnnlRoot = Join-Path $BuildDir 'dnnl'
    $dll = @(Get-ChildItem -LiteralPath (Join-Path $dnnlRoot 'install') -Filter 'dnnl.dll' -File -Recurse -ErrorAction SilentlyContinue)
    if ($dll.Count -ne 1) { throw "DNNL EP: expected one dnnl.dll under $dnnlRoot\install, found $($dll.Count)" }
    Assert-LldLinkedModule -BuildDir $dll[0].DirectoryName -Label 'DNNL EP' -Include 'dnnl.dll'
    $source = Get-OrtDnnlSource -DnnlRoot $dnnlRoot
    if ($source.Revision -cne $Pin.Commit -or $source.Version -cne $Pin.Version) {
        throw "DNNL EP: ORT built oneDNN $($source.Version) at $($source.Revision), but versions.env pins ORT_DNNL_WINDOWS_VERSION=$($Pin.Version) at ORT_DNNL_WINDOWS_COMMIT=$($Pin.Commit)"
    }
    Copy-Item -LiteralPath $dll[0].FullName -Destination $bin -Force
    $notices = Copy-NativeNotice -Root $OrtInstallDir -NoticeDir 'licenses' -Name 'onednn' -File @($source.Notices.FullName)
    $identity = @{ Name = 'oneDNN'; Version = $source.Version; Revision = $source.Revision; Url = $source.Url }
    Write-NativeFileProvenance -Root $OrtInstallDir -Owner 'onednn' -File 'bin\dnnl.dll' -Source $identity -Notice $notices
    Add-OrtWheelNotice -BuildDir $BuildDir -Label 'DNNL EP' -Title (Get-OrtDnnlNoticeTitle) -Version $source.Version -Url $source.Url -Text $source.Notices
    Write-Host "DNNL EP: staged dnnl.dll (oneDNN $($source.Version), $($source.Revision)) beside onnxruntime.dll"
}

# The GIL wheel must pack the DNNL provider, the staged dnnl.dll byte for byte, and oneDNN's notice.
function Get-OrtDnnlWheelFinding {
    param([Parameter(Mandatory)][string]$Wheel, [Parameter(Mandatory)][string]$DnnlDll)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $leaf = Split-Path -Leaf $Wheel
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Wheel)
    try {
        $entry = @{}
        foreach ($e in $zip.Entries) { $entry[$e.FullName] = $e }
        if (-not $entry.Contains('onnxruntime/capi/onnxruntime_providers_dnnl.dll')) { "DNNL EP: $leaf packs no onnxruntime/capi/onnxruntime_providers_dnnl.dll" }
        $dll = $entry['onnxruntime/capi/dnnl.dll']
        if (-not $dll) { "DNNL EP: $leaf packs no onnxruntime/capi/dnnl.dll, so the provider cannot load" }
        elseif ((Get-WheelEntryHash -Entry $dll) -ne (Get-FileHash -LiteralPath $DnnlDll -Algorithm SHA256).Hash) { "DNNL EP: $leaf's onnxruntime/capi/dnnl.dll is not the staged $DnnlDll" }
        $notice = $entry['onnxruntime/ThirdPartyNotices.txt']
        $text = ''
        if ($notice) { $reader = [IO.StreamReader]::new($notice.Open()); try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() } }
        if (-not $text.Contains((Get-OrtDnnlNoticeTitle))) { "DNNL EP: $leaf's ThirdPartyNotices.txt lacks '$(Get-OrtDnnlNoticeTitle)'" }
    } finally { $zip.Dispose() }
}

function Get-OrtAdditionalBuildPlan {
    param([bool]$onnxCross, [string]$SourceDir, [string]$onnxTargetArch, [bool]$cudaUsable)
    # QNN is Qualcomm's plugin EP, which Build-OrtQnnEpFromSource.ps1 builds against this ORT.
    Write-Host 'ONNX: QNN EP not in-tree -- the QNN plugin EP stage builds it against this ORT'
    # KleidiAI in MLAS, arm64 only: only build.py enables it upstream; see the KleidiAI note in docs/windows-cross-builds.md.
    $kleidiArgs = @()
    $kleidiSrc = $null
    if ($onnxCross) {
        $asmWrapper = Write-GnuArm64AsmWrapper -Path 'C:\temp\gnu-arm64-asm\gnu-arm64-asm.ps1' -Triple (Get-ClangTargetTriple -Arch $onnxTargetArch)
        $kleidiSrc = Initialize-OrtKleidiaiSource -OrtSourceDir $SourceDir -WorkDir 'C:\temp\kleidiai' -Wrapper $asmWrapper
        Initialize-OrtMlasArm64Asm -OrtSourceDir $SourceDir -Wrapper $asmWrapper
        $kleidiArgs = @('-Donnxruntime_USE_KLEIDIAI=ON', "-DFETCHCONTENT_SOURCE_DIR_KLEIDIAI=$($kleidiSrc.SourceDir -replace '\\', '/')")
    }
    # ThinLTO via ORT's own IPO (versions.env ORT_ENABLE_LTO is Linux's knob); never with CUDA, whose nvcc host is cl.
    $ltoArgs = @()
    if (-not $cudaUsable) { $ltoArgs = @('-Donnxruntime_ENABLE_LTO=ON') + @(Get-LlvmArchiverCmakeArg) }
    Write-Host "ONNX: ThinLTO $(if ($cudaUsable) { 'OFF (CUDA lane)' } else { 'ON' })"
    $cpuEpArgs = @(Get-OrtCpuEpArgs -Arch $onnxTargetArch)
    Write-Host "ONNX: CPU EPs XNNPACK + DNNL $(if ($cpuEpArgs.Count) { 'ON' } else { "OFF ($onnxTargetArch)" })"
    $dnnlPin = $null
    if ($cpuEpArgs -contains '-Donnxruntime_USE_DNNL=ON') {
        $dnnlPin = Get-OrtDnnlPin -Source ([Environment]::GetEnvironmentVariables())
        Assert-OrtDnnlTag -DnnlCmakeText ([System.IO.File]::ReadAllText((Join-Path $SourceDir 'cmake\external\dnnl.cmake'))) -Pin $dnnlPin
    }
    return @{ KleidiSrc = $kleidiSrc; KleidiArgs = $kleidiArgs; LtoArgs = $ltoArgs; CpuEpArgs = $cpuEpArgs; DnnlPin = $dnnlPin }
}

function Initialize-OrtWebGpuSetup {
    param($gpuEnv, [bool]$onnxCross, [string]$SourceDir, [string]$WebGpuWorkDir, $py, [string[]]$cmakeArgs)
    # rocm lane: ORT_WEBGPU=1 adds the WebGPU EP (the driver sends it; cpu/nvidia never see it).
    $webgpuPlan = Get-OrtWebGpuPlan -GpuEnv $gpuEnv -Cross $onnxCross -SpikeFlag "$env:ORT_WEBGPU"
    $webgpu = $null
    if ($webgpuPlan.WebGpu) {
        Switch-BuildPhase '2b. WebGPU EP inputs: Dawn + DXC (rocm spike)'
        $webgpu = Initialize-OrtWebGpuInput -OrtSourceDir $SourceDir -WorkDir $WebGpuWorkDir -Python $py.Exe
        $cmakeArgs += Get-OrtWebGpuCmakeArgs -Plan $webgpuPlan -DawnSrc $webgpu.DawnSrc -DxcDir $webgpu.DxcDir
    } elseif ($webgpuPlan.OnLane) {
        Write-Host 'ROCm lane: WebGPU EP spike off (ORT_WEBGPU is not 1)'
    }
    return @{ Plan = $webgpuPlan; Input = $webgpu; CmakeArgs = $cmakeArgs }
}

# ORT loads a provider from onnxruntime.dll's own directory, and cmake installs MODULE targets under lib.
function Move-OrtProviderBesideCore {
    param([Parameter(Mandatory)][string]$OrtInstallDir)
    $bin = Join-Path $OrtInstallDir 'bin'
    if (-not (Test-Path -LiteralPath (Join-Path $bin 'onnxruntime.dll') -PathType Leaf)) { throw "no onnxruntime.dll in $bin to stage the providers beside" }
    foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $OrtInstallDir 'lib') -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^onnxruntime_providers_[a-z0-9_]+\.(dll|pdb)$' })) {
        Move-Item -LiteralPath $file.FullName -Destination (Join-Path $bin $file.Name) -Force
        Write-Host "ORT provider beside the core: $($file.Name)"
    }
}

# The per-platform DirectML nuget is the DLL's source: its hash is pinned, its bytes must match, its original texts ship.
function Install-OrtDirectMlProvenance {
    param([Parameter(Mandatory)][string]$SearchDir, [Parameter(Mandatory)][string]$OrtInstallDir, [Parameter(Mandatory)][string]$ArchDir)
    if ([string]::IsNullOrWhiteSpace($env:DIRECTML_NUPKG_SHA256)) { throw 'DIRECTML_NUPKG_SHA256 is unset: the driver passes it from tool-pins.env' }
    $nupkg = @(Get-RequiredBuildArtifact -Root $SearchDir -Filter 'Microsoft.AI.DirectML.*.nupkg' -Recurse -MaximumCount 1 -FailureMessage {
            param($files) "expected one DirectML nuget under $SearchDir, found $($files.Count)"
        })[0]
    # A mismatch means ORT moved its DirectML: re-read the new package's license, then move the pin.
    Assert-FileSha256 -Path $nupkg.FullName -Expected $env:DIRECTML_NUPKG_SHA256 -Label $nupkg.Name -PinName 'DIRECTML_NUPKG_SHA256'
    $version = $nupkg.BaseName -replace '^Microsoft\.AI\.DirectML\.', ''
    $notices = @('LICENSE.txt', 'LICENSE-CODE.txt', 'ThirdPartyNotices.txt' | ForEach-Object { "licenses\directml\$_" })
    $packaged = "$($nupkg.FullName).DirectML.dll"
    $members = [ordered]@{ "bin/$ArchDir-win/DirectML.dll" = $packaged }
    foreach ($notice in $notices) { $members[(Split-Path -Leaf $notice)] = Join-Path $OrtInstallDir $notice }
    Expand-NativeZipMember -Archive $nupkg.FullName -Member $members
    $dll = Join-Path $OrtInstallDir 'bin\DirectML.dll'
    if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "$dll was not staged, so the DirectML EP cannot load" }
    Assert-FileSha256 -Path $packaged -Expected (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash -Label "the DLL in $($nupkg.Name), against the staged $dll"
    $source = @{ Name = 'Microsoft.AI.DirectML'; Version = $version; Sha256 = $env:DIRECTML_NUPKG_SHA256; Url = "https://www.nuget.org/api/v2/package/Microsoft.AI.DirectML/$version" }
    Write-NativeFileProvenance -Root $OrtInstallDir -Owner 'directml' -File 'bin\DirectML.dll' -Source $source -Notice $notices
}

function Assert-OrtCudaPluginEp {
    # The plugin keeps the legacy DLL name, so only its exports tell it from a provider-bridge build.
    param([Parameter(Mandatory)][string]$OrtInstallDir)
    $dll = Join-Path $OrtInstallDir 'bin\onnxruntime_providers_cuda.dll'
    if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "CUDA plugin EP: $dll was not installed beside onnxruntime.dll" }
    $gap = @(Get-OrtPluginEpExportGap -Path $dll -ForbidProviderBridge)
    if ($gap.Count -gt 0) { throw "CUDA plugin EP: $($gap -join '; ')" }
    Write-Host "CUDA plugin EP: $dll exports the plugin ABI only"
}

function Install-OrtRuntimeSidecars {
    param([string]$SourceDir, [string]$ortInstallDir, $webgpuPlan, $webgpu, [string]$buildDir, [string[]]$cpuEpArgs = @(), $dnnlPin = $null)
    # cmake --install skips DirectML.dll (0xC0000135); the filter picks the target's redist dir of the per-platform nuget.
    $ortDmlArchDir = "$(Get-WindowsTargetArch)" -replace '^amd64$', 'x64'
    Copy-SidecarDll -SidecarName 'DirectML.dll' -SearchDir $SourceDir `
        -SidecarFilter { $_.Directory.Name -eq "$ortDmlArchDir-win" } `
        -BesidePrimary 'onnxruntime.dll' -InstallDir $ortInstallDir `
        -Reason 'the DirectML EP may fail to load at runtime (0xC0000135)'
    Install-OrtDirectMlProvenance -SearchDir $SourceDir -OrtInstallDir $ortInstallDir -ArchDir $ortDmlArchDir
    Move-OrtProviderBesideCore -OrtInstallDir $ortInstallDir
    if ($cpuEpArgs -contains '-Donnxruntime_USE_DNNL=ON') { Install-OrtDnnlRuntime -BuildDir $buildDir -OrtInstallDir $ortInstallDir -Pin $dnnlPin }

    $webgpuDllSha = if ($webgpuPlan.WebGpu) { Install-OrtWebGpuRuntime -DxcDir $webgpu.DxcDir -OrtInstallDir $ortInstallDir } else { @{} }
    if ($webgpuPlan.WebGpu) { Add-OrtWebGpuWheelNotice -BuildDir $buildDir -DxcDir $webgpu.DxcDir -DxcVersion $webgpu.Pin.DXC_VERSION }
    return $webgpuDllSha
}

function Invoke-OrtPythonWheelsAndMarker {
    param([bool]$onnxCross, $tpy, $py, [string]$buildDir, [string]$SourceDir, $webgpuPlan, $webgpu, $webgpuDllSha, $ftPlan, [string[]]$cmakeArgs, [string[]]$pythonArgs, [string]$cmakeSrc, [string]$ortInstallDir, [string]$WebGpuWorkDir, [string[]]$cpuEpArgs = @())
    # Plain `onnxruntime` wheel: our CUDA plugin + DML combo matches no upstream name suffix
    Switch-BuildPhase '6. python wheel'
    # A variable: a condition starting with a command name parses in command mode, turning `-and -not` into arguments.
    if ($onnxCross -and -not $tpy.Available) {
        Write-Host 'Skipping the onnxruntime python wheel: cross build without a target CPython (bindings were OFF above)'
    } else {
        # -CrossStage stages the target wheel unimported; the native lane installs and import-asserts it.
        Write-Host 'Building onnxruntime python wheel...'
        # The staged path comes last, after setup.py's and pip's output.
        $gilWheel = @(Invoke-PythonWheelBuild -Python $py -WorkingDir $buildDir `
                -Arguments """$SourceDir\setup.py"" bdist_wheel" `
                -ModuleName 'onnxruntime' -CrossStage)[-1]
    }
    if ($gilWheel -and $cpuEpArgs -contains '-Donnxruntime_USE_DNNL=ON') {
        $dnnlFindings = @(Get-OrtDnnlWheelFinding -Wheel $gilWheel -DnnlDll (Join-Path $ortInstallDir 'bin\dnnl.dll'))
        if ($dnnlFindings.Count -gt 0) { throw "DNNL EP wheel check:`n  $($dnnlFindings -join "`n  ")" }
    }
    if ($webgpuPlan.WebGpu) {
        $wheelFindings = @(Get-OrtWebGpuWheelFinding -Report (Get-OrtWebGpuWheelReport -Python $py.Exe) -DllSha256 $webgpuDllSha)
        if ($wheelFindings.Count -gt 0) { throw "WebGPU EP wheel check:`n  $($wheelFindings -join "`n  ")" }
    }
    # After the WebGPU check, which reads the GIL wheel's capi\ the twin's rebuild would overwrite.
    if ($ftPlan.Build) {
        Switch-BuildPhase '7. free-threaded twin (cp3XYt wheel)'
        [void](Invoke-OrtFreeThreadedTwin -GilPython $py -GilWheel $gilWheel -CmakeArgs @($cmakeArgs | Where-Object { $_ -notin $pythonArgs }) `
                -CmakeSrc $cmakeSrc -BuildDir $buildDir -SourceDir $SourceDir -InstallPrefix $ortInstallDir -Cross $onnxCross)
    }
    if ($webgpuPlan.OnLane) {
        $marker = Get-OrtWebGpuFeatureMarker -Plan $webgpuPlan -Pin $(if ($webgpu) { $webgpu.Pin }) -DllSha256 $webgpuDllSha
        [System.IO.File]::WriteAllLines((Join-Path $ortInstallDir 'ROCM-FEATURES.txt'), [string[]]$marker)
    }
    if ($webgpu) { Remove-SourceBuildTree -Path $WebGpuWorkDir }
}

$OnnxVersion = Get-SourceBuildVersion -Value $OnnxVersion -EnvironmentVariables @('ONNXRUNTIME_VERSION', 'ONNX_VERSION') -DefaultValue '1.31.1' -StripVPrefix

Write-Host "=== ONNX Runtime source build (Ninja + clang-cl + GPU: $(if ($env:GPU_TYPE) { $env:GPU_TYPE } else { 'none' })) ==="

# EAP=Stop makes every failure terminating, so the trap stamps the open phase and rethrows.
trap { Complete-SourceBuildFailure -Label 'onnx' -ErrorRecord $_; break }
Switch-BuildPhase '1. clone + source patches (DML clang-cl, rc filter)'
Invoke-OrtSourceClone -SourceDir $SourceDir -Version $OnnxVersion -ExpectedCommit $env:ONNXRUNTIME_WINDOWS_SOURCE_COMMIT | Out-Null
Write-Host "ONNX source pin verified: version=$OnnxVersion commit=$env:ONNXRUNTIME_WINDOWS_SOURCE_COMMIT"

$cmakeSrc = if (Test-Path "$SourceDir\cmake\CMakeLists.txt") { "$SourceDir\cmake" } else { $SourceDir }
$buildDir = "$SourceDir\build"
$ortInstallDir = "$InstallDir\lib\onnxruntime-source"
# A variable: a condition starting with a command name is parsed in command mode.
$onnxCross = Test-WindowsCrossTarget

Invoke-OrtSourcePatches -SourceDir $SourceDir -scriptAssetRoot $scriptAssetRoot

$py = Initialize-ToolchainPythonEnvironment

# The bindings need numpy headers at compile time, the wheel step setuptools and wheel.
Install-CpythonPip -Python $py
Switch-BuildPhase '2. python deps + cmake args'
Install-CpythonPipPin -Python $py -Name numpy, setuptools, wheel, packaging

# x86-only features atop the SIMD base; AVX-512/AMX go per TU below (docs/windows-cross-builds.md § SIMD: the failure that hides inside a green build).
$onnxTargetArch = Get-WindowsTargetArch
$baseSimdFlags = Get-WindowsTargetSimdFlags -Arch $onnxTargetArch
$x86OnlyFlags = if ($onnxTargetArch -eq 'amd64') { '/clang:-mwaitpkg /clang:-maes /clang:-mpclmul /clang:-mf16c' } else { '' }
$cxxFlags = (@('/WX-', $baseSimdFlags, $x86OnlyFlags,
               '/clang:-Wno-invalid-specialization', '/clang:-Wno-unused-value',
               (Get-WarningNoiseSuppressionFlags)) | Where-Object { $_ }) -join ' '

function Invoke-OrtRegexPatchWithFallback {
    param([Parameter(Mandatory)][string]$PatchFile, [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$RelativePath, [Parameter(Mandatory)][string]$Pattern,
        [string]$Replacement = '', [Parameter(Mandatory)][string]$WarnMessage,
        [string]$FallbackNote = 'falling back to inline regex')
    Invoke-SourcePatchWithFallback -PatchFile $PatchFile -SourceDir $SourceDir -FallbackNote $FallbackNote -Fallback {
        Invoke-InlineRegexPatch -Path (Join-Path $SourceDir $RelativePath) -Pattern $Pattern -Replacement $Replacement -WarnMessage $WarnMessage
    }
}

# CUDA stays bare unless SCCACHE_CUDA_LAUNCHER=1, and Blackwell takes it back from the PTX-only targets; see docs/windows-build-resources.md.

# GPU detection; ONNX_FORCE_CPU=1 is a dev knob that skips the hour of CUDA kernels.
$gpuEnv = Get-GpuEnvironment -ForceCpuEnvVar 'ONNX_FORCE_CPU'
$cudaUsable = Test-CudaTargetUsable -GpuEnvironment $gpuEnv -CrossTarget $onnxCross
$gpuArgs = @(Get-OrtCudaArgs -gpuEnv $gpuEnv -onnxCross $onnxCross -cudaUsable $cudaUsable -SourceDir $SourceDir -scriptAssetRoot $scriptAssetRoot)

# The host interpreter runs the build and the .pyd links the target python314.lib; Get-TargetBuildPython holds that split.
$tpy = Get-TargetBuildPython
$pythonArgs = @(Get-OrtPythonArgs -onnxCross $onnxCross -tpy $tpy)
# DirectML on both lanes; the one cross obstacle was the redist path case patched above.
$dmlArg = '-Donnxruntime_USE_DML=ON'
if ($onnxCross) { Write-Host 'ONNX: DirectML EP ON for the cross lane too (backlog #113 - the redist DOES ship bin/arm64-win/DirectML.lib; the old failure was an upper-case path, not a missing package)' }
$ortExtras = Get-OrtAdditionalBuildPlan -onnxCross $onnxCross -SourceDir $SourceDir -onnxTargetArch $onnxTargetArch -cudaUsable $cudaUsable
$kleidiSrc = $ortExtras.KleidiSrc
$kleidiArgs = $ortExtras.KleidiArgs
$ltoArgs = $ortExtras.LtoArgs
$cpuEpArgs = $ortExtras.CpuEpArgs
$dnnlPin = $ortExtras.DnnlPin

$cmakeArgs = @(
    '-Donnxruntime_BUILD_SHARED_LIB=ON', '-Donnxruntime_BUILD_UNIT_TESTS=OFF', '-Donnxruntime_BUILD_BENCHMARKS=OFF'
    $dmlArg, '-Dprotobuf_MSVC_STATIC_RUNTIME=OFF'
) + $pythonArgs + @(
    "-DCMAKE_CXX_FLAGS:STRING=$cxxFlags"
) + $gpuArgs + $kleidiArgs + $ltoArgs + $cpuEpArgs
$webgpuSetup = Initialize-OrtWebGpuSetup -gpuEnv $gpuEnv -onnxCross $onnxCross -SourceDir $SourceDir -WebGpuWorkDir $WebGpuWorkDir -py $py -cmakeArgs $cmakeArgs
$webgpuPlan = $webgpuSetup.Plan
$webgpu = $webgpuSetup.Input
$cmakeArgs = $webgpuSetup.CmakeArgs

# MLAS's amd64 MASM kernels stay on MSVC's ml64: llvm-ml 22 cannot assemble them.
Switch-BuildPhase '3. cmake configure'
# Tee'd, so the log shows which assembler configure found.
$ortCfgLog = Get-PersistentBuildLogPath -Name 'onnxruntime-configure.log' -FallbackDir $buildDir
$ftPlan = Get-FreeThreadedTwinPlan -Distribution 'onnxruntime'
Write-Host $ftPlan.Reason
# -Settle when the twin will re-configure this tree, so both passes compile with the same command lines.
Invoke-CmakeConfigure -SourceDir $cmakeSrc -BuildDir $buildDir -InstallPrefix $ortInstallDir -ExtraArgs $cmakeArgs -Settle:$ftPlan.Build 2>&1 |
    Tee-Object -FilePath $ortCfgLog
Assert-OrtConfiguredFeatures -onnxCross $onnxCross -ortCfgLog $ortCfgLog -buildDir $buildDir -ltoArgs $ltoArgs -kleidiArgs $kleidiArgs -kleidiSrc $kleidiSrc -webgpuPlan $webgpuPlan -cpuEpArgs $cpuEpArgs

Switch-BuildPhase '4. post-configure _deps patches + ninja-file tags'

# Post-configure patches on the fetched _deps, inline: static patches rot when ORT's dep pointer moves

Invoke-OrtDependencyPatches -buildDir $buildDir -cudaUsable $cudaUsable

Update-OrtNinjaFile -BuildDir $buildDir -SourceDir $SourceDir -Cross $onnxCross

# The ninja log lives on the persistent sccache mount, which outlives a failed solve.
$ninjaLog = Get-PersistentBuildLogPath -Name 'onnx-ninja.log' -FallbackDir $buildDir
# MemGBPerJob=2 is measured: the peak per-process working set is about 1 GB; the -j2 retry is incremental.
Switch-BuildPhase '5. ninja build + install'
Invoke-NinjaBuildWithRetry -BuildDir $buildDir -RetryJobs 2 -MemGBPerJob 2 -Install -LogFile $ninjaLog

# Hit-rate evidence on stderr, which the 2 MiB step-log clip never truncates.
Write-SccacheStatsToStderr -Advanced -RequireRemote

$webgpuDllSha = Install-OrtRuntimeSidecars -SourceDir $SourceDir -ortInstallDir $ortInstallDir -webgpuPlan $webgpuPlan -webgpu $webgpu -buildDir $buildDir -cpuEpArgs $cpuEpArgs -dnnlPin $dnnlPin
if ($cudaUsable) { Assert-OrtCudaPluginEp -OrtInstallDir $ortInstallDir }

Invoke-OrtPythonWheelsAndMarker -onnxCross $onnxCross -tpy $tpy -py $py -buildDir $buildDir -SourceDir $SourceDir -webgpuPlan $webgpuPlan -webgpu $webgpu -webgpuDllSha $webgpuDllSha -ftPlan $ftPlan -cmakeArgs $cmakeArgs -pythonArgs $pythonArgs -cmakeSrc $cmakeSrc -ortInstallDir $ortInstallDir -WebGpuWorkDir $WebGpuWorkDir -cpuEpArgs $cpuEpArgs

Complete-CurrentBuildPhase
Write-BuildPhaseSummary -Label 'onnx'
Complete-SourceBuild -Banner '=== ONNX Runtime source build completed ===' -SourceDir $SourceDir  # cleanup + banner + exit 0 (see module help)
