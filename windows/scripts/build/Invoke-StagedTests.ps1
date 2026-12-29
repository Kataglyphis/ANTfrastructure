#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Runs the test binaries a cross build staged and prints the one counts line container-ci-windows.yml's test-command reads.

<#
.SYNOPSIS
    Runs every test in -Manifest (tests.json beside it) and prints `TESTS: passed=<n> failed=<n> skipped=<n>`.
.DESCRIPTION
    Self-contained on purpose: the arm64 runner has no checkout, so a consumer's build copies this script and its
    tests.json into the test-artifact-dir. Each entry is { "exe": "<path relative to the manifest>", "args": [...],
    "kind": "gtest" | "cargo" | "pytest" | "exitcode", "skip_pattern": "<regex>" }. gtest, cargo and pytest are
    counted from their own summaries (a pytest exe is the product's python.exe with "-m pytest" in args); an
    exitcode entry is one test. skip_pattern (optional) names the line a test prints when it skips
    itself, which its framework counts as passed (a wgpu test without an adapter): each match moves one test from
    passed to skipped. allowed_skips (optional, gtest only) is the exact list of tests the entry may skip: a skip
    not on it, and a listed test that passed, failed or did not run, each count as a failure and are named; an empty
    list refuses every skip. A failing test is counted, not thrown, so the verdict line always prints; a missing
    binary or a summary that cannot be read is an error. debug_crt (optional) names the arch of a /MDd suite: the
    runner's own debug CRT and ucrtbased.dll for that arch go first on PATH while that entry runs, and every
    distinct arch is resolved before the first test, so a runner without them fails up front. rerun_on_fault (optional)
    lists modules that are not ours, such as d3d10warp.dll: a binary that crashes inside one of them, by WER's
    record, runs once more with a warning. A second crash, or one in any other module, is an error.
.PARAMETER AssertVerdict
    After the counts line, throw when a test failed or none passed, as WindowsTesting.Common's Assert-StagedTestVerdict does.
.PARAMETER DebugCrtResolver
    Test seam: { param($Arch) } returning @{ Crt; Ucrt }, the two directories or nothing for each.
#>
[CmdletBinding()]
param(
    [string]$Manifest = (Join-Path $PSScriptRoot 'tests.json'),
    [switch]$AssertVerdict,
    # Test seam: WER event 1000 records since a time; the real reader needs a Windows event log.
    [scriptblock]$CrashEventReader = {
        param([datetime]$Since)
        Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000; StartTime = $Since } -ErrorAction Stop
    },
    # Seconds a crash waits for that record, in case WER writes it late; for a fail-fast abort it may write none.
    [ValidateRange(0, 120)][int]$CrashEventWaitSeconds = 15,
    # Neither directory is redistributable, so the runner's Visual Studio and Windows SDK are the only source.
    [scriptblock]$DebugCrtResolver = {
        param([string]$Arch)
        @{
            Crt = @(Get-ChildItem "C:\Program Files*\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\debug_nonredist\$Arch\Microsoft.VC*.DebugCRT" -Directory -ErrorAction SilentlyContinue |
                    Select-Object -First 1 | ForEach-Object FullName)
            Ucrt = @(Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\bin\*\$Arch\ucrt\ucrtbased.dll" -File -ErrorAction SilentlyContinue |
                    Select-Object -First 1 | ForEach-Object DirectoryName)
        }
    }
)

$ErrorActionPreference = 'Stop'
# A failing test exits non-zero by design; it is counted below rather than raised here.
$PSNativeCommandUseErrorActionPreference = $false

# NTSTATUS names for what a crashed test binary exits with; a bare negative decimal names nothing.
$script:CrashNames = @{
    0xC0000005 = 'STATUS_ACCESS_VIOLATION'; 0xC0000409 = 'STATUS_STACK_BUFFER_OVERRUN (a fail-fast abort)'
    0xC00000FD = 'STATUS_STACK_OVERFLOW'; 0xC0000374 = 'STATUS_HEAP_CORRUPTION'
    0xC000001D = 'STATUS_ILLEGAL_INSTRUCTION'; 0xC0000135 = 'STATUS_DLL_NOT_FOUND'
    0xC0000139 = 'STATUS_ENTRYPOINT_NOT_FOUND'; 0xC0000142 = 'STATUS_DLL_INIT_FAILED'
    0xC0000094 = 'STATUS_INTEGER_DIVIDE_BY_ZERO'; 0xC000013A = 'STATUS_CONTROL_C_EXIT'
    0x80000003 = 'STATUS_BREAKPOINT'
}

