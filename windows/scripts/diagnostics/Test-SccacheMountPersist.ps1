#requires -Version 7.0
<#
.SYNOPSIS
    Replays sccache's object write (temp file, then rename over the output) on the IREE cache mount, per directory kind.
.DESCRIPTION
    sccache writes a cache hit through tempfile: CreateFileW with FILE_ATTRIBUTE_TEMPORARY and FILE_SHARE_DELETE in the
    output's directory, then SetFileAttributesW and MoveFileExW(REPLACE_EXISTING) with the handle still open. The probe
    runs that sequence, and the variants without the attribute or with the handle closed, in: the failed run's directories
    still on the mount, fresh nested directories on the mount (direct and through a junction from scratch), and scratch.
    Each line names the case and the Win32 error of the first failing call. Not covered: ninja and sccache themselves.
.PARAMETER Nonce
    Set by Invoke-DiagnosticProbe.ps1 to bust the layer cache; it also names the probe's own directories.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Nonce,
    [string]$Mount = 'C:\iree-build',
    [int]$FreshDirs = 200
)

$ErrorActionPreference = 'Stop'
$payload = [byte[]]::new(65536)

# One sccache-shaped write; returns '' on success or '<step>:<win32 error>'.
function Invoke-PersistWrite {
    param([string]$Dir, [string]$Name, [bool]$Temporary = $true, [bool]$KeepOpen = $true)
    $tmp = Join-Path $Dir ('.tmp' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    $step = 'create'
    $stream = $null
    try {
        $stream = [IO.FileStream]::new($tmp, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
        if ($Temporary) { $step = 'temp-attr'; [IO.File]::SetAttributes($tmp, [IO.FileAttributes]::Temporary) }
        $step = 'write'; $stream.Write($payload, 0, $payload.Length); $stream.Flush($true)
        if (-not $KeepOpen) { $stream.Dispose() }
        $step = 'attr'; [IO.File]::SetAttributes($tmp, [IO.FileAttributes]::Normal)
        # File.Move with overwrite is MoveFileEx(REPLACE_EXISTING), the call tempfile's persist makes.
        $step = 'move'; [IO.File]::Move($tmp, (Join-Path $Dir $Name), $true)
        return ''
    } catch {
        return "${step}:$($_.Exception.InnerException.HResult -band 0xFFFF)"
    } finally { if ($stream) { $stream.Dispose() } }
}

# Runs every variant in each directory and prints one verdict line per case and variant.
function Test-PersistCase {
    param([string]$Case, [string[]]$Dirs)
    $variants = [ordered]@{ 'sccache' = @($true, $true); 'no-temp-attr' = @($false, $true); 'closed' = @($true, $false) }
    foreach ($variant in $variants.Keys) {
        $errors = @{}
        $failed = 0
        foreach ($dir in $Dirs) {
            $result = Invoke-PersistWrite -Dir $dir -Name "probe-$variant.obj" -Temporary $variants[$variant][0] -KeepOpen $variants[$variant][1]
            if ($result) { $failed++; $errors[$result] = 1 + [int]$errors[$result] }
        }
        $detail = ($errors.GetEnumerator() | ForEach-Object { "$($_.Key) x$($_.Value)" }) -join ', '
        $mark = if ($failed) { '[FAIL]' } else { '[ OK ]' }
        Write-Host ("{0} {1} / {2}: {3} of {4} dirs failed {5}" -f $mark, $Case, $variant, $failed, $Dirs.Count, $detail)
    }
}

# Ninja's shape: a chain of fresh directories, each made one level at a time.
function New-NestedDirs {
    param([string]$Root, [int]$Count)
    foreach ($i in 1..$Count) {
        $dir = Join-Path $Root ("t$i\CMakeFiles\obj.dir\sub\arch")
        $null = [IO.Directory]::CreateDirectory($dir)
        $dir
    }
}

$runDirs = @(Get-ChildItem -LiteralPath $Mount -Directory -Force -ErrorAction SilentlyContinue | Where-Object Name -match '^r[0-9a-f]{8}$')
Write-Host ("mount {0}: {1} run dir(s): {2}" -f $Mount, $runDirs.Count, (($runDirs | ForEach-Object Name) -join ', '))
foreach ($run in $runDirs) {
    $arch = Join-Path $run.FullName 'runtime\src\iree\hal\local\elf\CMakeFiles\iree_hal_local_elf_arch.objects.dir\arch'
    if (-not (Test-Path -LiteralPath $arch)) { Write-Host "[info] $($run.Name): no arch dir"; continue }
    $item = Get-Item -LiteralPath $arch -Force
    Write-Host ("[info] {0} arch: attributes {1}, link {2}, entries {3}" -f $run.Name, $item.Attributes, $item.LinkType, @(Get-ChildItem -LiteralPath $arch -Force).Count)
    Test-PersistCase -Case "$($run.Name) failed arch dir" -Dirs @($arch)
    Test-PersistCase -Case "$($run.Name) its objects.dir parent" -Dirs @(Split-Path $arch -Parent)
    $built = @(Get-ChildItem -LiteralPath (Join-Path $run.FullName 'runtime\src\iree') -Recurse -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -ne $arch -and @(Get-ChildItem -LiteralPath $_.FullName -Filter '*.obj' -File -Force).Count -gt 0 } |
            Select-Object -First 50 | ForEach-Object FullName)
    Test-PersistCase -Case "$($run.Name) 50 dirs that built objects" -Dirs $built
}

$fresh = Join-Path $Mount "persist-probe-$Nonce"
Test-PersistCase -Case 'fresh nested dirs on the mount' -Dirs @(New-NestedDirs -Root (Join-Path $fresh 'direct') -Count $FreshDirs)
$junctionTarget = Join-Path $fresh 'junctioned'
$null = New-Item -ItemType Directory -Path $junctionTarget -Force
$scratchRoot = Join-Path 'C:\temp' "persist-probe-$Nonce"
$null = New-Item -ItemType Directory -Path $scratchRoot -Force
$link = Join-Path $scratchRoot 'runtime'
$null = New-Item -ItemType Junction -Path $link -Target $junctionTarget
Test-PersistCase -Case 'fresh nested dirs through a junction' -Dirs @(New-NestedDirs -Root $link -Count $FreshDirs)
Test-PersistCase -Case 'fresh nested dirs in scratch' -Dirs @(New-NestedDirs -Root (Join-Path $scratchRoot 'local') -Count $FreshDirs)

# Every failed IREE dir first got a file from another tool (ml64, flatcc, tblgen) before sccache wrote into it.
$touched = @(New-NestedDirs -Root (Join-Path $link 'touched') -Count 20)
foreach ($dir in $touched) { & cmd.exe /d /c "echo x> `"$dir\pre.obj`"" }
Test-PersistCase -Case 'junctioned dirs another process wrote into' -Dirs $touched
$made = @(foreach ($i in 1..20) { Join-Path $link "made\t$i\arch" })
foreach ($dir in $made) { & cmd.exe /d /c "mkdir `"$dir`"" }
Test-PersistCase -Case 'junctioned dirs another process created' -Dirs $made
$early = @(New-NestedDirs -Root (Join-Path $link 'early') -Count 20)
foreach ($dir in $early) { [IO.File]::WriteAllBytes((Join-Path $dir 'pre.obj'), $payload) }
Test-PersistCase -Case 'junctioned dirs this process wrote into first' -Dirs $early

[IO.Directory]::Delete($link, $false)
Remove-Item -LiteralPath $fresh -Recurse -Force
exit 0
