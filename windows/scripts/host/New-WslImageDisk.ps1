#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Creates or enlarges the vhdx that holds a WSL distro's container images, without elevation: see docs/wsl-image-disk.md

[CmdletBinding()]
param(
    [string]$Path = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'ANTfrastructure\wsl-image-disk\images.vhdx'),
    [ValidateRange(20, 2000)][int]$SizeGB = 220,
    # Enlarges the existing file to -SizeGB and keeps what it holds; WSL must be stopped.
    [switch]$Grow,
    # Changes the disk; without it the script only reports.
    [switch]$Apply
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-PlainVhdxPath {
    param([string]$Path)
    if ($Path -notmatch '^[A-Za-z]:\\[^"<>|*?/]+\.vhdx$' -or $Path -match '\\\.\.?\\') { throw "Not a plain local .vhdx path: $Path" }
}

function Assert-ImageDiskPath {
    param([string]$Path, [scriptblock]$Exists = { param($File) Test-Path -LiteralPath $File })
    Assert-PlainVhdxPath -Path $Path
    if (& $Exists $Path) { throw "$Path exists already. Nothing was changed." }
}

function Get-ImageDiskRoom {
    # The file grows as images arrive, so a drive with less room is a warning and not an error.
    param([long]$FreeBytes, [int]$SizeGB, [long]$FileBytes = 0)
    $free = [math]::Floor($FreeBytes / 1GB)
    if ($FreeBytes + $FileBytes -ge $SizeGB * 1GB) { return "The drive has $free GB free, enough for a full disk." }
    return "WARNING: the drive has $free GB free, but the disk may grow to $SizeGB GB. Free room before a long build."
}

function Import-ImageDiskNative {
    if (-not ('ImageDisk.Native' -as [type])) {
        Add-Type -Namespace ImageDisk -Name Native -UsingNamespace System.ComponentModel, Microsoft.Win32.SafeHandles -MemberDefinition @'
struct StorageType { public uint DeviceId; public Guid VendorId; }
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
struct CreateV1 { public int Version; public Guid UniqueId; public ulong MaximumSize; public uint BlockSize; public uint SectorSize; public string ParentPath; public string SourcePath; }
struct ExpandV1 { public int Version; public ulong NewSize; }
[StructLayout(LayoutKind.Explicit, Size = 64)]
struct SizeInfo { [FieldOffset(0)] public int Version; [FieldOffset(8)] public ulong VirtualSize; }
[DllImport("virtdisk.dll", CharSet = CharSet.Unicode)]
static extern int CreateVirtualDisk(ref StorageType type, string path, uint access, IntPtr security, uint flags, uint providerFlags, ref CreateV1 parameters, IntPtr overlapped, out SafeFileHandle handle);
[DllImport("virtdisk.dll", CharSet = CharSet.Unicode)]
static extern int OpenVirtualDisk(ref StorageType type, string path, uint access, uint flags, IntPtr parameters, out SafeFileHandle handle);
[DllImport("virtdisk.dll")]
static extern int ExpandVirtualDisk(SafeFileHandle handle, uint flags, ref ExpandV1 parameters, IntPtr overlapped);
[DllImport("virtdisk.dll")]
static extern int GetVirtualDiskInformation(SafeFileHandle handle, ref uint size, ref SizeInfo info, IntPtr used);
static StorageType Vhdx() { return new StorageType { DeviceId = 3, VendorId = new Guid("EC984AEC-A0F9-47e9-901F-71415A66345B") }; }
static void Check(int rc) { if (rc != 0) throw new Win32Exception(rc); }
static SafeFileHandle Open(string path, uint access) {
    var type = Vhdx();
    Check(OpenVirtualDisk(ref type, path, access, 0, IntPtr.Zero, out SafeFileHandle handle));
    return handle;
}
public static ulong Size(string path) {
    using (var handle = Open(path, 0x00080000)) {
        var info = new SizeInfo { Version = 1 };
        uint size = 64;
        Check(GetVirtualDiskInformation(handle, ref size, ref info, IntPtr.Zero));
        return info.VirtualSize;
    }
}
public static void Expand(string path, ulong bytes) {
    using (var handle = Open(path, 0x00200000)) {
        var v1 = new ExpandV1 { Version = 1, NewSize = bytes };
        Check(ExpandVirtualDisk(handle, 0, ref v1, IntPtr.Zero));
    }
}
public static void Create(string path, ulong bytes, uint block) {
    var type = Vhdx();
    var v1 = new CreateV1 { Version = 1, UniqueId = Guid.NewGuid(), MaximumSize = bytes, BlockSize = block, SectorSize = 512 };
    Check(CreateVirtualDisk(ref type, path, 0x00100000, IntPtr.Zero, 0, 0, ref v1, IntPtr.Zero, out SafeFileHandle handle));
    handle.Dispose();
}
'@
    }
}

function New-DynamicVhdx {
    param([string]$Path, [long]$Bytes)
    Import-ImageDiskNative
    $null = New-Item -ItemType Directory -Force -Path (Split-Path $Path -Parent)
    # 32 MB blocks keep the file in few pieces.
    [ImageDisk.Native]::Create($Path, [ulong]$Bytes, 32MB)
}

function Get-VhdxVirtualByte {
    # Zero while WSL holds the disk: Windows then refuses even to read its size.
    param([string]$Path, [scriptblock]$Read = { param($File) Import-ImageDiskNative; [ImageDisk.Native]::Size($File) })
    try { return [long](& $Read $Path) } catch {
        if ($_.Exception.GetBaseException() -is [ComponentModel.Win32Exception] -and $_.Exception.GetBaseException().NativeErrorCode -in 5, 32) { return 0L }
        throw
    }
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

function Invoke-ImageDiskGrowth {
    param([string]$Path, [int]$SizeGB, [bool]$Apply, [long]$FreeBytes,
        [scriptblock]$Length = { param($File) (Get-Item -LiteralPath $File).Length },
        [scriptblock]$Size = { param($File) Get-VhdxVirtualByte -Path $File },
        [scriptblock]$Expand = { param($File, $Bytes) Import-ImageDiskNative; [ImageDisk.Native]::Expand($File, [ulong]$Bytes) })
    Assert-PlainVhdxPath -Path $Path
    Write-Host (Get-ImageDiskRoom -FreeBytes $FreeBytes -SizeGB $SizeGB -FileBytes (& $Length $Path))
    $now = & $Size $Path
    if ($now -ge $SizeGB * 1GB) { throw "The disk has $($now / 1GB) GB already, and it never shrinks. Nothing was changed." }
    if (-not $Apply) { Write-Host "Would enlarge $Path to $SizeGB GB. Stop WSL, then run with -Apply."; return }
    if ($now -eq 0) { throw 'WSL still uses the disk: stop the engine, run wsl --shutdown and try again. Nothing was changed.' }
    & $Expand $Path ($SizeGB * 1GB)
    Write-Host "Enlarged $Path from $($now / 1GB) to $SizeGB GB. Next, in the distro: sudo bash linux/host-config/image-disk.sh grow"
}

$free = [IO.DriveInfo]::new($Path.Substring(0, 1)).AvailableFreeSpace
if ($Grow) { Invoke-ImageDiskGrowth -Path $Path -SizeGB $SizeGB -Apply $Apply.IsPresent -FreeBytes $free }
else { Invoke-ImageDisk -Path $Path -SizeGB $SizeGB -Apply $Apply.IsPresent -FreeBytes $free }
