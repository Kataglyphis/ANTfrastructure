#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# Consumer-side proof a shipped tree carries only the chain ORT, no image stage loads it; see docs/onnxruntime-single-source.md

Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') -ErrorAction Stop -DisableNameChecking

# Guarded, never -Force: a forced nested import unloads the caller's top-level copy.
foreach ($sibling in 'WindowsOrtProvenance.Common', 'WindowsOnnx.Common') {
    if (-not (Get-Module -Name $sibling)) { Import-Module (Join-Path $PSScriptRoot "$sibling.psm1") -DisableNameChecking }
}

# What Copy-ChainOrtBeside stages without -All: the core, its provider bridge, DirectML's redist.
$script:OrtRuntimeFiles = @('onnxruntime.dll', 'onnxruntime_providers_shared.dll', 'DirectML.dll')
$script:OrtFamily = @('onnxruntime*.dll', 'DirectML.dll')
$script:DnnlProvider = 'onnxruntime_providers_dnnl.dll'
$script:QnnProvider = 'onnxruntime_providers_qnn.dll'
# The Hexagon generations of Windows PCs whose NPU computes float models: V73 in Snapdragon X, V81 in X2.
$script:QnnHexagon = @('73', '81')

function Test-OrtFamilyName {
    <#
    .SYNOPSIS
        True for a DLL name of the ONNX Runtime family: onnxruntime*.dll, providers and GenAI included, and DirectML.dll.
    #>
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    return @($script:OrtFamily | Where-Object { $Name -like $_ }).Count -gt 0
}

function Get-OrtFamilyFile {
    <#
    .SYNOPSIS
        The ORT-family files in -Directory, below it too with -Recurse; none for a directory that does not exist.
    #>
    [OutputType([System.IO.FileInfo[]])]
    param([Parameter(Mandatory)][string]$Directory, [switch]$Recurse)
    return @(Get-ChildItem -LiteralPath $Directory -File -Recurse:$Recurse -ErrorAction SilentlyContinue | Where-Object { Test-OrtFamilyName -Name $_.Name })
}

function Get-ChainOrtRuntimeFile {
    <#
    .SYNOPSIS
        Resolves a named chain runtime DLL in lib or bin, matching the staging precedence.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$OnnxRoot,
        [Parameter(Mandatory)][string]$Name,
        [switch]$AllowMissing
    )

    if ($Name -notmatch '^(onnxruntime(?:_providers_[a-z0-9_]+)?|DirectML)\.dll$') {
        throw "Invalid ONNX Runtime DLL name: $Name"
    }
    $layout = Get-OnnxChainLayout -OnnxRoot $OnnxRoot -OnnxGenAiRoot ''
    $selected = $null
    foreach ($dir in @($layout.LibDir, $layout.BinDir)) {
        $candidate = Join-Path $dir $Name
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $selected = (Get-Item -LiteralPath $candidate).FullName }
    }
    if (-not $selected -and -not $AllowMissing) { throw "Required ONNX Runtime DLL $Name is missing from $OnnxRoot" }
    return $selected
}

function Get-ChainDnnlSource {
    <#
    .SYNOPSIS
        The chain's DNNL provider, the dnnl.dll it imports and oneDNN's texts; $null without the provider, a refusal when one is missing.
    #>
    param([Parameter(Mandatory)]$Layout)
    $pick = { param($name) @($Layout.LibDir, $Layout.BinDir | ForEach-Object { Join-Path $_ $name } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }) | Select-Object -Last 1 }
    $provider = & $pick $script:DnnlProvider
    if (-not $provider) { return $null }
    $dll = & $pick 'dnnl.dll'
    if (-not $dll) { throw "$($Layout.Root) has $script:DnnlProvider but no dnnl.dll, which the DNNL EP cannot load without" }
    $notice = @('LICENSE', 'THIRD-PARTY-PROGRAMS' | ForEach-Object { Join-Path $Layout.Root licenses onednn $_ })
    $absent = $notice.Where({ -not [IO.File]::Exists($_) })
    if ($absent) { throw "$($Layout.Root) has dnnl.dll but not $($absent -join ', '): oneDNN would ship without its licence" }
    return [pscustomobject]@{ Provider = $provider; Dll = $dll; Notice = $notice }
}

