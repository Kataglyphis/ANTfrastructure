#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# mutation-gate: runs on the Windows lane

Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsFreeRoom.Common.psm1') -Force

if ($IsWindows) {
    Describe 'WindowsFreeRoom holds scattered room back' {
        $script:room = Join-Path ([IO.Path]::GetTempPath()) "free-room-$PID"
        # The drive is played: 10 files of 64 KB fit above what is kept, and a held file takes its share.
        & (Get-Module WindowsFreeRoom.Common) {
            $script:drive = 740KB
            function script:Get-FreeRoomByte {
                param($Path)
                $held = if ([IO.Directory]::Exists($Path)) { [IO.Directory]::GetFiles($Path).Count } else { 0 }
                return $script:drive - $held * 64KB
            }
        }

        It 'reserves all but what is kept, then gives back the least scattered files only' {
            $reserve = New-FreeRoomReserve -Path $script:room -KeepBytes 100KB -FileBytes 64KB
            Open-FreeRoom -Reserve $reserve -Bytes 0
            Assert-Equal 10 @([IO.Directory]::GetFiles($script:room)).Count
            Assert-Equal 10 $reserve.Files.Count
            Assert-True (@($reserve.Files | Where-Object Pieces -LT 1).Count -eq 0) 'every file lies in at least one piece'
            for ($i = 0; $i -lt 10; $i++) { $reserve.Files[$i].Pieces = 10 - $i }
            $best = @($reserve.Files[7..9].Name)
            Open-FreeRoom -Reserve $reserve -Bytes 292KB
            Assert-Equal 7 $reserve.Files.Count
            Assert-Equal 0 @($best | Where-Object { Test-Path -LiteralPath $_ }).Count 'the three files with the fewest pieces went'
        }

        It 'starts without what a killed run left behind, and removes everything' {
            [IO.File]::WriteAllText((Join-Path $script:room 'left'), 'x')
            $reserve = New-FreeRoomReserve -Path $script:room -KeepBytes 740KB -FileBytes 64KB
            Assert-Equal 0 @([IO.Directory]::GetFiles($script:room)).Count
            Open-FreeRoom -Reserve $reserve -Bytes 9GB
            Assert-Equal 0 $reserve.Files.Count 'a short drive gives what it has'
            Remove-FreeRoomReserve -Path $script:room
            Assert-True (-not (Test-Path -LiteralPath $script:room))
        }

        It 'uses larger files on a drive with much room' {
            & (Get-Module WindowsFreeRoom.Common) { $script:drive = 40000 * 64KB }
            Assert-Equal 128KB (New-FreeRoomReserve -Path $script:room -FileBytes 64KB).FileBytes
            Remove-FreeRoomReserve -Path $script:room
        }
    }
}
