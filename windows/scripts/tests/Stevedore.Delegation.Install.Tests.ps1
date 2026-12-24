#requires -Version 7.0
# NOT covered: a real elevated token, the scheduler service, protected copies or the archive move itself.

Describe 'Delegated maintenance installation target' {
    $installScript = 'windows/scripts/host/Install-StevedoreMaintenance.ps1'
    $adminFake = 'function Assert-DelegatedMaintenanceAdministrator { param($Reason) $State.Calls.Add(''admin'') }'
    $trustedFake = 'function Assert-DelegatedMaintenancePath { param($Path, [switch]$Trusted) $State.Calls.Add("trusted:$Trusted") }'

    Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
    $helperPrelude = Get-DelegationHelperPrelude

    It 'installs fresh, archives an old installation only with -Replace and refuses one left in place' {
        $state = New-TestCallState @{ Exists = $false; Archives = $true
            Layout = [pscustomobject]@{ Root = 'C:\fixture\ANTfrastructure Maintenance v2'; Folder = '\ANTfrastructureMaintenanceV2' } }
        $prelude = $adminFake, @'
function Test-Path { param($LiteralPath) $State.Exists }
function Revoke-DelegatedMaintenance { param([switch]$Apply) $State.Calls.Add("revoke:$Apply"); if ($State.Archives) { $State.Exists = $false } }
function Connect-DelegatedMaintenanceScheduler { $State.Calls.Add('scheduler'); 'service' }
function Get-DelegatedMaintenanceFolder { param($Service, $Path) $null }
'@ -join "`n"
        $cases = @(
            @{ Find = 'if ($Replace -and (Test-Path -LiteralPath $Layout.Root))'; Replace = 'if ($false)'; Expected = 'exists=True replace=True archives=True' }
            @{ Find = 'if ($Replace -and (Test-Path -LiteralPath $Layout.Root))'; Replace = 'if ($Replace)'; Expected = 'exists=False replace=True' }
            @{ Find = "if (Test-Path -LiteralPath `$Layout.Root) { throw 'Installation already exists"; Replace = "if (`$false) { throw 'Installation already exists"; Expected = 'exists=True replace=False' }
            @{ Find = "Assert-DelegatedMaintenanceAdministrator 'One-time installation requires an actual Administrator PowerShell 7.'"; Replace = ''; Expected = 'exists=False replace=True' }
        )
        Invoke-TestFunctionMutations -ScriptPath $installScript -FunctionName 'Initialize-InstallTarget' -Prelude $prelude -FixtureState $state -IncludeControl -Case $cases -Body {
            param($State)
            foreach ($case in @(
                @{ Exists = $false; Replace = $true; Archives = $true; Expected = 'admin|scheduler' }
                @{ Exists = $false; Replace = $false; Archives = $true; Expected = 'admin|scheduler' }
                @{ Exists = $true; Replace = $true; Archives = $true; Expected = 'admin|revoke:True|scheduler' }
                @{ Exists = $true; Replace = $false; Archives = $true; Expected = 'refused' }
                @{ Exists = $true; Replace = $true; Archives = $false; Expected = 'refused' }
            )) {
                $State.Exists = $case.Exists; $State.Archives = $case.Archives; $State.Calls.Clear()
                $outcome = try { $null = Initialize-MutInstallTarget $State.Layout $case.Replace; $State.Calls -join '|' }
                catch { if ($_.Exception.Message -match 'already exists; re-run with -Replace') { 'refused' } else { throw } }
                Assert-Equal $case.Expected $outcome "exists=$($case.Exists) replace=$($case.Replace) archives=$($case.Archives)"
            }
        }
    }

    It 'revokes only idle known tasks, archives the installation and changes nothing in a preview' {
        $state = New-TestCallState @{ Tasks = @(); Root = 'C:\fixture\ANTfrastructure Maintenance v2' }
        $prelude = $adminFake, $trustedFake, @'
function Get-DelegatedMaintenanceLayout { [pscustomobject]@{ Root = $State.Root; Folder = '\ANTfrastructureMaintenanceV2'; Task = 'ReclaimBuildStorage'; OneShotTask = 'ReclaimBuildStorageOneShot' } }
function Test-DelegatedMaintenanceTaskActive { param($Task) $Task.Active }
function Test-Path { param($LiteralPath) $false }
function Move-Item { param($LiteralPath, $Destination, $ErrorAction) $State.Calls.Add('archive:' + ($Destination -creplace '\d{8}T\d{6}\d{7}Z$', 'STAMP')) }
function Connect-DelegatedMaintenanceScheduler {
    $folder = [pscustomobject]@{}
    $folder | Add-Member -MemberType ScriptMethod -Name GetTasks -Value { param($Flags) $State.Tasks }
    $folder | Add-Member -MemberType ScriptMethod -Name DeleteTask -Value { param($Name, $Flags) $State.Calls.Add("task:$Name") }
    $folder | Add-Member -MemberType ScriptMethod -Name DeleteFolder -Value { param($Name, $Flags) $State.Calls.Add("folder:$Name") }
    New-DelegationFixtureFolderService $folder
}
function Get-DelegatedMaintenanceFolder { param($Service, $Path) $Service.GetFolder($Path) }
'@ -join "`n"
        $exercise = {
            param($State)
            $newTasks = { param([bool]$Active) @(@('InspectBuildStorage', 'ReclaimBuildStorage', 'ReclaimBuildStorageOneShot') | ForEach-Object { [pscustomobject]@{ Name = $_; Enabled = $true; Active = $Active } }) }
            $State.Tasks = & $newTasks $false; $State.Calls.Clear()
            $preview = Revoke-MutDelegatedMaintenance
            Assert-Equal 'preview|admin|trusted:True' ('{0}|{1}' -f $preview.state, ($State.Calls -join '|')) 'a preview must change nothing'
            $State.Calls.Clear()
            $applied = Revoke-MutDelegatedMaintenance -Apply
            $archived = 'archive:C:\fixture\ANTfrastructure Maintenance v2.revoked-STAMP'
            Assert-Equal "revoked-and-archived|admin|trusted:True|task:InspectBuildStorage|task:ReclaimBuildStorage|task:ReclaimBuildStorageOneShot|folder:ANTfrastructureMaintenanceV2|$archived" ('{0}|{1}' -f $applied.state, ($State.Calls -join '|'))
            Assert-Equal 'False|False|False' (($State.Tasks | ForEach-Object Enabled) -join '|') 'tasks are disabled before they are deleted'
            $State.Tasks = & $newTasks $true; $State.Calls.Clear()
            Assert-Throws { $null = Revoke-MutDelegatedMaintenance } -MessagePattern 'Maintenance is active'
            $State.Tasks = @([pscustomobject]@{ Name = 'Other'; Enabled = $true; Active = $false }); $State.Calls.Clear()
            Assert-Throws { $null = Revoke-MutDelegatedMaintenance -Apply } -MessagePattern 'Unexpected tasks exist'
            Assert-Equal 'admin|trusted:True' ($State.Calls -join '|') 'a refused revocation must change nothing'
        }
        $cases = @(
            @{ Find = "if (-not `$Apply) { return"; Replace = 'if ($false) { return'; Expected = 'a preview must change nothing' }
            @{ Find = "foreach (`$task in `$tasks) { if (Test-DelegatedMaintenanceTaskActive `$task) { throw 'Maintenance is active; nothing stopped or removed.' } }"; Replace = ''; Expected = 'expected an exception' }
            @{ Find = "if (@(`$tasks | Where-Object { `$_.Name -cnotin @('InspectBuildStorage', `$layout.Task, `$layout.OneShotTask) }).Count) { throw 'Unexpected tasks exist; no revocation performed.' }"; Replace = ''; Expected = 'expected an exception' }
            @{ Find = 'Set-DelegatedMaintenanceTasksEnabled $tasks $false'; Replace = ''; Expected = 'disabled before they are deleted' }
        )
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Security.psm1' -FunctionName 'Revoke-DelegatedMaintenance', 'Set-DelegatedMaintenanceTasksEnabled' `
            -Prelude $prelude -FixtureState $state -Case $cases -IncludeControl -Body $exercise
    }

    It 'resolves the carried values and the runtime before the preview, and the target before any payload is copied or a task is registered' {
        $ast = Get-TestScriptAst -ScriptPath (Join-Path (Get-RepoRoot) $installScript)
        $top = @($ast.EndBlock.Statements | ForEach-Object { $_.Extent.Text })
        $steps = @('Get-InstallCarryOver', 'Get-InstallOneShotFile', 'Get-InstallBundleSha', 'Get-InstallRuntimeFile', 'Get-InstallPreview', 'Initialize-InstallTarget', 'Copy-InstallPayload', 'New-InstallManifest', 'Write-DelegatedMaintenanceManifest', 'Read-DelegatedMaintenanceManifest', 'Register-InstallTask')
        $order = @($steps | ForEach-Object {
            $name = $_
            @(0..($top.Count - 1) | Where-Object { $top[$_] -match ('\b' + [regex]::Escape($name) + '\b') -and $top[$_] -notmatch '^function ' })[0]
        })
        Assert-Equal (($order | Sort-Object) -join ',') ($order -join ',') 'installation steps must keep their order'
        Assert-Equal $steps.Count @($order | Where-Object { $null -ne $_ }).Count
    }

    It 'registers two recurring tasks and adds one separately approved one-shot task only with a plan' {
        $prelude = @(
            "function Get-DelegatedMaintenanceSddl { param(`$ReaderSid, [switch]`$Task, [switch]`$OneShot) if (`$OneShot) { 'one-shot-sddl' } else { 'sddl' } }"
            (Get-DelegationTaskStubPrelude -RecordAssertion)
            'function Set-DelegatedMaintenanceTasksEnabled { param($Tasks, $Enabled) }'
            (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Security.psm1' -FunctionName 'Register-DelegatedMaintenanceTask').ToString()
        ) -join "`n"
        Invoke-TestFunctionMutations -ScriptPath $installScript -FunctionName 'Register-InstallTask' -Prelude $prelude -IncludeControl -Body {
            $folder = [pscustomobject]@{}
            $folder | Add-Member -MemberType ScriptMethod -Name CreateFolder -Value { param($Name, $Sddl) $this }
            $folder | Add-Member -MemberType ScriptMethod -Name RegisterTaskDefinition -Value {
                param($Name, $Definition, $Flags, $User, $Unused, $Logon, $Sddl)
                $task = [pscustomobject]@{ Name = $Name; Definition = $Definition; Sddl = $Sddl }
                $task | Add-Member -MemberType ScriptMethod -Name SetSecurityDescriptor -Value { param($Sddl, $Flags) $this.Sddl = $Sddl }
                return $task
            }
            $service = New-DelegationFixtureFolderService $folder
            $layout = New-DelegationFixtureLayout -Folder '\ANTfrastructureMaintenanceV2'
            $hash = 'a' * 64
            $withPlan = @(Register-MutInstallTask $service $layout 'S-1-5-21-1-2-3-1001' $hash)
            Assert-Equal 'InspectBuildStorage|ReclaimBuildStorage|ReclaimBuildStorageOneShot' ($withPlan.Name -join '|') 'one-shot task registered'
            Assert-Equal 'True|False|False' (($withPlan.Definition.ReportOnly) -join '|') 'only inspection is a preview'
            Assert-Equal '' $withPlan[0].Definition.Approval 'approval stays on one-shot action'
            Assert-Equal '' $withPlan[1].Definition.Approval 'approval stays on one-shot action'
            Assert-Equal $hash $withPlan[2].Definition.Approval 'approval stays on one-shot action'
            Assert-Equal 'sddl|sddl|one-shot-sddl' ($withPlan.Sddl -join '|') 'only the one-shot task uses the read-only reader ACL'
            Assert-Equal 'False|False|True' ($withPlan.AssertedOneShot -join '|') 'the one-shot ACL is verified on the third task'
            $withoutPlan = @(Register-MutInstallTask $service $layout 'S-1-5-21-1-2-3-1001')
            Assert-Equal 'InspectBuildStorage|ReclaimBuildStorage' ($withoutPlan.Name -join '|') 'two tasks without a plan'
        } -Case @(
            @{ Find = 'if ($OneShotApprovalSha256) { $names += $Layout.OneShotTask }'; Replace = 'if ($false) { $names += $Layout.OneShotTask }'; Expected = 'one-shot task registered' },
            @{ Find = "`$approval = if (`$oneShot) { `$OneShotApprovalSha256 } else { '' }"; Replace = "`$approval = ''"; Expected = 'approval stays on one-shot action' },
            @{ Find = "`$approval = if (`$oneShot) { `$OneShotApprovalSha256 } else { '' }"; Replace = "`$approval = `$OneShotApprovalSha256"; Expected = 'approval stays on one-shot action' },
            @{ Find = '$taskSddl = if ($oneShot) { Get-DelegatedMaintenanceSddl $ReaderSid -Task -OneShot } else { $folderSddl }'; Replace = '$taskSddl = $folderSddl'; Expected = 'only the one-shot task uses the read-only reader ACL' },
            @{ Find = 'Assert-DelegatedMaintenanceTask $task $definition $ReaderSid -OneShot:$oneShot'; Replace = 'Assert-DelegatedMaintenanceTask $task $definition $ReaderSid'; Expected = 'the one-shot ACL is verified on the third task' }
        )
    }

    It 'carries the installed reader and store over a -Replace unless they are passed again' {
        Invoke-TestFunctionMutations -ScriptPath $installScript -FunctionName 'Get-InstallCarryOver' -Prelude $trustedFake -FixtureState (New-TestCallState) -IncludeControl -Case @(
            @{ Find = '-not $Replace -or '; Replace = ''; Expected = 'a fresh install carries nothing' }
            @{ Find = '$Bound.ContainsKey($pair[0]) -or '; Replace = ''; Expected = 'an explicit reader wins' }
            @{ Find = 'Assert-DelegatedMaintenancePath $path -Trusted'; Replace = ''; Expected = 'read only from a trusted path' }
        ) -Body {
            param($State)
            Invoke-InTestDir {
                param($dir)
                $layout = [pscustomobject]@{ Root = $dir }
                $manifest = Join-Path $dir 'installed.json'
                Set-Content -LiteralPath $manifest -Value (@{ schema = 1; reader_sid = 'S-1-5-21-1-2-3-1001'; store_root = 'D:\buildkitd' } | ConvertTo-Json)
                $render = { param($Carried) @($Carried.Keys | ForEach-Object { "$_=$($Carried[$_])" }) -join ';' }
                $State.Calls.Clear()
                Assert-Equal 'ReaderSid=S-1-5-21-1-2-3-1001;StoreRoot=D:\buildkitd' (& $render (Get-MutInstallCarryOver $layout $true @{})) 'a replace keeps the installed reader and store'
                Assert-Equal 'trusted:True' ($State.Calls -join '|') 'the old manifest is read only from a trusted path'
                Assert-Equal 'StoreRoot=D:\buildkitd' (& $render (Get-MutInstallCarryOver $layout $true @{ ReaderSid = 'S-1-5-21-9-9-9-1001' })) 'an explicit reader wins'
                Assert-Equal '' (& $render (Get-MutInstallCarryOver $layout $false @{})) 'a fresh install carries nothing'
                Remove-Item -LiteralPath $manifest
                Assert-Equal '' (& $render (Get-MutInstallCarryOver $layout $true @{})) 'nothing installed, nothing carried'
            }
        }
    }

    It 'validates and hashes an optional one-shot plan before installation' {
        $prelude = 'Import-Module (Join-Path (Get-RepoRoot) ''windows/scripts/modules/WindowsStevedoreDelegation.Security.psm1'') -ErrorAction Stop'
        $exercise = {
            Invoke-InTestDir {
                param($dir)
                $identity = [pscustomobject]@{ tag = 'docker.io/local/kataglyphis:bk-windows-torch-rocm'; manifest = 'sha256:' + ('a' * 64); config = 'sha256:' + ('b' * 64) }
                $plan = Join-Path $dir 'one-shot.json'
                Set-Content -LiteralPath $plan -Encoding utf8 -Value (@{ schema = 1; images = @($identity) } | ConvertTo-Json -Depth 5)
                $file = Get-MutInstallOneShotFile $plan
                Assert-Equal 'one-shot-images.json' $file.path
                Assert-Equal $identity.tag $file.identities[0].Tag 'plan identity'
                Assert-Equal (Get-FileHash -LiteralPath $plan -Algorithm SHA256).Hash.ToLowerInvariant() $file.sha256 'plan hash'
                $outcome = try { $none = @(Get-MutInstallOneShotFile ''); if ($none.Count) { 'returned' } else { 'empty' } } catch { 'refused' }
                Assert-Equal 'empty' $outcome 'no plan'
                Set-Content -LiteralPath $plan -Encoding utf8 -Value (@{ schema = 1; images = @() } | ConvertTo-Json)
                Assert-Throws { Get-MutInstallOneShotFile $plan } -MessagePattern 'One-shot plan is empty'
                Set-Content -LiteralPath $plan -Encoding utf8 -Value (@{ schema = 1; images = @([pscustomobject]@{ tag = $identity.tag; manifest = 'sha256:invalid'; config = $identity.config }) } | ConvertTo-Json -Depth 5)
                Assert-Throws { Get-MutInstallOneShotFile $plan } -MessagePattern 'manifest ID is invalid'
            }
        }
        Invoke-TestFunctionMutations -ScriptPath $installScript -FunctionName 'Get-InstallOneShotFile' -Prelude $prelude -IncludeControl -Body $exercise -Case @(
            @{ Find = 'if (-not $Path) { return }'; Replace = 'if ($false) { return }'; Expected = 'no plan' },
            @{ Find = "if (-not `$identities.Count) { throw 'One-shot plan is empty.' }"; Replace = "if (`$false) { throw 'One-shot plan is empty.' }"; Expected = 'expected an exception' },
            @{ Find = '(Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()'; Replace = "('0' * 64)"; Expected = 'plan hash' }
        )
    }

    It 'pins the plan into the bundle and writes or clears schema 3 identities' {
        $exercise = {
            Invoke-InTestDir {
                param($dir)
                $files = @(
                    [pscustomobject]@{ path = 'Clear-DiskSpace.ps1'; sha256 = 'a' * 64 },
                    [pscustomobject]@{ path = 'one-shot-images.json'; sha256 = 'b' * 64 }
                )
                $sha = Get-MutInstallBundleSha $files
                $expected = '7d6c7ae668e81e1e1c0712312859a041a49e376d84020dc86b560e7b10c5a01c'
                Assert-Equal $expected $sha 'bundle includes plan'
                $identity = New-DelegationFixtureImage 'local/kataglyphis:bk-windows-torch-rocm' 'a'
                $manifest = New-MutInstallManifest -ReaderSid 'S-1-5-21-1-2-3-1001' -StoreRoot 'D:\buildkitd' -BundleSha $sha `
                    -OneShotIdentities @($identity) -InstalledFiles $files -Tools @()
                Assert-Equal 3 $manifest.schema 'schema 3'
                Assert-Equal 1 $manifest.one_shot.Count 'plan identities'
                Assert-Equal $identity.Config $manifest.one_shot[0].Config
                $cleared = New-MutInstallManifest -ReaderSid 'S-1-5-21-1-2-3-1001' -StoreRoot 'D:\buildkitd' -BundleSha $sha `
                    -OneShotIdentities @() -InstalledFiles $files[0] -Tools @()
                $roundTrip = $cleared | ConvertTo-Json -Depth 6 | ConvertFrom-Json
                Assert-True ($roundTrip.one_shot -is [Array]) 'an empty plan stays a JSON array'
                Assert-Equal 0 $roundTrip.one_shot.Count 'replace without a plan clears earlier identities'
                $layout = [pscustomobject]@{ Root = Join-Path $dir 'missing' }
                $preview = Get-MutInstallPreview -Layout $layout -BundleSha $sha -ReaderSid 'S-1-5-21-1-2-3-1001' -StoreRoot 'D:\buildkitd' `
                    -CarriedOver @() -Replace $false -OneShotCount 1 -OneShotSha256 $files[1].sha256
                Assert-Equal 'preview-not-installed' $preview.state
                Assert-Equal 1 $preview.one_shot_images 'preview count'
                Assert-Equal $files[1].sha256 $preview.one_shot_sha256
                Assert-False $preview.timers
            }
        }
        Invoke-TestFunctionMutations -ScriptPath $installScript -FunctionName 'Get-InstallBundleSha', 'New-InstallManifest', 'Get-InstallPreview' -Prelude $helperPrelude -IncludeControl -Body $exercise -Case @(
            @{ Find = '"$($_.path) $($_.sha256)"'; Replace = '"$($_.path)"'; Expected = 'bundle includes plan' },
            @{ Find = 'schema = 3'; Replace = 'schema = 2'; Expected = 'schema 3' },
            @{ Find = 'one_shot = $OneShotIdentities'; Replace = 'one_shot = @()'; Expected = 'plan identities' },
            @{ Find = 'one_shot_images = $OneShotCount'; Replace = 'one_shot_images = 0'; Expected = 'preview count' }
        )
    }

    It 'loads the real installer import loop in a clean process' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) $installScript))
        $probeFor = {
            param([string]$Source)
            $import = [regex]::Match($Source, '(?ms)^foreach \(\$moduleFile in @\([^)]+\)\) \{\r?\n.*?^\}')
            if (-not $import.Success) { return [pscustomobject]@{ ExitCode = 1; Output = 'installer import loop not found' } }
            $root = ConvertTo-TestPwshLiteral -Value (Join-Path (Get-RepoRoot) 'windows/scripts')
            $child = "`$ErrorActionPreference = 'Stop'`n`$scriptRoot = $root`n" + $import.Value + "`n(ConvertTo-HostSha256Hex 'abc')`n"
            Invoke-TestPwshProbe -Source $child
        }
        $probe = & $probeFor $text
        Assert-Equal 0 $probe.ExitCode $probe.Output
        Assert-Equal 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' $probe.Output 'the clean entry point imports the hash helper'
        $missing = & $probeFor ($text.Replace("'WindowsHostMaintenance.Common.psm1', ", ''))
        Assert-TestPwshFailure -Probe $missing -Pattern 'ConvertTo-HostSha256Hex' -Reason 'removing the direct common import must fail'
        $broken = & $probeFor ($text.Replace('"modules\$moduleFile"', '"missing\$moduleFile"'))
        Assert-TestPwshFailure -Probe $broken -Pattern 'missing' -Reason 'a broken installer module path must fail'
    }
}
