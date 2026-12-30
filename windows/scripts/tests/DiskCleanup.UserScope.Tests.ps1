#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Clear-DiskSpace.ps1's unelevated selection, which the WSL reclaim calls: what it may take, how it ages build trees, what it refuses.

$script:reclaim = Join-Path (Get-RepoRoot) 'windows\scripts\host\Clear-DiskSpace.ps1'
# Dot-sourced whole, so $PSScriptRoot resolves the checkout scratch; the script's own guard keeps it from running.
. $script:reclaim
Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.GitFixtures.psm1') -ErrorAction Stop
# What runs in this host's own WSL must not decide a case.
$script:wslUse = ''
function Get-WslUseReason { param([string]$Path) if ($Path) { $script:wslUse } }

# A real run in a child pwsh: TEMP and one checkout in a sandbox, docker and buildctl stand-ins that only record a call.
function Invoke-UserScopeRun {
    param([string]$Sandbox, [string[]]$Switches)
    $bin = Join-Path $Sandbox 'bin'
    $calls = Join-Path $Sandbox 'daemon-calls'
    $null = New-Item -ItemType Directory -Force -Path $bin
    foreach ($tool in 'docker', 'buildctl') {
        # Windows asks the user for an app when a program has no extension.
        if ($IsWindows) { $null = New-TestBatchTool -Directory $bin -Name "$tool.cmd" -Line ">>`"$calls`" echo $tool %*"; continue }
        $stub = Join-Path $bin $tool
        Set-Content -LiteralPath $stub -Value "#!/bin/sh`necho $tool `"`$@`" >> '$calls'"
        & chmod +x $stub
    }
    $vars = @{ TEMP = (Join-Path $Sandbox 'temp'); USERPROFILE = (Join-Path $Sandbox 'profile'); CLAUDE_CONFIG_DIR = ''; PATH = "$bin$([IO.Path]::PathSeparator)$env:PATH" }
    # The host's own live buildctl must not decide a case; the live-build refusal is not what this suite tests.
    $out = Invoke-WithEnv $vars { & pwsh -NoProfile -File $script:reclaim -UserScopeOnly -AllowDuringBuild @Switches 2>&1 | Out-String }
    [pscustomobject]@{ Exit = $LASTEXITCODE; Out = $out; Daemons = @(Get-Content -LiteralPath $calls -ErrorAction SilentlyContinue) }
}

# A run that grades the sandbox's checkout as the build-tree root and must exit 0.
function Invoke-CheckoutRun {
    param([string]$Sandbox, [string[]]$Switches)
    $run = Invoke-UserScopeRun $Sandbox (@('-BuildTreeRoot', "$Sandbox/co") + $Switches)
    Assert-Equal 0 $run.Exit $run.Out
    $run
}

# Creates the folders under Root, then dates the Aged ones nine days back, older than every age limit here.
function New-AgedDirs {
    param([string]$Root, [string[]]$Dirs, [string[]]$Aged)
    foreach ($dir in $Dirs) { $null = New-Item -ItemType Directory -Force -Path (Join-Path $Root $dir) }
    foreach ($dir in $Aged) { Set-TestItemAge -Item (Get-Item -LiteralPath (Join-Path $Root $dir) -Force) -Days 9 }
}

# <sandbox>/co is a checkout with an old build tree; temp holds one old and one fresh entry.
function New-UserScopeSandbox {
    param([string]$Sandbox)
    New-AgedDirs $Sandbox @('co/.git', 'co/build-clangcl-old/obj', 'temp/stale', 'temp/fresh') @('co/build-clangcl-old/obj', 'co/build-clangcl-old', 'temp/stale')
}

# Shape is 'root|leaf|kind|age'.
function Assert-AgedRule {
    param([object[]]$Rules, [string]$Shape)
    Assert-Equal 1 $Rules.Count
    Assert-Equal $Shape (($Rules[0].Root, $Rules[0].Leaf, $Rules[0].Kind, $Rules[0].MinAgeDays) -join '|')
}

# A root guard's answer to a plain folder, then a checkout, then the hub checkout, a protected root; '' means accepted.
function Assert-RootGuard {
    param([string]$Guard, [string]$Plain, [string]$Checkout)
    Invoke-InTestDir {
        param($d)
        Assert-RootAnswer $Guard $d $Plain
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $d '.git')
        Assert-RootAnswer $Guard $d $Checkout
    }
    Assert-RootAnswer $Guard (Get-RepoRoot) 'protected root'
}

function Assert-RootAnswer {
    param([string]$Guard, [string]$Root, [string]$Pattern)
    if (-not $Pattern) { & $Guard -Roots @($Root); return }
    Assert-Throws { & $Guard -Roots @($Root) } -MessagePattern $Pattern
}

Describe 'Clear-DiskSpace.ps1 -UserScopeOnly: the part the WSL reclaim runs unelevated' {
    It 'selects user temp, the checkout scratch and the build trees, never a store, ProgramData or Windows temp' {
        $rules = Invoke-WithEnv @{ TEMP = 'C:\Users\fixture\AppData\Local\Temp' } {
            @(Get-ReclaimRules -UserScopeOnly -BuildTreeRoot @('C:\co') -BuildTreeAgeDays 4)
        }
        $whats = @($rules | ForEach-Object { $_.What } | Sort-Object -Unique)
        Assert-Equal 'archived build logs|diagnostic probe scratch|stale build tree|user temp|WSL crash dump' ($whats -join '|')
        foreach ($rule in $rules) {
            Assert-False ("$($rule.Root)" -match 'ProgramData|\\Windows\\') "an elevated root reached the user scope: $($rule.Root)"
        }
        Assert-AgedRule @($rules | Where-Object { $_.What -eq 'stale build tree' }) 'C:\co|build-clangcl-*|Directory|4'
    }

    It 'keeps the full rule table without the switch, and adds build trees to it' {
        $rules = @(Get-ReclaimRules -BuildTreeRoot @('C:\co') -BuildTreeLeaf @('build-a-*', 'build-b-*'))
        Assert-Equal 3 @($rules | Where-Object { $_.What -match 'store husk' }).Count
        Assert-Equal 'build-a-*|build-b-*' ((@($rules | Where-Object { $_.What -eq 'stale build tree' }).Leaf) -join '|')
    }

    It 'splits ;-joined roots and leaves, as -File passes them' {
        Assert-Equal 'C:\a|C:\b|C:\c' ((Split-ReclaimList -Values @('C:\a;C:\b', ' C:\c ', '')) -join '|')
        Assert-Equal 0 @(Split-ReclaimList -Values @()).Count
    }

    It 'ages a build tree by its newest file, and keeps one whose files cannot be read' {
        Invoke-InTestDir {
            param($d)
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $d 'build-clangcl-deep/a/b')
            Set-Content -LiteralPath (Join-Path $d 'build-clangcl-deep/a/b/fresh') -Value x
            New-AgedDirs $d @('build-clangcl-old/sub') @('build-clangcl-old/sub', 'build-clangcl-old', 'build-clangcl-deep/a/b', 'build-clangcl-deep/a', 'build-clangcl-deep')
            $rules = @(Get-ReclaimRules -UserScopeOnly -BuildTreeRoot @($d) | Where-Object { $_.What -eq 'stale build tree' })
            Assert-Equal 'build-clangcl-old' ((@(Get-ReclaimPlan -Rules $rules) | ForEach-Object { Split-Path -Leaf $_.Path }) -join '|')
            function Get-ReclaimTreeFacts { param($Path, $YoungerThan) $facts = [AntTreeFacts]::new(); $facts.Unreadable = 'denied'; $facts }
            $unreadable = @(Get-ReclaimPlan -Rules $rules)
            Assert-Equal 'False False' ($unreadable.Eligible -join ' ')
            Assert-Match '^part of it cannot be read' $unreadable[0].Reason
        }
    }

    It 'refuses a build-tree root that is no checkout or is a protected root' {
        Assert-RootGuard 'Assert-BuildTreeRoots' -Plain 'not a git checkout' -Checkout ''
    }

    It 'applies to stale temp and build trees only, without calling either daemon' {
        Invoke-InTestDir {
            param($d)
            New-UserScopeSandbox $d
            $run = Invoke-UserScopeRun $d @('-BuildTreeRoot', "$d/co;$d/missing.invalid", '-Apply')
            Assert-Equal 2 $run.Exit 'a root that is no checkout refuses the whole run'
            Assert-True (Test-Path -LiteralPath "$d/temp/stale") 'the refused run deleted something'
            $run = Invoke-CheckoutRun $d @('-Apply')
            Assert-False (Test-Path -LiteralPath "$d/co/build-clangcl-old") 'the stale build tree stayed'
            Assert-False (Test-Path -LiteralPath "$d/temp/stale") 'the stale temp entry stayed'
            Assert-True (Test-Path -LiteralPath "$d/temp/fresh") 'a fresh temp entry went'
            Assert-True (Test-Path -LiteralPath "$d/co/.git") 'the checkout itself went'
            Assert-Equal 0 $run.Daemons.Count ($run.Daemons -join '; ')
        }
    }

    It 'reports without deleting when -Apply is absent' {
        Invoke-InTestDir {
            param($d)
            New-UserScopeSandbox $d
            $null = Invoke-CheckoutRun $d @('-PlanJson', "$d/plan.json")
            # The plan table cuts a long TEMP path; the JSON keeps it whole, with Windows separators escaped.
            Assert-Match 'co[\\/]+build-clangcl-old' (Get-Content -Raw -LiteralPath "$d/plan.json")
            Assert-True (Test-Path -LiteralPath "$d/co/build-clangcl-old") 'a report deleted the build tree'
            Assert-True (Test-Path -LiteralPath "$d/temp/stale") 'a report deleted temp'
        }
    }

    It 'refuses to combine with -StoreHusksOnly, and -StevedoreOnly refuses it' {
        Invoke-InTestDir {
            param($d)
            New-UserScopeSandbox $d
            $run = Invoke-UserScopeRun $d @('-StoreHusksOnly', '-Apply')
            Assert-Equal 2 $run.Exit $run.Out
            Assert-True (Test-Path -LiteralPath "$d/temp/stale") 'the refused run deleted something'
        }
        $raw = Get-Content -Raw $script:reclaim
        Assert-Match '-or \$UserScopeOnly -or \$BuildTreeRoot\.Count -or \$ScratchRoot\.Count\) \{ throw .StevedoreOnly cannot' $raw 'StevedoreOnly no longer refuses the user-scope selectors'
    }
}

# A clone of a bare origin with one pushed commit, in Root/Name; the origin beside it, or in OriginRoot.
function New-PushedClone {
    param([string]$Root, [string]$Name, [string]$OriginRoot = $Root)
    $origin = New-TestGitRepository -Path (Join-Path $OriginRoot "$Name-origin.git") -Bare
    $clone = New-TestGitRepository -Path (Join-Path $Root $Name) -CloneFrom $origin
    Add-TestGitCommit -Path $clone -Files @{ f = 'x' }
    $null = Invoke-TestGitCommand -Path $clone -ArgumentList @('push', '-q', 'origin', 'HEAD')
    return $clone
}

Describe 'Clear-DiskSpace.ps1 -ScratchRoot: agent scratch goes only when its git work is finished' {
    It 'adds one guarded rule per scratch root, aged by the newest file' {
        $rules = @(Get-ReclaimRules -UserScopeOnly -ScratchRoot @('C:\scratch') -ScratchAgeDays 5 | Where-Object { $_.What -eq 'agent scratch' })
        Assert-AgedRule $rules 'C:\scratch|*|Directory|5'
    }

    It 'refuses a scratch root that is a checkout or a protected root' {
        Assert-RootGuard 'Assert-ScratchRoots' -Plain '' -Checkout 'itself a git checkout'
    }

    It 'names the unfinished work in a git tree, and passes a finished one' {
        Invoke-InTestDir {
            param($d)
            $clone = New-PushedClone $d 'c'
            Assert-Equal '' (Get-UnfinishedScratchReason -Path $clone)
            Set-Content -LiteralPath (Join-Path $clone 'new') -Value x
            Assert-Match '^uncommitted or untracked changes' (Get-UnfinishedScratchReason -Path $clone)
            & git -C $clone stash push -q -u -m t
            Assert-Match '^a stash' (Get-UnfinishedScratchReason -Path $clone)
            & git -C $clone stash drop -q
            $null = Invoke-TestGitCommand -Path $clone -ArgumentList @('commit', '-q', '--allow-empty', '-m', 'local')
            Assert-Match '^commits on no remote' (Get-UnfinishedScratchReason -Path $clone)
            & git -C $clone push -q origin HEAD 2>$null
            & git -C $clone worktree add -q (Join-Path $d 'outside') 2>$null
            Assert-Match '^a worktree outside the folder' (Get-UnfinishedScratchReason -Path $clone)
            & git -C $clone worktree remove (Join-Path $d 'outside')
            Assert-Equal '' (Get-UnfinishedScratchReason -Path $clone)
            $script:wslUse = 'a container mounts it'
            Assert-Equal $script:wslUse (Get-UnfinishedScratchReason -Path $clone)
            $script:wslUse = ''
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $d 'broken')
            Set-Content -LiteralPath (Join-Path $d 'broken/.git') -Value 'gitdir: nowhere'
            Assert-Match '^git cannot read' (Get-UnfinishedScratchReason -Path (Join-Path $d 'broken'))
        }
    }

    It 'survives a program that exits while its path is read, and names one that runs' {
        Invoke-InTestDir {
            param($d)
            $script:exitingPath = Join-Path $d 'tool.exe'
            Set-Item -Path function:local:Get-Process -Value {
                $program = [pscustomobject]@{ Reads = 0 }
                $program | Add-Member -MemberType ScriptProperty -Name Path -Value { $this.Reads++; if ($this.Reads -eq 1) { $script:exitingPath } else { '' } }
                $program
            }
            Assert-Equal "a running program: $($script:exitingPath)" (Get-UnfinishedScratchReason -Path $d)
            $script:exitingPath = ''
            Assert-Equal '' (Get-UnfinishedScratchReason -Path $d)
        }
    }

    It 'applies to idle, finished scratch only' {
        Invoke-InTestDir {
            param($d)
            New-UserScopeSandbox $d
            $scratch = Join-Path $d 'scratch'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $scratch 'plain/sub'), (Join-Path $scratch 'fresh'), (Join-Path $scratch 'dirty'), (Join-Path $scratch 'done')
            $null = New-PushedClone (Join-Path $scratch 'done') 'clone' (Join-Path $d 'origins/done')
            $dirty = New-PushedClone (Join-Path $scratch 'dirty') 'clone' (Join-Path $d 'origins/dirty')
            Set-Content -LiteralPath (Join-Path $dirty 'work') -Value x
            foreach ($name in 'plain', 'dirty', 'done') { Set-TestTreeAge -Path (Join-Path $scratch $name) -Days 9 }
            $run = Invoke-UserScopeRun $d @('-ScratchRoot', $scratch, '-Apply')
            Assert-Equal 0 $run.Exit $run.Out
            Assert-False (Test-Path -LiteralPath (Join-Path $scratch 'plain')) 'idle scratch without git stayed'
            Assert-False (Test-Path -LiteralPath (Join-Path $scratch 'done')) 'finished scratch stayed'
            Assert-True (Test-Path -LiteralPath (Join-Path $dirty 'work')) 'unfinished work went'
            Assert-True (Test-Path -LiteralPath (Join-Path $scratch 'fresh')) 'fresh scratch went'
            Assert-Match 'KEEP - uncommitted or untracked changes' $run.Out
        }
    }

    It 'never deletes a kept entry, even when it reaches the delete loop' {
        Invoke-InTestDir {
            param($d)
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $d 'kept')
            $entry = [pscustomobject]@{ Path = (Join-Path $d 'kept'); What = 'stale build tree'; Linked = $false; Store = $false; Eligible = $false; SizeGB = 0.0 }
            $null = Invoke-ReclaimDeletion -Plan @($entry)
            Assert-True (Test-Path -LiteralPath (Join-Path $d 'kept')) 'the loop deleted a KEEP entry'
        }
    }
}
