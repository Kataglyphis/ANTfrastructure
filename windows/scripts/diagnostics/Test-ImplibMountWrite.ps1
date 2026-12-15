#requires -Version 7.0
<#
.SYNOPSIS
    Replays the failing nanobind import-library link on the IREE cache mount, with the attribute and junction variants.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Nonce,
    [string]$Mount = 'C:\iree-build',
    [string]$BinDir = 'C:\llvm-patched\bin'
)

$ErrorActionPreference = 'Continue'
$lld = Join-Path $BinDir 'lld-link.exe'
$clang = Join-Path $BinDir 'clang-cl.exe'
# The runtime input the failing vs_link_dll command linked.
$rtlib = 'C:/llvm-patched/lib/clang/23/lib/windows/clang_rt.builtins-x86_64.lib'
$libsRel = 'compiler\bindings\python\iree\compiler\_mlir_libs'
$nci = [IO.FileAttributes]::NotContentIndexed
$local = Join-Path 'C:\probe-local' $Nonce
$work = Join-Path $Mount "implib-probe-$Nonce"
$realLibs = Join-Path $Mount $libsRel
$objRoot = Join-Path $Mount 'llvm-project\tools\mlir\python\CMakeFiles\nanobind-abi3-mlir.dir'

Write-Host ('clang-cl: ' + (& $clang --version 2>&1 | Select-Object -First 1))

# INVENTORY: every shared-library link in the kept build.ninja, with its import library, i.e. every mount write of that kind.
$ninja = Join-Path $Mount 'build.ninja'
if (Test-Path -LiteralPath $ninja) {
    $dllLinks = @(Select-String -LiteralPath $ninja -Pattern '^build \S.*SHARED_LIBRARY_LINK' | ForEach-Object { $_.Line })
    Write-Host ("inventory: {0} shared-library link statements in build.ninja" -f $dllLinks.Count)
    foreach ($line in $dllLinks) {
        $head = ($line -split ':', 2)[0]
        Write-Host ('inventory: ' + $head.Substring(0, [Math]::Min(260, $head.Length)))
    }
} else { Write-Host 'inventory: build.ninja not in the mount' }

# pwsh starts a native child in the current location, which stands in for ninja's build dir of the failing link.
function Invoke-NativeInDir([string]$Dir, [string]$Exe, [string[]]$Arguments) {
    Push-Location -LiteralPath $Dir
    try {
        $lines = @(& $Exe @Arguments 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
    } finally { Pop-Location }
    [pscustomobject]@{ Exit = $code; Text = (@($lines | Where-Object { $_.Trim() }) -join ' / ') }
}

function New-ProbeDirectory([string]$Parent, [string]$Child) {
    $path = Join-Path $Parent $Child
    $null = [IO.Directory]::CreateDirectory($path)
    return $path
}

function New-ProbeObject([string]$Dir) {
    $null = [IO.Directory]::CreateDirectory($Dir)
    [IO.File]::WriteAllText((Join-Path $Dir 'p.c'), '__declspec(dllexport) int probe_fn(void) { return 1; }')
    $cc = Invoke-NativeInDir $Dir $clang @('/nologo', '/c', 'p.c', '/Foprobe.obj')
    $made = Test-Path -LiteralPath (Join-Path $Dir 'probe.obj')
    if (-not $made) { Write-Host ("[FAIL] clang-cl made no probe.obj in {0}: exit={1} {2}" -f $Dir, $cc.Exit, $cc.Text) }
    return $made
}

# $LibRel is relative to the cwd $Dir; $CheckLib is where nanobind-abi3-mlir.lib must appear.
function Invoke-ImplibLink([string]$Dir, [string]$LibRel, [string]$CheckLib, [string[]]$Objects = @('probe.obj')) {
    $linkArgs = @('/nologo', '/dll') + $Objects + @("/out:$LibRel\nanobind-abi3-mlir.dll", "/implib:$LibRel\nanobind-abi3-mlir.lib",
        "/pdb:$LibRel\nanobind-abi3-mlir.pdb", $rtlib, '/INCREMENTAL:NO', '/Brepro', '/version:0.0', '/MANIFEST:EMBED,ID=2', '/FORCE:UNRESOLVED')
    $res = Invoke-NativeInDir $Dir $lld $linkArgs
    [pscustomobject]@{
        Exit = $res.Exit
        Lib  = Test-Path -LiteralPath $CheckLib
        Text = ((@($res.Text -split ' / ') | Where-Object { $_ -match 'error' }) -join ' / ')
    }
}

function Write-ProbeResult([string]$Case, $Result) {
    $verdict = if ($Result.Exit -eq 0 -and $Result.Lib) { '[ OK ]' } else { '[FAIL]' }
    Write-Host ("{0} {1}: exit={2} lib={3} {4}" -f $verdict, $Case, $Result.Exit, $Result.Lib, $Result.Text)
}

function Remove-ReplayOutputs([string]$Dir) {
    foreach ($ext in 'dll', 'lib', 'pdb') {
        $p = Join-Path $Dir "nanobind-abi3-mlir.$ext"
        if (Test-Path -LiteralPath $p) { [IO.File]::Delete($p); Write-Host "removed replay output $p" }
    }
}

# REAL DIRECTORY, A/B: the same directory, same objects, same cwd as the failing link; only NotContentIndexed differs.
$objs = @(Get-ChildItem -LiteralPath $objRoot -Recurse -Filter '*.obj' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($Mount.Length + 1) })
Write-Host ("real tree: {0} objects; _mlir_libs entries:" -f $objs.Count)
foreach ($e in @(Get-ChildItem -LiteralPath $realLibs -Force -ErrorAction SilentlyContinue | Select-Object -First 40)) {
    Write-Host ('  {0} {1} {2}' -f ($(if ($e.PSIsContainer) { 'dir ' } else { 'file' })), $e.Name, $e.Attributes)
}
Remove-ReplayOutputs $realLibs
[IO.File]::SetAttributes($realLibs, ([IO.File]::GetAttributes($realLibs) -bor $nci))
Write-Host ('real dir A: attributes {0}' -f [IO.File]::GetAttributes($realLibs))
$realA = Invoke-ImplibLink $Mount $libsRel (Join-Path $realLibs 'nanobind-abi3-mlir.lib') $objs
Write-ProbeResult 'real-dir-nci-set (the failing link; expected FAIL)' $realA
Remove-ReplayOutputs $realLibs
[IO.File]::SetAttributes($realLibs, ([IO.File]::GetAttributes($realLibs) -band (-bnot $nci)))
Write-Host ('real dir B: attributes {0}' -f [IO.File]::GetAttributes($realLibs))
$realB = Invoke-ImplibLink $Mount $libsRel (Join-Path $realLibs 'nanobind-abi3-mlir.lib') $objs
Write-ProbeResult 'real-dir-nci-cleared (same dir, expected OK)' $realB
Remove-ReplayOutputs $realLibs

