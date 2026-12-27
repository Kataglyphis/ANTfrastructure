#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# Chain ORT staging and shipped-tree proofs over synthetic PE trees; a real install and real loader order are not covered.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsOrtPayload.Common.psm1') -Force -DisableNameChecking

$script:ChainSrc = 'C:\temp\onnx-src\onnxruntime\core\session\inference_session.cc'
$script:ForeignSrc = 'C:\__w\1\s\onnxruntime\core\session\inference_session.cc'

# A chain install with an EP sidecar, and a release exe that loads ORT (names OrtGetApiBase) unless -PlainExe.
function New-PayloadCase {
    param([Parameter(Mandatory)][string]$Dir, [switch]$PlainExe)
    $chainFiles = [ordered]@{
        'onnxruntime.dll'                  = @($script:ChainSrc, 'OrtGetApiBase')
        'onnxruntime_providers_shared.dll' = @('provider bridge')
        'DirectML.dll'                     = @('directml')
        'QnnHtp.dll'                       = @('an EP sidecar')
    }
    foreach ($name in $chainFiles.Keys) { New-OrtTestPe -Path "$Dir\onnx\bin\$name" -Text $chainFiles[$name] }
    New-OrtTestPe -Path "$Dir\release\app.exe" -Text @($(if ($PlainExe) { 'main' } else { 'OrtGetApiBase' }))
    return [pscustomobject]@{ Chain = "$Dir\onnx"; Release = "$Dir\release"; Exe = "$Dir\release\app.exe"; Payload = "$Dir\payload" }
}

# The chain is G6's reference and, unless -Unstaged, its ORT is staged beside the exe.
function Invoke-PayloadCase {
    param([Parameter(Mandatory)][scriptblock]$Body, [switch]$PlainExe, [switch]$Unstaged)
    Invoke-InTestDir { param($dir)
        $case = New-PayloadCase -Dir $dir -PlainExe:$PlainExe
        Invoke-WithEnv @{ ONNX_ROOT = $case.Chain; ONNX_GENAI_ROOT = $null } {
            if (-not $Unstaged) { $null = Copy-ChainOrtBeside -OnnxRoot $case.Chain -Destination $case.Release }
            & $Body $case
        }
    }
}

# What New-OrtProvenPayload refuses the case's release dir with; empty when the payload ships.
function Get-PayloadRefusal {
    param([Parameter(Mandatory)][object]$Case, [string[]]$IncludeDirectory = @())
    try { $null = New-OrtProvenPayload -ExePath $Case.Exe -Destination $Case.Payload -IncludeDirectory $IncludeDirectory } catch { return "$($_.Exception.Message)" }
    return ''
}

# A chain GenAI install beside the case's chain ORT: its DLL imports onnxruntime.dll and carries no ORT of its own.
function New-GenAiInstall {
    param([Parameter(Mandatory)][object]$Case)
    $root = Join-Path (Split-Path $Case.Chain -Parent) 'genai'
    New-OrtTestPe -Path "$root\lib\onnxruntime-genai.dll" -Import @('onnxruntime.dll') -Text @('genai')
    return $root
}

function Get-SortedLeaf {
    param([string[]]$Path)
    $names = [string[]]@($Path | ForEach-Object { Split-Path $_ -Leaf })
    [Array]::Sort($names, [StringComparer]::Ordinal)
    return ($names -join ',')
}

