#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Admin, never while a build solves (it restarts containerd/buildkitd); see docs/windows-host-setup.md § A5. CNI nat conf.

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    # Port the dufs sccache L2 server listens on (docs standard: 5000).
    [string]$SccachePort = '5000',

    # WebDAV store directory served by dufs. Default matches the guide (C5).
    [string]$SccacheCacheDir = 'C:\sccache-cache',

    # Extra dufs serve arguments: -A allows all read/write; restrictable per host.
    [string]$DufsExtraArgs = '-A',

    # Seconds a closed connection stays in TIME_WAIT, which every container teardown waits out (#179); 30 is the floor.
    [ValidateRange(30, 300)][int]$TcpTimedWaitDelay = 30,

    # Skip the CNI conflist authorship + apply-containerd-config (incl. .conf).
    [switch]$SkipCni,
    # Skip the GC policy + buildkitd step-log env + buildkitd restart.
    [switch]$SkipGcPolicy,
    # Skip installing/configuring dufs + the SCCACHE_WEBDAV_ENDPOINT env.
    [switch]$SkipDufs,
    # Skip the host's TcpTimedWaitDelay.
    [switch]$SkipTcpTimeWait,
    # Skip installing or upgrading the delegated build-storage maintenance tasks.
    [switch]$SkipMaintenance,
    # Skip the live-build guard (you are SURE nothing is solving right now).
    [switch]$Force,
    # Only print what would change; sub-scripts run with their -ReportOnly.
    [switch]$ReportOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Shared assets sit one level up in the repo layout and beside the script in the flat container mounts.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsScripts.Shared.psm1') -Force
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsHostMaintenance.Common.psm1')

# Test-Elevated, not Assert-Elevated: -ReportOnly runs without admin.
$isAdmin = Test-Elevated
if (-not $isAdmin -and -not $ReportOnly) {
    throw 'Run from an elevated (admin) shell: service config, Defender exclusions, scoop installs and file installs need it.'
}

$scriptRoot = $PSScriptRoot

function Get-LanIpv4Address {
    # The address containers reach the host on: an up adapter with a real gateway, never HNS or link-local.
    $cfg = Get-NetIPConfiguration -ErrorAction SilentlyContinue |
        Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' -and
            $_.NetAdapter.InterfaceAlias -notmatch '^vEthernet|Loopback|Bluetooth|WLAN' }
    $addr = ($cfg | Select-Object -First 1).IPv4Address.IPAddress
    if (-not $addr) {
        $addr = (Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and
                $_.InterfaceAlias -notmatch '^vEthernet|Loopback' } |
            Select-Object -ExpandProperty IPAddress -First 1)
    }
    if (-not $addr) { throw 'Could not determine a LAN IPv4 address for the sccache endpoint (ipconfig?)' }
    return $addr
}

function Get-NatAdapterCidr {
    # Derived live (dockerd moves the nat subnet); a byte-wise mask avoids .NET's sign traps on 172.x/192.x.
    $n = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.InterfaceAlias -eq 'vEthernet (nat)' } | Select-Object -First 1
    if (-not $n) { throw "No 'vEthernet (nat)' adapter found - is Windows Containers enabled (Stevedore + reboot)?" }
    $bytes = [System.Net.IPAddress]::Parse($n.IPAddress).GetAddressBytes()
    $prefix = [int]$n.PrefixLength
    $netBytes = [byte[]]::new(4)
    for ($i = 0; $i -lt 4; $i++) {
        $bits = [Math]::Max(0, [Math]::Min(8, $prefix - (8 * $i)))
        if ($bits -eq 8)                { $netBytes[$i] = $bytes[$i] }
        elseif ($bits -eq 0)            { $netBytes[$i] = [byte]0 }
        else {
            $shift = 8 - $bits
            $netBytes[$i] = ([byte]($bytes[$i] -shr $shift)) -shl $shift
        }
    }
    $netStr = '{0}.{1}.{2}.{3}' -f $netBytes[0], $netBytes[1], $netBytes[2], $netBytes[3]
    return ('{0}/{1}' -f $netStr, $prefix), $n.IPAddress
}

