# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

# Sync validation turns on only through a vk_layer_settings.txt beside the executable, hence the staging.

Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') -ErrorAction Stop

# Staged without -SettingsPath, so a project with no settings file still gets a sync-validation run.
function Get-VulkanLayerSettingsDefaultPath {
    return (Join-Path $PSScriptRoot 'vk_layer_settings.default.txt')
}

# A pinned SDK version breaks on the next install, so the newest SDK holding the layer wins unless the caller names one.
function Resolve-VulkanSdkBin {
    [CmdletBinding()]
    param(
        # Taken as given, layer or not: the caller may stage the layer elsewhere.
        [string]$VulkanSdkBin,
        # Injectable so tests can fake an install tree.
        [string]$SdkRoot = 'C:\VulkanSDK'
    )

    $layerFile = 'VkLayer_khronos_validation.json'
    if ($VulkanSdkBin) {
        if (-not (Test-Path -LiteralPath $VulkanSdkBin -PathType Container)) {
            throw "Vulkan SDK Bin directory not found at '$VulkanSdkBin'. Pass -VulkanSdkBin pointing at an installed SDK."
        }
        $bin = (Resolve-Path -LiteralPath $VulkanSdkBin).Path
        Write-Host "Vulkan SDK: $bin (from -VulkanSdkBin)"
        return $bin
    }

    if ($env:VULKAN_SDK) {
        $envBin = Join-Path $env:VULKAN_SDK 'Bin'
        if (Test-Path -LiteralPath (Join-Path $envBin $layerFile)) {
            $bin = (Resolve-Path -LiteralPath $envBin).Path
            Write-Host "Vulkan SDK: $bin (from `$env:VULKAN_SDK)"
            return $bin
        }
    }

    if (Test-Path -LiteralPath $SdkRoot -PathType Container) {
        # [version], not a string sort: 1.4.99.0 must lose to 1.4.100.0.
        $versioned = foreach ($dir in Get-ChildItem -LiteralPath $SdkRoot -Directory) {
            $version = $null
            if ([version]::TryParse($dir.Name, [ref]$version)) { [pscustomobject]@{ Version = $version; Bin = (Join-Path $dir.FullName 'Bin') } }
        }
        $newest = @($versioned | Sort-Object Version -Descending |
                Where-Object { Test-Path -LiteralPath (Join-Path $_.Bin $layerFile) }) | Select-Object -First 1
        if ($newest) {
            Write-Host "Vulkan SDK: $($newest.Bin) (newest under '$SdkRoot')"
            return $newest.Bin
        }
    }

    $envText = if ($env:VULKAN_SDK) { "'$(Join-Path $env:VULKAN_SDK 'Bin')'" } else { 'unset' }
    throw ("No Vulkan SDK with $layerFile found: looked in `$env:VULKAN_SDK\Bin ($envText) and " +
        "'$SdkRoot\<version>\Bin'. Install the SDK (winget install KhronosGroup.VulkanSDK) or pass -VulkanSdkBin.")
}

# Opt-in: instrumenting every pipeline roughly doubles a run.
function Get-VulkanGpuAvLayerSetting {
    return @(
        'khronos_validation.gpuav_enable = true'
        # The layer then tries to prevent a crash from an invalid access, at the cost of a slower run.
        'khronos_validation.gpuav_safe_mode = true'
    )
}

# An existing vk_layer_settings.txt is moved aside, never destroyed; the handle goes to Restore-VulkanLayerSettings.
function Copy-VulkanLayerSettings {
    param(
        [Parameter(Mandatory)]
        [string]$SettingsPath,
        [Parameter(Mandatory)]
        [string]$TargetDirectory,
        # Lines added to the staged copy only, never to the source file.
        [string[]]$AppendSetting = @()
    )

    if (-not (Test-Path $SettingsPath)) {
        throw "Vulkan layer settings file not found at '$SettingsPath'."
    }
    if (-not (Test-Path $TargetDirectory)) {
        throw "Target directory for vk_layer_settings.txt not found at '$TargetDirectory'."
    }

    $stagedPath = Join-Path $TargetDirectory 'vk_layer_settings.txt'
    $backupPath = $null
    if (Test-Path $stagedPath) {
        $backupPath = "$stagedPath.pre-sync-validation.bak"
        Move-Item -LiteralPath $stagedPath -Destination $backupPath -Force
    }

    Copy-Item -LiteralPath (Resolve-Path $SettingsPath).Path -Destination $stagedPath -Force
    if ($AppendSetting) {
        $lines = $AppendSetting
        $staged = [System.IO.File]::ReadAllText($stagedPath)
        # Add-Content starts where the file ends: without a newline there, the first line would join the source's last.
        if ($staged.Length -gt 0 -and -not $staged.EndsWith("`n")) { $lines = @('') + $AppendSetting }
        Add-Content -LiteralPath $stagedPath -Value $lines
    }

    return [pscustomobject]@{
        StagedPath = $stagedPath
        BackupPath = $backupPath
        SourcePath = (Resolve-Path $SettingsPath).Path
    }
}

