#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Creates the vhdx that holds a WSL distro's container images, without elevation: see docs/wsl-image-disk.md

[CmdletBinding()]
param(
    [string]$Path = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'ANTfrastructure\wsl-image-disk\images.vhdx'),
    [ValidateRange(20, 2000)][int]$SizeGB = 220,
    # Creates the file; without it the script only reports.
    [switch]$Apply
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-ImageDiskPath {
    param([string]$Path, [scriptblock]$Exists = { param($File) Test-Path -LiteralPath $File })
    if ($Path -notmatch '^[A-Za-z]:\\[^"<>|*?/]+\.vhdx$' -or $Path -match '\\\.\.?\\') { throw "Not a plain local .vhdx path: $Path" }
    if (& $Exists $Path) { throw "$Path exists already. Nothing was changed." }
}

function Get-ImageDiskRoom {
    # The file grows as images arrive, so a drive with less room is a warning and not an error.
    param([long]$FreeBytes, [int]$SizeGB)
    $free = [math]::Floor($FreeBytes / 1GB)
    if ($free -ge $SizeGB) { return "The drive has $free GB free, enough for a full disk." }
    return "WARNING: the drive has $free GB free, but the disk may grow to $SizeGB GB. Free room before a long build."
}

function New-DynamicVhdx {
    param([string]$Path, [long]$Bytes)
    if (-not ('ImageDisk.Native' -as [type])) {
        Add-Type -Namespace ImageDisk -Name Native -UsingNamespace System.ComponentModel, Microsoft.Win32.SafeHandles -MemberDefinition @'
struct StorageType { public uint DeviceId; public Guid VendorId; }
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
struct CreateV1 { public int Version; public Guid UniqueId; public ulong MaximumSize; public uint BlockSize; public uint SectorSize; public string ParentPath; public string SourcePath; }
[DllImport("virtdisk.dll", CharSet = CharSet.Unicode)]
static extern int CreateVirtualDisk(ref StorageType type, string path, uint access, IntPtr security, uint flags, uint providerFlags, ref CreateV1 parameters, IntPtr overlapped, out SafeFileHandle handle);
public static void Create(string path, ulong bytes, uint block) {
    var type = new StorageType { DeviceId = 3, VendorId = new Guid("EC984AEC-A0F9-47e9-901F-71415A66345B") };
    var v1 = new CreateV1 { Version = 1, UniqueId = Guid.NewGuid(), MaximumSize = bytes, BlockSize = block, SectorSize = 512 };
    int rc = CreateVirtualDisk(ref type, path, 0x00100000, IntPtr.Zero, 0, 0, ref v1, IntPtr.Zero, out SafeFileHandle handle);
    if (rc != 0) throw new Win32Exception(rc);
    handle.Dispose();
}
'@
    }
    $null = New-Item -ItemType Directory -Force -Path (Split-Path $Path -Parent)
    # 32 MB blocks keep the file in few pieces.
    [ImageDisk.Native]::Create($Path, [ulong]$Bytes, 32MB)
}

function Get-InstallCommand {
    param([string]$Path, [int]$SizeGB)
    return "sudo bash linux/host-config/image-disk.sh install --vhdx '$Path' --size-gb $SizeGB"
}

function Invoke-ImageDisk {
    param([string]$Path, [int]$SizeGB, [bool]$Apply, [long]$FreeBytes, [scriptblock]$Create = { param($File, $Bytes) New-DynamicVhdx -Path $File -Bytes $Bytes })
    Assert-ImageDiskPath -Path $Path
    Write-Host (Get-ImageDiskRoom -FreeBytes $FreeBytes -SizeGB $SizeGB)
    if (-not $Apply) { Write-Host "Would create $Path with $SizeGB GB. Run with -Apply."; return }
    & $Create $Path ($SizeGB * 1GB)
    Write-Host "Created $Path. Next, in the distro: $(Get-InstallCommand -Path $Path -SizeGB $SizeGB)"
}

Invoke-ImageDisk -Path $Path -SizeGB $SizeGB -Apply $Apply.IsPresent -FreeBytes ([IO.DriveInfo]::new($Path.Substring(0, 1)).AvailableFreeSpace)