function Copy-ChainOrtBeside {
    <#
    .SYNOPSIS
        Replaces every ORT-family DLL at the top of -Destination with the chain install's; returns the copies.
    .DESCRIPTION
        Core, provider bridge and DirectML.dll when the chain has them; -All adds every runtime DLL, EP sidecars included.
        A chain with the DNNL provider always adds it, dnnl.dll and oneDNN's texts under licenses\onednn.
        -RequiredProvider adds named ORT provider DLLs and refuses a missing provider before changing the destination.
        Get-OnnxChainLayout validates the source; Assert-ChainOrtTree (G6) judges provenance afterwards.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$OnnxRoot,
        [Parameter(Mandatory)][string]$Destination,
        [string[]]$RequiredProvider = @(),
        [switch]$All
    )

    foreach ($name in $RequiredProvider) {
        if ($name -notmatch '^onnxruntime_providers_[a-z0-9_]+\.dll$') {
            throw "Invalid ONNX Runtime provider DLL name: $name"
        }
    }
    $layout = Get-OnnxChainLayout -OnnxRoot $OnnxRoot -OnnxGenAiRoot ''
    $source = [ordered]@{}
    foreach ($dir in @($layout.LibDir, $layout.BinDir)) {
        foreach ($dll in @(Get-ChildItem -LiteralPath $dir -Filter '*.dll' -File -ErrorAction SilentlyContinue)) {
            if ($All -or $script:OrtRuntimeFiles -contains $dll.Name -or $RequiredProvider -contains $dll.Name) { $source[$dll.Name] = $dll.FullName }
        }
    }
    foreach ($name in $RequiredProvider) {
        if (-not $source.Contains($name)) { throw "Required ONNX Runtime provider $name is missing from $OnnxRoot" }
    }
    $dnnl = Get-ChainDnnlSource -Layout $layout
    if ($dnnl) { $source[$script:DnnlProvider] = $dnnl.Provider; $source['dnnl.dll'] = $dnnl.Dll }
    if (-not $PSCmdlet.ShouldProcess($Destination, 'stage the chain ONNX Runtime')) { return }
    $null = New-Item -ItemType Directory -Force -Path $Destination
    Get-OrtFamilyFile -Directory $Destination | Remove-Item -Force
    $copies = @(foreach ($name in $source.Keys) {
            Copy-Item -LiteralPath $source[$name] -Destination $Destination -Force
            Join-Path $Destination $name
        })
    if ($dnnl) {
        $licenses = Join-Path $Destination licenses onednn
        $null = New-Item -ItemType Directory -Force -Path $licenses
        $copies += @(foreach ($text in $dnnl.Notice) { Copy-Item -LiteralPath $text -Destination $licenses -Force; Join-Path $licenses (Split-Path -Leaf $text) })
    }
    return [string[]]$copies
}

function Copy-ChainGenAiBeside {
    <#
    .SYNOPSIS
        Copies the chain GenAI DLL, and the sidecars each -Provider loads, beside an already staged chain ORT; returns the copies.
    .DESCRIPTION
        Call it after Copy-ChainOrtBeside, which clears every ORT-family DLL, GenAI's included.
        llguidance is linked into the DLL. Get-OnnxChainLayout refuses a GenAI root with its own ORT or a NuGet one.
    .PARAMETER Provider
        cuda adds onnxruntime-genai-cuda.dll, dml adds the D3D12Core.dll GenAI loads from its own directory; a missing one throws.
    #>
    param([Parameter(Mandatory)][string]$Destination, [string]$OnnxRoot = $env:ONNX_ROOT, [string]$OnnxGenAiRoot = $env:ONNX_GENAI_ROOT,
        [ValidateSet('cpu', 'cuda', 'dml')][string[]]$Provider = @('cpu'))

    if ([string]::IsNullOrWhiteSpace($OnnxGenAiRoot)) { throw 'Copy-ChainGenAiBeside: ONNX_GENAI_ROOT names no chain GenAI install' }
    $layout = Get-OnnxChainLayout -OnnxRoot $OnnxRoot -OnnxGenAiRoot $OnnxGenAiRoot
    if (-not (Test-Path -LiteralPath (Join-Path $Destination 'onnxruntime.dll') -PathType Leaf)) {
        throw "Copy-ChainGenAiBeside: $Destination has no onnxruntime.dll; stage the chain ORT first"
    }
    $genAiDir = Split-Path -Parent $layout.GenAiDllPath
    $sidecar = @{ cuda = 'onnxruntime-genai-cuda.dll'; dml = 'D3D12Core.dll' }
    $files = @($layout.GenAiDllPath) + @(foreach ($name in @($Provider | Where-Object { $sidecar.ContainsKey($_) })) {
            $path = Join-Path $genAiDir $sidecar[$name]
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Copy-ChainGenAiBeside: the chain GenAI at $genAiDir has no $($sidecar[$name]), which a $name decode loads" }
            $path
        })
    return [string[]]@(foreach ($file in $files) {
            Copy-Item -LiteralPath $file -Destination $Destination -Force
            Join-Path $Destination (Split-Path -Leaf $file)
        })
}

