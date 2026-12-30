#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:imageDiskScript = 'windows/scripts/host/New-WslImageDisk.ps1'

Describe 'New-WslImageDisk on a real disk file' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:imageDiskScript -FunctionName @('Assert-PlainVhdxPath', 'Get-ImageDiskRoom', 'Import-ImageDiskNative', 'New-DynamicVhdx', 'Get-VhdxVirtualByte', 'Invoke-ImageDiskGrowth'))

    It 'creates 20 GB, enlarges to 30 GB, and leaves a file alone that somebody holds' {
        $disk = Join-Path ([IO.Path]::GetTempPath()) "image-disk-$PID.vhdx"
        try {
            New-DynamicVhdx -Path $disk -Bytes 20GB
            Assert-Equal 20GB (Get-VhdxVirtualByte -Path $disk)
            $holder = [IO.File]::Open($disk, 'Open', 'ReadWrite', 'None')
            try { Assert-Throws { Invoke-ImageDiskGrowth -Path $disk -SizeGB 30 -Apply $true -FreeBytes 1TB } -MessagePattern 'WSL still uses the disk' }
            finally { $holder.Dispose() }
            Invoke-ImageDiskGrowth -Path $disk -SizeGB 30 -Apply $true -FreeBytes 1TB
            Assert-Equal 30GB (Get-VhdxVirtualByte -Path $disk)
        } finally { Remove-Item -LiteralPath $disk -ErrorAction SilentlyContinue }
    }
}