# Safe in a finally block: a $null handle and missing files are ignored.
function Restore-VulkanLayerSettings {
    param(
        [Parameter(ValueFromPipeline)]
        [psobject]$Staging
    )

    process {
        if ($null -eq $Staging) { return }

        # A leftover copy would silently enable expensive sync validation on every later run.
        Remove-Item -LiteralPath $Staging.StagedPath -Force -ErrorAction SilentlyContinue

        if ($Staging.BackupPath -and (Test-Path $Staging.BackupPath)) {
            Move-Item -LiteralPath $Staging.BackupPath -Destination $Staging.StagedPath -Force
        }
    }
}

# -Pattern entries are literal substrings (-SimpleMatch), not regexes.
function Get-VulkanValidationHazard {
    param(
        [Parameter(Mandatory)]
        [string]$LogPath,
        [string[]]$Pattern = @('SYNC-HAZARD')
    )

    if (-not (Test-Path $LogPath)) {
        throw "Log file not found at '$LogPath'."
    }

    return @(Select-String -Path $LogPath -Pattern $Pattern -SimpleMatch -ErrorAction SilentlyContinue)
}

function Write-VulkanValidationReport {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [array]$Hazard,
        [Parameter(Mandatory)]
        [string]$LogPath,
        [string]$Label = 'SYNCHRONIZATION HAZARDS'
    )

    Write-Host ''
    Write-RedFindingList -Header "=== $Label DETECTED ($($Hazard.Count)) ===" -Item @($Hazard | ForEach-Object { $_.Line.Trim() })
    Write-Host "Full log: $LogPath" -ForegroundColor Red
}

# $true when the log is clean, $false after printing the hazard report.
function Test-VulkanValidationLog {
    param(
        [Parameter(Mandatory)]
        [string]$LogPath,
        [string[]]$Pattern = @('SYNC-HAZARD'),
        [string]$Label = 'SYNCHRONIZATION HAZARDS',
        # Suppresses the success line for callers that print their own.
        [switch]$Quiet
    )

    $hazards = @(Get-VulkanValidationHazard -LogPath $LogPath -Pattern $Pattern)
    if ($hazards.Count -gt 0) {
        Write-VulkanValidationReport -Hazard $hazards -LogPath $LogPath -Label $Label
        return $false
    }

    if (-not $Quiet) {
        Write-Host "=== NO $Label DETECTED ===" -ForegroundColor Green
    }
    return $true
}

