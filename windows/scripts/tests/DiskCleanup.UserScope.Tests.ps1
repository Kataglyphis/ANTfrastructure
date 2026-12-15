#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Clear-DiskSpace.ps1's unelevated selection, which the WSL reclaim calls: what it may take, how it ages build trees, what it refuses.

Describe 'Clear-DiskSpace.ps1 -UserScopeOnly: the part the WSL reclaim runs unelevated' {
    BeforeAll {
        $script:reclaim = Join-Path (Get-RepoRoot) 'windows\scripts\host\Clear-DiskSpace.ps1'

        function Invoke-UserScopeFixture {
            param([switch]$ApplyChanges, [switch]$HusksToo, [string[]]$Roots = @())

            . $script:reclaim
            $fixture = @{ Deleted = @(); Daemons = @(); Rules = @() }
            $settings = @{ Apply = $ApplyChanges; UserScopeOnly = $true; StoreHusksOnly = [bool]$HusksToo; NoDaemonPrune = $false
                AllowDuringBuild = $false; TempOlderThanDays = 7; KeepGB = 100; BuildTreeRoot = $Roots }
            foreach ($setting in $settings.GetEnumerator()) { Set-Variable -Name $setting.Key -Value $setting.Value -Scope Local }
            function Assert-BuildTreeRoots { param($Roots) }
            function Get-ReclaimPlan {
                param($Rules)
                $fixture.Rules = @($Rules)
                [pscustomobject]@{ Path = 'C:\co\build-clangcl-debug'; What = 'stale build tree'; AgeDays = 9; SizeGB = 1; Linked = $false }
            }
            function Test-Protected { param($Path); return $false }
            function Write-HostMaintenanceMessage { param($Message, $Color) }
            function Test-HasReparsePoint { param($Path); return $false }
            $commands = @{
                'Get-Process' = { param($Name, $ErrorAction) }
                'Get-PSDrive' = { param($Name, $ErrorAction) }
                'Remove-Item' = { param($LiteralPath, [switch]$Recurse, [switch]$Force, $ErrorAction); $fixture.Deleted += $LiteralPath }
                'Write-Host' = { param([Parameter(ValueFromPipeline)]$Object); process { } }
            }
            foreach ($command in $commands.GetEnumerator()) { Set-Item -LiteralPath ('Function:local:' + $command.Key) -Value $command.Value }
            function docker { $fixture.Daemons += "docker:$($args -join ' ')"; $LASTEXITCODE = 0 }
            function buildctl { $fixture.Daemons += "buildctl:$($args -join ' ')"; $LASTEXITCODE = 0 }

            $result = Invoke-FreeDiskSpace
            [pscustomobject]@{ ExitCode = $result; Deleted = @($fixture.Deleted); Daemons = @($fixture.Daemons); Rules = $fixture.Rules }
        }

        # Dot-sourced whole, so $PSScriptRoot resolves the checkout scratch; the guard keeps it from running.
        . $script:reclaim
        function Get-HostMaintenanceTreeStats { param($Root) [pscustomobject]@{ Bytes = 0 } }
    }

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
        Assert-Equal 'C:\co' $tree[0].Root
        Assert-Equal 'build-clangcl-*' $tree[0].Leaf
        Assert-Equal 'Directory' $tree[0].Kind
        Assert-Equal 4 $tree[0].MinAgeDays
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

    It 'ages a build tree by its newest file, so one fresh object deep inside keeps it' {
        Invoke-InTestDir {
            param($d)
            $stale = New-Item -ItemType Directory -Force -Path (Join-Path $d 'build-clangcl-old/sub')
            $deep = New-Item -ItemType Directory -Force -Path (Join-Path $d 'build-clangcl-deep/a/b')
            Set-Content -LiteralPath (Join-Path $stale.FullName 'obj') -Value x
            Set-Content -LiteralPath (Join-Path $deep.FullName 'fresh') -Value x
            $old = (Get-Date).AddDays(-9)
            foreach ($p in @("$d/build-clangcl-old/sub/obj", "$d/build-clangcl-old/sub", "$d/build-clangcl-old",
                    "$d/build-clangcl-deep/a/b", "$d/build-clangcl-deep/a", "$d/build-clangcl-deep")) {
                (Get-Item -LiteralPath $p -Force).LastWriteTime = $old
            }
            $rules = @(Get-ReclaimRules -UserScopeOnly -BuildTreeRoot @($d) | Where-Object { $_.What -eq 'stale build tree' })
            $paths = @(Get-ReclaimPlan -Rules $rules | ForEach-Object { Split-Path -Leaf $_.Path })
            Assert-Equal 'build-clangcl-old' ($paths -join '|')
        }
    }

    It 'keeps a build tree whose newest write cannot be read' {
        Invoke-InTestDir {
            param($d)
            $tree = New-Item -ItemType Directory -Force -Path (Join-Path $d 'build-clangcl-x')
            $tree.LastWriteTime = (Get-Date).AddDays(-9)
            function Get-NewestWriteTime { param($Path) return $null }
            $rules = @(Get-ReclaimRules -UserScopeOnly -BuildTreeRoot @($d) | Where-Object { $_.What -eq 'stale build tree' })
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

    It 'applies without touching either daemon' {
        $result = Invoke-UserScopeFixture -ApplyChanges -Roots @('C:\co')
        Assert-Equal 0 $result.ExitCode
        Assert-Equal 0 $result.Daemons.Count
        Assert-Equal 'C:\co\build-clangcl-debug' ($result.Deleted -join '|')
        Assert-Equal 0 @($result.Rules | Where-Object { $_.What -match 'store husk' }).Count
    }

    It 'reports without deleting when -Apply is absent' {
        $result = Invoke-UserScopeFixture
        Assert-Equal 0 $result.ExitCode
        Assert-Equal 0 $result.Deleted.Count
        Assert-Equal 0 $result.Daemons.Count
    }

    It 'refuses to combine with -StoreHusksOnly, and -StevedoreOnly refuses it' {
        $result = Invoke-UserScopeFixture -ApplyChanges -HusksToo
        Assert-Equal 2 $result.ExitCode
        Assert-Equal 0 $result.Deleted.Count
        $raw = Get-Content -Raw $script:reclaim
        Assert-Match '\$StoreHusksOnly -or \$UserScopeOnly -or \$BuildTreeRoot\.Count\)' $raw 'StevedoreOnly no longer refuses the user-scope selectors'
    }
}
