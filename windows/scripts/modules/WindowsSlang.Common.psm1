# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

# Twin of linux/scripts/lib/slang-compile.sh, keep them in step: see docs/slang-shader-compilation.md

# Module scope does not inherit the caller's, and Write-Error must terminate: a missing slangc is never a silent skip.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# No -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level.
if (-not (Get-Module -Name 'WindowsScripts.Shared')) { Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') }

# --- Combined-WGSL emit guard: see docs/slang-shader-compilation.md § The combined-emit outcomes ---

# In an IO struct (any @builtin/@location member) every member needs one; returns the offenders, empty when valid.
function Test-WgslVaryingsAreLocated {
    param([Parameter(Mandatory)][string]$Path)

    $lines = [IO.File]::ReadAllLines($Path)
    $offenders = @()
    $i = 0
    while ($i -lt $lines.Count) {
        $head = [regex]::Match($lines[$i], '^struct\s+([A-Za-z_]\w*)')
        $i++
        if (-not $head.Success) { continue }
        if ($i -lt $lines.Count -and $lines[$i].Trim() -eq '{') { $i++ }

        $members = @()
        while ($i -lt $lines.Count -and -not $lines[$i].TrimStart().StartsWith('}')) {
            $m = [regex]::Match($lines[$i], '^\s*((?:@\w+\([^)]*\)\s*)*)([A-Za-z_]\w*)\s*:\s*\S.*?,?\s*$')
            if ($m.Success) {
                $members += [pscustomobject]@{
                    Line  = $i + 1
                    Attrs = $m.Groups[1].Value
                    Text  = $lines[$i]
                }
            }
            $i++
        }

        $isIoStruct = @($members | Where-Object { $_.Attrs -match '@builtin\(|@location\(' }).Count -gt 0
        if (-not $isIoStruct) { continue }
        foreach ($member in $members) {
            if ($member.Attrs -notmatch '@builtin\(|@location\(') {
                $offenders += "$($member.Line): struct $($head.Groups[1].Value): $($member.Text.Trim())"
            }
        }
    }
    return , $offenders
}

# MAJOR.MINOR only; an unparseable version counts as new enough, since the emit guard is the backstop.
function Test-SlangcVersionAtLeast {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Have,
          [Parameter(Mandatory)][AllowEmptyString()][string]$Want)

    $haveMatch = [regex]::Match($Have, '^(\d+)\.(\d+)')
    $wantMatch = [regex]::Match($Want, '^(\d+)\.(\d+)')
    if (-not $haveMatch.Success -or -not $wantMatch.Success) { return $true }

    $haveVersion = [version]::new([int]$haveMatch.Groups[1].Value, [int]$haveMatch.Groups[2].Value)
    $wantVersion = [version]::new([int]$wantMatch.Groups[1].Value, [int]$wantMatch.Groups[2].Value)
    return $haveVersion -ge $wantVersion
}

