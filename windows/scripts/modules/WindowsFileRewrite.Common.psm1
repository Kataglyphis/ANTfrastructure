#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Rewrites the most scattered regions of a large sparse file in place, or moves it into a new file: see docs/wsl-disk-repair.md

Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'WindowsFreeRoom.Common.psm1')

# Free room beyond a region itself, for whatever else writes to the drive meanwhile.
$script:SpareBytes = 5GB

$script:RegionSource = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using Microsoft.Win32.SafeHandles;

public static class KataFileRegion {
    const int Block = 8 << 20, Page = 4096, MoreData = 234;

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle file, uint code, long[] input, int inputBytes, [Out] long[] output, int outputBytes, out int returned, IntPtr overlapped);

    // Unbuffered: a cached write to a sparse file makes NTFS reserve room for every hole in it.
    public static SafeFileHandle Open(string path, FileMode mode) {
        return File.OpenHandle(path, mode, FileAccess.ReadWrite, FileShare.Read, FileOptions.WriteThrough | (FileOptions)0x20000000);
    }

    static void Control(SafeFileHandle file, uint code, long[] input, string what) {
        int bytes;
        if (!DeviceIoControl(file, code, input, input.Length * 8, null, 0, out bytes, IntPtr.Zero)) throw new IOException("Cannot " + what + ": Windows error " + Marshal.GetLastWin32Error());
    }

    public static void CreateSparse(string path, long size) {
        using (var file = Open(path, FileMode.OpenOrCreate)) {
            Control(file, 0x900C4, new long[0], "make the new file sparse");
            RandomAccess.SetLength(file, size);
        }
    }

    // Offset and length of every range with data, in turn.
    public static long[] AllocatedRanges(SafeFileHandle file, long offset, long length) {
        var found = new List<long>();
        var output = new long[8192];
        long at = offset, end = offset + length;
        while (at < end) {
            int bytes;
            bool all = DeviceIoControl(file, 0x940CF, new[] { at, end - at }, 16, output, output.Length * 8, out bytes, IntPtr.Zero);
            int error = Marshal.GetLastWin32Error();
            if (!all && error != MoreData) throw new IOException("Cannot read the used ranges: Windows error " + error);
            for (int i = 0; i < bytes / 8; i++) found.Add(output[i]);
            if (all || bytes == 0) break;
            at = output[bytes / 8 - 2] + output[bytes / 8 - 1];
        }
        return found.ToArray();
    }

    // How many entries, data and holes alike, NTFS keeps for each region; the lines are fsutil's, whose first number is the start.
    public static long[] CountEntries(string[] lines, long size, long regionBytes, long clusterBytes) {
        var count = new long[(size + regionBytes - 1) / regionBytes];
        foreach (string line in lines) {
            int at = line.IndexOf("0x", StringComparison.Ordinal);
            if (at < 0) continue;
            int end = line.IndexOf(' ', at);
            long region = Convert.ToInt64(line.Substring(at + 2, (end < 0 ? line.Length : end) - at - 2), 16) * clusterBytes / regionBytes;
            if (region < count.Length) count[region]++;
        }
        return count;
    }

    // One call for the whole region: NTFS then drops the list records that lie inside it.
    public static void Release(SafeFileHandle file, long offset, long length) {
        Control(file, 0x980C8, new[] { offset, offset + length }, "free the region");
    }

    // Reads the ranges, writes them to the target when there is one, and returns the digest of what it read.
    public static string Transfer(SafeFileHandle source, long[] from, SafeFileHandle target, long[] to, long[] length) {
        byte[] raw = GC.AllocateUninitializedArray<byte>(Block + Page, true);
        int start = (int)((Page - Marshal.UnsafeAddrOfPinnedArrayElement(raw, 0).ToInt64() % Page) % Page);
        using (var digest = IncrementalHash.CreateHash(HashAlgorithmName.SHA256)) {
            for (int i = 0; i < from.Length; i++) {
                for (long at = 0; at < length[i]; ) {
                    var part = raw.AsSpan(start, (int)Math.Min(Block, length[i] - at));
                    for (int got = 0; got < part.Length; ) {
                        int n = RandomAccess.Read(source, part.Slice(got), from[i] + at + got);
                        if (n <= 0) throw new EndOfStreamException();
                        got += n;
                    }
                    digest.AppendData(part);
                    if (target != null) RandomAccess.Write(target, part, to[i] + at);
                    at += part.Length;
                }
            }
            if (target != null) RandomAccess.FlushToDisk(target);
            return Convert.ToHexString(digest.GetHashAndReset());
        }
    }
}
'@
if (-not ('KataFileRegion' -as [type])) { Add-Type -TypeDefinition $script:RegionSource }

