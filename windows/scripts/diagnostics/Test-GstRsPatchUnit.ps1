#requires -Version 7.0
<#
.SYNOPSIS
    Checks the gst-plugins-rs patches against the crates' unit tests: each fix fails its own tests when reverted.
.DESCRIPTION
    Runs in Dockerfile.probe on the media-merge image, which has Rust and GStreamer installed. Clones the
    gst-plugins-rs tag pinned in versions.env and applies windows/scripts/patches/gst-plugins-rs with the build's own
    Invoke-GstRustPatchFolder. Then it runs each crate's lib tests once per fix. Separate partial reversals prove the
    VP8 keyframe and incomplete-frame repairs independent: only the reversed mechanism's test fails and the other passes.
    A fix whose test lives in the fixed file keeps that test module in the reverted file. The last run of each crate,
    with every fix, passes every test, and the changed files add
    no warnings. rustfmt accepts every changed file.
    Not covered: the loss path (request-keyframe keeps its upstream default), the sender's answer to a keyframe
    request, the signaller's websocket send loop and the pipeline: Test-Vp8DepayLoss.ps1 and the smoke gate's
    WebRTC loopbacks cover those.
.PARAMETER Nonce
    Set by Invoke-DiagnosticProbe.ps1 to bust the layer cache; unused here.
#>
[CmdletBinding()]
param([string]$Nonce = '')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Same PKG_CONFIG_PATH as Get-GstRustCargoPlan, so cargo finds the GStreamer install.
$env:PKG_CONFIG_PATH = 'C:\runtime\lib\pkgconfig'

foreach ($module in 'WindowsSourceBuild.Common', 'WindowsSourceBuild.Patches', 'WindowsGstPlugins.Common') {
    Import-Module "C:\bkmnt\modules\$module.psm1" -ErrorAction Stop
}

function Read-Vp8DepayPatch {
    param([Parameter(Mandatory)][string]$PatchFile)
    $header = [Collections.Generic.List[string]]::new()
    $hunks = [Collections.Generic.List[object]]::new()
    $current = $null
    $inTarget = $false
    foreach ($line in [IO.File]::ReadAllLines($PatchFile)) {
        if ($line.StartsWith('diff --git ')) {
            if ($null -ne $current) { $hunks.Add($current); $current = $null }
            $inTarget = $line -eq 'diff --git a/net/rtp/src/vp8/depay/imp.rs b/net/rtp/src/vp8/depay/imp.rs'
            if ($inTarget) { $header.Add($line) }
            continue
        }
        if (-not $inTarget) { continue }
        if ($line.StartsWith('@@ ')) {
            if ($null -ne $current) { $hunks.Add($current) }
            $current = [Collections.Generic.List[string]]::new()
            $current.Add($line)
            continue
        }
        if ($null -eq $current) { $header.Add($line) } else { $current.Add($line) }
    }
    if ($null -ne $current) { $hunks.Add($current) }
    return @{ Header = $header; Hunks = $hunks }
}

function Group-Vp8DepayHunks {
    param([Parameter(Mandatory)]$Hunks)
    $parts = [ordered]@{
        Keyframe = [Collections.Generic.List[object]]::new()
        Panic    = [Collections.Generic.List[object]]::new()
    }
    foreach ($hunk in $Hunks) {
        $text = $hunk -join "`n"
        if ($text.Contains('assert!(state.pending_frame.is_empty());')) {
            if (-not $text.Contains('state.pending_frame.clear();')) { throw 'Split-Vp8DepayPatch: the panic hunk has no drop repair' }
            $parts['Panic'].Add($hunk)
            continue
        }
        if ($text -notmatch 'AtomicBool|seen_keyframe') { throw 'Split-Vp8DepayPatch: a VP8 hunk is neither keyframe nor panic policy' }
        $parts['Keyframe'].Add($hunk)
    }
    if ($parts['Panic'].Count -ne 1 -or $parts['Keyframe'].Count -lt 1) {
        throw "Split-Vp8DepayPatch: expected one panic hunk and keyframe hunks, got $($parts['Panic'].Count) and $($parts['Keyframe'].Count)"
    }
    return $parts
}

