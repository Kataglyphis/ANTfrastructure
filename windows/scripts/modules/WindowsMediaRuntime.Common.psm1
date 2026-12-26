# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

# Copied by directory, not name list, which would go stale one silent DLL-load failure at a time; ORT must be the chain's.

Set-StrictMode -Version Latest

# Unforced: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level
Import-Module (Join-Path $PSScriptRoot 'WindowsBuild.Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'WindowsOnnx.Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'WindowsTargetArch.Common.psm1')

# Resolved first, so two spellings of one directory cannot both be walked.
function Add-MediaRuntimeDirectory {
    [CmdletBinding()]
    param(
        # A Mandatory collection refuses an empty list, which the first call always passes.
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$Directories,
        [string]$Candidate
    )

    if ([string]::IsNullOrWhiteSpace($Candidate)) { return }
    if (-not (Test-Path -LiteralPath $Candidate)) { return }
    $resolved = (Resolve-Path -LiteralPath $Candidate).Path
    if (-not $Directories.Contains($resolved)) { $Directories.Add($resolved) }
}

function Get-MediaRuntimeOnnxDll {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return }
    Get-OnnxRuntimeFile -Path $Path | Where-Object { $_.Extension -eq '.dll' }
    # DirectML is chain-owned although the general ONNX file enumerator leaves it out.
    Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction Stop |
        Where-Object { $_.Name -eq 'DirectML.dll' }
}

# The chain directories are resolved FIRST (a bad root throws before anything is listed) and staged LAST.
function Resolve-MediaRuntimeClosure {
    param(
        [string[]]$GStreamerRoot = @(),
        [string]$OnnxRoot = '',
        [string]$OnnxGenAiRoot = ''
    )

    $chain = [System.Collections.Generic.List[string]]::new()
    if ("$OnnxRoot$OnnxGenAiRoot".Trim()) {
        foreach ($candidate in @((Get-OnnxChainLayout -OnnxRoot $OnnxRoot -OnnxGenAiRoot $OnnxGenAiRoot).RuntimeDirectories)) {
            Add-MediaRuntimeDirectory -Directories $chain -Candidate $candidate
        }
    }

    # GSTREAMER_BIN is the image's C:\runtime\bin, without which an image build stages no GStreamer; the rest are the SDK's.
    $directories = [System.Collections.Generic.List[string]]::new()
    foreach ($candidate in (@($GStreamerRoot) + @(
                $env:GSTREAMER_BIN,
                'C:\gstreamer\bin',
                'C:\gstreamer\1.0\msvc_x86_64\bin',
                'C:\Program Files\gstreamer\1.0\msvc_x86_64\bin'))) {
        Add-MediaRuntimeDirectory -Directories $directories -Candidate $candidate
    }
    foreach ($dir in @($directories)) {
        if ($chain -contains $dir) { [void]$directories.Remove($dir); continue }
        $foreign = @(Get-MediaRuntimeOnnxDll -Path $dir)
        if ($foreign.Count -gt 0) {
            throw ("ONNX Runtime DLLs outside the chain install would be staged from {0}: {1}. Only ONNX_ROOT and " +
                "ONNX_GENAI_ROOT may supply them (owner rule 2026-09-23).") -f $dir, (($foreign | ForEach-Object { $_.Name }) -join ', ')
        }
    }
    foreach ($dir in $chain) { $directories.Add($dir) }

    return [pscustomobject]@{ Directories = [string[]]@($directories); Chain = [string[]]@($chain) }
}

# Every ORT-family DLL left in TargetDir (top level only) must match the chain file's bytes.
function Assert-MediaRuntimeOnnxFromChain {
    param(
        [Parameter(Mandatory)][string]$TargetDir,
        [string[]]$ChainDirectory = @()
    )

    $chainHash = @{}
    foreach ($dir in $ChainDirectory) {
        foreach ($file in @(Get-MediaRuntimeOnnxDll -Path $dir)) {
            $chainHash[$file.Name] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        }
    }
    $offenders = @(foreach ($file in @(Get-MediaRuntimeOnnxDll -Path $TargetDir)) {
            $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
            if (-not $chainHash.ContainsKey($file.Name) -or $chainHash[$file.Name] -ne $hash) { $file.Name }
        })
    if ($offenders.Count -gt 0) {
        throw ("{0} holds ONNX Runtime DLLs that are not the chain's bytes: {1}. Remove them, or point ONNX_ROOT " +
            "(and ONNX_GENAI_ROOT) at the chain install (owner rule 2026-09-23).") -f $TargetDir, ($offenders -join ', ')
    }
}

