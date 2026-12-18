#requires -Version 7.0
# Harness-style so the Linux mutation shards, which carry no Pester, can prove that a configured S3 level a compile skipped fails the RUN.

$checkFunctions = @('Get-SccacheStatCount', 'Get-SccacheS3StatsVerdict', 'Get-SccacheS3Verdict', 'Get-SccacheS3Check', 'Assert-SccacheS3Check')
$configured = @{ SCCACHE_BUCKET = 'sccache'; SCCACHE_MULTILEVEL_CHAIN = 'webdav,s3'; KATAGLYPHIS_SCCACHE_S3_DROPPED = $null }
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
        @{ Why = 'failed S3 writes, before the re-upload'; Json = (Get-StatsJson (Get-LevelJson 'L0 (webdav)' 0 3 3 0), (Get-LevelJson 'L1 (s3)' 0 3 1 2))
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
        $dropped = @{ SCCACHE_BUCKET = $null; SCCACHE_MULTILEVEL_CHAIN = $null; KATAGLYPHIS_SCCACHE_S3_DROPPED = 'the server did not start with it' }
        Invoke-S3Check -Json $noLevels -Environment $dropped -Body { param($stub)
            $check = Get-MutSccacheS3Check -SccachePath $stub
            Assert-Throws -MessagePattern 'FAIL: the server runs without the S3 level: the server did not start with it \(the server reports no per-level stats' {
                Assert-MutSccacheS3Check -Check $check
            }
        }
    }

    It 'passes without compiles, and without a configured level, with a note' {
        Assert-S3CheckPasses -Json '{"stats":{"compile_requests":0,"multi_level":null}}' -Environment $configured -Status 'idle' -Message 'no compiles in this RUN; nothing to check'
        $none = @{ SCCACHE_BUCKET = $null; SCCACHE_MULTILEVEL_CHAIN = $null; KATAGLYPHIS_SCCACHE_S3_DROPPED = $null }
        Assert-S3CheckPasses -Json $noLevels -Environment $none -Status 'off' -Message 'no S3 level configured for this RUN; webdav only'
    }

    foreach ($value in '0', 'off') {
        It "fails the RUN under KATAGLYPHIS_SCCACHE_S3_ENFORCE=$value, which is no opt-out" {
            $optOut = $configured.Clone()
            $optOut.KATAGLYPHIS_SCCACHE_S3_ENFORCE = $value
            Invoke-S3Check -Json $noLevels -Environment $optOut -Body { param($stub)
                $check = Get-MutSccacheS3Check -SccachePath $stub
                Assert-Throws -MessagePattern 'FAIL: the server reports no per-level stats' {
                    Assert-MutSccacheS3Check -Check $check
                }
            }
        }
    }

    It 'records a dropped level, whose bucket is gone by the time the session checks' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsSourceBuild.Common.psm1'))
        Assert-Match '(?s)function Start-SccacheServerSession.*?Remove-SccacheS3Level -Reason ''the server did not start with it''\)\) \{\s+#[^\n]*\n\s+\$env:KATAGLYPHIS_SCCACHE_S3_DROPPED = ''the server did not start with it''' $text
    }

    It 'hands a BuildKit run the host''s one opt-out: the off switch leaves the S3 level out' {
        $text = Get-RepoText 'windows/Build-Buildkit.ps1'
        $optOut = "if ((Get-HostSettingValue 'KATAGLYPHIS_SCCACHE_S3') -in @('0', 'off', 'false', 'no')) { `$SccacheS3Endpoint = '' }"
        Assert-True $text.Contains($optOut) 'the host switch leaves the S3 endpoint empty'
        Assert-True ($text.IndexOf($optOut) -lt $text.IndexOf('$sccacheConfig = Get-BkSccacheConfig')) 'and it is read before the config is built'
        Assert-False ($text -match 'cannot reach a RUN') 'the old fallback that built on WebDAV alone is gone'
    }

    It 'reads the counters before the stop and fails the session after its log dump' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsSourceBuild.Common.psm1'))
        Assert-Match '(?s)function Complete-SccacheServerSession.*?Wait-SccacheUploadDrain -SccachePath \$SccachePath\s+.*?\$s3Check = Get-SccacheS3Check -SccachePath \$SccachePath.*?--stop-server.*?end sccache server log.*?\$s3Check = Resolve-SccacheS3WriteFailure -Check \$s3Check -LogPath \$errLog\s+Assert-SccacheS3Check -Check \$s3Check\s*\}' $text
    }
}