Describe 'WindowsOrtPayload.Common: staging' {
    It 'ships the NPU files beside QnnHtp.dll, and no other file of the exe folder' {
        Invoke-PayloadCase { param($c)
            foreach ($name in 'libQnnHtpV73Skel.so', 'libqnnhtpv73.cat', 'notes.txt') { Set-Content -LiteralPath "$($c.Release)\$name" -Value $name }
            $null = New-OrtProvenPayload -ExePath $c.Exe -Destination $c.Payload
            foreach ($name in 'libQnnHtpV73Skel.so', 'libqnnhtpv73.cat') { Assert-True (Test-Path -LiteralPath "$($c.Payload)\$name") $name }
            Assert-False (Test-Path -LiteralPath "$($c.Payload)\notes.txt")
        }
    }

    It 'resolves a chain DLL from lib or bin with the same precedence as staging' {
        Invoke-PayloadCase -Unstaged { param($c)
            $name = 'onnxruntime_providers_cuda.dll'
            New-OrtTestPe -Path "$($c.Chain)\lib\$name" -Text @('lib provider')
            Assert-Equal "$($c.Chain)\lib\$name" (Get-ChainOrtRuntimeFile -OnnxRoot $c.Chain -Name $name)
            New-OrtTestPe -Path "$($c.Chain)\bin\$name" -Text @('bin provider')
            Assert-Equal "$($c.Chain)\bin\$name" (Get-ChainOrtRuntimeFile -OnnxRoot $c.Chain -Name $name)
            $null = Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release -RequiredProvider $name
            Assert-Equal (Get-FileHash -LiteralPath "$($c.Chain)\bin\$name").Hash (Get-FileHash -LiteralPath "$($c.Release)\$name").Hash
            Assert-Throws { Get-ChainOrtRuntimeFile -OnnxRoot $c.Chain -Name '..\other.dll' } -MessagePattern 'Invalid ONNX Runtime DLL name'
            Assert-Throws { Get-ChainOrtRuntimeFile -OnnxRoot $c.Chain -Name 'onnxruntime_providers_missing.dll' } -MessagePattern 'is missing'
            Assert-Null (Get-ChainOrtRuntimeFile -OnnxRoot $c.Chain -Name 'onnxruntime_providers_missing.dll' -AllowMissing)
        }
    }

    It 'tells an ORT consumer from a plain exe the way G6 does' {
        Invoke-InTestDir { param($dir)
            Assert-True (Test-ExeLoadsOrt -Path (New-PayloadCase -Dir "$dir\c").Exe) 'names OrtGetApiBase'
            Assert-False (Test-ExeLoadsOrt -Path (New-PayloadCase -Dir "$dir\p" -PlainExe).Exe) 'names nothing of ORT'
        }
    }

    It 'stages default, all, and explicitly required providers; rejects invalid selections' {
        Invoke-PayloadCase -Unstaged { param($c)
            New-OrtTestPe -Path "$($c.Release)\onnxruntime-genai.dll" -Text @('stale')
            $copied = @(Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release)
            Assert-Equal 'DirectML.dll,onnxruntime.dll,onnxruntime_providers_shared.dll' (Get-SortedLeaf $copied) 'the default set'
            Assert-False (Test-Path "$($c.Release)\onnxruntime-genai.dll") 'a stale family DLL is removed'
            Assert-False (Test-Path "$($c.Release)\QnnHtp.dll") 'no sidecar without -All'
            # A provider the chain ships is no STRAY: the proof reads the chain's names, not a fixed list.
            New-OrtTestPe -Path "$($c.Chain)\bin\onnxruntime_providers_qnn.dll" -Text @('qnn provider')
            $all = @(Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release -All)
            Assert-Equal 'DirectML.dll,QnnHtp.dll,onnxruntime.dll,onnxruntime_providers_qnn.dll,onnxruntime_providers_shared.dll' (Get-SortedLeaf $all) 'every DLL of the chain'
            Assert-Equal '' (Get-PayloadRefusal $c) 'and that payload proves'
            $name = 'onnxruntime_providers_cuda.dll'
            New-OrtTestPe -Path "$($c.Chain)\bin\$name" -Text @('cuda provider')
            $copied = @(Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release -RequiredProvider $name)
            Assert-Equal 'DirectML.dll,onnxruntime.dll,onnxruntime_providers_cuda.dll,onnxruntime_providers_shared.dll' (Get-SortedLeaf $copied) 'only the requested provider is added'
            Assert-Equal '' (Get-PayloadRefusal $c) 'the selected provider is proved against the chain'
            Remove-Item -LiteralPath "$($c.Chain)\bin\$name"
            Assert-Throws { Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release -RequiredProvider $name } -MessagePattern 'Required ONNX Runtime provider .* is missing'
            Assert-True (Test-Path -LiteralPath "$($c.Release)\$name") 'a failed selection leaves the existing destination intact'
            Assert-Throws { Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release -RequiredProvider '..\other.dll' } -MessagePattern 'Invalid ONNX Runtime provider DLL name'
        }
    }

    It 'stages the chain GenAI and each GPU provider''s sidecar beside a staged ORT, and the payload proves with them' {
        Invoke-PayloadCase -Unstaged { param($c)
            $genAi = New-GenAiInstall -Case $c
            Assert-Throws { Copy-ChainGenAiBeside -OnnxRoot $c.Chain -OnnxGenAiRoot $genAi -Destination $c.Release } -MessagePattern 'stage the chain ORT first'
            Assert-Throws { Copy-ChainGenAiBeside -OnnxRoot $c.Chain -OnnxGenAiRoot '' -Destination $c.Release } -MessagePattern 'names no chain GenAI install'
            $null = Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release
            $copied = Copy-ChainGenAiBeside -OnnxRoot $c.Chain -OnnxGenAiRoot $genAi -Destination $c.Release
            Assert-Equal "$($c.Release)\onnxruntime-genai.dll" $copied
            Assert-Equal (Get-FileHash -LiteralPath "$genAi\lib\onnxruntime-genai.dll").Hash (Get-FileHash -LiteralPath $copied).Hash
            Assert-False (Test-Path -LiteralPath "$($c.Release)\D3D12Core.dll") 'no sidecar without its provider'
            foreach ($side in ([ordered]@{ cuda = 'onnxruntime-genai-cuda.dll'; dml = 'D3D12Core.dll' }).GetEnumerator()) {
                Assert-Throws { Copy-ChainGenAiBeside -OnnxRoot $c.Chain -OnnxGenAiRoot $genAi -Destination $c.Release -Provider $side.Key } `
                    -MessagePattern "no $([regex]::Escape($side.Value)), which a $($side.Key) decode loads"
                New-OrtTestPe -Path (Join-Path "$genAi\lib" $side.Value) -Text @($side.Key)
            }
            $gpu = @(Copy-ChainGenAiBeside -OnnxRoot $c.Chain -OnnxGenAiRoot $genAi -Destination $c.Release -Provider cuda, dml)
            Assert-Equal 'D3D12Core.dll,onnxruntime-genai-cuda.dll,onnxruntime-genai.dll' (Get-SortedLeaf $gpu) 'GenAI and each provider''s sidecar'
            Invoke-WithEnv @{ ONNX_GENAI_ROOT = $genAi } { Assert-Equal '' (Get-PayloadRefusal $c) 'the staged GenAI and its CUDA flavour prove' }
            New-OrtTestPe -Path "$genAi\lib\onnxruntime.dll" -Text @($script:ChainSrc)
            Assert-Throws { Copy-ChainGenAiBeside -OnnxRoot $c.Chain -OnnxGenAiRoot $genAi -Destination $c.Release } -MessagePattern 'carries its own ONNX Runtime'
        }
    }

    It 'refuses to stage from no chain install' {
        Invoke-InTestDir { param($dir)
            Assert-Throws { Copy-ChainOrtBeside -OnnxRoot '' -Destination "$dir\out" } -MessagePattern 'ONNX_ROOT is not set'
            Assert-Throws { Copy-ChainOrtBeside -OnnxRoot "$dir\nowhere" -Destination "$dir\out" } -MessagePattern 'not the chain install'
        }
    }
}

Describe 'WindowsOrtPayload.Common: proof' {
    It 'ships a payload G6 passes, the chain runtime files and nothing else of ORT' {
        Invoke-PayloadCase { param($c)
            $payload = New-OrtProvenPayload -ExePath $c.Exe -Destination $c.Payload
            Assert-True $payload.LoadsOrt 'the exe loads ORT'
            Assert-Equal 'DirectML.dll,onnxruntime.dll,onnxruntime_providers_shared.dll' (Get-SortedLeaf $payload.OrtDlls) 'the shipped ORT'
        }
    }

    It 'refuses a foreign, a stale and a missing ORT (G6 verdicts)' {
        Invoke-PayloadCase { param($c)
            $ort = "$($c.Release)\onnxruntime.dll"
            New-OrtTestPe -Path $ort -Text @($script:ForeignSrc)
            Assert-Match 'FOREIGN' (Get-PayloadRefusal $c)
            New-OrtTestPe -Path $ort -Text @($script:ChainSrc, 'FileVersion 1.27.0')
            Assert-Match 'STALE' (Get-PayloadRefusal $c)
            Remove-Item -LiteralPath $ort
            Assert-Match '(?s)MISSING.*UNRESOLVED' (Get-PayloadRefusal $c)
        }
    }

    It 'refuses what G6 does not grade: a stray family name and another DirectML.dll' {
        Invoke-PayloadCase { param($c)
            New-OrtTestPe -Path "$($c.Release)\onnxruntime_extra.dll" -Text @('extra')
            Assert-Match 'STRAY .*onnxruntime_extra' (Get-PayloadRefusal $c)
            Remove-Item -LiteralPath "$($c.Release)\onnxruntime_extra.dll"
            New-OrtTestPe -Path "$($c.Release)\DirectML.dll" -Text @('other directml')
            Assert-Match 'CHANGED .*DirectML' (Get-PayloadRefusal $c)
        }
    }

    It 'counts the chain GenAI install as the chain: its DLL is STRAY only without ONNX_GENAI_ROOT' {
        Invoke-PayloadCase { param($c)
            $genAi = New-GenAiInstall -Case $c
            Copy-Item -LiteralPath "$genAi\lib\onnxruntime-genai.dll" -Destination $c.Release
            Assert-Match 'STRAY .*onnxruntime-genai' (Get-PayloadRefusal $c)
            Invoke-WithEnv @{ ONNX_GENAI_ROOT = $genAi } { Assert-Equal '' (Get-PayloadRefusal $c) 'the chain GenAI ships' }
        }
    }

    It 'ships a plain exe without ORT, and refuses a renamed ORT beside it' {
        Invoke-PayloadCase -PlainExe -Unstaged { param($c)
            New-OrtTestPe -Path "$($c.Release)\onnxruntime.dll" -Text @($script:ChainSrc)
            $payload = New-OrtProvenPayload -ExePath $c.Exe -Destination $c.Payload
            Assert-False $payload.LoadsOrt 'a plain exe'
            Assert-Equal 0 @($payload.OrtDlls).Count 'its payload carries no ORT'
            New-OrtTestPe -Path "$($c.Release)\helper.dll" -Text @($script:ChainSrc)
            Assert-Match 'UNEXPECTED .*helper\.dll' (Get-PayloadRefusal $c)
        }
    }

    It 'counts an ORT-consuming DLL beside a plain exe: refused without ORT, proved with the chain one (mutation)' {
        Invoke-PayloadCase -PlainExe -Unstaged { param($c)
            Assert-False (Test-PayloadLoadsOrt -ExePath $c.Exe) 'nothing loads ORT yet'
            New-OrtTestPe -Path "$($c.Release)\oxidant.dll" -Text @('OrtGetApiBase')
            Assert-True (Test-PayloadLoadsOrt -ExePath $c.Exe) 'the DLL beside it does'
            Assert-Match '(?s)MISSING.*UNRESOLVED .*oxidant\.dll' (Get-PayloadRefusal $c)
            $null = Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination $c.Release
            Assert-Equal '' (Get-PayloadRefusal $c) 'proved with the chain ORT'
        }
    }

    It 'ships an -IncludeDirectory tree whole, and G6 grades it with the rest (mutation)' {
        Invoke-PayloadCase { param($c)
            New-OrtTestPe -Path "$($c.Release)\lib\gstreamer-1.0\gstapp.dll" -Text @('plugin')
            $payload = New-OrtProvenPayload -ExePath $c.Exe -Destination $c.Payload -IncludeDirectory 'lib', 'absent'
            Assert-True (Test-Path "$($c.Payload)\lib\gstreamer-1.0\gstapp.dll") 'the plugin ships'
            Assert-Equal "$($c.Payload)\lib" ($payload.Included -join ',') 'only the tree that exists'
            New-OrtTestPe -Path "$($c.Release)\lib\gstreamer-1.0\onnxruntime.dll" -Text @($script:ForeignSrc)
            Assert-Match 'FOREIGN .*gstreamer-1\.0' (Get-PayloadRefusal $c -IncludeDirectory 'lib')
        }
    }

    It 'grades where the exe loads ORT from, and -WaiveUnresolved spares only UNRESOLVED' {
        Invoke-PayloadCase -Unstaged { param($c)
            # A Python package: a .pyd importing onnxruntime.dll, the chain ORT in a libs\ it registers.
            $pkg = Join-Path (Split-Path $c.Release -Parent) 'site\pkg'
            New-OrtTestPe -Path "$pkg\native.pyd" -Import @('onnxruntime.dll') -Text @('OrtGetApiBase')
            $null = Copy-ChainOrtBeside -OnnxRoot $c.Chain -Destination "$pkg\libs"
            Assert-Throws { Assert-ChainOrtTree -Root $pkg } -MessagePattern '(?s)MISSING .*pkg\\onnxruntime\.dll.*UNRESOLVED'
            Assert-Throws { Assert-ChainOrtTree -Root $pkg -OrtDirectory "$pkg\libs" } -MessagePattern 'UNRESOLVED'
            Assert-NotNull (Assert-ChainOrtTree -Root $pkg -OrtDirectory "$pkg\libs" -WaiveUnresolved) 'passes, and returns the census'
            New-OrtTestPe -Path "$pkg\libs\onnxruntime.dll" -Text @($script:ForeignSrc)
            Assert-Throws { Assert-ChainOrtTree -Root $pkg -OrtDirectory "$pkg\libs" -WaiveUnresolved } -MessagePattern 'FOREIGN'
        }
    }
}
