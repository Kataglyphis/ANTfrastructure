#requires -Version 7.0
<#
.SYNOPSIS
Registers a per-user logon task that starts a WSL distro, so its enabled user units run after a reboot.
.PARAMETER ReportOnly
Prints the task it would register and what blocks it; changes nothing.
#>
param(
    [Parameter(Mandatory)][ValidatePattern('^[\w.-]+$')][string]$Distro,
    [ValidatePattern('^[\w .-]+$')][string]$TaskName = 'ANTfrastructure WSL autostart',
    [switch]$Uninstall,
    [switch]$ReportOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-WslAutostartArgument {
    param([Parameter(Mandatory)][string]$Distro)
    # /bin/true returns at once; the distro stays up only because instanceIdleTimeout=-1 keeps it.
    return "-d $Distro --exec /bin/true"
}

function Test-WslIdleTimeoutDisabled {
    param([AllowEmptyString()][string]$ConfigText)
    $section = ''
    foreach ($line in ($ConfigText -split "`r?`n")) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^\[(.+)\]$') { $section = $Matches[1].Trim().ToLowerInvariant(); continue }
        if ($section -eq 'general' -and $trimmed -match '^instanceIdleTimeout\s*=\s*(-?\d+)\s*(#.*)?$') {
            return [int]$Matches[1] -lt 0
        }
    }
    return $false
}

function Get-WslRegisteredDistro {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
    if (-not (Test-Path -LiteralPath $key)) { return @() }
    return @(Get-ChildItem -LiteralPath $key | ForEach-Object { $_.GetValue('DistributionName') } | Where-Object { $_ })
}

function Get-WslAutostartBlocker {
    param([Parameter(Mandatory)][string]$Distro, [string[]]$Registered = @(), [AllowEmptyString()][string]$ConfigText = '')
    $blockers = [System.Collections.Generic.List[string]]::new()
    if ($Registered -notcontains $Distro) {
        $blockers.Add("WSL distro '$Distro' is not registered for this user; see wsl.exe -l -v")
    }
    if (-not (Test-WslIdleTimeoutDisabled -ConfigText $ConfigText)) {
        $blockers.Add("WSL would stop '$Distro' when idle; add instanceIdleTimeout=-1 under [general] in $HOME\.wslconfig, then wsl.exe --shutdown")
    }
    return ,$blockers
}

function New-WslAutostartTaskSpec {
    param([Parameter(Mandatory)][string]$Distro, [Parameter(Mandatory)][string]$UserId)
    $action = New-ScheduledTaskAction -Execute 'wsl.exe' -Argument (Get-WslAutostartArgument -Distro $Distro)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $UserId
    $settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5) `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $principal = New-ScheduledTaskPrincipal -UserId $UserId -LogonType Interactive -RunLevel Limited
    return @{ Action = $action; Trigger = $trigger; Settings = $settings; Principal = $principal }
}

function Invoke-WslAutostartTask {
    param(
        [Parameter(Mandatory)][string]$Distro, [Parameter(Mandatory)][string]$TaskName,
        [Parameter(Mandatory)][string]$UserId, [string[]]$Registered = @(),
        [AllowEmptyString()][string]$ConfigText = '', [switch]$Uninstall, [switch]$ReportOnly
    )
    $existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($Uninstall) {
        if ($ReportOnly) { Write-Host "== would remove $TaskName (present: $([bool]$existing))"; return }
        if ($existing) { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false }
        Write-Host "== removed $TaskName; the running distro keeps running" -ForegroundColor Green
        return
    }
    $blockers = Get-WslAutostartBlocker -Distro $Distro -Registered $Registered -ConfigText $ConfigText
    Write-Host "== $TaskName at logon of ${UserId}: wsl.exe $(Get-WslAutostartArgument -Distro $Distro) (present: $([bool]$existing))"
    foreach ($blocker in $blockers) { Write-Warning $blocker }
    if ($ReportOnly) { return }
    if ($blockers.Count -gt 0) { throw "Refusing to register ${TaskName}: $($blockers -join '; ')" }
    $spec = New-WslAutostartTaskSpec -Distro $Distro -UserId $UserId
    Register-ScheduledTask -TaskName $TaskName -Action $spec.Action -Trigger $spec.Trigger -Settings $spec.Settings `
        -Principal $spec.Principal -Force | Out-Null
    Write-Host "== registered $TaskName" -ForegroundColor Green
}

$configPath = Join-Path $HOME '.wslconfig'
$configText = if (Test-Path -LiteralPath $configPath) { Get-Content -LiteralPath $configPath -Raw } else { '' }
Invoke-WslAutostartTask -Distro $Distro -TaskName $TaskName -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) `
    -Registered (Get-WslRegisteredDistro) -ConfigText "$configText" -Uninstall:$Uninstall -ReportOnly:$ReportOnly
