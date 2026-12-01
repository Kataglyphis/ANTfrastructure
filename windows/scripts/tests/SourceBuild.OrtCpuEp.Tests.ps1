#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Fixture trees cover the XNNPACK/DNNL args, the configure, staging and wheel gates and the smoke probe text; ORT's oneDNN build and a real session are proven only by a chain run.

Import-TestRepoModule -Name 'WindowsSourceBuild.Common', 'WindowsNativeProvenance.Common'
Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsOrtDmlCheck.Common.psm1') -Force -DisableNameChecking
$script:OrtScript = 'windows\scripts\build\Build-OnnxFromSource.ps1'
$script:CpuEpFunction = @('Get-OrtCacheValueFinding', 'Get-OrtCpuEpArgs', 'Get-OrtCpuEpConfigureFinding', 'Get-OrtDnnlNoticeTitle', 'Get-OrtDnnlSource',
    'Add-OrtWheelNotice', 'Install-OrtDnnlRuntime', 'Get-OrtDnnlWheelFinding')

# A oneDNN checkout as ORT's ExternalProject leaves it: a git clone with an https origin under build\dnnl, and dnnl.dll in its install.
function New-OrtDnnlTestBuild {
    param([Parameter(Mandatory)][string]$Dir)
    $build = Join-Path $Dir 'build'
    $src = Join-Path $build 'dnnl\src\dnnl\src'
    Write-TestFileTree -Root $Dir -Files @{
        'build/dnnl/src/dnnl/src/LICENSE' = 'Apache License 2.0'; 'build/dnnl/src/dnnl/src/THIRD-PARTY-PROGRAMS' = 'Xbyak BSD-3-Clause'
        'build/dnnl/install/bin/dnnl.dll' = 'dnnl bytes'; 'build/dnnl/install/share/doc/dnnl/THIRD-PARTY-PROGRAMS' = 'install copy'
        'build/onnxruntime/ThirdPartyNotices.txt' = "_____`n`nORT's own`n"; 'ort/bin/onnxruntime.dll' = 'core'; 'ort/bin/onnxruntime_providers_dnnl.dll' = 'provider'
    }
    $null = & git init -q $src 2>&1
    $null = & git -C $src add LICENSE THIRD-PARTY-PROGRAMS 2>&1
    $null = & git -C $src -c user.email=t@example.invalid -c user.name=t commit -q -m init 2>&1
    $null = & git -C $src tag v3.0.1 2>&1
    $null = & git -C $src remote add origin https://github.com/uxlfoundation/oneDNN.git 2>&1
    return [pscustomobject]@{ Build = $build; Src = $src; Ort = (Join-Path $Dir 'ort') }
}

