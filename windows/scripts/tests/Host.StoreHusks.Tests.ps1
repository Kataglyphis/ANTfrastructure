#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
# NOT covered: ACL-protected layer files, the SYSTEM token, the real C:\ProgramData husks or Docker volume metadata beyond the volumes folder.

function New-StoreHuskFixture {
    param([Parameter(Mandatory)][string]$Root, [string]$Name = 'Docker.bak-20260821-171434', [switch]$Volume)
    $husk = New-HostHuskTreeFixture -Root $Root -Name $Name
    if ($Volume) { $null = New-Item -ItemType Directory -Path (Join-Path $husk.Path 'volumes\pubcache\_data') -Force }
    return $husk
}

# Every verdict mutation lifts the same chain, so a new helper in it is added once.
function Invoke-StoreHuskVerdictMutations {
    param([Parameter(Mandatory)][hashtable[]]$Case, [Parameter(Mandatory)][scriptblock]$Body)
    $lifted = @('Get-StoreHuskPolicy', 'Get-StoreHuskStamp', 'Get-StoreHuskOwner', 'Get-StoreHuskVolumes', 'New-StoreHuskVerdict', 'Get-StoreHuskVerdict')
    Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/host/Clear-DiskSpace.ps1' -FunctionName $lifted -Case $Case -IncludeControl -Body $Body
}

# The creator's token decides the owner (the user, or Administrators when elevated), so the fixture trusts what it made.
function Get-StoreHuskFixtureOwner {
    param([Parameter(Mandatory)][string]$Path)
    return (Get-Acl -LiteralPath $Path).GetOwner([Security.Principal.SecurityIdentifier]).Value
}

function Get-StoreHuskFixtureVerdict {
    param([Parameter(Mandatory)][string]$Path, [string[]]$TrustedOwner = @(Get-StoreHuskFixtureOwner $Path))
    Get-StoreHuskVerdict -Path $Path -Now ([datetime]'2026-12-13T12:00:00') -TrustedOwner $TrustedOwner
}

function Invoke-StoreHuskUnreadable {
    param([Parameter(Mandatory)][scriptblock]$Verdict)
    Invoke-InTestDir -FixtureArgumentList @(, $Verdict) {
        param($dir, $Verdict)
        $husk = New-StoreHuskFixture $dir
        $owner = Get-StoreHuskFixtureOwner $husk.Path
        $acl = Get-Acl -LiteralPath $husk.Path
        $deny = [Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.WindowsIdentity]::GetCurrent().User, 'ListDirectory', 'Deny')
        $acl.AddAccessRule($deny)
        Set-Acl -LiteralPath $husk.Path -AclObject $acl
        try { $verdict = & $Verdict $husk.Path $owner }
        finally { $null = $acl.RemoveAccessRule($deny); Set-Acl -LiteralPath $husk.Path -AclObject $acl }
        Assert-Equal 'False' ([string]$verdict.Eligible) 'an unreadable husk must never be eligible'
        Assert-Match '^contents unreadable' $verdict.Reason
    }
}

function Invoke-StoreHuskPlan {
    param($State)
    Invoke-InTestDir -FixtureArgumentList @(, $State) {
        param($dir, $State)
        $old = New-StoreHuskFixture $dir -Name 'Docker.bak-20200101-000000'
        $young = New-StoreHuskFixture $dir -Name ('containerd.bak-' + (Get-Date).AddDays(-1).ToString('yyyyMMdd-HHmmss'))
        $null = New-StoreHuskFixture $dir -Name 'buildkitd.bak-20200101-000000' -Volume
        $State.Owner = Get-StoreHuskFixtureOwner $old.Path
        $rule = @{ Root = $dir; Leaf = '*.bak-*'; Kind = 'Directory'; MinAgeDays = 7; Store = $true; What = 'fixture husk' }
        $plan = @(Get-MutReclaimPlan -Rules @($rule))
        $rows = @($plan | Sort-Object Path | ForEach-Object { '{0}={1}:{2}' -f (Split-Path $_.Path -Leaf).Split('.')[0], $_.Eligible, ($_.Reason -replace ' \d+([.,]\d+)? days ago', ' N days ago') })
        Assert-Equal 'buildkitd=False:holds named volumes: pubcache|containerd=False:renamed N days ago; kept 7 days for recovery|Docker=True:' ($rows -join '|') 'the store plan carries each husk''s own verdict'
        Assert-Equal $old.Path @(Select-MutStoreHuskPlan -Plan $plan -HuskPath @($old.Path))[0].Path
        Assert-Throws { Select-MutStoreHuskPlan -Plan $plan -HuskPath @($young.Path) } -MessagePattern 'not eligible'
    }
}

