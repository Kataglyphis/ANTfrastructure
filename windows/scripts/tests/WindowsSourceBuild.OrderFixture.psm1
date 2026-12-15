#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Reads a build script's AST only: a passing order proves the source wiring, never that the script ran.

Set-StrictMode -Version Latest

<#
.SYNOPSIS
    Calls to one command, optionally only those outside every function, those a regex or predicate keeps, and an exact count.
#>
function Select-TestScriptCall {
    param([Parameter(Mandatory)][Management.Automation.Language.Ast]$Ast, [Parameter(Mandatory)][string]$Name,
        [switch]$TopLevel, [AllowNull()][object]$Filter, [int]$Count = -1)
    $calls = @(Get-TestAstCommands -Ast $Ast -Name $Name)
    if ($TopLevel) {
        $calls = @(foreach ($command in $calls) {
                $node = $command.Parent
                while ($node -and $node -isnot [Management.Automation.Language.FunctionDefinitionAst]) { $node = $node.Parent }
                if (-not $node) { $command }
            })
    }
    if ($Filter -is [scriptblock]) { $calls = @($calls | Where-Object -FilterScript $Filter) }
    elseif ($Filter) { $calls = @($calls | Where-Object { $_.Extent.Text -match $Filter }) }
    if ($Count -ge 0) { Assert-Equal $Count $calls.Count "$Count call(s) to $Name" }
    $calls
}

<#
.SYNOPSIS
    Asserts each node starts after the node listed before it.
#>
function Assert-TestCallOrder {
    param([Parameter(Mandatory)][Management.Automation.Language.Ast[]]$Call)
    for ($index = 1; $index -lt $Call.Count; $index++) { Assert-TestAstOrder -Before $Call[$index - 1] -After $Call[$index] }
}

<#
.SYNOPSIS
    Picks each named call, the first or for a -Last name the final one, and asserts the picks run in the listed order.
#>
function Assert-TestScriptCallChain {
    param([Parameter(Mandatory)][Management.Automation.Language.Ast]$Ast, [Parameter(Mandatory)][string[]]$Chain,
        [switch]$TopLevel, [string[]]$Once = @(), [string[]]$Last = @(), [hashtable]$Filter = @{}, [switch]$PassThru)
    $picks = foreach ($name in $Chain) {
        $count = if ($name -in $Once) { 1 } else { -1 }
        $calls = @(Select-TestScriptCall -Ast $Ast -Name $name -TopLevel:$TopLevel -Filter $Filter[$name] -Count $count)
        Assert-True ($calls.Count -gt 0) "a call to $name"
        $calls[$(if ($name -in $Last) { -1 } else { 0 })]
    }
    Assert-TestCallOrder -Call $picks
    if ($PassThru) { $picks }
}

Export-ModuleMember -Function Select-TestScriptCall, Assert-TestCallOrder, Assert-TestScriptCallChain
