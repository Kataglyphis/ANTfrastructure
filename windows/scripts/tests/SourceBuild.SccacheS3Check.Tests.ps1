#requires -Version 7.0
# Harness-style so the Linux mutation shards, which carry no Pester, can prove that a configured S3 level a compile skipped fails the RUN.

$checkFunctions = @('Get-SccacheStatCount', 'Get-SccacheS3StatsVerdict', 'Get-SccacheS3Verdict', 'Get-SccacheS3Check', 'Assert-SccacheS3Check')
$configured = @{ SCCACHE_BUCKET = 'sccache'; SCCACHE_MULTILEVEL_CHAIN = 'webdav,s3'; KATAGLYPHIS_SCCACHE_S3_DROPPED = $null; KATAGLYPHIS_SCCACHE_S3_ENFORCE = $null }
$noLevels = '{"stats":{"compile_requests":9,"multi_level":null}}'

function Get-LevelJson {
    param([string]$Name, [int]$Hits, [int]$Misses, [int]$Writes, [int]$Failures)
    "{`"name`":`"$Name`",`"hits`":$Hits,`"misses`":$Misses,`"writes`":$Writes,`"write_failures`":$Failures}"
}

function Get-StatsJson {
    param([string[]]$Level)
    '{"stats":{"compile_requests":9,"multi_level":[' + ($Level -join ',') + ']}}'
}

# Runs -Body with the lifted check functions, -Environment set, and a stand-in sccache whose --show-stats prints -Json.
function Invoke-S3Check {
    param([AllowEmptyString()][string]$Json, [hashtable]$Environment, [Parameter(Mandatory)][scriptblock]$Body)
    Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsSourceBuild.Common.psm1' -FunctionName $checkFunctions `
        -FixtureState @{ Json = $Json; Environment = $Environment; Body = $Body } -Body {
        param($State)
        Invoke-InTestDir -Prefix 'sccache-s3-check-' -FixtureArgumentList @(, $State) -Body {
            param($dir, $State)
            $statsFile = Join-Path $dir 'stats.json'
            $stub = Join-Path $dir 'sccache.ps1'
            Set-Content -LiteralPath $statsFile -Value $State.Json
            Set-Content -LiteralPath $stub -Value "Get-Content -Raw -LiteralPath '$statsFile'"
            Invoke-WithEnv $State.Environment { & $State.Body $stub }.GetNewClosure()
        }
    }
}

# Asserts the check on -Json reaches -Status with -Message and does not throw.
function Assert-S3CheckPasses {
    param([string]$Json, [hashtable]$Environment, [string]$Status, [string]$Message)
    Invoke-S3Check -Json $Json -Environment $Environment -Body { param($stub)
        $check = Get-MutSccacheS3Check -SccachePath $stub
        Assert-Equal $Status $check.Status
        Assert-Equal $Message $check.Message
        Assert-MutSccacheS3Check -Check $check
    }.GetNewClosure()
}

