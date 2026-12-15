#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Set-StrictMode -Version Latest

<#
.SYNOPSIS
    The files of a folder whose contents are the list, in name order; throws "<Owner>: no <Filter> in <Dir>" when there is none.
#>
function Get-FolderListFile {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Filter, [Parameter(Mandatory)][string]$Owner)
    $files = @(Get-ChildItem -LiteralPath $Dir -Filter $Filter -File | Sort-Object Name)
    # git keeps no empty folder, so an empty list means the list never shipped.
    if ($files.Count -eq 0) { throw "${Owner}: no $Filter in $Dir" }
    return $files
}

Export-ModuleMember -Function Get-FolderListFile
