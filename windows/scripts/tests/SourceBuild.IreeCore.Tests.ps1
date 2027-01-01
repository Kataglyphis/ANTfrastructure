#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the real wheels; the media-tvm stage's Python gate and the torch stage's import check load them.
$script:TorchAppScript = Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-TorchApp.ps1'
$script:IreeScript = Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-IreeFromSource.ps1'
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.OrderFixture.psm1') -ErrorAction Stop
. (Get-ScriptFunctionDefinition -ScriptPath $script:TorchAppScript -FunctionName 'Copy-TorchAppIreeRequirement')
. (Get-ScriptFunctionDefinition -ScriptPath $script:IreeScript -FunctionName 'Get-IreeWheelPackage')

# base, venv and store folders; -Base and -Venv name the packages each site holds, -Wheel the store's files.
function script:Invoke-WithIreeSite {
    param([string[]]$Base, [string[]]$Venv = @(), [string[]]$Wheel, [Parameter(Mandatory)][scriptblock]$Body)
    $root = New-TestDir -Prefix 'iree-req-'
    try {
        $splat = @{ BaseSite = Join-Path $root 'base'; VenvSite = Join-Path $root 'venv'; Store = Join-Path $root 'store' }
        foreach ($dir in $splat.Values) { $null = New-Item -ItemType Directory -Path $dir }
        foreach ($name in $Base) { Set-Content -LiteralPath (Join-Path (New-Item -ItemType Directory -Path (Join-Path $splat.BaseSite $name)) 'f') -Value 'base' }
        foreach ($name in $Venv) { Set-Content -LiteralPath (Join-Path (New-Item -ItemType Directory -Path (Join-Path $splat.VenvSite $name)) 'f') -Value 'app' }
        foreach ($name in $Wheel) { Set-Content -LiteralPath (Join-Path $splat.Store $name) -Value '' }
        & $Body $splat
    } finally { Remove-TestDir -Path $root }
}

Describe 'IREE''s core package on Windows' {
    $script:CoreWheel = 'iree_base_core-3.15.0.dev0+0-py3-none-any.whl'
    $script:FullBase = 'dacite', 'dacite-1.9.3.dist-info', 'pluggy', 'pluggy-1.7.0.dist-info', 'pluggy_extra'

    It 'builds the core package before the compiler that requires it' {
        $packages = @(Get-IreeWheelPackage -SourceDir 'S' -BuildDir 'B')
        Assert-Equal 'core,compiler,runtime' ($packages.Name -join ',') 'install order'
        Assert-Equal (Join-Path 'S' 'core\python') $packages[0].Dir 'the core package comes from the source tree'
    }

    It 'installs the pinned requirements before the first wheel' {
        $chain = 'Install-CpythonPipPin', 'Get-IreeWheelPackage'
        Assert-TestScriptCallChain -Ast (Get-TestScriptAst -ScriptPath $script:IreeScript) -Chain $chain -Once $chain -Filter @{ 'Install-CpythonPipPin' = '-Name dacite, pluggy ' }
    }

    It 'copies both requirements with their metadata, and nothing else' {
        Invoke-WithIreeSite -Base $script:FullBase -Wheel $script:CoreWheel -Body { param($splat)
            Copy-TorchAppIreeRequirement @splat
            Assert-Equal 'dacite,dacite-1.9.3.dist-info,pluggy,pluggy-1.7.0.dist-info' (@(Get-ChildItem $splat.VenvSite | Sort-Object Name).Name -join ',') 'venv'
        }
    }

    It 'keeps the version the app locked' {
        Invoke-WithIreeSite -Base $script:FullBase -Venv 'pluggy', 'pluggy-1.6.0.dist-info' -Wheel $script:CoreWheel -Body { param($splat)
            Copy-TorchAppIreeRequirement @splat
            Assert-Equal 'app' (Get-Content (Join-Path $splat.VenvSite 'pluggy\f')) 'the app''s own pluggy'
            Assert-False (Test-Path (Join-Path $splat.VenvSite 'pluggy-1.7.0.dist-info')) 'no second version beside it'
        }
    }

    It 'stops when the base Python lacks one (mutation)' {
        Invoke-WithIreeSite -Base 'dacite', 'pluggy', 'pluggy-1.7.0.dist-info' -Wheel $script:CoreWheel -Body { param($splat)
            Assert-Throws { Copy-TorchAppIreeRequirement @splat } 'no complete dacite'
            Invoke-TestFunctionMutations -ScriptPath $script:TorchAppScript -FunctionName 'Copy-TorchAppIreeRequirement' `
                -Find 'if ($found.Count -ne 2)' -Replace 'if ($false)' -Expected 'expected' -Body {
                    Assert-Throws { Copy-MutTorchAppIreeRequirement @splat } 'no complete dacite'
                }
        }
    }

    It 'does nothing where no compiler ships, as on arm64' {
        Invoke-WithIreeSite -Base @() -Wheel 'iree_base_runtime-3.15.0-cp315-cp315-win_arm64.whl' -Body { param($splat)
            Copy-TorchAppIreeRequirement @splat
            Assert-Equal 0 @(Get-ChildItem $splat.VenvSite).Count 'an untouched venv'
        }
    }
}