function Write-Vp8DepayPatchParts {
    param([Parameter(Mandatory)]$Header, [Parameter(Mandatory)][Collections.IDictionary]$Parts,
        [Parameter(Mandatory)][string]$OutputDir)
    $null = New-Item -ItemType Directory -Force -Path $OutputDir
    $result = [ordered]@{}
    foreach ($name in $Parts.Keys) {
        $lines = [Collections.Generic.List[string]]::new()
        foreach ($line in $Header) { $lines.Add($line) }
        foreach ($hunk in $Parts[$name]) { foreach ($line in $hunk) { $lines.Add($line) } }
        $path = Join-Path $OutputDir "vp8-$name.patch"
        [IO.File]::WriteAllText($path, ($lines -join "`n") + "`n", [Text.Encoding]::ASCII)
        $result[$name] = $path
    }
    return $result
}

function Split-Vp8DepayPatch {
    param([Parameter(Mandatory)][string]$PatchFile, [Parameter(Mandatory)][string]$OutputDir)
    $patch = Read-Vp8DepayPatch -PatchFile $PatchFile
    $parts = Group-Vp8DepayHunks -Hunks $patch.Hunks
    return Write-Vp8DepayPatchParts -Header $patch.Header -Parts $parts -OutputDir $OutputDir
}

# No gap test for the keyframe fix: basedepay flushes the depayloader on a seqnum gap, so it passes without the fix.
$fixes = @(
    [pscustomobject]@{ Name = 'vp8-keyframe'; Package = 'gst-plugin-rtp'; File = 'net/rtp/src/vp8/depay/imp.rs'; InlineTests = $false; Mechanism = 'Keyframe'
        Tests = @('vp8::tests::test_vp8_waits_for_keyframe'); AlsoPass = @('vp8::tests::test_vp8_new_frame_start_drops_incomplete_frame') }
    [pscustomobject]@{ Name = 'vp8-panic'; Package = 'gst-plugin-rtp'; File = 'net/rtp/src/vp8/depay/imp.rs'; InlineTests = $false; Mechanism = 'Panic'
        Tests = @('vp8::tests::test_vp8_new_frame_start_drops_incomplete_frame'); AlsoPass = @('vp8::tests::test_vp8_waits_for_keyframe') }
    [pscustomobject]@{ Name = 'basedepay'; Package = 'gst-plugin-rtp'; File = 'net/rtp/src/basedepay/imp.rs'; InlineTests = $false; Mechanism = ''
        Tests = @('vp8::tests::test_vp8_depay_returns_downstream_eos')
        AlsoPass = @('vp8::tests::test_vp8_waits_for_keyframe', 'vp8::tests::test_vp8_new_frame_start_drops_incomplete_frame') }
    [pscustomobject]@{ Name = 'signaller'; Package = 'gst-plugin-webrtc'; File = 'net/webrtc/src/signaller/imp.rs'; InlineTests = $true; Mechanism = ''
        Tests = @('signaller::imp::tests::test_end_session_right_before_stop'); AlsoPass = @() }
)
$changed = @($fixes.File | Select-Object -Unique) + @('net/rtp/src/vp8/tests.rs')
# The tag's own tests that must still run beside the fixes': vp8's three and webrtc's three utils tests.
$tagTests = @{ 'gst-plugin-rtp' = @{ Prefix = 'vp8::'; Count = 3 }; 'gst-plugin-webrtc' = @{ Prefix = 'utils::'; Count = 3 } }
$gstVersion = (Select-String -Path 'C:\bkmnt\versions.env' -Pattern '^GSTREAMER_VERSION=(\S+)$').Matches[0].Groups[1].Value
if (-not $gstVersion) { throw 'GSTREAMER_VERSION is not in C:\bkmnt\versions.env' }

$work = 'C:\probe-work'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$src = Join-Path $work 'gst-plugins-rs'
[void](Invoke-GitClone -RepoUrl 'https://github.com/GStreamer/gst-plugins-rs.git' -Tag "gstreamer-$gstVersion" -SourceDir $src)

$sources = Join-Path $work 'gst-plugins-rs-sources.toml'
$cargoLock = [System.IO.File]::ReadAllText((Join-Path $src 'Cargo.lock'))
Set-Content -Path $sources -Encoding ASCII -Value (Get-GstRustSourceMirrorConfig -CargoLock $cargoLock)