# The Linux image's slangc release for Windows, kept per version and hash: the WGSL is compared as text, and each release words it anew.
function Install-PinnedSlang {
    param([string]$CacheRoot = [IO.Path]::GetTempPath())
    # Both from the file: an older image's environment holds only one of the two.
    $pins = ConvertFrom-VersionsEnv -Path (Join-Path $PSScriptRoot '..\..\..\linux\scripts\01-core\versions.env')
    $version = $pins['SLANG_VERSION']
    $sha256 = $pins['SLANG_WINDOWS_X86_64_SHA256']
    if (-not $version -or -not $sha256) { throw 'versions.env must pin SLANG_VERSION and SLANG_WINDOWS_X86_64_SHA256.' }
    $installDir = Join-Path $CacheRoot "slang-$version-$($sha256.Substring(0, 12))"
    $slangc = Join-Path $installDir 'bin' 'slangc.exe'
    if (Test-Path -LiteralPath $slangc -PathType Leaf) { return $slangc }

    $asset = "slang-$version-windows-x86_64.zip"
    $staging = Join-Path $CacheRoot "slang-$([guid]::NewGuid().ToString('N'))"
    $archive = "$staging.zip"
    try {
        Invoke-DownloadWithRetry -Url "https://github.com/shader-slang/slang/releases/download/v$version/$asset" `
            -DestinationPath $archive -Description "$asset (SLANG_WINDOWS_X86_64_SHA256)" -ExpectSignature PK -ExpectedSha256 $sha256
        Expand-Archive -LiteralPath $archive -DestinationPath $staging
        if (-not (Test-Path -LiteralPath (Join-Path $staging 'bin' 'slangc.exe') -PathType Leaf)) { throw "$asset holds no bin\slangc.exe" }
        # A folder left without slangc is a broken install; the move makes a new one appear whole.
        if (Test-Path -LiteralPath $installDir) { Remove-Item -LiteralPath $installDir -Recurse -Force }
        Move-Item -LiteralPath $staging -Destination $installDir
    } finally {
        Remove-Item -LiteralPath $archive, $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
    return $slangc
}

# $env:SLANGC, else the pinned release; never the Vulkan SDK's slangc, whose version follows the SDK's.
function Resolve-Slangc {
    if ($env:SLANGC) {
        if (-not (Test-Path -LiteralPath $env:SLANGC -PathType Leaf)) { throw "SLANGC names no file: $env:SLANGC" }
        return $env:SLANGC
    }
    return Install-PinnedSlang
}

# Every subdirectory on -I, so `import aces` finds common/aces.slang wherever the importer lives.
function Get-SlangIncludeArgument {
    param(
        [Parameter(Mandatory)][string]$SourceRoot,
        [Parameter(Mandatory)][string]$SourceDirectory,
        [string[]]$AdditionalSourceRoots = @()
    )

    # Order matters, the first <name>.slang wins: sorted, top-level common\ first, build tree out; same as the Linux twin.
    $includeArgs = @('-I', $SourceRoot, '-I', $SourceDirectory)
    $buildRoot = Join-Path $SourceRoot 'build'
    $subdirs = Get-ChildItem -Path $SourceRoot -Directory -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -ne $buildRoot -and -not $_.FullName.StartsWith($buildRoot + [System.IO.Path]::DirectorySeparatorChar) } |
        Sort-Object -Property FullName
    $commonDir = Join-Path $SourceRoot 'common'
    foreach ($d in @($subdirs | Where-Object { $_.FullName -eq $commonDir })) {
        $includeArgs += '-I'; $includeArgs += $d.FullName
    }
    foreach ($d in @($subdirs | Where-Object { $_.FullName -ne $commonDir })) {
        $includeArgs += '-I'; $includeArgs += $d.FullName
    }
    foreach ($root in $AdditionalSourceRoots) {
        foreach ($argument in (Get-SlangIncludeArgument -SourceRoot $root -SourceDirectory $root)) {
            $includeArgs += $argument
        }
    }
    return , $includeArgs
}


function Read-SlangManifestJson {
    param([string]$ManifestFile)
    return ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($ManifestFile))
}

function Resolve-SlangManifestImport {
    param([string]$ManifestPath, [pscustomobject]$Manifest)
    if (-not $Manifest.PSObject.Properties['wgslManifest']) { return $null }
    if ([IO.Path]::IsPathRooted($Manifest.wgslManifest)) { return $Manifest.wgslManifest }
    return Join-Path (Split-Path $ManifestPath -Parent) $Manifest.wgslManifest
}

# Imports the WebGPU owner's entries without copying its manifest into each consumer.
function Get-SlangShaderManifest {
    param([Parameter(Mandatory)][string]$Path)
    $doc = Read-SlangManifestJson -ManifestFile $Path
    $ownerPath = Resolve-SlangManifestImport -ManifestPath $Path -Manifest $doc
    if ($null -ne $ownerPath) {
        $owner = Read-SlangManifestJson -ManifestFile $ownerPath
        $doc.manifest = @($doc.manifest) + @($owner.manifest)
        $prefix = if ($doc.PSObject.Properties['wgslDestinationPrefix']) { $doc.wgslDestinationPrefix } else { '' }
        $rows = @($owner.wgslMap | ForEach-Object {
            [pscustomobject]@{src = $_.src; out = $_.out; dst = if ($prefix) { Join-Path $prefix $_.dst } else { $_.dst }}
        })
        $doc | Add-Member -Force NoteProperty wgslMap $rows
        $doc | Add-Member -Force NoteProperty depthTexturePatches $owner.depthTexturePatches
        $doc | Add-Member -Force NoteProperty minSlangcVersionForWgsl $owner.minSlangcVersionForWgsl
    }
    return $doc
}

function Resolve-SlangPinnedDestination {
    param([string]$DestinationRoot, [string]$RelativeDir, [string]$Name)
    $root = [IO.Path]::GetFullPath($DestinationRoot)
    if ([IO.Path]::IsPathRooted($RelativeDir)) { throw "WGSL destination is not relative: $RelativeDir" }
    $destination = [IO.Path]::GetFullPath((Join-Path (Join-Path $root $RelativeDir) $Name))
    $relative = [IO.Path]::GetRelativePath($root, $destination)
    if ([IO.Path]::IsPathRooted($relative) -or $relative -eq '..' -or
        $relative.StartsWith(('..' + [IO.Path]::DirectorySeparatorChar), [StringComparison]::Ordinal)) {
        throw "WGSL destination escapes the root: $RelativeDir/$Name"
    }
    return $destination
}

function Get-SlangWgslDestinationPaths {
    param([object[]]$Mappings, [string]$DestinationRoot)
    if ($null -eq $Mappings -or $Mappings.Count -eq 0) { throw 'WGSL output parity has no manifest mappings' }
    if ([string]::IsNullOrWhiteSpace($DestinationRoot)) { throw 'WGSL destination root is empty' }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($mapping in $Mappings) {
        $name = [string]$mapping.out
        if ($name -notmatch '^[^\\/]+\.wgsl$' -or -not $seen.Add($name)) { throw "Invalid or duplicate WGSL output name: $name" }
        $relativeDir = [string]$mapping.dst
        $destination = Resolve-SlangPinnedDestination -DestinationRoot $DestinationRoot -RelativeDir $relativeDir -Name $name
        [pscustomobject]@{ Name = $name; RelativeDir = $relativeDir; Destination = $destination }
    }
}

# The compiler overwrites pinned WGSL, so preserve its original bytes before invoking it.
function Copy-SlangPinnedWgslSnapshot {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Mappings,
        [Parameter(Mandatory)][string]$DestinationRoot,
        [Parameter(Mandatory)][string]$SnapshotRoot
    )
    $paths = @(Get-SlangWgslDestinationPaths -Mappings $Mappings -DestinationRoot $DestinationRoot)
    $missing = @($paths | Where-Object { -not (Test-Path -LiteralPath $_.Destination -PathType Leaf) })
    if ($missing.Count -gt 0) { throw "Missing pinned WGSL before compilation: $($missing.Destination -join '; ')" }
    if (Test-Path -LiteralPath $SnapshotRoot) { throw "WGSL snapshot root already exists: $SnapshotRoot" }
    [IO.Directory]::CreateDirectory($SnapshotRoot) | Out-Null
    foreach ($path in $paths) {
        $target = Join-Path (Join-Path $SnapshotRoot $path.RelativeDir) $path.Name
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        [IO.File]::Copy($path.Destination, $target)
    }
}

function Assert-SlangWgslOutputsMatch {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Mappings,
        [Parameter(Mandatory)][string]$CombinedOutputDir,
        [Parameter(Mandatory)][string]$DestinationRoot
    )
    $paths = @(Get-SlangWgslDestinationPaths -Mappings $Mappings -DestinationRoot $DestinationRoot)
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    $verified = [Collections.Generic.List[object]]::new()
    $problems = [Collections.Generic.List[string]]::new()
    foreach ($path in $paths) {
        $name = $path.Name
        $generated = Join-Path $CombinedOutputDir "combined_$name"
        $destination = $path.Destination
        if (-not (Test-Path -LiteralPath $generated -PathType Leaf)) { $problems.Add("missing generated $name"); continue }
        if (-not (Test-Path -LiteralPath $destination -PathType Leaf)) { $problems.Add("missing pinned $destination"); continue }
        $emittedText = $utf8.GetString([IO.File]::ReadAllBytes($generated)).Replace("`r`n", "`n")
        $pinnedText = $utf8.GetString([IO.File]::ReadAllBytes($destination)).Replace("`r`n", "`n")
        if ($emittedText -cne $pinnedText) { $problems.Add("$name differs from pinned $destination"); continue }
        $verified.Add([pscustomobject]@{ Name = $name; Generated = $generated; Destination = $destination })
    }
    if ($problems.Count -gt 0) { throw "Generated WGSL differs from the pinned tree: $($problems -join '; ')" }
    return $verified.ToArray()
}

