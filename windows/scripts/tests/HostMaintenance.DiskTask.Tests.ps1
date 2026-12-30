#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Free-BuildDiskSpace.ps1 on stand-ins for its parts, the daily task's copy, and what a host is told it lacks; NOT covered: a registered task, a real wslc, Stevedore or WSL.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsHostMaintenance.DiskTask.psm1') -Force -ErrorAction Stop

# A checkout whose parts only record their switches; Fail names a part that ends with 1.
function New-PartsCheckout {
    param([string]$Root, [string]$Fail = '')
    $null = Copy-HostTaskPayload -RepoRoot (Get-RepoRoot) -PayloadRoot "$Root/windows/scripts" -Payload (Get-DiskSpaceTaskPayload)
    Copy-Item -LiteralPath (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsWslc.Maintenance.psm1') -Destination "$Root/windows/scripts/modules"
    Copy-Item -LiteralPath (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsContainerBuild.Reuse.psm1') -Destination "$Root/windows/scripts/modules"
    $answers = @{
        'Clear-DiskSpace' = '"files done"'
        'Invoke-WslcMaintenance' = '@{ at = "now"; mode = "m"; steps = @(); failed = 0; free_bytes = 0; stderr = @(); warnings = @("wslc warns") } | ConvertTo-Json'
        'Invoke-StevedoreMaintenance' = '@{ state = "stevedore done" } | ConvertTo-Json'
    }
    foreach ($name in $answers.Keys) {
        $code = if ($name -eq $Fail) { 1 } else { 0 }
        Set-Content -LiteralPath "$Root/windows/scripts/host/$name.ps1" -Value @"
param([switch]`$Apply, [switch]`$UserScopeOnly, [switch]`$AgentWork, [switch]`$RecurringOnly, [string[]]`$FamilyFolder)
Add-Content -LiteralPath '$Root/calls' -Value ("$name " + ((`$PSBoundParameters.GetEnumerator() | Where-Object { `$_.Value -isnot [switch] -or `$_.Value } | ForEach-Object { "`$(`$_.Key)=`$(`$_.Value)" } | Sort-Object) -join ' '))
$($answers[$name])
exit $code
"@
    }
}

# Runs the checkout's command with every part present, WSL being a stand-in that ends with WslCode; returns its code, calls and text.
function Invoke-PartsRun {
    param([string]$Root, [hashtable]$Options = @{}, [int]$WslCode = 0, [double]$FreeGb = 100, $Part = $null)
    . "$Root/windows/scripts/host/Free-BuildDiskSpace.ps1" @Options
    function Get-SystemFreeGb { $FreeGb }
    function Invoke-WslStandIn { Add-Content -LiteralPath "$Root/calls" -Value "wsl $($args[2..($args.Count - 1)] -join ' ')"; 'linux done'; & (Get-Process -Id $PID).Path -NoProfile -Command "exit $WslCode" }
    if (-not $Part) { $Part = [pscustomobject]@{ Wslc = $true; Stevedore = $true; Wsl = 'Invoke-WslStandIn'; Gaps = @([pscustomobject]@{ Missing = 'a part'; Fix = 'a command' }) } }
    $code = -1
    $text = & { $script:partsCode = Invoke-HostReclaim -Part $(if (-not $FilesOnly) { $Part }) } 6>&1 | Out-String -Width 400
    $code = $script:partsCode
    [pscustomobject]@{ Code = $code; Text = $text; Calls = @(Get-Content -LiteralPath "$Root/calls") }
}

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.GitFixtures.psm1') -ErrorAction Stop

