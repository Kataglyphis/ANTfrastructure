#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: scoop itself, its cache naming on a real install, or a built base; the wiring cases read source text.
Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.DockerFixtures.psm1') -DisableNameChecking

$script:scoopToolsScript = 'windows/scripts/host/Install-ScoopTools.ps1'
. (Get-ScriptFunctionDefinition -ScriptPath $script:scoopToolsScript -FunctionName 'Assert-ScoopDownloadSha256')
. (Get-ScriptFunctionDefinition -ScriptPath $script:scoopToolsScript -FunctionName 'Get-ScoopPinValue')

# A scoop cache holding gawk 5.4.2's two downloads beside another version's and another app's; returns their SHA256.
function New-ScoopCacheFixture {
    param([Parameter(Mandatory)][string]$Dir)
    $bytes = [ordered]@{ 'gawk#5.4.2#abc1234.zip' = 'zip'; 'gawk#5.4.2#def5678.xz' = 'dll'; 'gawk#5.4.1#0000000.zip' = 'old'; 'gawkx#5.4.2#0000000.zip' = 'other' }
    foreach ($entry in $bytes.GetEnumerator()) { [IO.File]::WriteAllText([IO.Path]::Combine($Dir, $entry.Key), $entry.Value) }
    $hash = { param($leaf) (Get-FileHash -LiteralPath ([IO.Path]::Combine($Dir, $leaf))).Hash }
    return [pscustomobject]@{ Zip = (& $hash 'gawk#5.4.2#abc1234.zip'); Dll = (& $hash 'gawk#5.4.2#def5678.xz').ToLowerInvariant() }
}

