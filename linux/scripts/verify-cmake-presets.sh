#!/usr/bin/env bash
# The C++ consumers' base presets read as CMake reads them, hold only hidden kataglyphis-* presets and break no graph rule. See cmake/README.md#presets
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${REPO_ROOT}" || exit 2
BASE="${1:-cmake/presets/KataglyphisPresets.json}"

if ! command -v pwsh >/dev/null 2>&1; then
  echo "cmake-presets: pwsh is not on PATH; the presets reader is a PowerShell module" >&2
  exit 2
fi
[ -f "${BASE}" ] || { echo "cmake-presets: no presets file at ${BASE}" >&2; exit 2; }

CMAKE_PRESETS_BASE="${BASE}" pwsh -NoProfile -NonInteractive -Command '
  $ErrorActionPreference = "Stop"
  Import-Module ./windows/scripts/modules/WindowsCMakePresets.Common.psm1 -Force
  $graph = Read-CMakePresetGraph -Path $env:CMAKE_PRESETS_BASE
  $bad = [System.Collections.Generic.List[string]]::new()
  foreach ($kind in @($graph.Presets.Keys)) {
    foreach ($name in @($graph.Presets[$kind].Keys)) {
      if (-not $name.StartsWith("kataglyphis-", [StringComparison]::Ordinal)) { $bad.Add("$kind preset $name is not named kataglyphis-*") }
    }
  }
  foreach ($line in @(Get-CMakePresetCensus -Graph $graph)) {
    if ($line -cnotmatch "^\S+ \S+$") { continue }
    $bad.Add("$line is visible; a base holds hidden presets only")
  }
  foreach ($issue in @(Get-CMakePresetIssue -Graph $graph)) { $bad.Add("$($issue.Kind): $($issue.Message)") }
  foreach ($line in $bad) { [Console]::Error.WriteLine("cmake-presets: $line") }
  if ($bad.Count -gt 0) { exit 1 }
  Write-Host "cmake-presets: $env:CMAKE_PRESETS_BASE holds hidden kataglyphis-* presets only, and its graph is sound"
'
