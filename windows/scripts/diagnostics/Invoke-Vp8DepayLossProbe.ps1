#requires -Version 7.0
<#
.SYNOPSIS
    Thin wrapper: VP8 RTP loss lab, Rust rtpvp8depay2 against the C rtpvp8depay, on the image under test (BACKLOG CON241).
    Machinery lives in Invoke-DiagnosticProbe.ps1 — edit THERE.
#>
[CmdletBinding()]
param(
    [string]$BaseImage = 'local/kataglyphis:bk-winamd64',
    [string]$BuildCtl = ''
)

$ErrorActionPreference = 'Stop'

& (Join-Path $PSScriptRoot 'Invoke-DiagnosticProbe.ps1') `
    -ProbeScript 'Test-Vp8DepayLoss.ps1' `
    -BaseImage $BaseImage `
    -VerdictPattern '\[diag\]' `
    -LogName 'vp8-depay-loss.log' `
    -BuildCtl $BuildCtl
