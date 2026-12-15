#requires -Version 7.0
# A source patch under test edits a synthetic file in a fresh directory, never a real upstream tree.

Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -DisableNameChecking -ErrorAction Stop

function Invoke-TestTextFilePatch {
    <#
    .SYNOPSIS
    Writes Text to RelativePath in a fresh directory, runs Patch (given the directory and the file) Times times, and returns the file's text.
    #>
    param([Parameter(Mandatory)][string]$RelativePath, [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory)][scriptblock]$Patch, [int]$Times = 1)
    Invoke-InTestDir { param($root)
        $file = Join-Path $root $RelativePath
        $null = [IO.Directory]::CreateDirectory((Split-Path $file -Parent))
        [IO.File]::WriteAllText($file, $Text)
        for ($n = 0; $n -lt $Times; $n++) { $null = & $Patch $root $file 6>$null }
        [IO.File]::ReadAllText($file)
    }
}

function Get-GenaiPatchDefinition {
    <#
    .SYNOPSIS
    Returns the named Build-OnnxGenaiFromSource.ps1 function for the caller to dot-source, with the patch module it calls loaded.
    #>
    param([Parameter(Mandatory)][string]$FunctionName)
    Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsSourceBuild.Patches.psm1') -Force -DisableNameChecking -Global
    Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-OnnxGenaiFromSource.ps1' -FunctionName $FunctionName
}

Export-ModuleMember -Function Invoke-TestTextFilePatch, Get-GenaiPatchDefinition
