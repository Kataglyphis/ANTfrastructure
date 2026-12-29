#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# The QNN plugin's staging over a synthetic plugin root; that an NPU loads these files is measured on a Snapdragon X.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsOrtPayload.Common.psm1') -Force -DisableNameChecking

$script:QnnFiles = @('onnxruntime_providers_qnn.dll', 'QnnHtp.dll', 'QnnHtpPrepare.dll', 'QnnSystem.dll', 'QnnHtpV73Stub.dll', 'QnnHtpV81Stub.dll',
    'hexagon-v73\unsigned\libQnnHtpV73Skel.so', 'hexagon-v73\unsigned\libqnnhtpv73.cat', 'hexagon-v81\unsigned\libQnnHtpV81Skel.so', 'hexagon-v81\unsigned\libqnnhtpv81.cat')
$script:QnnTexts = @('licenses\onnxruntime-qnn\LICENSE', 'licenses\onnxruntime-qnn\ThirdPartyNotices.txt', 'licenses\qairt\LICENSE.pdf')

# A plugin root with one file too many, and a destination with the chain ORT in it.
function Invoke-QnnCase {
    param([Parameter(Mandatory)][scriptblock]$Body)
    Invoke-InTestDir { param($dir)
        $case = [pscustomobject]@{ Root = "$dir\qnn"; Out = "$dir\out"; Chain = "$dir\onnx" }
        foreach ($name in $script:QnnFiles + $script:QnnTexts + 'SNPE.dll') {
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent "$($case.Root)\$name")
            Set-Content -LiteralPath "$($case.Root)\$name" -Value $name
        }
        $null = New-Item -ItemType Directory -Force -Path "$($case.Chain)\bin", $case.Out
        Set-Content -LiteralPath "$($case.Chain)\bin\onnxruntime.dll" -Value 'core'
        Copy-Item -LiteralPath "$($case.Chain)\bin\onnxruntime.dll" -Destination $case.Out
        & $Body $case
    }
}

Describe 'WindowsOrtPayload.Common: the QNN plugin' {
    It 'stages the plugin, the NPU files flat beside it, their texts, and nothing else' {
        Invoke-QnnCase { param($c)
            $copied = @(Copy-ChainQnnBeside -Destination $c.Out -PluginRoot $c.Root)
            $expected = @(@($script:QnnFiles | ForEach-Object { Split-Path -Leaf $_ }) + $script:QnnTexts | ForEach-Object { "$($c.Out)\$_" })
            $slashed = { param($paths) (@($paths | ForEach-Object { $_.Replace('\', '/') }) | Sort-Object) -join ',' }
            Assert-Equal (& $slashed $expected) (& $slashed $copied)
            foreach ($file in $copied) { Assert-True (Test-Path -LiteralPath $file -PathType Leaf) $file }
            Assert-False (Test-Path -LiteralPath "$($c.Out)\SNPE.dll")
        }
    }

    It 'names the NPU code of a program folder, which is no DLL' {
        Invoke-QnnCase { param($c)
            $null = Copy-ChainQnnBeside -Destination $c.Out -PluginRoot $c.Root
            Assert-Equal 'libqnnhtpv73.cat,libQnnHtpV73Skel.so,libqnnhtpv81.cat,libQnnHtpV81Skel.so' ((Get-QnnHexagonFile -Directory $c.Out | Sort-Object Name | ForEach-Object Name) -join ',')
        }
    }

    It 'is a chain reference for G6 by default, so a program may ship it' {
        Import-Module (Join-Path $PSScriptRoot '../modules/WindowsOrtProvenance.Common.psm1') -DisableNameChecking
        Assert-Match '\$ReferenceDir = @\([^\r\n]+\) \+ @\(Get-OrtPluginEpDir\)' (Get-Command Test-OrtProvenanceTree).Definition
    }

    It 'refuses a missing root, a destination without ONNX Runtime, and an incomplete root before it copies' {
        Invoke-QnnCase { param($c)
            Assert-Throws { Copy-ChainQnnBeside -Destination $c.Out -PluginRoot '' } -MessagePattern 'names no chain QNN plugin'
            Assert-Throws { Copy-ChainQnnBeside -Destination $c.Root -PluginRoot $c.Root } -MessagePattern 'stage the chain ORT first'
            foreach ($name in 'QnnHtpPrepare.dll', 'licenses\qairt\LICENSE.pdf') {
                Move-Item -LiteralPath "$($c.Root)\$name" -Destination "$($c.Root)\kept"
                Assert-Throws { Copy-ChainQnnBeside -Destination $c.Out -PluginRoot $c.Root } -MessagePattern ([regex]::Escape("has no $name"))
                Move-Item -LiteralPath "$($c.Root)\kept" -Destination "$($c.Root)\$name"
            }
            Assert-Equal 1 @(Get-ChildItem -LiteralPath $c.Out -Recurse -File).Count
        }
    }

    It 'counts the plugin as a chain file only where ORT_QNN_EP_ROOT names it' {
        Invoke-QnnCase { param($c)
            $null = Copy-ChainQnnBeside -Destination $c.Out -PluginRoot $c.Root
            Invoke-WithEnv @{ ONNX_ROOT = $c.Chain; ONNX_GENAI_ROOT = $null; ORT_QNN_EP_ROOT = $c.Root } {
                Assert-Equal 0 @(Get-OrtPayloadFinding -OrtDirectory $c.Out).Count
            }
            Invoke-WithEnv @{ ONNX_ROOT = $c.Chain; ONNX_GENAI_ROOT = $null; ORT_QNN_EP_ROOT = $null } {
                Assert-Match 'STRAY .*onnxruntime_providers_qnn' (@(Get-OrtPayloadFinding -OrtDirectory $c.Out) -join ' ')
            }
        }
    }
}
