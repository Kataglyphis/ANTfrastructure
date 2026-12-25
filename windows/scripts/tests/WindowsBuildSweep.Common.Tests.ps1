#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# `cmd /c exit N`, not a mock: the bug is about a native command's $LASTEXITCODE, which a PowerShell fake never sets.

Describe 'WindowsBuildSweep.Common' {
  BeforeAll {
    $modulePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsBuildSweep.Common.psm1'
    Import-Module $modulePath -Force
  }

  Context 'Invoke-SweepStep' {
    It 'reports success for a step that completes cleanly' {
      $r = Invoke-SweepStep -Name 'ok' -Action { 'work' | Out-Null }

      $r.Ok | Should -BeTrue
      $r.Skipped | Should -BeFalse
      $r.ExitCode | Should -Be 0
    }

    It 'reports failure on a non-zero exit code from a native command' {
      $r = Invoke-SweepStep -Name 'native-fail' -Action { & cmd /c exit 3 }

      $r.Ok | Should -BeFalse
      $r.ExitCode | Should -Be 3
    }

    It 'returns the result alone and shows the action''s own output, <Label>' -ForEach @(
      @{ Label = 'of a step that passes'; Action = { 'a line'; & cmd /c echo native }; Ok = $true; Lines = 2 }
      @{ Label = 'of one that fails'; Action = { & cmd /c 'echo native& exit 3' }; Ok = $false; Lines = 1 }
    ) {
      Mock -ModuleName WindowsBuildSweep.Common -CommandName Out-Host {}
      $results = @(Invoke-SweepStep -Name 'loud' -Action $Action)

      $results.Count | Should -Be 1
      $results[0].Ok | Should -Be $Ok
      Should -Invoke Out-Host -ModuleName WindowsBuildSweep.Common -Times $Lines -Exactly
    }

    It 'reports failure on a thrown exception without rethrowing it' {
      # The whole point: the sweep must survive so later steps still run.
      $r = Invoke-SweepStep -Name 'throwing' -Action { throw 'boom' }

      $r.Ok | Should -BeFalse
      $r.Message | Should -Match 'boom'
    }

    It 'does not inherit a stale exit code from an earlier native command' {
      & cmd /c exit 9
      $r = Invoke-SweepStep -Name 'clean-after-stale' -Action { 'work' | Out-Null }

      $r.Ok | Should -BeTrue
      $r.ExitCode | Should -Be 0
    }

    It 'does not run the action when skipped' {
      $script:ran = $false
      $r = Invoke-SweepStep -Name 'skipped' -Skip -SkipReason 'no runtime' -Action { $script:ran = $true }

      $script:ran | Should -BeFalse
      $r.Skipped | Should -BeTrue
      $r.Ok | Should -BeTrue
    }
  }

  Context 'Write-SweepSummary' {
    It '<Name>' -ForEach @(
      @{ Name = 'returns 0 when every step passed'; Expected = 0; Result = @(
        [pscustomobject]@{ Name = 'a'; Ok = $true; Skipped = $false; ExitCode = 0; Message = '' }
        [pscustomobject]@{ Name = 'b'; Ok = $true; Skipped = $true; ExitCode = 0; Message = 'skipped' }
      ) }
      @{ Name = 'returns the first non-zero exit code rather than a synthesised 1'; Expected = 7; Result = @(
        [pscustomobject]@{ Name = 'a'; Ok = $true; Skipped = $false; ExitCode = 0; Message = '' }
        [pscustomobject]@{ Name = 'b'; Ok = $false; Skipped = $false; ExitCode = 7; Message = 'exit code 7' }
        [pscustomobject]@{ Name = 'c'; Ok = $false; Skipped = $false; ExitCode = 5; Message = 'exit code 5' }
      ) }
      @{ Name = 'returns 1 when a step failed by throwing with no exit code'; Expected = 1; Result = @(
        [pscustomobject]@{ Name = 'a'; Ok = $false; Skipped = $false; ExitCode = 0; Message = 'boom' }
      ) }
    ) {
      Write-SweepSummary -Result $Result | Should -Be $Expected
    }

    It 'accepts an empty result set' {
      Write-SweepSummary -Result @() | Should -Be 0
    }
  }

  Context 'Test-LinuxContainerSupport' {
    It 'returns $false when the docker executable is missing' {
      Test-LinuxContainerSupport -DockerExe 'docker-that-does-not-exist' | Should -BeFalse
    }
  }

  Context 'Invoke-InLinuxContainerBuild' {
    # A fake engine that records its arguments, resolved by the tested code in a child scope; only the global scope survives it.
    function script:Invoke-WithFakeEngine {
        param([Parameter(Mandatory)][scriptblock]$Body, [switch]$AllCalls, [string]$Name = 'FakeEngineRun')
        $calls = [Collections.Generic.List[object]]::new()
        $definition = { $calls.Add(@($args)); $global:LASTEXITCODE = 0 }.GetNewClosure()
        $null = Invoke-WithTestFunction -Name $Name -Definition $definition -Body $Body
        if ($AllCalls) { foreach ($call in $calls) { $call -join ' ' } }
        elseif ($calls.Count) { return $calls[-1] }
    }

    It 'hands bash LF-only lines when the command came from a CRLF file' {
      # A here-string in a CRLF-checked-out script keeps its CRs; bash then rejects `set -e<CR>`.
      $args_seen = Invoke-WithFakeEngine {
        Invoke-InLinuxContainerBuild -RepoRoot 'C:\repo' -Image 'img' -Command "echo a`r`necho b`r`n" -DockerExe 'FakeEngineRun'
      }
      $args_seen[-3..-1] -join '|' | Should -BeExactly "bash|-c|set -e`necho a`necho b`n"
    }

    function script:Get-FakeEngineCall {
        param([Parameter(Mandatory)][scriptblock]$Body, [string]$Name = 'FakeEngineRun')
        Invoke-WithFakeEngine -Body $Body -AllCalls -Name $Name
    }

    function script:Get-HostArchRunCall {
        # wslc runs only the host's arch, so these cases pin it.
        param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][hashtable]$Extra, [string]$Pattern)
        @(Invoke-WithEnv @{ PROCESSOR_ARCHITECTURE = 'AMD64' } {
          Get-FakeEngineCall -Name $Name {
            $run = { Invoke-InLinuxContainerBuild -RepoRoot 'C:\repo' -Image 'img' -Command 'true' @Extra }
            if ($Pattern) { $run | Should -Throw -ExpectedMessage "*$Pattern*" } else { & $run }
          }
        })
    }

    BeforeAll {
      # The run cases below differ only in the options added to this one fake-engine call.
      $script:runArgs = @{ RepoRoot = 'C:\repo'; Image = 'img'; Command = 'true'; DockerExe = 'FakeEngineRun' }
    }

    It 'gives a named volume to the run''s user with the image it runs, <Label>, never a stock image' -ForEach @(
      @{ Label = 'on its platform'; Name = 'FakeEngineRun'; Extra = @{ DockerExe = 'FakeEngineRun'; Platform = 'linux/arm64'; NamedVolumes = 'cache:/cache' }; Plat = ' --platform linux/arm64' }
      @{ Label = 'under wslc without --platform on the host''s arch'; Name = 'wslc'; Extra = @{ Engine = 'wslc'; NamedVolumes = 'cache:/cache' }; Plat = '' }
    ) {
      $calls = @(Get-HostArchRunCall -Name $Name -Extra $Extra)
      $calls.Count | Should -Be 4
      $calls[0] | Should -BeExactly 'volume create cache'
      $find = "run --rm --user root --mount type=volume,source=cache,target=/v$Plat --entrypoint find img /v"
      $calls[1] | Should -BeExactly "$find -maxdepth 0 -user 1001 -group 1001"
      $calls[2] | Should -BeExactly "$find -depth -exec chown -h 1001:1001 {} +"
      $calls[3] | Should -BeLike "run --rm$Plat -e KATAGLYPHIS_IN_CONTAINER=1 -v C:\repo:/workspace -w /workspace --mount type=volume,source=cache,target=/cache img bash -c *"
      ($calls -join ' ') | Should -Not -Match 'alpine'
    }

    It 'walks through a named volume only when its root is not the run''s user''s yet' {
      # find prints the root that has the owner it was asked for.
      $engine = { $State.Add($args -join ' '); $global:LASTEXITCODE = 0; if ("$args" -match 'source=warm,.* -maxdepth 0 -user 7$') { '/v' } }
      $calls = [Collections.Generic.List[string]]::new()
      $null = Invoke-WithTestFunction -Name FakeEngineRun -FixtureState $calls -Definition $engine -Body {
        Invoke-InLinuxContainerBuild @script:runArgs -User 7 -NamedVolumes 'warm:/build', 'new:/cache'
      }
      $changes = @($calls -like '* chown *')
      $changes.Count | Should -Be 1
      $changes[0] | Should -BeLike '*source=new,*-exec chown -h 7 {} +'
    }

    It 'stops when a named volume cannot be given to the run''s user' {
      $calls = [Collections.Generic.List[string]]::new()
      $engine = { $State.Add($args[0]); $global:LASTEXITCODE = if ($args -contains 'chown') { 5 } else { 0 } }
      $null = Invoke-WithTestFunction -Name FakeEngineRun -FixtureState $calls -Definition $engine -Body {
        { Invoke-InLinuxContainerBuild @script:runArgs -NamedVolumes 'cache:/cache' } | Should -Throw 'the volume cache could not be given to 1001:1001: exit code 5'
      }
      $calls -join ' ' | Should -BeExactly 'volume run run'
    }

    It 'refuses a named volume that is not name:/path before any engine call: <Entry>' -ForEach @(
      @{ Entry = 'cache:/cache:ro' }, @{ Entry = 'cache' }, @{ Entry = ':/cache' }, @{ Entry = 'cache:relative' }
    ) {
      $calls = @(Get-FakeEngineCall { { Invoke-InLinuxContainerBuild @script:runArgs -NamedVolumes 'ok:/ok', $Entry } | Should -Throw "*, not '$Entry'" })
      $calls.Count | Should -Be 0
    }

    It 'passes -Privileged, -Device, -Env and -ExtraMount to the run, and marks the container before -Env' {
      $calls = @(Get-FakeEngineCall {
        Invoke-InLinuxContainerBuild @script:runArgs -Privileged -Device '/dev/kvm' `
          -Env 'CI=true', 'A=b c' -ExtraMount 'type=bind,source=C:\k,target=/run/secrets/k,readonly'
      })
      $calls[-1] | Should -BeLike 'run --rm --privileged --device /dev/kvm --platform linux/amd64 -e KATAGLYPHIS_IN_CONTAINER=1 -e CI=true -e A=b c -v C:\repo:/workspace -w /workspace --mount type=bind,source=C:\k,target=/run/secrets/k,readonly img bash -c *'
    }

    It 'passes -ArgumentList on as it stands, without a shell, <Label>' -ForEach @(
      @{ Label = 'in a new container'; Extra = @{}; Lane = 'bash', '/workspace/lane.sh', '--app', 'a b', '--formats', '' }
      # Kept, so that the run is the last call.
      @{ Label = 'in a replaced one'; Extra = @{ Name = 'lane'; Replace = $true; KeepContainer = $true }; Lane = 'bash', '/lane.sh', '' }
      @{ Label = 'one empty argument too'; Extra = @{}; Lane = @('') }
    ) {
      $seen = Invoke-WithFakeEngine { Invoke-InLinuxContainerBuild -RepoRoot 'C:\repo' -Image 'img' -ArgumentList $Lane -DockerExe 'FakeEngineRun' @Extra }
      $seen[(-1 - $Lane.Count)..-1] -join '|' | Should -BeExactly "img|$($Lane -join '|')"
    }

    It 'on a rootless Linux engine <Label>' -ForEach @(
      # Root writes any volume, so no chown stands between the volume and the run.
      @{ Label = 'runs as root, whose tar leaves owners alone'; Extra = @{}; Expected = @('volume create c', '*--user 0:0 --platform linux/amd64 -e KATAGLYPHIS_IN_CONTAINER=1 -e TAR_OPTIONS=--no-same-owner -v *') }
      @{ Label = 'lets the caller''s TAR_OPTIONS win'; Extra = @{ Env = 'TAR_OPTIONS=-v' }; Expected = @('volume create c', '*-e TAR_OPTIONS=--no-same-owner -e TAR_OPTIONS=-v -v *') }
      @{ Label = 'gives -User to the run and its volume'; Extra = @{ User = '7:8' }; Expected = @('volume create c', '* -user 7 -group 8', '* chown -h 7:8 {} +', 'run --rm --user 7:8 --platform linux/amd64 -e KATAGLYPHIS_IN_CONTAINER=1 -v *') }
    ) {
      Mock -ModuleName WindowsBuildSweep.Common -CommandName Test-RootlessLinuxEngine { $true }
      $seen = @(Get-FakeEngineCall { Invoke-InLinuxContainerBuild @script:runArgs -NamedVolumes 'c:/cache' @Extra })
      $seen.Count | Should -Be $Expected.Count
      for ($i = 0; $i -lt $Expected.Count; $i++) { $seen[$i] | Should -BeLike $Expected[$i] }
    }

    It 'takes an engine for rootless only on a Linux host: <Options>, Linux <LinuxHost>' -ForEach @(
      @{ Options = '[name=seccomp,profile=builtin name=cgroupns name=rootless]'; LinuxHost = $true; Rootless = $true; Calls = 1 }
      @{ Options = '[name=seccomp,profile=builtin name=cgroupns]'; LinuxHost = $true; Rootless = $false; Calls = 1 }
      @{ Options = '[name=rootless]'; LinuxHost = $false; Rootless = $false; Calls = 0 }
    ) {
      $state = [pscustomobject]@{ Options = $Options; Calls = [Collections.Generic.List[object]]::new() }
      $answer = Invoke-WithTestFunction -Name FakeEngineRun -FixtureState $state -Definition { $State.Calls.Add(@($args)); $State.Options } -Body {
        & (Get-Module WindowsBuildSweep.Common) { param($linux) Test-RootlessLinuxEngine -Exe FakeEngineRun -LinuxHost $linux } $LinuxHost
      }
      $answer | Should -Be $Rootless
      $state.Calls.Count | Should -Be $Calls
    }

    # An engine whose run exits 7 and whose removals exit 1, as a real one does when no such container is there.
    function script:Invoke-ReplacingRun {
        param([hashtable]$Extra = @{}, [switch]$Interrupted)
        $state = [pscustomobject]@{ Calls = [Collections.Generic.List[string]]::new(); Interrupted = $Interrupted }
        $engine = {
            $State.Calls.Add(($args -join ' ') -replace '(?s) --platform.*')
            $global:LASTEXITCODE = if ($args[0] -eq 'run') { 7 } else { 1 }
            if ($args[0] -eq 'run' -and $State.Interrupted) { throw 'interrupted' }
        }
        Invoke-WithTestFunction -Name FakeEngineRun -FixtureState $state -Definition $engine -Body {
            $run = { Invoke-InLinuxContainerBuild @script:runArgs -Name lane -Replace @Extra }
            if ($Interrupted) { $run | Should -Throw 'interrupted' } else { & $run }
        }
        $state.Calls -join '; '
    }

    It 'replaces a leftover container of the same name, <Label>, and returns the run''s exit code' -ForEach @(
      @{ Label = 'and removes its own'; Call = @{}; Expected = 'rm --force lane; run --rm --name lane; rm --force lane' }
      @{ Label = 'its own after an interrupt too'; Call = @{ Interrupted = $true }; Expected = 'rm --force lane; run --rm --name lane; rm --force lane' }
      @{ Label = 'and keeps its own when asked'; Call = @{ Extra = @{ KeepContainer = $true } }; Expected = 'rm --force lane; run --name lane' }
    ) {
      Invoke-ReplacingRun @Call | Should -BeExactly $Expected
      $global:LASTEXITCODE | Should -Be 7
    }

    It 'removes its own after Ctrl+Break and q too, which end the run at the debugger''s next line' {
      # Stopping the debugger ends the whole pipeline, so this run has a runspace of its own.
      $calls = [Collections.Generic.List[string]]::new()
      $shell = [powershell]::Create().AddScript({
          param($module, $calls)
          [runspace]::DefaultRunspace.Debugger.add_DebuggerStop({
              # A native engine has no line of its own to stop at, so the stand-in's are stepped over.
              $args[1].ResumeAction = if ($args[1].InvocationInfo.ScriptName -like '*WindowsBuildSweep.Common.psm1') { 'Stop' } else { 'StepInto' }
            })
          function global:FakeEngineRun {
            $calls.Add($args[0..1] -join ' ')
            if ($args[0] -eq 'run') { [runspace]::DefaultRunspace.Debugger.SetDebuggerStepMode($true) }
          }
          Import-Module $module
          Invoke-InLinuxContainerBuild -RepoRoot 'C:\repo' -Image img -Command true -DockerExe FakeEngineRun -Name lane -Replace
          $calls.Add('not reached')
        }).AddArgument($modulePath).AddArgument($calls)
      try {
        $null = $shell.Invoke()
        $calls -join '; ' | Should -BeExactly 'rm --force; run --rm; rm --force'
      } finally { $shell.Dispose() }
    }

    It 'leaves another run''s container alone without -Replace, and refuses -Replace without a name' {
      @(Get-FakeEngineCall { Invoke-InLinuxContainerBuild @script:runArgs -Name lane }) -join '; ' | Should -Not -Match 'rm --force'
      $calls = @(Get-FakeEngineCall { { Invoke-InLinuxContainerBuild @script:runArgs -Replace } | Should -Throw '*needs the -Name*' })
      $calls.Count | Should -Be 0
    }

    It 'finds nerdctl through Resolve-NerdctlExe when -Engine nerdctl names no -DockerExe' {
      Mock -ModuleName WindowsBuildSweep.Common -CommandName Resolve-NerdctlExe { 'FakeEngineRun' }
      $calls = @(Get-FakeEngineCall { Invoke-InLinuxContainerBuild -RepoRoot 'C:\repo' -Image 'img' -Command 'true' -Engine nerdctl })
      $calls.Count | Should -Be 1
      Should -Invoke Resolve-NerdctlExe -ModuleName WindowsBuildSweep.Common -Times 1 -Exactly
    }

    It 'refuses by name what wslc lacks, before any engine call' -ForEach @(
      @{ Extra = @{ Engine = 'wslc'; Platform = 'linux/arm64' }; Pattern = 'wslc has no --platform and runs only linux/amd64' }
      @{ Extra = @{ Engine = 'wslc'; Privileged = $true }; Pattern = 'wslc has no --privileged' }
      @{ Extra = @{ Engine = 'wslc'; Device = @('/dev/kvm') }; Pattern = 'wslc has no --device' }
    ) {
      $calls = @(Get-HostArchRunCall -Name wslc -Extra $Extra -Pattern $Pattern)
      $calls.Count | Should -Be 0
    }

    It 'probes a wslc host without --platform' {
      $calls = @(Get-FakeEngineCall -Name wslc { $null = Test-LinuxContainerSupport -DockerExe 'wslc' })
      $calls[0] | Should -BeExactly 'run --rm alpine echo linux-ok'
    }
  }
}
