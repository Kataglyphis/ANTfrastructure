#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Set-StrictMode -Version Latest

<#
.SYNOPSIS
    The KEY=value lines of a rocm-lane ROCM-FEATURES.txt marker as a hashtable; $null when the file is absent.
#>
function Read-RocmFeatureMarker {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $features = @{}
    # A line parse, not ConvertFrom-StringData, because that one reads a backslash in a path value as an escape.
    switch -Regex ([System.IO.File]::ReadAllLines($Path)) {
        '^\s*([A-Z][A-Z0-9_]*)=\s*(.*?)\s*$' { $features[$Matches[1]] = $Matches[2] }
    }
    return $features
}

Export-ModuleMember -Function Read-RocmFeatureMarker
