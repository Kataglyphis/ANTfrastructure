#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The GenAI install's licence texts (CON327) on fixture trees; NOT covered: a real build's llguidance source location or crate graph.

$script:GenaiScript = 'windows\scripts\build\Build-OnnxGenaiFromSource.ps1'
. (Get-ScriptFunctionDefinition -ScriptPath $script:GenaiScript -FunctionName 'Install-GenaiLicense', 'Install-GenaiLlguidanceCrateLicense', 'Get-GenaiCargoLicenseStager',
    'Install-GenaiD3D12License', 'Add-GenaiWheelLicense', 'Assert-GenaiWheelLicense')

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

    It 'stops the build when cargo cannot fetch the crates, and when the stager fails' {
        $install = @{ UpstreamDir = 'up'; InstallDir = 'out-none'; Target = 't'; PythonExe = 'Invoke-FakeStager'; Stager = 's.py' }
        Reset-CrateLicenseStub -CargoExit 101
        Assert-Throws { Install-GenaiLlguidanceCrateLicense -LlguidanceDir 'llg' @install } -MessagePattern 'cargo cannot fetch its locked crates'
        Assert-Equal $null $script:StagerArgs 'no stager runs after a failed fetch'
        Reset-CrateLicenseStub
        Assert-Throws { Install-GenaiLlguidanceCrateLicense -LlguidanceDir 'fail' @install } -MessagePattern 'cannot stage its crates'' licence texts'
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

# <text> <path part...>: one fixture file with its directories.
function script:Set-GenaiFile {
    param([string]$Text, [Parameter(ValueFromRemainingArguments)][string[]]$Part)
    $path = [IO.Path]::Combine($Part)
    $null = New-Item -ItemType Directory -Force -Path (Split-Path $path -Parent)
    [IO.File]::WriteAllText($path, $Text)
}

# <licence dir>: the texts of GenAI and one llguidance crate.
function script:Set-GenaiLicenseDir {
    param([string]$Dir)
    Set-GenaiFile 'MIT genai' $Dir 'LICENSE'
    Set-GenaiFile 'MIT toktrie' $Dir 'llguidance-crates' 'toktrie-1.0' 'LICENSE'
}

Describe 'GenAI wheel: licence texts' {
    It 'hands setuptools every text of the install, and names them in setup.cfg' {
        Invoke-InTestDir { param($root)
            Set-GenaiLicenseDir (Join-Path $root 'licenses')
            Set-GenaiFile 'setup()' $root 'wheel' 'setup.py'
            Add-GenaiWheelLicense -WheelDir (Join-Path $root 'wheel') -LicenseDir (Join-Path $root 'licenses')
            Assert-Equal 'MIT toktrie' ([IO.File]::ReadAllText([IO.Path]::Combine($root, 'wheel', 'llguidance-crates', 'toktrie-1.0', 'LICENSE')))
            Assert-Equal "[metadata]`nlicense_files =`n    LICENSE`n    llguidance-crates/**`n" ([IO.File]::ReadAllText([IO.Path]::Combine($root, 'wheel', 'setup.cfg')))
            Assert-Throws { Add-GenaiWheelLicense -WheelDir $root -LicenseDir (Join-Path $root 'none') } -MessagePattern 'no licence text in .* for the GenAI wheel'
        }
    }

    It 'accepts a wheel with all of them, and refuses one that lost a text or is not there' {
        Invoke-InTestDir { param($root)
            Set-GenaiLicenseDir (Join-Path $root 'licenses')
            $check = { param($Dist) Assert-GenaiWheelLicense -DistDir (Join-Path $root $Dist) -LicenseDir (Join-Path $root 'licenses') }
            $info = 'onnxruntime_genai-1.0.dist-info/licenses'
            $null = New-TestWheel -Path ([IO.Path]::Combine($root, 'good', 'onnxruntime_genai-1.0.whl')) -Member @{ "$info/LICENSE" = 'a'; "$info/llguidance-crates/toktrie-1.0/LICENSE" = 'b' }
            & $check 'good'
            $null = New-TestWheel -Path ([IO.Path]::Combine($root, 'bad', 'onnxruntime_genai-1.0.whl')) -Member @{ "$info/LICENSE" = 'a'; 'onnxruntime_genai/LICENSE' = 'a' }
            Assert-Throws { & $check 'bad' } -MessagePattern 'carries 1 licence text\(s\), its install has 2'
            Assert-Throws { & $check 'licenses' } -MessagePattern '0 GenAI wheels in'
        }
    }

    It 'takes D3D12Core''s terms from its own NuGet package, only when the DLL is staged' {
        Invoke-InTestDir { param($root)
            $wants = @{ BuildDir = (Join-Path $root 'build'); Dll = (Join-Path $root 'D3D12Core.dll'); LicenseDir = $root }
            Set-GenaiFile 'DirectML' $root 'build' '__nuget' 'Microsoft.AI.DirectML.1.15.4' 'LICENSE.txt'
            Install-GenaiD3D12License @wants
            Set-GenaiFile 'MZ' $wants.Dll
            Assert-Throws { Install-GenaiD3D12License @wants } -MessagePattern 'has no LICENSE\.txt'
            Set-GenaiFile 'DirectX terms' $root 'build' '__nuget' 'Microsoft.Direct3D.D3D12.1.614.1' 'LICENSE.txt'
            Install-GenaiD3D12License @wants
            Assert-Equal 'DirectX terms' ([IO.File]::ReadAllText((Join-Path $root 'D3D12Core-LICENSE.txt')))
        }
    }
}

Describe 'GenAI wheel: the build script' {
    It 'stages the texts before the wheel is built, and counts them after' {
        $text = Get-Content -LiteralPath $script:GenaiScript -Raw
        $at = @('Install-GenaiD3D12License -BuildDir', 'Invoke-GenaiWheelStage -BuildDir').ForEach({ $text.LastIndexOf($_) })
        Assert-True ($at[0] -gt 0 -and $at[0] -lt $at[1]) 'the DLL''s terms come before the wheel stage'
        $stage = $text.Substring($text.IndexOf('function Invoke-GenaiWheelStage'))
        $order = @('Add-GenaiWheelLicense -WheelDir', 'setup.py bdist_wheel', 'pip wheel', 'Assert-GenaiWheelLicense -DistDir').ForEach({ $stage.IndexOf($_) })
        Assert-Equal ((@($order | Sort-Object)) -join ' ') ($order -join ' ') 'texts, build, check'
        Assert-True ($order[0] -gt 0) 'the stage adds the texts'
    }
}
