#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: a real HTTP request; the header is read off the WebClient the helper builds.
$script:sharedModule = Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsScripts.Shared.psm1') -DisableNameChecking -Force -PassThru -ErrorAction Stop

Describe 'Invoke-DownloadWithRetry -UserAgent' {
    It 'sends the browser user agent by default and the caller''s when given, beside the extra headers' {
        foreach ($agent in 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', 'kataglyphis-build') {
            $wc = & $script:sharedModule { param($ua) New-DownloadWebClient -UserAgent $ua -Headers @{ 'X-Probe' = '1' } } $agent
            try {
                Assert-Equal $agent $wc.Headers['User-Agent'] "the WebClient carries '$agent'"
                Assert-Equal '1' $wc.Headers['X-Probe'] 'the extra headers ride along'
            } finally { $wc.Dispose() }
        }
        $command = Get-Command Invoke-DownloadWithRetry -Module WindowsScripts.Shared
        $userAgent = $command.ScriptBlock.Ast.Body.ParamBlock.Parameters.Where({ $_.Name.VariablePath.UserPath -eq 'UserAgent' })
        Assert-Equal 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' $userAgent[0].DefaultValue.Value 'the default stays the browser one'
        Assert-Match 'New-DownloadWebClient -UserAgent \$UserAgent -Headers \$Headers' $command.Definition 'every attempt builds its client from -UserAgent'
    }

    It 'refuses an empty user agent before any download' {
        $dir = New-TestDir -Prefix 'download-ua-'
        try {
            $dest = Join-Path $dir 'out.zip'
            Assert-Throws { Invoke-DownloadWithRetry -Url 'https://example.invalid/x.zip' -DestinationPath $dest -UserAgent '' -MaxAttempts 1 -InitialDelaySeconds 0 } -MessagePattern 'UserAgent'
            Assert-False (Test-Path $dest) 'nothing was written'
        } finally { Remove-TestDir -Path $dir }
    }
}
