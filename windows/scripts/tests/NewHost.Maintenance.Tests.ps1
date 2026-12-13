#requires -Version 7.0
# NOT covered: the installer itself, an elevated token or the scheduler; Stevedore.Delegation.Install covers the installer's target logic.

Describe 'Install-NewHost: delegated maintenance step' {
    It 'previews without -Apply, installs or upgrades with -Apply -Replace, honours the skip and fails on a refused setup' {
        $state = New-TestCallState @{ Code = 0 }
        $prelude = @'
function Write-HostMaintenanceMessage { param($Message, $Color) }
function Invoke-MaintenanceInstaller { param([string[]]$Arguments) $State.Calls.Add($Arguments -join ' '); $State.Code }
'@
        $cases = @(
            @{ Find = "@('-Replace') + "; Replace = '@() + '; Expected = 'always replaces' }
            @{ Find = 'if (-not $Preview) {'; Replace = 'if ($true) {'; Expected = 'never applies' }
            @{ Find = "if (`$Skip) { Write-HostMaintenanceMessage 'maintenance: skipped (-SkipMaintenance)'; return }"; Replace = ''; Expected = 'must not run the installer' }
            @{ Find = 'if ($code -ne 0) {'; Replace = 'if ($false) {'; Expected = 'expected an exception' }
        )
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/host/Install-NewHost.ps1' -FunctionName 'Invoke-StepMaintenance' -Prelude $prelude -FixtureState $state -IncludeControl -Case $cases -Body {
            param($State)
            $State.Calls.Clear(); $State.Code = 0
            Invoke-MutStepMaintenance -Preview $true -Skip $false
            Invoke-MutStepMaintenance -Preview $false -Skip $false
            Assert-Equal '-Replace|-Replace -Apply' ($State.Calls -join '|') 'a preview never applies and an install always replaces'
            Invoke-MutStepMaintenance -Preview $false -Skip $true
            Assert-Equal 2 $State.Calls.Count '-SkipMaintenance must not run the installer'
            $State.Code = 1
            Assert-Throws { Invoke-MutStepMaintenance -Preview $false -Skip $false } -MessagePattern 'setup failed \(1\)'
        }
    }

    It 'runs the step once, with the run''s own report mode and skip switch' {
        $calls = @(Get-TestScriptCommands -ScriptPath 'windows/scripts/host/Install-NewHost.ps1' -Name Invoke-StepMaintenance)
        Assert-TestAstCommand -Command $calls -Text 'Invoke-StepMaintenance -Preview $ReportOnly.IsPresent -Skip $SkipMaintenance.IsPresent' -Unconditional
    }
}