# "<decimal> (0x<hex> <NTSTATUS name>)": the form a crash is looked up by.
function Format-StagedExitCode([int]$Code) {
    $hex = '0x{0:X8}' -f $Code
    if ($script:CrashNames.ContainsKey($Code)) { return "$Code ($hex $($script:CrashNames[$Code]))" }
    return "$Code ($hex)"
}

# Windows Error Reporting's event 1000 for a binary that crashed since -Since, which names the faulting module; best effort.
function Get-StagedCrashReport([string]$ExeName, [datetime]$Since) {
    for ($waited = 0; ; $waited++) {
        try {
            $events = @(& $CrashEventReader $Since)
        } catch {
            # Get-WinEvent throws while nothing matches yet, as it does where no event log exists.
            $events = @()
        }
        foreach ($werEvent in $events) {
            # Properties, not Message, which is localized: [0] application, [3] module, [6] exception code, [7] offset.
            $data = @($werEvent.Properties | ForEach-Object { "$($_.Value)" })
            if ($data.Count -lt 8 -or $data[0] -ne $ExeName) { continue }
            return "WER: faulting module $($data[3]) at offset 0x$($data[7]), exception 0x$($data[6])"
        }
        if ($waited -ge $CrashEventWaitSeconds) { return $null }
        Start-Sleep -Seconds 1
    }
}

# A gtest entry's skips against its exact allowed_skips (CON292): each mismatch is named, and counted as a failure.
function Get-StagedSkipVerdict {
    param([AllowEmptyCollection()][string[]]$Lines, [AllowEmptyCollection()][string[]]$Allowed)
    $results = @{}
    foreach ($hit in @($Lines | Select-String -Pattern '^\[\s*(OK|FAILED|SKIPPED)\s*\]\s+([^\s,]+)(,.*)?\s+\(\d+ ms\)\s*$')) {
        $results[$hit.Matches[0].Groups[2].Value] = $hit.Matches[0].Groups[1].Value
    }
    $verdict = @{ Problems = [System.Collections.Generic.List[string]]::new(); Unlisted = 0; ListedPassed = 0; Absent = 0 }
    foreach ($name in @($results.Keys | Where-Object { $results[$_] -eq 'SKIPPED' -and $_ -cnotin $Allowed } | Sort-Object)) {
        $verdict.Problems.Add("skipped, not on allowed_skips: $name"); $verdict.Unlisted++
    }
    foreach ($name in $Allowed) {
        switch ($results[$name]) {
            'SKIPPED' { }
            'OK' { $verdict.Problems.Add("on allowed_skips, but it passed: $name"); $verdict.ListedPassed++ }
            'FAILED' { $verdict.Problems.Add("on allowed_skips, but it failed: $name") }
            default { $verdict.Problems.Add("on allowed_skips, but it did not run: $name"); $verdict.Absent++ }
        }
    }
    return $verdict
}

# allowed_skips belongs to gtest entries: any other kind carrying it is refused before its binary runs (CON292).
function Assert-StagedSkipListKind([object]$Entry) {
    if ($Entry.PSObject.Properties['allowed_skips'] -and $Entry.kind -ne 'gtest') {
        throw "$($Entry.exe): allowed_skips lists gtest skips; a $($Entry.kind) entry cannot carry it"
    }
}

# Counts an entry's mismatches with its allowed_skips as failures and names each; an entry without the list is left alone.
function Update-StagedSkipCount {
    param([object]$Entry, [AllowEmptyCollection()][string[]]$Lines, [hashtable]$Counts)
    $skipList = $Entry.PSObject.Properties['allowed_skips']
    if (-not $skipList) { return }
    $skips = Get-StagedSkipVerdict -Lines $Lines -Allowed @($skipList.Value)
    $skips.Problems | ForEach-Object { Write-Host "   $_" }
    $Counts.Skipped -= $skips.Unlisted; $Counts.Passed -= $skips.ListedPassed
    $Counts.Failed += $skips.Unlisted + $skips.ListedPassed + $skips.Absent
}

# Adds -Passed/-Failed/-Skipped to the running -Into tally.
function Add-StagedCount([hashtable]$Into, [int]$Passed, [int]$Failed, [int]$Skipped) {
    $Into.Passed += $Passed; $Into.Failed += $Failed; $Into.Skipped += $Skipped
}

