#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsVhdxTable.Common.psm1') -Force

$script:vhdxRoot = Join-Path ([IO.Path]::GetTempPath()) "vhdx-table-$PID"
$null = New-Item -ItemType Directory -Force $script:vhdxRoot

function New-TestVhdx {
    # The smallest file the reader accepts: header pair, region table, a one-page block table.
    param([string]$Name, [uint64[]]$Entry, [switch]$PendingLog)
    $bytes = [byte[]]::new(0x300000 + 65536)
    $put = { param($at, $data) $data.CopyTo($bytes, $at) }
    & $put 0 ([Text.Encoding]::ASCII.GetBytes('vhdxfile'))
    foreach ($copy in @{ At = 0x10000; Sequence = 4 }, @{ At = 0x20000; Sequence = 5 }) {
        & $put $copy.At ([Text.Encoding]::ASCII.GetBytes('head'))
        & $put ($copy.At + 8) ([BitConverter]::GetBytes([uint64]$copy.Sequence))
    }
    if ($PendingLog) { & $put (0x20000 + 48) ([guid]::NewGuid().ToByteArray()) }
    & $put 0x30000 ([Text.Encoding]::ASCII.GetBytes('regi'))
    & $put (0x30000 + 8) ([BitConverter]::GetBytes([uint32]2))
    $regions = @{ Id = '2dc27766-f623-4200-9d64-115e9bfd4a08'; Offset = 0x300000L; Length = 65536 },
    @{ Id = '8b7ca206-4790-4b9a-b8fe-575f050f886e'; Offset = 0x200000L; Length = 0x100000 }
    for ($i = 0; $i -lt 2; $i++) {
        $at = 0x30000 + 16 + 32 * $i
        & $put $at ([guid]$regions[$i].Id).ToByteArray()
        & $put ($at + 16) ([BitConverter]::GetBytes([long]$regions[$i].Offset))
        & $put ($at + 24) ([BitConverter]::GetBytes([int]$regions[$i].Length))
    }
    for ($i = 0; $i -lt $Entry.Length; $i++) { & $put (0x300000 + 8 * $i) ([BitConverter]::GetBytes($Entry[$i])) }
    $path = Join-Path $script:vhdxRoot $Name
    [IO.File]::WriteAllBytes($path, $bytes)
    return $path
}

Describe 'WindowsVhdxTable clears only offsets of blocks without data' {
    It 'clears the unmapped twin of a block with data and keeps its state' {
        $path = New-TestVhdx -Name 'twin.vhdx' -Entry @(0x500006, 0x600006, 0x500003, 0x700003, 0x3, 0x3, 0)
        $before = [IO.File]::ReadAllBytes($path)
        $backup = "$path.table"
        Assert-Equal 1 @(Repair-VhdxBlockTable -Path $path -BackupPath $backup).Count
        $after = [IO.File]::ReadAllBytes($path)
        $changed = @(0..($before.Length - 1) | Where-Object { $before[$_] -ne $after[$_] })
        Assert-Equal "$(0x300000 + 16 + 2)" ($changed -join ',')
        Assert-Equal 3 ([BitConverter]::ToUInt64($after, 0x300000 + 16))
        Assert-Equal 0 @(Get-VhdxBlockTableFault -Path $path).Count
        Assert-True ([Linq.Enumerable]::SequenceEqual([byte[]]$before[0..0x30FFFF], [IO.File]::ReadAllBytes($backup))) 'the backup holds the untouched head'
    }

    It 'clears both when neither block has data' {
        $path = New-TestVhdx -Name 'both.vhdx' -Entry @(0x500003, 0x600006, 0x500003)
        Assert-Equal '0,2' ((Get-VhdxBlockTableFault -Path $path).Index -join ',')
    }

    It 'leaves a sound table alone and writes no backup' {
        $path = New-TestVhdx -Name 'sound.vhdx' -Entry @(0x500006, 0x600003, 0x3, 0x3)
        Assert-Equal 0 @(Repair-VhdxBlockTable -Path $path -BackupPath "$path.table").Count
        Assert-True (-not (Test-Path "$path.table"))
    }

    It 'refuses two blocks with data in one place, a pending log and an existing backup' {
        $path = New-TestVhdx -Name 'live.vhdx' -Entry @(0x500006, 0x500006)
        Assert-Throws { Repair-VhdxBlockTable -Path $path -BackupPath "$path.table" } -MessagePattern 'needs a backup'
        $path = New-TestVhdx -Name 'log.vhdx' -Entry @(0x500006, 0x500003) -PendingLog
        Assert-Throws { Repair-VhdxBlockTable -Path $path -BackupPath "$path.table" } -MessagePattern 'log is pending'
        $path = New-TestVhdx -Name 'kept.vhdx' -Entry @(0x500006, 0x500003)
        [IO.File]::WriteAllText("$path.table", 'older')
        Assert-Throws { Repair-VhdxBlockTable -Path $path -BackupPath "$path.table" } -MessagePattern 'exists already'
        Assert-Equal 1 @(Get-VhdxBlockTableFault -Path $path).Count
    }
}

Describe 'WindowsVhdxTable names the room of freed blocks' {
    It 'joins neighbours and leaves out live, shared, offset-less and header blocks' {
        $path = New-TestVhdx -Name 'freed.vhdx' -Entry @(0x900003, 0x800003, 0xA00002, 0xC00006, 0xC00003, 0xE00003, 0x3, 0x100003, 0xD00007)
        Assert-Equal '8:3,14:1' ((Get-VhdxFreedRange -Path $path | ForEach-Object { "$($_.Offset / 1MB):$($_.Length / 1MB)" }) -join ',')
    }

    It 'finds nothing in a table without freed blocks' {
        Assert-Equal 0 @(Get-VhdxFreedRange -Path (New-TestVhdx -Name 'full.vhdx' -Entry @(0x500006, 0x600006))).Count
    }
}

[IO.Directory]::Delete($script:vhdxRoot, $true)
