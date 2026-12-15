#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: SYSTEM-only privileges on ACL-protected layer files, volumes without POSIX delete, files another process holds open, or a symbolic link (not a mount point) set on a held directory.

function New-TreeDeleteFixture {
    param([Parameter(Mandatory)][string]$Root)
    $tree = New-HostHuskTreeFixture -Root $Root -Name 'husk' -Files ([ordered]@{ 'plain.txt' = 'abc'; 'readonly.txt' = 'de'; 'hidden.sys' = 'f' })
    [IO.File]::SetAttributes((Join-Path $tree.Files 'readonly.txt'), [IO.FileAttributes]::ReadOnly)
    [IO.File]::SetAttributes((Join-Path $tree.Files 'hidden.sys'), [IO.FileAttributes]'Hidden, System')
    $null = New-Item -ItemType Junction -Path (Join-Path $tree.Path 'loop') -Target $tree.Path
    [pscustomobject]@{ Husk = $tree.Path; Outside = $tree.Outside; Keep = $tree.Keep }
}

function Assert-TreeDeleteStats {
    param($Stats)
    Assert-Equal '3|6|2|4' ('{0}|{1}|{2}|{3}' -f $Stats.Files, $Stats.Bytes, $Stats.Links, $Stats.Directories)
}

function Invoke-TreeDeleteMutations {
    param([Parameter(Mandatory)][hashtable[]]$Case, [Parameter(Mandatory)][scriptblock]$Body)
    Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsHostMaintenance.TreeDelete.psm1' -Case $Case -IncludeControl -Body $Body
}

function Assert-TreeDeleteOutsideIntact {
    param($Fixture)
    Assert-True (Test-Path -LiteralPath $Fixture.Keep) 'the delete followed a junction out of the tree'
    Assert-Equal 'keep' ([IO.File]::ReadAllText($Fixture.Keep)) 'the junction target changed'
}

function Invoke-TreeDeleteCase {
    param([Parameter(Mandatory)][scriptblock]$Delete)
    Invoke-InTestDir -FixtureArgumentList @(, $Delete) {
        param($dir, $Delete)
        $fixture = New-TreeDeleteFixture $dir
        $stats = & $Delete $fixture.Husk
        Assert-TreeDeleteOutsideIntact $fixture
        Assert-False (Test-Path -LiteralPath $fixture.Husk) 'the tree survived its delete'
        Assert-TreeDeleteStats $stats
    }
}