# ── Step 1: CNI conflist (authored) + apply-containerd-config (derives .conf) ─
function Invoke-StepCni {
    if ($SkipCni) { Write-HostMaintenanceMessage 'cni        : skipped (-SkipCni)'; return }

    $cniDir = 'C:\Program Files\containerd\cni\conf'
    $conflistPath = Join-Path $cniDir '0-containerd-nat.conflist'
    $natCidr, $natGw = Get-NatAdapterCidr
    $desired = @{
        cniVersion = '0.3.0'
        name       = 'nat'
        plugins    = @(@{
            type         = 'nat'
            master       = 'Ethernet'
            ipam         = @{
                subnet = $natCidr
                routes = @(@{ GW = $natGw })
            }
            capabilities = @{ portMappings = $true; dns = $true }
        })
    } | ConvertTo-Json -Depth 8

    $changeNeed = if (Test-Path $conflistPath) {
        ((Get-Content -Raw $conflistPath).Trim() -ne $desired.Trim())
    } else {
        $true
    }

    $verb = if ($ReportOnly) { 'would write' } else { 'writing' }
    if ($changeNeed) {
        Write-HostMaintenanceMessage ("cni        : {0} the .conflist (subnet {1} from the live nat adapter)" -f $verb, $natCidr) 'Yellow'
        if (-not $ReportOnly) {
            New-Item -ItemType Directory -Force -Path $cniDir | Out-Null
            Set-Content -Path $conflistPath -Value ($desired + "`n") -Encoding utf8
            Write-HostMaintenanceMessage "cni        : wrote $conflistPath" 'Green'
        }
    } else {
        Write-HostMaintenanceMessage "cni        : .conflist already at the live subnet ($natCidr) - no change"
    }

    # Hashtable splat: an array binds by position and would pass '-ReportOnly' as $ServiceName.
    $acArgs = @{ ReportOnly = $ReportOnly }
    Write-HostMaintenanceMessage 'containerd : applying Set-ContainerdConfig.ps1 (debug flags, Defender, .conf derive)'
    & (Join-Path $scriptRoot 'Set-ContainerdConfig.ps1') @acArgs
}

# ── Step 2: GC policy + step-log env + buildkitd restart ───────────────────────
function Invoke-StepGcPolicy {
    if ($SkipGcPolicy) { Write-HostMaintenanceMessage 'buildkitd  : skipped (-SkipGcPolicy)'; return }

    $svcKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\buildkitd'
    $desiredEnv = @('BUILDKIT_STEP_LOG_MAX_SIZE=-1', 'BUILDKIT_STEP_LOG_MAX_SPEED=-1')

    $props = Get-ItemProperty $svcKey -ErrorAction SilentlyContinue
    $have = if ($props -and $props.PSObject.Properties.Name -contains 'Environment') { @($props.Environment) } else { @() }
    $missing = @($desiredEnv | Where-Object { $have -notcontains $_ })

    if ($missing.Count -eq 0) {
        Write-HostMaintenanceMessage 'buildkitd  : step-log env present'
    } elseif ($ReportOnly) {
        Write-HostMaintenanceMessage "buildkitd  : step-log env MISSING ($($missing -join ', ')) - would set on the real run" 'Yellow'
    } elseif (-not $Force) {
        $null = Get-HostMaintenanceProcess -Name buildctl -FailureTemplate (
            '{0} live buildctl process(es) - this step restarts buildkitd and kills them. Wait, or pass -Force if they are stale.')
    }

    if (-not $ReportOnly -and $missing.Count -gt 0) {
        $merged = @($have | Where-Object { $_ -notmatch '^BUILDKIT_STEP_LOG_' }) + $desiredEnv
        Set-ItemProperty -Path $svcKey -Name Environment -Value ([string[]]$merged) -Type MultiString
        Write-HostMaintenanceMessage "buildkitd  : Environment set to $($merged -join '; ')" 'Green'
    }

    if ($ReportOnly) {
        # Set-BuildkitdGcpolicy.ps1 has NO dry-run mode - report, never invoke it.
        Write-HostMaintenanceMessage 'buildkitd  : would apply Set-BuildkitdGcpolicy.ps1 (GC policy + history cap + --config + restart)'
        return
    }

    # Hashtable splat (NOT an array) so -Force binds as the switch, not as $ConfigDest.
    $gcArgs = @{ Force = $Force }
    Write-HostMaintenanceMessage 'buildkitd  : applying Set-BuildkitdGcpolicy.ps1 (GC policy + --config + restart)'
    & (Join-Path $scriptRoot 'Set-BuildkitdGcpolicy.ps1') @gcArgs
}

