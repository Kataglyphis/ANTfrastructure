#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -DisableNameChecking -ErrorAction Stop

function Invoke-TestGitCommand {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$ArgumentList)
    $output = @(& git -C $Path @ArgumentList 2>&1)
    $code = $LASTEXITCODE
    if ($code -ne 0) { throw "Fixture git $($ArgumentList -join ' ') failed with exit ${code}: $($output -join [Environment]::NewLine)" }
    $output
}

function Set-TestGitIdentity {
    param([Parameter(Mandatory)][string]$Path, [string]$UserName = 'Fixture', [string]$UserEmail = 'fixture@example.invalid')
    $null = Invoke-TestGitCommand -Path $Path -ArgumentList @('config', '--local', 'user.email', $UserEmail)
    $null = Invoke-TestGitCommand -Path $Path -ArgumentList @('config', '--local', 'user.name', $UserName)
}

function New-TestGitRepository {
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$InitialBranch = 'main',
        [string]$UserName = 'Fixture', [string]$UserEmail = 'fixture@example.invalid', [switch]$Bare, [string]$CloneFrom = '')
    $root = [IO.Directory]::CreateDirectory($Path).FullName
    $arguments = if ($CloneFrom) { @('clone', '--quiet', $CloneFrom, '.') } else { @('init', '--quiet') }
    if ($Bare) { $arguments += '--bare' }
    if ($InitialBranch -and -not $CloneFrom) { $arguments += "--initial-branch=$InitialBranch" }
    $null = Invoke-TestGitCommand -Path $root -ArgumentList $arguments
    Set-TestGitIdentity -Path $root -UserName $UserName -UserEmail $UserEmail
    return $root
}

function Add-TestGitCommit {
    param([Parameter(Mandatory)][string]$Path, [Collections.IDictionary]$Files = @{}, [string]$Message = 'fixture', [switch]$PassThru)
    Write-TestFileTree -Root $Path -Files $Files
    $null = Invoke-TestGitCommand -Path $Path -ArgumentList @('add', '-A')
    $null = Invoke-TestGitCommand -Path $Path -ArgumentList @('commit', '--quiet', '-m', $Message)
    if ($PassThru) { Invoke-TestGitCommand -Path $Path -ArgumentList @('rev-parse', 'HEAD') }
}

function Set-TestItemAge {
    # Dates one file or folder that many days back, its birth included: a file made today is young whatever its write time says.
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][double]$Days)
    $then = (Get-Date).AddDays(-$Days)
    $Item.CreationTime = $then
    $Item.LastWriteTime = $then
}

function Set-TestTreeAge {
    # Dates Path and every item in it that many days back, for rules that age a tree by its newest entry.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][double]$Days)
    foreach ($item in @(Get-ChildItem -LiteralPath $Path -Recurse -Force) + @(Get-Item -LiteralPath $Path -Force)) { Set-TestItemAge -Item $item -Days $Days }
}

Export-ModuleMember -Function Invoke-TestGitCommand, Set-TestGitIdentity, New-TestGitRepository, Add-TestGitCommit, Set-TestItemAge, Set-TestTreeAge