Describe 'Free-BuildDiskSpace.ps1: one command for every part of a Windows host' {
    It 'only reports without -Apply, in every part' {
        Invoke-InTestDir {
            param($d)
            New-PartsCheckout $d
            $run = Invoke-PartsRun $d
            Assert-Equal 0 $run.Code $run.Text
            Assert-Equal ('Clear-DiskSpace AgentWork=True UserScopeOnly=True|Invoke-WslcMaintenance |Invoke-StevedoreMaintenance |' +
                'wsl --exec bash linux/host-config/reclaim-build-space.sh --agent --no-windows --dry-run') ($run.Calls -join '|')
            foreach ($part in 'files done', 'wslc warns', 'stevedore done', 'linux done', 'report only, nothing deleted', 'MISSING: a part; fix: a command') { Assert-Match $part $run.Text }
        }
    }

    It 'applies each part through its own ladder, the recurring one for Stevedore' {
        Invoke-InTestDir {
            param($d)
            New-PartsCheckout $d
            $run = Invoke-PartsRun $d @{ Apply = $true; FamilyFolder = @('C:\one;C:\two') }
            Assert-Equal ('Clear-DiskSpace AgentWork=True Apply=True FamilyFolder=C:\one;C:\two UserScopeOnly=True|Invoke-WslcMaintenance Apply=True|' +
                'Invoke-StevedoreMaintenance Apply=True RecurringOnly=True|wsl --exec bash linux/host-config/reclaim-build-space.sh --agent --no-windows') ($run.Calls -join '|')
            Assert-Match 'RESULT: applied' $run.Text
        }
    }

    It 'runs the other parts when one fails, names it and ends with 1' {
        Invoke-InTestDir {
            param($d)
            New-PartsCheckout $d -Fail 'Clear-DiskSpace'
            $run = Invoke-PartsRun $d -WslCode 3
            Assert-Equal 4 $run.Calls.Count
            Assert-Equal 1 $run.Code
            Assert-Match 'a Linux disk is still below its floor' $run.Text
            Assert-Match 'not done: files: temp and finished agent work, WSL' $run.Text
        }
    }

    It 'skips the engines a host does not have, and everything but files with -FilesOnly' {
        Invoke-InTestDir {
            param($d)
            New-PartsCheckout $d
            $run = Invoke-PartsRun $d -Part ([pscustomobject]@{ Wslc = $false; Stevedore = $false; Wsl = ''; Gaps = @() })
            Assert-Equal 1 $run.Calls.Count
            Assert-Equal 0 $run.Code
            $run = Invoke-PartsRun $d @{ FilesOnly = $true }
            Assert-Equal 2 $run.Calls.Count 'the files-only run called another part'
        }
    }

    It 'ends with 2 below the floor, which is the chain''s preflight gate' {
        Invoke-InTestDir {
            param($d)
            New-PartsCheckout $d
            $run = Invoke-PartsRun $d -FreeGb 99.9
            Assert-Equal 2 $run.Code
            Assert-Match 'still below the floor' $run.Text
        }
    }
}

Describe 'The daily disk-space task' {
    It 'runs from its own copy, which holds everything it imports, and logs' {
        Invoke-InTestDir {
            param($d)
            $copied = @(Copy-HostTaskPayload -RepoRoot (Get-RepoRoot) -PayloadRoot "$d/local/hub/copy" -Payload (Get-DiskSpaceTaskPayload))
            Assert-Equal @(Get-DiskSpaceTaskPayload).Count $copied.Count
            # Three folders above the copy lies no checkout, so an out folder there is somebody else's.
            $null = New-Item -ItemType Directory -Force -Path "$d/temp/stale", "$d/local/out/probe-other", "$d/family", "$d/profile"
            foreach ($path in "$d/temp/stale", "$d/local/out/probe-other") { Set-TestTreeAge -Path $path -Days 9 }
            $out = Invoke-WithEnv @{ TEMP = "$d/temp"; USERPROFILE = "$d/profile"; CLAUDE_CONFIG_DIR = '' } {
                # Without -Apply: a live build on the test host must not decide the case.
                & pwsh -NoProfile -File "$d/local/hub/copy/host/Free-BuildDiskSpace.ps1" -FilesOnly -MinFreeGb 0 -FamilyFolder "$d/family" -LogDir "$d/logs" 2>&1 | Out-String -Width 400
            }
            Assert-Equal 0 $LASTEXITCODE $out
            Assert-Match 'total allow-listed: .* across 1 entries' (Get-Content -Raw -LiteralPath "$d/logs/last-run.log")
        }
    }

    It 'finds the function that registers a task in a fresh process, as its installer needs it' {
        $module = Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.DiskTask.psm1'
        $found = & (Get-Process -Id $PID).Path -NoProfile -Command "& (Import-Module '$module' -PassThru) { [bool](Get-Command Register-HostUserTask -ErrorAction Ignore) }"
        Assert-Equal 'True' "$found" 'Install-DiskSpaceTask.ps1 imports nothing else that brings it'
    }

    It 'gets its folders as arguments, since the copy lies in no checkout' {
        $argument = Get-DiskSpaceTaskArgument -PayloadRoot 'C:\p' -FamilyFolder @('C:\one two', 'C:\three')
        Assert-Match '-Apply -FilesOnly -FamilyFolder "C:\\one two;C:\\three" -LogDir ' $argument
        Assert-False ((Get-DiskSpaceTaskArgument -PayloadRoot 'C:\p') -match 'FamilyFolder') 'an empty folder list was passed on'
    }

    It 'notices a copy that differs from the checkout' {
        Invoke-InTestDir {
            param($d)
            $options = @{ RepoRoot = (Get-RepoRoot); PayloadRoot = $d; Payload = (Get-DiskSpaceTaskPayload) }
            Assert-False (Test-HostTaskPayload @options) 'a missing copy counted as current'
            $copied = @(Copy-HostTaskPayload @options)
            Assert-True (Test-HostTaskPayload @options) 'a fresh copy counted as old'
            Add-Content -LiteralPath $copied[0] -Value '# older'
            Assert-False (Test-HostTaskPayload @options) 'a changed copy counted as current'
        }
    }
}

