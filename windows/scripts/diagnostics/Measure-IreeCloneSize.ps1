#requires -Version 7.0
<#
.SYNOPSIS
    Measures the IREE source clone with and without nested submodules, so the RUN scratch budget is known before a chain.
.PARAMETER Nonce
    Set by Invoke-DiagnosticProbe.ps1 to bust the layer cache; it also names the clone directories.
.PARAMETER Version
    IREE tag to clone; defaults to IREE_VERSION from the mounted versions.env.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Nonce,
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'
if (-not $Version) {
    $Version = (Select-String -LiteralPath 'C:\bkmnt\versions.env' -Pattern '^IREE_VERSION=(.+)$').Matches[0].Groups[1].Value.Trim('"')
}
$env:GIT_TERMINAL_PROMPT = '0'
$url = 'https://github.com/iree-org/iree.git'

function Get-TreeGB([string]$Path) {
    [math]::Round(@(Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum / 1GB, 2)
}

# Every top-level submodule and every nested one, with its size, so the cost of each recursion level is visible.
function Write-CloneReport([string]$Label, [string]$Dir) {
    Write-Host ("[size] {0}: whole tree {1} GB" -f $Label, (Get-TreeGB $Dir))
    foreach ($line in @(& git -C $Dir submodule status --recursive)) {
        $rel = ($line.Trim() -split '\s+')[1]
        Write-Host ("[size] {0}: {1} {2} GB" -f $Label, $rel, (Get-TreeGB (Join-Path $Dir $rel)))
    }
}

# One clone, measured and removed; the arrays are the git commands after the clone itself.
function Measure-Clone([string]$Label, [string]$Dir, [string[]]$CloneArgs, [string[][]]$After) {
    & git clone --depth 1 --branch $Version @CloneArgs $url $Dir
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    foreach ($step in $After) {
        & git -C $Dir @step
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
    }
    Write-CloneReport $Label $Dir
    Remove-Item -LiteralPath $Dir -Recurse -Force
}

Measure-Clone 'top-level only' "C:\temp\iree-top-$Nonce" @() @(, @('submodule', 'update', '--init', '--depth', '1', '--jobs', '4'))
Measure-Clone 'recursive' "C:\temp\iree-deep-$Nonce" @('--shallow-submodules', '--recurse-submodules', '--jobs', '4') @()
exit 0
