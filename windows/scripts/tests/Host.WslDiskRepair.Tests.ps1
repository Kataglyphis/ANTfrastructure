#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:repairScript = 'windows/scripts/host/Repair-WslDisk.ps1'

Describe 'Repair-WslDisk builds one fixed defrag command' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Assert-VhdxPath', 'Get-DefragArgument'))

    It 'defragments the one file on its own drive' {
        Assert-Equal 'D: /D /H /U /V /File "D:\wsl\{a}\ext4.vhdx"' (Get-DefragArgument -Path 'D:\wsl\{a}\ext4.vhdx')
    }

    It 'accepts a plain local vhdx path' {
        Assert-VhdxPath -Path 'C:\Users\me\AppData\Local\wsl\{a}\ext4.vhdx'
    }

    foreach ($bad in 'C:\wsl\x.vhdx" /X "C:\y.vhdx', '\\server\share\ext4.vhdx', 'C:\wsl\*.vhdx', 'C:\wsl\..\ext4.vhdx', 'C:\wsl\notes.txt', 'ext4.vhdx') {
        It "refuses $bad" {
            Assert-Throws { Assert-VhdxPath -Path $bad } -MessagePattern 'Not a plain local'
        }
    }
}

Describe 'Repair-WslDisk never stops a busy WSL' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Test-WslBusy', 'Invoke-WslDiskRepair', 'Get-VhdxVerdict'))
    $busyCases = @(
        @{ Name = 'a match is busy'; Running = "U`0b`0"; Rc = 0; Busy = $true },
        @{ Name = 'no match is idle'; Running = 'Ubuntu'; Rc = 1; Busy = $false },
        @{ Name = 'a probe that cannot answer is busy'; Running = 'Ubuntu'; Rc = 255; Busy = $true },
        @{ Name = 'a stopped WSL is idle'; Running = "`0"; Rc = 0; Busy = $false }
    )
    foreach ($case in $busyCases) {
        It $case.Name {
            $answer = Test-WslBusy -Running { $case.Running } -Probe { $global:LASTEXITCODE = $case.Rc }
            Assert-Equal $case.Busy $answer
        }
    }

    It 'refuses before the shutdown, and shuts down before the defrag starts' {
        $script:steps = @(); $script:busy = $true; $script:PieceLimit = 10; $script:pieces = 5
        $task = [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Run -Value { param($x) $script:steps += 'defrag' } -PassThru
        function Get-DefragTask { param($Path) $task }
        function Test-WslBusy { $script:busy }
        function Show-VhdxPieces { param($Label, $Path) $script:pieces }
        function Wait-DefragTask { param($Task, $Deadline) }
        function Start-Sleep { param($Seconds) }
        function wsl.exe { $script:steps += "wsl $args"; $global:LASTEXITCODE = 0 }
        Assert-Throws { Invoke-WslDiskRepair -Path 'C:\a.vhdx' -TimeoutMinutes 1 } -MessagePattern 'Nothing was stopped'
        Assert-Equal 0 $script:steps.Count
        $script:busy = $false
        Invoke-WslDiskRepair -Path 'C:\a.vhdx' -TimeoutMinutes 1
        Assert-Equal 'wsl --shutdown|defrag' ($script:steps -join '|')
        $script:pieces = 10
        Assert-Throws { Invoke-WslDiskRepair -Path 'C:\a.vhdx' -TimeoutMinutes 1 } -MessagePattern 'Still 10 pieces'
    }
}

Describe 'Repair-WslDisk reads the installed task and its result' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Get-DefragArgument', 'Get-DefragTask', 'Wait-DefragTask'))
    $script:TaskFolder = '\x'; $script:TaskName = 'y'
    function Connect-DelegatedMaintenanceScheduler { }
    function Test-DelegatedMaintenanceTaskActive { param($Task) $Task.Active }

    It 'names the missing installation' {
        function Get-DelegatedMaintenanceFolder { param($Service, $Path) }
        Assert-Throws { Get-DefragTask -Path 'C:\a.vhdx' } -MessagePattern 'once with -Install'
    }

    It 'refuses a task installed for another disk' {
        $action = [pscustomobject]@{ Arguments = Get-DefragArgument -Path 'C:\b.vhdx' }
        $actions = [pscustomobject]@{ A = $action } | Add-Member -MemberType ScriptMethod -Name Item -Value { param($i) $this.A } -PassThru
        $found = [pscustomobject]@{ Definition = [pscustomobject]@{ Actions = $actions } }
        $folder = [pscustomobject]@{ T = $found } | Add-Member -MemberType ScriptMethod -Name GetTask -Value { param($n) $this.T } -PassThru
        function Get-DelegatedMaintenanceFolder { param($Service, $Path) $folder }
        Assert-Throws { Get-DefragTask -Path 'C:\a.vhdx' } -MessagePattern 'names another disk'
        Assert-True ($null -ne (Get-DefragTask -Path 'C:\b.vhdx'))
    }

    It 'fails on a red defrag and on the deadline' {
        Wait-DefragTask -Task ([pscustomobject]@{ Active = $false; LastTaskResult = 0 }) -Deadline (Get-Date).AddMinutes(1)
        Assert-Throws { Wait-DefragTask -Task ([pscustomobject]@{ Active = $false; LastTaskResult = 5 }) -Deadline (Get-Date).AddMinutes(1) } -MessagePattern 'failed with 0x00000005'
        Assert-Throws { Wait-DefragTask -Task ([pscustomobject]@{ Active = $true; LastTaskResult = 0 }) -Deadline (Get-Date).AddMinutes(-1) } -MessagePattern 'still runs after the timeout'
    }
}
