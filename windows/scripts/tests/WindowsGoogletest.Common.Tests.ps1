#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The googletest pins and the installer, offline: a fixture archive stands in for the release (CON335).
# Paths use forward slashes, which Windows and the image's Linux pwsh both read, so the suite runs in both.

BeforeAll {
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules/WindowsGoogletest.Common.psm1') -Force
    $script:pinsPath = (Resolve-Path (Join-Path $PSScriptRoot '../../../linux/scripts/01-core/tool-pins.env')).Path
    $script:work = Join-Path ([IO.Path]::GetTempPath()) ('gtest-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $script:work | Out-Null

    # <name> <with header>: a release-shaped archive, its top folder named like the release's.
    function script:New-Fixture([string]$name, [bool]$withHeader) {
        $tree = Join-Path (Join-Path $script:work "$name-tree") 'googletest-9.9.9'
        New-Item -ItemType Directory -Path (Join-Path $tree 'googletest/include/gtest') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $tree 'CMakeLists.txt') -Value 'project(gtest)'
        if ($withHeader) { Set-Content -LiteralPath (Join-Path $tree 'googletest/include/gtest/gtest.h') -Value '// gtest' }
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
        Test-Path -LiteralPath (Join-Path $src 'googletest/include/gtest/gtest.h') | Should -BeTrue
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

Describe 'Install-PinnedGoogletest.ps1 in the image layout (CON335)' {
    It 'installs the pinned source from the image layout, its modules found beside it (mutation: the repo layout only)' {
        $fixture = New-Fixture 'flat' $true
        $flatArchive = $fixture.Archive
        # windows/Dockerfile mounts the installer at the root of C:\temp\googletest, its modules under modules\, the pins beside them.
        $root = Join-Path $script:work 'image/googletest'
        New-Item -ItemType Directory -Path (Join-Path $root 'modules') -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'windows/scripts/build/Install-PinnedGoogletest.ps1') -Destination $root
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'windows/scripts/modules/WindowsGoogletest.Common.psm1') -Destination (Join-Path $root 'modules')
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'windows/scripts/modules/WindowsScripts.Shared.psm1') -Destination (Join-Path $root 'modules')
        Set-Content -LiteralPath (Join-Path $root 'tool-pins.env') -Value @('GOOGLETEST_VERSION=9.9.9', "GOOGLETEST_SHA256=$($fixture.Sha256)")
        # The release download is the only network step; the fixture stands in for it. GetNewClosure keeps $flatArchive visible to the mock.
        Mock Invoke-WebRequest ({ param($Uri, $OutFile, [switch]$UseBasicParsing) Copy-Item -LiteralPath $flatArchive -Destination $OutFile }.GetNewClosure())
        $dest = Join-Path $script:work 'opt-flat'
        & (Join-Path $root 'Install-PinnedGoogletest.ps1') -PinsPath (Join-Path $root 'tool-pins.env') -Destination $dest -TempDir $script:work
        Test-Path -LiteralPath (Join-Path $dest 'src/CMakeLists.txt') | Should -BeTrue
        (Get-Content -LiteralPath (Join-Path $dest 'VERSION')).Trim() | Should -Be '9.9.9'
    }

    It 'is the layout that windows/Dockerfile''s final RUN mounts (mutation: any other target)' {
        $df = Get-Content -Raw -LiteralPath (Join-Path $script:repoRoot 'windows/Dockerfile')
        foreach ($target in 'C:\temp\googletest\Install-PinnedGoogletest.ps1', 'C:\temp\googletest\modules\WindowsGoogletest.Common.psm1', 'C:\temp\googletest\modules\WindowsScripts.Shared.psm1', 'C:\temp\googletest\tool-pins.env') {
            $df | Should -Match ([regex]::Escape("target=$target"))
        }
        $df | Should -Match ([regex]::Escape("& 'C:\temp\googletest\Install-PinnedGoogletest.ps1' -PinsPath 'C:\temp\googletest\tool-pins.env' -Destination 'C:\opt\googletest'"))
    }
}