# ── Step 3: dufs sccache L2 server + logon task + machine endpoint env ─────────
function Resolve-DufsExecutable {
    $dufsCmd = Get-Command dufs -ErrorAction SilentlyContinue
    if (-not $dufsCmd) {
        Write-HostMaintenanceMessage 'dufs       : not installed - installing via scoop'
        if (-not $ReportOnly) {
            $scoop = Join-Path $env:USERPROFILE 'scoop\shims\scoop.cmd'
            if (-not (Test-Path $scoop)) { throw "scoop not found ($scoop) - install dufs by hand (docs C5)" }
            & $scoop install dufs
            if ($LASTEXITCODE -ne 0) { throw 'scoop install dufs failed' }
        }
    } else {
        Write-HostMaintenanceMessage ('dufs       : present at {0}' -f $dufsCmd.Source)
    }

    $dufsExe = $null
    if (Test-Path "$env:USERPROFILE\scoop\shims\dufs.exe") {
        $dufsExe = "$env:USERPROFILE\scoop\shims\dufs.exe"
    } elseif ($dufsCmd) { $dufsExe = $dufsCmd.Source }
    return $dufsExe
}

function Start-DufsEndpoint {
    param([string]$Executable)
    if (-not $ReportOnly) {
        New-Item -ItemType Directory -Force -Path $SccacheCacheDir | Out-Null
    }
    $open = Test-NetConnection -ComputerName '127.0.0.1' -Port ([int]$SccachePort) -WarningAction SilentlyContinue
    if ($open.TcpTestSucceeded) {
        Write-HostMaintenanceMessage "dufs       : already serving on :$SccachePort (adopting)"
    } else {
        Write-HostMaintenanceMessage "dufs       : nothing on :$SccachePort - would start '$Executable' serving '$SccacheCacheDir'"
        if (-not $ReportOnly -and $Executable) {
            Start-Process -FilePath $Executable -ArgumentList @($SccacheCacheDir, $DufsExtraArgs, '-p', $SccachePort) -WindowStyle Hidden
            Start-Sleep -Seconds 3
        }
    }
}

function Invoke-DufsChange {
    param([bool]$Needed, [string]$Would, [string]$Doing, [string]$Target, [string]$Already, [scriptblock]$Apply)
    if ($Needed) {
        $verb = if ($ReportOnly) { $Would } else { $Doing }
        Write-HostMaintenanceMessage ("dufs       : {0} {1}" -f $verb, $Target) 'Yellow'
        if (-not $ReportOnly) { & $Apply }
    } else {
        Write-HostMaintenanceMessage "dufs       : $Already"
    }
}

