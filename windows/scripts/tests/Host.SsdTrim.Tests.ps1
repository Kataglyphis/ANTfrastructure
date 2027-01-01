#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:trimScript = 'windows/scripts/host/Update-SsdTrim.ps1'

function New-FakeTask {
    param([int]$Result = 0, [datetime]$Last = [datetime]'2027-01-02T03:04:00', [string]$Arguments = 'C: /L /U /V')
    $actions = [pscustomobject]@{ First = [pscustomobject]@{ Arguments = $Arguments } }
    $actions | Add-Member ScriptMethod Item { param($Index) $null = $Index; $this.First }
    $task = [pscustomobject]@{ LastTaskResult = $Result; LastRunTime = $Last; Runs = 0; Stops = 0; Definition = [pscustomobject]@{ Actions = $actions } }
    $task | Add-Member ScriptMethod Run { param($Value) $null = $Value; $this.Runs++ }
    $task | Add-Member ScriptMethod Stop { param($Flags) $null = $Flags; $this.Stops++ }
    return $task
}

Describe 'Update-SsdTrim only tells the SSD its free blocks' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:trimScript -FunctionName @('Get-RetrimArgument', 'Get-RetrimTask', 'Get-RetrimReport', 'Invoke-Retrim'))
    $script:TaskName = 'RetrimSystemDrive'
    $script:found = $null
    function Get-WslHostTask { param($Name) if ($Name -ceq 'RetrimSystemDrive') { $script:found } }

    It 're-trims and never defragments' {
        Assert-Equal 'C: /L /U /V' (Get-RetrimArgument -Drive 'C:')
    }

    It 'refuses a task that runs another command' {
        $script:found = New-FakeTask -Arguments (Get-RetrimArgument)
        Assert-Equal 0 (Get-RetrimTask).LastTaskResult
        $script:found = New-FakeTask -Arguments 'C: /D'
        Assert-Throws { Get-RetrimTask } -MessagePattern 'another command'
    }

    It 'says when it last ran and how that ended' {
        Assert-Equal 'The last re-TRIM, 2027-01-02 03:04, succeeded.' (Get-RetrimReport -Task (New-FakeTask))
        Assert-Match 'failed with 0x00041306' (Get-RetrimReport -Task (New-FakeTask -Result 267014))
        Assert-Match 'never run' (Get-RetrimReport -Task (New-FakeTask -Last ([datetime]'1999-11-30')))
    }

    It 'starts the task once and waits until it is done' {
        $task = New-FakeTask
        $script:looks = 0
        Assert-Match 'free blocks again' (Invoke-Retrim -Task $task -Deadline (Get-Date).AddMinutes(1) -Active { $script:looks++; $script:looks -lt 3 } -Sleep { } 6>&1 | Out-String)
        Assert-Equal '1 3 0' "$($task.Runs) $script:looks $($task.Stops)"
    }

    It 'fails when the task failed' {
        Assert-Throws { Invoke-Retrim -Task (New-FakeTask -Result 5) -Deadline (Get-Date).AddMinutes(1) -Active { $false } -Sleep { } } -MessagePattern 'failed with 0x00000005'
    }

    It 'stops the task at the time budget' {
        $task = New-FakeTask
        Assert-Throws { Invoke-Retrim -Task $task -Deadline (Get-Date).AddMinutes(-1) -Active { $true } -Sleep { } } -MessagePattern 'time budget'
        Assert-Equal 1 $task.Stops
    }
}
