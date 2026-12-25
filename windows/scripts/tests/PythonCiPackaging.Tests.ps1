#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: what a real uv puts into the wheel (python-ci-windows.yml's build job does that).

Import-Module (Join-Path $PSScriptRoot 'WindowsPythonCi.DriverFixture.psm1') -Force -DisableNameChecking

$script:CiPackaging = Join-Path (Get-RepoRoot) 'windows\scripts\python\Invoke-CiPackaging.ps1'

# Runs the driver on a demo project that declares free-threading; returns its exit code, text and `uv build` calls (<out> is --out-dir).
function script:Get-CiPackagingBuild([string]$Dir, [string]$Source = '') {
    $fake = New-PythonCiFixtureTools -Dir $Dir -UvBody @(
        'if ("$args" -like "python find *") { Write-Output $FakePython }'
        'if ($args[0] -eq "venv") { $null = New-Item -ItemType Directory -Force -Path $args[-1]; Set-Content -LiteralPath (Join-Path $args[-1] "pyvenv.cfg") -Value "home = $PSScriptRoot" }'
        '$at = [array]::IndexOf($args, "--out-dir")'
        'if ($at -ge 0) { $null = New-Item -ItemType Directory -Force -Path $args[$at + 1]; Set-Content -LiteralPath (Join-Path $args[$at + 1] "demo-1-py3-none-any.whl") -Value "w" }'
    )
    Write-TestFileTree -Root $Dir -Files @{ 'repo/pyproject.toml' = "[project]`r`nname = `"demo-dist`"`r`n" }
    $repo = Join-Path $Dir 'repo'
    $run = @{
        Dir              = $Dir
        Script           = $script:CiPackaging
        WorkingDirectory = $repo
        Arguments        = @('-RepoRoot', $repo, '-TargetArch', 'amd64', '-FreeThreadedWheel', 'auto') + @(if ($Source) { '-BinaryWheelSource', $Source })
        Environment      = @{ PATH = "$fake$([IO.Path]::PathSeparator)$env:PATH"; FAKE_DECLARES = '1'; PYTHON_VERSION = '9.87.6'; UV_PROJECT_ENVIRONMENT = $null; CYTHONIZE = $null }
    }
    $result = Invoke-PythonCiFixtureDriver @run
    $out = "--out-dir $(Join-Path $repo 'build\free-threaded-dist')"
    $python = @($result.Calls | Where-Object { $_ -match "^uv build --python (\S+) --out-dir" } | ForEach-Object { $Matches[1] }) | Select-Object -First 1
    $builds = @($result.Calls | Where-Object { $_ -like 'uv build *' } | ForEach-Object { if ($python) { $_.Replace($python, '<ft>') } else { $_ } } | ForEach-Object { $_.Replace($out, '<out>') })
    return [pscustomobject]@{ Code = $result.Code; Text = $result.Text; Builds = $builds }
}

Describe 'Invoke-CiPackaging.ps1 -BinaryWheelSource' {

    It 'leaves every uv build as it was by default and on sdist' {
        foreach ($source in '', 'sdist') {
            Invoke-InTestDir { param($d)
                $r = Get-CiPackagingBuild -Dir $d -Source $source
                Assert-Equal 0 $r.Code $r.Text
                Assert-Equal 'uv build --python 9.87+gil|uv build --python 9.87+gil|uv build --python <ft> <out>' ($r.Builds -join '|')
            }.GetNewClosure()
        }
    }

    It 'builds both binary wheels from the checkout on checkout, and the pure wheel still from the sdist' {
        Invoke-InTestDir { param($d)
            $r = Get-CiPackagingBuild -Dir $d -Source checkout
            Assert-Equal 0 $r.Code $r.Text
            Assert-Equal 'uv build --python 9.87+gil|uv build --python 9.87+gil --sdist --wheel|uv build --python <ft> <out> --sdist --wheel' ($r.Builds -join '|')
        }
    }

    It 'refuses any other source' {
        Invoke-InTestDir { param($d)
            $r = Get-CiPackagingBuild -Dir $d -Source tree
            Assert-True ($r.Code -ne 0) 'accepted tree'
            Assert-Equal 0 $r.Builds.Count
        }
    }
}
