# Copyright (c) 2025 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT

#requires -Version 7.0
# The media-litert chain in one RUN, bind-mounted so an edit re-keys that branch alone.

[CmdletBinding()]
param(

    [string]$InstallDir = 'C:\runtime',
    [string]$ScriptDir  = 'C:\temp\scripts',
    # Skip the stages before the named one; BuildKit replays cached RUN vertices, there is no container to resume.
    [string]$ResumeFrom = '',
    # Stop after the named stage (inclusive).
    [string]$Until = '',
    # Scrub scratch inside this layer; see Complete-SourceBuildChain for why a later scrub cannot shrink it.
    [switch]$ScrubAfter
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$ProgressPreference    = 'SilentlyContinue'

Import-Module (Join-Path $ScriptDir 'modules\WindowsSourceBuild.Common.psm1') -Force

$litertScripts = [ordered]@{ 'LiteRT' = 'Build-LitertFromSource.ps1', 'C:\temp\litert-src'; 'LiteRT-LM' = 'Build-LitertLmFromSource.ps1', 'C:\llm' }
Invoke-SourceBuildChain -Label 'media-litert' -InstallDir $InstallDir -ScriptDir $ScriptDir `
    -StartAt $ResumeFrom -Until $Until -Stages @($litertScripts.Keys | ForEach-Object { @{ Name = $_; Script = $litertScripts[$_][0]; SourceDir = $litertScripts[$_][1] } })

Complete-SourceBuildChain -Label 'media-litert' -ScrubAfter:$ScrubAfter

# Explicit success -- see Complete-SourceBuild in WindowsSourceBuild.Common.psm1 for why.
exit 0