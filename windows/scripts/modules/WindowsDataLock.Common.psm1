#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Reads a data lock where neither Bash nor the fetcher's Python is at hand; see docs/data-repositories.md § Names from the lock

Set-StrictMode -Version Latest

# Every name the lock pins; throws at the first row that linux/scripts/lib/fetch-data-lock.py refuses too.
function Read-DataLockName {
    param([string]$Lock)
    $names = [System.Collections.Generic.List[string]]::new()
    $number = 0
    foreach ($line in [IO.File]::ReadAllLines((Convert-Path -LiteralPath $Lock -ErrorAction Stop))) {
        $number++
        if ($line -match '^\s*(#|$)') { continue }
        $fields = @(-split $line)
        $problem = if ($fields.Count -ne 3) { "expected 'sha256 file url', got '$line'" }
        elseif ($fields[0] -notmatch '^[0-9a-f]{64}$') { "'$($fields[0])' is no sha256" }
        elseif ($fields[1] -match '[\\/:]|^\.\.?$') { "'$($fields[1])' is not a plain file name" }
        elseif ($names.Contains($fields[1])) { "a second line for $($fields[1])" }
        if ($problem) { throw "${Lock}:${number}: $problem" }
        $names.Add($fields[1])
    }
    if ($names.Count -eq 0) { throw "$Lock pins no file" }
    return $names.ToArray()
}

<#
.SYNOPSIS
    The file names that a data lock pins, in the lock's order; with -Suffix only the one that ends in it.
.PARAMETER Suffix
    The ending, such as .onnx; case counts. No match throws, and so do several without -First.
.PARAMETER First
    Takes the first of several matches.
.PARAMETER Companion
    Endings of the files that belong to the match, such as .LICENSE. They follow it in this order, and the lock must pin each.
#>
function Get-DataLockFile {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Lock, [string]$Suffix = '', [switch]$First, [string[]]$Companion = @())

    $names = @(Read-DataLockName -Lock $Lock)
    if (-not $Suffix) {
        if ($First -or $Companion) { throw '-First and -Companion need -Suffix' }
        return $names
    }
    $found = @($names | Where-Object { $_.EndsWith($Suffix, [StringComparison]::Ordinal) })
    if ($found.Count -eq 0 -or ($found.Count -gt 1 -and -not $First)) { throw "$Lock pins $($found.Count) file(s) ending in $Suffix, not one" }
    $stem = $found[0].Substring(0, $found[0].Length - $Suffix.Length)
    $wanted = @($found[0]) + @($Companion | ForEach-Object { $stem + $_ })
    $absent = @($wanted | Where-Object { $_ -cnotin $names })
    if ($absent.Count -gt 0) { throw "$Lock pins $($found[0]) without $($absent -join ', ')" }
    return $wanted
}

Export-ModuleMember -Function Get-DataLockFile
