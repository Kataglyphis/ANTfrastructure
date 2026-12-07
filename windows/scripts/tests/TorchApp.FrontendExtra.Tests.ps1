#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the uv sync that installs the extra; only a torch stage run shows the printed versions.
. (Get-ScriptFunctionDefinition -ScriptPath (Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-TorchApp.ps1') -FunctionName 'Assert-TorchAppFrontendExtra')

# Asks a real python3 with the fixture on PYTHONPATH, as the venv's python asks its site-packages.
function script:Invoke-FrontendProbe {
    param([string[]]$Dist, [string[]]$Required)
    $site = New-TestDir -Prefix 'fe-site-'
    try {
        foreach ($d in $Dist) {
            $name, $version = $d -split ' '
            $info = New-Item -ItemType Directory -Path (Join-Path $site "$($name -replace '-', '_')-$version.dist-info")
            Set-Content -LiteralPath (Join-Path $info 'METADATA') -Value "Metadata-Version: 2.1", "Name: $name", "Version: $version"
        }
        $splat = @{ Python = 'python3' }
        if ($Required) { $splat.Required = $Required }
        $call = { Assert-TorchAppFrontendExtra @splat }.GetNewClosure()
        Invoke-WithEnv @{ PYTHONPATH = $site } $call
    } finally { Remove-TestDir -Path $site }
}

Describe 'Build-TorchApp.ps1: the app venv holds the frontend extra' {

    It 'prints each installed distribution with its version, by any spelling of its name' {
        $dist = 'flet 0.85.0', 'flet-desktop 0.85.0', 'Flet.Web 0.85.0'
        Assert-Equal 'flet 0.85.0|flet-desktop 0.85.0' ((Invoke-FrontendProbe -Dist $dist) -join '|') 'the extra Windows installs'
        Assert-Equal 'flet_web 0.85.0' ((Invoke-FrontendProbe -Dist $dist -Required 'flet_web') -join '|') 'any spelling of a name'
    }

    It 'throws naming every missing distribution' {
        Assert-Throws { Invoke-FrontendProbe -Dist 'flet 0.85.0' } -MessagePattern 'lacks the frontend extra''s flet-desktop$'
        Assert-Throws { Invoke-FrontendProbe -Dist 'flet 0.85.0' -Required 'flet-desktop', 'fastapi' } -MessagePattern 'flet-desktop, fastapi'
    }

    It 'runs in every verify, so the rocm stage and the smoke gate check it too' {
        $text = Get-Content -Raw (Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-TorchApp.ps1')
        $verify = $text.Substring($text.IndexOf('function Test-TorchAppEnvironment {'))
        Assert-Match 'Write-Host "frontend extra installed: \$\(\(Assert-TorchAppFrontendExtra -Python \$venvPython\) -join' $verify
    }
}
