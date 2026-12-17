#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# vcpkg builds with clang-cl, lld-link and llvm-lib; docs/windows-clang-cl.md § The rule.

Describe 'Install-Vcpkg builds its ports with clang-cl' {

    BeforeAll {
        $script:vcpkgScript = 'windows\scripts\host\Install-Vcpkg.ps1'
        . (Get-ScriptFunctionDefinition -ScriptPath $script:vcpkgScript -FunctionName 'New-VcpkgClangTriplet', 'Assert-VcpkgClangCompiler')
    }

    It 'writes a stock-named triplet that names every LLVM tool by path and the clang target (mutation)' {
        Invoke-InTestDir { param($d)
            $null = New-Item -ItemType File -Force -Path "$d\llvm\clang-cl.exe", "$d\llvm\lld-link.exe", "$d\llvm\llvm-lib.exe", "$d\llvm\llvm-rc.exe"
            New-VcpkgClangTriplet -Triplet arm64-windows -OutDir "$d\t" -LlvmBin "$d\llvm"
            $text = Get-Content -Raw "$d\t\arm64-windows.cmake"
            $llvm = "$d\llvm" -replace '\\', '/'
            Assert-Match 'set\(VCPKG_TARGET_ARCHITECTURE arm64\)' $text 'the arm64 architecture'
            foreach ($option in "CMAKE_C_COMPILER=$llvm/clang-cl.exe", "CMAKE_CXX_COMPILER=$llvm/clang-cl.exe", 'CMAKE_C_COMPILER_TARGET=aarch64-pc-windows-msvc',
                'CMAKE_CXX_COMPILER_TARGET=aarch64-pc-windows-msvc', "CMAKE_LINKER=$llvm/lld-link.exe", "CMAKE_AR=$llvm/llvm-lib.exe",
                "CMAKE_RC_COMPILER=$llvm/llvm-rc.exe", 'CMAKE_RC_FLAGS=/DWIN32') {
                Assert-True ($text.Contains("`"-D$option`"")) "the triplet passes -D$option"
            }
            Remove-Item -LiteralPath "$d\llvm\llvm-rc.exe"
            Assert-Throws { New-VcpkgClangTriplet -Triplet x64-windows -OutDir "$d\t" -LlvmBin "$d\llvm" } -MessagePattern 'no llvm-rc\.exe in'
            Assert-Throws { New-VcpkgClangTriplet -Triplet x86-windows -OutDir "$d\t" -LlvmBin "$d\llvm" } -MessagePattern 'x86-windows'
        }
    }

    It 'fails an install whose compiler detection found MSVC''s cl or named none (mutation)' {
        Assert-VcpkgClangCompiler -Package z -Output @('x', 'Compiler found: C:/llvm/bin/clang-cl.exe')
        Assert-Throws { Assert-VcpkgClangCompiler -Package z -Output @('Compiler found: C:/VS/bin/Hostx64/x64/cl.exe') } -MessagePattern 'with C:/VS/bin/Hostx64/x64/cl\.exe, not clang-cl'
        Assert-Throws { Assert-VcpkgClangCompiler -Package z -Output @('zlib is installed') } -MessagePattern 'a compiler it did not name, not clang-cl'
    }

    It 'installs every triplet through the overlay and checks the compiler, and the base checks the linker (mutation)' {
        $text = Get-RepoText $script:vcpkgScript
        Assert-TestTextOrder -Text $text -Order @('New-VcpkgClangTriplet -Triplet $triplet', 'vcpkg.exe" remove $pkg', '"--overlay-triplets=$tripletDir"', 'Assert-VcpkgClangCompiler -Package $pkg -Output $installOut')
        Assert-Match "Assert-LldLinkedModule -BuildDir 'C:\\vcpkg\\installed' -Label 'vcpkg' -Include '\*\.dll'" (Get-RepoText 'windows\scripts\build\Test-Toolchain.ps1') 'the base fails a vcpkg DLL MSVC linked'
    }
}
