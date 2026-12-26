#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the task registration and the deletes; github_cleanup_tests.py covers what is deleted.

Describe 'Install-GithubCleanup: the daily task runs a copy that needs no checkout' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Install-GithubCleanup.ps1' `
            -FunctionName @('Assert-GithubLogin', 'Copy-CleanupPayload', 'Get-CleanupTaskArgument'))

    It 'copies everything the script imports' {
        Invoke-InTestDir { param($dir)
            $payload = Join-Path $dir 'payload'
            Copy-CleanupPayload -Source (Join-Path (Get-RepoRoot) 'linux/scripts') -Root $payload
            $python = (Get-Command python3, python -CommandType Application -ErrorAction Ignore | Where-Object Source -NotLike '*WindowsApps*' | Select-Object -First 1).Source
            $null = & $python (Join-Path $payload 'github_cleanup.py') --help 2>&1
            Assert-Equal 0 $LASTEXITCODE 'the copy starts outside a checkout'
        }
    }
    It 'deletes, keeps a log and reports a failure' {
        $argument = Get-CleanupTaskArgument -Python 'C:\py\python.exe' -Root 'C:\p'
        Assert-Match ([regex]::Escape("& 'C:\py\python.exe' 'C:\p\github_cleanup.py' --apply *> 'C:\p\last-run.log'; exit `$LASTEXITCODE")) $argument
    }
    It 'refuses without a GitHub login' {
        function gh { $global:LASTEXITCODE = $script:login }
        $script:login = 1
        Assert-Throws { Assert-GithubLogin } -MessagePattern 'gh auth login'
        $script:login = 0
        Assert-GithubLogin
    }
}
