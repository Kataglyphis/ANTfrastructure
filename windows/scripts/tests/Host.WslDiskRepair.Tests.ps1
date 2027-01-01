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

Describe 'Repair-WslDisk knows a rewrite that was cut short' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Assert-VhdxReady'))
    function Assert-VhdxPath { param($Path) }
    $script:moving = $false
    function Test-FileMoveOpen { param($Path) $script:moving -and $Path -like '*.rewriting' }
    $script:readyDisk = Join-Path ([IO.Path]::GetTempPath()) "ready-$PID.vhdx"

    It 'lets only the modes that can finish it go on' {
        Assert-Throws { Assert-VhdxReady -Path $script:readyDisk -Mode Report } -MessagePattern 'Not found'
        [IO.File]::WriteAllText("$($script:readyDisk).rewriting", 'x')
        try {
            foreach ($mode in 'Rewrite', 'Maintain', 'Renew') { Assert-VhdxReady -Path $script:readyDisk -Mode $mode }
            foreach ($mode in 'Report', 'Compact', 'Watch', 'Table') { Assert-Throws { Assert-VhdxReady -Path $script:readyDisk -Mode $mode } -MessagePattern 'cut short' }
            $script:moving = $true
            Assert-VhdxReady -Path $script:readyDisk -Mode Renew
            foreach ($mode in 'Rewrite', 'Maintain', 'Report') { Assert-Throws { Assert-VhdxReady -Path $script:readyDisk -Mode $mode } -MessagePattern 'run -Renew again' }
        } finally { [IO.File]::Delete("$($script:readyDisk).rewriting") }
    }
}

Describe 'Repair-WslDisk grades the piece list, not the number of pieces' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Get-VhdxListPercent', 'Get-VhdxVerdict', 'Compress-VhdxList'))
    $script:ListLimit = 0x40000; $script:ListWarnPercent = 75

    It 'reads the first hex number, whatever the language of the label' {
        function fsutil.exe { $global:LASTEXITCODE = 0; 'Optimierung : Keine', 'Attributliste : 262144 (0x40000)', 'Verwendet : 5659584 (0x565bc0)' }
        Assert-Equal 100 (Get-VhdxListPercent -Path 'C:\a.vhdx')
        function fsutil.exe { $global:LASTEXITCODE = 0; 'Attribute list size : 164448 (0x28260)' }
        Assert-Equal 63 (Get-VhdxListPercent -Path 'C:\a.vhdx')
    }

    It 'fails on output it cannot read' {
        function fsutil.exe { $global:LASTEXITCODE = 0; 'no number' }
        Assert-Throws { Get-VhdxListPercent -Path 'C:\a.vhdx' } -MessagePattern 'cannot read the piece list'
        function fsutil.exe { $global:LASTEXITCODE = 1; 'x (0x10)' }
        Assert-Throws { Get-VhdxListPercent -Path 'C:\a.vhdx' } -MessagePattern 'cannot read the piece list'
        Assert-Throws { Compress-VhdxList -Path 'C:\a.vhdx' } -MessagePattern 'cannot compact the piece list'
    }

    It 'goes on when Windows still counts an older compaction as running, and only then' {
        function fsutil.exe { $global:LASTEXITCODE = 1; 'Fehler 809: Die Dateimetadatenoptimierung wird bereits verarbeitet.' }
        Assert-Match 'older compaction' (Compress-VhdxList -Path 'C:\a.vhdx' 6>&1)
        function fsutil.exe { $global:LASTEXITCODE = 1; 'Error 5: C:\809: access denied' }
        Assert-Throws { Compress-VhdxList -Path 'C:\a.vhdx' } -MessagePattern 'cannot compact the piece list'
    }

    It 'asks for a repair from three quarters on' {
        Assert-Equal 'ok' (Get-VhdxVerdict -ListPercent 74)
        Assert-Equal 'repair' (Get-VhdxVerdict -ListPercent 75)
    }
}

