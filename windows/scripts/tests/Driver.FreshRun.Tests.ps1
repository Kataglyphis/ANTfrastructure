#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# -NoCache re-runs a stage without emptying its cache mounts: docs/build-cache-tiers.md#the-no-cache-flag-empties-cache-mounts

$script:freshRunFunctions = Get-ScriptFunctionDefinition -ScriptPath 'windows\Build-Buildkit.ps1' `
    -FunctionName Get-BkStageCacheArguments, Get-BkFreshRunArguments
$script:freshRunFiles = @{
    'windows\Dockerfile.mounted' = "FROM base`nARG FRESH_RUN_ID`nRUN --mount=type=cache,target=C:\c echo"
    'windows\Dockerfile.plain' = "FROM base`nRUN echo"
    'windows\Dockerfile.unarmed' = "FROM base`nRUN --mount=type=cache,target=C:\c echo"
}

# The stage's cache arguments as one string, from the driver's own functions over a fixture tree.
function Get-FreshRunCaseArguments {
    param([Parameter(Mandatory)][string]$Dockerfile, [switch]$NoCacheRun, [string[]]$Stage = @(), [string]$Label = 'media-core')
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('freshrun-' + [guid]::NewGuid().ToString('N'))
    try {
        foreach ($rel in $script:freshRunFiles.Keys) {
            $path = Join-Path $dir $rel
            $null = New-Item -ItemType Directory -Force -Path (Split-Path $path -Parent)
            [IO.File]::WriteAllText($path, $script:freshRunFiles[$rel])
        }
        # The dot-sourced driver functions read these by name.
        $readByName = @{ repoRoot = $dir; NoCache = [bool]$NoCacheRun; NoCacheStage = $Stage }
        foreach ($name in $readByName.Keys) { Set-Variable -Name $name -Value $readByName[$name] }
        $script:NoCacheStageMatched = @{}
        $script:BkFreshRunId = $null
        . $script:freshRunFunctions
        return (@(Get-BkStageCacheArguments -Label $Label -Dockerfile $Dockerfile 6>$null) -join ' ')
    } finally {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Build-Buildkit.ps1: -NoCache never empties a cache mount' {
    It 'a stage with a cache mount re-runs on a fresh FRESH_RUN_ID, without the no-cache flag' {
        $got = Get-FreshRunCaseArguments -Dockerfile 'windows/Dockerfile.mounted' -NoCacheRun
        Assert-Match '^--opt build-arg:FRESH_RUN_ID=[0-9a-f]{32}$' $got
    }

    It '-NoCacheStage takes the same path for the stage it names' {
        $got = Get-FreshRunCaseArguments -Dockerfile 'windows/Dockerfile.mounted' -Stage 'core'
        Assert-Match '^--opt build-arg:FRESH_RUN_ID=' $got
    }

    It 'a stage without a cache mount keeps the no-cache flag' {
        Assert-Equal '--no-cache' (Get-FreshRunCaseArguments -Dockerfile 'windows/Dockerfile.plain' -NoCacheRun)
    }

    It 'a cache mount without the ARG fails the run instead of emptying the mount' {
        Assert-Throws { Get-FreshRunCaseArguments -Dockerfile 'windows/Dockerfile.unarmed' -NoCacheRun } -MessagePattern 'no ARG FRESH_RUN_ID'
    }

    It 'a cached run and the final re-exports pass no argument' {
        Assert-Equal '' (Get-FreshRunCaseArguments -Dockerfile 'windows/Dockerfile.mounted')
        Assert-Equal '' (Get-FreshRunCaseArguments -Dockerfile 'windows/Dockerfile.mounted' -NoCacheRun -Label 'final-push')
    }
}