function Resolve-SlangSourcePath {
    param([string]$Relative, [string]$SourceRoot, [string[]]$AdditionalSourceRoots = @())
    foreach ($root in @($SourceRoot) + $AdditionalSourceRoots) {
        $path = Join-Path $root $Relative
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    return Join-Path $SourceRoot $Relative
}

function Get-SlangSourceInputs {
    param([string]$SourcePath, [string]$SourceRoot, [string[]]$AdditionalSourceRoots = @())
    $includeArgs = Get-SlangIncludeArgument -SourceRoot $SourceRoot -SourceDirectory (Split-Path $SourcePath -Parent) -AdditionalSourceRoots $AdditionalSourceRoots
    return [pscustomobject]@{ Path = $SourcePath; IncludeArgs = $includeArgs }
}

function Get-SlangNewestInputStamp {
    param(
        [Parameter(Mandatory)][string]$SourceRoot,
        [string[]]$AdditionalSourceRoots = @(),
        [Parameter(Mandatory)][string]$ManifestPath,
        [Parameter(Mandatory)][object]$Manifest
    )
    # An import or manifest edit can retarget any output, so every source contributes to staleness.
    $allSlangFiles = @(foreach ($root in @($SourceRoot) + $AdditionalSourceRoots) {
        Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.slang' -ErrorAction SilentlyContinue
    })
    $ownerPath = Resolve-SlangManifestImport -ManifestPath $ManifestPath -Manifest $Manifest
    if ($null -ne $ownerPath) { $allSlangFiles += Get-Item -LiteralPath $ownerPath }
    return (($allSlangFiles + @(Get-Item $ManifestPath)) |
        Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).LastWriteTimeUtc
}

# A SPIR-V module's words; throws when the file is not a little-endian module.
function Read-SpirvWord {
    param([Parameter(Mandatory)][string]$Path)
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 20 -or $bytes.Length % 4) { throw "${Path}: not a SPIR-V module" }
    $words = [uint32[]]::new($bytes.Length / 4)
    [Buffer]::BlockCopy($bytes, 0, $words, 0, $bytes.Length)
    if ($words[0] -ne 0x07230203) { throw "${Path}: not a little-endian SPIR-V module" }
    return , $words
}

