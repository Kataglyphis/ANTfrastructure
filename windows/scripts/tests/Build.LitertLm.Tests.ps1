#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# LiteRT-LM's CMake build: its arguments, environment and gates. The compile and link themselves are not covered.

$script:LlmScript = 'windows\scripts\build\Build-LitertLmFromSource.ps1'
$script:LlmUpstream = Join-Path (Get-RepoRoot) 'shared\upstream\litert-lm'
Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsSourceBuild.Common.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.GitFixtures.psm1') -ErrorAction Stop

Describe 'LiteRT-LM configures with clang-cl and sccache, never cl' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmScript -FunctionName 'Get-LitertLmCompileFlag', 'Get-LitertLmConfigureArg', 'Add-LitertLmCrateEnvironment', 'Get-LitertLmBuildEnvironment')
    $configure = @{ Source = 'C:\llm'; Build = 'C:\llm-b'; Compiler = 'C:\llvm\bin\clang-cl.exe'; Jobs = 4 }
    $build = @{ Compiler = 'C:\llvm\bin\clang-cl.exe'; Jdk = 'C:\jdk'; CargoHome = 'C:\cargo' }

    It 'names clang-cl for the superbuild and its nested projects, and turns the launcher on with sccache' {
        $on = @(Get-LitertLmConfigureArg -Arch amd64 -Sccache $true @configure)
        foreach ($name in 'LITERTLM_CC', 'LITERTLM_CXX', 'CMAKE_C_COMPILER', 'CMAKE_CXX_COMPILER') {
            Assert-True ($on -ccontains "-D$name=C:/llvm/bin/clang-cl.exe") $name
        }
        Assert-True ($on -ccontains '-DENABLE_CCACHE=ON') 'sccache on'
        Assert-True ($on -ccontains 'windows-x64') 'the x64 preset'
        Assert-False ([bool]($on -match 'LITERTLM_HOST_')) 'a native build makes its own protoc'
        Assert-True (@(Get-LitertLmConfigureArg -Arch amd64 -Sccache $false @configure) -ccontains '-DENABLE_CCACHE=OFF') 'no remote, no launcher'
    }

    It 'targets arm64 in every flag and hands over the host protoc and flatc' {
        $arm = @(Get-LitertLmConfigureArg -Arch arm64 -Sccache $true -HostToolRoot 'C:\llm-h' @configure)
        Assert-True ($arm -ccontains 'windows-arm64') 'the arm64 preset'
        Assert-True ([bool]($arm -match '^-DCMAKE_CXX_FLAGS=--target=(aarch64|arm64)-pc-windows-msvc')) 'the target triple'
        Assert-True ([bool]($arm -match '^-DCMAKE_C_FLAGS=--target=.* /D__SEH__$')) 'WL44: clang fails on upb without the define'
        Assert-False ([bool](@(Get-LitertLmConfigureArg -Arch amd64 -Sccache $true @configure) -match '__SEH__')) 'only arm64 has that assembly'
        Assert-True ($arm -ccontains '-DLITERTLM_HOST_PROTOC=C:/llm-h/ext/protobuf/install/bin/protoc.exe') 'protoc'
        Assert-True ($arm -ccontains '-DLITERTLM_HOST_FLATC=C:/llm-h/ext/flatbuffers/install/bin/flatc.exe') 'flatc'
    }

    It 'gives cc-rs and cargo the LLVM tools, with exceptions on' {
        $x64 = Get-LitertLmBuildEnvironment -Arch amd64 -Launcher 'C:\s\sccache.exe' @build
        Assert-Equal 'C:\llvm\bin\clang-cl.exe' $x64['CC_x86_64_pc_windows_msvc'] 'cc-rs would pick cl.exe'
        Assert-Match '^/EHsc' $x64['CXXFLAGS_x86_64_pc_windows_msvc'] 'the cxx crate throws'
        Assert-Equal 'lld-link' $x64['CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER'] 'cargo links with lld'
        foreach ($name in 'CMAKE_C_COMPILER_LAUNCHER', 'CMAKE_CXX_COMPILER_LAUNCHER', 'RUSTC_WRAPPER') { Assert-Equal 'C:\s\sccache.exe' $x64[$name] $name }
        Assert-False ($x64.ContainsKey('ASMFLAGS')) 'only a cross build retargets the assembler'
        $arm = Get-LitertLmBuildEnvironment -Arch arm64 @build
        Assert-Equal 'arm64' $arm['VSCMD_ARG_TGT_ARCH'] 'upstream compares this with its target'
        Assert-Equal 'C:\llvm\bin\clang-cl.exe' $arm['CC_aarch64_pc_windows_msvc'] 'the target crates'
        Assert-Equal 'C:\llvm\bin\clang-cl.exe' $arm['CC_x86_64_pc_windows_msvc'] 'and the host crates'
        Assert-True ($arm.ContainsKey('ASMFLAGS')) 'the assembler is retargeted'
        Assert-False ($arm.ContainsKey('RUSTC_WRAPPER')) 'no launcher without sccache'
    }
}