Describe 'Repair-WslDisk watches the list beside a build' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Watch-VhdxList', 'Compress-FullVhdxList', 'Get-VhdxVerdict', 'Invoke-SingleWatch', 'Start-DetachedWatch'))
    $script:ListWarnPercent = 75
    function Get-VhdxListPercent { param($Path) $script:percent }
    function Compress-VhdxList { param($Path) $script:compactions++; $script:percent = 60 }
    function Show-VhdxList { param($Label, $Path) }

    It 'compacts each time the list fills up, and only then' {
        $script:compactions = 0; $script:percent = 60; $script:looks = 0
        $grow = { $script:looks++; if ($script:looks -in 2, 4) { $script:percent = 80 } }
        Watch-VhdxList -Path 'C:\a.vhdx' -Busy { $script:looks -lt 6 } -Sleep $grow -IdleLooks 1
        Assert-Equal 2 $script:compactions
    }

    It 'outlasts the pause between two stages' {
        $script:percent = 60; $script:looks = 0
        $busy = { $script:looks++; $script:looks -notin 2, 3, 5, 6, 7 }
        Watch-VhdxList -Path 'C:\a.vhdx' -Busy $busy -Sleep { if ($script:looks -gt 20) { throw 'endless' } } -IdleLooks 3
        Assert-Equal 7 $script:looks
    }

    It 'starts apart from the build that asked for it, and names its log' {
        Set-Item -Path function:local:Start-Process -Value { param($FilePath, $WindowStyle, $WorkingDirectory, $ArgumentList) $script:started = $ArgumentList -join ' '; $script:style = $WindowStyle }
        $logs = Join-Path ([IO.Path]::GetTempPath()) "wsl-watch-$PID"
        try { $said = Start-DetachedWatch -ScriptPath '\\wsl.localhost\U\it''s my hub\R.ps1' -Path 'C:\my wsl\ext4.vhdx' -LogDir $logs 6>&1 } finally { [IO.Directory]::Delete($logs) }
        # The fake takes no redirect parameter: with one, the child would hold a WSL caller's pipes until it ends.
        Assert-Match "-Command `"& '\\\\wsl.localhost\\U\\it''s my hub\\R.ps1' -Watch -VhdxPath 'C:\\my wsl\\ext4.vhdx' \*> '(?<log>.+)'`"`$" $script:started
        $script:log = [regex]::Match($script:started, "\*> '(?<log>.+)'").Groups['log'].Value
        Assert-Equal 'Hidden' $script:style
        Assert-True ("$said".EndsWith($script:log)) 'the caller learns where the log is'
    }

    It 'runs once at a time, and again after the first one ended' {
        $name = "Local\KataWslDiskWatchTest$PID"
        $script:watched = 0
        # A mutex belongs to its thread, so the other watch needs one of its own.
        $other = Start-ThreadJob { $m = [Threading.Mutex]::new($true, $using:name); 'held'; Start-Sleep -Seconds 60; $m.Dispose() }
        while (-not (Receive-Job $other -Keep)) { Start-Sleep -Milliseconds 50 }
        try { $said = Invoke-SingleWatch -Name $name -Watch { $script:watched++ } 6>&1 } finally { Remove-Job $other -Force }
        Assert-Equal 0 $script:watched
        Assert-Match 'already runs' "$said"
        # The mutex is free only once the stopped job's thread is gone, and a loaded machine takes a moment for that.
        $clock = [Diagnostics.Stopwatch]::StartNew()
        do { Invoke-SingleWatch -Name $name -Watch { $script:watched++ }; Start-Sleep -Milliseconds 50 } until ($script:watched -or $clock.Elapsed.TotalSeconds -gt 30)
        Invoke-SingleWatch -Name $name -Watch { $script:watched++ }
        Assert-Equal 2 $script:watched
    }
}

Describe 'Repair-WslDisk never stops a busy WSL' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Test-WslBusy', 'Stop-IdleWsl', 'Invoke-WslDiskRepair', 'Get-VhdxVerdict'))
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

    It 'refuses before the shutdown, then compacts before the defrag starts' {
        $script:steps = @(); $script:busy = $true; $script:active = $false; $script:percent = 60; $script:ListWarnPercent = 75
        $task = [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Run -Value { param($x) $script:steps += 'defrag' } -PassThru
        function Get-DefragTask { param($Path) $task }
        function Test-WslBusy { $script:busy }
        function Test-DelegatedMaintenanceTaskActive { param($Task) $script:active }
        function Show-VhdxList { param($Label, $Path) }
        function Get-VhdxListPercent { param($Path) $script:percent }
        function Compress-VhdxList { param($Path) $script:steps += 'compact' }
        function Wait-DefragTask { param($Task, $Path, $Deadline) }
        function wsl.exe { $script:steps += "wsl $args"; $global:LASTEXITCODE = 0 }
        Assert-Throws { Invoke-WslDiskRepair -Path 'C:\a.vhdx' -BudgetMinutes 1 -Settle { } } -MessagePattern 'Nothing was stopped'
        Assert-Equal 0 $script:steps.Count
        $script:busy = $false
        Invoke-WslDiskRepair -Path 'C:\a.vhdx' -BudgetMinutes 1 -Settle { }
        Assert-Equal 'wsl --shutdown|compact|defrag|compact' ($script:steps -join '|')
        $script:steps = @(); $script:active = $true
        Invoke-WslDiskRepair -Path 'C:\a.vhdx' -BudgetMinutes 1 -Settle { }
        Assert-Equal 'wsl --shutdown|compact|compact' ($script:steps -join '|')
        $script:percent = 80
        Assert-Throws { Invoke-WslDiskRepair -Path 'C:\a.vhdx' -BudgetMinutes 1 -Settle { } } -MessagePattern 'still too full'
    }
}