function Copy-ChainQnnBeside {
    <#
    .SYNOPSIS
        Copies the chain's QNN plugin, what a Snapdragon's NPU needs of QAIRT, and their texts beside a staged chain ORT; returns the copies.
    .DESCRIPTION
        Call it after Copy-ChainOrtBeside, which clears every ORT-family DLL. A missing file throws before anything is copied.
        QnnHtpPrepare.dll compiles a model for the NPU on the device. QNN looks for the Hexagon files beside QnnHtp.dll.
    #>
    param([Parameter(Mandatory)][string]$Destination, [string]$PluginRoot = $env:ORT_QNN_EP_ROOT)

    if ([string]::IsNullOrWhiteSpace($PluginRoot)) { throw 'Copy-ChainQnnBeside: ORT_QNN_EP_ROOT names no chain QNN plugin' }
    if (-not (Test-Path -LiteralPath (Join-Path $Destination 'onnxruntime.dll') -PathType Leaf)) {
        throw "Copy-ChainQnnBeside: $Destination has no onnxruntime.dll; stage the chain ORT first"
    }
    $files = @($script:QnnProvider, 'QnnHtp.dll', 'QnnHtpPrepare.dll', 'QnnSystem.dll') + @(foreach ($v in $script:QnnHexagon) {
            "QnnHtpV${v}Stub.dll"; "hexagon-v$v\unsigned\libQnnHtpV${v}Skel.so"; "hexagon-v$v\unsigned\libqnnhtpv$v.cat"
        })
    $texts = @('licenses\onnxruntime-qnn\LICENSE', 'licenses\onnxruntime-qnn\ThirdPartyNotices.txt', 'licenses\qairt\LICENSE.pdf')
    $absent = @(@($files) + @($texts) | Where-Object { -not (Test-Path -LiteralPath (Join-Path $PluginRoot $_) -PathType Leaf) })
    if ($absent) { throw "Copy-ChainQnnBeside: $PluginRoot has no $($absent -join ', ')" }
    $copies = [ordered]@{}
    foreach ($name in $files) { $copies[$name] = Join-Path $Destination (Split-Path -Leaf $name) }
    foreach ($name in $texts) { $copies[$name] = Join-Path $Destination $name; $null = New-Item -ItemType Directory -Force (Split-Path $copies[$name]) }
    foreach ($copy in $copies.GetEnumerator()) { Copy-Item -LiteralPath (Join-Path $PluginRoot $copy.Key) -Destination $copy.Value -Force }
    return [string[]]@($copies.Values)
}

function Get-QnnHexagonFile {
    <#
    .SYNOPSIS
        The NPU's own code in -Directory, which is no DLL: without it QnnHtp.dll finds no device.
    #>
    param([Parameter(Mandatory)][string]$Directory)
    return @(Get-ChildItem -LiteralPath $Directory -File | Where-Object Name -Match '^libqnnhtpv\d+(skel\.so|\.cat)$')
}

