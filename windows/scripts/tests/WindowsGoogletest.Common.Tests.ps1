#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The googletest pins and the installer, offline: a fixture archive stands in for the release (CON335).

BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsGoogletest.Common.psm1') -Force
    $script:pinsPath = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\linux\scripts\01-core\tool-pins.env')).Path
    $script:work = Join-Path ([IO.Path]::GetTempPath()) ('gtest-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $script:work | Out-Null

    # <name> <with header>: a release-shaped archive, its top folder named like the release's.
    function script:New-Fixture([string]$name, [bool]$withHeader) {
        $tree = Join-Path $script:work "$name-tree\googletest-9.9.9"
        New-Item -ItemType Directory -Path (Join-Path $tree 'googletest\include\gtest') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $tree 'CMakeLists.txt') -Value 'project(gtest)'
        if ($withHeader) { Set-Content -LiteralPath (Join-Path $tree 'googletest\include\gtest\gtest.h') -Value '// gtest' }
        $archive = Join-Path $script:work "$name.tar.gz"
        tar -czf $archive -C (Split-Path $tree -Parent) 'googletest-9.9.9'
        [pscustomobject]@{ Archive = $archive; Sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash }
    }
}

AfterAll {
    Remove-Item -LiteralPath $script:work -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'the googletest pins' {
    It 'read the version and SHA-256 that tool-pins.env names' {
        $pins = Get-GoogletestPins -PinsPath $script:pinsPath
        $pins.Version | Should -Be '1.18.0'
        $pins.Sha256 | Should -Match '^[0-9a-f]{64}$'
    }
}

Describe 'Install-PinnedGoogletestSource' {
    It 'unpacks the project under src, with its VERSION beside it' {
        $fixture = New-Fixture 'good' $true
        $dest = Join-Path $script:work 'dest-good'
        $src = Install-PinnedGoogletestSource -Archive $fixture.Archive -Version '9.9.9' -Sha256 $fixture.Sha256 -Destination $dest
        Test-Path -LiteralPath (Join-Path $src 'CMakeLists.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $src 'googletest\include\gtest\gtest.h') | Should -BeTrue
        (Get-Content -LiteralPath (Join-Path $dest 'VERSION')).Trim() | Should -Be '9.9.9'
    }

    It '<Title>' -ForEach @(
        @{ Title = 'refuses an archive whose SHA-256 is not the pin (mutation)'; Fixture = 'wrongsha'; Header = $true; Pin = ('0' * 64); Dest = 'dest-sha'; Message = '*SHA-256*' }
        @{ Title = 'refuses an archive that holds no gtest.h (mutation)'; Fixture = 'noheader'; Header = $false; Pin = $null; Dest = 'dest-header'; Message = '*gtest.h*' }
    ) {
        $fixture = New-Fixture $Fixture $Header
        $pin = if ($null -ne $Pin) { $Pin } else { $fixture.Sha256 }
        { Install-PinnedGoogletestSource -Archive $fixture.Archive -Version '9.9.9' -Sha256 $pin -Destination (Join-Path $script:work $Dest) } |
            Should -Throw $Message
    }
}