$s3Secret = @{ SCCACHE_ENDPOINT = '192.168.188.216:3900'; SCCACHE_S3_USE_SSL = 'false'; SCCACHE_REGION = 'garage'; SCCACHE_BUCKET = 'sccache'
    AWS_ACCESS_KEY_ID = 'GKexample'; AWS_SECRET_ACCESS_KEY = 'secretexample'; SCCACHE_WEBDAV_ENDPOINT = 'http://webdav.test:5000/' }
$reuploadFunctions = @('Get-SccacheS3FailedPath', 'ConvertTo-LowerHex', 'New-SccacheS3Request', 'Invoke-SccacheS3Reupload', 'Resolve-SccacheS3WriteFailure', 'Assert-SccacheS3Check')
# A stand-in web: GET serves $State.Webdav by path, PUT records its call and fails for $State.FailPut.
$webStub = @'
function Invoke-WebRequest {
    param($Uri, $Method, $OutFile, $Headers, $Body, $TimeoutSec, [switch]$SkipHeaderValidation)
    $State.Calls.Add([pscustomobject]@{ Method = "$Method"; Uri = "$Uri"; Headers = $Headers; Body = $Body; SkipHeaderValidation = [bool]$SkipHeaderValidation })
    $path = "$Uri" -replace '^http://(webdav\.test:5000|192\.168\.188\.216:3900/sccache)/', ''
    if ("$Method" -eq 'Get') {
        if (-not $State.Webdav.ContainsKey($path)) { throw "404 $path" }
        [IO.File]::WriteAllBytes($OutFile, [Text.Encoding]::UTF8.GetBytes($State.Webdav[$path]))
    } elseif ($State.FailPut -contains $path) { throw "reset $path" }
}
'@
$failedWrite = @{ Status = 'fail'; Message = '2 write(s) to the S3 level failed'; WriteFailures = 2; Tally = 'L1 (s3): 0 hit(s), 3 miss(es), 1 written, 2 failed' }

# Runs -Body against the lifted re-upload functions, with $s3Secret, a server log of -Log and the stand-in web.
function Invoke-S3Reupload {
    param([string[]]$Log, [hashtable]$Webdav, [string[]]$FailPut = @(), [Parameter(Mandatory)][scriptblock]$Body)
    $state = @{ Calls = [Collections.Generic.List[object]]::new(); Webdav = $Webdav; FailPut = $FailPut; Log = $Log; Body = $Body }
    Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsSourceBuild.Common.psm1' -FunctionName $reuploadFunctions `
        -Prelude $webStub -FixtureState $state -Body {
        param($State)
        Invoke-InTestDir -Prefix 'sccache-s3-reupload-' -FixtureArgumentList @(, $State) -Body {
            param($dir, $State)
            $logPath = Join-Path $dir 'sccache.log'
            Set-Content -LiteralPath $logPath -Value $State.Log
            Invoke-WithEnv $s3Secret { & $State.Body $logPath $State 2>$null }.GetNewClosure()
        }
    }
}

# Runs -Body with one lifted common-module function.
function Invoke-CommonFunction([string[]]$Name, [scriptblock]$Body) {
    Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsSourceBuild.Common.psm1' -FunctionName $Name -Body $Body
}