function Write-SpirvWord {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][uint32[]]$Words)
    $bytes = [byte[]]::new($Words.Length * 4)
    [Buffer]::BlockCopy($Words, 0, $bytes, 0, $bytes.Length)
    [IO.File]::WriteAllBytes($Path, $bytes)
}

# SPIR-V opcodes and enumerants the Invariant pass reads.
$script:Spirv = @{ OpTypePointer = 32; OpVariable = 59; OpDecorate = 71; OpMemberDecorate = 72
    BuiltIn = 11; Invariant = 18; Position = 0; Output = 3 }

function Split-SpirvInstruction {
    param([Parameter(Mandatory)][uint32[]]$Words, [Parameter(Mandatory)][string]$Path)
    $instructions = [Collections.Generic.List[uint32[]]]::new()
    $index = 5
    while ($index -lt $Words.Length) {
        $count = [int]($Words[$index] -shr 16)
        if ($count -eq 0 -or $index + $count -gt $Words.Length) { throw "${Path}: truncated instruction at word $index" }
        $instructions.Add([uint32[]]$Words[$index..($index + $count - 1)])
        $index += $count
    }
    return , $instructions
}

# Output variables, the pointees of Output pointers, and the ids (or id:member) already Invariant.
function Get-SpirvOutputFact {
    param([Parameter(Mandatory)][AllowEmptyCollection()][Collections.Generic.List[uint32[]]]$Instructions)
    $op = $script:Spirv
    $facts = @{ Variables = [Collections.Generic.HashSet[uint32]]::new(); Pointees = [Collections.Generic.HashSet[uint32]]::new()
        Invariant = [Collections.Generic.HashSet[string]]::new() }
    foreach ($inst in $Instructions) {
        $code = $inst[0] -band 0xFFFF
        if ($code -eq $op.OpVariable -and $inst[3] -eq $op.Output) { [void]$facts.Variables.Add($inst[2]) }
        if ($code -eq $op.OpTypePointer -and $inst[2] -eq $op.Output) { [void]$facts.Pointees.Add($inst[3]) }
        if ($code -eq $op.OpDecorate -and $inst[2] -eq $op.Invariant) { [void]$facts.Invariant.Add("$($inst[1])") }
        if ($code -eq $op.OpMemberDecorate -and $inst[3] -eq $op.Invariant) { [void]$facts.Invariant.Add("$($inst[1]):$($inst[2])") }
    }
    return $facts
}

