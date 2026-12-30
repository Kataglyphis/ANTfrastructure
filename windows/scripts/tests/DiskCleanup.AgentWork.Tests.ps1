#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Clear-DiskSpace.ps1 on what agent sessions leave: session scratch, crash dumps, _agents folders and hub logs, and each reason that keeps one.

$script:reclaim = Join-Path (Get-RepoRoot) 'windows\scripts\host\Clear-DiskSpace.ps1'
. $script:reclaim
Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.GitFixtures.psm1') -ErrorAction Stop

# Writes the files under Root (path = text), then dates each file and every folder on its way Days back.
function New-AgedFiles {
    param([string]$Root, [string[]]$Files, [double]$Days = 20)
    foreach ($file in $Files) {
        $path = Join-Path $Root $file
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path)
        Set-Content -LiteralPath $path -Value x
    }
    foreach ($file in $Files) {
        for ($path = Join-Path $Root $file; $path.Length -gt $Root.Length; $path = Split-Path -Parent $path) { (Get-Item -LiteralPath $path -Force).LastWriteTime = (Get-Date).AddDays(-$Days) }
    }
}

# A junction needs no elevation on Windows.
function New-FolderLink {
    param([string]$Path, [string]$Target)
    $null = New-Item -ItemType $(if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }) -Path $Path -Target $Target
}

# A repository in Folder/repo with one commit that no remote has, all of it twenty days old.
function New-OldUnpushedRepo {
    param([string]$Folder)
    Add-TestGitCommit -Path (New-TestGitRepository -Path "$Folder/repo") -Files @{ f = 'x' }
    Set-TestTreeAge -Path $Folder -Days 20
}

# A real run in a child pwsh whose temp, profile and family folder all lie in the sandbox; it must exit 0.
function Invoke-AgentRun {
    param([string]$Sandbox, [string[]]$Switches, [hashtable]$Env = @{})
    $null = New-Item -ItemType Directory -Force -Path "$Sandbox/temp", "$Sandbox/family", "$Sandbox/profile"
    $vars = @{ TEMP = "$Sandbox/temp"; USERPROFILE = "$Sandbox/profile"; CLAUDE_CONFIG_DIR = "$Sandbox/profile/.claude" } + $Env
    $out = Invoke-WithEnv $vars { & pwsh -NoProfile -File $script:reclaim -UserScopeOnly -AgentWork -FamilyFolder "$Sandbox/family" -AllowDuringBuild @Switches 2>&1 | Out-String -Width 400 }
    Assert-Equal 0 $LASTEXITCODE $out
    return $out
}

function Get-Left {
    param([string]$Path)
    (Get-ChildItem -LiteralPath $Path -Force | Sort-Object Name | ForEach-Object Name) -join ' '
}

# A session record as Claude Code writes it; the transcript names Scratch, unless that is empty.
function New-SessionRecord {
    param([string]$Sandbox, [int]$ProcessId, [string]$Id, [string]$Scratch = '', [datetime]$Started = (Get-Date))
    $claude = "$Sandbox/profile/.claude"
    $null = New-Item -ItemType Directory -Force -Path "$claude/sessions", "$claude/projects/p"
    @{ pid = $ProcessId; sessionId = $Id; startedAt = ([DateTimeOffset]$Started).ToUnixTimeMilliseconds() } | ConvertTo-Json | Set-Content -LiteralPath "$claude/sessions/$ProcessId.json"
    # JSON doubles the backslashes of a Windows path.
    $text = if ($Scratch) { "{`"text`":`"C:\\Temp\\claude\\s\\$Scratch\\scratchpad`"}" } else { '{}' }
    Set-Content -LiteralPath "$claude/projects/p/$Id.jsonl" -Value $text
}

