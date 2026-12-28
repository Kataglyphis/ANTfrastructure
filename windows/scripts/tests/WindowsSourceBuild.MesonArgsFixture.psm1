#requires -Version 7.0
# One It per meson argument, so each mutation of Get-GstMesonSetupArgs reds the case that names it.

Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -DisableNameChecking -ErrorAction Stop

function Invoke-GstMesonSetupArgCases {
    <#
    .SYNOPSIS
    Runs one It per argument Get-GstMesonSetupArgs must carry (Carried) or must not carry (Refused); keys are the text after -D, values the test names.
    #>
    param([Collections.IDictionary]$Carried = @{}, [Collections.IDictionary]$Refused = @{})
    $definition = { "$(Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-GstreamerFromSource.ps1' -FunctionName 'Get-GstMesonSetupArgs')" }
    foreach ($arg in $Carried.Keys) {
        It $Carried[$arg] { Assert-True ([bool]((& $definition) -match "'-D$arg'")) "the setup args carry $arg" }
    }
    foreach ($arg in $Refused.Keys) {
        It $Refused[$arg] { Assert-False ([bool]((& $definition) -match "'-D$arg")) "no $arg argument" }
    }
}

function Get-GstMesonSetupFixture {
    # Placeholder paths and empty extras: enough for Get-GstMesonSetupArgs to return its own arguments.
    return @{ resolvedBuildDir = 'b'; gstSrcDir = 's'; resolvedInstallDir = 'i'; gstCrossArg = ''; linkArgElems = ''
        requiredPlugins = @(); gpuEnv = @{}; mesonCrossArgs = @(); MesonSetupArgs = @() }
}

Export-ModuleMember -Function Invoke-GstMesonSetupArgCases, Get-GstMesonSetupFixture