Describe 'LiteRT-LM fetches only locked sources' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmScript -FunctionName 'Get-LitertLmLock', 'Get-LitertLmSourceFinding', 'Add-LitertLmCargoLock', 'Get-LitertLmJdk')

    It 'accepts a listed commit and refuses another commit, too few checkouts and an unlisted jar (mutation)' {
        Invoke-InTestDir { param($d)
            $repo = New-TestGitRepository -Path "$d/b/src/dep"
            $null = Invoke-TestGitCommand -Path $repo -ArgumentList @('remote', 'add', 'origin', 'https://example.invalid/dep.git')
            $head = Add-TestGitCommit -Path $repo -Files @{ 'a.txt' = 'one' } -PassThru
            [IO.File]::WriteAllText("$d/sources.lock", "# note`nhttps://example.invalid/dep $head`n")
            Assert-Equal 0 @(Get-LitertLmSourceFinding -Build "$d/b" -UpstreamDir $d -Floor 1).Count 'the locked commit'
            Assert-Match 'expected at least 2' (@(Get-LitertLmSourceFinding -Build "$d/b" -UpstreamDir $d -Floor 2) -join ' ') 'the floor'
            [IO.File]::WriteAllText("$d/b/antlr-9-complete.jar", 'jar')
            Assert-Match 'antlr-9-complete\.jar has SHA256' (@(Get-LitertLmSourceFinding -Build "$d/b" -UpstreamDir $d) -join ' ') 'the jar'
            [IO.File]::WriteAllText("$d/sources.lock", "https://example.invalid/dep $('0' * 40)`n")
            Assert-Match 'dep is .*does not list' @(Get-LitertLmSourceFinding -Build "$d/b" -UpstreamDir $d)[0] 'a moved tag'
        }
    }

    It 'ships a lock with one full commit per line and the ANTLR jar' {
        $lock = @(Get-LitertLmLock -UpstreamDir $script:LlmUpstream)
        Assert-True ($lock.Count -ge 30) "only $($lock.Count) locked sources"
        Assert-Equal 0 @($lock | Where-Object { $_ -cnotmatch '^(https://github\.com/[^ ]+ [0-9a-f]{40}|antlr-[\d.]+-complete\.jar [0-9a-f]{64})$' }).Count 'every line is a source and its hash'
        Assert-Equal 1 @($lock -cmatch '^antlr-').Count 'the jar the build runs'
    }

    It 'copies the crate lock into tokenizers-cpp, and refuses a moved patcher' {
        Invoke-InTestDir { param($d)
            Assert-Throws { Add-LitertLmCargoLock -Source $d -UpstreamDir $script:LlmUpstream } -MessagePattern 'cannot be locked'
            $patcher = "$d\cmake\packages\tokenizers\tokenizers_patcher.cmake"
            $null = New-Item -ItemType File -Force -Path $patcher
            Add-LitertLmCargoLock -Source $d -UpstreamDir $script:LlmUpstream
            Assert-Match 'file\(COPY_FILE "[^"\\]+/tokenizers-cpp\.Cargo\.lock" "\$\{LITERTLM_TOKENIZERS_SRC_DIR\}/rust/Cargo\.lock"\)' (Get-Content -LiteralPath $patcher -Raw)
        }
    }

    It 'builds the JDK release URL from the pin' {
        $pins = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')
        $jdk = Invoke-WithEnv @{ TEMURIN_JDK_WINDOWS_VERSION = $pins['TEMURIN_JDK_WINDOWS_VERSION'] } { Get-LitertLmJdk }
        Assert-Match '^https://github\.com/adoptium/temurin(\d+)-binaries/releases/download/jdk-\1\.[\d.]+%2B\d+/OpenJDK\1U-jdk_x64_windows_hotspot_\1\.[\d.]+_\d+\.zip$' $jdk.Uri 'the Temurin release asset'
        Assert-Match '^[0-9a-f]{64}$' $pins[$jdk.PinKey] $jdk.PinKey
        Invoke-WithEnv @{ TEMURIN_JDK_WINDOWS_VERSION = '21' } { Assert-Throws { Get-LitertLmJdk } -MessagePattern 'TEMURIN_JDK_WINDOWS_VERSION' }
    }
}