function Get-RewriteRange {
    # Joins ranges with a gap of at most -Gap; the gap is written as the zeros it reads as. Saved is each range's place in the copy.
    param([long[]]$Range, [long]$Gap)
    $offset = [Collections.Generic.List[long]]::new()
    $length = [Collections.Generic.List[long]]::new()
    for ($i = 0; $i -lt $Range.Count; $i += 2) {
        $last = $offset.Count - 1
        if ($last -ge 0 -and $Range[$i] - ($offset[$last] + $length[$last]) -le $Gap) { $length[$last] = $Range[$i] + $Range[$i + 1] - $offset[$last]; continue }
        $offset.Add($Range[$i])
        $length.Add($Range[$i + 1])
    }
    $bytes = 0L
    $saved = [long[]]@(foreach ($one in $length) { $bytes; $bytes += $one })
    return [pscustomobject]@{ Offset = $offset.ToArray(); Length = $length.ToArray(); Saved = $saved; Bytes = $bytes }
}

function Clear-FileRange {
    # Gives the room of these ranges back to the drive and returns how many bytes they held; they read as zeros afterwards.
    param([string]$Path, [object[]]$Range)
    $file = [KataFileRegion]::Open($Path, 'Open')
    try {
        $held = 0L
        foreach ($one in $Range) {
            $used = [KataFileRegion]::AllocatedRanges($file, $one.Offset, $one.Length)
            if ($used.Count -eq 0) { continue }
            for ($i = 1; $i -lt $used.Count; $i += 2) { $held += $used[$i] }
            [KataFileRegion]::Release($file, $one.Offset, $one.Length)
        }
        return $held
    } finally { $file.Dispose() }
}

function Get-FilePieceLine {
    param([string]$Path)
    $lines = @(& fsutil.exe file queryextents $Path 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "fsutil cannot read the pieces of ${Path}: $($lines -join ' ')" }
    return @($lines -match 'VCN')
}

function Get-FileRegionPlan {
    # The regions of the file, the one with the most entries first.
    param([string]$Path, [long]$RegionBytes)
    $size = (Get-Item -LiteralPath $Path).Length
    $entries = [KataFileRegion]::CountEntries((Get-FilePieceLine -Path $Path), $size, $RegionBytes, (Get-Volume -FilePath $Path).AllocationUnitSize)
    $plan = for ($i = 0; $i -lt $entries.Length; $i++) {
        [pscustomobject]@{ Offset = $i * $RegionBytes; Length = [math]::Min($RegionBytes, $size - $i * $RegionBytes); Entries = $entries[$i] }
    }
    return @($plan | Sort-Object Entries -Descending)
}

function Test-RegionDigest {
    # Whether the ranges, starting at -At, read back with this digest.
    param($File, [long[]]$At, [long[]]$Length, [string]$Digest)
    return [KataFileRegion]::Transfer($File, $At, $null, $null, $Length) -ceq $Digest
}

function Get-RegionRange {
    param($File, [long]$Offset, [long]$Length)
    return (Get-RewriteRange -Range ([KataFileRegion]::AllocatedRanges($File, $Offset, $Length)) -Gap 1MB)
}

function Copy-ProvenRegion {
    # Copies the ranges, reads the copy back, and returns the digest both share.
    param($Source, $Target, $Range, [long[]]$At)
    $digest = [KataFileRegion]::Transfer($Source, $Range.Offset, $Target, $At, $Range.Length)
    if (-not (Test-RegionDigest $Target $At $Range.Length $digest)) { throw 'The copy of a region differs from the file. The file still holds it.' }
    return $digest
}

function Write-RegionNote {
    # The note counts only once it is whole on the drive, so it gets its name last.
    param([string]$File, [hashtable]$Note)
    $stream = [IO.FileStream]::new("$File.new", 'Create', 'Write', 'None', 4096, [IO.FileOptions]::WriteThrough)
    try {
        $stream.Write([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $Note -Depth 4 -Compress)))
        $stream.Flush($true)
    } finally { $stream.Dispose() }
    [IO.File]::Move("$File.new", $File, $true)
}

function Assert-RegionRoom {
    param([string]$Path, [long]$Bytes)
    $free = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).AvailableFreeSpace
    if ($free -lt $Bytes + $script:SpareBytes) { throw "Too little room for the copy of a region: $([math]::Round($free / 1GB)) GB free. Nothing was changed." }
}

