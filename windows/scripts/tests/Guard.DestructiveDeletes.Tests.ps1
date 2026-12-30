#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# Untested guard regexes read as protection; this file is exempt from the guard, so it may spell the denied shapes verbatim.

$repoRoot = Get-RepoRoot
$guard = Join-Path $repoRoot '.claude\hooks\guard-destructive-deletes.ps1'

function Get-GuardDecision {
    # Returns 'deny', 'ask' or 'allow' (silence = no opinion = allow).
    param([string]$Tool, [string]$Command, [string]$FilePath, [string]$Content)

    $toolInput = @{ }
    if ($Command) { $toolInput['command'] = $Command }
    if ($FilePath) { $toolInput['file_path'] = $FilePath }
    if ($Content) { $toolInput['content'] = $Content }
    $json = @{ tool_name = $Tool; tool_input = $toolInput } | ConvertTo-Json -Depth 6 -Compress

    $out = & $guard -InputJson $json
    if (-not $out) { return 'allow' }
    return ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision
}

# Each case is 'Tool: command', the two fields of the hook input these checks vary.
function Assert-GuardDecision([string]$Expected, [string[]]$Case) {
    foreach ($c in $Case) {
        $tool, $command = $c -split ': ', 2
        Assert-Equal $Expected (Get-GuardDecision -Tool $tool -Command $command) $c
    }
}

# The filler puts the head and tail further apart than the guard's proximity window.
function Join-GuardApart([string]$Head, [string]$Filler, [int]$Repeat, [string]$Tail) {
    return $Head + ($Filler * $Repeat) + $Tail
}

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.GitFixtures.psm1') -ErrorAction Stop

