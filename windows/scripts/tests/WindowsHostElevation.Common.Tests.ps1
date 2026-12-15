#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Describe 'WindowsHostElevation.Common: the host elevation guard' {
    Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostElevation.Common.psm1') -Force
    function New-FakePrincipal {
        param([bool]$Admin)
        $fake = [pscustomobject]@{ Admin = $Admin; Asked = $null }
        $fake | Add-Member -MemberType ScriptMethod -Name IsInRole -Value { param($Role) $this.Asked = $Role; return $this.Admin }
        return $fake
    }

    It 'passes an Administrator and asks for the Administrators role' {
        $principal = New-FakePrincipal -Admin $true
        Assert-HostAdministrator -Message 'not admin' -Principal $principal
        Assert-Equal ([Security.Principal.WindowsBuiltInRole]::Administrator) $principal.Asked
    }

    It 'throws the caller''s message for anyone else' {
        Assert-Throws { Assert-HostAdministrator -Message 'Administrator rights are required.' -Principal (New-FakePrincipal -Admin $false) } -MessagePattern '^Administrator rights are required\.$'
    }

    It 'is the one elevation check of both host scripts' {
        foreach ($rel in 'windows/scripts/host/Clear-DiskSpace.ps1', 'windows/scripts/host/Compact-WslDisk.ps1') {
            $text = Get-Content -LiteralPath (Join-Path (Get-RepoRoot) $rel) -Raw
            Assert-Match 'modules\\WindowsHostElevation\.Common\.psm1' $text "$rel imports the guard"
            Assert-Match 'Assert-HostAdministrator -Message' $text "$rel calls the guard"
            Assert-True ($text -notmatch 'WindowsBuiltInRole') "$rel checks the role itself again"
        }
    }

    Remove-Module WindowsHostElevation.Common -ErrorAction SilentlyContinue
}
