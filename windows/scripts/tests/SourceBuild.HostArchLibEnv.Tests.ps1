#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# lld-link reads only LIB, so a cross host-tool pass swaps LIB/LIBPATH to the host arch and restores them, even on throw.

Describe 'Invoke-WithHostArchLibraryEnvironment' {

    BeforeAll {
        Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsSourceBuild.Common.psm1') -Force -DisableNameChecking
        $script:savedArch = $env:WINDOWS_TARGET_ARCH
        $script:savedLib = $env:LIB
        $script:savedLibPath = $env:LIBPATH
    }

    AfterAll {
        $env:WINDOWS_TARGET_ARCH = $script:savedArch
        $env:LIB = $script:savedLib
        $env:LIBPATH = $script:savedLibPath
    }

    It 'rewrites every arm64 segment of LIB and LIBPATH to x64 inside the block, and restores both after it' {
        $env:WINDOWS_TARGET_ARCH = 'arm64'
        $env:LIB = 'C:\VS\VC\Tools\MSVC\14.51\lib\arm64;C:\Kits\10\Lib\10.0.26100.0\ucrt\arm64;C:\Kits\10\Lib\10.0.26100.0\um\arm64;C:\VS\VC\Tools\MSVC\14.51\atlmfc\lib\arm64;C:\other\lib'
        $env:LIBPATH = 'C:\VS\VC\Tools\MSVC\14.51\lib\arm64\store\references;C:\VS\VC\Tools\MSVC\14.51\lib\arm64'
        $inside = Invoke-WithHostArchLibraryEnvironment { @{ LIB = $env:LIB; LIBPATH = $env:LIBPATH } }
        Assert-Equal 'C:\VS\VC\Tools\MSVC\14.51\lib\x64;C:\Kits\10\Lib\10.0.26100.0\ucrt\x64;C:\Kits\10\Lib\10.0.26100.0\um\x64;C:\VS\VC\Tools\MSVC\14.51\atlmfc\lib\x64;C:\other\lib' $inside.LIB 'LIB inside the block: every \arm64 segment -> \x64, unrelated entries untouched'
        Assert-Equal 'C:\VS\VC\Tools\MSVC\14.51\lib\x64\store\references;C:\VS\VC\Tools\MSVC\14.51\lib\x64' $inside.LIBPATH 'LIBPATH inside the block: mid-path segments rewritten too'
        Assert-Equal 'C:\VS\VC\Tools\MSVC\14.51\lib\arm64;C:\Kits\10\Lib\10.0.26100.0\ucrt\arm64;C:\Kits\10\Lib\10.0.26100.0\um\arm64;C:\VS\VC\Tools\MSVC\14.51\atlmfc\lib\arm64;C:\other\lib' $env:LIB 'LIB restored after the block'
    }

    It 'restores the environment when the block throws' {
        $env:WINDOWS_TARGET_ARCH = 'arm64'
        $env:LIB = 'C:\VS\lib\arm64'
        Assert-Throws { Invoke-WithHostArchLibraryEnvironment { throw 'boom' } } 'the block''s exception propagates'
        Assert-Equal 'C:\VS\lib\arm64' $env:LIB 'LIB restored even on throw'
    }

    It 'is a no-op on the native lane (host == target)' {
        $env:WINDOWS_TARGET_ARCH = 'amd64'
        $env:LIB = 'C:\VS\lib\x64;C:\weird\arm64'
        $inside = Invoke-WithHostArchLibraryEnvironment { $env:LIB }
        Assert-Equal 'C:\VS\lib\x64;C:\weird\arm64' $inside 'nothing rewritten when the host is the target'
    }

    It 'keeps the variables of a script that a chain runs in the module scope (mutation)' {
        $env:WINDOWS_TARGET_ARCH = 'arm64'
        $env:LIB = 'C:\VS\lib\arm64'
        $seen = & (Get-Module WindowsSourceBuild.Common) {
            $environment = 'env'; $hostDir = 'host'; $targetDir = 'target'
            Invoke-WithHostArchLibraryEnvironment { "$environment $hostDir $targetDir" }
        }
        Assert-Equal 'env host target' $seen 'the helper must not hide the names of the calling script'
    }

    # A defined-empty LIB makes lld-link skip MSVC/SDK auto-detection, so an unset LIB must end up unset.
    It 'leaves LIB and LIBPATH UNSET after the block when they were unset before (not defined-empty)' {
        $env:WINDOWS_TARGET_ARCH = 'arm64'
        Remove-Item -Path Env:LIB -ErrorAction SilentlyContinue
        Remove-Item -Path Env:LIBPATH -ErrorAction SilentlyContinue
        [void](Invoke-WithHostArchLibraryEnvironment { 'ran' })
        Assert-False (Test-Path Env:LIB) 'LIB must not exist after the block (a defined-empty LIB switches off lld-link auto-detection)'
        Assert-False (Test-Path Env:LIBPATH) 'LIBPATH must not exist after the block'
        Assert-False ([Environment]::GetEnvironmentVariables().Contains('LIB')) 'LIB absent from the process block a native child would inherit'
    }
}