function Register-DufsLogonTask {
    param([string]$Executable)
    # Logon persistence so a reboot does not kill the endpoint mid-session.
    $taskName = 'dufs-sccache'
    & schtasks.exe /Query /TN $taskName *> $null
    $taskExists = ($LASTEXITCODE -eq 0)
    Invoke-DufsChange -Needed (-not $taskExists) -Would 'would register' -Doing 'registering' `
        -Target "the '$taskName' ONLOGON scheduled task" -Already "task '$taskName' already registered" -Apply {
        if ($Executable) {
            $cmd = '"{0}" "{1}" {2} -p {3}' -f $Executable, $SccacheCacheDir, $DufsExtraArgs, $SccachePort
            & schtasks.exe /Create /F /TN $taskName /TR $cmd /SC ONLOGON /RL LIMITED *> $null
            if ($LASTEXITCODE -ne 0) { throw "schtasks /Create $taskName failed (exit $LASTEXITCODE)" }
        }
    }
}

function Set-DufsMachineEndpoint {
    param([string]$Endpoint)
    # Machine-level endpoint (new shells + the build inherit it). NEVER localhost.
    $machineEp = [Environment]::GetEnvironmentVariable('SCCACHE_WEBDAV_ENDPOINT', 'Machine')
    Invoke-DufsChange -Needed ($machineEp -ne $endpoint) -Would 'would set' -Doing 'setting' `
        -Target "SCCACHE_WEBDAV_ENDPOINT=$endpoint (Machine)" -Already "SCCACHE_WEBDAV_ENDPOINT already $endpoint" -Apply {
        [Environment]::SetEnvironmentVariable('SCCACHE_WEBDAV_ENDPOINT', $endpoint, 'Machine')
    }
}

function Test-DufsEndpoint {
    param([string]$Endpoint)
    if (-not $ReportOnly) {
        try {
            $code = (Invoke-WebRequest -Uri $endpoint -Method Head -TimeoutSec 5 -UseBasicParsing).StatusCode
            Write-HostMaintenanceMessage "dufs       : endpoint $endpoint -> HTTP $code" 'Green'
        } catch { throw "sccache endpoint $endpoint is not reachable: $($_.Exception.Message)" }
    }
}

function Invoke-StepDufs {
    if ($SkipDufs) { Write-HostMaintenanceMessage 'dufs       : skipped (-SkipDufs)'; return }
    $endpoint = 'http://{0}:{1}' -f (Get-LanIpv4Address), $SccachePort
    $dufsExe = Resolve-DufsExecutable
    Start-DufsEndpoint -Executable $dufsExe
    Register-DufsLogonTask -Executable $dufsExe
    Set-DufsMachineEndpoint -Endpoint $endpoint
    Test-DufsEndpoint -Endpoint $endpoint
}

# ── Step 4: TcpTimedWaitDelay (#179) ───────────────────────────────────────────

# $null when nothing changes, else the change as text; a pure function so the decision is testable without the registry.
function Get-TcpTimeWaitChange {
    param([AllowNull()][object]$Current, [Parameter(Mandatory)][int]$Desired)
    if ($null -ne $Current -and [int]$Current -eq $Desired) { return $null }
    $was = if ($null -eq $Current) { 'unset (the 120 s default)' } else { "$Current s" }
    return "$was -> $Desired s"
}

function Invoke-StepTcpTimeWait {
    # The stack is the host's, so a container's own registry cannot shorten its TIME_WAIT.
    $key = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'
    $props = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    $value = if ($props) { $props.PSObject.Properties['TcpTimedWaitDelay'] } else { $null }
    $change = Get-TcpTimeWaitChange -Current $(if ($value) { $value.Value }) -Desired $TcpTimedWaitDelay
    if (-not $change) {
        Write-HostMaintenanceMessage "tcp        : TcpTimedWaitDelay already $TcpTimedWaitDelay s"
    } elseif ($ReportOnly) {
        Write-HostMaintenanceMessage "tcp        : would set TcpTimedWaitDelay $change (live from the next boot)" 'Yellow'
    } else {
        Set-ItemProperty -Path $key -Name 'TcpTimedWaitDelay' -Type DWord -Value $TcpTimedWaitDelay
        $script:RebootNeeded = $true
        Write-HostMaintenanceMessage "tcp        : TcpTimedWaitDelay $change; the stack reads it at boot, so REBOOT before the next chain" 'Yellow'
    }
}

