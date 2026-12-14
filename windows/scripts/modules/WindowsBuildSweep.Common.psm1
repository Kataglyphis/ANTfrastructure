# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

# Build-sweep harness only; which builds to run stays in the consuming script.

Set-StrictMode -Version Latest

# Resolve-NerdctlExe, for -Engine nerdctl; no -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level.
if (-not (Get-Command Resolve-NerdctlExe -ErrorAction SilentlyContinue)) {
  Import-Module (Join-Path $PSScriptRoot 'WindowsContainerBuild.Reuse.psm1') -DisableNameChecking
}

function Invoke-SweepStep {
  <#
    .SYNOPSIS
      Runs one sweep step and returns a result instead of throwing, so one failure never aborts the rest.
    .PARAMETER Name
      Human-readable step name, used in the progress and summary output.
    .PARAMETER Action
      The build; a thrown exception or a non-zero $LASTEXITCODE both count as failure.
    .PARAMETER Skip
      Report the step as skipped without running it; not a failure.
    .PARAMETER SkipReason
      Shown next to a skipped step so the log says why coverage is missing.
    .OUTPUTS
      PSCustomObject: Name, Ok, Skipped, ExitCode, Message.
  #>
  param(
    [Parameter(Mandatory)] [string]$Name,
    [Parameter(Mandatory)] [scriptblock]$Action,
    [switch]$Skip,
    [string]$SkipReason = ''
  )

  Write-Host ''
  Write-Host "=== $Name ===" -ForegroundColor Cyan

  if ($Skip) {
    Write-Host "Skipped. $SkipReason" -ForegroundColor Yellow
    return [pscustomobject]@{ Name = $Name; Ok = $true; Skipped = $true; ExitCode = 0; Message = $SkipReason }
  }

  # Cleared so an earlier native command's code cannot be misread as this step's.
  $global:LASTEXITCODE = 0
  try {
    & $Action
    $code = if ($null -eq $global:LASTEXITCODE) { 0 } else { $global:LASTEXITCODE }

    if ($code -ne 0) {
      Write-Host "$Name FAILED (exit code $code)." -ForegroundColor Red
      return [pscustomobject]@{ Name = $Name; Ok = $false; Skipped = $false; ExitCode = $code; Message = "exit code $code" }
    }

    Write-Host "$Name PASSED." -ForegroundColor Green
    return [pscustomobject]@{ Name = $Name; Ok = $true; Skipped = $false; ExitCode = 0; Message = '' }
  } catch {
    # Never rethrown: one broken configuration must not cost the results after it.
    Write-Host "$Name threw: $_" -ForegroundColor Red
    return [pscustomobject]@{ Name = $Name; Ok = $false; Skipped = $false; ExitCode = 1; Message = "$_" }
  }
}

function Test-LinuxContainerSupport {
  <#
    .SYNOPSIS
      Returns $true when this host can actually run a Linux container.
    .DESCRIPTION
      Runs a trivial Linux image: every static check misjudges some engine mode.
    .PARAMETER Image
      Probe image. Must be tiny and must exist for linux/amd64.
  #>
  param(
    [string]$Image = 'alpine',
    [string]$DockerExe = 'docker'
  )

  try {
    $token = 'linux-ok'
    # wslc has no --platform and runs only the host's own arch.
    $platformArgs = @(if (-not (Test-WslcEngine -Exe $DockerExe)) { '--platform', 'linux/amd64' })
    $output = & $DockerExe run --rm @platformArgs $Image echo $token 2>$null
    return (@($output) -contains $token)
  } catch {
    return $false
  }
}

function Test-WslcEngine {
  # wslc.exe is the WSL containers CLI; it rejects --platform, --privileged and --device.
  param([Parameter(Mandatory)][string]$Exe)
  [IO.Path]::GetFileNameWithoutExtension($Exe) -eq 'wslc'
}

function Get-LinuxRunPlatformArgs {
  # A flag wslc lacks fails here by name; dropping it would run another container than asked.
  param([Parameter(Mandatory)][string]$Exe, [string]$Platform, [switch]$Privileged, [string[]]$Device = @())
  if (-not (Test-WslcEngine -Exe $Exe)) { return $(if ($Platform) { @('--platform', $Platform) } else { @() }) }
  $native = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'linux/arm64' } else { 'linux/amd64' }
  if ($Platform -and $Platform -ne $native) { throw "wslc has no --platform and runs only $native; run $Platform on a Linux host" }
  if ($Privileged) { throw 'wslc has no --privileged; run this step on a Linux host' }
  if (@($Device).Count -gt 0) { throw 'wslc has no --device; run this step on a Linux host' }
  @()
}