function Get-StagedTestCount {
    # Passed, failed and skipped from one binary's output, by the summary its framework prints.
    param([Parameter(Mandatory)][string]$Kind, [AllowEmptyCollection()][string[]]$Lines, [Parameter(Mandatory)][int]$ExitCode)
    $tally = @{ Passed = 0; Failed = 0; Skipped = 0 }
    switch ($Kind) {
        'gtest' {
            foreach ($label in 'PASSED', 'FAILED', 'SKIPPED') {
                $hit = @($Lines | Select-String -Pattern "^\[\s*$label\s*\]\s+(\d+) tests?") | Select-Object -Last 1
                if ($hit) { $tally[$label.Substring(0, 1) + $label.Substring(1).ToLowerInvariant()] = [int]$hit.Matches[0].Groups[1].Value }
            }
            if ($tally.Passed + $tally.Failed + $tally.Skipped -eq 0) { throw 'no googletest summary ([  PASSED  ] / [  FAILED  ]) in its output' }
        }
        'cargo' {
            $hits = @($Lines | Select-String -Pattern '^test result: \w+\. (\d+) passed; (\d+) failed; (\d+) ignored')
            if ($hits.Count -eq 0) { throw "no libtest 'test result:' line in its output" }
            foreach ($hit in $hits) {
                $g = $hit.Matches[0].Groups
                Add-StagedCount $tally -Passed $g[1].Value -Failed $g[2].Value -Skipped $g[3].Value
            }
        }
        'pytest' {
            # The final "928 passed, 31 skipped in 9.1s" line, framed in = unless -q; errors are failures, xfails skips.
            $hit = @($Lines | Select-String -Pattern '^(=+ )?(\d+ \w+(, )?)+.* in [\d.]+s\b|^(=+ )?no tests ran in ') | Select-Object -Last 1
            if (-not $hit) { throw "no pytest summary ('== N passed ... in Ns ==') in its output" }
            $n = @{}
            foreach ($m in [regex]::Matches($hit.Line, '(\d+) (\w+)')) { $n[$m.Groups[2].Value] = [int]$m.Groups[1].Value }
            Add-StagedCount $tally -Passed ($n['passed'] + $n['xpassed']) -Failed ($n['failed'] + $n['error'] + $n['errors']) -Skipped ($n['skipped'] + $n['xfailed'])
        }
        'exitcode' { Add-StagedCount $tally -Passed ([int]($ExitCode -eq 0)) -Failed ([int]($ExitCode -ne 0)) }
        default { throw "unknown test kind '$Kind' (gtest, cargo, pytest, exitcode)" }
    }
    # A crash after a clean summary, or a gtest exit 1 with no FAILED line, still counts as one failure.
    if ($ExitCode -ne 0 -and $tally.Failed -eq 0) { $tally.Failed = 1 }
    return $tally
}

# The debug CRT and ucrtbased.dll directories of -Arch, joined for PATH; a runner without either fails here.
function Resolve-StagedDebugCrt([string]$Arch) {
    $found = & $DebugCrtResolver $Arch
    $crt = @($found.Crt) | Where-Object { $_ } | Select-Object -First 1
    if (-not $crt) { throw "no $Arch debug CRT under the runner VS; the staged ASan suite is a /MDd build" }
    $ucrt = @($found.Ucrt) | Where-Object { $_ } | Select-Object -First 1
    if (-not $ucrt) { throw "no $Arch ucrtbased.dll under the Windows SDK" }
    return "$crt$([IO.Path]::PathSeparator)$ucrt"
}

# Each distinct debug_crt arch, resolved once before the first test, so a runner without it fails before any test runs.
function Resolve-StagedDebugCrtSet([object[]]$Entries) {
    $set = @{}
    foreach ($entry in $Entries) {
        $arch = $entry.PSObject.Properties['debug_crt']
        if (-not $arch) { continue }
        if (-not "$($arch.Value)") { throw "$($entry.exe): debug_crt names no arch" }
        if (-not $set.ContainsKey("$($arch.Value)")) { $set["$($arch.Value)"] = Resolve-StagedDebugCrt "$($arch.Value)" }
    }
    return $set
}

# The PATH -Entry runs under: its arch's debug CRT first when it names one, -Path unchanged otherwise.
function Get-StagedEntryPath([object]$Entry, [hashtable]$CrtSet, [string]$Path) {
    $arch = $Entry.PSObject.Properties['debug_crt']
    if (-not $arch) { return $Path }
    return "$($CrtSet["$($arch.Value)"])$([IO.Path]::PathSeparator)$Path"
}

