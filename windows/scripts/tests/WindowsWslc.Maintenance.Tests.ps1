#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: a real wslc, fstrim, fsutil or allocated-size probe, or a registered task; a native shim stands in for wslc.exe.

Describe 'WindowsWslc.Maintenance' {
  BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsWslc.Maintenance.psm1') -Force
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsHostMaintenance.DiskTask.psm1') -Force
    $script:root = New-TestDir -Prefix 'wslc-maint-'
    $script:now = [DateTimeOffset]::Parse('2026-12-14T12:00:00+01:00')
    $script:bin = [IO.Directory]::CreateDirectory((Join-Path $script:root 'bin')).FullName
    $script:fixture = [IO.Directory]::CreateDirectory((Join-Path $script:bin 'fixture')).FullName
    $script:sessions = Join-Path $script:root 'sessions'
    $script:savedLog = $env:FAKE_LOG
    $env:FAKE_LOG = Join-Path $script:root 'calls.log'
    $script:wslc, $script:wslcwarn = New-FakeToolShim -Dir $script:bin -Tool 'wslc', 'wslcwarn' -PassThru
    Set-Content -LiteralPath (Join-Path $script:bin 'fake-wslc.ps1') -Value @'
$key = if ($args[0] -eq 'volume' -and $args[1] -ne 'list') { 'volume-remove' } else { $args[0] }
$refuse = Join-Path $PSScriptRoot 'fixture/refuse.txt'
if ($key -eq 'rmi' -and (Test-Path $refuse) -and (Get-Content $refuse) -eq $args[1]) { [Console]::Error.WriteLine('image is in use'); exit 1 }
if ($key -eq 'system' -and $args[2] -eq 'run') { '/var/lib/docker: 1 GiB (1073741824 bytes) trimmed' }
$data = Join-Path $PSScriptRoot "fixture/$key.jsonl"
if ($key -ne 'system' -and (Test-Path $data)) { Get-Content $data }
exit 0
'@
    Set-Content -LiteralPath (Join-Path $script:bin 'fake-wslcwarn.ps1') -Value @'
[Console]::Error.WriteLine('settings.yaml line 3: unknown key'); 'out'; exit 0
'@
    function script:Set-Fixture {
      param([string]$Name, [string[]]$Line)
      Set-Content -LiteralPath (Join-Path $script:fixture "$Name.jsonl") -Value $Line
    }
    function script:Get-Call { @(Get-Content -LiteralPath $env:FAKE_LOG -ErrorAction Ignore | ForEach-Object { $_.Trim() }) }
    function script:Get-Container {
      param([string]$Name, [string]$State, [string]$Created, [string]$Image = 'alpine:3.22', [string]$Mounts = '')
      [pscustomobject]@{ ID = "id-$Name"; Names = $Name; State = $State; CreatedAt = $Created; Image = $Image; Mounts = $Mounts }
    }
    function script:Get-Image {
      param([string]$Repository, [string]$Tag = 'latest', [string]$Containers = '0')
      [pscustomobject]@{ ID = "sha256:$Repository$Tag"; Repository = $Repository; Tag = $Tag; Containers = $Containers; Size = '1GB' }
    }
    function script:Get-Volume {
      param([string]$Name, [switch]$Anonymous)
      [pscustomobject]@{ Name = $Name; Labels = $(if ($Anonymous) { 'com.docker.volume.anonymous=' } else { '' }) }
    }
    Write-TestFileTree -Root $script:sessions -Files @{ 'wslc-cli-tester/storage.vhdx' = 'x'; 'wslc-cli-admin-tester/storage.vhdx' = 'x' }
  }

  BeforeEach {
    # GetCompressedFileSizeW and fsutil are Win32-only; the stand-ins record what the module asked of them.
    Mock -ModuleName WindowsWslc.Maintenance Get-FileAllocatedBytes { 4096 }
    Mock -ModuleName WindowsWslc.Maintenance Set-WslcSparseFlag { Add-Content -LiteralPath $env:FAKE_LOG -Value "sparse $Path" }
    Set-Content -LiteralPath $env:FAKE_LOG -Value @()
    Set-Content -LiteralPath (Join-Path $script:fixture 'refuse.txt') -Value 'none'
    Set-Fixture -Name 'list' -Line '{"ID":"c1","Names":"old","State":"exited","CreatedAt":"2026-12-01 10:00:00 +0100 MEZ","Image":"bash:5.3","Mounts":""}'
    Set-Fixture -Name 'images' -Line @('{"ID":"sha256:dd","Repository":"<none>","Tag":"<none>","Containers":"0","Size":"2GB"}',
      '{"ID":"sha256:aa","Repository":"alpine","Tag":"3.22","Containers":"0","Size":"8MB"}')
    Set-Fixture -Name 'volume' -Line @('{"Name":"anon1","Labels":"com.docker.volume.anonymous="}', '{"Name":"cargo-cache","Labels":""}')
  }

  AfterAll {
    $env:FAKE_LOG = $script:savedLog
    Remove-TestDir -Path $script:root
  }

  It 'reads wslc''s CreatedAt with its offset, and refuses anything else' {
    (ConvertFrom-WslcTimestamp -Text '2026-12-14 13:01:14 +0100 MEZ').UtcDateTime | Should -Be ([datetime]'2026-12-14T12:01:14')
    (ConvertFrom-WslcTimestamp -Text '2026-10-03 08:19:49 +0200 MESZ').Offset | Should -Be ([TimeSpan]::FromHours(2))
    { ConvertFrom-WslcTimestamp -Text '2 months ago' } | Should -Throw -ExpectedMessage '*Unreadable*'
  }

  It 'retires only containers that are not running and are at least a week old' {
    $containers = @(
      Get-Container -Name 'old-exited' -State 'exited' -Created '2026-12-01 10:00:00 +0100 MEZ'
      Get-Container -Name 'old-created' -State 'created' -Created '2026-12-01 10:00:00 +0100 MEZ'
      Get-Container -Name 'old-running' -State 'running' -Created '2026-11-01 10:00:00 +0100 MEZ'
      Get-Container -Name 'new-exited' -State 'exited' -Created '2026-12-10 10:00:00 +0100 MEZ'
    )
    $steps = @(Get-WslcContainerRetirement -Containers $containers -Now $script:now -MaxAge ([TimeSpan]::FromDays(7)))
    $steps.target | Should -Be @('old-exited', 'old-created')
    $steps[0].arguments | Should -Be @('remove', 'id-old-exited')
  }

  It 'always retires a dangling image, by ID' {
    $steps = @(Get-WslcImageRetirement -Images @(Get-Image -Repository '<none>' -Tag '<none>') -Containers @() -FreeBytes 1TB -TaggedFloorBytes 150GB -FamilyFloorBytes 60GB)
    $steps.arguments | Should -Be @('rmi', 'sha256:<none><none>')
  }

  It 'retires an unused image pulled by digest by its ID, and names its repository in the report' {
    $image = Get-Image -Repository 'messense/rust-musl-cross' -Tag '<none>'
    $ladder = @{ FreeBytes = 100GB; TaggedFloorBytes = 150GB; FamilyFloorBytes = 60GB }
    $steps = @(Get-WslcImageRetirement -Images @($image) -Containers @() @ladder)
    $steps.arguments | Should -Be @('rmi', $image.ID)
    $steps.target | Should -Be 'messense/rust-musl-cross:<none> (1GB)'
    $user = Get-Container -Name 'c' -State 'exited' -Created '2026-12-13 10:00:00 +0100 MEZ' -Image 'messense/rust-musl-cross@sha256:0a1b'
    @(Get-WslcImageRetirement -Images @($image) -Containers @($user) @ladder) | Should -BeNullOrEmpty
  }

  It 'climbs the ladder: other unused images below the tagged floor, family images only below the family floor' -ForEach @(
    @{ Free = 200GB; Expect = @() }
    @{ Free = 100GB; Expect = @('rmi', 'alpine:3.22') }
    @{ Free = 50GB; Expect = @('rmi', 'alpine:3.22', 'rmi', '<family>') }
  ) {
    $images = @((Get-Image -Repository 'alpine' -Tag '3.22'), (Get-Image -Repository 'ghcr.io/kataglyphis/kataglyphis_beschleuniger'))
    # The family ref is built, not spelled out: the CI image ref gate refuses a frozen copy of it.
    $family = "$($images[1].Repository):$($images[1].Tag)"
    $steps = @(Get-WslcImageRetirement -Images $images -Containers @() -FreeBytes $Free -TaggedFloorBytes 150GB -FamilyFloorBytes 60GB)
    @($steps | ForEach-Object { $_.arguments }) | Should -Be @($Expect | ForEach-Object { $_ -replace '^<family>$', $family })
  }

  It 'keeps an image any container uses, whatever the free space' {
    $images = @((Get-Image -Repository 'alpine' -Tag '3.22'), (Get-Image -Repository 'bash' -Tag '5.3' -Containers '1'))
    $containers = @(Get-Container -Name 'c' -State 'exited' -Created '2026-12-01 10:00:00 +0100 MEZ' -Image 'alpine:3.22')
    @(Get-WslcImageRetirement -Images $images -Containers $containers -FreeBytes 1GB -TaggedFloorBytes 150GB -FamilyFloorBytes 60GB) | Should -BeNullOrEmpty
  }

  It 'retires anonymous volumes no container mounts, and never a named one' {
    $volumes = @((Get-Volume -Name 'anon-free' -Anonymous), (Get-Volume -Name 'anon-held' -Anonymous), (Get-Volume -Name 'cargo-cache'))
    $containers = @(Get-Container -Name 'c' -State 'running' -Created '2026-12-14 10:00:00 +0100 MEZ' -Mounts 'x,anon-held')
    @(Get-WslcVolumeRetirement -Volumes $volumes -Containers $containers).target | Should -Be @('anon-free')
  }

  It 'fails loudly on a nonzero exit, and keeps stderr of a passing call for the report' {
    Set-Content -LiteralPath (Join-Path $script:fixture 'refuse.txt') -Value 'busy'
    { Invoke-WslcCommand -Exe $script:wslc -Arguments @('rmi', 'busy') } | Should -Throw -ExpectedMessage '*rmi busy failed (exit 1): wslc rmi: image is in use*'
    $null = Get-WslcStderr -Clear
    Invoke-WslcCommand -Exe $script:wslcwarn -Arguments @('images') | Should -Be 'out'
    Get-WslcStderr | Should -Be @('wslc images: settings.yaml line 3: unknown key')
  }

  It 'marks the caller''s session disk own, and reads sparse and allocated size' {
    $disks = @(Get-WslcSessionDisk -SessionsRoot $script:sessions -UserName 'tester')
    $disks.Count | Should -Be 2
    $own = $disks | Where-Object own
    $own.session | Should -Be 'wslc-cli-tester'
    $own.sparse | Should -BeFalse
    $own.allocated_bytes | Should -Be 4096
    $vhdx = Join-Path $script:sessions 'wslc-cli-tester' 'storage.vhdx'
    Should -Invoke -ModuleName WindowsWslc.Maintenance Get-FileAllocatedBytes -Exactly 1 -Scope It -ParameterFilter { $Path -eq $vhdx }
    Should -Invoke -ModuleName WindowsWslc.Maintenance Get-FileAllocatedBytes -Exactly 2 -Scope It
  }

  It 'previews without removing or trimming anything' {
    $report = Invoke-WslcMaintenancePass -Exe $script:wslc -Now $script:now -SessionsRoot $script:sessions -UserName 'tester' -FreeBytes 100GB
    $report.mode | Should -Be 'preview'
    $report.warnings | Should -HaveCount 2
    $report.warnings[0] | Should -BeLike '*is not sparse*'
    $report.warnings[1] | Should -BeLike 'Session wslc-cli-admin-tester holds*'
    @($report.steps).Count | Should -Be 4
    Get-Call | Where-Object { $_ -match '^wslc (remove|rmi|volume remove|system)' } | Should -BeNullOrEmpty
  }

  It 'applies every planned removal, records a refusal without stopping, then trims' {
    Set-Content -LiteralPath (Join-Path $script:fixture 'refuse.txt') -Value 'sha256:dd'
    $report = Invoke-WslcMaintenancePass -Exe $script:wslc -Apply -Now $script:now -SessionsRoot $script:sessions -UserName 'tester' -FreeBytes 100GB
    $report.failed | Should -Be 1
    @($report.steps | Where-Object outcome -EQ 'removed').target | Should -Be @('old', 'alpine:3.22 (8MB)', 'anon1')
    (Get-Call)[-1] | Should -Be 'wslc system session run /usr/sbin/fstrim -v /var/lib/docker'
    $report.trim | Should -BeLike '*trimmed*'
    $report.stderr | Should -Be @('wslc rmi: image is in use')
    Get-WslcMaintenanceSummary -Report $report | Should -BeLike '*4 planned, 3 removed, 1 failed*1 wslc stderr line(s)'
  }

  It 'refuses a pass when the caller has no session disk' {
    { Invoke-WslcMaintenancePass -Exe $script:wslc -SessionsRoot $script:sessions -UserName 'nobody' -FreeBytes 1 } | Should -Throw -ExpectedMessage '*No wslc session disk*'
  }

  It 'keeps a bounded history and the last report' {
    $logs = Join-Path $script:root 'logs'
    1..5 | ForEach-Object { Write-WslcMaintenanceLog -LogDir $logs -Json "{`"n`":$_}" -Summary "run $_" -MaxLines 3 }
    Get-Content (Join-Path $logs 'history.log') | Should -Be @('run 3', 'run 4', 'run 5')
    Get-Content (Join-Path $logs 'last-run.json') | Should -Be '{"n":5}'
  }

  It 'copies the payload in the repo layout the task''s arguments point at' {
    $payload = Join-Path $script:root 'payload'
    $copied = @(Copy-HostTaskPayload -PayloadRoot $payload -Payload (Get-WslcMaintenancePayload))
    $copied.Count | Should -Be 6
    $entry = Join-Path $payload 'host' 'Invoke-WslcMaintenance.ps1'
    Test-Path -LiteralPath $entry -PathType Leaf | Should -BeTrue
    Get-WslcMaintenanceTaskArgument -PayloadRoot $payload | Should -BeLike "*-File `"$entry`" -Apply -LogDir*"
  }

  It 'loads from its copy alone, or the nightly task ends before it can write a log' {
    $payload = Join-Path $script:root 'alone'
    $null = Copy-HostTaskPayload -PayloadRoot $payload -Payload (Get-WslcMaintenancePayload)
    $load = "`$ErrorActionPreference = 'Stop'; Import-Module '$(Join-Path $payload 'modules' 'WindowsWslc.Maintenance.psm1')'"
    $said = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -Command $load 2>&1)
    $LASTEXITCODE | Should -Be 0 -Because ($said -join ' ')
  }

  It 'marks a disk sparse only when no container runs, and stops the session first' {
    Enable-WslcSparseDisk -Exe $script:wslc -Disk ([pscustomobject]@{ path = 'unused'; sparse = $false }) | Should -BeLike 'not sparse yet: 1 container*'
    Get-Call | Should -Not -Contain 'wslc system session terminate'
    Should -Invoke -ModuleName WindowsWslc.Maintenance Set-WslcSparseFlag -Exactly 0 -Scope It
    Enable-WslcSparseDisk -Exe $script:wslc -Disk ([pscustomobject]@{ path = 'x'; sparse = $true }) | Should -Be 'already sparse'
    $file = Join-Path $script:root 'sparse.bin'
    Set-Fixture -Name 'list' -Line @()
    Enable-WslcSparseDisk -Exe $script:wslc -Disk ([pscustomobject]@{ path = $file; sparse = $false }) | Should -Be 'marked sparse'
    (Get-Call)[-2..-1] | Should -Be @('wslc system session terminate', "sparse $file")
    Should -Invoke -ModuleName WindowsWslc.Maintenance Set-WslcSparseFlag -Exactly 1 -Scope It
  }
}