Invoke-GstRustPatchFolder -PatchDir 'C:\bkmnt\patches\gst-plugins-rs' -SourceDir $src
git -C $src status --short | ForEach-Object { Write-Host "[unit] status| $_" }

$fixedDir = Join-Path $work 'fixed'
New-Item -ItemType Directory -Force -Path $fixedDir | Out-Null
foreach ($fix in $fixes) {
    $fix | Add-Member -NotePropertyName Fixed -NotePropertyValue (Join-Path $fixedDir ($fix.File -replace '[/\\]', '_'))
    Copy-Item -LiteralPath (Join-Path $src $fix.File) -Destination $fix.Fixed -Force
}
$vp8Parts = Split-Vp8DepayPatch -PatchFile 'C:\bkmnt\patches\gst-plugins-rs\001-vp8depay-keyframe-first.patch' -OutputDir (Join-Path $work 'partial')
foreach ($fix in @($fixes | Where-Object { $_.Mechanism })) {
    $fix | Add-Member -NotePropertyName ReversePatch -NotePropertyValue $vp8Parts[$fix.Mechanism]
}

Push-Location $src
try {
    rustfmt --edition 2024 --check @changed | ForEach-Object { Write-Host "[unit] rustfmt| $_" }
    if ($LASTEXITCODE) { throw "[unit] rustfmt rejects the patched files (exit $LASTEXITCODE)" }
} finally { Pop-Location }
Write-Host "[unit] rustfmt: all $($changed.Count) changed files are formatted"

function Invoke-GstRsLibTests {
    param([Parameter(Mandatory)][string]$Label, [Parameter(Mandatory)][string]$Package)
    $stdout = Join-Path $work "cargo-$Label.out"
    $stderr = Join-Path $work "cargo-$Label.err"
    $cargo = Start-Process -FilePath 'cargo' -WorkingDirectory $src -NoNewWindow -PassThru `
        -ArgumentList @('test', '--locked', '-p', $Package, '--lib', '--config', $sources) `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if (-not $cargo.WaitForExit(5400000)) {
        $cargo.Kill($true)
        throw "[unit] ${Label}: cargo test ran past 90 minutes"
    }
    $lines = @(Get-Content -Path $stdout)
    $outcome = [ordered]@{}
    foreach ($line in $lines) {
        if ($line -match '^test (\S+) \.\.\. (ok|FAILED|ignored)$') { $outcome[$Matches[1]] = $Matches[2] }
    }
    [pscustomobject]@{
        Label    = $Label
        Package  = $Package
        ExitCode = $cargo.ExitCode
        Stdout   = $lines
        Stderr   = @(Get-Content -Path $stderr)
        Outcome  = $outcome
        Failed   = @($outcome.Keys | Where-Object { $outcome[$_] -eq 'FAILED' } | Sort-Object)
    }
}

function Get-CargoErrorText {
    param([Parameter(Mandatory)]$Run)
    # The first error with the Caused by chain under it, which names the fetch or lock failure behind it.
    $lines = @($Run.Stderr)
    $first = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($line) $line -match '^error' })
    if ($first -lt 0) { return '' }
    return (@($lines | Select-Object -Skip $first -First 30) -join "`n")
}

function Restore-UnfixedFile {
    param([Parameter(Mandatory)]$Fix)
    $reversePatch = $Fix.PSObject.Properties['ReversePatch']
    if ($null -ne $reversePatch) {
        Copy-Item -LiteralPath $Fix.Fixed -Destination (Join-Path $src $Fix.File) -Force
        git -C $src apply -R $reversePatch.Value | ForEach-Object { Write-Host "[unit] reverse| $_" }
        if ($LASTEXITCODE) { throw "[unit] git apply -R of $($Fix.Name) failed" }
        return
    }
    git -C $src checkout -- $Fix.File | ForEach-Object { Write-Host "[unit] checkout| $_" }
    if ($LASTEXITCODE) { throw "[unit] git checkout of the unfixed $($Fix.File) failed" }
    if (-not $Fix.InlineTests) { return }
    # The test module sits at the end of the fixed file; without it the reverted run would have nothing to fail.
    $module = [regex]::Match([IO.File]::ReadAllText($Fix.Fixed), '(?ms)^#\[cfg\(test\)\]\r?\nmod tests \{.*\z')
    if (-not $module.Success) { throw "[unit] $($Fix.Name): the fixed $($Fix.File) ends in no test module" }
    [IO.File]::AppendAllText((Join-Path $src $Fix.File), "`n" + $module.Value)
}

