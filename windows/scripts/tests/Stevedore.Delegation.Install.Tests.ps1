#requires -Version 7.0
# NOT covered: a real elevated token, the scheduler service, protected copies or the archive move itself.

Describe 'Delegated maintenance installation target' {
    $installScript = 'windows/scripts/host/Install-StevedoreMaintenance.ps1'
    $adminFake = 'function Assert-DelegatedMaintenanceAdministrator { param($Reason) $State.Calls.Add(''admin'') }'
    $trustedFake = 'function Assert-DelegatedMaintenancePath { param($Path, [switch]$Trusted) $State.Calls.Add("trusted:$Trusted") }'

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
function Get-DelegatedMaintenanceLayout { [pscustomobject]@{ Root = $State.Root; Folder = '\ANTfrastructureMaintenanceV2'; Task = 'ReclaimBuildStorage' } }
function Test-DelegatedMaintenanceTaskActive { param($Task) $Task.Active }
function Test-Path { param($LiteralPath) $false }
function Move-Item { param($LiteralPath, $Destination, $ErrorAction) $State.Calls.Add('archive:' + ($Destination -creplace '\d{8}T\d{6}\d{7}Z$', 'STAMP')) }
function Connect-DelegatedMaintenanceScheduler {
    $folder = [pscustomobject]@{}
    $folder | Add-Member -MemberType ScriptMethod -Name GetTasks -Value { param($Flags) $State.Tasks }
    $folder | Add-Member -MemberType ScriptMethod -Name DeleteTask -Value { param($Name, $Flags) $State.Calls.Add("task:$Name") }
    $folder | Add-Member -MemberType ScriptMethod -Name DeleteFolder -Value { param($Name, $Flags) $State.Calls.Add("folder:$Name") }
    $service = [pscustomobject]@{ Folder = $folder }
    $service | Add-Member -MemberType ScriptMethod -Name GetFolder -Value { param($Path) $this.Folder }
    return $service
}
function Get-DelegatedMaintenanceFolder { param($Service, $Path) $Service.GetFolder($Path) }
'@ -join "`n"
        $exercise = {
            param($State)
            $newTasks = { param([bool]$Active) @('InspectBuildStorage', 'ReclaimBuildStorage' | ForEach-Object { [pscustomobject]@{ Name = $_; Enabled = $true; Active = $Active } }) }
            $State.Tasks = & $newTasks $false; $State.Calls.Clear()
            $preview = Revoke-MutDelegatedMaintenance
            Assert-Equal 'preview|admin|trusted:True' ('{0}|{1}' -f $preview.state, ($State.Calls -join '|')) 'a preview must change nothing'
            $State.Calls.Clear()
            $applied = Revoke-MutDelegatedMaintenance -Apply
            $archived = 'archive:C:\fixture\ANTfrastructure Maintenance v2.revoked-STAMP'
            Assert-Equal "revoked-and-archived|admin|trusted:True|task:InspectBuildStorage|task:ReclaimBuildStorage|folder:ANTfrastructureMaintenanceV2|$archived" ('{0}|{1}' -f $applied.state, ($State.Calls -join '|'))
            Assert-Equal 'False|False' (($State.Tasks | ForEach-Object Enabled) -join '|') 'tasks are disabled before they are deleted'
            $State.Tasks = & $newTasks $true; $State.Calls.Clear()
            Assert-Throws { $null = Revoke-MutDelegatedMaintenance } -MessagePattern 'Maintenance is active'
            $State.Tasks = @([pscustomobject]@{ Name = 'Other'; Enabled = $true; Active = $false }); $State.Calls.Clear()
            Assert-Throws { $null = Revoke-MutDelegatedMaintenance -Apply } -MessagePattern 'Unexpected tasks exist'
            Assert-Equal 'admin|trusted:True' ($State.Calls -join '|') 'a refused revocation must change nothing'
        }
        $cases = @(
            @{ Find = "if (-not `$Apply) { return"; Replace = 'if ($false) { return'; Expected = 'a preview must change nothing' }
            @{ Find = "foreach (`$task in `$tasks) { if (Test-DelegatedMaintenanceTaskActive `$task) { throw 'Maintenance is active; nothing stopped or removed.' } }"; Replace = ''; Expected = 'expected an exception' }
            @{ Find = "if (@(`$tasks | Where-Object { `$_.Name -cnotin @('InspectBuildStorage', `$layout.Task) }).Count) { throw 'Unexpected tasks exist; no revocation performed.' }"; Replace = ''; Expected = 'expected an exception' }
            @{ Find = 'Set-DelegatedMaintenanceTasksEnabled $tasks $false'; Replace = ''; Expected = 'disabled before they are deleted' }
        )
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Security.psm1' -FunctionName 'Revoke-DelegatedMaintenance', 'Set-DelegatedMaintenanceTasksEnabled' `
            -Prelude $prelude -FixtureState $state -Case $cases -IncludeControl -Body $exercise
    }

    It 'resolves the carried values and the runtime before the preview, and the target before any payload is copied or a task is registered' {
        $ast = Get-TestScriptAst -ScriptPath (Join-Path (Get-RepoRoot) $installScript)
        $top = @($ast.EndBlock.Statements | ForEach-Object { $_.Extent.Text })
        $steps = @('Get-InstallCarryOver', 'Get-InstallRuntimeFile', 'Get-InstallPreview', 'Initialize-InstallTarget', 'Copy-InstallPayload', 'Write-DelegatedMaintenanceManifest', 'Read-DelegatedMaintenanceManifest', 'Register-InstallTask')
        $order = @($steps | ForEach-Object {
            $name = $_
            @(0..($top.Count - 1) | Where-Object { $top[$_] -match ('\b' + [regex]::Escape($name) + '\b') -and $top[$_] -notmatch '^function ' })[0]
        })
        Assert-Equal (($order | Sort-Object) -join ',') ($order -join ',') 'installation steps must keep their order'
        Assert-Equal $steps.Count @($order | Where-Object { $null -ne $_ }).Count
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
}