Describe 'Build-OnnxFromSource.ps1 CPU EPs (XNNPACK, DNNL)' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:OrtScript -FunctionName $script:CpuEpFunction)

    It 'turns both EPs on for amd64 only (mutation)' {
        Assert-Equal '-Donnxruntime_USE_XNNPACK=ON|-Donnxruntime_USE_DNNL=ON' ((Get-OrtCpuEpArgs -Arch 'amd64') -join '|') 'amd64'
        Assert-Equal 0 @(Get-OrtCpuEpArgs -Arch 'arm64').Count 'arm64 keeps its configure line'
    }

    It 'the configure gate names each switch CMakeCache dropped or never saw (mutation)' {
        $want = Get-OrtCpuEpArgs -Arch 'amd64'
        Assert-Equal 0 @(Get-OrtCpuEpConfigureFinding -CacheText "onnxruntime_USE_XNNPACK:BOOL=ON`r`nonnxruntime_USE_DNNL:BOOL=ON`r`n" -CpuEpArgs $want).Count 'healthy'
        $f = @(Get-OrtCpuEpConfigureFinding -CacheText "onnxruntime_USE_XNNPACK:BOOL=OFF`n" -CpuEpArgs $want)
        Assert-Equal 'CPU EP: CMakeCache has onnxruntime_USE_XNNPACK=OFF, want ON|CPU EP: CMakeCache has onnxruntime_USE_DNNL=<unset>, want ON' ($f -join '|') 'both named'
        Assert-Equal 0 @(Get-OrtCpuEpConfigureFinding -CacheText '' -CpuEpArgs @()).Count 'arm64 asks nothing'
    }

    It 'stages dnnl.dll beside onnxruntime.dll with oneDNN''s texts, a provenance manifest and the wheel notice, once' {
        Invoke-InTestDir { param($dir)
            $t = New-OrtDnnlTestBuild -Dir $dir
            Install-OrtDnnlRuntime -BuildDir $t.Build -OrtInstallDir $t.Ort | Out-Null
            Assert-Equal 'dnnl bytes' ([IO.File]::ReadAllText((Join-Path $t.Ort 'bin\dnnl.dll'))) 'the install''s dnnl.dll'
            Assert-Equal 'Xbyak BSD-3-Clause' ([IO.File]::ReadAllText((Join-Path $t.Ort 'licenses\onednn\THIRD-PARTY-PROGRAMS'))) 'the checkout''s texts, not the install copy'
            Assert-NativeProvenanceManifest -Path (Join-Path $t.Ort 'provenance\onednn.json') -Root $t.Ort -RequiredFile 'bin\dnnl.dll'
            $manifest = Get-Content -Raw -LiteralPath (Join-Path $t.Ort 'provenance\onednn.json') | ConvertFrom-Json
            Assert-Equal 'v3.0.1' $manifest.entries[0].source.version 'the tag'
            Assert-Match '^[0-9a-f]{40}$' $manifest.entries[0].source.revision 'the commit'
            Assert-Equal 'https://github.com/uxlfoundation/oneDNN.git' $manifest.entries[0].source.url 'the origin'
            $notices = Join-Path $t.Build 'onnxruntime\ThirdPartyNotices.txt'
            $once = [IO.File]::ReadAllText($notices)
            Assert-Match ([regex]::Escape("$(Get-OrtDnnlNoticeTitle) v3.0.1")) $once 'the title and version'
            Assert-Match '(?s)--- LICENSE ---.*Apache License 2\.0.*--- THIRD-PARTY-PROGRAMS ---.*Xbyak' $once 'both texts'
            Install-OrtDnnlRuntime -BuildDir $t.Build -OrtInstallDir $t.Ort | Out-Null
            Assert-Equal $once ([IO.File]::ReadAllText($notices)) 'a second run appends nothing'
        }
    }

    It 'refuses a missing provider, a missing or doubled dnnl.dll and an unreadable checkout (mutation)' {
        Invoke-InTestDir { param($dir)
            $t = New-OrtDnnlTestBuild -Dir $dir
            Remove-Item -LiteralPath (Join-Path $t.Ort 'bin\onnxruntime_providers_dnnl.dll')
            Assert-Throws { Install-OrtDnnlRuntime -BuildDir $t.Build -OrtInstallDir $t.Ort } 'no provider' -MessagePattern 'onnxruntime_providers_dnnl\.dll was not installed'
            [IO.File]::WriteAllText((Join-Path $t.Ort 'bin\onnxruntime_providers_dnnl.dll'), 'provider')
            Write-TestFileTree -Root $t.Build -Files @{ 'dnnl/install/lib/dnnl.dll' = 'second' }
            Assert-Throws { Install-OrtDnnlRuntime -BuildDir $t.Build -OrtInstallDir $t.Ort } 'two dnnl.dll' -MessagePattern 'expected one dnnl\.dll .* found 2'
            Remove-Item -LiteralPath (Join-Path $t.Build 'dnnl\install') -Recurse
            Assert-Throws { Install-OrtDnnlRuntime -BuildDir $t.Build -OrtInstallDir $t.Ort } 'no dnnl.dll' -MessagePattern 'found 0'
            Remove-Item -LiteralPath (Join-Path $t.Src '.git') -Recurse -Force
            Assert-Throws { Get-OrtDnnlSource -DnnlRoot (Join-Path $t.Build 'dnnl') } 'no clone' -MessagePattern 'expected one oneDNN checkout .* found 0'
        }
    }

    It 'refuses a oneDNN origin that is not https' {
        Invoke-InTestDir { param($dir)
            $t = New-OrtDnnlTestBuild -Dir $dir
            $null = & git -C $t.Src remote set-url origin 'git@github.com:uxlfoundation/oneDNN.git' 2>&1
            Assert-Throws { Get-OrtDnnlSource -DnnlRoot (Join-Path $t.Build 'dnnl') } 'ssh origin' -MessagePattern 'not an https URL'
        }
    }

    It 'the wheel gate wants the provider, the staged dnnl.dll byte for byte and oneDNN''s notice (mutation)' {
        Invoke-InTestDir { param($dir)
            $staged = Join-Path $dir 'dnnl.dll'
            [IO.File]::WriteAllText($staged, 'dnnl bytes')
            $ok = @{ 'onnxruntime/capi/onnxruntime_providers_dnnl.dll' = 'p'; 'onnxruntime/capi/dnnl.dll' = 'dnnl bytes'
                'onnxruntime/ThirdPartyNotices.txt' = "ORT`n$(Get-OrtDnnlNoticeTitle) v3.0.1`n" }
            $wheel = { param($name, $member) New-TestWheel -Path (Join-Path $dir "$name.whl") -Member $member }
            Assert-Equal 0 @(Get-OrtDnnlWheelFinding -Wheel (& $wheel 'ok' $ok) -DnnlDll $staged).Count 'healthy'
            $cases = @(
                @{ N = 'noprovider'; Drop = 'onnxruntime/capi/onnxruntime_providers_dnnl.dll'; P = 'packs no onnxruntime/capi/onnxruntime_providers_dnnl\.dll' }
                @{ N = 'nodll'; Drop = 'onnxruntime/capi/dnnl.dll'; P = 'packs no onnxruntime/capi/dnnl\.dll' }
                @{ N = 'nonotice'; Drop = 'onnxruntime/ThirdPartyNotices.txt'; P = 'ThirdPartyNotices\.txt lacks' }
            )
            foreach ($c in $cases) {
                $m = $ok.Clone(); $m.Remove($c.Drop)
                Assert-Match $c.P (@(Get-OrtDnnlWheelFinding -Wheel (& $wheel $c.N $m) -DnnlDll $staged) -join '|') $c.N
            }
            $m = $ok.Clone(); $m['onnxruntime/capi/dnnl.dll'] = 'other build'
            Assert-Match 'is not the staged' (@(Get-OrtDnnlWheelFinding -Wheel (& $wheel 'other' $m) -DnnlDll $staged) -join '|') 'foreign bytes'
        }
    }

    It 'wiring: the args join the configure line, gated after configure, staged after the providers move, checked on the wheel' {
        Assert-TestScriptContains -ScriptPath $script:OrtScript -Literal @(
            ') + $gpuArgs + $kleidiArgs + $ltoArgs + $cpuEpArgs',
            '$cpuEpArgs = @(Get-OrtCpuEpArgs -Arch $onnxTargetArch)',
            '-kleidiSrc $kleidiSrc -webgpuPlan $webgpuPlan -cpuEpArgs $cpuEpArgs',
            'if ($cpuEpCfg.Count -gt 0) { throw',
            "    Move-OrtProviderBesideCore -OrtInstallDir `$ortInstallDir`n    if (`$cpuEpArgs -contains '-Donnxruntime_USE_DNNL=ON') { Install-OrtDnnlRuntime",
            '-webgpuPlan $webgpuPlan -webgpu $webgpu -buildDir $buildDir -cpuEpArgs $cpuEpArgs',
            '-ortInstallDir $ortInstallDir -WebGpuWorkDir $WebGpuWorkDir -cpuEpArgs $cpuEpArgs',
            'if ($dnnlFindings.Count -gt 0) { throw')
    }
}

