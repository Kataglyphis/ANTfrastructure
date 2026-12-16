#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Clear-DiskSpace.ps1's unelevated selection, which the WSL reclaim calls: what it may take, how it ages build trees, what it refuses.

$script:reclaim = Join-Path (Get-RepoRoot) 'windows\scripts\host\Clear-DiskSpace.ps1'
# Dot-sourced whole, so $PSScriptRoot resolves the checkout scratch; the script's own guard keeps it from running.
. $script:reclaim

# A real run in a child pwsh: TEMP and one checkout in a sandbox, docker and buildctl stand-ins that only record a call.
function Invoke-UserScopeRun {
    param([string]$Sandbox, [string[]]$Switches)
    $bin = Join-Path $Sandbox 'bin'
    $calls = Join-Path $Sandbox 'daemon-calls'
    $null = New-Item -ItemType Directory -Force -Path $bin
    foreach ($tool in 'docker', 'buildctl') {
        $stub = Join-Path $bin $tool
        Set-Content -LiteralPath $stub -Value "#!/bin/sh`necho $tool `"`$@`" >> '$calls'"
        if (-not $IsWindows) { & chmod +x $stub }
    }
    $vars = @{ TEMP = (Join-Path $Sandbox 'temp'); PATH = "$bin$([IO.Path]::PathSeparator)$env:PATH" }
    $out = Invoke-WithEnv $vars { & pwsh -NoProfile -File $script:reclaim -UserScopeOnly @Switches 2>&1 | Out-String }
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
    foreach ($dir in $Aged) { (Get-Item -LiteralPath (Join-Path $Root $dir) -Force).LastWriteTime = (Get-Date).AddDays(-9) }
}

# <sandbox>/co is a checkout with an old build tree; temp holds one old and one fresh entry.
function New-UserScopeSandbox {
    param([string]$Sandbox)
    New-AgedDirs $Sandbox @('co/.git', 'co/build-clangcl-old/obj', 'temp/stale', 'temp/fresh') @('co/build-clangcl-old/obj', 'co/build-clangcl-old', 'temp/stale')
}

Describe 'Clear-DiskSpace.ps1 -UserScopeOnly: the part the WSL reclaim runs unelevated' {
    It 'selects user temp, the checkout scratch and the build trees, never a store, ProgramData or Windows temp' {
        $rules = Invoke-WithEnv @{ TEMP = 'C:\Users\fixture\AppData\Local\Temp' } {
            @(Get-ReclaimRules -UserScopeOnly -BuildTreeRoot @('C:\co') -BuildTreeAgeDays 4)
        }
        $whats = @($rules | ForEach-Object { $_.What } | Sort-Object -Unique)
        Assert-Equal 'archived build logs|diagnostic probe scratch|stale build tree|user temp' ($whats -join '|')
        foreach ($rule in $rules) {
            Assert-False ("$($rule.Root)" -match 'ProgramData|\\Windows\\') "an elevated root reached the user scope: $($rule.Root)"
        }
        $tree = @($rules | Where-Object { $_.What -eq 'stale build tree' })
        Assert-Equal 1 $tree.Count
        Assert-Equal 'C:\co|build-clangcl-*|Directory|4' (($tree[0].Root, $tree[0].Leaf, $tree[0].Kind, $tree[0].MinAgeDays) -join '|')
        Assert-True $tree[0].AgeByNewest 'a build tree must be aged by its newest file'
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
            function Get-NewestWriteTime { param($Path) return $null }
            Assert-Equal 0 @(Get-ReclaimPlan -Rules $rules).Count
        }
    }

    It 'refuses a build-tree root that is no checkout or is a protected root' {
        Invoke-InTestDir {
            param($d)
            Assert-Throws { Assert-BuildTreeRoots -Roots @($d) } -MessagePattern 'not a git checkout'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $d '.git')
            Assert-BuildTreeRoots -Roots @($d)
        }
        # The hub's own checkout is a protected root, and a checkout.
        Assert-Throws { Assert-BuildTreeRoots -Roots @((Get-RepoRoot)) } -MessagePattern 'protected root'
    }

    It 'applies to stale temp and build trees only, without calling either daemon' {
        Invoke-InTestDir {
            param($d)
            New-UserScopeSandbox $d
            $run = Invoke-UserScopeRun $d @('-BuildTreeRoot', "$d/co;$d/missing.invalid", '-Apply')
            Assert-Equal 2 $run.Exit 'a root that is no checkout refuses the whole run'
            Assert-True (Test-Path -LiteralPath "$d/temp/stale") 'the refused run deleted something'
            # The host's own buildctl must not decide this case; the live-build refusal is not what it tests.
            $run = Invoke-CheckoutRun $d @('-Apply', '-AllowDuringBuild')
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
        Assert-Match '-or \$UserScopeOnly -or \$BuildTreeRoot\.Count\) \{ throw .StevedoreOnly cannot' $raw 'StevedoreOnly no longer refuses the user-scope selectors'
    }
}
