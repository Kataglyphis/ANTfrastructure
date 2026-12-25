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
      The build; a thrown exception or a non-zero $LASTEXITCODE both count as failure. Its output goes to the console.
    .PARAMETER Skip
      Report the step as skipped without running it; not a failure.
    .PARAMETER SkipReason
      Shown next to a skipped step so the log says why coverage is missing.
    .OUTPUTS
      One PSCustomObject: Name, Ok, Skipped, ExitCode, Message.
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
    # A line of output beside the result would count as a failed step in the caller's list.
    & $Action | Out-Host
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

function Test-RootlessLinuxEngine {
  # Only on a Linux host is a rootless engine's root the host user; the engine's VM on Windows maps nobody the host knows.
  param([Parameter(Mandatory)][string]$Exe, [bool]$LinuxHost = $IsLinux)
  $LinuxHost -and "$(& $Exe info --format '{{.SecurityOptions}}' 2>$null)" -match 'name=rootless'
}

function Get-LinuxRunOptionArgs {
  # The option before each value; an empty value drops out.
  param([Parameter(Mandatory)][string]$Option, [AllowEmptyCollection()][AllowEmptyString()][string[]]$Value)
  foreach ($item in $Value) { if ($item) { $Option; $item } }
}

function Initialize-LinuxRunVolume {
  # Creates the named volumes and hands each to -Owner once: a walk over a warm build tree would delay every start.
  param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Image, [Parameter(Mandatory)][string]$Owner,
    [string[]]$NamedVolumes, [string[]]$PlatformArgs)
  $user, $group = $Owner -split ':', 2
  $owned = @('-maxdepth', '0', '-user', $user) + @(Get-LinuxRunOptionArgs '-group' $group)
  foreach ($spec in $NamedVolumes) {
    $volume = $spec.Split(':')[0]
    & $Exe volume create $volume 2>$null | Out-Null
    # Root writes any volume.
    if ($Owner -match '^(0|root)(:|$)') { continue }
    $find = @('run', '--rm', '--user', 'root', '--mount', "type=volume,source=$volume,target=/v") + $PlatformArgs + @('--entrypoint', 'find', $Image, '/v')
    if (@(& $Exe @find @owned) -contains '/v') { continue }
    # -depth takes the volume's root last, so a change that was cut off starts again.
    & $Exe @find -depth -exec chown -h $Owner '{}' '+' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "the volume $volume could not be given to ${Owner}: exit code $LASTEXITCODE" }
  }
}

function Invoke-ReplacedContainerRun {
  # Runs the engine between two removals of the container: an interrupted client leaves it up, and its name taken.
  param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][AllowEmptyString()][string[]]$RunArgs, [switch]$Keep)
  & $Exe rm --force $Name 2>&1 | Out-Null
  # Ctrl+Break stops the debugger at the next line, and q there would skip the rest of a finally block: so one line follows here.
  try { & $Exe @RunArgs; $code = $LASTEXITCODE }
  finally {
    # The caller reads the run's exit code, not the removal's.
    $code = $LASTEXITCODE
    if (-not $Keep) { & $Exe rm --force $Name 2>&1 | Out-Null }
    $global:LASTEXITCODE = $code
  }
}

