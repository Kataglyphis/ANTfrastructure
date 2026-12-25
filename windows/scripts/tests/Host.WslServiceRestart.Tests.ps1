#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:restartScript = 'windows/scripts/host/Restart-WslService.ps1'

function New-FakeDefinition {
    param([object[]]$Actions)
    $list = [pscustomobject]@{ All = [Collections.Generic.List[object]]::new() }
    foreach ($action in $Actions) { $list.All.Add([pscustomobject]$action) }
    $list | Add-Member ScriptProperty Count { $this.All.Count }
    $list | Add-Member ScriptMethod Item { param($Index) $this.All[$Index - 1] }
    $list | Add-Member ScriptMethod Create { param($Kind) $new = [pscustomobject]@{ Path = ''; Arguments = ''; WorkingDirectory = '' }; $this.All.Add($new); $new }
    return [pscustomobject]@{ Actions = $list }
}

Describe 'Restart-WslService runs one fixed command as SYSTEM' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:restartScript -FunctionName @('Get-RestartAction', 'Set-RestartAction', 'Assert-RestartTask'))

    It 'ends and starts WSLService and nothing else' {
        $actions = @(Get-RestartAction -System 'C:\Windows\system32')
        Assert-Equal 2 $actions.Count
        Assert-Equal 'C:\Windows\system32\taskkill.exe /F /FI "SERVICES eq WSLService"' "$($actions[0].Path) $($actions[0].Arguments)"
        Assert-Equal 'C:\Windows\system32\sc.exe start WSLService' "$($actions[1].Path) $($actions[1].Arguments)"
    }

    It 'accepts the task it installs' {
        $definition = New-FakeDefinition -Actions @(@{ Path = 'x'; Arguments = 'y'; WorkingDirectory = 'z' })
        Set-RestartAction -Definition $definition
        Assert-Equal 2 $definition.Actions.Count
        Assert-RestartTask -Definition $definition
    }

    It 'refuses a task with another command or one command more' {
        $definition = New-FakeDefinition -Actions @()
        Set-RestartAction -Definition $definition
        $definition.Actions.Item(2).Arguments = 'start OtherService'
        Assert-Throws { Assert-RestartTask -Definition $definition } -MessagePattern 'another command'
        Set-RestartAction -Definition $definition
        $null = $definition.Actions.Create(0)
        Assert-Throws { Assert-RestartTask -Definition $definition } -MessagePattern 'another command'
    }
}

Describe 'Restart-WslService restarts only a service that hangs' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:restartScript -FunctionName @('Test-WslServiceAnswer', 'Test-WslServiceHung', 'Restart-HungWslService'))
    $script:runs = 0
    function Get-RestartTask { $task = [pscustomobject]@{}; $task | Add-Member ScriptMethod Run { param($Value) $script:runs++ }; $task }

    It 'takes one late answer as an answer' {
        $script:looks = 0
        Assert-Equal $false (Test-WslServiceHung -Answer { $script:looks++; $script:looks -eq 3 })
        Assert-Equal $true (Test-WslServiceHung -Answer { $false })
    }

    It 'gives a silent call up after its time limit' {
        $pwsh = (Get-Process -Id $PID).Path
        $clock = [Diagnostics.Stopwatch]::StartNew()
        Assert-Equal $false (Test-WslServiceAnswer -Seconds 1 -Command $pwsh -ArgumentList '-NoProfile', '-Command', 'Start-Sleep -Seconds 30')
        Assert-True ($clock.Elapsed.TotalSeconds -lt 15)
    }

    It 'leaves a service that answers alone' {
        $script:runs = 0
        Assert-Match 'Nothing was restarted' (Restart-HungWslService -Hung { $false } -Settle { } 6>&1 | Out-String)
        Assert-Equal 0 $script:runs
    }

    It 'restarts a hung one once and looks again' {
        $script:runs = 0
        Assert-Match 'answers again' (Restart-HungWslService -Hung { $script:runs -eq 0 } -Settle { } 6>&1 | Out-String)
        Assert-Equal 1 $script:runs
    }

    It 'fails when the restart did not help' {
        Assert-Throws { Restart-HungWslService -Hung { $true } -Settle { } 6>$null } -MessagePattern 'still does not answer'
    }
}
