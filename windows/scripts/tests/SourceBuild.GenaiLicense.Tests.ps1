#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The GenAI install's licence texts (CON327) on fixture trees; NOT covered: a real build's llguidance source location.

$script:GenaiScript = 'windows\scripts\build\Build-OnnxGenaiFromSource.ps1'
. (Get-ScriptFunctionDefinition -ScriptPath $script:GenaiScript -FunctionName 'Install-GenaiLicense')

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
