#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest

# A renamed store whose layer folder links out to a sibling 'outside' tree that a delete must leave intact.
function New-HostHuskTreeFixture {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Name, [Collections.IDictionary]$Files = @{ 'f.txt' = 'abc' })
    $layer = "$Name\windowsfilter\layer\Files"
    $tree = [ordered]@{ 'outside\keep.txt' = 'keep' }
    foreach ($file in $Files.Keys) { $tree["$layer\$file"] = $Files[$file] }
    Write-TestFileTree -Root $Root -Files $tree
    $outside = Join-Path $Root 'outside'
    $null = New-Item -ItemType Junction -Path (Join-Path $Root "$layer\Documents and Settings") -Target $outside
    [pscustomobject]@{ Path = Join-Path $Root $Name; Files = Join-Path $Root $layer; Outside = $outside; Keep = Join-Path $outside 'keep.txt' }
}

function New-HostHuskRecord {
    param([Parameter(Mandatory)][string]$Path, [string]$Reason = '', [switch]$NotStore)
    [pscustomobject]@{ Path = $Path; Store = -not $NotStore; Eligible = -not $Reason; Reason = $Reason }
}

function New-HostBuildCacheRecord {
    param([Parameter(Mandatory)][string]$Id, [long]$Size, [string]$LastUsedAt = '', [string]$Type = 'regular', [switch]$Shared, [switch]$InUse)
    [pscustomobject]@{ id = $Id; recordType = $Type; shared = $Shared.IsPresent; inUse = $InUse.IsPresent; size = $Size; lastUsedAt = $LastUsedAt }
}

# One record of each kind the BuildKit usage summary tells apart: private idle, shared, cache mount, in use.
function Get-HostBuildCacheUsage {
    @(
        New-HostBuildCacheRecord a 10
        New-HostBuildCacheRecord b 5 -Shared
        New-HostBuildCacheRecord c 7 -Type exec.cachemount
        New-HostBuildCacheRecord d 3 -InUse
    )
}

# Pester runs only what BeforeAll defines, so a suite lifts every top-level helper of its own file and none can be left out.
function Get-HostTestFileFunctions {
    param([Parameter(Mandatory)][string]$ScriptPath)
    $ast = Get-TestScriptAst -ScriptPath (Join-Path (Get-RepoRoot) $ScriptPath)
    $names = @($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] } | ForEach-Object Name)
    Get-ScriptFunctionDefinition -ScriptPath $ScriptPath -FunctionName $names
}

Export-ModuleMember -Function Get-HostTestFileFunctions, New-HostHuskTreeFixture, New-HostHuskRecord, New-HostBuildCacheRecord, Get-HostBuildCacheUsage