function Get-OrtPayloadFinding {
    <#
    .SYNOPSIS
        What G6 does not grade, one finding per line: MISSING onnxruntime.dll, STRAY ORT-family DLLs, CHANGED non-ORT bytes.
    .DESCRIPTION
        The chain installs are ORT's prefix plus the GenAI install and the QNN plugin that ONNX_GENAI_ROOT and ORT_QNN_EP_ROOT name.
    #>
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$OrtDirectory)

    $prefix = Get-OrtChainPrefix
    $genAi = @(if ($env:ONNX_GENAI_ROOT) { "$env:ONNX_GENAI_ROOT\lib", "$env:ONNX_GENAI_ROOT\bin" })
    $chain = @{}
    $qnn = @(if ($env:ORT_QNN_EP_ROOT) { "$env:ORT_QNN_EP_ROOT" })
    foreach ($dir in @($genAi) + $qnn + @("$prefix\lib", "$prefix\bin")) {
        foreach ($f in (Get-OrtFamilyFile -Directory $dir)) { $chain[$f.Name] = $f.FullName }
    }
    $lines = [System.Collections.Generic.List[string]]::new()
    if (-not (Test-Path -LiteralPath (Join-Path $OrtDirectory 'onnxruntime.dll') -PathType Leaf)) {
        $lines.Add("MISSING $OrtDirectory\onnxruntime.dll: without it a client host loads System32's Windows ML build")
    }
    foreach ($file in (Get-OrtFamilyFile -Directory $OrtDirectory)) {
        if (-not $chain.ContainsKey($file.Name)) { $lines.Add("STRAY $($file.FullName) is not a file of the chain ORT ($prefix), GenAI install or QNN plugin"); continue }
        # An ORT instance G6 grades byte for byte; DirectML.dll and GenAI's DLL it does not.
        if (Test-OrtInstanceName -Name $file.Name) { continue }
        $same = (Get-FileHash -LiteralPath $chain[$file.Name] -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        if (-not $same) { $lines.Add("CHANGED $($file.FullName) is not the chain's $($chain[$file.Name])") }
    }
    return $lines.ToArray()
}

function Stop-OrtPayloadProof {
    # The one refusal every proof here ends in, a finding per line; nothing to refuse, it returns.
    param([Parameter(Mandatory)][string]$Root, [AllowEmptyCollection()][string[]]$Finding = @())
    if (@($Finding).Count -eq 0) { return }
    $lines = @("ONNX Runtime in $Root is not exactly the image's chain build (G6):") + @($Finding | ForEach-Object { "  $_" })
    throw ($lines -join [Environment]::NewLine)
}

function Assert-ChainOrtTree {
    <#
    .SYNOPSIS
        Proves -Root carries exactly the chain ONNX Runtime: throws with every fatal finding, else returns G6's census.
    .DESCRIPTION
        G6 over all of -Root plus Get-OrtPayloadFinding for -OrtDirectory, where the exe loads ORT from (default -Root).
    .PARAMETER WaiveUnresolved
        For a Python package using os.add_dll_directory, which G6 does not model: UNRESOLVED only reports, byte verdicts stay fatal.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [string]$OrtDirectory = '',
        [switch]$WaiveUnresolved
    )

    if (-not $OrtDirectory) { $OrtDirectory = $Root }
    $census = Test-OrtProvenanceTree -Root $Root -PassThru
    $waived = @($census.Findings | Where-Object { $WaiveUnresolved -and $_.Fatal -and $_.Verdict -eq 'UNRESOLVED' })
    $findings = @(Get-OrtPayloadFinding -OrtDirectory $OrtDirectory) +
        @($census.Findings | Where-Object { $_.Fatal -and $waived -notcontains $_ } | ForEach-Object { "$($_.Verdict) $($_.Path) -- $($_.Detail)" })
    Stop-OrtPayloadProof -Root $Root -Finding $findings
    if ($waived.Count -gt 0) {
        Write-Host "  UNRESOLVED above ($($waived.Count)) is not fatal: the package registers $OrtDirectory with os.add_dll_directory, searched before System32, and it holds the chain onnxruntime.dll."
    }
    return $census
}

function Test-ExeLoadsOrt {
    <#
    .SYNOPSIS
        True when G6 counts the binary as an ORT consumer: it names OrtGetApiBase or imports an ORT DLL.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)

    $fact = Get-OrtBinaryFact -Path $Path
    if ($fact.Error) { throw "Cannot read $Path to decide whether it loads ONNX Runtime: $($fact.Error)" }
    return (@($fact.Abi).Count -gt 0) -or (@($fact.Imports | Where-Object { Test-OrtInstanceName -Name $_ }).Count -gt 0)
}