Describe 'Repair-WslDisk reads the installed task and its result' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Get-DefragArgument', 'Get-DefragTask', 'Get-VhdxVerdict', 'Compress-FullVhdxList', 'Wait-DefragTask'))
    $script:TaskName = 'y'
    function Test-DelegatedMaintenanceTaskActive { param($Task) $Task.Active }

    It 'refuses a task installed for another disk' {
        $action = [pscustomobject]@{ Arguments = Get-DefragArgument -Path 'C:\b.vhdx' }
        $actions = [pscustomobject]@{ A = $action } | Add-Member -MemberType ScriptMethod -Name Item -Value { param($i) $this.A } -PassThru
        $found = [pscustomobject]@{ Definition = [pscustomobject]@{ Actions = $actions } }
        function Get-WslHostTask { param($Name) if ($Name -ceq 'y') { $found } }
        Assert-Throws { Get-DefragTask -Path 'C:\a.vhdx' } -MessagePattern 'names another disk'
        Assert-True ($null -ne (Get-DefragTask -Path 'C:\b.vhdx'))
    }

    It 'fails on a red defrag' {
        Wait-DefragTask -Task ([pscustomobject]@{ Active = $false; LastTaskResult = 0 }) -Path 'C:\a.vhdx' -Deadline (Get-Date).AddMinutes(1)
        Assert-Throws { Wait-DefragTask -Task ([pscustomobject]@{ Active = $false; LastTaskResult = 5 }) -Path 'C:\a.vhdx' -Deadline (Get-Date).AddMinutes(1) } -MessagePattern 'failed with 0x00000005'
    }

    It 'compacts a list that fills up, and stops the defrag at the end of the budget' {
        $script:ListWarnPercent = 75; $script:percent = 80; $script:compactions = 0; $script:stops = 0
        function Get-VhdxListPercent { param($Path) $script:percent }
        function Compress-VhdxList { param($Path) $script:compactions++; $script:percent = 60 }
        $nap = { $script:naps++; if ($script:naps -ge 3) { $script:deadlineTask.Active = $false } }
        $script:naps = 0
        $script:deadlineTask = [pscustomobject]@{ Active = $true; LastTaskResult = 0 } | Add-Member -MemberType ScriptMethod -Name Stop -Value { param($x) $script:stops++ } -PassThru
        Wait-DefragTask -Task $script:deadlineTask -Path 'C:\a.vhdx' -Deadline (Get-Date).AddMinutes(1) -Sleep $nap
        Assert-Equal 1 $script:compactions
        Assert-Equal 0 $script:stops
        $script:deadlineTask.Active = $true
        Wait-DefragTask -Task $script:deadlineTask -Path 'C:\a.vhdx' -Deadline (Get-Date).AddMinutes(-1)
        Assert-Equal 1 $script:stops
    }
}