# A hub checkout in the family folder that ignores logs/ and names evidence-1 in BACKLOG.md and evidence-2 on another branch only.
function New-HubCheckout {
    param([string]$Path, [string]$Origin = 'https://github.com/Kataglyphis/ANTfrastructure.git')
    $null = New-TestGitRepository -Path $Path
    & git -C $Path remote add origin $Origin
    Add-TestGitCommit -Path $Path -Files @{ '.gitignore' = '/logs'; 'BACKLOG.md' = 'proof: logs/evidence-1/run.txt' }
    & git -C $Path checkout -q -b other 2>$null
    Add-TestGitCommit -Path $Path -Files @{ 'notes.md' = 'see `Evidence-2`' }
    & git -C $Path checkout -q - 2>$null
    New-AgedFiles $Path @('logs/old/sub/f', 'logs/evidence-1/f', 'logs/evidence-2/f', 'logs/evidence-10/f', 'logs/settings.json')
    New-AgedFiles $Path @('logs/recent/f') -Days 10
}

Describe 'Get-ReclaimTreeFacts: one walk answers every question about a tree' {
    It 'finds the newest write, the git trees and the size, and stops at a young entry' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('t/a/b/f', 't/repo/.git/HEAD')
            $facts = Get-ReclaimTreeFacts -Path "$d/t" -YoungerThan (Get-Date).AddDays(-7)
            Assert-False $facts.Young
            Assert-Equal 'repo' ((@($facts.GitTrees) | ForEach-Object { Split-Path -Leaf $_ }) -join '|')
            Assert-True ($facts.Bytes -ge 4) "the size is missing: $($facts.Bytes)"
            (Get-Item -LiteralPath "$d/t/a/b/f").LastWriteTime = (Get-Date).AddDays(-1)
            Assert-True (Get-ReclaimTreeFacts -Path "$d/t" -YoungerThan (Get-Date).AddDays(-7)).Young 'a fresh file deep inside went unseen'
        }
    }

    It 'never walks through a link, and a missing tree is unreadable, not empty' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('t/f')
            New-AgedFiles $d @('elsewhere/repo/.git/HEAD')
            New-FolderLink "$d/t/link" "$d/elsewhere"
            $facts = Get-ReclaimTreeFacts -Path "$d/t"
            Assert-True $facts.Linked 'the link went unseen'
            Assert-Equal 0 $facts.GitTrees.Count 'the walk left the tree through the link'
            Assert-True ([bool](Get-ReclaimTreeFacts -Path "$d/missing").Unreadable) 'a missing tree read as an empty one'
            [IO.Directory]::Delete("$d/t/link")
        }
    }
}

Describe 'Clear-DiskSpace.ps1: the disks and folders it may work on' {
    It 'refuses another drive and a link on the way' {
        Invoke-InTestDir {
            param($d)
            Assert-Equal '' (Get-ReclaimDiskRefusal -Path $d)
            Invoke-WithEnv @{ SystemDrive = 'Q:' } { Assert-Match 'not on the system drive' (Get-ReclaimDiskRefusal -Path $d) }
            if ($IsWindows) { Assert-Match 'not on the system drive' (Get-ReclaimDiskRefusal -Path '\\server\share\folder') }
            New-AgedFiles $d @('real/logs/old/f')
            New-FolderLink "$d/link" "$d/real"
            Assert-Match 'is a link' (Get-ReclaimDiskRefusal -Path "$d/link/logs")
            foreach ($guard in 'Assert-BuildTreeRoots', 'Assert-ScratchRoots') { Assert-Throws { & $guard -Roots @("$d/link/logs") } -MessagePattern 'No reclaim outside the system disk' }
            Assert-Equal 0 @(Get-ReclaimPlan -Rules @((New-AgentFolderRule -Root "$d/link/logs" -AgeDays 1 -What 'fixture'))).Count
            Assert-Equal 0 @(Get-FamilyFolder -Given @("$d/link")).Count
            [IO.Directory]::Delete("$d/link")
        }
    }

    It 'finds the family folder around a checkout, a submodule and an agent worktree' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('fam/app/.git/HEAD', 'fam/app/third_party/hub/.git', 'fam/_agents/task/hub/.git/HEAD', 'fam/app/third_party/hub/w/f', 'fam/_agents/task/hub/w/f')
            Invoke-WithEnv @{ SystemDrive = $(if ($IsWindows) { $env:SystemDrive } else { '/' }); USERPROFILE = "$d/none" } {
                Assert-Equal (Join-Path $d 'fam/app') (@(Get-FamilyFolder -Given @("$d/fam/app") -StartPath $d) -join '|').Replace('/', [IO.Path]::DirectorySeparatorChar) 'a given folder replaces the detection'
                foreach ($start in 'fam/app/third_party/hub/w', 'fam/_agents/task/hub/w') {
                    $found = @(Get-FamilyFolder -StartPath (Join-Path $d $start))
                    Assert-True ($found -contains (Join-Path $d 'fam')) "$start gave $($found -join '|')"
                    Assert-Equal 0 @($found -like '*_agents*').Count
                }
            }
        }
    }

    It 'asks for -UserScopeOnly, since the elevated run has no agent work' {
        $out = & pwsh -NoProfile -File $script:reclaim -AgentWork 2>&1 | Out-String
        Assert-True ($LASTEXITCODE -ne 0) $out
        Assert-Match 'require -UserScopeOnly' $out
    }
}

