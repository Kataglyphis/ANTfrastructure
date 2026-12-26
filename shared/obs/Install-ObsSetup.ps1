#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
    Installs the Kataglyphis OBS profile and scene collection for this machine's webcam and microphone.
#>
[CmdletBinding()]
param(
    # Part of the webcam's name; needed only when several are connected.
    [string] $Camera = '',

    # Part of the microphone's name; the Windows default device when empty.
    [string] $Microphone = '',

    # Name of the OBS profile and of the scene collection.
    [ValidatePattern('^[A-Za-z0-9_-]+$')]
    [string] $Name = 'Kataglyphis',

    # nvenc needs an NVIDIA card; x264 runs on the processor.
    [ValidateSet('nvenc', 'x264')]
    [string] $Encoder = 'nvenc',

    [string] $RecordingPath = [Environment]::GetFolderPath('MyVideos'),

    [string] $ConfigRoot = (Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'obs-studio'),

    # Replaces an installed copy and keeps the old one as a dated backup beside it.
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Select-ObsDevice {
    param([object[]] $Device, [string] $Filter, [string] $Kind)
    $found = @($Device | Where-Object { $_.FriendlyName -like "*$([WildcardPattern]::Escape($Filter))*" })
    if ($found.Count -eq 1) { return $found[0] }
    $names = @($Device | ForEach-Object { "'$($_.FriendlyName)'" }) -join ', '
    throw "Expected one $Kind matching '$Filter', found $($found.Count). Connected: $names. Pass -$Kind with part of a name."
}

function Get-ObsCameraId {
    param([string] $Filter)
    $usb = @(Get-PnpDevice -PresentOnly -Class Camera, Image -ErrorAction SilentlyContinue | Where-Object InstanceId -Like 'USB\*')
    $device = Select-ObsDevice -Device $usb -Filter $Filter -Kind 'Camera'
    $path = $device.InstanceId.ToLowerInvariant().Replace('\', '#')
    # OBS separates name and path with a colon, so it escapes '#' and ':' inside both.
    $escape = { param($text) $text.Replace('#', '#22').Replace(':', '#3A') }
    $videoCapture = '{65e8773d-8f56-11d0-a3b9-00a0c9223196}'
    return (& $escape $device.FriendlyName) + ':' + (& $escape "\\?\$path#$videoCapture\global")
}

function Get-ObsMicrophoneId {
    param([string] $Filter)
    if (-not $Filter) { return 'default' }
    $inputs = @(Get-PnpDevice -PresentOnly -Class AudioEndpoint -ErrorAction SilentlyContinue | Where-Object InstanceId -Like '*{0.0.1.*')
    return ((Select-ObsDevice -Device $inputs -Filter $Filter -Kind 'Microphone').InstanceId -split '\\')[-1].ToLowerInvariant()
}

function Expand-ObsTemplate {
    param([string] $File, [hashtable] $Value)
    $text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $File))
    foreach ($key in $Value.Keys) { $text = $text.Replace("@$key@", $Value[$key]) }
    if ($text -cmatch '@[A-Z]+@') { throw "$File still holds the placeholder $($Matches[0])." }
    return $text
}

if (Get-Process -Name obs64 -ErrorAction SilentlyContinue) { throw 'Close OBS first: it overwrites its settings when it exits.' }

$scenePath = Join-Path $ConfigRoot "basic/scenes/$Name.json"
$profilePath = Join-Path $ConfigRoot "basic/profiles/$Name"
$installed = @($scenePath, $profilePath | Where-Object { Test-Path -LiteralPath $_ })
if ($installed -and -not $Force) { throw "'$Name' is already installed. Pass -Force to replace it, or another -Name." }

$assets = Join-Path $ConfigRoot 'kataglyphis'
$script = Join-Path $assets 'silhouette.lua'
$toJson = { param($text) (ConvertTo-Json -InputObject $text).Trim('"') }
$scenes = Expand-ObsTemplate -File 'scenes.json' -Value @{
    NAME       = $Name
    CAMERA     = & $toJson (Get-ObsCameraId -Filter $Camera)
    MICROPHONE = & $toJson (Get-ObsMicrophoneId -Filter $Microphone)
    SCRIPT     = & $toJson $script.Replace('\', '/')
}
$null = $scenes | ConvertFrom-Json
$settings = Expand-ObsTemplate -File 'basic.ini' -Value @{ NAME = $Name; ENCODER = $Encoder; RECORDINGS = $RecordingPath.Replace('\', '\\') }

$backup = Join-Path $assets "backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
foreach ($old in $installed) {
    $null = New-Item -ItemType Directory -Path $backup -Force
    Move-Item -LiteralPath $old -Destination $backup
}
$null = New-Item -ItemType Directory -Path $assets, $profilePath, (Split-Path $scenePath) -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'silhouette.lua') -Destination $script -Force
[IO.File]::WriteAllText($scenePath, $scenes)
[IO.File]::WriteAllText((Join-Path $profilePath 'basic.ini'), $settings)

if ($installed) { Write-Output "Replaced; the old copy is in $backup" }
Write-Output "Installed. In OBS choose the profile and the scene collection '$Name'."
$plugin = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'obs-studio/plugins/obs-backgroundremoval'
if (-not (Test-Path -LiteralPath $plugin)) { Write-Warning 'The plugin obs-backgroundremoval is missing. Without it the webcam stays hidden: https://github.com/royshil/obs-backgroundremoval/releases' }