Describe 'Repair-WslDisk rewrites the disk under a name WSL cannot attach' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Stop-IdleWsl', 'Use-HeldDisk', 'Invoke-WslDiskRewrite', 'Invoke-WslDiskRenewal', 'Move-ReleasedFile'))
    $script:rewriteDisk = Join-Path ([IO.Path]::GetTempPath()) "rewrite-$PID.vhdx"
    function Reset-RewriteDisk {
        foreach ($name in $script:rewriteDisk, "$($script:rewriteDisk).rewriting") { [IO.File]::Delete($name) }
        [IO.File]::WriteAllText($script:rewriteDisk, 'data')
        $script:steps = @(); $script:busy = $false; $script:open = $false; $script:moving = $false; $script:percent = 40; $script:fail = ''
    }
    function Test-WslBusy { $script:busy }
    function wsl.exe { $script:steps += "wsl $args"; $global:LASTEXITCODE = 0 }
    function Get-VhdxListPercent { param($Path) $script:percent }
    function Test-FileRegionOpen { param($Path) $script:open }
    function Test-FileMoveOpen { param($Path) $script:moving }
    function Restore-FileRegion { param($Path) $script:steps += "restore $(Split-Path $Path -Leaf)" }
    function Move-FileToFresh { param($Path) $script:steps += "move $(Split-Path $Path -Leaf) $(Test-Path -LiteralPath $script:rewriteDisk)"; if ($script:fail) { throw $script:fail } }
    function Compress-VhdxList { param($Path) $script:steps += "compact $(Split-Path $Path -Leaf)" }
    function Show-VhdxList { param($Label, $Path) }
    function Invoke-FileRewrite {
        param($Path, $Enough, $Deadline)
        $script:steps += "rewrite $(Split-Path $Path -Leaf) $(Test-Path -LiteralPath $script:rewriteDisk)"
        $script:enough = & $Enough 6>$null
        if ($script:fail) { throw $script:fail }
    }
    $script:heldLeaf = "$(Split-Path $script:rewriteDisk -Leaf).rewriting"

    It 'stops nothing while WSL is busy' {
        Reset-RewriteDisk; $script:busy = $true
        Assert-Throws { Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1 } -MessagePattern 'Nothing was stopped'
        Assert-Equal 0 $script:steps.Count
        Assert-True (Test-Path -LiteralPath $script:rewriteDisk)
    }

    It 'takes the name away first and gives it back when no region is open' {
        Reset-RewriteDisk
        Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1
        Assert-Equal "wsl --shutdown|rewrite $($script:heldLeaf) False" ($script:steps -join '|')
        Assert-Equal 'data' ([IO.File]::ReadAllText($script:rewriteDisk))
    }

    It 'asks for the list with the functions of this script, however it was started' {
        Reset-RewriteDisk; $script:enough = $null
        Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1
        Assert-Equal $true $script:enough
        $script:percent = 60
        Assert-Throws { Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1 } -MessagePattern 'still over 50 %'
        Assert-Equal $false $script:enough
    }

    It 'gives the name back after a failure that changed nothing' {
        Reset-RewriteDisk; $script:fail = 'no room'
        Assert-Throws { Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1 } -MessagePattern 'no room'
        Assert-True (Test-Path -LiteralPath $script:rewriteDisk)
    }

    It 'keeps the disk out of reach while a region is open, and the next run goes on' {
        Reset-RewriteDisk; $script:fail = 'power cut'; $script:open = $true
        $said = & { try { Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1 } catch { "$_" } } 6>&1
        Assert-Match 'power cut' ($said -join ' ')
        Assert-Match 'run -Rewrite again' ($said -join ' ')
        Assert-True (-not (Test-Path -LiteralPath $script:rewriteDisk)) 'WSL must not find a half written disk'
        $script:fail = ''; $script:open = $false; $script:steps = @()
        Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1
        Assert-Equal "rewrite $($script:heldLeaf) False" ($script:steps -join '|')
        Assert-True (Test-Path -LiteralPath $script:rewriteDisk)
    }

    It 'moves the disk under the held name, after a region that was left open, and compacts the new file' {
        Reset-RewriteDisk
        Invoke-WslDiskRenewal -Path $script:rewriteDisk
        Assert-Equal "wsl --shutdown|restore $($script:heldLeaf)|move $($script:heldLeaf) False|compact $(Split-Path $script:rewriteDisk -Leaf)" ($script:steps -join '|')
        Assert-Equal 'data' ([IO.File]::ReadAllText($script:rewriteDisk))
    }

    It 'keeps the disk out of reach while it lies in two files' {
        Reset-RewriteDisk; $script:fail = 'power cut'; $script:moving = $true
        $said = & { try { Invoke-WslDiskRenewal -Path $script:rewriteDisk } catch { "$_" } } 6>&1
        Assert-Match 'run -Renew again' ($said -join ' ')
        Assert-True (-not (Test-Path -LiteralPath $script:rewriteDisk)) 'half of the disk would be missing'
    }

    It 'fails when the list stays too full' {
        Reset-RewriteDisk; $script:percent = 90
        Assert-Throws { Invoke-WslDiskRewrite -Path $script:rewriteDisk -TargetPercent 50 -BudgetMinutes 1 } -MessagePattern 'still over 50 %'
    }

    It 'waits for a program that still holds the disk, but not forever' {
        Reset-RewriteDisk
        $script:holder = [IO.File]::Open($script:rewriteDisk, 'Open', 'Read', 'Read'); $script:naps = 0
        try {
            if ($IsWindows) { Assert-Throws { Move-ReleasedFile -From $script:rewriteDisk -To "$($script:rewriteDisk).rewriting" -Tries 2 -Sleep { } } -MessagePattern 'still uses' }
            Move-ReleasedFile -From $script:rewriteDisk -To "$($script:rewriteDisk).rewriting" -Sleep { $script:naps++; $script:holder.Dispose() }
        } finally { $script:holder.Dispose() }
        Assert-True (Test-Path -LiteralPath "$($script:rewriteDisk).rewriting")
    }

    foreach ($name in $script:rewriteDisk, "$($script:rewriteDisk).rewriting") { [IO.File]::Delete($name) }
}