function Set-TreeTestMountPoint {
    param([Parameter(Mandatory)][string]$Directory, [Parameter(Mandatory)][string]$Target, [Parameter(Mandatory)][type]$TreeType)
    if (-not ('AntTreeTestMountPoint' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class AntTreeTestMountPoint {
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DeviceIoControl(SafeFileHandle handle, uint code, byte[] input, int inputLength, IntPtr output, int outputLength, out int returned, IntPtr overlapped);

    public static void Set(SafeFileHandle handle, string directory, string target) {
        byte[] substitute = Encoding.Unicode.GetBytes(@"\??\" + target);
        byte[] print = Encoding.Unicode.GetBytes(target);
        int dataLength = 8 + substitute.Length + 2 + print.Length + 2;
        byte[] buffer = new byte[8 + dataLength];
        BitConverter.GetBytes(0xA0000003u).CopyTo(buffer, 0);
        BitConverter.GetBytes((ushort)dataLength).CopyTo(buffer, 4);
        BitConverter.GetBytes((ushort)substitute.Length).CopyTo(buffer, 10);
        BitConverter.GetBytes((ushort)(substitute.Length + 2)).CopyTo(buffer, 12);
        BitConverter.GetBytes((ushort)print.Length).CopyTo(buffer, 14);
        substitute.CopyTo(buffer, 16);
        print.CopyTo(buffer, 18 + substitute.Length);
        int returned;
        if (!DeviceIoControl(handle, 0x000900A4, buffer, buffer.Length, IntPtr.Zero, 0, out returned, IntPtr.Zero)) { throw new Win32Exception(Marshal.GetLastWin32Error(), "Cannot mount " + directory); }
    }
}
'@
    }
    # The module's own CreateFileW, so the test declares no second import; write-attributes access is not share-checked, so the held walk cannot refuse it.
    $open = $TreeType.GetMethod('CreateFileW', [Reflection.BindingFlags]'NonPublic, Static')
    $handle = $open.Invoke($null, @($Directory, [uint32]0x100, [uint32]7, [IntPtr]::Zero, [uint32]3, [uint32]0x02200000, [IntPtr]::Zero))
    try {
        if ($handle.IsInvalid) { throw "Cannot open $Directory" }
        [AntTreeTestMountPoint]::Set($handle, $Directory, $Target)
    } finally { $handle.Dispose() }
}

function Invoke-TreeDeleteRootLinkCase {
    param([Parameter(Mandatory)][scriptblock]$Body)
    Invoke-InTestDir -FixtureArgumentList @(, $Body) {
        param($dir, $Body)
        $fixture = New-TreeDeleteFixture $dir
        $link = Join-Path $dir 'rootlink'
        $null = New-Item -ItemType Junction -Path $link -Target $fixture.Outside
        try { & $Body $fixture $link }
        finally { if (Test-Path -LiteralPath $link) { [IO.Directory]::Delete($link) } }
    }
}

function New-TreeDeleteSwapFixture {
    param([Parameter(Mandatory)][string]$Root)
    foreach ($tree in 'husk\held', 'decoy') { Write-TestFileTree -Root (Join-Path $Root $tree) -Files @{ 'top.txt' = 'keep'; 'sub\inner.txt' = 'keep' } }
    [pscustomobject]@{ Husk = Join-Path $Root 'husk'; Held = Join-Path $Root 'husk\held'; Decoy = Join-Path $Root 'decoy' }
}

function Invoke-TreeDeleteMountSwap {
    param([Parameter(Mandatory)][string]$Command)
    Invoke-InTestDir -FixtureArgumentList @(, $Command) {
        param($dir, $Command)
        $fixture = New-TreeDeleteSwapFixture $dir
        $type = & (Get-Command $Command).Module { $script:TreeType }
        $mount = ${function:Set-TreeTestMountPoint}
        $swap = {
            param($path)
            if (-not $path.EndsWith('\held')) { return }
            Get-ChildItem -LiteralPath $fixture.Held -Force | Remove-Item -Recurse -Force
            & $mount -Directory $fixture.Held -Target $fixture.Decoy -TreeType $type
        }.GetNewClosure()
        $failure = $null
        $type::AfterListing = [Action[string]]$swap
        try { $null = & $Command -Path $fixture.Husk } catch { $failure = $_ } finally { $type::AfterListing = $null }
        foreach ($name in 'top.txt', 'sub\inner.txt') {
            Assert-True (Test-Path -LiteralPath (Join-Path $fixture.Decoy $name)) 'the walk followed a mount point out of the tree'
        }
        Assert-Match 'without following links' "$failure" 'the walk entered a directory through a mount point'
    }
}

Describe 'No-follow tree delete for container-store husks' {
    BeforeAll {
        Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.TreeDelete.psm1') -Force -ErrorAction Stop
        Import-Module (Join-Path $PSScriptRoot 'HostMaintenance.Fixture.psm1') -ErrorAction Stop
        . (Get-HostTestFileFunctions 'windows/scripts/tests/HostMaintenance.TreeDelete.Tests.ps1')
    }

    It 'measures files and bytes without entering a junction' {
        Invoke-InTestDir {
            param($dir)
            $fixture = New-TreeDeleteFixture $dir
            Assert-TreeDeleteStats (Measure-HostTreeNoFollow -Path $fixture.Husk)
            Assert-True (Test-Path -LiteralPath $fixture.Husk) 'measuring deleted something'
        }
    }

    It 'deletes read-only and hidden files and removes each junction as a link' {
        Invoke-TreeDeleteCase { param($path) Remove-HostTreeNoFollow -Path $path }
    }

    It 'refuses a root that is a junction or a file and leaves the target alone' {
        Invoke-TreeDeleteRootLinkCase {
            param($fixture, $link)
            Assert-Throws { Remove-HostTreeNoFollow -Path $link } -MessagePattern 'real directory'
            Assert-Throws { Measure-HostTreeNoFollow -Path $link } -MessagePattern 'real directory'
            Assert-Throws { Remove-HostTreeNoFollow -Path $fixture.Keep } -MessagePattern 'real directory'
            Assert-TreeDeleteOutsideIntact $fixture
        }
    }

    It 'asks for the backup privileges only when told to, and fails closed without them' {
        Invoke-InTestDir {
            param($dir)
            $fixture = New-TreeDeleteFixture $dir
            $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
            if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
                $stats = Remove-HostTreeNoFollow -Path $fixture.Husk -UseBackupPrivileges
                Assert-Equal 3 $stats.Files
            } else {
                Assert-Throws { Remove-HostTreeNoFollow -Path $fixture.Husk -UseBackupPrivileges } -MessagePattern 'Privilege not held'
                Assert-True (Test-Path -LiteralPath $fixture.Husk) 'a refused privileged delete removed files'
            }
            Assert-TreeDeleteOutsideIntact $fixture
        }
    }

    It 'mutation-tests that a link is never entered' {
        $cases = @(
            @{ Find = 'bool link = (information.Attributes & ReparsePointAttribute) != 0;'; Replace = 'bool link = false;'; Expected = 'expected \[3\|6\|2\|4\] but got \[3\|6\|0\|6\]' }
            @{ Find = 'if (rootLink || !rootDirectory)'; Replace = 'if (rootLink && !rootLink)'; Expected = 'expected an exception' }
        )
        $exercise = {
            Invoke-TreeDeleteCase { param($path) Remove-MutHostTreeNoFollow -Path $path }
            Invoke-TreeDeleteRootLinkCase { param($fixture, $link) Assert-Throws { Remove-MutHostTreeNoFollow -Path $link } -MessagePattern 'real directory' }
        }
        Invoke-TreeDeleteMutations -Case $cases -Body $exercise
    }

    It 'never opens below a directory that became a mount point after it was listed' {
        Invoke-TreeDeleteMountSwap -Command 'Remove-HostTreeNoFollow'
        Invoke-TreeDeleteMountSwap -Command 'Measure-HostTreeNoFollow'
    }

    It 'mutation-tests that every open below the root is relative to its held parent' {
        $cases = @(
            @{ Find = 'SafeFileHandle handle = OpenChild(frame, name, DeleteAccess | ListDirectoryAccess);'; Replace = 'SafeFileHandle handle = OpenRoot(child, DeleteAccess | ListDirectoryAccess);'; Expected = 'followed a mount point out of the tree' }
            @{ Find = 'SafeFileHandle handle = OpenChild(frame, entry.Name, ListDirectoryAccess);'; Replace = 'SafeFileHandle handle = OpenRoot(child, ListDirectoryAccess);'; Expected = 'entered a directory through a mount point' }
        )
        $exercise = {
            Invoke-TreeDeleteMountSwap -Command 'Remove-MutHostTreeNoFollow'
            Invoke-TreeDeleteMountSwap -Command 'Measure-MutHostTreeNoFollow'
        }
        Invoke-TreeDeleteMutations -Case $cases -Body $exercise
    }
}