Describe 'Clear-DiskSpace.ps1 -AgentWork: finished work goes, everything else is kept with its reason' {
    It 'takes old hub logs that no document names, and only in a hub checkout that ignores them' {
        Invoke-InTestDir {
            param($d)
            New-HubCheckout "$d/family/hub"
            New-HubCheckout "$d/family/other" -Origin 'https://github.com/Kataglyphis/OxidANT.git'
            New-HubCheckout "$d/family/tracked"
            Set-Content -LiteralPath "$d/family/tracked/.gitignore" -Value ''
            $out = Invoke-AgentRun $d @()
            Assert-Equal 'evidence-1 evidence-10 evidence-2 old recent settings.json' (Get-Left "$d/family/hub/logs") 'a report deleted something'
            $out = Invoke-AgentRun $d @('-Apply')
            Assert-Equal 'evidence-1 evidence-2 recent settings.json' (Get-Left "$d/family/hub/logs") $out
            Assert-Match 'KEEP - a document names it' $out
            foreach ($repo in 'other', 'tracked') { Assert-True (Test-Path -LiteralPath "$d/family/$repo/logs/old") "$repo lost its logs" }
        }
    }

    It 'keeps every log folder when git cannot tell which ones the documents name' {
        $rule = @{ What = 'agent logs'; Named = $null }
        Assert-Match '^git cannot tell' (Get-ReclaimKeepReason -Path 'x' -Rule $rule -Facts ([AntTreeFacts]::new()))
        Invoke-InTestDir {
            param($d)
            Assert-True ($null -eq (Get-NamedLogFolder -Hub $d -Name @('old'))) 'a folder that is no repository gave an answer'
            New-HubCheckout "$d/hub"
            Assert-Equal 'Evidence-2' ((Get-NamedLogFolder -Hub "$d/hub" -Name @('evidence-2')) -join ' ')
            Set-Content -LiteralPath "$d/hub/.git/packed-refs" -Value 'broken'
            Assert-True ($null -eq (Get-NamedLogFolder -Hub "$d/hub" -Name @('evidence-2'))) 'branches git cannot list were read as none'
        }
    }

    It 'takes no answer from a partial clone that lacks files, and fetches none into it' {
        Invoke-InTestDir {
            param($d)
            New-HubCheckout "$d/hub"
            & git -C "$d/hub" config uploadpack.allowFilter true
            & git clone -q --filter=blob:none "file://$("$d/hub".Replace('\', '/').Insert(0, $(if ($IsWindows) { '/' } else { '' })))" "$d/part" 2>$null
            $before = @(Get-ChildItem -LiteralPath "$d/part/.git/objects" -Recurse -File -Force).Count
            Assert-True ($null -eq (Get-NamedLogFolder -Hub "$d/part" -Name @('evidence-2'))) 'a file git could not read counted as one without the name'
            Assert-Equal $before @(Get-ChildItem -LiteralPath "$d/part/.git/objects" -Recurse -File -Force).Count 'the clone grew'
            Assert-Equal "$env:GIT_NO_LAZY_FETCH" "$([Environment]::GetEnvironmentVariable('GIT_NO_LAZY_FETCH', 'User'))" 'the setting leaked into the session'
        }
    }

    It 'searches the documents only for folders that are old by their own date' {
        Invoke-InTestDir {
            param($d)
            New-HubCheckout "$d/family/hub"
            (Get-Item -LiteralPath "$d/family/hub/logs/evidence-1").LastWriteTime = Get-Date
            $rule = Get-HubLogRule -FamilyFolder @("$d/family")
            Assert-Equal 'Evidence-2' ($rule.Named -join ' ')
        }
    }

    It 'takes finished _agents folders and keeps unfinished ones and links' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('family/_agents/done/f', 'family/_agents/linked/f', 'profile/f')
            New-OldUnpushedRepo "$d/family/_agents/local"
            New-FolderLink "$d/family/_agents/linked/out" "$d/profile"
            (Get-Item -LiteralPath "$d/family/_agents/linked").LastWriteTime = (Get-Date).AddDays(-20)
            $out = Invoke-AgentRun $d @('-Apply')
            foreach ($why in 'commits on no remote', 'it holds a junction or symlink') { Assert-Match $why $out }
            Assert-Equal 'linked local' (Get-Left "$d/family/_agents") $out
            [IO.Directory]::Delete("$d/family/_agents/linked/out")
        }
    }

    It 'keeps unpushed git work and bare repositories that somebody left in plain temp' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('temp/plain/f')
            New-OldUnpushedRepo "$d/temp/work"
            $null = New-TestGitRepository -Path "$d/temp/store/mirror.git" -Bare
            Set-TestTreeAge -Path "$d/temp/store" -Days 20
            $out = Invoke-AgentRun $d @('-Apply')
            Assert-Equal 'store work' (Get-Left "$d/temp") $out
            Assert-Match 'KEEP - a bare repository' $out
        }
    }
}