Describe 'Repair-WslDisk -Maintain does everything that is due, in turn' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:repairScript -FunctionName @('Invoke-WslDiskMaintenance', 'Clear-FreedBlock', 'Repair-WslFilesystem', 'Get-VhdxVerdict'))
    $script:ListWarnPercent = 75
    $script:ListFullPercent = 95
    $script:maintainDir = Join-Path ([IO.Path]::GetTempPath()) "wsl-maintain-$PID"
    function Use-HeldDisk { param($Path, $Body) & $Body "$Path.held" }
    function Repair-VhdxBlockTable { param($Path, $BackupPath) $script:steps += "table $(Split-Path $Path -Leaf)"; 1..$script:stale | Where-Object { $_ -le $script:stale -and $script:stale } }
    function Get-VhdxFreedRange { param($Path) 'freed' }
    function Clear-FileRange { param($Path, $Range) $script:steps += "clear $Range"; 2GB }
    function Get-VhdxListPercent { param($Path) $script:percent }
    function Invoke-WslDiskRewrite { param($Path, $TargetPercent, $BudgetMinutes) $script:steps += "rewrite $TargetPercent" }
    function Show-VhdxList { param($Label, $Path) }
    function wsl.exe { $script:steps += "wsl $args"; $global:LASTEXITCODE = 0 }
    function Invoke-WslRoot { param($Script, $Argument) $script:steps += "check $Argument".Trim(); $answer, $script:answers = $script:answers; $answer }
    function Invoke-TestMaintenance {
        param([int[]]$Answer, [int]$Percent = 60, [int]$Stale = 0)
        $script:steps = @(); $script:answers = $Answer; $script:percent = $Percent; $script:stale = $Stale
        $script:said = Invoke-WslDiskMaintenance -Path (Join-Path $script:maintainDir 'a.vhdx') -TargetPercent 74 -BudgetMinutes 1 -BackupDir $script:maintainDir -CheckScript 'c.sh' 6>&1
    }
    $trim = 'wsl -u root --cd / -- fstrim -v /'

    It 'leaves a sound disk alone but for the freed room' {
        Invoke-TestMaintenance -Answer 0
        Assert-Equal "table a.vhdx.held|check|clear freed|$trim" ($script:steps -join '|')
        Assert-Match '2[.,]0 GB of blocks' "$script:said"
    }

    It 'mends recorded errors before it touches the file, and a full list last' {
        Invoke-TestMaintenance -Answer 3, 0, 0 -Percent 80 -Stale 2
        Assert-Equal "table a.vhdx.held|check|check --repair|wsl --shutdown|check|clear freed|rewrite 74|$trim" ($script:steps -join '|')
        Assert-Match 'Cleared 2 stale entries' "$script:said"
    }

    It 'rewrites a full list before it frees a block, which Windows would refuse' {
        Invoke-TestMaintenance -Answer 0 -Percent 100
        Assert-Equal "table a.vhdx.held|check|rewrite 74|clear freed|rewrite 74|$trim" ($script:steps -join '|')
    }

    It 'stops when the file system is worse than a safe repair, or was not checked at all' {
        Assert-Throws { Invoke-TestMaintenance -Answer 3, 4 } -MessagePattern 'more than it may mend'
        Assert-Equal 'wsl --shutdown' $script:steps[-1]
        Assert-Throws { Invoke-TestMaintenance -Answer 1 } -MessagePattern 'could not run'
        Assert-Throws { Invoke-TestMaintenance -Answer 3, 0, 3 } -MessagePattern 'still records errors'
        Assert-True ('clear freed' -notin $script:steps) 'nothing is freed on a damaged file system'
    }

    It 'ends a rewrite that was cut short first' {
        [IO.File]::WriteAllText((Join-Path $script:maintainDir 'a.vhdx.rewriting'), 'x')
        Invoke-TestMaintenance -Answer 0
        Assert-Equal 'rewrite 74' $script:steps[0]
    }

    [IO.Directory]::Delete($script:maintainDir, $true)
}
