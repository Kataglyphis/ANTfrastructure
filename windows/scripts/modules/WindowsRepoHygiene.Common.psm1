# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

# Project-agnostic git-state guards; they return data, and failing the build is the caller's job.

Set-StrictMode -Version Latest

function Invoke-GitIn {
  <#
    .SYNOPSIS
      Runs git in a directory and returns its stdout lines; a non-zero exit throws with git's stderr.
    .DESCRIPTION
      Pop-Location in a finally, as an unbalanced location stack would corrupt every later test assertion.
    .PARAMETER AllowFailure
      Return stdout even on a non-zero exit, for a probe whose failure is an answer.
  #>
  param(
    [Parameter(Mandatory)] [string]$Path,
    [Parameter(Mandatory)] [string[]]$Arguments,
    [switch]$AllowFailure
  )

  Push-Location -LiteralPath $Path
  try {
    $lines = @(& git @Arguments 2>&1)
    $code = $LASTEXITCODE
  } finally {
    Pop-Location
  }
  # A failed git prints nothing on stdout, which every caller would read as clean.
  if ($code -ne 0 -and -not $AllowFailure) {
    $stderr = @($lines | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
    throw ("git {0} in '{1}' exited {2}: {3}" -f ($Arguments -join ' '), $Path, $code, ($stderr -join ' '))
  }
  return @($lines | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
}

function Get-SubmodulePinDrift {
  <#
    .SYNOPSIS
      `git submodule status` lines marked '+' (checked out away from the recorded commit); empty means clean.
    .PARAMETER RepoRoot
      Superproject working tree to inspect.
    .PARAMETER Recurse
      Also inspect nested submodules; off because a top-level-only CI checkout has none.
  #>
  param(
    [Parameter(Mandatory)] [string]$RepoRoot,
    [switch]$Recurse
  )

  $gitArgs = @('submodule', 'status')
  if ($Recurse) { $gitArgs += '--recursive' }

  $status = Invoke-GitIn -Path $RepoRoot -Arguments $gitArgs
  return @($status | Where-Object { $_ -match '^\+' })
}

function Get-SubmoduleStatusLine {
  <#
    .SYNOPSIS
      Every `git submodule status` line, so a caller can catch an empty result that makes the drift check vacuous.
  #>
  param(
    [Parameter(Mandatory)] [string]$RepoRoot
  )

  return Invoke-GitIn -Path $RepoRoot -Arguments @('submodule', 'status')
}

function Get-TrackedIgnoredFile {
  <#
    .SYNOPSIS
      Returns tracked paths that .gitignore also excludes. Empty array means clean.
    .DESCRIPTION
      .gitignore does nothing once a path is indexed; fix a hit with `git rm --cached`, never by relaxing .gitignore.
  #>
  param(
    [Parameter(Mandatory)] [string]$RepoRoot
  )

  return Invoke-GitIn -Path $RepoRoot -Arguments @('ls-files', '-i', '-c', '--exclude-standard')
}

function Get-TrackedGeneratedArtifact {
  <#
    .SYNOPSIS
      Tracked paths matching caller-supplied generated-output patterns; empty means clean.
    .DESCRIPTION
      Catches generated output that was committed and never ignored, which Get-TrackedIgnoredFile cannot see.
      Throws on a wildcard pathspec that ends in '/': git matches it against no file, so it would hold nothing.
    .PARAMETER Pattern
      Git pathspecs to treat as generated output, e.g. 'Testing/', '**/__pycache__/*'.
  #>
  param(
    [Parameter(Mandatory)] [string]$RepoRoot,
    [Parameter(Mandatory)] [string[]]$Pattern
  )

  $dead = @($Pattern | Where-Object { ($_ -replace '^:(\([^)]*\)|[!^/]*)', '') -match '[*?[].*/$' })
  if ($dead.Count -gt 0) {
    throw ("Get-TrackedGeneratedArtifact: a wildcard pathspec ending in '/' matches no file: {0}. Write {1}." -f
      ($dead -join ', '), (($dead | ForEach-Object { "'$_*'" }) -join ', '))
  }
  $gitArgs = @('ls-files', '--') + $Pattern
  return Invoke-GitIn -Path $RepoRoot -Arguments $gitArgs
}

function Test-SubmoduleCommitReachable {
  <#
    .SYNOPSIS
      Whether a fresh clone could restore a submodule's checked-out commit from its remote.
    .DESCRIPTION
      A shallow CI clone knows only origin/<default>, so it asks cheapest first: tracking refs, ls-remote heads, then a blobless fetch.
      Each probe may fail, and a failed one leaves the commit unreachable, never reachable.
    .OUTPUTS
      A PSCustomObject: Head, Reachable, ContainingRef, Method.
  #>
  param(
    [Parameter(Mandatory)] [string]$SubmodulePath
  )

  $head = (Invoke-GitIn -AllowFailure -Path $SubmodulePath -Arguments @('rev-parse', 'HEAD') | Select-Object -First 1)
  if ([string]::IsNullOrWhiteSpace($head)) {
    return [pscustomobject]@{ Head = $null; Reachable = $false; ContainingRef = @(); Method = 'no-head' }
  }
  $head = $head.Trim()

  $containing = @(Invoke-GitIn -AllowFailure -Path $SubmodulePath -Arguments @('branch', '-r', '--contains', $head))
  if ($containing.Count -gt 0) {
    return [pscustomobject]@{ Head = $head; Reachable = $true; ContainingRef = $containing; Method = 'local-tracking' }
  }

  $tips = @(Invoke-GitIn -AllowFailure -Path $SubmodulePath -Arguments @('ls-remote', '--heads', 'origin') |
      Where-Object { $_ -match ('^{0}\s' -f [regex]::Escape($head)) })
  if ($tips.Count -gt 0) {
    return [pscustomobject]@{ Head = $head; Reachable = $true; ContainingRef = $tips; Method = 'remote-tip' }
  }

  $isShallow = (Invoke-GitIn -AllowFailure -Path $SubmodulePath -Arguments @('rev-parse', '--is-shallow-repository') |
      Select-Object -First 1)
  $fetchArgs = @('fetch', '--no-tags', '--filter=blob:none')
  if ("$isShallow".Trim() -eq 'true') { $fetchArgs += '--unshallow' }
  $fetchArgs += @('origin', '+refs/heads/*:refs/remotes/origin/*')
  Invoke-GitIn -AllowFailure -Path $SubmodulePath -Arguments $fetchArgs | Out-Null

  $containing = @(Invoke-GitIn -AllowFailure -Path $SubmodulePath -Arguments @('branch', '-r', '--contains', $head))
  return [pscustomobject]@{
    Head          = $head
    Reachable     = ($containing.Count -gt 0)
    ContainingRef = $containing
    Method        = 'fetched-heads'
  }
}

function Resolve-ConsumerRepoRoot {
  <#
    .SYNOPSIS
      The repository a shared suite grades: -RepoRoot, else the first set variable of -EnvName, else the cwd's git top level.
    .DESCRIPTION
      The cwd, not the suite's own path, whose top level inside a consumer is the hub submodule.
      A named root that does not exist throws rather than falling through to the next candidate.
    .PARAMETER Label
      The check's name, which starts every error so a consumer's log says which suite refused.
  #>
  param(
    [string]$RepoRoot,
    [string[]]$EnvName = @('GITHUB_WORKSPACE'),
    [Parameter(Mandatory)] [string]$Label
  )

  $candidates = @($RepoRoot) + @($EnvName | ForEach-Object { [Environment]::GetEnvironmentVariable($_) })
  foreach ($candidate in $candidates) {
    if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
    if (-not (Test-Path -LiteralPath $candidate -PathType Container)) { throw "${Label}: repo root '$candidate' does not exist." }
    return (Resolve-Path -LiteralPath $candidate).Path
  }
  $cwd = (Get-Location -PSProvider FileSystem).ProviderPath
  $top = "$(Invoke-GitIn -AllowFailure -Path $cwd -Arguments @('rev-parse', '--show-toplevel') | Select-Object -First 1)".Trim()
  if (-not $top) {
    throw "${Label}: no repo root. Pass -RepoRoot, set $($EnvName -join ' or '), or run from inside the repository."
  }
  return (Resolve-Path -LiteralPath $top).Path
}

Export-ModuleMember -Function Get-SubmodulePinDrift, Get-SubmoduleStatusLine,
  Get-TrackedIgnoredFile, Get-TrackedGeneratedArtifact, Test-SubmoduleCommitReachable, Resolve-ConsumerRepoRoot