<#
.SYNOPSIS
    The directories whose DLLs make up the media runtime closure, in load order.
.DESCRIPTION
    GStreamer, then GenAI, then ORT last so it wins a collision; absent sources are skipped, non-chain ORT or DirectML throws.
.PARAMETER GStreamerRoot
    Extra GStreamer bin directories probed before $env:GSTREAMER_BIN and the SDK installer's locations.
.PARAMETER OnnxRoot
    The chain ONNX Runtime install. Defaults to $env:ONNX_ROOT.
.PARAMETER OnnxVersion
.PARAMETER OnnxGenAiVersion
.PARAMETER OnnxDirectMlVersion
    Accepted and ignored: the NuGet layout they built paths for is gone.
.PARAMETER Context
    Build context for logging. Optional: the resolver is usable from a probe.
.PARAMETER OnnxGenAiRoot
    The chain GenAI install. Defaults to $env:ONNX_GENAI_ROOT.
#>
function Get-MediaRuntimeDirectory {
    [OutputType([string[]])]
    [CmdletBinding()]
    param(
        [string[]]$GStreamerRoot = @(),
        [string]$OnnxRoot = $env:ONNX_ROOT,
        [string]$OnnxVersion = $env:ONNX_VERSION,
        [string]$OnnxGenAiVersion = $env:ONNX_GENAI_VERSION,
        [string]$OnnxDirectMlVersion = $env:ONNX_DIRECTML_VERSION,
        [object]$Context = $null,
        [string]$OnnxGenAiRoot = $env:ONNX_GENAI_ROOT
    )

    $closure = Resolve-MediaRuntimeClosure -GStreamerRoot $GStreamerRoot -OnnxRoot $OnnxRoot -OnnxGenAiRoot $OnnxGenAiRoot
    if ($null -ne $Context -and $closure.Chain.Count -gt 0) {
        Write-BuildLog -Context $Context -Message "ONNX Runtime from the chain install: $($closure.Chain -join ', ')"
    }
    return @($closure.Directories)
}

<#
.SYNOPSIS
    Stages the media runtime DLL closure into a directory beside a built exe.
.DESCRIPTION
    Returns the distinct DLL count, 0 for a legitimate no-media build; later dirs win; non-chain ORT or DirectML throws.
.PARAMETER Context
    Build context for logging.
.PARAMETER TargetDir
    Where the DLLs go. Created when missing.
#>
function Copy-MediaRuntimeBundle {
    [OutputType([int])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Context,
        [Parameter(Mandatory)][string]$TargetDir,
        [string[]]$GStreamerRoot = @(),
        [string]$OnnxRoot = $env:ONNX_ROOT,
        [string]$OnnxVersion = $env:ONNX_VERSION,
        [string]$OnnxGenAiVersion = $env:ONNX_GENAI_VERSION,
        [string]$OnnxDirectMlVersion = $env:ONNX_DIRECTML_VERSION,
        [string]$OnnxGenAiRoot = $env:ONNX_GENAI_ROOT
    )

    if (-not (Test-Path -LiteralPath $TargetDir)) {
        New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
    }

    # @() at the call site: an empty returned array unrolls to $null, whose .Count throws under StrictMode.
    $closure = Resolve-MediaRuntimeClosure -GStreamerRoot $GStreamerRoot -OnnxRoot $OnnxRoot -OnnxGenAiRoot $OnnxGenAiRoot
    $runtimeDirs = @($closure.Directories)

    $staged = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($runtimeDir in $runtimeDirs) {
        Write-BuildLog -Context $Context -Message "Staging runtime DLLs from: $runtimeDir"
        Get-ChildItem -LiteralPath $runtimeDir -Filter '*.dll' -File -ErrorAction SilentlyContinue | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $TargetDir $_.Name) -Force
            $null = $staged.Add($_.Name)
        }
    }
    Assert-MediaRuntimeOnnxFromChain -TargetDir $TargetDir -ChainDirectory @($closure.Chain)

    if ($runtimeDirs.Count -eq 0) {
        Write-BuildLogWarning -Context $Context -Message "No external runtime dependency directories found to stage into $TargetDir"
        return 0
    }

    Write-BuildLog -Context $Context -Message "Staged $($staged.Count) runtime DLLs into $TargetDir"
    return $staged.Count
}

<#
.SYNOPSIS
    The folder with the image's GStreamer plugins: lib\gstreamer-1.0 beside $env:GSTREAMER_BIN, by default beside C:\runtime\bin.
