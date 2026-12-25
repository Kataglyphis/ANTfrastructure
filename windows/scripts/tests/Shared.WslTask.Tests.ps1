#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsWslTask.Common.psm1') -Force

Describe 'WindowsWslTask finds the installed task by its exact name' {
    function New-FakeScheduler {
        param([string[]]$Names)
        $folder = [pscustomobject]@{ Names = $Names; Path = '\ANTfrastructureWslDisk' }
        $folder | Add-Member ScriptMethod GetTasks { param($Flags) $this.Names | ForEach-Object { [pscustomobject]@{ Name = $_ } } }
        $service = [pscustomobject]@{ Folder = $folder }
        $service | Add-Member ScriptMethod GetFolder { param($Path) $this.Folder }
        return $service
    }

    It 'returns the one that was asked for' {
        Assert-Equal 'B' (Get-WslHostTask -Name 'B' -Service (New-FakeScheduler -Names 'A', 'B')).Name
    }

    It 'says how to install a missing one' {
        Assert-Throws { Get-WslHostTask -Name 'C' -Service (New-FakeScheduler -Names 'A', 'B') } -MessagePattern 'task C is missing: run this script once with -Install'
    }
}
