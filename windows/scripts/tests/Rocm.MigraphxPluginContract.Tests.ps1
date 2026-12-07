#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The :winamd64-rocm MIGraphX plugin EP's consumer contract: the build's notices and the smoke gate; no compile, load or GPU.

Import-TestRepoModule -Name 'WindowsMigraphx.Common', 'WindowsSmokeTest.Common'
$script:McEpScript = 'windows\scripts\build\Build-OrtAmdgpuEpFromSource.ps1'
$script:McCommit = 'a' * 40
$script:McSha = 'b' * 64

function New-McMigraphxTexts([string]$Root) {
    foreach ($rel in Get-MigraphxStagedLicensePath -Set MigraphxDeps) { Write-TestFileTree -Root $Root -Files @{ ($rel -replace '\\', '/') = "text of $rel" } }
}

function New-McPluginRoot([string]$Root) {
    Write-TestFileTree -Root $Root -Files @{ 'migraphx-ep.dll' = 'ep'; 'LICENSE' = 'ep licence'; 'licenses/AMDMIGraphX/LICENSE' = 'mgx' }
    [IO.File]::WriteAllText((Join-Path $Root 'provenance.txt'), "onnxruntime-ep-amdgpu $script:McCommit`nsource-sha256 $script:McSha`n")
}

function Get-McFinding {
    # The smoke's finding joined, with the PE export reader stubbed to -ExportGap.
    param([string]$EpRoot, [Parameter(Mandatory)][string]$OrtRoot, [bool]$Expected = $true, [string[]]$ExportGap = @())
    $global:McExportGap = $ExportGap
    function global:Get-OrtPluginEpExportGap { param($Path, [switch]$ForbidProviderBridge) $global:McExportGap }
    try { return (@(Get-OrtAmdgpuPluginFinding -EpRoot $EpRoot -OrtRoot $OrtRoot -Expected $Expected) -join ';') }
    finally { Remove-Item -LiteralPath 'Function:\Get-OrtPluginEpExportGap', 'Variable:\global:McExportGap' -ErrorAction SilentlyContinue }
}

Describe 'Build-OrtAmdgpuEpFromSource.ps1: the plugin root carries its notices' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:McEpScript -FunctionName 'Save-OrtAmdgpuEpNotice', 'Get-OrtAmdgpuEpNoticeGap')

    It 'copies MIGraphX''s texts under licenses\AMDMIGraphX and writes the two LF provenance lines (mutation)' {
        Invoke-InTestDir { param($dir)
            $mgx = Join-Path $dir 'mgx'; $ep = Join-Path $dir 'ep'
            New-McMigraphxTexts $mgx
            New-Item -ItemType Directory -Force -Path $ep | Out-Null
            $all = @(Get-MigraphxStagedLicensePath -Set MigraphxDeps).Count + 1
            Assert-Equal $all @(Get-OrtAmdgpuEpNoticeGap -InstallDir $ep).Count 'nothing staged yet'
            Save-OrtAmdgpuEpNotice -InstallDir $ep -MigraphxDir $mgx -Commit $script:McCommit -SourceSha256 $script:McSha
            Assert-Equal '' (@(Get-OrtAmdgpuEpNoticeGap -InstallDir $ep) -join ',') 'every notice staged'
            Assert-Equal "text of LICENSE" (Get-Content -LiteralPath (Join-Path $ep 'licenses\AMDMIGraphX\LICENSE') -Raw).Trim() 'MIGraphX''s own text'
            Assert-Equal "onnxruntime-ep-amdgpu $script:McCommit`nsource-sha256 $script:McSha`n" ([IO.File]::ReadAllText((Join-Path $ep 'provenance.txt'))) 'LF lines, as Linux writes them'
            Write-TestFileTree -Root $ep -Files @{ 'migraphx-ep.dll' = 'ep'; 'LICENSE' = 'ep licence'; 'ort/bin/onnxruntime.dll' = 'x' }
            Assert-Equal '' (Get-McFinding -EpRoot $ep -OrtRoot (Join-Path $ep 'ort')) 'the smoke accepts what the build writes'
        }
    }

    It 'refuses a malformed commit or SHA256 and a MIGraphX prefix without its texts (mutation)' {
        Invoke-InTestDir { param($dir)
            $mgx = Join-Path $dir 'mgx'; $ep = Join-Path $dir 'ep'
            New-McMigraphxTexts $mgx
            Assert-Throws { Save-OrtAmdgpuEpNotice -InstallDir $ep -MigraphxDir $mgx -Commit 'main' -SourceSha256 $script:McSha } 'branch name' -MessagePattern 'not a 40-hex commit'
            Assert-Throws { Save-OrtAmdgpuEpNotice -InstallDir $ep -MigraphxDir $mgx -Commit $script:McCommit -SourceSha256 '' } 'no SHA256' -MessagePattern 'not a 64-hex SHA256'
            Remove-Item -LiteralPath (Join-Path $mgx 'LICENSE')
            Assert-Throws { Save-OrtAmdgpuEpNotice -InstallDir $ep -MigraphxDir $mgx -Commit $script:McCommit -SourceSha256 $script:McSha } 'text gone' -MessagePattern 'AMDMIGraphX: licence file\(s\) LICENSE not found'
        }
    }

    It 'stages the notices in phase 4 and its verify phase fails without them (mutation)' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) $script:McEpScript))
        Assert-Match '(?m)^    Save-OrtAmdgpuEpNotice -InstallDir \$InstallDir -MigraphxDir \$MigraphxDir -Commit "\$env:ORT_AMDGPU_EP_COMMIT"' $text 'staged from the pins'
        Assert-Match '\+ @\(Get-OrtAmdgpuEpNoticeGap -InstallDir \$InstallDir\)' $text 'verified'
    }
}