# One run of -Exe from its own directory, where its DLLs were staged, under -Path: its lines, exit code and, for a crash, WER's record.
function Invoke-StagedBinary([string]$Exe, [string]$Path, [string[]]$TestArgs) {
    $started = Get-Date
    $runnerPath = $env:PATH
    $env:PATH = $Path
    Push-Location (Split-Path -Parent $Exe)
    try {
        $printed = @(& $Exe @TestArgs 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
    } finally {
        Pop-Location
        $env:PATH = $runnerPath
    }
    $printed | ForEach-Object { Write-Host $_ }
    $crash = if ($code -lt 0) { Get-StagedCrashReport -ExeName (Split-Path -Leaf $Exe) -Since $started }
    return @{ Lines = $printed; Code = $code; Crash = $crash }
}

# Whether -Crash names a module on the entry's rerun_on_fault list: a fault in someone else's driver, worth one more run.
function Test-StagedForeignFault([object]$Entry, [string]$Crash) {
    if (-not $Entry.PSObject.Properties['rerun_on_fault'] -or $Crash -notmatch 'faulting module (\S+) at offset') { return $false }
    return @($Entry.rerun_on_fault) -contains $Matches[1]
}

$root = Split-Path -Parent (Resolve-Path -LiteralPath $Manifest).ProviderPath
$entries = @(Get-Content -LiteralPath $Manifest -Raw | ConvertFrom-Json)
if ($entries.Count -eq 0) { throw "$Manifest lists no tests" }
$debugCrt = Resolve-StagedDebugCrtSet -Entries $entries
$total = @{ Passed = 0; Failed = 0; Skipped = 0 }
foreach ($entry in $entries) {
    $exe = Join-Path $root $entry.exe
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "staged test missing: $exe" }
    Assert-StagedSkipListKind $entry
    $testArgs = @(if ($entry.PSObject.Properties['args']) { $entry.args })
    Write-Host "== $($entry.exe) $($testArgs -join ' ')"
    $entryPath = Get-StagedEntryPath -Entry $entry -CrtSet $debugCrt -Path $env:PATH
    $run = Invoke-StagedBinary -Exe $exe -Path $entryPath -TestArgs $testArgs
    if (Test-StagedForeignFault -Entry $entry -Crash $run.Crash) {
        Write-Host "::warning::$($entry.exe) crashed in a driver and runs once more; exit $(Format-StagedExitCode $run.Code); $($run.Crash)"
        $run = Invoke-StagedBinary -Exe $exe -Path $entryPath -TestArgs $testArgs
    }
    $lines, $code = $run.Lines, $run.Code
    try {
        $counts = Get-StagedTestCount -Kind $entry.kind -Lines $lines -ExitCode $code
    } catch {
        # A binary that died before its summary: the exit code and WER are all that name the crash.
        throw "$($entry.exe): $($_.Exception.Message); exit $(Format-StagedExitCode $code)$(if ($run.Crash) { "; $($run.Crash)" })"
    }
    Update-StagedSkipCount -Entry $entry -Lines $lines -Counts $counts
    if ($entry.PSObject.Properties['skip_pattern']) {
        $selfSkipped = [Math]::Min(@($lines | Select-String -Pattern $entry.skip_pattern).Count, $counts.Passed)
        $counts.Passed -= $selfSkipped; $counts.Skipped += $selfSkipped
    }
    Write-Host "   -> passed $($counts.Passed), failed $($counts.Failed), skipped $($counts.Skipped) (exit $(Format-StagedExitCode $code))"
    Add-StagedCount $total -Passed $counts.Passed -Failed $counts.Failed -Skipped $counts.Skipped
}
Write-Output "TESTS: passed=$($total.Passed) failed=$($total.Failed) skipped=$($total.Skipped)"
# The script is copied beside the tests, with no module to import, so the two rules are restated here.
if ($AssertVerdict -and $total.Failed -gt 0) { throw "$($total.Failed) staged test(s) failed ($($total.Passed) passed, $($total.Skipped) skipped)." }
if ($AssertVerdict -and $total.Passed -lt 1) { throw 'No staged test passed; a run with nothing tested is not a test verdict.' }
# The last test's exit code would otherwise leak into $LASTEXITCODE; the line above is the verdict.
exit 0