Describe 'Clear-DiskSpace.ps1: what ended sessions and crashed VMs leave in temp' {
    # Three old scratch folders in each layout, one fresh one, and a folder that is no session's.
    function New-SessionTemp {
        param([string]$Sandbox)
        $old = @('111111111111', '222222222222' | ForEach-Object { "temp/claude/s/$_/scratchpad/f" }) + @('id-a', 'id-b' | ForEach-Object { "temp/claude/0123456789abcdef/$_/tasks/f" })
        New-AgedFiles $Sandbox ($old + 'temp/claude/bundled-skills/tool/f')
        New-AgedFiles $Sandbox @('temp/claude/s/333333333333/scratchpad/f') -Days 2
    }

    It 'takes scratch of ended sessions and keeps that of a running one, its records included' {
        Invoke-InTestDir {
            param($d)
            New-SessionTemp $d
            New-SessionRecord $d $PID 'id-a' '111111111111'
            $out = Invoke-AgentRun $d @('-Apply')
            Assert-Equal '111111111111 333333333333' (Get-Left "$d/temp/claude/s") $out
            Assert-Equal 'id-a' (Get-Left "$d/temp/claude/0123456789abcdef")
            Assert-Equal 'tool' (Get-Left "$d/temp/claude/bundled-skills")
            Assert-Match 'KEEP - its session still runs' $out
        }
    }

    It 'keeps the whole claude folder when all in it is old, since a running session may own a part' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('temp/claude/s/111111111111/scratchpad/f')
            New-SessionRecord $d $PID 'id-a' '111111111111'
            $out = Invoke-AgentRun $d @('-Apply')
            Assert-True (Test-Path -LiteralPath "$d/temp/claude/s/111111111111/scratchpad/f") $out
        }
    }

    It 'keeps what a running session may own when its records name no scratch' {
        Invoke-InTestDir {
            param($d)
            New-SessionTemp $d
            New-SessionRecord $d $PID 'id-x' -Started (Get-Date).AddHours(-1)
            $live = Invoke-WithEnv @{ CLAUDE_CONFIG_DIR = "$d/profile/.claude" } { Get-LiveSession }
            Assert-True ([math]::Abs(($live.UnnamedSince - (Get-Date).AddHours(-1)).TotalMinutes) -lt 5) 'the start of the nameless session was not taken'
            # Linux dates a folder's birth by its oldest known time, so the case is built from what the disk says.
            $born = (Get-Item -LiteralPath "$d/temp/claude/s/222222222222").CreationTime
            $live.UnnamedSince = $born.AddHours(-1)
            Assert-Match 'names no scratch may own it' (Get-LiveSessionReason -Path "$d/temp/claude/s/222222222222" -Live $live)
            $live.UnnamedSince = $born.AddHours(1)
            Assert-Equal '' (Get-LiveSessionReason -Path "$d/temp/claude/s/222222222222" -Live $live)
        }
    }

    It 'takes the scratch of a session whose process is gone, and nothing when the sessions cannot be listed' {
        Invoke-InTestDir {
            param($d)
            New-SessionTemp $d
            $out = Invoke-AgentRun $d @('-Apply')
            Assert-Match 'KEEP - the running sessions cannot be listed' $out
            Assert-Equal '111111111111 222222222222 333333333333' (Get-Left "$d/temp/claude/s")
            # No process has this id: Windows ids are multiples of four, and Linux stops far below.
            New-SessionRecord $d 2147483645 'id-a' '111111111111'
            $out = Invoke-AgentRun $d @('-Apply')
            Assert-Equal '333333333333' (Get-Left "$d/temp/claude/s") $out
        }
    }

    It 'takes crash dumps after a day, and nothing else in their folder' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('temp/wslc-crashes/wsl-crash-1-old.dmp', 'temp/wslc-crashes/saved-state-1.vmrs') -Days 2
            New-AgedFiles $d @('temp/wslc-crashes/wsl-crash-2-new.dmp') -Days 0.5
            $out = Invoke-AgentRun $d @('-Apply')
            Assert-Equal 'saved-state-1.vmrs wsl-crash-2-new.dmp' (Get-Left "$d/temp/wslc-crashes") $out
        }
    }
}

