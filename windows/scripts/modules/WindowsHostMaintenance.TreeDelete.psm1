#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
Set-StrictMode -Version Latest

# Store husks hold image layers whose junctions point at host paths; see docs/windows-stevedore-and-docker.md § Store husks.
$script:TreeSource = @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public sealed class __ANT_TREE__Stats {
    public long Files;
    public long Directories;
    public long Links;
    public long Bytes;
}

public static class __ANT_TREE__ {
    private const uint DeleteAccess = 0x00010000;
    private const uint ListDirectoryAccess = 0x00000001;
    private const uint ReadAttributesAccess = 0x00000080;
    private const uint SynchronizeAccess = 0x00100000;
    private const uint ShareReadWrite = 0x00000003;
    private const uint OpenExisting = 3;
    private const uint BackupSemantics = 0x02000000;
    private const uint OpenReparsePoint = 0x00200000;
    private const uint NtOpenExisting = 1;
    private const uint SynchronousIo = 0x00000020;
    private const uint BackupIntent = 0x00004000;
    private const uint DirectoryAttribute = 0x10;
    private const uint ReparsePointAttribute = 0x400;
    private const int FullDirectoryInfoClass = 14;
    private const int FullDirectoryRestartInfoClass = 15;
    private const int DispositionInfoExClass = 21;
    private const int NoMoreFiles = 18;
    private const int ListingBytes = 65536;
    private const uint PosixDeleteIgnoringReadOnly = 0x1 | 0x2 | 0x10;

    // Tests swap a node here, after a directory is listed and before its children are opened.
    public static Action<string> AfterListing;

    [StructLayout(LayoutKind.Sequential)]
    private struct FileInformation {
        public uint Attributes;
        public uint CreationLow, CreationHigh, AccessLow, AccessHigh, WriteLow, WriteHigh;
        public uint VolumeSerial, SizeHigh, SizeLow, LinkCount, IndexHigh, IndexLow;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DispositionInfoEx { public uint Flags; }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct TokenPrivilege { public uint Count; public long Luid; public uint Attributes; }

    [StructLayout(LayoutKind.Sequential)]
    private struct UnicodeString { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }

    [StructLayout(LayoutKind.Sequential)]
    private struct ObjectAttributes {
        public int Length;
        public IntPtr RootDirectory;
        public IntPtr ObjectName;
        public uint Attributes;
        public IntPtr SecurityDescriptor;
        public IntPtr SecurityQualityOfService;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IoStatusBlock { public IntPtr Status; public IntPtr Information; }

    private sealed class Entry {
        public string Name;
        public uint Attributes;
        public long Size;
    }

    private sealed class Frame {
        public string Path;
        public SafeFileHandle Handle;
        public List<Entry> Children;
        public int Next;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);

    [DllImport("ntdll.dll")]
    private static extern int NtCreateFile(out SafeFileHandle handle, uint access, ref ObjectAttributes attributes, out IoStatusBlock status, IntPtr allocationSize, uint fileAttributes, uint share, uint disposition, uint options, IntPtr eaBuffer, uint eaLength);

    [DllImport("ntdll.dll")]
    private static extern int RtlNtStatusToDosError(int status);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out FileInformation information);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandleEx(SafeFileHandle handle, int informationClass, IntPtr buffer, uint size);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetFileInformationByHandle(SafeFileHandle handle, int informationClass, ref DispositionInfoEx information, uint size);

    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentProcess();

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool LookupPrivilegeValueW(string system, string name, out long luid);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TokenPrivilege state, uint length, IntPtr previous, IntPtr returned);

    // The root is the only path the walk parses; every open below it is relative to a held handle.
    private static SafeFileHandle OpenRoot(string path, uint access) {
        SafeFileHandle handle = CreateFileW(path, access | ReadAttributesAccess | SynchronizeAccess, ShareReadWrite, IntPtr.Zero, OpenExisting, BackupSemantics | OpenReparsePoint, IntPtr.Zero);
        if (handle.IsInvalid) { throw new Win32Exception(Marshal.GetLastWin32Error(), "Cannot open without following links: " + path); }
        return handle;
    }

