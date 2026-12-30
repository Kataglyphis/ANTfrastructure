#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Finds and clears stale offsets in a VHDX block table: see docs/wsl-disk-repair.md

Set-StrictMode -Version Latest

$script:Megabyte = 1048576L
$script:BatRegion = [guid]'2dc27766-f623-4200-9d64-115e9bfd4a08'
$script:MetadataRegion = [guid]'8b7ca206-4790-4b9a-b8fe-575f050f886e'

function Read-VhdxByte {
    param([IO.FileStream]$Stream, [long]$Offset, [int]$Count)
    $buffer = [byte[]]::new($Count)
    $null = $Stream.Seek($Offset, 'Begin')
    $Stream.ReadExactly($buffer, 0, $Count)
    return , $buffer
}

function Test-VhdxSignature {
    param([byte[]]$Bytes, [string]$Signature)
    return [Text.Encoding]::ASCII.GetString($Bytes, 0, $Signature.Length) -ceq $Signature
}

function Write-VhdxEntry {
    # Unbuffered, a whole page at a time: a cached write to a sparse file makes NTFS reserve room for every hole in it.
    param([string]$Path, [long]$Offset, [uint64]$Value)
    $page = 4096
    $noBuffering = [IO.FileOptions]0x20000000
    $stream = [IO.FileStream]::new($Path, 'Open', 'ReadWrite', 'None', 0, [IO.FileOptions]::WriteThrough -bor $noBuffering)
    try {
        $buffer = [GC]::AllocateArray[byte](2 * $page, $true)
        $address = [Runtime.InteropServices.Marshal]::UnsafeAddrOfPinnedArrayElement($buffer, 0).ToInt64()
        $start = [int](($page - $address % $page) % $page)
        $within = [int]($Offset % $page)
        $null = $stream.Seek($Offset - $within, 'Begin')
        if ($stream.Read($buffer, $start, $page) -ne $page) { throw "Cannot read the block table at $Offset." }
        [BitConverter]::GetBytes($Value).CopyTo($buffer, $start + $within)
        $null = $stream.Seek($Offset - $within, 'Begin')
        $stream.Write($buffer, $start, $page)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
}

function Get-VhdxLayout {
    param([IO.FileStream]$Stream)
    if (-not (Test-VhdxSignature (Read-VhdxByte $Stream 0 8) 'vhdxfile')) { throw 'Not a VHDX file.' }
    $active = @(0x10000, 0x20000 | ForEach-Object { , (Read-VhdxByte $Stream $_ 4096) } |
            Where-Object { Test-VhdxSignature $_ 'head' } |
            Sort-Object { [BitConverter]::ToUInt64($_, 8) } -Descending)
    if ($active.Count -eq 0) { throw 'No readable VHDX header.' }
    # A pending log would be replayed over the table on the next open.
    if ([guid]::new([byte[]]$active[0][48..63]) -ne [guid]::Empty) { throw 'The VHDX was not closed cleanly: its log is pending.' }
    $table = Read-VhdxByte $Stream 0x30000 65536
    if (-not (Test-VhdxSignature $table 'regi')) { throw 'No readable VHDX region table.' }
    $layout = @{}
    for ($i = 0; $i -lt [BitConverter]::ToUInt32($table, 8); $i++) {
        $at = 16 + 32 * $i
        $layout[[guid]::new([byte[]]$table[$at..($at + 15)])] = @{ Offset = [BitConverter]::ToInt64($table, $at + 16); Length = [BitConverter]::ToInt32($table, $at + 24) }
    }
    foreach ($region in $script:BatRegion, $script:MetadataRegion) { if (-not $layout.ContainsKey($region)) { throw "The VHDX has no region $region." } }
    $bat = $layout[$script:BatRegion]
    $end = ($layout.Values | ForEach-Object { $_.Offset + $_.Length } | Measure-Object -Maximum).Maximum
    return [pscustomobject]@{ BatOffset = $bat.Offset; BatLength = $bat.Length; MetadataEnd = [long]$end }
}

function ConvertTo-VhdxEntry {
    param([byte[]]$Table)
    $entries = [uint64[]]::new([int]($Table.Length / 8))
    [Buffer]::BlockCopy($Table, 0, $entries, 0, $Table.Length)
    return , $entries
}

function Get-VhdxStaleEntry {
    # Entries without data (any state but 6 and 7) whose file offset another entry names too.
    param([byte[]]$Table)
    $first = [Collections.Generic.Dictionary[long, int]]::new()
    $groups = @{}
    $entries = ConvertTo-VhdxEntry $Table
    for ($i = 0; $i -lt $entries.Length; $i++) {
        $offset = [long]($entries[$i] -shr 20)
        # Offset 0 names no block at all.
        if ($offset -eq 0 -or $first.TryAdd($offset, $i)) { continue }
        if (-not $groups.ContainsKey($offset)) { $groups[$offset] = [Collections.Generic.List[int]]@($first[$offset]) }
        $groups[$offset].Add($i)
    }
    foreach ($offset in $groups.Keys) {
        $live = @($groups[$offset] | Where-Object { ($entries[$_] -band 7) -ge 6 })
        if ($live.Count -gt 1) { throw "Two blocks with data share file offset $($offset * $script:Megabyte): this needs a backup, not this repair." }
        $groups[$offset] | Where-Object { ($entries[$_] -band 7) -lt 6 } | ForEach-Object {
            [pscustomobject]@{ Index = $_; State = [int]($entries[$_] -band 7); FileOffset = $offset * $script:Megabyte }
        }
    }
}

function Get-VhdxFreedRange {
    # File ranges of blocks the guest freed, joined; a range that a block with data names too is never among them.
    param([string]$Path)
    $stream = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $layout = Get-VhdxLayout $stream
        $entries = ConvertTo-VhdxEntry (Read-VhdxByte $stream $layout.BatOffset $layout.BatLength)
    } finally { $stream.Dispose() }
    $live = [Collections.Generic.HashSet[long]]::new()
    $freed = [Collections.Generic.SortedSet[long]]::new()
    foreach ($entry in $entries) {
        $offset = [long]($entry -shr 20)
        if ($offset * $script:Megabyte -lt $layout.MetadataEnd) { continue }
        if (($entry -band 7) -ge 6) { $null = $live.Add($offset) } else { $null = $freed.Add($offset) }
    }
    $freed.ExceptWith($live)
    $ranges = [Collections.Generic.List[object]]::new()
    $range = $null
    foreach ($offset in $freed) {
        $at = $offset * $script:Megabyte
        if ($range -and $range.Offset + $range.Length -eq $at) { $range.Length += $script:Megabyte; continue }
        $range = [pscustomobject]@{ Offset = $at; Length = $script:Megabyte }
        $ranges.Add($range)
    }
    return $ranges
}