function Save-FileRegion {
    # Copies one region, proves the copy, and only then writes the note that lets a rewrite go on after a crash.
    param([string]$Path, [long]$Offset, [long]$Length)
    $source = [KataFileRegion]::Open($Path, 'Open')
    try {
        $range = Get-RegionRange $source $Offset $Length
        if ($range.Bytes -eq 0) { return $false }
        Assert-RegionRoom -Path $Path -Bytes $range.Bytes
        $target = [KataFileRegion]::Open("$Path.region", 'Create')
        try { $digest = Copy-ProvenRegion -Source $source -Target $target -Range $range -At $range.Saved } finally { $target.Dispose() }
        Write-RegionNote -File "$Path.region.json" -Note @{ Size = [IO.RandomAccess]::GetLength($source); Offset = $Offset; Length = $Length; Digest = $digest; Range = $range }
    } finally { $source.Dispose() }
    return $true
}

function Test-FileRegionOpen {
    param([string]$Path)
    return (Test-Path -LiteralPath "$Path.region.json")
}

function Use-FilePair {
    param([string]$Path, [string]$Other, [scriptblock]$Body)
    $handles = @([KataFileRegion]::Open($Path, 'Open'))
    try {
        $handles += [KataFileRegion]::Open($Other, 'Open')
        & $Body $handles[0] $handles[1]
    } finally { foreach ($handle in $handles) { $handle.Dispose() } }
}

function Write-SavedRegion {
    # Frees the region in one piece and writes it back in one go.
    param($Disk, $Copy, $Note, $Reserve)
    [long[]]$offset, [long[]]$length, [long[]]$saved = $Note.Range.Offset, $Note.Range.Length, $Note.Range.Saved
    if ([IO.RandomAccess]::GetLength($Disk) -ne $Note.Size) { throw 'The note of the open region belongs to another file. Nothing was changed.' }
    if (-not (Test-RegionDigest $Copy $saved $length $Note.Digest)) { throw 'The copy of the open region is damaged. Nothing was changed: keep both files and restore a backup.' }
    [KataFileRegion]::Release($Disk, $Note.Offset, $Note.Length)
    # The freed room is as scattered as the region was, so it is held back too.
    if ($Reserve) { Open-FreeRoom -Reserve $Reserve -Bytes ($Note.Range.Bytes + $script:SpareBytes) }
    $null = [KataFileRegion]::Transfer($Copy, $saved, $Disk, $offset, $length)
    if (-not (Test-RegionDigest $Disk $offset $length $Note.Digest)) { throw 'The rewritten region reads back wrong. Its copy is still there: run this again.' }
}

function Restore-FileRegion {
    # Writes an open region back; its copy goes only after the file read back the same.
    param([string]$Path, $Reserve)
    if (-not (Test-FileRegionOpen -Path $Path)) { return }
    Use-FilePair -Path $Path -Other "$Path.region" -Body {
        param($disk, $copy)
        Write-SavedRegion $disk $copy (Get-Content -LiteralPath "$Path.region.json" -Raw | ConvertFrom-Json) $Reserve
    }
    foreach ($done in 'region.json', 'region') { [IO.File]::Delete("$Path.$done") }
}

function Restore-FileRegionPatiently {
    # A full piece list refuses the write-back; each try frees the region again and finds other room.
    param([string]$Path, $Reserve, [int]$Tries = 3)
    for ($i = 1; ; $i++) {
        try { Restore-FileRegion -Path $Path -Reserve $Reserve; return } catch [IO.IOException] {
            if ($i -ge $Tries) { throw }
            Write-Host "Writing the region back failed, trying again: $($_.Exception.Message)"
        }
    }
}

function Invoke-FileRewrite {
    # Rewrites regions, the most scattered one first, until -Enough says so or the time is up.
    param([string]$Path, [long]$RegionBytes = 10GB, [scriptblock]$Enough, [datetime]$Deadline, [long]$KeepBytes = 4GB)
    $reserve = New-FreeRoomReserve -Path "$Path.room" -KeepBytes $KeepBytes
    try {
        Restore-FileRegionPatiently -Path $Path -Reserve $reserve
        foreach ($region in Get-FileRegionPlan -Path $Path -RegionBytes $RegionBytes) {
            if ((& $Enough) -or (Get-Date) -ge $Deadline) { return }
            Open-FreeRoom -Reserve $reserve -Bytes ($region.Length + $script:SpareBytes)
            if (Save-FileRegion -Path $Path -Offset $region.Offset -Length $region.Length) { Restore-FileRegionPatiently -Path $Path -Reserve $reserve }
        }
    } finally { Remove-FreeRoomReserve -Path $reserve.Path }
}

function Test-FileMoveOpen {
    param([string]$Path)
    return (Test-Path -LiteralPath "$Path.fresh.json")
}

