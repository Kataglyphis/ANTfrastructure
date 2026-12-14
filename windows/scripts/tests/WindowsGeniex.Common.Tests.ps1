#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The GenieX pins and the verified install steps, offline: no release is downloaded and no setup is run (CON301).

BeforeAll {
    # Pester's TestDrive is removed after the file, so no AfterAll cleanup is needed.
    $script:work = $TestDrive
    $script:pinsPath = Join-Path $PSScriptRoot '..' '..' '..' 'linux' 'scripts' '01-core' 'versions.env'
    Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'WindowsGeniex.Common.psm1') -Force
    # The real versions.env with each key of $Replace set to its value.
    function script:New-PinsFile([string]$Name, [hashtable]$Replace) {
        $path = Join-Path $script:work "$Name.env"
        Get-Content -LiteralPath $script:pinsPath | ForEach-Object {
            $key = ($_ -split '=', 2)[0]
            if ($Replace.ContainsKey($key)) { "$key=$($Replace[$key])" } else { $_ }
        } | Set-Content -LiteralPath $path
        return $path
    }
}

Describe 'the GenieX pins' {
    It 'read the release tag and three SHA-256 digests from versions.env' {
        $pins = Get-GeniexPins -PinsPath $script:pinsPath
        $pins.Version | Should -Match '^v\d+\.\d+\.\d+$'
        $pins.SetupSha256 | Should -Match '^[0-9a-f]{64}$'
        $pins.LicenseSha256 | Should -Match '^[0-9a-f]{64}$'
        $pins.NoticeSha256 | Should -Match '^[0-9a-f]{64}$'
    }

    It '<Title>' -ForEach @(
        @{ Title = 'refuses a version with a leading v (mutation)'; Key = 'GENIEX_VERSION'; Value = 'v0.12.2'; Message = '*is not a plain X.Y.Z version*' }
        @{ Title = 'refuses a setup digest in upper case (mutation)'; Key = 'GENIEX_WINDOWS_ARM64_SETUP_SHA256'; Value = ('A' * 64); Message = '*is not a lowercase SHA-256 digest*' }
        @{ Title = 'refuses a notice digest that is too short (mutation)'; Key = 'GENIEX_NOTICE_SHA256'; Value = 'abc123'; Message = '*is not a lowercase SHA-256 digest*' }
    ) {
        $path = New-PinsFile ($Key + $Value.Length) @{ $Key = $Value }
        { Get-GeniexPins -PinsPath $path } | Should -Throw $Message
    }
}

Describe 'Get-GeniexUrls' {
    It 'names the release setup and the notices at the same tag' {
        $urls = Get-GeniexUrls -Version 'v9.9.9'
        $urls.Setup | Should -Be 'https://github.com/qualcomm/GenieX/releases/download/v9.9.9/geniex-cli-setup-windows-arm64-v9.9.9.exe'
        $urls.License | Should -Be 'https://raw.githubusercontent.com/qualcomm/GenieX/v9.9.9/LICENSE'
        $urls.Notice | Should -Be 'https://raw.githubusercontent.com/qualcomm/GenieX/v9.9.9/NOTICE'
    }
}

Describe 'Install-GeniexCliSetup' {
    It 'refuses a setup whose SHA-256 is not the pin, before it runs anything (mutation)' {
        $setup = Join-Path $script:work 'fake-setup.exe'
        Set-Content -LiteralPath $setup -Value 'not the installer'
        { Install-GeniexCliSetup -Setup $setup -Sha256 ('0' * 64) -Version 'v9.9.9' -Destination (Join-Path $script:work 'dest') } |
            Should -Throw '*SHA256 mismatch*'
        Test-Path -LiteralPath (Join-Path $script:work 'dest') | Should -BeFalse
    }
}

Describe 'Copy-GeniexNotices' {
    BeforeAll {
        # Each fixture text with its real digest, as Install-GeniexCli.ps1 passes the downloads and their pins.
        $script:texts = @{}
        foreach ($name in 'LICENSE', 'NOTICE') {
            $file = Join-Path $script:work "$name.fixture"
            Set-Content -LiteralPath $file -Value "$name text" -NoNewline
            $script:texts[$name] = @($file, (Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash.ToLowerInvariant())
        }
    }

    It 'copies LICENSE and NOTICE once both match their pins' {
        $dest = Join-Path $script:work 'notices-good'
        Copy-GeniexNotices -Destination $dest -Texts $script:texts
        Get-Content -LiteralPath (Join-Path $dest 'LICENSE') -Raw | Should -Be 'LICENSE text'
        Get-Content -LiteralPath (Join-Path $dest 'NOTICE') -Raw | Should -Be 'NOTICE text'
    }

    It 'copies nothing when a notice is not the pinned file (mutation)' {
        $bad = $script:texts.Clone()
        $bad['NOTICE'] = @($script:texts['NOTICE'][0], ('0' * 64))
        { Copy-GeniexNotices -Destination (Join-Path $script:work 'notices-bad') -Texts $bad } | Should -Throw '*NOTICE*'
        Test-Path -LiteralPath (Join-Path $script:work 'notices-bad') | Should -BeFalse
    }
}