function Invoke-InLinuxContainerBuild {
  <#
    .SYNOPSIS
      Runs a bash command inside a Linux container with the repo bind-mounted.
    .PARAMETER RepoRoot
      Host path bind-mounted at -WorkDir.
    .PARAMETER Image
      Fully qualified image reference to run; it also chowns -NamedVolumes, so no stock image is pulled.
    .PARAMETER Command
      Bash command run with `set -e` prepended, so a failing line fails the step.
    .PARAMETER Engine
      docker (default), nerdctl (Resolve-NerdctlExe) or wslc, a Windows host's engine; an explicit -DockerExe still wins.
    .PARAMETER Platform
      Overrides linux/amd64; wslc runs only the host's arch, see docs/linux-containers-on-windows.md.
    .PARAMETER Name / -KeepContainer
      Name the container and keep it after exit, so a failed run can be inspected.
    .PARAMETER NamedVolumes
      'volume-name:/mount/path' entries, chowned to uid 1001; long --mount form, as Windows nerdctl binds `-v name:/path`.
    .PARAMETER EnvFile
      Passed through as --env-file.
    .PARAMETER Env
      'NAME=value' entries, each passed as -e.
    .PARAMETER ExtraMount
      Whole --mount specs, e.g. 'type=bind,source=C:\key,target=/run/secrets/key,readonly'.
    .PARAMETER Device
      Host devices passed as --device, e.g. /dev/kvm.
  #>
  param(
    [Parameter(Mandatory)] [string]$RepoRoot,
    [Parameter(Mandatory)] [string]$Image,
    [Parameter(Mandatory)] [string]$Command,
    [string]$WorkDir = '/workspace',
    [string]$DockerExe = 'docker',
    [ValidateSet('docker', 'nerdctl', 'wslc')] [string]$Engine = 'docker',
    [string]$Platform = 'linux/amd64',
    [string]$Name = '',
    [switch]$KeepContainer,
    [string[]]$NamedVolumes = @(),
    [string]$EnvFile = '',
    [string[]]$Env = @(),
    [string[]]$ExtraMount = @(),
    [string[]]$Device = @(),
    [switch]$Privileged
  )

  $exe = if ($PSBoundParameters.ContainsKey('DockerExe')) { $DockerExe } elseif ($Engine -eq 'nerdctl') { Resolve-NerdctlExe } elseif ($Engine -eq 'wslc') { 'wslc' } else { 'docker' }
  $platformArgs = @(Get-LinuxRunPlatformArgs -Exe $exe -Platform $Platform -Privileged:$Privileged -Device $Device)

  foreach ($spec in $NamedVolumes) {
    $volume = $spec.Split(':')[0]
    # Both steps are safe to repeat, so no exists-check to get wrong.
    & $exe volume create $volume 2>$null | Out-Null
    & $exe run --rm --user root --mount "type=volume,source=$volume,target=/v" @platformArgs `
      --entrypoint chown $Image -R 1001:1001 /v | Out-Null
  }

  $runArgs = @('run')
  if (-not $KeepContainer) { $runArgs += '--rm' }
  if ($Name) { $runArgs += @('--name', $Name) }
  if ($Privileged) { $runArgs += '--privileged' }
  foreach ($dev in $Device) { $runArgs += @('--device', $dev) }
  $runArgs += $platformArgs
  if ($EnvFile) { $runArgs += @('--env-file', $EnvFile) }
  foreach ($pair in $Env) { $runArgs += @('-e', $pair) }
  $runArgs += @('-v', "${RepoRoot}:${WorkDir}", '-w', $WorkDir)
  foreach ($spec in $NamedVolumes) {
    $parts = $spec.Split(':')
    $runArgs += @('--mount', "type=volume,source=$($parts[0]),target=$($parts[1])")
  }
  foreach ($spec in $ExtraMount) { $runArgs += @('--mount', $spec) }
  # A caller's here-string carries its file's CRLF, and bash reads `set -e<CR>` as an invalid option.
  $runArgs += @($Image, 'bash', '-c', "set -e`n$($Command -replace "`r`n", "`n")")

  & $exe @runArgs
}

function Write-SweepSummary {
  <#
    .SYNOPSIS
      Prints the per-step summary and returns the aggregate exit code.
    .DESCRIPTION
      The first non-zero exit code, so the caller exits with a real build's code; 0 when every run step passed.
  #>
  param(
    [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]]$Result
  )

  $failed = @($Result | Where-Object { -not $_.Ok })
  $skipped = @($Result | Where-Object { $_.Skipped })

  Write-Host ''
  Write-Host ('=' * 60)
  foreach ($r in $Result) {
    $label = if ($r.Skipped) { 'SKIP' } elseif ($r.Ok) { 'PASS' } else { 'FAIL' }
    $color = if ($r.Skipped) { 'Yellow' } elseif ($r.Ok) { 'Green' } else { 'Red' }
    Write-Host ("  [{0}] {1}{2}" -f $label, $r.Name, $(if ($r.Message) { " - $($r.Message)" } else { '' })) -ForegroundColor $color
  }
  Write-Host ('=' * 60)

  if ($failed.Count -eq 0) {
    $note = if ($skipped.Count -gt 0) { " ($($skipped.Count) skipped)" } else { '' }
    Write-Host "=== ALL BUILDS PASSED$note ===" -ForegroundColor Green
    return 0
  }

  # Bound first: under StrictMode .ExitCode on an empty Select-Object throws, the all-thrown case.
  $firstCoded = @($failed | Where-Object { $_.ExitCode -ne 0 }) | Select-Object -First 1
  $aggregate = if ($firstCoded) { $firstCoded.ExitCode } else { 1 }
  Write-Host "=== $($failed.Count) BUILD(S) FAILED (aggregate exit code $aggregate) ===" -ForegroundColor Red
  return $aggregate
}

Export-ModuleMember -Function Invoke-SweepStep, Test-LinuxContainerSupport,
  Invoke-InLinuxContainerBuild, Write-SweepSummary