function Test-PayloadLoadsOrt {
    <#
    .SYNOPSIS
        True when the exe or any shipped non-ORT DLL is an ORT consumer, which loads System32's ORT if none ships.
    #>
    param([Parameter(Mandatory)][string]$ExePath, [string[]]$IncludeDirectory = @())

    if (Test-ExeLoadsOrt -Path $ExePath) { return $true }
    $exeDir = Split-Path $ExePath -Parent
    $dlls = @(Get-ChildItem -LiteralPath $exeDir -Filter '*.dll' -File) +
        @($IncludeDirectory | ForEach-Object { Get-ChildItem -LiteralPath (Join-Path $exeDir $_) -Filter '*.dll' -File -Recurse -ErrorAction SilentlyContinue })
    return @($dlls | Where-Object { -not (Test-OrtFamilyName -Name $_.Name) -and (Test-ExeLoadsOrt -Path $_.FullName) }).Count -gt 0
}

function New-OrtProvenPayload {
    <#
    .SYNOPSIS
        Copies the exe and its DLLs into a fresh -Destination and proves that copy, so the bytes proved are the bytes shipped.
    .PARAMETER IncludeDirectory
        Subdirectories that ship whole with the exe (lib, for GStreamer plugins), copied before the proof; missing ones skipped.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$ExePath,
        [Parameter(Mandatory)][string]$Destination,
        [string[]]$IncludeDirectory = @()
    )

    if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { throw "Expected executable not found: $ExePath" }
    if (-not $PSCmdlet.ShouldProcess($Destination, 'build and prove the release payload')) { return }
    $loadsOrt = Test-PayloadLoadsOrt -ExePath $ExePath -IncludeDirectory $IncludeDirectory
    Initialize-BuildDirectory -Path $Destination -Empty
    Copy-Item -LiteralPath $ExePath -Destination $Destination
    $exeDir = Split-Path $ExePath -Parent
    Get-ChildItem -LiteralPath $exeDir -Filter '*.dll' -File |
        Where-Object { $loadsOrt -or -not (Test-OrtFamilyName -Name $_.Name) } |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $Destination }
    Get-QnnHexagonFile -Directory $exeDir | Copy-Item -Destination $Destination
    $included = [string[]]@(foreach ($name in @($IncludeDirectory | Select-Object -Unique)) {
            $source = Join-Path $exeDir $name
            if (-not (Test-Path -LiteralPath $source -PathType Container)) { continue }
            $target = Join-Path $Destination $name
            $null = New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent)
            Copy-Item -LiteralPath $source -Destination $target -Recurse
            $target
        })

    if ($loadsOrt) {
        $null = Assert-ChainOrtTree -Root $Destination
    } else {
        Stop-OrtPayloadProof -Root $Destination -Finding @(Get-OrtTreeFact -ContentRoot @($Destination) | Where-Object IsInstance |
                ForEach-Object { "UNEXPECTED $($_.Path) is an ONNX Runtime binary beside an exe that does not load one" })
    }
    return [pscustomobject]@{
        Directory = $Destination
        Exe       = Join-Path $Destination (Split-Path $ExePath -Leaf)
        Dlls      = [string[]]@(Get-ChildItem -LiteralPath $Destination -Filter '*.dll' -File | ForEach-Object FullName)
        Included  = $included
        OrtDlls   = [string[]]@(Get-OrtFamilyFile -Directory $Destination | ForEach-Object FullName)
        LoadsOrt  = $loadsOrt
    }
}

Export-ModuleMember -Function Test-OrtFamilyName, Get-OrtFamilyFile, Get-ChainOrtRuntimeFile, Copy-ChainOrtBeside, Copy-ChainGenAiBeside, Copy-ChainQnnBeside, Get-QnnHexagonFile, Get-OrtPayloadFinding,
    Assert-ChainOrtTree, Test-ExeLoadsOrt, Test-PayloadLoadsOrt, New-OrtProvenPayload