# The Invariant decoration an Output BuiltIn Position decoration needs, as Key and Words; $null for any other instruction.
function Get-SpirvInvariantFor {
    param([Parameter(Mandatory)][uint32[]]$Inst, [Parameter(Mandatory)][hashtable]$Facts)
    $op = $script:Spirv
    $code = $Inst[0] -band 0xFFFF
    if ($code -eq $op.OpDecorate -and $Inst.Length -ge 4 -and $Inst[2] -eq $op.BuiltIn -and $Inst[3] -eq $op.Position -and
        $Facts.Variables.Contains($Inst[1])) {
        return @{ Key = "$($Inst[1])"; Words = [uint32[]]@(((3 -shl 16) -bor $op.OpDecorate), $Inst[1], $op.Invariant) }
    }
    if ($code -eq $op.OpMemberDecorate -and $Inst.Length -ge 5 -and $Inst[3] -eq $op.BuiltIn -and $Inst[4] -eq $op.Position -and
        $Facts.Pointees.Contains($Inst[1])) {
        return @{ Key = "$($Inst[1]):$($Inst[2])"; Words = [uint32[]]@(((4 -shl 16) -bor $op.OpMemberDecorate), $Inst[1], $Inst[2], $op.Invariant) }
    }
    return $null
}

# Decorates every Output BuiltIn Position Invariant in place; returns how many it added. docs/slang-shader-compilation.md#invariant-position
function Add-SpirvInvariantPosition {
    param([Parameter(Mandatory)][string]$Path)
    $words = Read-SpirvWord -Path $Path
    $instructions = Split-SpirvInstruction -Words $words -Path $Path
    $facts = Get-SpirvOutputFact -Instructions $instructions

    $patched = [Collections.Generic.List[uint32]]::new()
    $patched.AddRange([uint32[]]$words[0..4])
    $added = 0
    foreach ($inst in $instructions) {
        $patched.AddRange($inst)
        $extra = Get-SpirvInvariantFor -Inst $inst -Facts $facts
        if ($extra -and $facts.Invariant.Add($extra.Key)) {
            $patched.AddRange($extra.Words)
            $added++
        }
    }

    if ($added -gt 0) { Write-SpirvWord -Path $Path -Words $patched.ToArray() }
    return $added
}

# spirv-val beside the resolved slangc, then the Vulkan SDK's, then PATH; $null when none has it.
function Resolve-SpirvVal {
    param([Parameter(Mandatory)][string]$Slangc)
    $directories = @(Split-Path $Slangc -Parent) + @(if ($env:VULKAN_SDK) { Join-Path $env:VULKAN_SDK 'Bin' })
    foreach ($directory in $directories) {
        $candidate = Join-Path $directory 'spirv-val.exe'
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    $cmd = Get-Command spirv-val.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

# The Invariant pass, then spirv-val on a patched module; returns a failure text, $null when it passed.
function Invoke-SpirvInvariantPositionPass {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Slangc)
    try {
        $added = Add-SpirvInvariantPosition -Path $Path
    } catch {
        return "$_"
    }
    if ($added -eq 0) { return $null }
    $validator = Resolve-SpirvVal -Slangc $Slangc
    if (-not $validator) {
        Write-Warning "spirv-val not found: $Path is decorated Invariant but unvalidated"
        return $null
    }
    & $validator --target-env vulkan1.3 $Path
    if ($LASTEXITCODE -ne 0) { return "spirv-val rejected $Path" }
    return $null
}

function Invoke-SlangTargetCompile {
    param(
        [Parameter(Mandatory)][object]$Entry,
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][string]$SpirvOutputRoot,
        [Parameter(Mandatory)][string]$WgslOutputRoot,
        [Parameter(Mandatory)][datetime]$NewestSource,
        [string[]]$IncludeArgs = @(),
        [Parameter(Mandatory)][string]$Slangc,
        [switch]$InvariantPosition
    )
    $outExt = if ($Target -eq 'spirv') { 'spv' } else { 'wgsl' }
    $outDir = if ($Target -eq 'spirv') { $SpirvOutputRoot } else { $WgslOutputRoot }
    if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
    # The source subdirectory prevents equal entry-point names from colliding.
    $relDir = Split-Path $Entry.file -Parent
    $targetOutDir = if ($relDir) { Join-Path $outDir $relDir } else { $outDir }
    if (-not (Test-Path $targetOutDir)) { New-Item -ItemType Directory -Force -Path $targetOutDir | Out-Null }
    $baseName = [IO.Path]::GetFileNameWithoutExtension($Entry.file)
    $outFile = Join-Path $targetOutDir "$baseName.$($Entry.entry).$outExt"

    if (Test-Path $outFile) {
        $outStamp = (Get-Item $outFile).LastWriteTimeUtc
        if ($outStamp -ge $NewestSource) {
            Write-Host "[INFO] Up to date: $outFile"
            return [pscustomobject]@{ Compiled = $false; Failure = $null }
        }
        Write-Host "[INFO] Stale, recompiling: $outFile"
    }

    Write-Host "[INFO] Compiling $($Entry.file) ($($Entry.entry) / $($Entry.stage)) -> $Target"
    $slangArgs = @('-target', $Target, '-stage', $Entry.stage, '-entry', $Entry.entry) + $IncludeArgs + @('-o', $outFile, $SourcePath)
    & $Slangc $slangArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "slangc failed: $($Entry.file) $($Entry.entry) -> $Target"
        return [pscustomobject]@{ Compiled = $false; Failure = "$SourcePath ($($Entry.entry) -> $Target)" }
    }
    if ($InvariantPosition -and $Target -eq 'spirv') {
        $passFailure = Invoke-SpirvInvariantPositionPass -Path $outFile -Slangc $Slangc
        if ($passFailure) {
            Write-Warning "Invariant Position pass failed: $passFailure"
            # Removed, so the next run's staleness check compiles it again instead of keeping a bad module.
            Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue
            return [pscustomobject]@{ Compiled = $false; Failure = "$SourcePath ($($Entry.entry) -> $Target, Invariant Position)" }
        }
    }
    return [pscustomobject]@{ Compiled = $true; Failure = $null }
}

