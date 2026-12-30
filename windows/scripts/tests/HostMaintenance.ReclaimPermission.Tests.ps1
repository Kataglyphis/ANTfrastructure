#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# The permission for agents on settings in a test folder: its command, its check, and who is told about it. NOT covered: Claude Code itself, a real ~/.claude, a registered task.

Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.DiskTask.psm1') -Force -ErrorAction Stop

function Get-PermissionContract { Get-RepoText 'shared/contracts/reclaim-permission.json' | ConvertFrom-Json }

# A profile folder with a blank and with a letter outside the Windows code page.
$folder = "a profile/Cla$([char]0x142)de"

# Runs the owner's command on that folder in Root, with a python on PATH that does not start; the home moves too, so no fault can reach the real settings.
function Invoke-GrantCommand {
    param([string]$Root, [string[]]$Options = @())
    $null = New-TestPwshTool -Directory "$Root/bin" -Name python -Body 'exit 49'
    $script = Join-Path (Get-RepoRoot) 'windows/scripts/host/Grant-ReclaimPermission.ps1'
    $env = @{ CLAUDE_CONFIG_DIR = "$Root/$folder"; HOME = $Root; USERPROFILE = $Root; PYTHONUTF8 = ''; PYTHONIOENCODING = ''; PATH = "$Root/bin$([IO.Path]::PathSeparator)$env:PATH" }
    Invoke-WithEnv $env {
        $text = & (Get-Process -Id $PID).Path -NoProfile -File $script @Options 2>&1 | Out-String -Width 4000
        [pscustomobject]@{ Code = $LASTEXITCODE; Text = $text; State = Get-ReclaimPermissionState }
    }
}

Describe 'Grant-ReclaimPermission.ps1' {
    It 'adds the text once, with a copy of the old file, and says what it is' {
        Invoke-InTestDir {
            param($d)
            $settings = "$d/$folder/settings.json"
            $null = New-Item -ItemType Directory -Path "$d/$folder"
            $old = "{`n  `"env`": { `"A`":  1 },`n  `"autoMode`": {`n    `"allow`": [`n      `"`$defaults`"`n    ]`n  }`n}`n"
            [IO.File]::WriteAllText($settings, $old)

            $plan = Invoke-GrantCommand $d '-ReportOnly'
            Assert-Equal '0 missing' "$($plan.Code) $($plan.State)" $plan.Text
            Assert-Match 'would add the text' $plan.Text
            Assert-Equal $old ([IO.File]::ReadAllText($settings)) 'a report changed the settings'

            $run = Invoke-GrantCommand $d
            Assert-Equal '0 granted' "$($run.Code) $($run.State)" $run.Text
            $text = (Get-PermissionContract).text
            Assert-Equal $old.Replace('"$defaults"', "`"`$defaults`",`n      `"$text`"") ([IO.File]::ReadAllText($settings))
            Assert-Equal $old ([IO.File]::ReadAllText(@(Get-ChildItem -LiteralPath "$d/$folder" -Filter 'settings.json.*.bak')[0].FullName))
            Assert-Match ([regex]::Escape($text)) $run.Text

            Assert-Match 'nothing to do' (Invoke-GrantCommand $d).Text
            Assert-Equal 2 @(Get-ChildItem -LiteralPath "$d/$folder").Count 'a second run made another copy'
        }
    }

    It 'ends with 1 on settings it cannot read, and leaves them' {
        Invoke-InTestDir {
            param($d)
            $null = New-Item -ItemType Directory -Path "$d/$folder"
            [IO.File]::WriteAllText("$d/$folder/settings.json", '{ "a": 1, }')
            $run = Invoke-GrantCommand $d
            Assert-Equal '1 missing' "$($run.Code) $($run.State)" $run.Text
            Assert-Equal '{ "a": 1, }' ([IO.File]::ReadAllText("$d/$folder/settings.json"))
        }
    }
}

Describe 'What a host is told about the permission' {
    It 'tells a missing text from an older one, and asks nothing of a host without Claude Code' {
        Invoke-InTestDir {
            param($d)
            $contract = Get-PermissionContract
            $cases = [ordered]@{
                granted = @{ autoMode = @{ allow = '$defaults', $contract.text } }
                older = @{ autoMode = @{ allow = '$defaults', $contract.replaces[0], $contract.text } }
                missing = @{ autoMode = @{ allow = '$defaults', "$($contract.text) More."; soft_deny = $contract.text, $contract.replaces[1] } }
            }
            Invoke-WithEnv @{ CLAUDE_CONFIG_DIR = "$d/claude" } {
                Assert-Equal '' (Get-ReclaimPermissionState)
                $null = New-Item -ItemType Directory -Path "$d/claude"
                Assert-Equal 'missing' (Get-ReclaimPermissionState) 'a fresh Claude Code has no settings yet'
                foreach ($state in $cases.Keys) {
                    $cases[$state] | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath "$d/claude/settings.json"
                    Assert-Equal $state ((Get-ReclaimPermissionState) -join '|')
                }
                Set-Content -LiteralPath "$d/claude/settings.json" -Value ('{{"env":{{"Path":"a","PATH":"b"}},"autoMode":{{"allow":[{0}]}}}}' -f ($contract.text | ConvertTo-Json))
                Assert-Equal 'granted' (Get-ReclaimPermissionState) 'names in env that differ only in case'
                Set-Content -LiteralPath "$d/claude/settings.json" -Value '{}'
                Assert-Equal 'missing' (Get-ReclaimPermissionState)
            }
        }
    }

    It 'names the command to the owner at the end of the set-up, and does not run it' {
        $lines = @((Get-RepoText 'windows/scripts/host/Install-NewHost.ps1') -split "`n" | Where-Object { $_ -match 'Grant-ReclaimPermission' })
        Assert-Equal 1 $lines.Count
        Assert-Match '^Write-HostMaintenanceMessage ''[^'']*the owner[^'']*  pwsh -File windows\\scripts\\host\\Grant-ReclaimPermission\.ps1''' $lines[0]
    }
}

Describe 'Install-Wslc.ps1 and the daily disk-space task' {
    It 'installs the task first, so a wslc that does not work yet costs a new host nothing' {
        $script = (Get-RepoText 'windows/scripts/host/Install-Wslc.ps1') -replace "`r"
        $task = [regex]::Matches($script, '(?m)^& \(Join-Path \$PSScriptRoot ''Install-DiskSpaceTask\.ps1''\) -ReportOnly:\$ReportOnly$')
        Assert-Equal 1 $task.Count 'one unconditional call'
        Assert-True ($task[0].Index -lt $script.IndexOf('$state = Update-Wsl')) 'a failed WSL update would skip it'
    }
}
