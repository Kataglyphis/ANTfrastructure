#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Admin, never while a build solves (it restarts containerd/buildkitd); see docs/windows-host-setup.md § A5. CNI nat conf.

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    # A prebuilt patched shim to deploy instead of building one.
    [string]$ShimPath = '',

    # Port the dufs sccache L2 server listens on (docs standard: 5000).
    [string]$SccachePort = '5000',

    # WebDAV store directory served by dufs. Default matches the guide (C5).
    [string]$SccacheCacheDir = 'C:\sccache-cache',

    # Extra dufs serve arguments: -A allows all read/write; restrictable per host.
    [string]$DufsExtraArgs = '-A',

    # Seconds a closed connection stays in TIME_WAIT, which every container teardown waits out (#179); 30 is the floor.
    [ValidateRange(30, 300)][int]$TcpTimedWaitDelay = 30,

    # Skip rebuilding/deploying the shim (you are SURE it is patched already).
    [switch]$SkipShim,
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
    Write-HostMaintenanceMessage 'containerd : applying Set-ContainerdConfig.ps1 (debug flags, teardown env, Defender, .conf derive)'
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

# ── Step 3: patched runhcs shim (build if needed, then deploy) ─────────────────

# A Stevedore/containerd update replaces the binary and leaves the record, so only a hash match proves the patch is live.
function Test-RecordedShimLive {
    param([Parameter(Mandatory)][string]$RecordPath, [Parameter(Mandatory)][string]$ShimExe)
    if (-not (Test-Path -LiteralPath $RecordPath) -or -not (Test-Path -LiteralPath $ShimExe)) { return $false }
    try { $record = Get-Content -Raw -LiteralPath $RecordPath | ConvertFrom-Json } catch { return $false }
    # Under Set-StrictMode a missing property throws, so the record is asked for its sha256 rather than read.
    $recorded = if ($null -ne $record) { $record.PSObject.Properties['sha256'] } else { $null }
    if ($null -eq $recorded -or -not $recorded.Value) { return $false }
    return (Test-FileSha256 -Path $ShimExe -Expected ([string]$recorded.Value))
}

function Invoke-StepShim {
    if ($SkipShim) { Write-HostMaintenanceMessage 'shim       : skipped (-SkipShim)'; return }
    Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsBuildDriver.Common.psm1') -Force
    $hostBuild = Get-HostWindowsBuild
    if (-not $ShimPath -and -not (Test-ShimPatchRequired -HostBuild $hostBuild)) {
        Write-HostMaintenanceMessage "shim       : not needed on build $hostBuild (the stock shim tears heavy layers down cleanly)"
        return
    }

    $shimExe = "$env:ProgramFiles\Stevedore\bin\containerd-shim-runhcs-v1.exe"
    $installedSize = if (Test-Path $shimExe) { (Get-Item $shimExe).Length } else { 0 }
    $json = 'C:\ProgramData\kataglyphis\shim-patch.json'
    $recorded = Test-Path $json
    if ($recorded) {
        try { $null = Get-Content -Raw $json | ConvertFrom-Json } catch { $recorded = $false }
    }

    if (Test-RecordedShimLive -RecordPath $json -ShimExe $shimExe) {
        Write-HostMaintenanceMessage 'shim       : the live shim is the recorded patched one (SHA256 match) - skipping'
        return
    }
    if ($installedSize -gt 0 -and $recorded) {
        Write-HostMaintenanceMessage 'shim       : the live shim is NOT the recorded one (a Stevedore/containerd update replaced it) - redeploying' 'Yellow'
    }
    if ($installedSize -gt 0 -and $installedSize -ne 23279616 -and -not $recorded) {
        Write-HostMaintenanceMessage ('shim       : installed binary ({0:N0} B) is NOT stock but no recorded hash - deploy once to record it' -f $installedSize) 'Yellow'
    }

    $build = $ShimPath
    if (-not $build) {
        $build = Invoke-BuildPatchedShim
    } elseif (-not (Test-Path $build)) {
        throw "-ShimPath not found: $build"
    }

    if ($ReportOnly) {
        Write-HostMaintenanceMessage "shim       : would deploy $build"
        return
    }
    # Hashtable splat; without the 5m knob the fork's shim keeps the stock 30 s (docs/windows-host-setup.md § R1).
    $dsp = @{
        ShimPath           = $build
        Force              = $Force
        ServiceEnvironment = @('CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT=5m')
    }
    Write-HostMaintenanceMessage 'shim       : deploying the patched runhcs shim (env-configurable, TEARDOWN_TIMEOUT=5m)'
    & (Join-Path $scriptRoot 'Publish-ShimPatch.ps1') @dsp
}