Describe 'Store husks: which renamed stores may go, and how they are removed' {
    BeforeAll {
        . (Join-Path (Get-RepoRoot) 'windows\scripts\host\Clear-DiskSpace.ps1')
        Import-Module (Join-Path $PSScriptRoot 'HostMaintenance.Fixture.psm1') -ErrorAction Stop
        . (Get-HostTestFileFunctions 'windows/scripts/tests/Host.StoreHusks.Tests.ps1')
    }

    It 'gives every store rule the recovery window and keeps it under ProgramData' {
        $policy = Get-StoreHuskPolicy
        Assert-Equal 7 $policy.RecoveryDays
        Assert-Equal 'S-1-5-18|S-1-5-32-544' ($policy.TrustedOwner -join '|')
        foreach ($rule in @(Get-ReclaimRules -StoreHusksOnly)) {
            Assert-True $rule.Store "not marked as a store husk: $($rule.Leaf)"
            Assert-Equal $policy.RecoveryDays $rule.MinAgeDays "no recovery window: $($rule.Leaf)"
        }
        Assert-False (@(Get-ReclaimRules) | Where-Object { $_['Store'] -and $_.Root -ne 'C:\ProgramData' }) 'a store rule escaped ProgramData'
    }

    It 'keeps a young husk, a link, a foreign owner, a bad stamp and Docker volumes' {
        Invoke-InTestDir {
            param($dir)
            $old = New-StoreHuskFixture $dir
            $verdict = Get-StoreHuskFixtureVerdict $old.Path
            Assert-True $verdict.Eligible "an old trusted husk was kept: $($verdict.Reason)"
            Assert-Equal 113.8 $verdict.AgeDays
            $young = New-StoreHuskFixture $dir -Name 'containerd.bak-20261210-120000'
            Assert-Match 'recovery' (Get-StoreHuskFixtureVerdict $young.Path).Reason
            Assert-Match 'owner' (Get-StoreHuskFixtureVerdict $old.Path -TrustedOwner 'S-1-5-18').Reason
            $volume = New-StoreHuskFixture $dir -Name 'docker.bak-20260101-000000' -Volume
            Assert-Match 'volumes: pubcache' (Get-StoreHuskFixtureVerdict $volume.Path).Reason
            $badStamp = New-Item -ItemType Directory -Path (Join-Path $dir 'buildkitd.bak-20261399-000000')
            Assert-Match 'stamp' (Get-StoreHuskFixtureVerdict $badStamp.FullName).Reason
            $link = Join-Path $dir 'containerd.bak-20200101-000000'
            $null = New-Item -ItemType Junction -Path $link -Target $old.Path
            Assert-Match 'link' (Get-StoreHuskFixtureVerdict $link).Reason
            [IO.Directory]::Delete($link)
        }
    }

    It 'deletes an eligible husk without following its junctions and rechecks first' {
        Invoke-InTestDir {
            param($dir)
            $young = New-StoreHuskFixture $dir -Name 'Docker.bak-20261212-000000'
            $me = Get-StoreHuskFixtureOwner $young.Path
            Assert-Throws { Remove-StoreHusk -Path $young.Path -Now ([datetime]'2026-12-13T12:00:00') -TrustedOwner $me } -MessagePattern 'recovery'
            Assert-True (Test-Path -LiteralPath (Join-Path $young.Path 'windowsfilter\layer\Files\f.txt')) 'a refused husk lost files'
            $husk = New-StoreHuskFixture $dir
            $stats = Remove-StoreHusk -Path $husk.Path -Now ([datetime]'2026-12-13T12:00:00') -TrustedOwner $me
            Assert-False (Test-Path -LiteralPath $husk.Path) 'the eligible husk survived'
            Assert-True (Test-Path -LiteralPath $husk.Keep) 'the delete followed a junction out of the husk'
            Assert-Equal '1|1|4' ('{0}|{1}|{2}' -f $stats.Files, $stats.Links, $stats.Directories)
        }
    }

    It 'selects explicit husk paths only from the eligible store plan' {
        $plan = @(
            New-HostHuskRecord 'C:\ProgramData\Docker.bak-20260821-171434'
            New-HostHuskRecord 'C:\ProgramData\containerd.bak-20261212-000000' -Reason 'renamed 1 days ago; kept 7 days for recovery'
            New-HostHuskRecord 'C:\Windows\Temp\stale' -NotStore
        )
        Assert-Equal 3 @(Select-StoreHuskPlan -Plan $plan -HuskPath @()).Count
        Assert-Equal $plan[0].Path @(Select-StoreHuskPlan -Plan $plan -HuskPath @('c:\programdata\docker.bak-20260821-171434'))[0].Path
        Assert-Throws { Select-StoreHuskPlan -Plan $plan -HuskPath @($plan[1].Path) } -MessagePattern 'not eligible'
        Assert-Throws { Select-StoreHuskPlan -Plan $plan -HuskPath @($plan[2].Path) } -MessagePattern 'not an allow-listed store husk'
        Assert-Throws { Select-StoreHuskPlan -Plan $plan -HuskPath @($plan[0].Path, $plan[0].Path.ToUpperInvariant()) } -MessagePattern 'Duplicate'
        Assert-Throws { Select-StoreHuskPlan -Plan @() -HuskPath @($plan[0].Path) } -MessagePattern 'not an allow-listed store husk'
    }

    It 'mutation-tests the recovery window, the owner check and the volume check' {
        $cases = @(
            @{ Find = 'if ($age -lt $MinAgeDays)'; Replace = 'if ($false)'; Expected = 'recovery' }
            @{ Find = 'if ($owner -cnotin $TrustedOwner)'; Replace = 'if ($false)'; Expected = 'owner' }
            @{ Find = 'if ($volumes.Count)'; Replace = 'if ($false)'; Expected = 'volumes' }
        )
        $exercise = {
            Invoke-InTestDir {
                param($dir)
                $now = [datetime]'2026-12-13T12:00:00'
                $young = New-StoreHuskFixture $dir -Name 'containerd.bak-20261210-120000'
                $me = Get-StoreHuskFixtureOwner $young.Path
                Assert-Match 'recovery' (Get-MutStoreHuskVerdict -Path $young.Path -Now $now -TrustedOwner $me).Reason
                $old = New-StoreHuskFixture $dir
                Assert-Match 'owner' (Get-MutStoreHuskVerdict -Path $old.Path -Now $now -TrustedOwner 'S-1-5-18').Reason
                $volume = New-StoreHuskFixture $dir -Name 'docker.bak-20260101-000000' -Volume
                Assert-Match 'volumes' (Get-MutStoreHuskVerdict -Path $volume.Path -Now $now -TrustedOwner $me).Reason
            }
        }
        Invoke-StoreHuskVerdictMutations -Case $cases -Body $exercise
    }

    It 'keeps a husk whose contents cannot be listed' {
        $cases = @(
            @{ Find = "catch { return New-StoreHuskVerdict `$Path ('contents unreadable: ' + `$_.Exception.Message) `$age }"; Replace = 'catch { $volumes = @() }'; Expected = 'never be eligible' }
            @{ Find = 'Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction Stop'; Replace = 'Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction SilentlyContinue'; Expected = 'never be eligible' }
        )
        Invoke-StoreHuskVerdictMutations -Case $cases -Body { Invoke-StoreHuskUnreadable { param($path, $owner) Get-MutStoreHuskVerdict -Path $path -Now ([datetime]'2026-12-13T12:00:00') -TrustedOwner $owner } }
    }

    It 'plans a store rule with each husk''s own verdict, and the selection refuses an ineligible one' {
        $state = [pscustomobject]@{ Owner = ''; TreeModule = Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.TreeDelete.psm1'; CommonModule = Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.Common.psm1' }
        $prelude = "Import-Module `$State.TreeModule -ErrorAction Stop`nImport-Module `$State.CommonModule -ErrorAction Stop`nfunction Test-Elevated { `$false }`nfunction Get-StoreHuskPolicy { [pscustomobject]@{ RecoveryDays = 7; TrustedOwner = @(`$State.Owner) } }"
        $lifted = @('Get-ReclaimPlan', 'New-ReclaimPlanEntry', 'Get-StoreHuskStamp', 'Get-StoreHuskOwner', 'Get-StoreHuskVolumes', 'New-StoreHuskVerdict', 'Get-StoreHuskVerdict',
            'Get-StoreHuskSizeGB', 'Select-StoreHuskPlan')
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/host/Clear-DiskSpace.ps1' -FunctionName $lifted -Prelude $prelude -FixtureState $state -IncludeControl -Body { param($State) Invoke-StoreHuskPlan $State } -Case @(
            @{ Find = 'Eligible = $verdict.Eligible; Reason = $verdict.Reason'; Replace = 'Eligible = $true; Reason = '''''; Expected = 'carries each husk''s own verdict' }
        )
    }
}