    // A mount point set on the held parent after it was listed fails this open instead of redirecting it.
    private static SafeFileHandle OpenChild(Frame parent, string name, uint access) {
        IntPtr text = Marshal.StringToHGlobalUni(name);
        IntPtr objectName = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(UnicodeString)));
        bool held = false;
        try {
            ushort bytes = checked((ushort)(name.Length * 2));
            Marshal.StructureToPtr(new UnicodeString { Length = bytes, MaximumLength = bytes, Buffer = text }, objectName, false);
            parent.Handle.DangerousAddRef(ref held);
            ObjectAttributes attributes = new ObjectAttributes { Length = Marshal.SizeOf(typeof(ObjectAttributes)), RootDirectory = parent.Handle.DangerousGetHandle(), ObjectName = objectName };
            SafeFileHandle handle;
            IoStatusBlock io;
            int status = NtCreateFile(out handle, access | ReadAttributesAccess | SynchronizeAccess, ref attributes, out io, IntPtr.Zero, 0, ShareReadWrite, NtOpenExisting, SynchronousIo | BackupIntent | OpenReparsePoint, IntPtr.Zero, 0);
            if (status < 0) {
                handle.Dispose();
                throw new Win32Exception(RtlNtStatusToDosError(status), "Cannot open without following links: " + parent.Path + "\\" + name);
            }
            return handle;
        } finally {
            if (held) { parent.Handle.DangerousRelease(); }
            Marshal.FreeHGlobal(objectName);
            Marshal.FreeHGlobal(text);
        }
    }

    private static FileInformation Inspect(SafeFileHandle handle, string path) {
        FileInformation information;
        if (!GetFileInformationByHandle(handle, out information)) {
            int error = Marshal.GetLastWin32Error();
            handle.Dispose();
            throw new Win32Exception(error, "Cannot read attributes: " + path);
        }
        return information;
    }

    // Listed through the held handle, so the names come from the directory the walk holds, not from its path.
    private static List<Entry> List(SafeFileHandle directory, string path) {
        List<Entry> entries = new List<Entry>();
        IntPtr buffer = Marshal.AllocHGlobal(ListingBytes);
        try {
            int informationClass = FullDirectoryRestartInfoClass;
            while (GetFileInformationByHandleEx(directory, informationClass, buffer, ListingBytes)) {
                informationClass = FullDirectoryInfoClass;
                for (int offset = 0, next = -1; next != 0; offset += next) {
                    IntPtr entry = IntPtr.Add(buffer, offset);
                    next = Marshal.ReadInt32(entry, 0);
                    string name = Marshal.PtrToStringUni(IntPtr.Add(entry, 68), Marshal.ReadInt32(entry, 60) / 2);
                    if (name == "." || name == "..") { continue; }
                    entries.Add(new Entry { Name = name, Attributes = (uint)Marshal.ReadInt32(entry, 56), Size = Marshal.ReadInt64(entry, 40) });
                }
            }
            int error = Marshal.GetLastWin32Error();
            if (error != NoMoreFiles) { throw new Win32Exception(error, "Cannot list: " + path); }
        } finally {
            Marshal.FreeHGlobal(buffer);
        }
        return entries;
    }

    private static void Unlink(SafeFileHandle handle, string path) {
        DispositionInfoEx disposition = new DispositionInfoEx { Flags = PosixDeleteIgnoringReadOnly };
        bool done = SetFileInformationByHandle(handle, DispositionInfoExClass, ref disposition, (uint)Marshal.SizeOf(typeof(DispositionInfoEx)));
        int error = Marshal.GetLastWin32Error();
        handle.Dispose();
        if (!done) { throw new Win32Exception(error, "Cannot delete: " + path); }
    }

    private static void RequireRealDirectory(SafeFileHandle handle, string root) {
        try {
            FileInformation rootInformation = Inspect(handle, root);
            bool rootLink = (rootInformation.Attributes & ReparsePointAttribute) != 0;
            bool rootDirectory = (rootInformation.Attributes & DirectoryAttribute) != 0;
            if (rootLink || !rootDirectory) { throw new InvalidOperationException("The tree root must be a real directory: " + root); }
        } catch {
            handle.Dispose();
            throw;
        }
    }

    private static Frame Enter(string path, SafeFileHandle handle) {
        try {
            Frame frame = new Frame { Path = path, Handle = handle, Children = List(handle, path), Next = 0 };
            Action<string> hook = AfterListing;
            if (hook != null) { hook(path); }
            return frame;
        } catch {
            handle.Dispose();
            throw;
        }
    }

    // A delete decides on the handle it unlinks through: the listing may be stale by then.
    private static Frame DeleteChild(Frame frame, string name, __ANT_TREE__Stats stats) {
        string child = frame.Path + "\\" + name;
        SafeFileHandle handle = OpenChild(frame, name, DeleteAccess | ListDirectoryAccess);
        FileInformation information = Inspect(handle, child);
        bool link = (information.Attributes & ReparsePointAttribute) != 0;
        if (link) { Unlink(handle, child); stats.Links++; return null; }
        if ((information.Attributes & DirectoryAttribute) != 0) { return Enter(child, handle); }
        Unlink(handle, child);
        stats.Files++;
        stats.Bytes += ((long)information.SizeHigh << 32) | information.SizeLow;
        return null;
    }

    // A count may trust the listing, so only a directory is opened.
    private static Frame MeasureChild(Frame frame, Entry entry, __ANT_TREE__Stats stats) {
        if ((entry.Attributes & ReparsePointAttribute) != 0) { stats.Links++; return null; }
        if ((entry.Attributes & DirectoryAttribute) == 0) { stats.Files++; stats.Bytes += entry.Size; return null; }
        string child = frame.Path + "\\" + entry.Name;
        SafeFileHandle handle = OpenChild(frame, entry.Name, ListDirectoryAccess);
        return Enter(child, handle);
    }

    private static __ANT_TREE__Stats Walk(string root, bool delete) {
        __ANT_TREE__Stats stats = new __ANT_TREE__Stats();
        SafeFileHandle rootHandle = OpenRoot(root, delete ? DeleteAccess | ListDirectoryAccess : ListDirectoryAccess);
        RequireRealDirectory(rootHandle, root);
        Stack<Frame> stack = new Stack<Frame>();
        try {
            stack.Push(Enter(root, rootHandle));
            while (stack.Count > 0) {
                Frame frame = stack.Peek();
                if (frame.Next < frame.Children.Count) {
                    Entry entry = frame.Children[frame.Next++];
                    Frame next = delete ? DeleteChild(frame, entry.Name, stats) : MeasureChild(frame, entry, stats);
                    if (next != null) { stack.Push(next); }
                    continue;
                }
                stack.Pop();
                if (delete) { Unlink(frame.Handle, frame.Path); } else { frame.Handle.Dispose(); }
                stats.Directories++;
            }
        } finally {
            while (stack.Count > 0) { stack.Pop().Handle.Dispose(); }
        }
        return stats;
    }

    public static __ANT_TREE__Stats Delete(string root) { return Walk(root, true); }

    public static __ANT_TREE__Stats Measure(string root) { return Walk(root, false); }

    // ERROR_NOT_ALL_ASSIGNED comes back with success, so the last error decides whether the token holds the privilege.
    public static bool SetPrivilege(string name, bool enable) {
        IntPtr token;
        if (!OpenProcessToken(GetCurrentProcess(), 0x0020 | 0x0008, out token)) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
        try {
            long luid;
            if (!LookupPrivilegeValueW(null, name, out luid)) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
            TokenPrivilege state = new TokenPrivilege { Count = 1, Luid = luid, Attributes = enable ? 0x2u : 0u };
            if (!AdjustTokenPrivileges(token, false, ref state, 0, IntPtr.Zero, IntPtr.Zero)) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
            return Marshal.GetLastWin32Error() == 0;
        } finally {
            CloseHandle(token);
        }
    }
}
'@

