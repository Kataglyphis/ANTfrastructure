# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

Set-StrictMode -Version Latest

# Guarded, no -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level
$sharedPath = Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1'
if (-not (Get-Module -Name 'WindowsScripts.Shared')) { Import-Module $sharedPath }

function New-StructuredLogContext {
    param(
        [Parameter(Mandatory)]
        [string]$LogDir,
        [string]$Prefix = 'installer'
    )

    $resolvedLogDir = Resolve-DirectoryPath -Path $LogDir
    $timestamp = New-Timestamp -Format 'yyyy-MM-dd_HH-mm-ss'

    [pscustomobject]@{
        LogDir = $resolvedLogDir
        Prefix = $Prefix
        TranscriptFile = Join-Path $resolvedLogDir "$Prefix-$timestamp.transcript.log"
        StructuredLogFile = Join-Path $resolvedLogDir "$Prefix-$timestamp.log"
        TranscriptStarted = $false
    }
}

function Start-StructuredLogging {
    param([Parameter(Mandatory)][pscustomobject]$Context)

    try {
        Start-Transcript -Path $Context.TranscriptFile -Force | Out-Null
        $Context.TranscriptStarted = $true
    } catch {
        Write-Warning "Start-Transcript failed: $($_.Exception.Message). Continuing without transcript."
    }
}

function Stop-StructuredLogging {
    param([Parameter(Mandatory)][pscustomobject]$Context)

    if ($Context.TranscriptStarted) {
        try {
            Stop-Transcript | Out-Null
        } catch {
            # Best-effort: transcript may already be closed by a nested stop.
            Write-Verbose "Stop-Transcript: $($_.Exception.Message)"
        }
    }
}

function Write-StructuredLogEntry {
    param(
        [Parameter(Mandatory)][pscustomobject]$Context,
        [Parameter(Mandatory)][string]$Text
    )

    # 'u' on Get-Date prints local time with a Z; sccache's lines are UTC, so the stamps must be too.
    $entry = "$([datetime]::UtcNow.ToString('u'))`t$Text"
    Write-Host $entry

    try {
        Add-Content -Path $Context.StructuredLogFile -Value $entry -ErrorAction Stop
    } catch {
        Write-Warning "Could not write to structured log ($($Context.StructuredLogFile)): $($_.Exception.Message)"
    }
}

function Enable-Tls12ForDownloads {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    } catch {
        # pwsh 7 defaults already include TLS 1.2+; failure here is cosmetic.
        Write-Verbose "TLS12 opt-in failed (already default on pwsh 7): $($_.Exception.Message)"
    }
}

$script:AssetMirrorDown = $false

function Get-AssetMirrorCurlConfig {
    # The key reaches curl on stdin, never argv, as in linux/scripts/01-core/downloads.sh.
    $key = [string]$env:KATAGLYPHIS_ASSET_MIRROR_KEY_ID
    $secret = [string]$env:KATAGLYPHIS_ASSET_MIRROR_SECRET
    if (-not $key -or -not $secret) { return @{ Sign = @(); Config = '' } }
    if ("$key$secret" -match '["\\\s]') { throw 'the asset mirror key holds a quote, backslash or space' }
    $region = if ($env:KATAGLYPHIS_ASSET_MIRROR_REGION) { $env:KATAGLYPHIS_ASSET_MIRROR_REGION } else { 'garage' }
    @{ Sign = @('--aws-sigv4', "aws:amz:${region}:s3"); Config = "user = `"${key}:${secret}`"" }
}

function Get-AssetMirrorFile {
    <#
    .SYNOPSIS
        $true when <KATAGLYPHIS_ASSET_MIRROR_URL>/<Sha256>/<name> landed in Destination with that SHA256. docs/windows-builds.md#the-asset-mirror-on-windows
    #>
    param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$Sha256, [Parameter(Mandatory)][string]$Destination)
    $base = [string]$env:KATAGLYPHIS_ASSET_MIRROR_URL
    if (-not $base -or $script:AssetMirrorDown) { return $false }
    $name = [IO.Path]::GetFileName(($Url -split '[?#]')[0])
    $curl = if ($IsWindows) { Join-Path $env:SystemRoot 'System32\curl.exe' } else { 'curl' }
    try { $auth = Get-AssetMirrorCurlConfig } catch { Write-Host "asset-mirror| $($_.Exception.Message) -- not used"; return $false }
    $out = @($auth.Config | & $curl --proto '=http,https,file' -fsS --connect-timeout 3 --speed-limit 1024 --speed-time 30 @($auth.Sign) -K - `
            -o $Destination "$($base.TrimEnd('/'))/$Sha256/$name" 2>&1)
    $rc = $LASTEXITCODE
    $global:LASTEXITCODE = 0
    if ($rc -eq 0) {
        if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ieq $Sha256) { Write-Host "asset-mirror| hit $name"; return $true }
        Write-Host "asset-mirror| the mirrored $name failed its checksum -- fetching upstream"
    } elseif ($rc -in 6, 7, 28) {
        # A dead mirror would otherwise cost every later download its connect timeout.
        $script:AssetMirrorDown = $true
        Write-Host "asset-mirror| $base unreachable (curl $rc) -- upstream for the rest of this run"
    } else {
        # The line fill-asset-mirror.sh reads; a 404 is the expected miss, any other failure keeps curl's reason.
        if (-not ($out -match 'error: 404')) { $out | ForEach-Object { Write-Host "  $_" } }
        Write-Host "asset-mirror| miss $($Sha256.ToLowerInvariant()) $Url file"
    }
    Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
    return $false
}

function Save-PinnedAsset {
    <#
    .SYNOPSIS
        Downloads Url into Destination from the asset mirror, then each Preseed URL, then Url itself; throws unless the bytes hash to Sha256.
    #>
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$Sha256,
        [Parameter(Mandatory)][string]$Destination,
        [string[]]$Preseed = @()
    )
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination)
    if (Get-AssetMirrorFile -Url $Url -Sha256 $Sha256 -Destination $Destination) { return }
    $curl = if ($IsWindows) { Join-Path $env:SystemRoot 'System32\curl.exe' } else { 'curl' }
    foreach ($source in @($Preseed | Where-Object { $_ })) {
        & $curl -sf --retry 3 --retry-delay 5 --retry-all-errors --remove-on-error -o $Destination $source
        $rc = $LASTEXITCODE
        $global:LASTEXITCODE = 0
        if ($rc -eq 0 -and (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ieq $Sha256) { Write-Host "  taken from the preseed $source"; return }
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
    }
    Invoke-DownloadWithRetry -Url $Url -DestinationPath $Destination
    Assert-FileSha256 -Path $Destination -Expected $Sha256 -Label ([IO.Path]::GetFileName($Destination))
}

Export-ModuleMember -Function @(
    'Get-AssetMirrorFile',
    'Save-PinnedAsset',
    'New-StructuredLogContext',
    'Start-StructuredLogging',
    'Stop-StructuredLogging',
    'Write-StructuredLogEntry',
    'Enable-Tls12ForDownloads',
    # Re-exported from WindowsScripts.Shared, so one Import-Module suffices.
    'Resolve-DirectoryPath',
    'New-Timestamp',
    'ConvertTo-ParameterList',
    'Invoke-DownloadWithRetry',
    'Expand-ArchiveSubdirectory'
)