Describe 'Install-ScoopTools: every invoked tool at its pin, every download hashed' {

    It 'accepts exactly the pinned hashes of App@Version''s downloads, in any order, and nothing else' {
        $dir = New-TestDir -Prefix 'scoop-cache-'
        try {
            $cache = New-ScoopCacheFixture -Dir $dir
            $zip, $dll = $cache.Zip, $cache.Dll
            Assert-ScoopDownloadSha256 -CacheDir $dir -App gawk -Version 5.4.2 -Expected @($dll, $zip)
            Assert-Throws { Assert-ScoopDownloadSha256 -CacheDir $dir -App gawk -Version 5.4.2 -Expected @($zip, ('0' * 64)) } -MessagePattern 'is not the pinned'
            Assert-Throws { Assert-ScoopDownloadSha256 -CacheDir $dir -App gawk -Version 5.4.2 -Expected @($zip) } -MessagePattern 'is not the pinned'
            Assert-Throws { Assert-ScoopDownloadSha256 -CacheDir $dir -App nano -Version 7.2 -Expected @($zip) } -MessagePattern 'no download'
        } finally { Remove-TestDir -Path $dir }
    }

    It 'reads one entry''s version and SHA256 keys from the environment, refusing an empty or malformed pin' {
        $pin = [pscustomobject]@{ package = 'main/pkg-config'; version = 'KG_TEST_SCOOP_VERSION'; sha256 = @('KG_TEST_SCOOP_SHA_A', 'KG_TEST_SCOOP_SHA_B') }
        try {
            $env:KG_TEST_SCOOP_VERSION = '0.26-1'; $env:KG_TEST_SCOOP_SHA_A = 'a' * 64; $env:KG_TEST_SCOOP_SHA_B = 'B' * 64
            $value = Get-ScoopPinValue -Pin $pin
            Assert-Equal 'pkg-config' $value.App
            Assert-Equal '0.26-1' $value.Version
            Assert-Equal (('a' * 64), ('B' * 64) -join ' ') ($value.Sha256 -join ' ')
            $env:KG_TEST_SCOOP_SHA_B = 'abc'
            Assert-Throws { Get-ScoopPinValue -Pin $pin } -MessagePattern 'KG_TEST_SCOOP_SHA_B must be a 64-hex'
            $env:KG_TEST_SCOOP_VERSION = ''
            Assert-Throws { Get-ScoopPinValue -Pin $pin } -MessagePattern 'KG_TEST_SCOOP_VERSION is empty'
        } finally {
            Remove-Item Env:\KG_TEST_SCOOP_VERSION, Env:\KG_TEST_SCOOP_SHA_A, Env:\KG_TEST_SCOOP_SHA_B -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Install-ScoopTools: scoop-pins.json reaches the base' {
    $script:root = Get-RepoRoot
    $script:pins = @(Get-Content -Raw (Join-Path $script:root 'windows/scripts/host/scoop-pins.json') | ConvertFrom-Json)
    # OpenSSL's pins ride beside scoop-pins.json's: Get-OpenSslPin reads them, not Install-ScoopPinnedTool.
    $script:keys = @($script:pins | ForEach-Object { $_.version; $_.sha256 }) + @('OPENSSL_WINDOWS_VERSION', 'OPENSSL_WINDOWS_X64_EXE_SHA256', 'OPENSSL_WINDOWS_ARM64_EXE_SHA256')
    $script:installer = Get-Content -Raw (Join-Path $script:root 'windows/scripts/host/Install-ScoopTools.ps1')

    It 'names a versions.env pin and a Dockerfile.base ARG above the scoop RUN for every key' {
        $versions = Get-Content -Raw (Join-Path $script:root 'linux/scripts/01-core/versions.env')
        $base = (Get-Content -Raw (Join-Path $script:root 'windows/Dockerfile.base')).Replace("`r", '')
        $scoopRun = $base.IndexOf("& 'C:\temp\scripts\Install-ScoopTools.ps1'")
        Assert-True ($scoopRun -gt 0) 'Dockerfile.base runs Install-ScoopTools.ps1'
        foreach ($key in $script:keys) {
            Assert-Match "(?m)^$key=\S+$" $versions "versions.env pins $key"
            $arg = [regex]::Match($base, "(?m)^ARG $key=\S+$")
            Assert-True ($arg.Success -and $arg.Index -lt $scoopRun) "Dockerfile.base declares $key above the scoop RUN"
        }
        Assert-Match '(?m)^COPY windows\\scripts\\host\\Install-ScoopTools\.ps1 windows\\scripts\\host\\scoop-pins\.json C:\\temp\\scripts\\$' $base
    }

    It 'leaves no tool to scoop''s current manifest, and installs innounp before openssl' {
        $floating = @([regex]::Matches($script:installer, "(?m)Install-ScoopPackage -Package '([^']+)'\s*$") | ForEach-Object { $_.Groups[1].Value })
        Assert-Equal '' ($floating -join ',') 'every scoop package carries a version'
        Assert-True ($script:installer.IndexOf('Install-ScoopPinnedTool -Pin $pin') -lt $script:installer.IndexOf('Install-ScoopArm64OpenSsl -SslPin')) 'the pinned block runs first'
        Assert-Match 'Install-ScoopPinnedTool -Pin \$SevenZipPin' $script:installer '7-Zip is pinned at bootstrap'
        Assert-Match "(?s)function Install-ScoopPinnedTool.*Install-ScoopPackage -Package \`$value\.Package -Version \`$value\.Version\s+Assert-ScoopDownloadSha256" $script:installer 'each pinned install is hashed'
    }

    It 'gets every key from the driver, read from the same file' {
        $driver = [IO.File]::ReadAllText([IO.Path]::Combine($script:root, 'windows', 'Build-Buildkit.ps1'))
        $wiring = @(
            "Get-Content -Raw -LiteralPath (Join-Path `$repoRoot 'windows\scripts\host\scoop-pins.json') | ConvertFrom-Json"
            'foreach ($key in @($pin.version) + @($pin.sha256)) { $scoopPinArgs[$key] = Get-Ver $key }'
            "-Tag (Get-BkTag 'windows-base') -BuildArgs (`$scoopPinArgs + @{"
            "foreach (`$key in 'OPENSSL_WINDOWS_VERSION', 'OPENSSL_WINDOWS_X64_EXE_SHA256', 'OPENSSL_WINDOWS_ARM64_EXE_SHA256') { `$scoopPinArgs[`$key] = Get-Ver `$key }"
            '$script:BkSecretArgs = $sccacheConfig.Secrets + $mirror.Secrets'
        )
        foreach ($line in $wiring) { Assert-True $driver.Contains($line) "Build-Buildkit.ps1 carries: $line" }
    }
}
