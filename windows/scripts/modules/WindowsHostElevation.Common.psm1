#requires -Version 5.1
# No pwsh-7 version directive and no pwsh-7 syntax: Compact-WslDisk.ps1 imports this under Windows PowerShell 5.1.
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The elevation guard and the allocated-size probe of the host scripts, for pwsh 7 and Windows PowerShell 5.1 alike.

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

function Get-FileAllocatedBytes {
    <# .SYNOPSIS The bytes a file holds on disk; less than its length once a sparse file has holes. #>
    param([Parameter(Mandatory)][string]$Path)
    if (-not ('HostDisk.NativeFile' -as [type])) {
        Add-Type -Namespace HostDisk -Name NativeFile -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern uint GetCompressedFileSizeW(string lpFileName, out uint lpFileSizeHigh);
'@
    }
    $high = [uint32]0
    $low = [HostDisk.NativeFile]::GetCompressedFileSizeW($Path, [ref]$high)
    if ($low -eq [uint32]::MaxValue -and [Runtime.InteropServices.Marshal]::GetLastWin32Error() -ne 0) {
        throw "Cannot read the allocated size of $Path."
    }
    return [long]$high * 4294967296L + [long]$low
}

Export-ModuleMember -Function Assert-HostAdministrator, Get-FileAllocatedBytes
