#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
    A CMake product's Windows build: its configurations, gates, portable bundle, staged tests and MSIX, from one settings file.
.DESCRIPTION
    The consumer's scripts\windows\Build-Windows.ps1 imports the module with its hook functions, then calls this script with its
    parameters. The settings file names the configurations, the sections that run and the hooks; see docs/cmake-product-build.md.
    Exit code 0 is green, 1 is a failed step; a refusal before the log opens throws.
.PARAMETER RepoRoot
    The consumer checkout; empty is the current directory.
.PARAMETER SettingsFile
    Read instead of <RepoRoot>\scripts\windows\Build-Windows.config.psd1, and ahead of BUILD_WINDOWS_CONFIG.
.PARAMETER Configurations
    Configurations from Build.Order, as a list or comma-separated, or all.
.PARAMETER Variant
    A product variant: its build dirs, fast-directory subdir and dist dir gain -<Variant>.
.PARAMETER HookArguments
    Named values the consumer's hooks read as $Product.Arguments.
#>
[CmdletBinding()]
param(
    [string]$RepoRoot = '',
    [string]$SettingsFile = '',
    [Alias('BuildTargets')][string[]]$Configurations = @('all'),
    [string]$WorkspaceDir = '',
    [string]$TargetArch = '',
    [string]$Variant = '',
    [string]$LogDir = '',
    [string]$FastBuildDir = '',
    [string]$LlvmBinPath = '',
    [switch]$SkipFormat,
    # Rewrite instead of only reporting drift where the settings check; a repo-wide sweep collides with work in flight.
    [switch]$ApplyFormat,
    [Alias('SkipClangTidy')][switch]$SkipTidy,
    [switch]$SkipTests,
    [switch]$SkipPerfTests,
    [switch]$SkipMsix,
    [switch]$SkipBuild,
    [switch]$VerboseBuild,
    [switch]$DisableSccache,
    [ValidateRange(0, 1024)][int]$ParallelJobs = 0,
    [switch]$StageTests,
    [switch]$WarningCensus,
    # Past a failed critical step too, so one local run lists every failure; the exit code is still 1.
    [switch]$ContinueOnError,
    # Instruments Tests.Row with Coverage.ConfigureArgs and reports its test run's line cover; needs a Coverage section.
    [switch]$Coverage,
    # Builds Pgo.Row instrumented, runs Pgo.Train and merges its profiles into Pgo.Profile; nothing is packaged.
    [switch]$PgoTrain,
    # The profile -PgoTrain writes and a build reads, instead of Pgo.Profile.
    [string]$PgoProfile = '',
    [hashtable]$HookArguments = @{}
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not $RepoRoot) { $RepoRoot = (Get-Location).Path }
. (Join-Path $PSScriptRoot '..' 'modules' 'Initialize-CiEnvironment.ps1')
Initialize-CiEnvironment -ScriptRoot $PSScriptRoot -Modules @('WindowsScripts.Shared', 'WindowsBuild.Common', 'WindowsConfig.Common',
    'WindowsToolchain.Common', 'WindowsUv.Common', 'WindowsFormatting.Common', 'WindowsCMake.Common', 'WindowsClang.Common',
    'WindowsTesting.Common', 'WindowsTargetArch.Common', 'WindowsCrossBundle.Common', 'WindowsPeHardening.Common', 'WindowsMsix.Common',
    'WindowsMsix.Signing', 'WindowsWebDav.Common', 'WindowsCMakeProduct.Common')

$settings = Read-CmakeProductSettings -RepoRoot $RepoRoot -Path $SettingsFile
# The hub modules the consumer's hooks call, imported here: a forced import from inside a module would unload its callers' copies.
foreach ($module in @(Get-ConfigValue -Config $settings.Config -Path 'Hooks.HubModules' | Where-Object { "$_" })) {
    Import-Module (Join-Path $PSScriptRoot '..' 'modules' "$module.psm1") -DisableNameChecking -ErrorAction Stop
}
$hooks = Import-CmakeProductHooks -Settings $settings
$options = @{}
foreach ($name in $MyInvocation.MyCommand.Parameters.Keys) {
    if ($name -notin [System.Management.Automation.PSCmdlet]::CommonParameters) { $options[$name] = Get-Variable -Name $name -ValueOnly }
}
$product = New-CmakeProductState -Settings $settings -RepoRoot $RepoRoot -Options $options -Hooks $hooks
Assert-CmakeProductSelection -Product $product
$null = Invoke-CmakeProductHook -Product $product -Point 'Validate'
exit (Invoke-CmakeProduct -Product $product)
