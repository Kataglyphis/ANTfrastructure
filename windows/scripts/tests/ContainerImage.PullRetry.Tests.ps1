#requires -Version 7.0
# A GHCR rate limit killed three Windows lanes in the prologue; the pull must retry it and nothing deterministic.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsContainerImage.Common.psm1') -Force -DisableNameChecking

# A fake docker pull that answers each attempt from $Answers ({Rc; Text}) and records the waits.
function New-PullFake([object[]]$Answers) {
    $state = @{ Calls = 0; Sleeps = [System.Collections.Generic.List[int]]::new(); Answers = $Answers }
    $state.Pull = {
        param($ref)
        $answer = $state.Answers[[Math]::Min($state.Calls, $state.Answers.Count - 1)]
        $state.Calls++
        $global:LASTEXITCODE = $answer.Rc
        $answer.Text
    }.GetNewClosure()
    $state.Sleep = { param($seconds) $state.Sleeps.Add($seconds) }.GetNewClosure()
    return $state
}

function Invoke-FakePull($Fake, [int]$MaxAttempts = 5) {
    Invoke-ContainerImagePull -Image 'ghcr.io/x/y:win' -MaxAttempts $MaxAttempts -BaseDelaySeconds 15 -MaxDelaySeconds 120 `
        -Pull $Fake.Pull -Sleep $Fake.Sleep -Jitter { param($most) 0 } 6>$null
}

$rateLimit = @{ Rc = 1; Text = 'toomanyrequests: {"errors":[{"code":"TOOMANYREQUESTS","message":"retry-after: 9.0999ms"}]}' }
$ok = @{ Rc = 0; Text = 'Status: Downloaded newer image for ghcr.io/x/y:win' }

Describe 'Test-TransientRegistryError' {
    It 'classifies rate limits, 5xx answers and network timeouts as transient' {
        foreach ($text in @(
                $rateLimit.Text,
                'error pulling image configuration: received unexpected HTTP status: 429 Too Many Requests',
                'unexpected status code 429',
                'received unexpected HTTP status: 503 Service Unavailable',
                'net/http: TLS handshake timeout',
                'read tcp 10.1.0.4:49712->140.82.112.34:443: wsarecv: An existing connection was forcibly closed by the remote host.',
                'dial tcp: lookup ghcr.io: no such host')) {
            Assert-True (Test-TransientRegistryError -Output $text) "'$text' must classify transient"
        }
    }

    It 'leaves a missing image, a refused login and a full disk to fail at once' {
        foreach ($text in @(
                'Error response from daemon: manifest unknown',
                'Error response from daemon: Head "https://ghcr.io/v2/x/y/manifests/win": unauthorized',
                'denied: requested access to the resource is denied',
                'hcsshim::ImportLayer failed in Win32: There is not enough space on the disk. (0x70)',
                'code 4290 is not a rate limit')) {
            Assert-False (Test-TransientRegistryError -Output $text) "'$text' must not classify transient"
        }
    }

    It 'takes no output as transient, as the bash classifier does' {
        Assert-True (Test-TransientRegistryError -Output '') 'empty output proves nothing deterministic'
    }
}

Describe 'Invoke-ContainerImagePull' {
    It 'retries a rate limit with a growing wait, then succeeds' {
        $fake = New-PullFake @($rateLimit, $rateLimit, $ok)
        Assert-Equal 0 (Invoke-FakePull $fake) 'the third attempt pulls'
        Assert-Equal 3 $fake.Calls 'three attempts'
        Assert-Equal '15,30' ($fake.Sleeps -join ',') 'the backoff doubles'
    }

    It 'fails at once on manifest unknown, with its exit code' {
        $fake = New-PullFake @(@{ Rc = 18; Text = 'Error response from daemon: manifest unknown' }, $ok)
        Assert-Equal 18 (Invoke-FakePull $fake) 'the exit code passes on'
        Assert-Equal 1 $fake.Calls 'no retry'
        Assert-Equal 0 $fake.Sleeps.Count 'no wait'
    }

    It 'gives up after the last attempt and passes the exit code on' {
        $fake = New-PullFake @(@{ Rc = 7; Text = $rateLimit.Text })
        Assert-Equal 7 (Invoke-FakePull $fake -MaxAttempts 4) 'the last exit code'
        Assert-Equal 4 $fake.Calls 'exactly MaxAttempts attempts'
        Assert-Equal '15,30,60' ($fake.Sleeps -join ',') 'no wait after the last attempt'
    }

    It 'caps the wait at MaxDelaySeconds' {
        $fake = New-PullFake @($rateLimit)
        $null = Invoke-FakePull $fake -MaxAttempts 6
        Assert-Equal '15,30,60,120,120' ($fake.Sleeps -join ',') 'the cap holds'
    }

    It 'adds the jitter to each wait, at most a quarter of it' {
        $fake = New-PullFake @($rateLimit, $rateLimit, $ok)
        $asked = [System.Collections.Generic.List[int]]::new()
        $jitter = { param($most) $asked.Add($most); $most }.GetNewClosure()
        $null = Invoke-ContainerImagePull -Image 'x' -MaxAttempts 5 -BaseDelaySeconds 20 -MaxDelaySeconds 120 `
            -Pull $fake.Pull -Sleep $fake.Sleep -Jitter $jitter 6>$null
        Assert-Equal '5,10' ($asked -join ',') 'a quarter of each wait'
        Assert-Equal '25,50' ($fake.Sleeps -join ',') 'the jitter is added'
    }

    It 'waits long enough by default to outlast an account rate limit' {
        $fake = New-PullFake @(1..20 | ForEach-Object { $rateLimit })
        $null = Invoke-ContainerImagePull -Image 'x' -Pull $fake.Pull -Sleep $fake.Sleep -Jitter { param($most) 0 } 6>$null
        $total = ($fake.Sleeps | Measure-Object -Sum).Sum
        Assert-True ($total -ge 1200) "the default budget waits 20 minutes or more, not $total s"
    }

    It 'classifies the tail, not an old line of a long log' {
        $noise = @('toomanyrequests: early') + @(1..60 | ForEach-Object { "layer $_ : Download complete" }) + @('manifest unknown')
        $fake = New-PullFake @(@{ Rc = 1; Text = $noise }, $ok)
        Assert-Equal 1 (Invoke-FakePull $fake) 'the last words decide'
        Assert-Equal 1 $fake.Calls 'no retry'
    }

    It 'reads a pull that never ran as a failure, not a success' {
        $fake = @{ Pull = { param($ref) 'docker: not recognized' }; Sleep = { param($s) } }
        Assert-Equal 127 (Invoke-ContainerImagePull -Image 'x' -MaxAttempts 1 -Pull $fake.Pull -Sleep $fake.Sleep 6>$null) 'no exit code is no success'
    }
}

Describe 'prepare-windows-container-host pulls through the retry' {
    It 'calls Invoke-ContainerImagePull and exits with its code' {
        $action = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) '.github\actions\prepare-windows-container-host\action.yml')
        Assert-True ($action -match 'Import-Module \(Join-Path \$env:GITHUB_ACTION_PATH ''\.\./\.\./\.\./windows/scripts/modules/WindowsContainerImage\.Common\.psm1''\)') 'the module comes from the action checkout'
        Assert-True ($action -match '\$rc = Invoke-ContainerImagePull -Image \$env:IMAGE') 'the pull goes through the retry'
        Assert-True ($action -match 'exit \$rc') 'the exit code passes on'
        Assert-False ($action -match '(?m)^\s*docker pull ') 'no bare docker pull is left'
    }
}