Describe 'What a host is told it lacks for the reclaim' {
    It 'names each missing part once, and nothing on a complete host' {
        $complete = @{ Task = $true; LastResult = 0; Current = $true; Stevedore = $true; Delegated = $true; Permission = $true }
        Assert-Equal 0 @(Get-HostReclaimGap -State ([pscustomobject]$complete)).Count
        $cases = @(
            @{ Change = @{ Task = $false; Current = $false }; Pattern = '^no daily disk-space task' }
            @{ Change = @{ Current = $false }; Pattern = 'older copy' }
            @{ Change = @{ LastResult = 1 }; Pattern = 'ended with 1$' }
            @{ Change = @{ Delegated = $false }; Pattern = '^no delegated Stevedore tasks' }
            @{ Change = @{ Permission = $false }; Pattern = '^agents have no permission' }
        )
        foreach ($case in $cases) {
            $state = $complete.Clone()
            foreach ($key in $case.Change.Keys) { $state[$key] = $case.Change[$key] }
            $gaps = @(Get-HostReclaimGap -State ([pscustomobject]$state))
            Assert-Equal 1 $gaps.Count $case.Pattern
            Assert-Match $case.Pattern $gaps[0].Missing
        }
        foreach ($change in @{ Permission = $null }, @{ LastResult = 0x41303 }, @{ Stevedore = $false; Delegated = $false }) {
            $state = $complete.Clone()
            foreach ($key in $change.Keys) { $state[$key] = $change[$key] }
            Assert-Equal 0 @(Get-HostReclaimGap -State ([pscustomobject]$state)).Count "$($change.Keys) is no gap"
        }
    }

    It 'reads whether the permission is there without printing the settings' {
        Invoke-InTestDir {
            param($d)
            Invoke-WithEnv @{ CLAUDE_CONFIG_DIR = $d } {
                Assert-True ($null -eq (Test-ReclaimPermission)) 'a host without Claude settings needs none'
                Set-Content -LiteralPath "$d/settings.json" -Value '{"autoMode":{"allow":["something else"]}}'
                Assert-Equal 'False' ((Test-ReclaimPermission) -join '|')
                Set-Content -LiteralPath "$d/settings.json" -Value '{"autoMode":{"allow":["Free-BuildDiskSpace.ps1 -Apply and nothing more"]}}'
                Assert-Equal 'True' ((Test-ReclaimPermission) -join '|')
            }
        }
    }

    It 'warns in the host check, and never fails it' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\host\Test-HostSetup.ps1' -FunctionName Write-Check, Test-HostReclaim)
        $script:Fail = 0
        $script:Warn = 0
        Test-HostReclaim -Gap @([pscustomobject]@{ Missing = 'one'; Fix = 'x' }, [pscustomobject]@{ Missing = 'two'; Fix = 'y' })
        Assert-Equal '0 2' "$script:Fail $script:Warn"
        Test-HostReclaim -Gap @()
        Assert-Equal '0 2' "$script:Fail $script:Warn"
    }
}