# The name only has to change with the source within one process, so an edited copy in a test session compiles instead of reusing the loaded type.
$script:TreeTypeName = 'AntHostTree{0:x8}' -f $script:TreeSource.GetHashCode()
if (-not ($script:TreeTypeName -as [type])) {
    Add-Type -TypeDefinition $script:TreeSource.Replace('__ANT_TREE__', $script:TreeTypeName) -ErrorAction Stop
}
$script:TreeType = [type]$script:TreeTypeName

function ConvertTo-HostExtendedPath {
    param([Parameter(Mandatory)][string]$Path)
    if ($Path.StartsWith('\\?\')) { return $Path }
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.StartsWith('\\')) { return '\\?\UNC\' + $full.Substring(2) }
    return '\\?\' + $full
}

function Invoke-HostTreeOperation {
    param([Parameter(Mandatory)][ValidateSet('Measure', 'Delete')][string]$Operation, [Parameter(Mandatory)][string]$Path, [switch]$UseBackupPrivileges)
    $target = ConvertTo-HostExtendedPath $Path
    if (-not $UseBackupPrivileges) { return $script:TreeType::$Operation($target) }
    $names = @('SeBackupPrivilege', 'SeRestorePrivilege')
    try {
        foreach ($name in $names) { if (-not $script:TreeType::SetPrivilege($name, $true)) { throw "Privilege not held: $name" } }
        return $script:TreeType::$Operation($target)
    } finally {
        foreach ($name in $names) { $null = $script:TreeType::SetPrivilege($name, $false) }
    }
}

function Measure-HostTreeNoFollow {
    param([Parameter(Mandatory)][string]$Path, [switch]$UseBackupPrivileges)
    return Invoke-HostTreeOperation -Operation Measure -Path $Path -UseBackupPrivileges:$UseBackupPrivileges
}

function Remove-HostTreeNoFollow {
    param([Parameter(Mandatory)][string]$Path, [switch]$UseBackupPrivileges)
    return Invoke-HostTreeOperation -Operation Delete -Path $Path -UseBackupPrivileges:$UseBackupPrivileges
}

Export-ModuleMember -Function Measure-HostTreeNoFollow, Remove-HostTreeNoFollow