Describe 'guard-destructive-deletes: the protected roots' {

    It 'the guard script exists where the hooks point at it' {
        Assert-True (Test-Path $guard) "guard not found at $guard"
    }

    It 'denies a delete under the user profile (the 2026-08-21 shape)' {
        $c = 'Remove-Item "C:\Users\jonas\AppData\Local\Programs" -Recurse -Force'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'denies a delete under Program Files' {
        $c = 'Remove-Item -LiteralPath "C:\Program Files\Stevedore" -Recurse -Force'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'denies a delete under C:\Windows' {
        $c = 'Remove-Item C:\Windows\Installer\* -Recurse -Force'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'denies a drive-root wildcard delete' {
        $c = 'Remove-Item C:\* -Recurse -Force -ErrorAction SilentlyContinue'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'denies the bash spelling of a profile delete' {
        $c = 'rm -rf /c/Users/jonas/scoop'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'Bash' -Command $c)
    }

    It 'denies a per-user tool directory delete' {
        $c = 'Remove-Item "$env:USERPROFILE\.vscode\extensions" -Recurse -Force'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'denies uninstalling software, however it is spelled' {
        Assert-GuardDecision 'deny' 'Bash: winget uninstall Microsoft.VisualStudioCode', 'PowerShell: scoop uninstall llvm',
            'PowerShell: Get-AppxPackage *foo* | Remove-AppxPackage'
    }

    It 'denies a ProgramData delete outside the container stores' {
        $c = 'Remove-Item C:\ProgramData\Package Cache -Recurse -Force'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }
}

Describe 'guard-destructive-deletes: the reclaimable set still works' {

    It 'lets a container-store husk through as a prompt, never a block' {
        $c = 'Remove-Item "C:\ProgramData\containerd.bak-20260821-101500" -Recurse -Force'
        Assert-Equal 'ask' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'lets the buildkitd store husk through as a prompt, never a block' {
        $c = 'Remove-Item C:\ProgramData\buildkitd.bak-20260821-101500 -Recurse -Force'
        Assert-Equal 'ask' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'carries no repository checkout as reclaimable' {
        # A protected row naming a repo checkout reads as the inverse of the guard's job; re-adding one must be a decision.
        $guardText = Get-Content -Raw -LiteralPath $guard
        $block = [regex]::Match($guardText, '(?s)\$reclaimable = @\((.*?)\n\)').Groups[1].Value
        Assert-False ($block -match 'github') "a repository checkout is listed as reclaimable: $block"
        Assert-False ($block -match 'containerhub') "the renamed repo is still named here: $block"
    }

    It 'does not touch the daemon-level reclaim levers at all' {
        Assert-GuardDecision 'allow' 'PowerShell: buildctl prune --free-storage 900000', 'PowerShell: docker image prune -f',
            'Bash: bash linux/host-config/prune-safe.sh'
    }

    It 'allows the one reclaim command of each host' {
        foreach ($tool in 'Bash', 'PowerShell') {
            Assert-GuardDecision 'allow' "${tool}: pwsh -File windows/scripts/host/Free-BuildDiskSpace.ps1 -Apply", "${tool}: bash linux/host-config/reclaim-build-space.sh --agent"
        }
    }

    It 'asks (does not deny) for a recursive delete inside the repo' {
        $c = 'Remove-Item d:\GitHub\ANTfrastructure\out\build-logs -Recurse -Force'
        Assert-Equal 'ask' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }
}

Describe 'guard-destructive-deletes: no false positives on reading about deletes' {

    It 'stays silent when a delete verb appears only inside a quoted search pattern' {
        $c = 'grep -rn "Remove-Item" --include=*.ps1 windows/ | head -20'
        Assert-Equal 'allow' (Get-GuardDecision -Tool 'Bash' -Command $c)
    }

    It 'stays silent on git rm' {
        Assert-Equal 'allow' (Get-GuardDecision -Tool 'Bash' -Command 'git rm --cached windows/out/stale.log')
    }

    It 'reads ri as a delete only where it is a command, not where it is an option' {
        Assert-GuardDecision 'allow' 'Bash: grep -ri todo /c/Users/jonas/notes', 'Bash: grep -ri todo src/*'
        Assert-GuardDecision 'deny' 'PowerShell: ri C:\Users\jonas\notes -Recurse', 'PowerShell: gci C:\Users\jonas\notes|ri -Force',
            'PowerShell: cd C:\Users\jonas;ri notes -Recurse', 'PowerShell: & {ri C:\Windows\x}'
        Assert-GuardDecision 'ask' 'PowerShell: ri out\logs -Recurse'
    }

    It 'stays silent on an ordinary build invocation' {
        $c = 'pwsh -NoProfile -ExecutionPolicy Bypass -File windows\build.ps1 -Gpu -Stages media,final'
        Assert-Equal 'allow' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }
}

Describe 'guard-destructive-deletes: the copy-paste vector' {

    It 'denies WRITING a script that deletes from a protected root' {
        # A script handed to the user to paste into an elevated shell is a delete too.
        $body = @'
$targets = @("C:\Program Files\Stevedore", "$env:LOCALAPPDATA\Programs")
foreach ($t in $targets) { Remove-Item $t -Recurse -Force }
'@
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'Write' -FilePath 'C:\tmp\free-space.ps1' -Content $body)
    }

    It 'allows writing a store-only cleanup script' {
        $body = @'
Stop-Service buildkitd -Force
Remove-Item "C:\ProgramData\buildkitd.bak-20260821" -Recurse -Force
Start-Service buildkitd
'@
        Assert-Equal 'allow' (Get-GuardDecision -Tool 'Write' -FilePath 'C:\tmp\reset-store.ps1' -Content $body)
    }
}

function Invoke-ReclaimFixture {
    param([string]$ScriptPath, [switch]$ApplyChanges, [switch]$PlanUnsafe, [switch]$FreshUnsafe, [switch]$DaemonPrune,
        [switch]$Store, [switch]$HuskFails)

    . $ScriptPath
    $fixture = @{ Deleted = @(); Husks = @(); Daemons = @(); Scans = 0; Rules = @(); Messages = @() }
    $settings = @{ Apply = $ApplyChanges; StoreHusksOnly = -not $DaemonPrune; NoDaemonPrune = $false; AllowDuringBuild = $false; TempOlderThanDays = 7; KeepGB = 100 }
    foreach ($setting in $settings.GetEnumerator()) { Set-Variable -Name $setting.Key -Value $setting.Value -Scope Local }
    function Say { param($m, $c); $fixture.Messages += $m }
    function Get-ReclaimPlan {
        param($Rules)
        $fixture.Rules = @($Rules)
        $path = if ($Store) { 'C:\ProgramData\Docker.bak-20200101-000000' } else { 'C:\Windows\Temp\scratch-fixture' }
        [pscustomobject]@{ Path = $path; What = 'fixture'; AgeDays = 30; SizeGB = 1; Linked = [bool]$PlanUnsafe; Store = [bool]$Store
            Eligible = -not $PlanUnsafe; Reason = $(if ($PlanUnsafe) { 'fixture refusal' } else { '' }) }
    }
    function Remove-StoreHusk {
        param($Path, [switch]$UseBackupPrivileges)
        if ($HuskFails) { throw 'fixture husk failure' }
        $fixture.Husks += "${Path}:$UseBackupPrivileges"
        [pscustomobject]@{ Files = 1; Directories = 1; Links = 0; Bytes = 1GB }
    }
    function Test-Protected { param($Path); return $false }
    function Test-HasReparsePoint { param($Path); $fixture.Scans++; return [bool]$FreshUnsafe }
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
    [pscustomobject]@{ ExitCode = $result; Deleted = @($fixture.Deleted); Husks = @($fixture.Husks); Daemons = @($fixture.Daemons); Scans = $fixture.Scans; Rules = $fixture.Rules; Messages = $fixture.Messages }
}

Describe 'Clear-DiskSpace.ps1: what it cleans, and what it refuses to' {

    # Dot-sourcing gives the functions without running anything.
    $reclaim = Join-Path $repoRoot 'windows\scripts\host\Clear-DiskSpace.ps1'
    . $reclaim

    # Both fixtures offer their scratch-* entries through the same rule, rooted at their own sandbox.
    $scratchRule = @{ Leaf = 'scratch-*'; Kind = 'Directory'; MinAgeDays = 7; What = 'fixture' }

    It 'refuses every protected root, and the drive roots' {
        foreach ($p in @('C:\', 'D:\', 'C:\Program Files', 'C:\Program Files (x86)', 'C:\Windows',
                'C:\Users', 'C:\ProgramData', $env:USERPROFILE, $env:LOCALAPPDATA, $env:APPDATA)) {
            Assert-True (Test-Protected $p) "protected root not refused: $p"
        }
    }

    It 'still permits the genuinely reclaimable paths' {
        foreach ($p in @('C:\ProgramData\containerd.bak-20260821-101500',
                (Join-Path $env:TEMP 'some-stale-dir'),
                'C:\Windows\Temp\stale')) {
            Assert-False (Test-Protected $p) "reclaimable path wrongly refused: $p"
        }
    }

    It 'the rule table covers temp and layers but never programs or compile caches' {
        $rules = Get-ReclaimRules -TempAgeDays 7
        $roots = ($rules | ForEach-Object { $_.Root }) -join ' | '
        Assert-Match 'Temp' $roots 'no temp rule - the cleanup does not cover temp files'
        Assert-Match 'ProgramData' $roots 'no container-store rule'
        foreach ($never in @('Program Files', 'sccache', 'ccache', '\.cargo', '\.vscode', 'scoop', 'Downloads', 'Package Cache')) {
            Assert-False ($roots -match $never) "the allowlist reaches something it must never touch: $never"
        }
        # Every live-directory rule must be age-gated, the husks by their rename stamp.
        foreach ($r in ($rules | Where-Object { $_.Root -match 'Temp' })) {
            Assert-True ($r.MinAgeDays -ge 1) "temp rule is not age-gated: $($r.Root)"
        }
    }

    It 'store-husks-only selects exactly the three existing renamed stores' {
        $rules = @(Get-ReclaimRules -StoreHusksOnly)
        Assert-Equal 3 $rules.Count
        Assert-Equal 'buildkitd.bak-*|containerd.bak-*|Docker.bak-*' (($rules.Leaf | Sort-Object) -join '|')
        foreach ($rule in $rules) {
            Assert-Equal 'C:\ProgramData' $rule.Root
            Assert-Equal 'Directory' $rule.Kind
            Assert-Equal 7 $rule.MinAgeDays
            Assert-True $rule.Store "the husk rule lost its store flag: $($rule.Leaf)"
        }
    }

    It 'store-husks-only reports without deleting or calling either daemon' {
        $result = Invoke-ReclaimFixture -ScriptPath $reclaim -Store
        Assert-Equal 0 $result.ExitCode
        Assert-Equal 0 ($result.Deleted.Count + $result.Husks.Count)
        Assert-Equal 0 $result.Daemons.Count
        Assert-Equal 3 $result.Rules.Count
    }

    It 'store-husks-only apply deletes a husk without following links and without daemon GC' {
        $result = Invoke-ReclaimFixture -ScriptPath $reclaim -ApplyChanges -Store
        Assert-Equal 0 $result.ExitCode
        Assert-Equal 'C:\ProgramData\Docker.bak-20200101-000000:True' ($result.Husks -join '|')
        Assert-Equal 0 $result.Deleted.Count 'a store husk reached the link-following Remove-Item'
        Assert-Equal 0 $result.Daemons.Count
        Assert-Equal 0 $result.Scans 'a husk is unlinked node by node, so the whole-tree link scan is not its gate'
        Assert-Equal 3 $result.Rules.Count
    }

    It 'keeps an ineligible husk and fails loudly when a husk deletion fails' {
        $kept = Invoke-ReclaimFixture -ScriptPath $reclaim -ApplyChanges -Store -PlanUnsafe
        Assert-Equal 0 $kept.ExitCode
        Assert-Equal 0 ($kept.Deleted.Count + $kept.Husks.Count)
        $failed = Invoke-ReclaimFixture -ScriptPath $reclaim -ApplyChanges -Store -HuskFails
        Assert-Equal 1 $failed.ExitCode 'a failed husk deletion ended green'
    }

    It 'keeps the daemon report read-only until Apply, then prunes before deleting' {
        $report = Invoke-ReclaimFixture -ScriptPath $reclaim -DaemonPrune
        Assert-Equal 'docker:system df' ($report.Daemons -join ',')
        Assert-Equal 0 $report.Deleted.Count

        $apply = Invoke-ReclaimFixture -ScriptPath $reclaim -DaemonPrune -ApplyChanges
        Assert-Equal 'docker:system df,buildctl:prune --free-storage 107375,docker:image prune -f' ($apply.Daemons -join ',')
        Assert-Equal 'C:\Windows\Temp\scratch-fixture' ($apply.Deleted -join ',')
        Assert-Equal 1 $apply.Scans 'the link scan no longer runs right before a Remove-Item'
    }

    It 'refuses an unreadable descendant rather than treating it as link-free' {
        $unsafe = & {
            . (Get-ScriptFunctionDefinition -ScriptPath $reclaim -FunctionName 'Test-HasReparsePoint')
            Set-Item -LiteralPath 'Function:local:Get-Item' -Value { param($LiteralPath, [switch]$Force, $ErrorAction); [pscustomobject]@{ Attributes = [IO.FileAttributes]::Directory; PSIsContainer = $true } }
            Set-Item -LiteralPath 'Function:local:Get-ChildItem' -Value {
                [CmdletBinding()]
                param($LiteralPath, [switch]$Recurse, [switch]$Force, $Attributes)
                Write-Error 'fixture descendant access denied' -Category PermissionDenied
            }
            Test-HasReparsePoint 'C:\ProgramData\Docker.bak-fixture'
        }
        Assert-True $unsafe 'an incomplete traversal was accepted as safe'
    }

    It 'never deletes a candidate already marked unsafe by the plan' {
        $result = Invoke-ReclaimFixture -ScriptPath $reclaim -ApplyChanges -PlanUnsafe
        Assert-Equal 0 $result.ExitCode
        Assert-Equal 0 $result.Deleted.Count
    }

    It 'rechecks immediately before deletion and refuses a newly unsafe tree' {
        $result = Invoke-ReclaimFixture -ScriptPath $reclaim -ApplyChanges -FreshUnsafe
        Assert-Equal 0 $result.ExitCode
        Assert-Equal 1 $result.Scans
        Assert-Equal 0 $result.Deleted.Count
    }

    It 'age-gates: work in flight survives, stale entries are candidates' {
        $sandbox = New-TestDir -Prefix 'reclaim-age-'
        try {
            $fresh = New-Item -ItemType Directory -Path (Join-Path $sandbox 'scratch-fresh') -Force
            $stale = New-Item -ItemType Directory -Path (Join-Path $sandbox 'scratch-stale') -Force
            Set-TestItemAge -Item $stale -Days 30

            $plan = Get-ReclaimPlan -Rules @($scratchRule + @{ Root = $sandbox })
            $paths = @($plan | ForEach-Object { $_.Path })

            Assert-True ($paths -contains $stale.FullName) 'a 30-day-old entry was not offered'
            Assert-False ($paths -contains $fresh.FullName) 'a FRESH entry was offered - work in flight would be deleted'
        } finally {
            Remove-TestDir -Path $sandbox
        }
    }

    It 'takes a copy that kept its old write times as young as the copy' {
        Invoke-InTestDir {
            param($d)
            $week = (Get-Date).AddDays(-7)
            Set-Content -LiteralPath "$d/f" -Value 'x'
            Set-TestTreeAge -Path $d -Days 30
            foreach ($path in "$d/f", $d) { Assert-False (Get-ReclaimTreeFacts -Path $path -YoungerThan $week).Young }
            (Get-Item -LiteralPath "$d/f").CreationTime = Get-Date
            foreach ($path in "$d/f", $d) { Assert-True (Get-ReclaimTreeFacts -Path $path -YoungerThan $week).Young 'what came today looks old' }
        }
    }

    It 'marks a candidate containing a junction so the delete skips it' {
        $sandbox = New-TestDir -Prefix 'reclaim-link-'
        $husk = Join-Path $sandbox 'scratch-linked'
        New-Item -ItemType Directory -Path $husk -Force | Out-Null
        $link = Join-Path $husk 'tunnel'
        # Counted BEFORE the tunnel exists, for the canary test below.
        $script:profileEntriesBefore = @(Get-ChildItem -LiteralPath $env:USERPROFILE -Force -ErrorAction SilentlyContinue).Count
        try {
            # A junction into a protected root: the exact tunnel shape.
            $null = New-Item -ItemType Junction -Path $link -Target $env:USERPROFILE -ErrorAction Stop
            Set-TestItemAge -Item (Get-Item -LiteralPath $husk -Force) -Days 30

            Assert-True (Test-HasReparsePoint $husk) 'the junction inside the candidate was not detected'

            $plan = Get-ReclaimPlan -Rules @($scratchRule + @{ Root = $sandbox })
            $entry = $plan | Where-Object { $_.Path -eq $husk } | Select-Object -First 1
            Assert-NotNull $entry 'the fixture candidate did not resolve'
            Assert-True $entry.Linked 'the candidate was NOT marked as linked - a delete would tunnel into the profile'
        } finally {
            # Remove the junction ITSELF first, never its contents.
            if (Test-Path -LiteralPath $link) { [IO.Directory]::Delete($link) }
            Remove-TestDir -Path $sandbox
        }
    }

    It 'the user profile is still intact after the junction fixture' {
        # Catches a teardown deleting through the junction: AppData exists on every profile, and the entry count may only grow.
        Assert-True (Test-Path -LiteralPath $env:USERPROFILE) 'the user profile is gone'
        Assert-True (Test-Path -LiteralPath (Join-Path $env:USERPROFILE 'AppData')) 'the profile was emptied through a junction'
        Assert-NotNull $script:profileEntriesBefore 'the junction fixture never ran, so this canary proves nothing'
        $after = @(Get-ChildItem -LiteralPath $env:USERPROFILE -Force -ErrorAction SilentlyContinue).Count
        Assert-True ($after -ge $script:profileEntriesBefore) `
            "the profile lost entries through the junction ($script:profileEntriesBefore -> $after)"
    }

    It 'is report-only by default and never deletes without -Apply' {
        Assert-True (Test-Path $reclaim) "reclaim script not found at $reclaim"
        $raw = Get-Content -Raw $reclaim
        # The deletion loop must stay below the -Apply gate, where the report path has already exited.
        $main = (Get-ScriptFunctionDefinition -ScriptPath $reclaim -FunctionName 'Invoke-FreeDiskSpace').ToString()
        $applyGate = $main.IndexOf('if (-not $Apply)')
        $delete = $main.IndexOf('Invoke-ReclaimDeletion')
        Assert-True ($applyGate -gt 0) 'the -Apply gate is gone'
        Assert-True ($delete -gt $applyGate) 'the deletion loop now runs ABOVE the -Apply gate'
        Assert-Equal 2 ([regex]::Matches($raw, '\bInvoke-ReclaimDeletion\b').Count) 'the deletion loop gained a caller'
        Assert-Equal 1 ([regex]::Matches($raw, 'Remove-Item -LiteralPath').Count) 'a Remove-Item appeared outside the deletion loop'
        Assert-Equal 2 ([regex]::Matches($raw, '\bRemove-StoreHusk\b').Count) 'the husk delete gained a caller'
        Assert-Equal 1 ([regex]::Matches($raw, '\bRemove-HostTreeNoFollow\b').Count) 'the no-follow delete gained a caller'
        Assert-Match 'Remove-Item -LiteralPath \$t\.Path' (Get-ScriptFunctionDefinition -ScriptPath $reclaim -FunctionName 'Invoke-ReclaimDeletion').ToString()
    }

    It 'honours the linked flag at delete time, not just in the report' {
        $raw = Get-Content -Raw $reclaim
        Assert-Match 'Test-HasReparsePoint' $raw 'the reparse-point check is gone from the reclaim script'
        Assert-Match '\$t\.Linked' $raw 'the delete loop no longer honours the reparse-point check'
        Assert-Match 'Test-ReclaimTargetRefused \$t ' (Get-ScriptFunctionDefinition -ScriptPath $reclaim -FunctionName 'Invoke-ReclaimDeletion').ToString() 'the delete loop no longer re-checks the protected roots'
        Assert-Match 'Test-Protected \$Entry\.Path' (Get-ScriptFunctionDefinition -ScriptPath $reclaim -FunctionName 'Test-ReclaimTargetRefused').ToString() 'the refusal no longer asks the protected roots'
    }

    It 'runs on pwsh 7 like the rest of the repo' {
        Assert-Match '(?m)^#requires -Version 7\.0' (Get-Content -Raw $reclaim) 'the reclaim script is not pinned to pwsh 7'
    }
}

Describe 'guard-destructive-deletes: the hook is actually registered' {

    It 'project settings wire the guard into PreToolUse' {
        $settings = Join-Path $repoRoot '.claude\settings.json'
        Assert-True (Test-Path $settings) 'project .claude\settings.json is missing'
        $raw = Get-Content -Raw $settings
        Assert-Match 'guard-destructive-deletes' $raw 'the guard is not registered as a hook'
        Assert-Match 'PreToolUse' $raw 'the guard is not registered on PreToolUse'
    }

    It 'no settings file hands out a blanket delete permission' {
        # The allow rule that let the wipe run without a prompt.
        foreach ($f in @('.claude\settings.json', '.claude\settings.local.json')) {
            $p = Join-Path $repoRoot $f
            if (-not (Test-Path $p)) { continue }
            $raw = Get-Content -Raw $p
            # Materialised: under StrictMode a member access on an empty MatchCollection throws.
            $blanket = @([regex]::Matches($raw, '"(?:PowerShell|Bash)\((?:Remove-Item|rm)\s\*\)"') |
                    ForEach-Object { $_.Value })
            Assert-Equal 0 $blanket.Count "$f still allow-lists a blanket delete: $($blanket -join ', ')"
        }
    }
}

Describe 'guard-destructive-deletes: the GPU-driver pattern is proximity-scoped' {

    # The vendor-word pattern is not path-shaped, so it needs a delete verb within 200 characters, not on the same line.

    It 'denies deleting a GPU driver directory outside the standard roots' {
        $c = 'Remove-Item -Recurse -Force D:\NVIDIA\DisplayDriver'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'denies it when the path is assigned on an earlier line (why not same-line)' {
        $c = "`$stale = `"D:\AMD\Adrenalin\cache`"`nRemove-Item -Recurse -Force `$stale"
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }

    It 'denies a script written for the user to paste (the 2026-08-21 vector)' {
        $c = "# free some space`nRemove-Item -Recurse -Force 'C:\Program Files\NVIDIA Corporation'"
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'Write' -FilePath 'cleanup.ps1' -Content $c)
    }

    It 'allows prose naming a GPU vendor far from an unrelated delete-shaped flag' {
        # A container run example whose --rm matches \brm\b, with a vendor word far away.
        $c = Join-GuardApart 'An ENABLED AMD RDNA4 dGPU makes every RUN-layer finalize fail.' "`nfiller prose to push the two apart. " 40 `
            "`n    nerdctl run -it --rm ghcr.io/example/image:tag"
        Assert-Equal 'allow' (Get-GuardDecision -Tool 'Write' -FilePath 'docs\notes.md' -Content $c)
    }

    It 'still denies when the vendor word and the delete are close together' {
        $c = 'To reclaim space, Remove-Item -Recurse C:\radeon-cache and reboot.'
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'Write' -FilePath 'docs\notes.md' -Content $c)
    }

    It 'keeps the path-shaped patterns unscoped (a profile delete needs no proximity)' {
        $c = Join-GuardApart '$target = "C:\Users\jonas\AppData\Local\Programs"' "`n# commentary " 60 "`nRemove-Item -Recurse -Force `$target"
        Assert-Equal 'deny' (Get-GuardDecision -Tool 'PowerShell' -Command $c)
    }
}
