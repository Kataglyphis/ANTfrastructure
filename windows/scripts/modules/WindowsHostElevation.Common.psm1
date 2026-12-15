#requires -Version 5.1
# No pwsh-7 version directive and no pwsh-7 syntax: Compact-WslDisk.ps1 imports this under Windows PowerShell 5.1.
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The elevation guard of the host scripts, for pwsh 7 and Windows PowerShell 5.1 alike.

function Assert-HostAdministrator {
    <#
    .SYNOPSIS
        Throws -Message unless the process runs in the Administrators role.
    .PARAMETER Principal
        The identity to check; defaults to the current process. Tests pass a fake.
    #>
    param(
        [Parameter(Mandatory)][string]$Message,
        $Principal = $null
    )
    if ($null -eq $Principal) {
        $Principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    }
    if (-not $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw $Message }
}

Export-ModuleMember -Function Assert-HostAdministrator