Describe 'the re-upload of failed S3 writes from the webdav level' {
    It 'signs a PUT exactly as sccache-s3-level.sh signs it (mutation)' {
        Invoke-CommonFunction @('ConvertTo-LowerHex', 'New-SccacheS3Request') {
            Invoke-WithEnv $s3Secret {
                # The reference values come from the Linux lane's Python signer with the same inputs.
                $r = New-MutSccacheS3Request -Method PUT -Path '8/b/9/8b90a0f2' -Body ([Text.Encoding]::UTF8.GetBytes('object bytes')) -Now ([datetime]::new(2026, 12, 14, 22, 26, 0, [DateTimeKind]::Utc))
                Assert-Equal 'http://192.168.188.216:3900/sccache/8/b/9/8b90a0f2' $r.Uri 'path-style, http when SCCACHE_S3_USE_SSL is false'
                Assert-Equal 'e6aab7ae6c1426434801a72c67fe0735eeff70a85f1a476a37d958fdeec6a6e3' $r.Headers['x-amz-content-sha256']
                Assert-Equal '20261214T222600Z' $r.Headers['x-amz-date']
                Assert-Equal ('AWS4-HMAC-SHA256 Credential=GKexample/20261214/garage/s3/aws4_request, SignedHeaders=host;x-amz-content-sha256;x-amz-date, ' +
                    'Signature=336118329187350f0e0c2dbac152e187bc6de91be1205c601a187c7b3bac9ea7') $r.Headers.Authorization
            }
        }
    }

    It 'names each failed S3 write the server log reports once, and no webdav line' {
        Invoke-CommonFunction 'Get-SccacheS3FailedPath' {
            $lines = @('ERROR opendal::services service=s3 name=sccache path=8/b/9/8b90aa written=172260: write close failed',
                'error sending request for url (http://h:3900/sccache/8/b/9/8b90aa)', 'ERROR opendal::services service=s3 name=sccache path=8/b/9/8b90aa written=9: again',
                'ERROR opendal::services service=webdav name= path=1/2/3/123 written=5', 'service=s3 name=sccache path=preprocessor/a/b/c/abc written=1',
                'WARN  opendal::services] service=s3 name=sccache path=6/8/4/684a4751 range=0-: read failed NotFound (permanent) at read')
            Assert-Equal '8/b/9/8b90aa|preprocessor/a/b/c/abc' ((Get-MutSccacheS3FailedPath -Line $lines) -join '|')
            Assert-Equal 0 @(Get-MutSccacheS3FailedPath -Line $null).Count
        }
    }

    It 'passes failed writes once every named object is re-put from webdav, byte for byte (mutation)' {
        $log = @('service=s3 name=sccache path=a/b/c/abc1 written=3: write close failed', 'service=s3 name=sccache path=d/e/f/def2 written=4: write close failed')
        Invoke-S3Reupload -Log $log -Webdav @{ 'a/b/c/abc1' = 'one'; 'd/e/f/def2' = 'two' } -Body { param($logPath, $State)
            $check = Resolve-MutSccacheS3WriteFailure -Check $failedWrite -LogPath $logPath
            Assert-Equal 'ok' $check.Status
            Assert-Equal 'L1 (s3): 0 hit(s), 3 miss(es), 1 written, 2 failed, 2 re-uploaded from the webdav level' $check.Message
            $puts = @($State.Calls | Where-Object Method -EQ 'Put')
            Assert-Equal 'http://192.168.188.216:3900/sccache/a/b/c/abc1|http://192.168.188.216:3900/sccache/d/e/f/def2' (($puts | ForEach-Object Uri) -join '|')
            Assert-Equal 'two' ([Text.Encoding]::UTF8.GetString($puts[1].Body)) 'the webdav bytes, unchanged'
            Assert-Match '^AWS4-HMAC-SHA256 Credential=GKexample/' $puts[0].Headers.Authorization
            Assert-Equal 'True|True' (($puts | ForEach-Object SkipHeaderValidation) -join '|') 'every PUT skips the header validation that rejects the SigV4 commas'
            Assert-Equal 'http://webdav.test:5000/a/b/c/abc1' ($State.Calls[0].Uri) 'fetched from the webdav level, one slash'
            Assert-MutSccacheS3Check -Check $check 2>$null
        }
    }

    $partial = @(
        @{ Why = 'an object webdav does not hold'; Webdav = @{ 'a/b/c/abc1' = 'one' }; FailPut = @() }
        @{ Why = 'a PUT the endpoint resets again'; Webdav = @{ 'a/b/c/abc1' = 'one'; 'd/e/f/def2' = 'two' }; FailPut = @('d/e/f/def2') }
    )
    foreach ($case in $partial) {
        It "still fails the RUN on $($case.Why) (mutation)" {
            $log = @('service=s3 name=sccache path=a/b/c/abc1 written=3', 'service=s3 name=sccache path=d/e/f/def2 written=4')
            Invoke-S3Reupload -Log $log -Webdav $case.Webdav -FailPut $case.FailPut -Body { param($logPath, $State)
                $check = Resolve-MutSccacheS3WriteFailure -Check $failedWrite -LogPath $logPath
                Assert-Throws -MessagePattern 'FAIL: 2 write\(s\) to the S3 level failed and the re-upload did not recover them all' { Assert-MutSccacheS3Check -Check $check }
            }
        }
    }

    It 'fails when the log names no failed write, and leaves every other verdict alone' {
        Invoke-S3Reupload -Log @('nothing about s3 here') -Webdav @{} -Body { param($logPath, $State)
            Assert-Equal 'fail' (Resolve-MutSccacheS3WriteFailure -Check $failedWrite -LogPath $logPath).Status 'nothing named, nothing recovered'
            Assert-Equal 'fail' (Resolve-MutSccacheS3WriteFailure -Check $failedWrite -LogPath (Join-Path $logPath 'missing')).Status 'no log, no recovery'
            $other = @{ Status = 'fail'; Message = 'the server stats do not parse' }
            Assert-Equal 'the server stats do not parse' (Resolve-MutSccacheS3WriteFailure -Check $other -LogPath $logPath).Message
            Assert-Equal $null (Resolve-MutSccacheS3WriteFailure -Check $null -LogPath $logPath)
            Assert-Equal 0 @($State.Calls | Where-Object Method -EQ 'Put').Count 'no PUT for a verdict that is not about writes'
        }
    }
}