# ── Step 5: delegated build-storage maintenance ───────────────────────────────

function Invoke-MaintenanceInstaller {
    # A child pwsh keeps the installer's exit and strict mode out of this run.
    param([string[]]$Arguments)
    & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -File (Join-Path $scriptRoot 'Install-StevedoreMaintenance.ps1') @Arguments 2>&1 |
        ForEach-Object { Write-HostMaintenanceMessage "maintenance: $_" }
    return $LASTEXITCODE
}

function Invoke-StepMaintenance {
    param([bool]$Preview, [bool]$Skip)
    if ($Skip) { Write-HostMaintenanceMessage 'maintenance: skipped (-SkipMaintenance)'; return }
    $arguments = @('-Replace') + @(if (-not $Preview) { '-Apply' })
    Write-HostMaintenanceMessage ('maintenance: {0} the delegated build-storage tasks' -f $(if ($Preview) { 'previewing' } else { 'installing or upgrading' }))
    $code = Invoke-MaintenanceInstaller -Arguments $arguments
    if ($code -ne 0) { throw "maintenance: setup failed ($code); the installer output is above." }
}

# ── run ─────────────────────────────────────────────────────────────────────────
Write-HostMaintenanceMessage ('setup-new-host {0}' -f $(if ($ReportOnly) { 'REPORT ONLY' } else { 'APPLY' }))
$script:RebootNeeded = $false

if (-not $SkipCni)         { Invoke-StepCni }
if (-not $SkipGcPolicy)    { Invoke-StepGcPolicy }
if (-not $SkipDufs)        { Invoke-StepDufs }
if (-not $SkipTcpTimeWait) { Invoke-StepTcpTimeWait }

# One restart makes the new CNI .conf and step-log env live; guarded, since it kills in-flight solves.
if (-not $ReportOnly) {
    if (-not $Force) {
        $null = Get-HostMaintenanceProcess -Name buildctl -FailureTemplate (
            '{0} live buildctl process(es) - restarting buildkitd kills their solves. Wait, or pass -Force if they are stale.')
    }
    Write-HostMaintenanceMessage 'buildkitd  : restarting to ensure the CNI .conf and step-log env are live'
    try {
        Restart-Service buildkitd -Force -ErrorAction Stop
        Write-HostMaintenanceMessage ('buildkitd  : {0}' -f (Get-Service buildkitd).Status)
    } catch {
        Write-HostMaintenanceMessage ('buildkitd  : RESTART ERROR: {0}' -f $_.Exception.Message) 'Red'
        throw
    }
}

Invoke-StepMaintenance -Preview $ReportOnly.IsPresent -Skip $SkipMaintenance.IsPresent

if ($script:RebootNeeded) { Write-HostMaintenanceMessage 'reboot     : needed for TcpTimedWaitDelay; Test-HostSetup.ps1 reads only the registry' 'Yellow' }
$lan = Get-LanIpv4Address
Write-HostMaintenanceMessage ('DONE ({0}). Verify with:  pwsh -File windows\scripts\host\Test-HostSetup.ps1 -SccacheEndpoint http://{1}:{2}' -f
    $(if ($ReportOnly) { 'nothing changed' } else { 'applied' }), $lan, $SccachePort) 'Cyan'
# wslc and the disk-space task are per user, so this elevated run cannot set them up for the build user.
Write-HostMaintenanceMessage 'Linux containers and the daily disk reclaim: from a NON-admin shell run  pwsh -File windows\scripts\host\Install-Wslc.ps1' 'Cyan'
Write-HostMaintenanceMessage 'Permission for agents to free disk space: the owner then runs, there too,  pwsh -File windows\scripts\host\Grant-ReclaimPermission.ps1' 'Cyan'
