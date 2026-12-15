#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# pip's post-install check reports a --no-deps apache-tvm install whose declared numpy or ml_dtypes is missing.

Describe 'apache-tvm''s runtime deps are installed before its --no-deps wheel install' {
    $script:tvmScript = 'windows/scripts/build/Build-TvmFromSource.ps1'
    Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.OrderFixture.psm1') -ErrorAction Stop

    function Get-InstallPinNames {
        param($Command)
        $names = (Get-TestCommandArguments -Command $Command -AsAst).Name
        @($names.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object Value)
    }

    It 'installs numpy and ml_dtypes, as required pins, before the --no-deps apache-tvm install (mutation)' {
        $chain = 'Install-CpythonPipPin', 'Invoke-CpythonPip'
        $filter = @{
            'Install-CpythonPipPin' = { (Get-InstallPinNames -Command $_) -join ',' -eq 'numpy,ml_dtypes' }
            'Invoke-CpythonPip'     = "'--no-deps'.*staged\[0\]"
        }
        $deps = Assert-TestScriptCallChain -Ast (Get-TestScriptAst -ScriptPath $script:tvmScript) -Chain $chain -Once $chain -Filter $filter -PassThru | Select-Object -First 1
        Assert-False ((Get-TestCommandArguments -Command $deps -AsAst).ContainsKey('Optional')) 'a missing numpy or ml_dtypes fails the stage, not a warning'
    }
}
