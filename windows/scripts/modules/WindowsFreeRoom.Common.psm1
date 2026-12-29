#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Holds the scattered free room of a drive in small files, so a large write lands in few pieces: see docs/wsl-disk-repair.md

Set-StrictMode -Version Latest

# At once: each count is one short fsutil, because this Windows refuses the call behind it to other programs.
$script:CountJobs = 24

function Get-FreeRoomByte {
    param([string]$Path)
    return [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).AvailableFreeSpace
}

function Remove-FreeRoomReserve {
    param([string]$Path)
    if ([IO.Directory]::Exists($Path)) { [IO.Directory]::Delete($Path, $true) }
}

function New-FreeRoomReserve {
    # Starts empty; what a killed run left behind goes first.
    param([string]$Path, [long]$KeepBytes = 4GB, [long]$FileBytes = 4MB)
    Remove-FreeRoomReserve -Path $Path
    # A drive with much free room gets larger files, not hundreds of thousands of small ones.
    $FileBytes *= [math]::Max(1, [math]::Ceiling((Get-FreeRoomByte $Path) / $FileBytes / 20000))
    $null = [IO.Directory]::CreateDirectory($Path)
    return [pscustomobject]@{ Path = $Path; KeepBytes = $KeepBytes; FileBytes = $FileBytes; Next = 0; Files = [Collections.Generic.List[object]]::new() }
}

function Get-ReservePiece {
    # In how many pieces each file lies.
    param([string[]]$Name)
    $jobs = $script:CountJobs
    if ($Name.Count -eq 0) { return }
    0..($jobs - 1) | ForEach-Object -ThrottleLimit $jobs -Parallel {
        $all = $using:Name
        for ($i = $_; $i -lt $all.Count; $i += $using:jobs) {
            $lines = @(fsutil.exe file queryextents $all[$i] 2>&1)
            if ($LASTEXITCODE -ne 0) { throw "fsutil cannot read the pieces of $($all[$i]): $($lines -join ' ')" }
            [pscustomobject]@{ Name = $all[$i]; Pieces = @($lines -match 'VCN').Count }
        }
    }
}

function New-ReserveFile {
    # Takes the room without writing into it.
    param([string]$Name, [long]$Bytes)
    $stream = [IO.FileStream]::new($Name, 'CreateNew', 'Write', 'None', 1)
    try { $stream.SetLength($Bytes) } finally { $stream.Dispose() }
}

function Open-FreeRoom {
    # Reserves all free room but -KeepBytes, then gives the least scattered files back until -Bytes are free.
    param($Reserve, [long]$Bytes)
    $count = [int][math]::Max(0L, [math]::Floor(((Get-FreeRoomByte $Reserve.Path) - $Reserve.KeepBytes) / $Reserve.FileBytes))
    $new = @(for ($i = 0; $i -lt $count; $i++) {
            $name = Join-Path $Reserve.Path ($Reserve.Next++)
            New-ReserveFile -Name $name -Bytes $Reserve.FileBytes
            $name
        })
    foreach ($file in Get-ReservePiece -Name $new) { $Reserve.Files.Add($file) }
    $sorted = @($Reserve.Files | Sort-Object Pieces)
    $back = [math]::Min($sorted.Count, [math]::Max(0L, [math]::Ceiling(($Bytes - (Get-FreeRoomByte $Reserve.Path)) / $Reserve.FileBytes)))
    for ($i = 0; $i -lt $back; $i++) { [IO.File]::Delete($sorted[$i].Name) }
    $Reserve.Files.Clear()
    for ($i = $back; $i -lt $sorted.Count; $i++) { $Reserve.Files.Add($sorted[$i]) }
}

Export-ModuleMember -Function New-FreeRoomReserve, Open-FreeRoom, Remove-FreeRoomReserve