Describe 'the S3 level check (Get-SccacheS3Check, Assert-SccacheS3Check)' {
    It 'passes a configured level the compiles used, and names its tally' {
        $json = Get-StatsJson (Get-LevelJson 'L0 (webdav)' 5 4 4 0), (Get-LevelJson 'L1 (s3)' 1 3 4 0)
        Assert-S3CheckPasses -Json $json -Environment $configured -Status 'ok' -Message 'L1 (s3): 1 hit(s), 3 miss(es), 4 written, 0 failed'
    }

    $failures = @(
        @{ Why = 'no per-level stats'; Json = $noLevels; Pattern = 'FAIL: the server reports no per-level stats \(no multi-level chain\)' }
        @{ Why = 'stats that do not parse'; Json = 'sccache: not json at all'; Pattern = 'FAIL: the server stats do not parse' }
        @{ Why = 'a silent level 1 after level-0 misses'; Json = (Get-StatsJson (Get-LevelJson 'L0 (webdav)' 0 3 0 0), (Get-LevelJson 'L1 (s3)' 0 0 0 0))
            Pattern = 'FAIL: L1 \(s3\) shows no reads and no writes after 3 level-0 miss\(es\)' }
        @{ Why = 'a chain without an S3 level'; Json = (Get-StatsJson (Get-LevelJson 'L0 (webdav)' 0 3 3 0), (Get-LevelJson 'L1 (disk)' 0 3 3 0))
            Pattern = 'FAIL: the server runs without the S3 level \(levels: L0 \(webdav\), L1 \(disk\)\)' }
        @{ Why = 'failed S3 writes, which this lane does not re-upload'; Json = (Get-StatsJson (Get-LevelJson 'L0 (webdav)' 0 3 3 0), (Get-LevelJson 'L1 (s3)' 0 3 1 2))
            Pattern = 'FAIL: 2 write\(s\) to the S3 level failed' }
    )
    foreach ($case in $failures) {
        It "fails a configured, compiling RUN: $($case.Why)" {
            Invoke-S3Check -Json $case.Json -Environment $configured -Body { param($stub)
                $check = Get-MutSccacheS3Check -SccachePath $stub
                Assert-Equal 'fail' $check.Status
                Assert-Throws -MessagePattern $case.Pattern { Assert-MutSccacheS3Check -Check $check }
            }.GetNewClosure()
        }
    }

    It 'names why the server runs without a level this process dropped' {
        $dropped = @{ SCCACHE_BUCKET = $null; SCCACHE_MULTILEVEL_CHAIN = $null; KATAGLYPHIS_SCCACHE_S3_DROPPED = 'the server did not start with it'; KATAGLYPHIS_SCCACHE_S3_ENFORCE = $null }
        Invoke-S3Check -Json $noLevels -Environment $dropped -Body { param($stub)
            $check = Get-MutSccacheS3Check -SccachePath $stub
            Assert-Throws -MessagePattern 'FAIL: the server runs without the S3 level: the server did not start with it \(the server reports no per-level stats' {
                Assert-MutSccacheS3Check -Check $check
            }
        }
    }

    It 'passes without compiles, and without a configured level, with a note' {
        Assert-S3CheckPasses -Json '{"stats":{"compile_requests":0,"multi_level":null}}' -Environment $configured -Status 'idle' -Message 'no compiles in this RUN; nothing to check'
        $none = @{ SCCACHE_BUCKET = $null; SCCACHE_MULTILEVEL_CHAIN = $null; KATAGLYPHIS_SCCACHE_S3_DROPPED = $null; KATAGLYPHIS_SCCACHE_S3_ENFORCE = $null }
        Assert-S3CheckPasses -Json $noLevels -Environment $none -Status 'off' -Message 'no S3 level configured for this RUN; webdav only'
    }

    foreach ($value in '0', 'off') {
        It "turns a failure into a warning under KATAGLYPHIS_SCCACHE_S3_ENFORCE=$value" {
            $optOut = $configured.Clone()
            $optOut.KATAGLYPHIS_SCCACHE_S3_ENFORCE = $value
            Invoke-S3Check -Json $noLevels -Environment $optOut -Body { param($stub)
                $check = Get-MutSccacheS3Check -SccachePath $stub
                Assert-MutSccacheS3Check -Check $check -WarningVariable warned -WarningAction SilentlyContinue
                Assert-Match 'WARN \(KATAGLYPHIS_SCCACHE_S3_ENFORCE=0\): the server reports no per-level stats' "$warned"
            }
        }
    }

    It 'records a dropped level, whose bucket is gone by the time the session checks' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsSourceBuild.Common.psm1'))
        Assert-Match '(?s)function Start-SccacheServerSession.*?Remove-SccacheS3Level -Reason ''the server did not start with it''\)\) \{\s+#[^\n]*\n\s+\$env:KATAGLYPHIS_SCCACHE_S3_DROPPED = ''the server did not start with it''' $text
    }

    It 'leaves the S3 level out of a BuildKit run whose host opts out, since no RUN can read the knob' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/Build-Buildkit.ps1'))
        Assert-Match '(?s)function Initialize-BkSccache.*?if \(\$sccacheConfig\.Levels -contains ''s3'' -and \(Get-HostSettingValue ''KATAGLYPHIS_SCCACHE_S3_ENFORCE''\) -in @\(''0'', ''off'', ''false'', ''no''\)\) \{\s+Write-Warning [^\n]+\n\s+\$sccacheConfig = Get-BkSccacheConfig -WebdavEndpoint \$SccacheEndpoint\s+\}.*?\$script:BkSecretArgs = \$sccacheConfig\.Secrets' $text
    }

    It 'reads the counters before the stop and fails the session after its log dump' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsSourceBuild.Common.psm1'))
        Assert-Match '(?s)function Complete-SccacheServerSession.*?Wait-SccacheUploadDrain -SccachePath \$SccachePath\s+.*?\$s3Check = Get-SccacheS3Check -SccachePath \$SccachePath.*?--stop-server.*?end sccache server log.*?Assert-SccacheS3Check -Check \$s3Check\s*\}' $text
    }
}
