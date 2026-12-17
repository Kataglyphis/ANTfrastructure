#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Hub #182: meson dropped 'sccache' in front of clang-cl, so GStreamer compiled cold on every merge rebuild.

Describe 'Build-GstreamerFromSource: meson compiles through the sccache shim (hub #182)' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-GstreamerFromSource.ps1' -FunctionName 'Format-MesonExeList')
    $script:GstText = (Get-TestScriptAst -ScriptPath 'windows\scripts\build\Build-GstreamerFromSource.ps1').Extent.Text
    Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsSccacheShim.Build.psm1') -Force -DisableNameChecking
    Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsTargetArch.Common.psm1') -Force -DisableNameChecking

    It 'writes a shim that runs the named sccache on the named compiler, builds it for the x64 host with LIB cleared, and restores LIB (mutation)' {
        Invoke-InTestDir { param($d)
            # A stand-in compiler: records the LIB it saw and its arguments, and leaves an exe where /Fe points.
            $fakeCompiler = @'
$out = "$args" -replace '.*/Fe(\S+).*', '$1'
[IO.File]::WriteAllText($out, 'exe')
[IO.File]::WriteAllLines("$PSScriptRoot\seen.txt", [string[]](@("LIB=[$env:LIB]") + $args))
exit 0
'@
            Set-Content -LiteralPath "$d\fake-cc.ps1" -Value $fakeCompiler
            $callerLib = $env:LIB
            $env:LIB = 'C:\target\arm64\lib'
            try {
                $exe = New-SccacheCompilerShim -Sccache 'C:\Users\X\.cargo\bin\sccache.exe' -Compiler "$d\fake-cc.ps1" -OutDir (Join-Path $d shim) 6>$null
                Assert-Equal 'C:\target\arm64\lib' $env:LIB 'the caller''s LIB is back'
            } finally { $env:LIB = $callerLib }
            Assert-Equal (Join-Path $d shim clang-cl.exe) $exe 'meson must see a compiler named clang-cl'
            $seen = [IO.File]::ReadAllLines("$d\seen.txt")
            Assert-Equal 'LIB=[]' $seen[0] 'built without the target''s libraries'
            Assert-True ($seen -contains '--target=x86_64-pc-windows-msvc') 'an x64 host exe on every lane'
            Assert-True ($seen -contains '-fuse-ld=lld') 'lld-link finds the host libraries itself'
            $c = [IO.File]::ReadAllText((Join-Path $d shim clang-cl-shim.c))
            Assert-True $c.Contains('command[] = L"\"C:\\Users\\X\\.cargo\\bin\\sccache.exe\" \"' + ("$d\fake-cc.ps1" -replace '\\', '\\') + '\""') 'sccache, then the compiler, each quoted and escaped for C'
            Assert-True $c.Contains('L"%ls %ls", command, p') 'the command, then the caller''s arguments'
            Assert-True $c.Contains('return (int)code;') 'the compile''s exit code is meson''s'
        }
    }

    It 'names the shim after the compiler it wraps and builds it with the named clang-cl (mutation)' {
        Invoke-InTestDir { param($d)
            Set-Content -LiteralPath "$d\builder.ps1" -Value '[IO.File]::WriteAllText(("$args" -replace ''.*/Fe(\S+).*'', ''$1''), ''exe''); exit 0'
            $exe = New-SccacheCompilerShim -Sccache 'C:\s\sccache.exe' -Compiler 'C:\VS\bin\cl.exe' -OutDir "$d\shim" -ExeName 'cl.exe' -Builder "$d\builder.ps1" 6>$null
            Assert-Equal (Join-Path $d shim cl.exe) $exe 'setuptools finds cl.exe first on PATH'
            Assert-True ([IO.File]::ReadAllText((Join-Path $d shim cl-shim.c)).Contains('command[] = L"\"C:\\s\\sccache.exe\" \"C:\\VS\\bin\\cl.exe\""')) 'the shim runs the real cl.exe, not its builder'
        }
    }

    It 'builds link and lib shims for lld-link and llvm-lib beside the named clang-cl, and refuses a half LLVM (mutation)' {
        Invoke-InTestDir { param($d)
            $llvm = (New-Item -ItemType Directory -Path (Join-Path $d llvm)).FullName
            Set-Content -LiteralPath (Join-Path $llvm builder.ps1) -Value '[IO.File]::WriteAllText(("$args" -replace ''.*/Fe(\S+).*'', ''$1''), ''exe''); exit 0'
            $null = New-Item -ItemType File -Path (Join-Path $llvm lld-link.exe), (Join-Path $llvm llvm-lib.exe)
            New-LlvmLinkerShim -ClangCl (Join-Path $llvm builder.ps1) -OutDir (Join-Path $d shim) 6>$null
            Assert-True ([IO.File]::ReadAllText((Join-Path $d shim link-shim.c)).Contains('command[] = L"\"' + ((Join-Path $llvm lld-link.exe) -replace '\\', '\\') + '\""')) 'link.exe runs lld-link'
            Assert-True ([IO.File]::ReadAllText((Join-Path $d shim lib-shim.c)).Contains('command[] = L"\"' + ((Join-Path $llvm llvm-lib.exe) -replace '\\', '\\') + '\""')) 'lib.exe runs llvm-lib'
            Assert-True ((Test-Path (Join-Path $d shim link.exe)) -and (Test-Path (Join-Path $d shim lib.exe))) 'both shims built'
            Remove-Item -LiteralPath (Join-Path $llvm llvm-lib.exe)
            Assert-Throws -MessagePattern 'no llvm-lib\.exe beside' { New-LlvmLinkerShim -ClangCl (Join-Path $llvm builder.ps1) -OutDir (Join-Path $d shim2) 6>$null }
        }
    }

    It 'fails a module MSVC''s linker wrote, and a build with no module (mutation)' {
        Invoke-InTestDir { param($d)
            $build = Join-Path $d build
            $lib = (New-Item -ItemType Directory -Path (Join-Path $build lib pkg)).FullName
            Assert-Throws -MessagePattern 'X: no \*\.pyd under' { Assert-LldLinkedModule -BuildDir $build -Label X }
            New-TestStubPeFile -Path (Join-Path $lib a.pyd)
            New-TestStubPeFile -Path (Join-Path $lib b.pyd) -Rich
            Assert-Throws -MessagePattern "X: MSVC's linker built b\.pyd" { Assert-LldLinkedModule -BuildDir $build -Label X 6>$null }
            Remove-Item -LiteralPath (Join-Path $lib b.pyd)
            Assert-LldLinkedModule -BuildDir $build -Label X 6>$null
        }
    }

    It 'imports the shim from its leaf module, which the merge RUN mounts per file' {
        Assert-Match "Resolve-SourceBuildLeafModule -AssetRoot \`$scriptAssetRoot -Name 'WindowsSccacheShim\.Build\.psm1'" $script:GstText 'the GStreamer build loads the shared shim'
        Assert-False ($script:GstText -match 'function New-SccacheCompilerShim') 'one shim, shared with the FFmpeg codecs and PyAV'
    }

    It 'hands meson the shim, never ''sccache clang-cl'', and fails a build sccache barely saw' {
        Assert-False ($script:GstText -match "\`$env:CC\s*=\s*'sccache clang-cl'") 'the prefix meson drops'
        Assert-Match "\`$env:CC  = \`$shim\s*\r?\n\s*\`$env:CXX = \`$shim\s*\r?\n\s*\`$script:GstSccacheShim = \`$shim" $script:GstText 'C and C++ through the shim'
        Assert-Match "New-SccacheCompilerShim -Sccache \`$gstSccache\.Source -Compiler \`$clangCheck\.Source" $script:GstText 'the clang-cl PATH resolves, the patched one'
        Assert-Match "\[int\]\`$requests\.Groups\[1\]\.Value -lt 100\) \{\s*\r?\n\s*throw `"sccache counted" $script:GstText 'a bypass fails the stage'
    }

    It 'keeps the one-word shim a list in the meson files, so --target stays its own entry (mutation)' {
        # 2026-10-15: the arm64 cross file read c = ['C:/temp/gst-sccache-shim/clang-cl.exe--target=aarch64-pc-windows-msvc'].
        Assert-Equal "'C:/temp/gst-sccache-shim/clang-cl.exe', '--target=aarch64-pc-windows-msvc'" `
            (Format-MesonExeList -Command 'C:\temp\gst-sccache-shim\clang-cl.exe' -Extra '--target=aarch64-pc-windows-msvc') 'the shim and the target, two entries'
        Assert-Equal "'sccache', 'clang-cl', '--target=aarch64-pc-windows-msvc'" `
            (Format-MesonExeList -Command ' sccache  clang-cl ' -Extra '--target=aarch64-pc-windows-msvc') 'every word its own entry'
        Assert-Equal "'clang-cl'" (Format-MesonExeList -Command 'clang-cl') 'the native file, no target'
        foreach ($list in 'ccList', 'cxxList', 'nccList', 'ncxxList') {
            Assert-Match "\`$$list = Format-MesonExeList -Command " $script:GstText "$list goes through the helper"
        }
    }
}