Describe 'the smoke gate holds the Windows plugin contract' {
    It 'takes the gate''s lane args first, else MIGRAPHX_ROOT (mutation)' {
        Assert-True (Test-OrtAmdgpuPluginExpected -ExpectRocm '1' -ExpectSpikes '1' -MigraphxRoot '') 'rocm gate with spikes'
        Assert-False (Test-OrtAmdgpuPluginExpected -ExpectRocm '1' -ExpectSpikes '0' -MigraphxRoot 'C:\m') '-NoRocmSpikes'
        Assert-False (Test-OrtAmdgpuPluginExpected -ExpectRocm '1' -ExpectSpikes '' -MigraphxRoot 'C:\m') 'an unset spike mode never expects it'
        Assert-False (Test-OrtAmdgpuPluginExpected -ExpectRocm '0' -ExpectSpikes '' -MigraphxRoot 'C:\m') 'cpu and nvidia gates'
        Assert-True (Test-OrtAmdgpuPluginExpected -ExpectRocm '' -ExpectSpikes '' -MigraphxRoot 'C:\m') 'outside the gate'
        Assert-False (Test-OrtAmdgpuPluginExpected -ExpectRocm '' -ExpectSpikes '' -MigraphxRoot '') 'outside the gate, no MIGraphX'
    }

    It 'passes a staged root and names each gap of it (mutation)' {
        Invoke-InTestDir { param($dir)
            $ep = Join-Path $dir 'ep'; $ort = Join-Path $dir 'ort'
            Write-TestFileTree -Root $ort -Files @{ 'bin/onnxruntime.dll' = 'x' }
            New-McPluginRoot $ep
            Assert-Equal '' (Get-McFinding -EpRoot $ep -OrtRoot $ort) 'healthy'
            Assert-Match 'is not an absolute directory' (Get-McFinding -EpRoot '' -OrtRoot $ort) 'unset root'
            Assert-Match 'is not an absolute directory' (Get-McFinding -EpRoot 'ep' -OrtRoot $ort) 'relative root'
            Assert-Match "is set, but this image carries no MIGraphX plugin EP" (Get-McFinding -EpRoot $ep -OrtRoot $ort -Expected $false) 'a root nothing expects'
            Assert-Equal '' (Get-McFinding -EpRoot '' -OrtRoot $ort -Expected $false) 'cpu lane'
            [IO.File]::WriteAllText((Join-Path $ep 'provenance.txt'), "onnxruntime-ep-amdgpu main`nsource-sha256 $script:McSha`n")
            Assert-Match "not 'onnxruntime-ep-amdgpu <commit>'" (Get-McFinding -EpRoot $ep -OrtRoot $ort) 'a branch, not a commit'
            Remove-Item -LiteralPath (Join-Path $ep 'provenance.txt'), (Join-Path $ep 'licenses\AMDMIGraphX\LICENSE')
            $f = Get-McFinding -EpRoot $ep -OrtRoot $ort
            Assert-Match 'provenance\.txt is missing' $f 'no provenance'
            Assert-Match 'licenses\\AMDMIGraphX\\LICENSE is missing' $f 'no MIGraphX text'
            Move-Item -LiteralPath (Join-Path $ep 'migraphx-ep.dll') -Destination (Join-Path $ep 'lib.dll')
            Assert-Match 'no migraphx-ep\.dll under' (Get-McFinding -EpRoot $ep -OrtRoot $ort) 'no module at the root'
            New-McPluginRoot $ep
            Assert-Match 'does not export CreateEpFactories' (Get-McFinding -EpRoot $ep -OrtRoot $ort -ExportGap 'migraphx-ep.dll does not export CreateEpFactories') 'exports read'
        }
    }

    It 'refuses an in-tree MIGraphX EP in the chain ORT on every lane (mutation)' {
        Invoke-InTestDir { param($dir)
            $ort = Join-Path $dir 'ort'
            Write-TestFileTree -Root $ort -Files @{ 'bin/onnxruntime_providers_migraphx.dll' = 'x' }
            Assert-Match 'in-tree MIGraphX EP' (Get-McFinding -EpRoot '' -OrtRoot $ort -Expected $false) 'cpu lane'
            Assert-Match 'in-tree MIGraphX EP' (Get-McFinding -EpRoot '' -OrtRoot $ort) 'rocm lane'
        }
    }

    It 'Test-Container asserts it beside the QNN plugin, from the lane args and the image''s root (mutation)' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\scripts\build\Test-Container.ps1'))
        Assert-Match 'Test-OrtAmdgpuPluginExpected -ExpectRocm "\$env:EXPECT_ROCM" -ExpectSpikes "\$env:EXPECT_ROCM_SPIKES" -MigraphxRoot "\$env:MIGRAPHX_ROOT"' $text 'expectation'
        Assert-Match 'Get-OrtAmdgpuPluginFinding -EpRoot "\$env:ORT_AMDGPU_EP_ROOT" -OrtRoot \$OnnxRoot -Expected \$amdExpected' $text 'finding'
        Assert-Match '-Finding \$amdFinding' $text 'asserted'
    }
}
