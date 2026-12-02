#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The GenAI install's licence texts (CON327) on fixture trees; NOT covered: a real build's llguidance source location or crate graph.

$script:GenaiScript = 'windows\scripts\build\Build-OnnxGenaiFromSource.ps1'
. (Get-ScriptFunctionDefinition -ScriptPath $script:GenaiScript -FunctionName 'Install-GenaiLicense', 'Install-GenaiLlguidanceCrateLicense', 'Get-GenaiCargoLicenseStager')

# <dir under the source>: FetchContent's clone under the build tree, or the pinned source GenAI builds since CON333.
function script:Assert-GuidanceLicenseFrom {
    param([string]$GuidanceDir)
    Invoke-InTestDir { param($root)
        $src = Join-Path $root 'src'; $build = Join-Path $src 'build'; $out = Join-Path $root 'out'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $src $GuidanceDir), $build
        Set-Content -LiteralPath (Join-Path $src 'LICENSE') -Value 'MIT genai' -NoNewline
        Set-Content -LiteralPath (Join-Path $src 'ThirdPartyNotices.txt') -Value 'notices' -NoNewline
        Set-Content -LiteralPath (Join-Path (Join-Path $src $GuidanceDir) 'LICENSE') -Value 'MIT llguidance' -NoNewline
        Install-GenaiLicense -SourceDir $src -BuildDir $build -InstallDir $out 6>$null
        $dest = Join-Path $out 'licenses\onnxruntime-genai'
        Assert-Equal 'MIT genai' (Get-Content -LiteralPath (Join-Path $dest 'LICENSE') -Raw)
        Assert-Equal 'notices' (Get-Content -LiteralPath (Join-Path $dest 'ThirdPartyNotices.txt') -Raw)
        Assert-Equal 'MIT llguidance' (Get-Content -LiteralPath (Join-Path $dest 'llguidance-LICENSE') -Raw)
    }.GetNewClosure()
}

Describe 'GenAI install: licence texts' {
    It 'installs GenAI''s texts and the static llguidance''s LICENSE byte for byte' { Assert-GuidanceLicenseFrom -GuidanceDir 'build\_deps\llguidance-src' }
    It 'takes llguidance''s LICENSE from the pinned source GenAI builds' { Assert-GuidanceLicenseFrom -GuidanceDir 'llguidance-source' }

    It 'stops the build when the GenAI source has no LICENSE' {
        Invoke-InTestDir { param($root)
            [IO.File]::WriteAllText([IO.Path]::Combine([IO.Directory]::CreateDirectory("$root\src").FullName, 'ThirdPartyNotices.txt'), 'notices')
            Assert-Throws { Install-GenaiLicense -SourceDir "$root\src" -BuildDir "$root\src\build" -InstallDir "$root\out" } -MessagePattern 'GenAI source has no LICENSE'
        }
    }
}

# The stubs record what the stager and cargo were asked for; a workspace named 'fail' makes the stager fail.
function script:Invoke-FakeStager {
    $script:StagerArgs = $args
    $global:LASTEXITCODE = if ("$($args[2])" -match 'fail$') { 3 } else { 0 }
}

function script:cargo { $script:CargoArgs = $args; $global:LASTEXITCODE = $script:CargoExit }

# <cargo exit>: a fresh record for each case.
function script:Reset-CrateLicenseStub {
    param([int]$CargoExit = 0)
    $script:CargoExit = $CargoExit; $script:StagerArgs = $null; $script:CargoArgs = $null
}

Describe 'GenAI install: llguidance crate licence texts' {

    It 'fetches the locked crates, then stages them with the upstream policy into a cleared root' {
        Reset-CrateLicenseStub
        Invoke-InTestDir { param($root)
            $dest = Join-Path $root (Join-Path 'out' (Join-Path 'licenses' (Join-Path 'onnxruntime-genai' 'llguidance-crates')))
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $dest 'stale')
            Install-GenaiLlguidanceCrateLicense -LlguidanceDir (Join-Path $root 'llg') -UpstreamDir (Join-Path $root 'up') -InstallDir (Join-Path $root 'out') `
                -Target 'aarch64-pc-windows-msvc' -PythonExe 'Invoke-FakeStager' -Stager 'stager.py' 6>$null
            Assert-Equal "fetch --locked --manifest-path $(Join-Path (Join-Path $root 'llg') 'Cargo.toml')" ($script:CargoArgs -join ' ')
            Assert-Equal ("stager.py --workspace $(Join-Path $root 'llg') --root-package llguidance --target aarch64-pc-windows-msvc " +
                "--policy $(Join-Path (Join-Path $root 'up') 'crate-license-policy.json') --output-dir $dest") ($script:StagerArgs -join ' ')
            Assert-Equal $false (Test-Path -LiteralPath (Join-Path $dest 'stale'))
        }
    }

    It 'stops the build when cargo cannot fetch the crates' {
        Reset-CrateLicenseStub -CargoExit 101
        Assert-Throws { Install-GenaiLlguidanceCrateLicense -LlguidanceDir 'llg' -UpstreamDir 'up' -InstallDir 'out-none' -Target 't' -PythonExe 'Invoke-FakeStager' -Stager 's.py' } -MessagePattern 'cargo cannot fetch its locked crates'
        Assert-Equal $null $script:StagerArgs
    }

    It 'stops the build when the stager fails' {
        Reset-CrateLicenseStub
        Assert-Throws { Install-GenaiLlguidanceCrateLicense -LlguidanceDir 'fail' -UpstreamDir 'up' -InstallDir 'out-none' -Target 't' -PythonExe 'Invoke-FakeStager' -Stager 's.py' } -MessagePattern 'cannot stage its crates'' licence texts'
    }

    It 'takes the mounted stager in the container and the hub''s copy in a checkout' {
        Invoke-InTestDir { param($root)
            $mounted = Join-Path $root (Join-Path 'cargo-licenses' 'stage-cargo-licenses.py')
            Assert-Equal $true ((Get-GenaiCargoLicenseStager -AssetRoot $root -ScriptRoot 'scripts') -like '*06-packaging*stage-cargo-licenses.py')
            $null = New-Item -ItemType File -Force -Path $mounted
            Assert-Equal $mounted (Get-GenaiCargoLicenseStager -AssetRoot $root -ScriptRoot 'scripts')
        }
    }
}