function Invoke-SlangManifestEntry {
    param(
        [Parameter(Mandatory)][object]$Entry,
        [Parameter(Mandatory)][string]$SourceRoot,
        [string[]]$AdditionalSourceRoots = @(),
        [Parameter(Mandatory)][string]$SpirvOutputRoot,
        [Parameter(Mandatory)][string]$WgslOutputRoot,
        [Parameter(Mandatory)][datetime]$NewestSource,
        [Parameter(Mandatory)][string]$Slangc,
        [switch]$InvariantPosition
    )
    $srcPath = Resolve-SlangSourcePath -Relative $Entry.file -SourceRoot $SourceRoot -AdditionalSourceRoots $AdditionalSourceRoots
    if (-not (Test-Path $srcPath)) {
        Write-Warning "Manifest references missing file: $srcPath"
        return [pscustomobject]@{ Failures = @($srcPath); Compiled = 0 }
    }

    $source = Get-SlangSourceInputs -SourcePath $srcPath -SourceRoot $SourceRoot -AdditionalSourceRoots $AdditionalSourceRoots
    $failed = @()
    $compiled = 0
    foreach ($target in $Entry.targets) {
        $result = Invoke-SlangTargetCompile -Entry $Entry -SourcePath $source.Path -Target $target `
            -SpirvOutputRoot $SpirvOutputRoot -WgslOutputRoot $WgslOutputRoot -NewestSource $NewestSource `
            -IncludeArgs $source.IncludeArgs -Slangc $Slangc -InvariantPosition:$InvariantPosition
        if ($result.Failure) { $failed += $result.Failure }
        if ($result.Compiled) { $compiled++ }
    }
    return [pscustomobject]@{ Failures = @($failed); Compiled = $compiled }
}

function Invoke-SlangCombinedEmitOne {
    param(
        [Parameter(Mandatory)][object]$Entry,
        [Parameter(Mandatory)][object]$Manifest,
        [Parameter(Mandatory)][string]$SourcePath,
        [string[]]$IncludeArgs = @(),
        [Parameter(Mandatory)][string]$CombinedOutputDir,
        [Parameter(Mandatory)][string]$DestinationRoot,
        [Parameter(Mandatory)][string]$Slangc,
        [Parameter(Mandatory)][AllowEmptyString()][string]$SlangcVersion
    )
    $tmpOut = Join-Path $CombinedOutputDir "combined_$($Entry.out)"
    # The combined emit needs every entry point, so no -entry or -stage is passed.
    & $Slangc -target wgsl $IncludeArgs -o $tmpOut $SourcePath
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Combined WGSL emit failed: $($Entry.src)"
        return 'failed'
    }

    $patchProp = $Manifest.depthTexturePatches.PSObject.Properties[$Entry.out]
    if ($patchProp) {
        $wgslText = Get-Content -Path $tmpOut -Raw
        foreach ($p in @($patchProp.Value)) {
            $patched = $wgslText -replace $p.pattern, $p.replacement
            if ($patched -eq $wgslText) {
                Write-Warning "$($Entry.out) depth-texture patch '$($p.pattern)' matched nothing - slangc output may have changed"
            }
            $wgslText = $patched
        }
        Set-Content -Path $tmpOut -Value $wgslText -NoNewline -Encoding utf8
    }

    # The destination stays intact until the emitted file passes the varying check.
    $offenders = Test-WgslVaryingsAreLocated -Path $tmpOut
    if ($offenders.Count -gt 0) {
        Write-Warning ("[ERROR] $($Entry.out): slangc $SlangcVersion emitted varying struct member(s) with " +
            "neither @builtin nor @location - that is not valid WGSL and wgpu/naga will reject it. Emit kept " +
            "at $tmpOut; $($Entry.dst)/$($Entry.out) NOT overwritten:`n  " + ($offenders -join "`n  "))
        return 'invalid'
    }

    $dstDir = Join-Path $DestinationRoot $Entry.dst
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
    Copy-Item -Path $tmpOut -Destination (Join-Path $dstDir $Entry.out) -Force
    return 'emitted'
}