.DESCRIPTION
    $env:GSTREAMER_PLUGIN_DIR is the older variable. It names the folder itself, and wins as long as a lane sets it.
#>
function Get-GStreamerPluginDirectory {
    [OutputType([string])]
    [CmdletBinding()]
    param()
    if ($env:GSTREAMER_PLUGIN_DIR) { return $env:GSTREAMER_PLUGIN_DIR }
    $runtime = if ($env:GSTREAMER_BIN) { Split-Path $env:GSTREAMER_BIN -Parent } else { 'C:\runtime' }
    # Join-Path would ask for the drive, which the Linux shards of the mutation gate do not have.
    return [IO.Path]::Combine($runtime, 'lib', 'gstreamer-1.0')
}

# Returns -Path; with -Arch it first refuses a file that was built for another machine.
function Confirm-GStreamerFileMachine {
    param([string[]]$Path, [string]$Arch)
    if ($Arch) { $null = Assert-PeTargetMachine -Path $Path -Arch $Arch -Context 'GStreamer' }
    return $Path
}

<#
.SYNOPSIS
    The paths of the image's GStreamer plugins by name, for a DLL closure or a copy; throws with the names of all missing ones.
.DESCRIPTION
    A program loads its plugins by name, so neither an import table nor a closure shows a missing one: it starts and finds no element.
.PARAMETER Name
    The plugins, with or without the gst prefix. The list stays beside the program's pipelines.
.PARAMETER OptionalName
    Plugins the program runs without: a missing one only warns.
.PARAMETER Arch
    amd64 or arm64: also refuses a plugin built for another machine.
#>
function Get-GStreamerPluginFile {
    [OutputType([string[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Name,
        [string[]]$OptionalName = @(),
        [string]$Arch = ''
    )

    $source = Get-GStreamerPluginDirectory
    $missing = [System.Collections.Generic.List[string]]::new()
    $files = @(foreach ($plugin in $Name + $OptionalName) {
            $dll = 'gst' + ($plugin -replace '^gst')
            $file = Join-Path $source "$dll.dll"
            if (Test-Path -LiteralPath $file -PathType Leaf) { $file }
            elseif ($plugin -in $Name) { $missing.Add($dll) }
            else { Write-Warning "Optional GStreamer plugin $dll is not in $source" }
        })
    if ($missing.Count -gt 0) { throw "GStreamer plugins missing from $source`: $($missing -join ', ')." }
    return Confirm-GStreamerFileMachine -Path $files -Arch $Arch
}

<#
.SYNOPSIS
    Copies GStreamer plugins by name into a package and returns the copies; a missing one throws before the first copy.
.DESCRIPTION
    The names and the machine check are Get-GStreamerPluginFile's.
#>
function Copy-GStreamerPlugin {
    [OutputType([string[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Name,
        [Parameter(Mandatory)][string]$Destination,
        [string[]]$OptionalName = @(),
        [string]$Arch = ''
    )

    $files = @(Get-GStreamerPluginFile -Name $Name -OptionalName $OptionalName -Arch $Arch)
    # Stop by name: a module does not see its caller's preference, and a failed copy must stop the build too.
    $null = New-Item -ItemType Directory -Force -Path $Destination -ErrorAction Stop
    foreach ($file in $files) {
        Copy-Item -LiteralPath $file -Destination $Destination -Force -ErrorAction Stop
        Join-Path $Destination (Split-Path $file -Leaf)
    }
}

<#
.SYNOPSIS
    The path of the image's gst-plugin-scanner.exe; throws when it is missing.
.DESCRIPTION
    webrtcsink finds its codecs only in a registry that the scanner wrote, so a package that streams carries it.
#>
function Get-GStreamerPluginScanner {
    [OutputType([string])]
    [CmdletBinding()]
    param([string]$Arch = '')

    $file = [IO.Path]::GetFullPath((Join-Path (Get-GStreamerPluginDirectory) '..\..\libexec\gstreamer-1.0\gst-plugin-scanner.exe'))
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "gst-plugin-scanner.exe is missing from the image: $file" }
    return Confirm-GStreamerFileMachine -Path $file -Arch $Arch
}

Export-ModuleMember -Function Get-MediaRuntimeDirectory, Copy-MediaRuntimeBundle, Get-GStreamerPluginDirectory, Get-GStreamerPluginFile,
    Copy-GStreamerPlugin, Get-GStreamerPluginScanner
