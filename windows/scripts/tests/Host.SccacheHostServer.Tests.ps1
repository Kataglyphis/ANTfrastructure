#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Set-SccacheHostServer.ps1's own decisions over fakes, and a batch stand-in for sccache that records the environment it starts with.

$script:hostServer = 'windows/scripts/host/Set-SccacheHostServer.ps1'
if (-not (Get-Module -Name 'WindowsScripts.Shared')) { Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsScripts.Shared.psm1') -DisableNameChecking }

Describe 'Set-SccacheHostServer: when the server restarts' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:hostServer -FunctionName 'Invoke-SccacheServerCheck')
    # Runs one check over fakes and returns the starts it asked for, 's3' or 'disk'.
    function script:Get-CheckStart([string]$Have, [bool]$S3Answers, [bool]$Idle = $true, [bool]$S3Starts = $true) {
        $starts = [System.Collections.Generic.List[string]]::new()
        function Get-WantedS3Setting { if ($S3Answers) { return [ordered]@{ SCCACHE_BUCKET = 'b' } } return [ordered]@{} }
        function Get-SccacheServerLevel { return $Have }
        function Test-SccacheServerIdle { return $Idle }
        function Start-SccacheHostServer($S3 = @{}) { $starts.Add($(if ($S3.Count) { 's3' } else { 'disk' })); return ($S3.Count -eq 0 -or $S3Starts) }
        Set-Item -Path Function:Get-Command -Value { $true }
        Invoke-SccacheServerCheck 6>$null 3>$null
        return ($starts -join '|')
    }

    It 'joins S3 from disk, from WebDAV and from no server' {
        foreach ($have in 'disk', 'other', 'none') { Assert-Equal 's3' (Get-CheckStart $have $true) "from $have" }
    }
    It 'leaves a server on the wanted level alone' {
        Assert-Equal '' (Get-CheckStart 's3' $true)
        Assert-Equal '' (Get-CheckStart 'disk' $false)
    }
    It 'waits for a quiet moment to gain S3, and drops a dead S3 at once' {
        Assert-Equal '' (Get-CheckStart 'disk' $true -Idle $false) 'no restart under a running build'
        Assert-Equal 'disk' (Get-CheckStart 's3' $false -Idle $false) 'every miss would wait for the bucket'
    }
    It 'falls back to disk when the bucket refuses the server' {
        Assert-Equal 's3|disk' (Get-CheckStart 'none' $true -S3Starts $false)
    }
}

Describe 'Set-SccacheHostServer: what the server is started with' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:hostServer -FunctionName 'Start-SccacheHostServer')

    It 'gives the key and the chain to the server alone, and drops the WebDAV level' {
        Invoke-InTestDir { param($d)
            $null = New-TestBatchTool -Directory $d -Name 'sccache.cmd' -Line 'if "%1"=="--start-server" >>"%STUB_LOG%" echo %SCCACHE_MULTILEVEL_CHAIN% [%AWS_SECRET_ACCESS_KEY%] [%SCCACHE_WEBDAV_ENDPOINT%] %SCCACHE_IDLE_TIMEOUT%'
            $log = Join-Path $d 'log'
            Invoke-WithEnv @{ PATH = "$d;$env:PATH"; STUB_LOG = $log; SCCACHE_WEBDAV_ENDPOINT = 'http://old'; AWS_SECRET_ACCESS_KEY = $null } {
                Set-Variable -Name CacheDir -Value (Join-Path $d 'cache')
                Assert-True (Start-SccacheHostServer ([ordered]@{ SCCACHE_BUCKET = 'b'; AWS_SECRET_ACCESS_KEY = 's3cret' }))
                Assert-True (Start-SccacheHostServer)
                Assert-Equal 'disk,s3 [s3cret] [] 0|disk [] [] 0' ((Get-Content -LiteralPath $log) -join '|')
                Assert-Equal 'http://old' $env:SCCACHE_WEBDAV_ENDPOINT 'the caller keeps its own environment'
                Assert-Null $env:AWS_SECRET_ACCESS_KEY 'the key does not stay behind'
            }
        }
    }
}

Describe 'Set-SccacheHostServer: the config a client starts a server from' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:hostServer -FunctionName 'Test-OwnConfig', 'Write-SccacheConfig')

    It 'names disk alone, and leaves a config it did not write as it is' {
        Invoke-InTestDir { param($d)
            $ConfigPath = Join-Path $d 'config'
            # The lifted function reads the script's own variables from this scope.
            Set-Variable -Name mark -Value '# written by Set-SccacheHostServer.ps1'
            Set-Variable -Name CacheDir -Value 'C:\c'
            Set-Variable -Name CacheGiB -Value 2
            Write-SccacheConfig
            $text = Get-Content -LiteralPath $ConfigPath -Raw
            Assert-Match 'chain = \["disk"\]' $text 'without a chain SCCACHE_WEBDAV_ENDPOINT wins over the disk'
            Assert-Match "size = 2147483648" $text
            Assert-Match '(?s)^# written by.*?\nserver_startup_timeout_ms = 30000\r?\n.*\[cache' $text 'TOML reads a key after a table header as that table''s'
            Assert-False ($text -match 's3') 'an absent bucket would fail every compile'
            Set-Content -LiteralPath $ConfigPath -Value 'mine'
            Write-SccacheConfig 3>$null
            Assert-Equal 'mine' (Get-Content -LiteralPath $ConfigPath -Raw).Trim()
        }
    }
}