function Test-FileDrained {
    param([string]$Path)
    $file = [KataFileRegion]::Open($Path, 'Open')
    try {
        # A write still in the cache has no room on the disk yet, so the file would look empty.
        [IO.RandomAccess]::FlushToDisk($file)
        return ([KataFileRegion]::AllocatedRanges($file, 0, [IO.RandomAccess]::GetLength($file)).Count -eq 0)
    } finally { $file.Dispose() }
}

function Open-FileMove {
    # Starts a move, or finds the one that was cut short; returns how many bytes of it are done.
    param([string]$Path, [long]$Size)
    $there = Test-Path -LiteralPath "$Path.fresh"
    if (-not (Test-FileMoveOpen -Path $Path)) {
        # Without the note nobody knows which of the two files holds a region.
        if ($there) { throw "$Path.fresh has no note beside it. Nothing was changed." }
        Write-RegionNote -File "$Path.fresh.json" -Note @{ Size = $Size; Done = 0 }
    }
    $note = Get-Content -LiteralPath "$Path.fresh.json" -Raw | ConvertFrom-Json
    if ($note.Size -ne $Size) { throw 'The note of the move belongs to another file. Nothing was changed.' }
    if ($note.Done -eq 0) { [KataFileRegion]::CreateSparse("$Path.fresh", $Size) }
    elseif (-not $there -and ($note.Done -ne $Size -or (Test-FileDrained -Path $Path))) { throw "$Path.fresh is gone, and it held $($note.Done) bytes. Nothing was changed." }
    return [long]$note.Done
}

function Move-FileRegion {
    # Frees a region in the old file only after the new one read back the same and the note says so.
    param([string]$Path, $Old, $New, [long]$Size, [long]$Offset, [long]$Length, $Reserve)
    $range = Get-RegionRange $Old $Offset $Length
    if ($range.Bytes) {
        Open-FreeRoom -Reserve $Reserve -Bytes ($range.Bytes + $script:SpareBytes)
        Assert-RegionRoom -Path $Path -Bytes $range.Bytes
        $null = Copy-ProvenRegion -Source $Old -Target $New -Range $range -At $range.Offset
    }
    Write-RegionNote -File "$Path.fresh.json" -Note @{ Size = $Size; Done = $Offset + $Length }
    [KataFileRegion]::Release($Old, $Offset, $Length)
}

function Complete-FileMove {
    # The new file takes the name and the access rights of the old one in one step.
    param([string]$Path)
    if (Test-Path -LiteralPath "$Path.fresh") {
        if (-not (Test-FileDrained -Path $Path)) { throw 'The old file still holds data. Nothing was deleted: run this again.' }
        Set-Acl -LiteralPath "$Path.fresh" -AclObject (Get-Acl -LiteralPath $Path)
        [IO.File]::Move("$Path.fresh", $Path, $true)
    }
    [IO.File]::Delete("$Path.fresh.json")
}

function Move-FileToFresh {
    # Moves a file region by region into a new one, whose piece list starts empty; after a crash it goes on where it stopped.
    param([string]$Path, [long]$RegionBytes = 10GB, [long]$KeepBytes = 4GB)
    $size = (Get-Item -LiteralPath $Path).Length
    $done = Open-FileMove -Path $Path -Size $size
    # Without the new file the move is through already, and the old name holds the only copy.
    if (Test-Path -LiteralPath "$Path.fresh") {
        $reserve = New-FreeRoomReserve -Path "$Path.room" -KeepBytes $KeepBytes
        try {
            Use-FilePair -Path $Path -Other "$Path.fresh" -Body {
                param($old, $new)
                if ($done) { [KataFileRegion]::Release($old, 0, $done) }
                for ($at = $done; $at -lt $size; $at += $RegionBytes) {
                    $length = [math]::Min($RegionBytes, $size - $at)
                    Move-FileRegion -Path $Path -Old $old -New $new -Size $size -Offset $at -Length $length -Reserve $reserve
                    Write-Host ('{0:HH:mm:ss} {1:N0} of {2:N0} GB moved' -f (Get-Date), (($at + $length) / 1GB), ($size / 1GB))
                }
            }
        } finally { Remove-FreeRoomReserve -Path $reserve.Path }
    }
    Complete-FileMove -Path $Path
}

Export-ModuleMember -Function Move-FileToFresh, Test-FileMoveOpen, Get-RewriteRange, Clear-FileRange, Get-FilePieceLine, Get-FileRegionPlan, Save-FileRegion, Test-FileRegionOpen, Restore-FileRegion, Invoke-FileRewrite