function Invoke-InLinuxContainerBuild {
  <#
    .SYNOPSIS
      Runs a command inside a Linux container with the repo bind-mounted, and leaves its exit code in $LASTEXITCODE.
    .PARAMETER RepoRoot
      Host path bind-mounted at -WorkDir.
    .PARAMETER Image
      Fully qualified image reference to run; its find and chown also prepare -NamedVolumes, so no stock image is pulled.
    .PARAMETER Command
      Bash command run with `set -e` prepended, so a failing line fails the step.
    .PARAMETER ArgumentList
      Instead of -Command: the program and its arguments, passed on as they stand, without a shell.
    .PARAMETER Engine
      docker (default), nerdctl (Resolve-NerdctlExe) or wslc, a Windows host's engine; an explicit -DockerExe still wins.
    .PARAMETER Platform
      Overrides linux/amd64; wslc runs only the host's arch, see docs/linux-containers-on-windows.md.
    .PARAMETER Name / -KeepContainer
      Name the container and keep it after exit, so a failed run can be inspected.
    .PARAMETER Replace
      Removes a container that already has -Name, and this one after an interrupt too, unless -KeepContainer.
    .PARAMETER User
      The run's user. Default: the image's, or 0:0 on a rootless Linux engine, see docs/linux-containers-on-windows.md.
    .PARAMETER NamedVolumes
      'volume-name:/mount/path' entries, given to the run's user once; no option may follow. Long --mount form, as Windows nerdctl binds `-v name:/path`.
    .PARAMETER EnvFile
      Passed through as --env-file.
    .PARAMETER Env
      'NAME=value' entries, each passed as -e after the runner's own KATAGLYPHIS_IN_CONTAINER=1, so a caller's value wins.
    .PARAMETER ExtraMount
      Whole --mount specs, e.g. 'type=bind,source=C:\key,target=/run/secrets/key,readonly'.
    .PARAMETER Device
      Host devices passed as --device, e.g. /dev/kvm.
  #>
  [CmdletBinding(DefaultParameterSetName = 'Command')]
  param(
    [Parameter(Mandatory)] [string]$RepoRoot,
    [Parameter(Mandatory)] [string]$Image,
    [Parameter(Mandatory, ParameterSetName = 'Command')] [string]$Command,
    [Parameter(Mandatory, ParameterSetName = 'ArgumentList')] [AllowEmptyString()] [string[]]$ArgumentList,
    [string]$WorkDir = '/workspace',
    [string]$DockerExe = 'docker',
    [ValidateSet('docker', 'nerdctl', 'wslc')] [string]$Engine = 'docker',
    [string]$Platform = 'linux/amd64',
    [string]$Name = '',
    [switch]$KeepContainer,
    [switch]$Replace,
    [string]$User = '',
    [string[]]$NamedVolumes = @(),
    [string]$EnvFile = '',
    [string[]]$Env = @(),
    [string[]]$ExtraMount = @(),
    [string[]]$Device = @(),
    [switch]$Privileged
  )

  # A third part, such as :ro, would be lost without a word.
  $malformed = @($NamedVolumes | Where-Object { $_ -notmatch '^[^:]+:/[^:]*$' })
  if ($malformed.Count -gt 0) { throw "-NamedVolumes takes 'volume-name:/mount/path', not '$($malformed -join "', '")'" }
  if ($Replace -and -not $Name) { throw '-Replace needs the -Name of the container to replace' }
  $exe = if ($PSBoundParameters.ContainsKey('DockerExe')) { $DockerExe } elseif ($Engine -eq 'nerdctl') { Resolve-NerdctlExe } elseif ($Engine -eq 'wslc') { 'wslc' } else { 'docker' }
  $platformArgs = @(Get-LinuxRunPlatformArgs -Exe $exe -Platform $Platform -Privileged:$Privileged -Device $Device)
  # The consumers' entry scripts refuse a run without this marker.
  $defaults = @('KATAGLYPHIS_IN_CONTAINER=1')
  if (-not $User -and (Test-RootlessLinuxEngine -Exe $exe)) {
    $User = '0:0'
    # As root, tar restores an archive's owners, and one beyond the engine's subuid range fails the extraction.
    $defaults += 'TAR_OPTIONS=--no-same-owner'
  }
  $volumeOwner = if ($User) { $User } else { '1001:1001' }
  Initialize-LinuxRunVolume -Exe $exe -Image $Image -Owner $volumeOwner -NamedVolumes $NamedVolumes -PlatformArgs $platformArgs

  $runArgs = @(
    'run'
    if (-not $KeepContainer) { '--rm' }
    Get-LinuxRunOptionArgs '--name' $Name
    Get-LinuxRunOptionArgs '--user' $User
    if ($Privileged) { '--privileged' }
    Get-LinuxRunOptionArgs '--device' $Device
    $platformArgs
    Get-LinuxRunOptionArgs '--env-file' $EnvFile
    Get-LinuxRunOptionArgs '-e' ($defaults + $Env)
    '-v', "${RepoRoot}:${WorkDir}", '-w', $WorkDir
    Get-LinuxRunOptionArgs '--mount' ($NamedVolumes -replace '^([^:]*):', 'type=volume,source=$1,target=')
    Get-LinuxRunOptionArgs '--mount' $ExtraMount
    $Image
  )
  # A caller's here-string carries its file's CRLF, and bash reads `set -e<CR>` as an invalid option.
  $runArgs += if ($PSCmdlet.ParameterSetName -eq 'ArgumentList') { $ArgumentList } else { @('bash', '-c', "set -e`n$($Command -replace "`r`n", "`n")") }

  if ($Replace) { Invoke-ReplacedContainerRun -Exe $exe -Name $Name -RunArgs $runArgs -Keep:$KeepContainer } else { & $exe @runArgs }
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
