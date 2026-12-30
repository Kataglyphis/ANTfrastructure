#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:imageDiskScript = 'windows/scripts/host/New-WslImageDisk.ps1'

Describe 'New-WslImageDisk creates one new file and nothing else' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:imageDiskScript -FunctionName @('Assert-PlainVhdxPath', 'Assert-ImageDiskPath', 'Get-ImageDiskRoom', 'Get-InstallCommand', 'Invoke-ImageDisk'))

    It 'refuses a path that is no plain local vhdx' {
        foreach ($path in '\\server\share\a.vhdx', 'C:\a.vhd', 'C:\a\..\b.vhdx', 'C:\a"b.vhdx', 'images.vhdx') {
            Assert-Throws { Assert-ImageDiskPath -Path $path } -MessagePattern 'Not a plain local'
        }
        Assert-ImageDiskPath -Path 'C:\disks\images.vhdx'
    }

    It 'never touches a file that exists' {
        Assert-Throws { Assert-ImageDiskPath -Path 'C:\disks\taken.vhdx' -Exists { $true } } -MessagePattern 'exists already'
    }

    It 'warns when the drive cannot hold a full disk' {
        Assert-True ((Get-ImageDiskRoom -FreeBytes (147.9 * 1GB) -SizeGB 220) -like 'WARNING: the drive has 147 GB*')
        Assert-True ((Get-ImageDiskRoom -FreeBytes 220GB -SizeGB 220) -like 'The drive has 220 GB free*')
    }

    It 'creates only with -Apply, and with the asked size' {
        $script:created = @()
        $create = { param($File, $Bytes) $script:created += "$File $Bytes" }
        Invoke-ImageDisk -Path 'C:\disks\images.vhdx' -SizeGB 20 -Apply $false -FreeBytes 1TB -Create $create
        Assert-Equal 0 $script:created.Count
        Invoke-ImageDisk -Path 'C:\disks\images.vhdx' -SizeGB 20 -Apply $true -FreeBytes 1TB -Create $create
        Assert-Equal 'C:\disks\images.vhdx 21474836480' ($script:created -join ',')
    }

    It 'names the same size and path for the distro side' {
        Assert-Equal "sudo bash linux/host-config/image-disk.sh install --vhdx 'C:\d\i.vhdx' --size-gb 20" (Get-InstallCommand -Path 'C:\d\i.vhdx' -SizeGB 20)
    }
}

Describe 'New-WslImageDisk -Grow enlarges the disk and nothing else' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:imageDiskScript -FunctionName @('Assert-PlainVhdxPath', 'Get-ImageDiskRoom', 'Get-VhdxVirtualByte', 'Invoke-ImageDiskGrowth'))
    function script:Invoke-TestGrowth {
        param([long]$Now, [bool]$Apply = $true, [string]$Path = 'C:\disks\images.vhdx')
        $script:grown = @()
        $script:virtualBytes = $Now
        Invoke-ImageDiskGrowth -Path $Path -SizeGB 30 -Apply $Apply -FreeBytes 1TB -Length { 5GB } -Size { $script:virtualBytes } -Expand { param($File, $Bytes) $script:grown += "$File $Bytes" }
    }

    It 'enlarges only with -Apply, and to the asked size' {
        Invoke-TestGrowth -Now 20GB -Apply $false
        Assert-Equal 0 $script:grown.Count
        Invoke-TestGrowth -Now 20GB
        Assert-Equal 'C:\disks\images.vhdx 32212254720' ($script:grown -join ',')
    }

    It 'refuses a disk WSL holds, a disk of that size and a path that is no plain local vhdx' {
        Assert-Throws { Invoke-TestGrowth -Now 0 } -MessagePattern 'WSL still uses the disk'
        Assert-Throws { Invoke-TestGrowth -Now 30GB } -MessagePattern 'has 30 GB already'
        Assert-Throws { Invoke-TestGrowth -Now 20GB -Path '\\server\share\a.vhdx' } -MessagePattern 'Not a plain local'
        Assert-Equal 0 $script:grown.Count
    }

    It 'counts what the file takes already as room' {
        Assert-True ((Get-ImageDiskRoom -FreeBytes 130GB -SizeGB 350 -FileBytes 220GB) -like 'The drive has 130 GB free, enough*')
        Assert-True ((Get-ImageDiskRoom -FreeBytes 129GB -SizeGB 350 -FileBytes 220GB) -like 'WARNING: the drive has 129 GB free*')
    }

    It 'reads a refused disk as held, and passes any other error on' {
        Assert-Equal 0L (Get-VhdxVirtualByte -Path 'x' -Read { throw [ComponentModel.Win32Exception]::new(5) })
        Assert-Equal 0L (Get-VhdxVirtualByte -Path 'x' -Read { throw [ComponentModel.Win32Exception]::new(32) })
        Assert-Throws { Get-VhdxVirtualByte -Path 'x' -Read { throw [ComponentModel.Win32Exception]::new(1392) } }
    }
}
