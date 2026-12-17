#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Builds and crashes the clang-cl x64 fixture inside the toolchain image: the host has no MSVC toolchain.

function script:Get-ProbeCapture {
    param([string]$Text, [string]$Pattern)
    [regex]::Matches($Text, $Pattern) | ForEach-Object { $_.Groups[1].Value }
}

function script:Get-ProbeLines {
    param([string]$Text, [string]$Label)
    return (@(Get-ProbeCapture -Text $Text -Pattern "(?m)@@$Label\| (.*?)\r?$") -join "`n")
}

function script:Get-ProbeValue {
    param([string]$Text, [string]$Key)
    return Get-ProbeCapture -Text $Text -Pattern "@@$Key=(-?\w+)" | Select-Object -First 1
}

# A GitHub runner has neither buildctl nor the local toolchain image; every other Windows host must have both, or the suite fails.
if ($env:GITHUB_ACTIONS -eq 'true') {
    Write-Host '::notice::CrashDump.Native SKIPPED: it needs buildctl and the locally built bk-windows-toolchain image; run it on the build host'
} elseif ($IsWindows) { Describe 'kataglyphis_add_crash_dump on a real crash' {

    It 'records a background-thread access violation, keeps its exit code, and is inert without the variable' {
        $root = Get-RepoRoot
        $logName = 'crash-dump-fixture.log'
        & (Join-Path $root 'windows/scripts/diagnostics/Invoke-DiagnosticProbe.ps1') -ProbeScript 'Invoke-CrashDumpFixture.ps1' `
            -BaseImage 'docker.io/local/kataglyphis:bk-windows-toolchain' -LogName $logName *> $null
        $text = Get-Content -LiteralPath (Join-Path $root "logs/windows-build-logs/$logName") -Raw
        $crash = Get-ProbeLines -Text $text -Label 'crash'
        $plain = Get-ProbeLines -Text $text -Label 'plain'
        Assert-Equal '1' (Get-ProbeValue -Text $text -Key 'pdb') 'a Release link must write the PDB that names the frames'
        Assert-Equal -1073741819 ([int](Get-ProbeValue -Text $text -Key 'crash-exit')) 'the handler must not swallow the access violation'
        Assert-Match 'kataglyphis-crash: exception 0xC0000005 at crash_fixture\.exe\+0x[0-9a-f]+ on thread \d+' $crash
        Assert-Match 'kataglyphis-crash: write of 0x0' $crash
        Assert-Match 'kataglyphis-crash:   #00 crash_fixture\.exe\+0x[0-9a-f]+' $crash
        Assert-Equal 1 ([int](Get-ProbeValue -Text $text -Key 'dumps')) 'one minidump per crashed process'
        Assert-Equal 'MDMP' (Get-ProbeValue -Text $text -Key 'dump-magic')
        Assert-Match 'kataglyphis-crash: minidump [^\r\n]*crash_fixture\.exe\.[^\r\n]*\.dmp' $crash 'stderr names the dump it wrote'
        Assert-Equal -1073741819 ([int](Get-ProbeValue -Text $text -Key 'plain-exit')) 'the plain run keeps the exit code too'
        Assert-False ($plain -match 'kataglyphis-crash') 'without the variable the handler stays out of the way'
        Assert-Equal 1 ([int](Get-ProbeValue -Text $text -Key 'dumps-after-plain')) 'no second dump without the variable'
    }
} }