# FRESH LEAF, REAL OBJECTS: the same layout under a new directory, NotContentIndexed inherited from the mount.
$leafA = New-ProbeDirectory $work 'ab-fresh\compiler\bindings\python\iree\compiler\_mlir_libs'
$freshRel = "implib-probe-$Nonce\ab-fresh\$libsRel"
$fresh = Invoke-ImplibLink $Mount $freshRel (Join-Path $leafA 'nanobind-abi3-mlir.lib') $objs
Write-ProbeResult ('fresh-leaf-real-objects (attributes {0})' -f [IO.File]::GetAttributes($leafA)) $fresh

# CANDIDATE FIX, REAL OBJECTS: the same layout where the directory is a junction to a container-local directory.
$junctionParent = New-ProbeDirectory $work 'ab-junction\compiler\bindings\python\iree\compiler'
$junctionTarget = New-ProbeDirectory $local 'junction-target\_mlir_libs'
$junctionPath = Join-Path $junctionParent '_mlir_libs'
try {
    $null = New-Item -ItemType Junction -Path $junctionPath -Target $junctionTarget -ErrorAction Stop
    Write-Host '[ OK ] junction-created'
    $jRel = "implib-probe-$Nonce\ab-junction\$libsRel"
    $jres = Invoke-ImplibLink $Mount $jRel (Join-Path $junctionPath 'nanobind-abi3-mlir.lib') $objs
    Write-ProbeResult 'junction-real-objects (candidate fix, expected OK)' $jres
    Write-Host ('junction-real-objects: lib present in the container-local target: ' + (Test-Path -LiteralPath (Join-Path $junctionTarget 'nanobind-abi3-mlir.lib')))
} catch {
    Write-Host ("[FAIL] junction-created: {0}" -f $_.Exception.Message)
}

# CONTROL: the probe object linked outside the mount, the directory present.
$caseA = Join-Path $local 'plain-libs'
$null = New-ProbeDirectory $caseA $libsRel
if (New-ProbeObject $caseA) {
    Write-ProbeResult 'plain-libs (control, expected OK)' (Invoke-ImplibLink $caseA $libsRel (Join-Path $caseA $libsRel 'nanobind-abi3-mlir.lib'))
}

# RENAME ALONE: create-then-rename of a fresh file in a fresh mount directory, no linker involved.
$renameDir = $leafA
try {
    $tmp = Join-Path $renameDir 'rename-probe.tmp'
    [IO.File]::WriteAllText($tmp, 'probe')
    [IO.File]::Move($tmp, (Join-Path $renameDir 'rename-probe.lib'))
    Write-Host '[ OK ] mount-libs-rename (no linker): create-then-rename passed'
} catch {
    Write-Host ("[FAIL] mount-libs-rename (no linker): {0} hresult=0x{1:X8}" -f $_.Exception.Message, $_.Exception.HResult)
}

exit 0
