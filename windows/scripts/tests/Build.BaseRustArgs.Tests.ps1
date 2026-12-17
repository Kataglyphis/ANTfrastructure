#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The rust step runs before the base bakes versions.env, so a pin it reads without an ARG fails the chain at Dockerfile.base.

# The part of Dockerfile.base above the rust layer, which everything that rust RUN reads must sit in.
$script:AboveRust = ((Get-RepoText 'windows\Dockerfile.base') -split [regex]::Escape("RUN & 'C:\temp\scripts\Install-RustToolchain.ps1'"))[0]

Describe 'Dockerfile.base: Install-RustToolchain.ps1 gets every pin it reads' {

    It 'declares each versions.env key the script reads as an ARG above its RUN, at the pinned value (mutation)' {
        $root = Get-RepoRoot
        $pins = ConvertFrom-VersionsEnv -Path (Join-Path $root 'linux\scripts\01-core\versions.env')
        $script = [IO.File]::ReadAllText((Join-Path $root 'windows\scripts\host\Install-RustToolchain.ps1'))
        $read = @([regex]::Matches($script, '\$env:([A-Z][A-Z0-9_]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique | Where-Object { $pins.Contains($_) })
        Assert-True ($read -contains 'SCCACHE_DOWNLOAD_BASE') 'the scan sees the sccache pins'
        $missing = @($read | Where-Object { -not $script:AboveRust.Contains("ARG $_=$($pins[$_])") })
        Assert-Equal '' ($missing -join ', ') 'pins the script reads with no ARG at their value above the rust RUN'
    }
}

Describe 'Dockerfile.base: cargo links with lld-link' {

    It 'sets the lld-link linker for every Windows Rust target above the rust RUN (mutation)' {
        foreach ($arch in 'amd64', 'arm64') {
            $var = 'CARGO_TARGET_{0}_LINKER' -f ((Get-RustTargetTriple -Arch $arch).ToUpperInvariant() -replace '-', '_')
            Assert-True ($script:AboveRust -match "(?m)^(ENV\s+|\s+)$var=lld-link\b") "$var=lld-link in an ENV above the rust RUN"
        }
    }
}

Describe 'Dockerfile.base: a build that names no compiler gets clang-cl and lld-link' {

    It 'sets CC, CXX, CC_LD and CXX_LD above the rust RUN, so cc-rs in the rust layer sees them too (mutation)' {
        $want = [ordered]@{ CC = 'clang-cl'; CXX = 'clang-cl'; CC_LD = 'lld-link'; CXX_LD = 'lld-link' }
        $unset = @($want.Keys | Where-Object { $script:AboveRust -notmatch "(?m)^(ENV\s+|\s+)$_=$([regex]::Escape($want[$_]))\s*(``)?\r?$" })
        Assert-Equal '' ($unset -join ', ') 'compiler defaults missing from an ENV above the rust RUN'
    }
}