Describe 'Clear-DiskSpace.ps1: the delete itself' {
    # A plan entry that may go, 1 GB in size.
    function New-GoingEntry {
        param([string]$Path, [string]$What)
        [pscustomobject]@{ SizeGB = 1.0; Eligible = $true; Store = $false; Linked = $false; What = $What; Path = $Path }
    }

    It 'asks again whether the work is finished and the session ended' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('id-a/f', 'logs/f')
            $repo = New-TestGitRepository -Path "$d/logs/repo"
            Add-TestGitCommit -Path $repo -Files @{ f = 'x' }
            $entries = foreach ($case in @('id-a', 'session scratch'), @('logs', 'agent logs')) {
                New-GoingEntry -Path (Join-Path $d $case[0]) -What $case[1]
            }
            New-SessionRecord $d $PID 'id-a'
            Invoke-WithEnv @{ CLAUDE_CONFIG_DIR = "$d/profile/.claude" } { $null = Invoke-ReclaimDeletion -Plan $entries -PlannedAt (Get-Date).AddMinutes(5) }
            Assert-True (Test-Path -LiteralPath "$d/id-a/f") 'the scratch of a session that came back went'
            Assert-True (Test-Path -LiteralPath "$d/logs/repo/f") 'work that landed after the plan went'
        }
    }

    It 'leaves a folder whole that changed after the plan, or that a program holds open' {
        Invoke-InTestDir {
            param($d)
            New-AgedFiles $d @('changed/a/f', 'changed/b/f', 'open/a/f', 'open/b/f', 'gone/f')
            $entries = foreach ($name in 'changed', 'open', 'gone') { New-GoingEntry -Path (Join-Path $d $name) -What 'user temp' }
            $planned = (Get-Date).AddMinutes(-1)
            Set-Content -LiteralPath "$d/changed/b/f" -Value 'new work'
            $held = [IO.File]::Open("$d/open/b/f", 'Open', 'Read', 'None')
            try { $result = Invoke-ReclaimDeletion -Plan $entries -PlannedAt $planned } finally { $held.Dispose() }
            Assert-Equal 'a b' (Get-Left "$d/changed") 'the changed folder lost a part'
            Assert-False (Test-Path -LiteralPath "$d/gone") 'an idle folder stayed'
            # Linux renames and deletes under an open handle; Windows, where this runs, refuses.
            if ($IsWindows) { Assert-Equal 'a b' (Get-Left "$d/open") 'the open folder lost a part'; Assert-Equal 1.0 $result.FreedGB }
        }
    }
}