function Assert-RedRun {
    param([Parameter(Mandatory)]$Run, [Parameter(Mandatory)][string[]]$Expected, [string[]]$AlsoPass = @())
    $Run.Stdout | Where-Object { $_ -match 'FAILED$|panicked|left:|right:|test result|^failures:' } |
        ForEach-Object { Write-Host "[unit] $($Run.Label)| $_" }
    $asserts = @($Run.Stdout | Where-Object { $_ -match 'assertion `left == right` failed' }).Count
    $want = @($Expected | Sort-Object) -join ', '
    $independentNotOk = @($AlsoPass | Where-Object { $Run.Outcome[$_] -ne 'ok' })
    if ($Run.ExitCode -eq 0 -or ($Run.Failed -join ', ') -ne $want -or $independentNotOk.Count -gt 0) {
        throw ("[unit] $($Run.Label): expected exactly [$want] to fail, got [$($Run.Failed -join ', ')]; " +
            "independent tests not ok [$($independentNotOk -join ', ')] (exit $($Run.ExitCode))`n$(Get-CargoErrorText -Run $Run)")
    }
    if ($asserts -lt $Expected.Count) {
        throw "[unit] $($Run.Label): only $asserts assertion failures, the tests must fail on assertions"
    }
    Write-Host "[unit] RED: $($Run.Label) fails exactly its $($Expected.Count) test(s), on $asserts assertion(s); $($AlsoPass.Count) independent test(s) pass"
}

function Assert-GreenRun {
    param([Parameter(Mandatory)]$Run)
    $changedPattern = ($changed | ForEach-Object { [regex]::Escape($_) -replace '/', '[/\\]' }) -join '|'
    $warned = @($Run.Stderr | Where-Object { $_ -match "^\s*-->\s+($changedPattern):" })
    $Run.Stderr | Where-Object { $_ -match '^warning|-->' } | Select-Object -First 60 | ForEach-Object { Write-Host "[unit] $($Run.Label)| $_" }
    $own = @($fixes | Where-Object Package -EQ $Run.Package | ForEach-Object { $_.Tests })
    $notOk = @($own | Where-Object { $Run.Outcome[$_] -ne 'ok' })
    $floor = $tagTests[$Run.Package]
    $tag = @($Run.Outcome.Keys | Where-Object { $_ -like "$($floor.Prefix)*" -and $_ -notin $own -and $Run.Outcome[$_] -eq 'ok' })
    if ($Run.ExitCode -ne 0 -or $Run.Failed.Count -gt 0 -or $notOk.Count -gt 0 -or $warned.Count -gt 0 -or $tag.Count -lt $floor.Count) {
        throw ("[unit] $($Run.Label): exit $($Run.ExitCode), failed [$($Run.Failed -join ', ')], new tests not ok " +
            "[$($notOk -join ', ')], warnings in changed files $($warned.Count), the tag's $($floor.Prefix) tests $($tag.Count)`n$(Get-CargoErrorText -Run $Run)")
    }
    $okCount = @($Run.Outcome.Values | Where-Object { $_ -eq 'ok' }).Count
    Write-Host "[unit] GREEN: $($Run.Package) with every fix, $okCount lib tests ok ($($tag.Count) of the tag's $($floor.Prefix)), no warnings in the changed files"
}

# Partial VP8 reversals keep both regression tests in place.
foreach ($fix in $fixes) {
    Restore-UnfixedFile -Fix $fix
    Assert-RedRun -Run (Invoke-GstRsLibTests -Label "reverted-$($fix.Name)" -Package $fix.Package) -Expected $fix.Tests -AlsoPass $fix.AlsoPass
    Copy-Item -LiteralPath $fix.Fixed -Destination (Join-Path $src $fix.File) -Force
}

foreach ($package in @($fixes.Package | Select-Object -Unique)) {
    Assert-GreenRun -Run (Invoke-GstRsLibTests -Label "fixed-$package" -Package $package)
}
Write-Host '[unit] PASS: each fix and VP8 mechanism fails only its own tests when reverted, and every test passes with all fixes'