function Invoke-SlangCombinedEmits {
    param(
        [Parameter(Mandatory)][object]$Manifest,
        [Parameter(Mandatory)][string]$SourceRoot,
        [string[]]$AdditionalSourceRoots = @(),
        [Parameter(Mandatory)][string]$CombinedOutputDir,
        [Parameter(Mandatory)][string]$DestinationRoot,
        [Parameter(Mandatory)][string]$Slangc
    )
    $wgslFailed = @()
    $wgslInvalid = @()
    $wgslEmitted = 0
    if (-not (Test-Path $CombinedOutputDir)) { New-Item -ItemType Directory -Force -Path $CombinedOutputDir | Out-Null }

    # Below the floor the emit is skipped, leaving checked-in WGSL untouched.
    $minSlangcVersion = if ($Manifest.PSObject.Properties['minSlangcVersionForWgsl']) {
        $Manifest.minSlangcVersionForWgsl
    } else { '' }
    $slangcVersion = (& $Slangc -version 2>&1 | Select-Object -First 1 | Out-String).Trim()
    $wgslEmitEnabled = $true
    if ($minSlangcVersion -and -not (Test-SlangcVersionAtLeast -Have $slangcVersion -Want $minSlangcVersion)) {
        $wgslEmitEnabled = $false
        Write-Warning ("slangc $slangcVersion is older than $minSlangcVersion, whose combined (whole-module) WGSL " +
            'emit is the first known-correct one: older builds drop @location(N) from varying structs and produce ' +
            'WGSL that wgpu/naga rejects. SKIPPING the combined WGSL emit - the checked-in Rust-crate WGSL is left ' +
            'untouched. See docs/shader-build-pipeline.md.')
    }

    foreach ($entry in $(if ($wgslEmitEnabled) { @($Manifest.wgslMap) } else { @() })) {
        $srcPath = Resolve-SlangSourcePath -Relative $entry.src -SourceRoot $SourceRoot -AdditionalSourceRoots $AdditionalSourceRoots
        if (-not (Test-Path $srcPath)) { continue }
        $source = Get-SlangSourceInputs -SourcePath $srcPath -SourceRoot $SourceRoot -AdditionalSourceRoots $AdditionalSourceRoots
        $outcome = Invoke-SlangCombinedEmitOne -Entry $entry -Manifest $Manifest -SourcePath $source.Path `
            -IncludeArgs $source.IncludeArgs -CombinedOutputDir $CombinedOutputDir `
            -DestinationRoot $DestinationRoot -Slangc $Slangc -SlangcVersion $slangcVersion
        if ($outcome -eq 'failed') { $wgslFailed += $entry.src }
        if ($outcome -eq 'invalid') { $wgslInvalid += $entry.out }
        if ($outcome -eq 'emitted') { $wgslEmitted++ }
    }

    if ($wgslFailed.Count -gt 0) {
        Write-Warning ("Combined WGSL emit failed for $($wgslFailed.Count) file(s):`n  " + ($wgslFailed -join "`n  "))
    }
    return [pscustomobject]@{
        Failed = @($wgslFailed)
        Invalid = @($wgslInvalid)
        Emitted = $wgslEmitted
        MinVersion = $minSlangcVersion
        Version = $slangcVersion
    }
}

