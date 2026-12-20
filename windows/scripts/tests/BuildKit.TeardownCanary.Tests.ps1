#requires -Version 7.0
# The teardown canary's tag routing and argument guard; NOT covered: a real solve, which the canary run itself is.

. (Get-ScriptFunctionDefinition -ScriptPath 'windows/Build-Buildkit.ps1' -FunctionName 'Assert-BkCanaryArgs', 'Resolve-BkCanaryTag')

Describe 'Resolve-BkCanaryTag routes one solve to the canary tag' {
    $stage = 'docker.io/local/kataglyphis:bk-windows-media-core-opencv'
    $canary = 'docker.io/local/kataglyphis:diag-shim-canary-opencv'

    It 'keeps every stage tag when no canary is set' {
        Assert-Equal $stage (Resolve-BkCanaryTag -Target 'media-core-built-opencv' -Tag $stage -CanaryTarget '' -CanaryTag '')
        Assert-Equal '' (Resolve-BkCanaryTag -Target '' -Tag '' -CanaryTarget '' -CanaryTag '') 'a warm solve keeps no tag'
    }

    It 'sends the canary target to the canary tag, not its stage tag' {
        Assert-Equal $canary (Resolve-BkCanaryTag -Target 'media-core-built-opencv' -Tag $stage -CanaryTarget 'media-core-built-opencv' -CanaryTag $canary)
    }

    It 'skips every other solve under a canary, so no stage tag is replaced' {
        Assert-Null (Resolve-BkCanaryTag -Target 'media-core-built-ffmpeg' -Tag 'docker.io/local/kataglyphis:bk-windows-media-core-ffmpeg' -CanaryTarget 'media-core-built-opencv' -CanaryTag $canary)
        Assert-Null (Resolve-BkCanaryTag -Target '' -Tag 'docker.io/local/kataglyphis:bk-windows-sdk' -CanaryTarget 'media-core-built-opencv' -CanaryTag $canary) 'an untargeted solve'
    }

    It 'still runs the publish gate under a canary (mutation)' {
        Assert-Equal '' (Resolve-BkCanaryTag -Target '' -Tag '' -CanaryTarget 'media-core-built-opencv' -CanaryTag $canary -Gate) 'a gate solve is not skipped'
    }
}

Describe 'Get-BkFreshRunArguments under StrictMode' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/Build-Buildkit.ps1' -FunctionName 'Get-BkFreshRunArguments')

    It 'mints one fresh-run id on first use instead of reading a never-set variable (mutation)' {
        Set-StrictMode -Version Latest
        # The extracted driver function reads $repoRoot from its caller's scope.
        Set-Variable -Name repoRoot -Value (Get-RepoRoot)
        Remove-Variable -Name BkFreshRunId -Scope Script -ErrorAction SilentlyContinue
        $first = @(Get-BkFreshRunArguments -Dockerfile 'windows/Dockerfile.media-builder')
        Assert-Equal '--opt' $first[0]
        Assert-Match '^build-arg:FRESH_RUN_ID=[0-9a-f]{32}$' $first[1]
        $second = @(Get-BkFreshRunArguments -Dockerfile 'windows/Dockerfile.media-builder')
        Assert-Equal $first[1] $second[1] 'one id per run'
    }
}

Describe 'Assert-BkCanaryArgs refuses a canary that could replace a stage image' {
    It 'accepts no canary and a diag- canary' {
        Assert-BkCanaryArgs -CanaryTarget '' -CanaryTag ''
        Assert-BkCanaryArgs -CanaryTarget 'media-core-built-opencv' -CanaryTag 'docker.io/local/kataglyphis:diag-shim-canary-opencv'
    }

    It 'refuses a target without a tag and a tag without a target' {
        Assert-Throws -MessagePattern 'go together' -Body { Assert-BkCanaryArgs -CanaryTarget 'media-core-built-opencv' -CanaryTag '' }
        Assert-Throws -MessagePattern 'go together' -Body { Assert-BkCanaryArgs -CanaryTarget '' -CanaryTag 'docker.io/local/kataglyphis:diag-x' }
    }

    It 'refuses a stage tag as canary output (mutation)' {
        Assert-Throws -MessagePattern 'diag-\*' -Body {
            Assert-BkCanaryArgs -CanaryTarget 'media-core-built-opencv' -CanaryTag 'docker.io/local/kataglyphis:bk-windows-media-core-opencv'
        }
    }
}
