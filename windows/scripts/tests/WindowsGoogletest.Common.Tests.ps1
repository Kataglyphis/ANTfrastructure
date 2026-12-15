#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Offline: a fixture archive stands in for the release; forward slashes run under Windows and the image's Linux pwsh (CON335).

BeforeAll {
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules/WindowsGoogletest.Common.psm1') -Force
    $script:pinsPath = (Resolve-Path (Join-Path $PSScriptRoot '../../../linux/scripts/01-core/tool-pins.env')).Path
    $script:work = Join-Path ([IO.Path]::GetTempPath()) ('gtest-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $script:work | Out-Null
    # Git's GNU tar on PATH reads "C:" as a host name; the Windows tar takes the drive letter.
    $script:tar = if ($IsWindows) { Join-Path $env:SystemRoot 'System32\tar.exe' } else { 'tar' }

    # <name> <with header>: a release-shaped archive, its top folder named like the release's.
    function script:New-Fixture([string]$name, [bool]$withHeader) {
        $tree = Join-Path (Join-Path $script:work "$name-tree") 'googletest-9.9.9'
        New-Item -ItemType Directory -Path (Join-Path $tree 'googletest/include/gtest') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $tree 'CMakeLists.txt') -Value 'project(gtest)'
        if ($withHeader) { Set-Content -LiteralPath (Join-Path $tree 'googletest/include/gtest/gtest.h') -Value '// gtest' }
        $archive = Join-Path $script:work "$name.tar.gz"
        & $script:tar -czf $archive -C (Split-Path $tree -Parent) 'googletest-9.9.9'
        if ($LASTEXITCODE -ne 0) { throw "fixture tar exited $LASTEXITCODE for $name" }
        [pscustomobject]@{ Archive = $archive; Sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash }
    }

    function script:Assert-InstalledSource([string]$Dest) {
        Test-Path -LiteralPath (Join-Path $Dest 'src/CMakeLists.txt') | Should -BeTrue
        (Get-Content -LiteralPath (Join-Path $Dest 'VERSION')).Trim() | Should -Be '9.9.9'
    }

    function script:Copy-FromRepo([string]$Relative, [string]$Into) {
        Copy-Item -LiteralPath (Join-Path $script:repoRoot $Relative) -Destination $Into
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
        Assert-InstalledSource -Dest $dest
        Test-Path -LiteralPath (Join-Path $src 'googletest/include/gtest/gtest.h') | Should -BeTrue
    }

    It 'builds the fixture with the Windows tar while a GNU tar leads PATH' -Skip:(-not $IsWindows) {
        $shim = Join-Path $script:work 'gnu-tar-shim'
        New-Item -ItemType Directory -Path $shim -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $shim 'tar.cmd') -Value @('@echo off', 'echo tar (child): Cannot connect to C: resolve failed 1>&2', 'exit /b 128')
        $savedPath = $env:Path
        try {
            $env:Path = "$shim;$savedPath"
            $fixture = New-Fixture 'gnu-first' $true
        }
        finally { $env:Path = $savedPath }
        Test-Path -LiteralPath $fixture.Archive | Should -BeTrue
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
        Copy-FromRepo 'windows/scripts/build/Install-PinnedGoogletest.ps1' $root
        Copy-FromRepo 'windows/scripts/modules/WindowsGoogletest.Common.psm1' (Join-Path $root 'modules')
        Copy-FromRepo 'windows/scripts/modules/WindowsScripts.Shared.psm1' (Join-Path $root 'modules')
        Set-Content -LiteralPath (Join-Path $root 'tool-pins.env') -Value @('GOOGLETEST_VERSION=9.9.9', "GOOGLETEST_SHA256=$($fixture.Sha256)")
        # The release download is the only network step; the fixture stands in for it. GetNewClosure keeps $flatArchive visible to the mock.
        Mock Invoke-WebRequest ({ param($Uri, $OutFile, [switch]$UseBasicParsing) Copy-Item -LiteralPath $flatArchive -Destination $OutFile }.GetNewClosure())
        $dest = Join-Path $script:work 'opt-flat'
        & (Join-Path $root 'Install-PinnedGoogletest.ps1') -PinsPath (Join-Path $root 'tool-pins.env') -Destination $dest -TempDir $script:work
        Assert-InstalledSource -Dest $dest
    }

    It 'is the layout that windows/Dockerfile''s final RUN mounts (mutation: any other target)' {
        $df = Get-Content -Raw -LiteralPath (Join-Path $script:repoRoot 'windows/Dockerfile')
        foreach ($target in 'C:\temp\googletest\Install-PinnedGoogletest.ps1', 'C:\temp\googletest\modules\WindowsGoogletest.Common.psm1', 'C:\temp\googletest\modules\WindowsScripts.Shared.psm1', 'C:\temp\googletest\tool-pins.env') {
            $df | Should -Match ([regex]::Escape("target=$target"))
        }
        $df | Should -Match ([regex]::Escape("& 'C:\temp\googletest\Install-PinnedGoogletest.ps1' -PinsPath 'C:\temp\googletest\tool-pins.env' -Destination 'C:\opt\googletest'"))
    }
}