function Read-VhdxState {
    # The stale entries, where the table starts, and with -WithHead every byte before the first data block.
    param([string]$Path, [IO.FileShare]$Share, [switch]$WithHead)
    $stream = [IO.File]::Open($Path, 'Open', 'Read', $Share)
    try {
        $layout = Get-VhdxLayout $stream
        $stale = @(Get-VhdxStaleEntry (Read-VhdxByte $stream $layout.BatOffset $layout.BatLength))
        $head = if ($WithHead) { Read-VhdxByte $stream 0 ([int]$layout.MetadataEnd) }
    } finally { $stream.Dispose() }
    return [pscustomobject]@{ Stale = $stale; BatOffset = $layout.BatOffset; Head = $head }
}

function Repair-VhdxBlockTable {
    # Clears the offset of every stale entry, keeps its state, and saves everything before the first data block.
    param([string]$Path, [string]$BackupPath)
    $state = Read-VhdxState -Path $Path -Share None -WithHead
    if ($state.Stale.Count -eq 0) { return $state.Stale }
    if (Test-Path -LiteralPath $BackupPath) { throw "The backup exists already: $BackupPath" }
    [IO.File]::WriteAllBytes($BackupPath, $state.Head)
    foreach ($entry in $state.Stale) { Write-VhdxEntry -Path $Path -Offset ($state.BatOffset + 8L * $entry.Index) -Value $entry.State }
    if (@(Get-VhdxBlockTableFault -Path $Path).Count -ne 0) { throw 'The block table still holds stale entries.' }
    return $state.Stale
}

function Get-VhdxBlockTableFault {
    param([string]$Path)
    return (Read-VhdxState -Path $Path -Share ReadWrite).Stale
}

Export-ModuleMember -Function Get-VhdxLayout, Get-VhdxStaleEntry, Get-VhdxFreedRange, Repair-VhdxBlockTable, Get-VhdxBlockTableFault