# Full pipeline; -DestinationRoot is the consuming repo root that wgslMap "dst" paths resolve against.
function Invoke-SlangShaderCompile {
    param(
        [Parameter(Mandatory)][string]$ManifestPath,
        [Parameter(Mandatory)][string]$SourceRoot,
        [string]$SpirvOutputRoot,
        [string]$WgslOutputRoot,
        [string]$CombinedOutputDir,
        [string]$DestinationRoot = (Get-Location).Path,
        [string[]]$AdditionalSourceRoots = @()
    )

    if (-not $SpirvOutputRoot) { $SpirvOutputRoot = Join-Path $SourceRoot 'build\spirv' }
    if (-not $WgslOutputRoot) { $WgslOutputRoot = Join-Path $SourceRoot 'build\wgsl' }
    if (-not $CombinedOutputDir) { $CombinedOutputDir = Join-Path $SourceRoot 'build' }

    if (-not (Test-Path $SourceRoot)) {
        Write-Host "[WARN] Slang shader directory not found: $SourceRoot - skipping"
        return
    }

    if (-not (Test-Path $ManifestPath)) {
        # Contract (bash twin): exit 2 - a missing prerequisite, never a silent skip.
        Write-Error "Shader manifest not found: $ManifestPath"
        return
    }

    $slangc = Resolve-Slangc
    Write-Host "[INFO] Using slangc: $slangc"

    foreach ($root in $AdditionalSourceRoots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw "Additional shader source root not found: $root" }
    }
    $manifestData = Get-SlangShaderManifest -Path $ManifestPath
    # Rows flagged "disabled" are kept in the JSON as documentation only.
    $manifestRows = @($manifestData.manifest | Where-Object {
        -not ($_.PSObject.Properties['disabled'] -and $_.disabled)
    })

    $newestSource = Get-SlangNewestInputStamp -SourceRoot $SourceRoot -AdditionalSourceRoots $AdditionalSourceRoots `
        -ManifestPath $ManifestPath -Manifest $manifestData
    $invariantPosition = [bool]($manifestData.PSObject.Properties['spirvInvariantPosition'] -and
        $manifestData.spirvInvariantPosition -eq $true)
    $failed = @()
    $compiled = 0
    foreach ($entry in $manifestRows) {
        $result = Invoke-SlangManifestEntry -Entry $entry -SourceRoot $SourceRoot `
            -AdditionalSourceRoots $AdditionalSourceRoots -SpirvOutputRoot $SpirvOutputRoot `
            -WgslOutputRoot $WgslOutputRoot -NewestSource $newestSource -Slangc $slangc `
            -InvariantPosition:$invariantPosition
        $failed += @($result.Failures)
        $compiled += $result.Compiled
    }
    if ($failed.Count -gt 0) {
        Write-Error ("Slang compilation failed for $($failed.Count) entry point(s):`n  " + ($failed -join "`n  "))
        return
    }

    $combinedResult = Invoke-SlangCombinedEmits -Manifest $manifestData -SourceRoot $SourceRoot `
        -AdditionalSourceRoots $AdditionalSourceRoots -CombinedOutputDir $CombinedOutputDir `
        -DestinationRoot $DestinationRoot -Slangc $slangc
    $wgslEmitted = $combinedResult.Emitted
    $wgslInvalid = @($combinedResult.Invalid)
    $minSlangcVersion = $combinedResult.MinVersion
    $slangcVersion = $combinedResult.Version

    Write-Host "[INFO] Slang shader compilation finished ($compiled SPIR-V/WGSL artifact(s) + $wgslEmitted combined WGSL file(s))"

    # Fatal but last, so the summary still prints: an invalid emit is a toolchain regression.
    if ($wgslInvalid.Count -gt 0) {
        Write-Error ("$($wgslInvalid.Count) combined WGSL emit(s) had varying struct members without " +
            "@builtin/@location:`n  " + ($wgslInvalid -join "`n  ") +
            "`nNone of them were copied into the destination shader directories. Fix the toolchain (slangc >= " +
            "$minSlangcVersion is known good; this run used $slangcVersion) - do not hand-patch the generated WGSL.")
        return
    }
}

Export-ModuleMember -Function Test-WgslVaryingsAreLocated, Test-SlangcVersionAtLeast, Install-PinnedSlang, Resolve-Slangc, Add-SpirvInvariantPosition,
    Get-SlangIncludeArgument, Get-SlangShaderManifest, Copy-SlangPinnedWgslSnapshot, Assert-SlangWgslOutputsMatch, Resolve-SlangSourcePath, Invoke-SlangShaderCompile