function Sync-ShimForkCheckout {
    # Fetch by SHA, re-pinning a reused work dir too, so an old tree is never rebuilt.
    param([Parameter(Mandatory)][string]$Git, [Parameter(Mandatory)][string]$Work, [Parameter(Mandatory)][string]$Pin)
    $head = & $Git -C $Work rev-parse HEAD 2>$null
    if ($LASTEXITCODE -eq 0 -and $head -eq $Pin) { return $false }
    & $Git -C $Work fetch --depth 1 origin $Pin | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "cannot fetch the pinned fork commit $Pin (branch moved?)" }
    & $Git -C $Work checkout --detach $Pin | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "cannot check out the pinned fork commit $Pin" }
    return $true
}

function Invoke-BuildPatchedShim {
    # The fork carries the env-var patch, so the build asserts it instead of applying one; see docs/windows-host-setup.md § R1.
    $forkUrl = 'https://github.com/Kataglyphis/hcsshim.git'
    $forkBranch = 'feature/configurable-teardown-timeout'
    $forkPin = '04a9bdaaffdcdb13148de4581fe93271a19eedf8'
    $work = Join-Path $env:TEMP 'kataglyphis-hcsshim-fork'
    $src = Join-Path $work 'cmd\containerd-shim-runhcs-v1\task_hcs.go'
    $exeOut = Join-Path $work 'containerd-shim-runhcs-v1.exe'

    if (-not (Get-Command go -ErrorAction SilentlyContinue)) {
        Write-HostMaintenanceMessage 'shim       : Go not found - installing via scoop'
        if ($ReportOnly) { return $exeOut }
        $scoop = Join-Path $env:USERPROFILE 'scoop\shims\scoop.cmd'
        if (-not (Test-Path $scoop)) { throw "scoop not found ($scoop) - install a patched shim via -ShimPath instead" }
        & $scoop install go
        if ($LASTEXITCODE -ne 0) { throw 'scoop install go failed' }
    }

    $git = (Get-Command git -ErrorAction SilentlyContinue).Source
    if (-not (Test-Path (Join-Path $work '.git'))) {
        if ($ReportOnly) {
            Write-HostMaintenanceMessage 'shim       : would clone the hcsshim fork and pin the env-configurable teardown commits'
            return $exeOut
        }
        Write-HostMaintenanceMessage 'shim       : cloning the hcsshim fork (shallow, branch pinned by commit)'
        if (-not $git) { throw 'git not found - install Git for Windows, or pass -ShimPath' }
        Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path $work) { throw "cannot clear the shim work dir: $work" }
        & $git clone --depth 1 --branch $forkBranch $forkUrl $work
        if ($LASTEXITCODE -ne 0) { throw "hcsshim fork clone failed ($forkBranch)" }
    }
    if (-not $git) { throw 'git not found - install Git for Windows, or pass -ShimPath' }
    if (Sync-ShimForkCheckout -Git $git -Work $work -Pin $forkPin) {
        Write-HostMaintenanceMessage "shim       : fork tree checked out at the pin $($forkPin.Substring(0, 12))"
    }
    if (-not (Test-Path $src)) { throw "task_hcs.go not found at $src - unexpected hcsshim layout?" }

    # A tree without the knob builds a green binary that silently keeps the defect.
    $raw = Get-Content -Raw $src
    if ($raw -notmatch 'CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT') {
        throw "the pinned fork tree lacks the CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT knob at $src - refusing to build a silently stock shim"
    }
    Write-HostMaintenanceMessage 'shim       : fork tree carries the env-configurable teardown knob (pin verified)' 'Green'

    Push-Location $work
    try {
        & go build .\cmd\containerd-shim-runhcs-v1
        if ($LASTEXITCODE -ne 0) { throw "go build failed (exit $LASTEXITCODE)" }
    } finally { Pop-Location }
    Write-HostMaintenanceMessage ("shim       : built $exeOut ({0:N0} B)" -f (Get-Item $exeOut).Length) 'Green'
    return $exeOut
}

# ── Step 4: dufs sccache L2 server + logon task + machine endpoint env ─────────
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

# ── Step 5: TcpTimedWaitDelay (#179) ───────────────────────────────────────────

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

# ── Step 6: delegated build-storage maintenance ───────────────────────────────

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
if (-not $SkipShim)        { Invoke-StepShim }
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
# wslc is per user, so this elevated run cannot set it up for the build user.
Write-HostMaintenanceMessage 'Linux containers: from a NON-admin shell run  pwsh -File windows\scripts\host\Install-Wslc.ps1' 'Cyan'