Describe 'LiteRT-LM names a nested step by its stamp' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmScript -FunctionName 'Get-LitertLmStepTarget')

    It 'counts the relative and absolute names once, and refuses a missing step (mutation)' {
        $build = [IO.Path]::GetFullPath('/b')
        function ninja { 'x/stamps/x-configure: CUSTOM_COMMAND', "$($build.Replace('\', '/'))/x/stamps/x-configure: CUSTOM_COMMAND", 'x-configure: phony', 'y/y-stamp/y-configure: CUSTOM_COMMAND' }
        Assert-Match 'x/stamps/x-configure$' (Get-LitertLmStepTarget -BuildDir $build -Step 'x-configure') 'one step'
        Assert-Equal 'y/y-stamp/y-configure' (Get-LitertLmStepTarget -BuildDir $build -Step 'y-configure') 'the other layout'
        Assert-Throws { Get-LitertLmStepTarget -BuildDir $build -Step 'z-configure' } -MessagePattern "has 0 'z-configure' steps"
    }
}

Describe 'LiteRT-LM toolchain gate' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmScript -FunctionName 'Get-LitertLmToolchainFinding', 'Assert-LitertLmFinding')
    $good = [ordered]@{ CMAKE_C_COMPILER = 'C:/l/clang-cl.exe'; CMAKE_CXX_COMPILER = 'C:/l/clang-cl.exe'; CMAKE_CXX_COMPILER_AR = 'x'
        CMAKE_LINKER = 'C:/l/lld-link.exe'; CMAKE_AR = 'C:/l/llvm-lib.exe'; CMAKE_CXX_COMPILER_LAUNCHER = 'C:/s/sccache.exe' }

    It 'passes the LLVM tools and names cl, link and a missing launcher (mutation)' {
        Invoke-InTestDir { param($d)
            $cache = "$d/p/CMakeCache.txt"
            $null = New-Item -ItemType Directory -Path "$d/p"
            $write = { param($Change) $map = [ordered]@{} + $good; foreach ($k in $Change.Keys) { $map[$k] = $Change[$k] }
                Set-Content -LiteralPath $cache -Value @($map.Keys | ForEach-Object { "${_}:FILEPATH=$($map[$_])" }) }
            & $write @{}
            Assert-Equal 0 @(Get-LitertLmToolchainFinding -Build $d -Sccache $true -Floor 1).Count 'the LLVM tools through sccache'
            Assert-Match 'expected at least 2' (@(Get-LitertLmToolchainFinding -Build $d -Floor 2) -join ' ') 'the floor'
            foreach ($bad in @{ CMAKE_CXX_COMPILER = 'C:/vs/cl.exe' }, @{ CMAKE_LINKER = 'C:/vs/link.exe' }, @{ CMAKE_AR = 'C:/vs/lib.exe' }) {
                & $write $bad
                Assert-Match "$(@($bad.Keys)[0])=" (@(Get-LitertLmToolchainFinding -Build $d -Sccache $true) -join ' ') @($bad.Values)[0]
            }
            & $write @{ CMAKE_CXX_COMPILER_LAUNCHER = '' }
            Assert-Match 'without sccache' (@(Get-LitertLmToolchainFinding -Build $d -Sccache $true) -join ' ') 'no launcher'
            Assert-Equal 0 @(Get-LitertLmToolchainFinding -Build $d -Sccache $false).Count 'a lane without sccache'
        }
        Assert-Throws { Assert-LitertLmFinding -Gate 'toolchain' -Finding @('x') } -MessagePattern 'toolchain gate: x'
    }
}
