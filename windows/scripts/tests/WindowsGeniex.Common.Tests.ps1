#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The GenieX pins and the verified install steps, offline: no release is downloaded and no setup is run (CON301).

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'WindowsGeniex.Common.psm1') -Force
    $script:pinsPath = (Resolve-Path (Join-Path $PSScriptRoot '..' '..' '..' 'linux' 'scripts' '01-core' 'versions.env')).Path
    $script:work = Join-Path ([IO.Path]::GetTempPath()) ('geniex-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $script:work | Out-Null
    # A pins file whose GenieX block is the real one, with one line replaced by $Replace (key=value).
    function script:New-PinsFile([string]$Name, [hashtable]$Replace) {
        $lines = Get-Content -LiteralPath $script:pinsPath
        $out = foreach ($line in $lines) {
            $key = ($line -split '=', 2)[0]
            if ($Replace.ContainsKey($key)) { "$key=$($Replace[$key])" } else { $line }
        }
        $path = Join-Path $script:work "$Name.env"
        Set-Content -LiteralPath $path -Value $out
        return $path
    }
}

AfterAll {
    Remove-Item -LiteralPath $script:work -Recurse -Force -ErrorAction SilentlyContinue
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
            Should -Throw '*SHA-256*'
        Test-Path -LiteralPath (Join-Path $script:work 'dest') | Should -BeFalse
    }
}

Describe 'Copy-GeniexNotices' {
    BeforeAll {
        $script:license = Join-Path $script:work 'LICENSE.fixture'
        $script:notice = Join-Path $script:work 'NOTICE.fixture'
        Set-Content -LiteralPath $script:license -Value 'licence text' -NoNewline
        Set-Content -LiteralPath $script:notice -Value 'notice text' -NoNewline
        $script:licenseSha = (Get-FileHash -Algorithm SHA256 -LiteralPath $script:license).Hash.ToLowerInvariant()
        $script:noticeSha = (Get-FileHash -Algorithm SHA256 -LiteralPath $script:notice).Hash.ToLowerInvariant()
    }

    It 'copies LICENSE and NOTICE once both match their pins' {
        $dest = Join-Path $script:work 'notices-good'
        Copy-GeniexNotices -Destination $dest -License $script:license -LicenseSha256 $script:licenseSha -Notice $script:notice -NoticeSha256 $script:noticeSha
        Get-Content -LiteralPath (Join-Path $dest 'LICENSE') -Raw | Should -Be 'licence text'
        Get-Content -LiteralPath (Join-Path $dest 'NOTICE') -Raw | Should -Be 'notice text'
    }

    It 'copies nothing when a notice is not the pinned file (mutation)' {
        $dest = Join-Path $script:work 'notices-bad'
        { Copy-GeniexNotices -Destination $dest -License $script:license -LicenseSha256 $script:licenseSha -Notice $script:notice -NoticeSha256 ('0' * 64) } |
            Should -Throw '*NOTICE*'
        Test-Path -LiteralPath $dest | Should -BeFalse
    }
}
