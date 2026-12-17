#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Verdict helpers for the diagnostic probes that set an MSVC tool against its LLVM twin.
#>

Set-StrictMode -Version Latest

function Invoke-ProbeTool {
    <#
    .SYNOPSIS
        Runs one tool; returns Ok and the output path, or the exit code and the tail of what it printed.
    #>
    param([Parameter(Mandatory)][scriptblock]$Command, [Parameter(Mandatory)][string]$Output)
    $global:LASTEXITCODE = 0
    $printed = @(& $Command 2>&1)
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $Output)) { return [pscustomobject]@{ Ok = $true; Detail = $Output } }
    $tail = @($printed | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -Last 3)
    return [pscustomobject]@{ Ok = $false; Detail = "exit $LASTEXITCODE`: $($tail -join ' | ')" }
}

function Get-ToolPairVerdict {
    <#
    .SYNOPSIS
        SAME or DIFFERENT by -Fingerprint of both outputs, or which side failed: the MSVC run is the baseline.
    #>
    param([Parameter(Mandatory)][psobject]$Msvc, [Parameter(Mandatory)][psobject]$Llvm, [Parameter(Mandatory)][scriptblock]$Fingerprint)
    if (-not $Msvc.Ok) { return "MSVC-FAILS $($Msvc.Detail)" }
    if (-not $Llvm.Ok) { return "LLVM-FAILS $($Llvm.Detail)" }
    if ((& $Fingerprint $Msvc.Detail) -cne (& $Fingerprint $Llvm.Detail)) { return 'DIFFERENT' }
    return 'SAME'
}

function Format-VerdictSummary {
    <#
    .SYNOPSIS
        One summary line: the group, the file count and how many files got each verdict word.
    #>
    param([Parameter(Mandatory)][string]$Tag, [Parameter(Mandatory)][string]$Group, [AllowEmptyCollection()][string[]]$Verdict = @())
    $counts = @($Verdict | ForEach-Object { ($_ -split ' ')[0] } | Group-Object | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Count)" })
    return "$Tag $Group files=$($Verdict.Count) $($counts -join ' ')".TrimEnd()
}

Export-ModuleMember -Function Invoke-ProbeTool, Get-ToolPairVerdict, Format-VerdictSummary