function Initialize-VulkanValidationRun {
    param([string]$ExecutablePath, [string]$WorkingDirectory, [string]$LogPath,
        [string]$LayerPath, [string]$SettingsPath, [switch]$GpuAssisted)
    if (-not (Test-Path $ExecutablePath)) {
        throw "Executable not found at '$ExecutablePath'."
    }
    $ExecutablePath = (Resolve-Path $ExecutablePath).Path

    if ($LayerPath -and -not (Test-Path $LayerPath)) {
        throw "Vulkan layer directory not found at '$LayerPath'."
    }
    if (-not (Test-Path $WorkingDirectory)) {
        throw "Working directory not found at '$WorkingDirectory'."
    }

    if ([string]::IsNullOrWhiteSpace($SettingsPath)) {
        $SettingsPath = Get-VulkanLayerSettingsDefaultPath
    }

    $logDirectory = Split-Path $LogPath -Parent
    if ($logDirectory -and -not (Test-Path $logDirectory)) {
        New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    }

    # Next to the executable, not the CWD: the caller may run it from anywhere.
    $appendSetting = @()
    if ($GpuAssisted) { $appendSetting = @(Get-VulkanGpuAvLayerSetting) }
    $staging = Copy-VulkanLayerSettings -SettingsPath $SettingsPath -TargetDirectory (Split-Path $ExecutablePath -Parent) `
        -AppendSetting $appendSetting
    return [pscustomobject]@{ ExecutablePath = $ExecutablePath; Staging = $staging }
}

# Sets $LASTEXITCODE instead of returning it, since a return would collect the executable's stdout.
function Invoke-VulkanValidationRun {
    param(
        [Parameter(Mandatory)]
        [string]$ExecutablePath,
        [string[]]$Arguments = @(),
        # Apps resolve shaders and models relative to the CWD, rarely the binary's directory.
        [string]$WorkingDirectory = (Get-Location).Path,
        [Parameter(Mandatory)]
        [string]$LogPath,
        # The Vulkan SDK's Bin; empty leaves VK_LAYER_PATH alone, so a system layer is used.
        [string]$LayerPath,
        # Defaults to the module's packaged minimal settings file.
        [string]$SettingsPath,
        # 0 streams live and waits forever; a positive value redirects to files and kills on overrun.
        [int]$TimeoutSeconds = 0,
        # Adds Get-VulkanGpuAvLayerSetting to the staged settings.
        [switch]$GpuAssisted
    )

    $prepared = Initialize-VulkanValidationRun -ExecutablePath $ExecutablePath -WorkingDirectory $WorkingDirectory `
        -LogPath $LogPath -LayerPath $LayerPath -SettingsPath $SettingsPath -GpuAssisted:$GpuAssisted
    $ExecutablePath = $prepared.ExecutablePath
    $staging = $prepared.Staging

    $layerPathWasSet = Test-Path Env:\VK_LAYER_PATH
    $originalLayerPath = if ($layerPathWasSet) { $env:VK_LAYER_PATH } else { $null }
    $exitCode = 0
    try {
        if ($LayerPath) {
            $env:VK_LAYER_PATH = (Resolve-Path $LayerPath).Path
        }

        Push-Location $WorkingDirectory
        try {
            $argumentText = if ($Arguments.Count -gt 0) { ' ' + ($Arguments -join ' ') } else { '' }
            $settingText = if ($GpuAssisted) { 'validate_sync=true and gpuav_enable=true' } else { 'validate_sync=true' }
            Write-Host "Running $ExecutablePath$argumentText with khronos_validation.$settingText" -ForegroundColor Cyan

            if ($TimeoutSeconds -gt 0) {
                $exitCode = Invoke-VulkanValidationTimedProcess -ExecutablePath $ExecutablePath -Arguments $Arguments `
                    -WorkingDirectory (Get-Location).Path -LogPath $LogPath -TimeoutSeconds $TimeoutSeconds
            } else {
                & $ExecutablePath @Arguments 2>&1 | Tee-Object -FilePath $LogPath
                # $LASTEXITCODE is undefined until the session's first native command (StrictMode).
                $exitCode = if (Test-Path Variable:\LASTEXITCODE) { $LASTEXITCODE } else { 0 }
                if ($null -eq $exitCode) { $exitCode = 0 }
            }
        } finally {
            Pop-Location
        }
    } catch {
        Write-Warning "Failed to run $ExecutablePath : $_"
        $exitCode = 1
        if (-not (Test-Path $LogPath)) { New-Item -ItemType File -Path $LogPath -Force | Out-Null }
    } finally {
        if ($layerPathWasSet) {
            $env:VK_LAYER_PATH = $originalLayerPath
        } else {
            Remove-Item Env:\VK_LAYER_PATH -ErrorAction SilentlyContinue
        }
        Restore-VulkanLayerSettings -Staging $staging
    }

    $global:LASTEXITCODE = $exitCode
}

# Start-Process is killable but cannot stream through Tee-Object, hence temp files; 124 on timeout, like timeout(1).
function Invoke-VulkanValidationTimedProcess {
    param(
        [Parameter(Mandatory)]
        [string]$ExecutablePath,
        [string[]]$Arguments = @(),
        [Parameter(Mandatory)]
        [string]$WorkingDirectory,
        [Parameter(Mandatory)]
        [string]$LogPath,
        [Parameter(Mandatory)]
        [int]$TimeoutSeconds
    )

    $stdoutPath = "$LogPath.stdout.tmp"
    $stderrPath = "$LogPath.stderr.tmp"
    try {
        $startArgs = @{
            FilePath               = $ExecutablePath
            WorkingDirectory       = $WorkingDirectory
            RedirectStandardOutput = $stdoutPath
            RedirectStandardError  = $stderrPath
            NoNewWindow            = $true
            PassThru               = $true
        }
        # Start-Process rejects an empty -ArgumentList.
        if ($Arguments.Count -gt 0) { $startArgs['ArgumentList'] = $Arguments }

        $process = Start-Process @startArgs
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            Write-Warning "Timeout after $TimeoutSeconds s - killing $ExecutablePath."
            try { $process.Kill($true) } catch { Write-Verbose "process kill race (already exited): $($_.Exception.Message)" }
            $process.WaitForExit()
            $exitCode = 124
        } else {
            # WaitForExit(ms) can return before .ExitCode settles; the parameterless overload waits for it.
            $process.WaitForExit()
            $exitCode = $process.ExitCode
        }

        $output = @()
        foreach ($stream in @($stdoutPath, $stderrPath)) {
            if (Test-Path $stream) { $output += @(Get-Content -LiteralPath $stream) }
        }
        Set-Content -LiteralPath $LogPath -Value $output
        $output | ForEach-Object { Write-Host $_ }

        return $exitCode
    } finally {
        Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue
    }
}

Export-ModuleMember -Function Resolve-VulkanSdkBin, Get-VulkanLayerSettingsDefaultPath, Get-VulkanGpuAvLayerSetting, Copy-VulkanLayerSettings,
    Restore-VulkanLayerSettings, Get-VulkanValidationHazard, Write-VulkanValidationReport,
    Test-VulkanValidationLog, Invoke-VulkanValidationRun
