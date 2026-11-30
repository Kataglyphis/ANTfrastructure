#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The GenAI install's licence texts (CON327) on fixture trees; NOT covered: a real build's llguidance source location.

$script:GenaiScript = 'windows\scripts\build\Build-OnnxGenaiFromSource.ps1'
. (Get-ScriptFunctionDefinition -ScriptPath $script:GenaiScript -FunctionName 'Install-GenaiLicense')

Describe 'GenAI install: licence texts' {
    It 'installs GenAI''s texts and the static llguidance''s LICENSE byte for byte' {
        Invoke-InTestDir { param($root)
            $src = Join-Path $root 'src'; $build = Join-Path $src 'build'; $out = Join-Path $root 'out'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $build '_deps\llguidance-src')
            Set-Content -LiteralPath (Join-Path $src 'LICENSE') -Value 'MIT genai' -NoNewline
            Set-Content -LiteralPath (Join-Path $src 'ThirdPartyNotices.txt') -Value 'notices' -NoNewline
            Set-Content -LiteralPath (Join-Path $build '_deps\llguidance-src\LICENSE') -Value 'MIT llguidance' -NoNewline
            Install-GenaiLicense -SourceDir $src -BuildDir $build -InstallDir $out 6>$null
            $dest = Join-Path $out 'licenses\onnxruntime-genai'
            Assert-Equal 'MIT genai' (Get-Content -LiteralPath (Join-Path $dest 'LICENSE') -Raw)
            Assert-Equal 'notices' (Get-Content -LiteralPath (Join-Path $dest 'ThirdPartyNotices.txt') -Raw)
            Assert-Equal 'MIT llguidance' (Get-Content -LiteralPath (Join-Path $dest 'llguidance-LICENSE') -Raw)
        }
    }

    It 'stops the build when the GenAI source has no LICENSE' {
        Invoke-InTestDir { param($root)
            $src = Join-Path $root 'src'
            $null = New-Item -ItemType Directory -Force -Path $src
            Set-Content -LiteralPath (Join-Path $src 'ThirdPartyNotices.txt') -Value 'notices'
            Assert-Throws { Install-GenaiLicense -SourceDir $src -BuildDir (Join-Path $src 'build') -InstallDir (Join-Path $root 'out') } -MessagePattern 'GenAI source has no LICENSE'
        }
    }
}