Describe 'Test-Container.ps1 CPU EP session smoke' {
    It 'the probe asks a session for the named EP and its MatMul against the CPU, swallowing no error' {
        $src = Get-OrtEpSessionProbeSource -Provider 'DnnlExecutionProvider'
        Assert-Match "providers=\['DnnlExecutionProvider', 'CPUExecutionProvider'\]" $src 'the EP first'
        Assert-Match "'DnnlExecutionProvider' in session\.get_providers\(\)" $src 'registered on the session, not just listed'
        Assert-Match 'ep-session DnnlExecutionProvider registered=%d matches=%d' $src 'the line the smoke matches'
        Assert-False ($src -match '\bexcept\b') 'an unexpected Python error must exit non-zero'
        Assert-Throws { Get-OrtEpSessionProbeSource -Provider "x'); import os; ('" } 'no code through the name'
    }

    It 'the smoke runs both EPs on amd64 only, in the DML group' {
        Assert-TestScriptContains -ScriptPath 'windows\scripts\build\Test-Container.ps1' -Literal @(
            "    if ((Get-WindowsTargetArch) -ne 'amd64') { return }",
            "foreach (`$provider in 'XnnpackExecutionProvider', 'DnnlExecutionProvider')",
            '-ExpectMatch @("ep-session $provider registered=1 matches=1")',
            "    Assert-OrtCpuEpSession")
    }
}
