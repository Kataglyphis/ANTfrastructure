#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:imageDiskScript = 'windows/scripts/host/New-WslImageDisk.ps1'

Describe 'New-WslImageDisk creates one new file and nothing else' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:imageDiskScript -FunctionName @('Assert-ImageDiskPath', 'Get-ImageDiskRoom', 'Get-InstallCommand', 'Invoke-ImageDisk'))
    # The tests also run on Linux, where a C: path has no drive.
    function Test-Path { param($LiteralPath) $LiteralPath -like '*taken*' }
    function Split-Path { param($Path, [switch]$Parent) $null = $Parent; $Path -replace '\\[^\\]+$', '' }
    function New-Item { param($ItemType, $Path, [switch]$Force) $null = $ItemType, $Force; $script:folders += $Path }

    It 'refuses a path that is no plain local vhdx' {
        foreach ($path in '\\server\share\a.vhdx', 'C:\a.vhd', 'C:\a\..\b.vhdx', 'C:\a"b.vhdx', 'images.vhdx') {
            Assert-Throws { Assert-ImageDiskPath -Path $path } -MessagePattern 'Not a plain local'
        }
        Assert-ImageDiskPath -Path 'C:\disks\images.vhdx'
    }

    It 'never touches a file that exists' {
        Assert-Throws { Assert-ImageDiskPath -Path 'C:\disks\taken.vhdx' } -MessagePattern 'exists already'
    }

    It 'warns when the drive cannot hold a full disk' {
        Assert-True ((Get-ImageDiskRoom -FreeBytes (147.9 * 1GB) -SizeGB 220) -like 'WARNING: the drive has 147 GB*')
        Assert-True ((Get-ImageDiskRoom -FreeBytes 220GB -SizeGB 220) -like 'The drive has 220 GB free*')
    }

    It 'creates only with -Apply, and with the asked size' {
        $script:folders = @()
        $script:created = @()
        $create = { param($File, $Bytes) $script:created += "$File $Bytes" }
        Invoke-ImageDisk -Path 'C:\disks\images.vhdx' -SizeGB 20 -Apply $false -FreeBytes 1TB -Create $create
        Assert-Equal 0 ($script:created.Count + $script:folders.Count)
        Invoke-ImageDisk -Path 'C:\disks\images.vhdx' -SizeGB 20 -Apply $true -FreeBytes 1TB -Create $create
        Assert-Equal 'C:\disks\images.vhdx 21474836480' ($script:created -join ',')
        Assert-Equal 'C:\disks' ($script:folders -join ',')
    }

    It 'names the same size and path for the distro side' {
        Assert-Equal "sudo bash linux/host-config/image-disk.sh install --vhdx 'C:\d\i.vhdx' --size-gb 20" (Get-InstallCommand -Path 'C:\d\i.vhdx' -SizeGB 20)
    }
}
