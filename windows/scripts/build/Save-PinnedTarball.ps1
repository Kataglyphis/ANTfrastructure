#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Dot-sourced beside Build-TargetSdistWheel.ps1 and Install-FletClient.ps1, which import WindowsScripts.Shared.psm1 first.

function Save-PinnedTarball {
    <#
    .SYNOPSIS
        Fetches a tarball by its pin, checks its SHA256 and unpacks it into -Destination.
    .DESCRIPTION
        The archive keeps its URL file name beside the unpacked tree; -StripComponents drops the release's top folder.
    #>
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$Sha256,
        [Parameter(Mandatory)][string]$Destination,
        [int]$StripComponents = 0,
        [string]$Description = ''
    )
    $label = if ([string]::IsNullOrWhiteSpace($Description)) { $Url } else { $Description }
    if ($Sha256 -notmatch '^[0-9A-Fa-f]{64}$') { throw "$label has no 64-hex SHA256 pin: refusing to fetch it unverified" }
    $archive = Join-Path $Destination (Get-UrlFileName -Url $Url)
    Invoke-DownloadWithRetry -Url $Url -DestinationPath $archive -Description $label -ExpectedSha256 $Sha256
    Invoke-SystemTarExtract -Archive $archive -Destination $Destination -StripComponents $StripComponents
}
