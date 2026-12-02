#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# DNNL staging over a synthetic chain with portable paths, so the Linux mutation shards grade it; real DLLs are not loaded.

Import-Module (Join-Path (Get-RepoRoot) 'windows' 'scripts' 'modules' 'WindowsOrtPayload.Common.psm1') -Force -DisableNameChecking

# File names in ordinal order, joined by commas.
function Get-DnnlSortedLeaf {
    param([string[]]$Path)
    $leaves = [Collections.Generic.List[string]]::new()
    foreach ($item in $Path) { $leaves.Add([IO.Path]::GetFileName($item)) }
    $leaves.Sort([StringComparer]::Ordinal)
    return [string]::Join(',', $leaves)
}

Describe 'WindowsOrtPayload.Common: the DNNL EP' {
    It 'stages the DNNL provider with its dnnl.dll and oneDNN''s texts without -All, and refuses a partial DNNL EP first (mutation)' {
        Invoke-InTestDir { param($dir)
            $chain = Join-Path $dir 'onnx'
            $bin = Join-Path $chain 'bin'
            $release = Join-Path $dir 'release'
            New-OrtTestPe -Path (Join-Path $bin 'onnxruntime.dll') -Text @('C:\temp\onnx-src\onnxruntime\core\session\inference_session.cc', 'OrtGetApiBase')
            New-OrtTestPe -Path (Join-Path $bin 'onnxruntime_providers_shared.dll') -Text @('provider bridge')
            New-OrtTestPe -Path (Join-Path $bin 'DirectML.dll') -Text @('directml')
            New-OrtTestPe -Path (Join-Path $release 'app.exe') -Text @('OrtGetApiBase')
            $stage = { param([switch]$All) @(Copy-ChainOrtBeside -OnnxRoot $chain -Destination $release -All:$All) }
            Assert-Equal 'DirectML.dll,onnxruntime.dll,onnxruntime_providers_shared.dll' (Get-DnnlSortedLeaf (& $stage)) 'no DNNL EP, no DNNL files'
            Remove-Item -LiteralPath (Join-Path $release 'onnxruntime.dll')
            New-OrtTestPe -Path (Join-Path $bin 'onnxruntime_providers_dnnl.dll') -Text @('dnnl provider')
            Assert-Throws { & $stage } 'no dnnl.dll' -MessagePattern 'no dnnl\.dll'
            New-OrtTestPe -Path (Join-Path $bin 'dnnl.dll') -Text @('onednn')
            Write-TestFileTree -Root $chain -Files @{ 'licenses/onednn/LICENSE' = 'Apache License 2.0' }
            Assert-Throws { & $stage } 'one text' -MessagePattern 'THIRD-PARTY-PROGRAMS: oneDNN would ship without its licence'
            Assert-False (Test-Path -LiteralPath (Join-Path $release 'onnxruntime.dll')) 'a refusal changes no destination'
            Write-TestFileTree -Root $chain -Files @{ 'licenses/onednn/THIRD-PARTY-PROGRAMS' = 'Xbyak' }
            $want = 'DirectML.dll,LICENSE,THIRD-PARTY-PROGRAMS,dnnl.dll,onnxruntime.dll,onnxruntime_providers_dnnl.dll,onnxruntime_providers_shared.dll'
            Assert-Equal $want (Get-DnnlSortedLeaf (& $stage)) 'the default set plus the DNNL EP'
            Assert-Equal (Get-FileHash -LiteralPath (Join-Path $bin 'dnnl.dll')).Hash (Get-FileHash -LiteralPath (Join-Path $release 'dnnl.dll')).Hash 'the chain''s dnnl.dll'
            Assert-Equal 'Xbyak' ([IO.File]::ReadAllText((Join-Path $release 'licenses' 'onednn' 'THIRD-PARTY-PROGRAMS'))) 'the texts beside it'
            Assert-True ((& $stage -All) -contains (Join-Path $release 'licenses' 'onednn' 'LICENSE')) '-All ships the texts too'
        }
    }
}
