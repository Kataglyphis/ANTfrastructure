#requires -Version 7.0
# Windows configure, PE traversal and a fake native cmake install; portable package callbacks have their own suite.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsCrossBundle.Common.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.GraphFixture.psm1') -ErrorAction Stop

$script:Arm64 = [uint16]0xAA64

Describe 'Get-CrossConfigureArgs' {
    It 'is empty on the host, so an x64 configure line does not change' {
        Assert-Equal 0 @(Get-CrossConfigureArgs -Arch amd64 -Corrosion -Vulkan).Count 'amd64 adds nothing'
    }

    It 'names the target to CMake and, when asked, to Corrosion' {
        $a = @(Get-CrossConfigureArgs -Arch arm64 -Corrosion)
        Assert-Equal ((@(Get-CMakeCrossArgs -Arch arm64) + '-DRust_CARGO_TARGET=aarch64-pc-windows-msvc') -join ' ') ($a -join ' ') 'the hub''s cross args, then the cargo target'
        Assert-Equal 0 @($a -match 'Vulkan_LIBRARY').Count 'no Vulkan library without -Vulkan'
        Assert-Equal 0 @(@(Get-CrossConfigureArgs -Arch arm64) -match 'Rust_CARGO_TARGET').Count 'no cargo target without -Corrosion'
    }

    It 'takes Vulkan_LIBRARY from the SDK''s arm64 Lib, and refuses an SDK without one' {
        Invoke-InTestDir { param($dir)
            $sdk = Join-Path $dir 'VulkanSDK'
            $armLib = Join-Path $sdk 'Lib-ARM64' 'vulkan-1.lib'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $sdk 'Lib'), (Split-Path $armLib -Parent)
            Set-Content -LiteralPath (Join-Path $sdk 'Lib' 'vulkan-1.lib') -Value 'x64'
            Invoke-WithEnv @{ VULKAN_SDK = $sdk } {
                Assert-Throws { Get-CrossConfigureArgs -Arch arm64 -Vulkan } -MessagePattern "$([regex]::Escape($armLib)).*com\.lunarg\.vulkan\.arm64"
                Set-Content -LiteralPath $armLib -Value 'arm64'
                $a = @(Get-CrossConfigureArgs -Arch arm64 -Vulkan)
                Assert-Equal "-DVulkan_LIBRARY=$armLib" ($a | Select-Object -Last 1) 'the per-arch import library, never the x64 one'
            }
            Invoke-WithEnv @{ VULKAN_SDK = $null } {
                Assert-Throws { Get-CrossConfigureArgs -Arch arm64 -Vulkan } -MessagePattern 'VULKAN_SDK'
            }
        }
    }
}

Describe 'Get-WindowsPackageArch' {
    It 'spells each target the way MSIX, WiX and the VC++ redist do, and refuses anything else' {
        Assert-Equal 'x64' (Get-WindowsPackageArch -Arch amd64) 'amd64 packages as x64'
        Assert-Equal 'x64' (Get-WindowsPackageArch -Arch x64) 'the hub accepts the x64 alias'
        Assert-Equal 'arm64' (Get-WindowsPackageArch -Arch arm64) 'arm64 packages as arm64'
        Assert-Throws { Get-WindowsPackageArch -Arch riscv64 } -MessagePattern 'Unsupported Windows target architecture'
    }

    It 'keeps the CrossBundle export delegated to the canonical target-architecture mapping' {
        $crossBundle = Get-Module -Name 'WindowsCrossBundle.Common' | Select-Object -First 1
        $targetArch = Get-Module -Name 'WindowsTargetArch.Common' | Select-Object -First 1
        Assert-True ($crossBundle.ExportedFunctions.ContainsKey('Get-WindowsPackageArch')) 'the CrossBundle compatibility export remains public'
        Assert-True ($null -ne $targetArch) 'CrossBundle loads the canonical target-architecture module'
        foreach ($arch in 'amd64', 'x64', 'arm64') {
            $expected = & $targetArch { param($requestedArch) Get-WindowsPackageArch -Arch $requestedArch } $arch
            $actual = WindowsCrossBundle.Common\Get-WindowsPackageArch -Arch $arch
            Assert-Equal $expected $actual "$arch package mapping comes from the canonical owner"
        }
    }
}

Describe 'Get-ProductDllSearchPath' {
    It 'searches the chain ORT, then the media stack, then the target arch''s VC++ CRT and OpenMP runtime, and only what exists' {
        Invoke-InTestDir { param($dir)
            $onnx = Join-Path $dir 'onnx'; $runtime = Join-Path $dir 'runtime' 'bin'; $redist = Join-Path $dir 'redist'
            $ort = Join-Path $onnx 'bin'; $x64Crt = Join-Path $redist 'x64' 'Microsoft.VC145.CRT'
            $armCrt = Join-Path $redist 'arm64' 'Microsoft.VC145.CRT'; $armOmp = Join-Path $redist 'arm64' 'Microsoft.VC145.OPENMP'
            $null = New-Item -ItemType Directory -Force -Path $ort, $runtime, $x64Crt, $armCrt, $armOmp
            Invoke-WithEnv @{ ONNX_ROOT = $onnx; VCToolsRedistDir = $redist } {
                Assert-Equal "$ort|$runtime|$armCrt|$armOmp" ((Get-ProductDllSearchPath -Arch arm64 -RuntimeBin $runtime) -join '|') 'arm64: chain ORT, media stack, the arm64 CRT and OpenMP'
                Assert-Equal "$ort|$runtime|$x64Crt" ((Get-ProductDllSearchPath -Arch amd64 -RuntimeBin $runtime) -join '|') 'amd64 takes the x64 CRT'
            }
            Invoke-WithEnv @{ ONNX_ROOT = $null; VCToolsRedistDir = $null } {
                Assert-Equal $runtime ((Get-ProductDllSearchPath -Arch amd64 -RuntimeBin $runtime) -join '|') 'without the variables only the media stack is left'
                Assert-Equal 0 @(Get-ProductDllSearchPath -Arch amd64 -RuntimeBin (Join-Path $dir 'missing')).Count 'a directory that does not exist is never offered'
            }
        }
    }
}

Describe 'Copy-PeImportClosure' {
    It 'copies the transitive closure, delay-loads included, the first search dir winning, and leaves OS-only names to the device' {
        Invoke-InTestDir { param($dir)
            $search = New-ClosureFixture -Dir $dir
            $out = Join-Path $dir 'bundle'
            $copied = @(Copy-PeImportClosure -Path (Join-Path $dir 'app' 'app.exe') -SearchDirectory $search -Destination $out -Arch arm64)
            Assert-Equal 'a.dll,B.DLL,c.dll,d.dll' (@($copied | ForEach-Object { Split-Path $_ -Leaf } | Sort-Object) -join ',') 'a, then b through a, c through b, d through c''s delay-load table'
            Assert-True ([System.IO.File]::ReadAllText((Join-Path $out 'a.dll')).Contains('a from the first dir')) 'the first search dir holding a name wins'
            Assert-False (Test-Path (Join-Path $out 'unused.dll')) 'nothing is copied that no binary imports'
            Assert-False (@(Get-ChildItem $out -Name) -match 'KERNEL32|api-ms-|ucrtbase') 'OS and API-set names are the device''s, not copied'
        }
    }

    It 'refuses a closure DLL built for another machine, naming it' {
        Invoke-InTestDir { param($dir)
            $search = New-ClosureFixture -Dir $dir -BMachine ([uint16]0x8664)
            Assert-Throws { Copy-PeImportClosure -Path (Join-Path $dir 'app' 'app.exe') -SearchDirectory $search -Destination (Join-Path $dir 'bundle') -Arch arm64 } `
                -MessagePattern 'imported as b\.dll, which the device could not load: .*B\.DLL is PE machine 0x8664, expected 0xAA64'
        }
    }

    It 'walks a runtime-loaded DLL passed as a seed, and returns an empty list when nothing is found' {
        Invoke-InTestDir { param($dir)
            $search = New-ClosureFixture -Dir $dir
            $plugin = Join-Path $dir 'app' 'plugin.dll'; $lonely = Join-Path $dir 'app' 'lonely.exe'
            New-OrtTestPe -Path $plugin -Import @('c.dll') -Machine $script:Arm64
            $copied = @(Copy-PeImportClosure -Path $plugin -SearchDirectory $search -Destination (Join-Path $dir 'bundle') -Arch arm64)
            Assert-Equal 'c.dll,d.dll' (($copied | ForEach-Object { Split-Path $_ -Leaf }) -join ',') 'the seed''s own imports, then theirs'
            New-OrtTestPe -Path $lonely -Import @('KERNEL32.dll') -Machine $script:Arm64
            Assert-Equal 0 @(Copy-PeImportClosure -Path $lonely -SearchDirectory $search -Destination (Join-Path $dir 'bundle2') -Arch arm64).Count 'nothing to copy'
        }
    }
}

Describe 'Copy-MsvcRuntime' {
    # Runs -Test with an arm64 app whose plugin alone imports msvcp140.dll, and with a redistributable that holds both targets.
    function Invoke-WithMsvcRuntimeFixture([scriptblock]$Test) {
        Invoke-InTestDir { param($dir)
            $redist = "$dir\redist\arm64"
            $crt = "$redist\Microsoft.VC145.CRT"
            $imports = @{ "$dir\app\app.exe" = 'VCRUNTIME140.dll', 'KERNEL32.dll', 'glib-2.0-0.dll'; "$crt\msvcp140.dll" = 'concrt140.dll' }
            foreach ($name in 'concrt140', 'vcruntime140', 'vccorlib140') { $imports["$crt\$name.dll"] = 'KERNEL32.dll' }
            foreach ($file in $imports.Keys) { New-OrtTestPe -Path $file -Import $imports[$file] -Machine $script:Arm64 }
            New-OrtTestPe -Path "$dir\app\lib\plugin.dll" -DelayImport 'msvcp140.dll' -Machine $script:Arm64
            New-OrtTestPe -Path "$dir\redist\x64\Microsoft.VC145.CRT\vcruntime140.dll" -Import 'KERNEL32.dll'
            Invoke-WithEnv @{ VCToolsRedistDir = "$dir\redist" } { & $Test "$dir\app" $redist }
        }
    }

    It 'copies what the tree''s binaries import from the target''s redistributable, transitively, and nothing else (mutation)' {
        Invoke-WithMsvcRuntimeFixture { param($app)
            Assert-Equal 3 @(Copy-MsvcRuntime -Root $app -Arch arm64).Count 'it returns the copies'
            $beside = Get-ChildItem -LiteralPath $app -File -Name | Sort-Object
            Assert-Equal 'app.exe concrt140.dll msvcp140.dll vcruntime140.dll' ($beside -join ' ') 'beside the program, without vccorlib140.dll, which nothing imports'
        }
    }

    It 'takes the runtime of the target it is told, not always arm64''s (mutation)' {
        Invoke-WithMsvcRuntimeFixture { param($app, $redist)
            $x64 = "$app\..\app-x64"
            New-OrtTestPe -Path "$x64\app.exe" -Import 'VCRUNTIME140.dll'
            Assert-Equal 'vcruntime140.dll' (@(Copy-MsvcRuntime -Root $x64 -Arch x64 | Split-Path -Leaf) -join ' ')
            $source = "$redist\..\x64\Microsoft.VC145.CRT\vcruntime140.dll"
            Assert-Equal (Get-FileHash -LiteralPath $source).Hash (Get-FileHash -LiteralPath "$x64\vcruntime140.dll").Hash 'the x64 one'
        }
    }

    It 'takes the redistributable that it is given before the variable''s (mutation)' {
        Invoke-WithMsvcRuntimeFixture { param($app, $redist)
            $env:VCToolsRedistDir = 'C:\no-such-redist'
            Assert-Equal 3 @(Copy-MsvcRuntime -Root $app -Arch arm64 -RedistDirectory "$redist\Microsoft.VC145.CRT").Count
        }
    }

    It 'searches Visual Studio without the variable, and takes the newest toolset''s (mutation)' {
        Invoke-WithMsvcRuntimeFixture { param($app, $redist)
            $env:VCToolsRedistDir = $null
            $vs = "$app\..\vs"
            $toolsets = "$vs\2026\BuildTools\VC\Redist\MSVC"
            # 14.44 is listed first and 14.9 sorts last as text; neither older one holds a DLL.
            foreach ($toolset in '14.44.1', '14.52.1', '14.9.1') { $null = New-Item -ItemType Directory -Force -Path "$toolsets\$toolset\arm64\Microsoft.VC145.CRT" }
            Copy-Item -Path "$redist\Microsoft.VC145.CRT\*.dll" -Destination "$toolsets\14.52.1\arm64\Microsoft.VC145.CRT"
            Assert-Equal 3 @(Copy-MsvcRuntime -Root $app -Arch arm64 -VsRoot $vs).Count
            Assert-Throws { Copy-MsvcRuntime -Root $app -Arch arm64 -VsRoot "$app\none" } -MessagePattern 'No arm64 VC\+\+ redist CRT directory below .*none; .*Copy-MsvcRuntime: -RedistDirectory'
        }
    }

    It 'refuses a VCToolsRedistDir without the target''s runtime, whatever else is installed (mutation)' {
        Invoke-WithMsvcRuntimeFixture { param($app, $redist)
            $vs = "$app\..\vs"
            $null = New-Item -ItemType Directory -Force -Path "$vs\VC\Redist\MSVC\14.52.1"
            Copy-Item -LiteralPath $redist -Destination "$vs\VC\Redist\MSVC\14.52.1" -Recurse
            foreach ($folder in "$app\no-such-redist", $app) {
                $env:VCToolsRedistDir = $folder
                Assert-Throws { Copy-MsvcRuntime -Root $app -Arch arm64 -VsRoot $vs } -MessagePattern "^VCToolsRedistDir='$([regex]::Escape($folder))' holds no arm64 .* -RedistDirectory"
            }
            $env:VCToolsRedistDir = $null
            Assert-Equal 3 @(Copy-MsvcRuntime -Root $app -Arch arm64 -VsRoot $vs).Count 'the installed one would have done'
        }
    }

    It 'names a missing runtime DLL that a binary loads only later (mutation)' {
        Invoke-WithMsvcRuntimeFixture { param($app)
            New-OrtTestPe -Path "$app\lib\late.dll" -DelayImport 'vcomp140.dll' -Machine $script:Arm64
            Assert-Throws { Copy-MsvcRuntime -Root $app -Arch arm64 } -MessagePattern 'app imports vcomp140\.dll, which is not in '
        }
    }

    It 'names an imported runtime DLL that is nowhere to be found, but not one the tree carries itself (mutation)' {
        Invoke-WithMsvcRuntimeFixture { param($app, $redist)
            New-OrtTestPe -Path "$app\lib\wheel.pyd" -Import 'msvcp140-1a2b.dll', 'vcomp140.dll' -Machine $script:Arm64
            New-OrtTestPe -Path "$app\lib\wheel.libs\msvcp140-1a2b.dll" -Machine $script:Arm64
            Assert-Throws { Copy-MsvcRuntime -Root $app -Arch arm64 } -MessagePattern 'app imports vcomp140\.dll, which is not in .*arm64.Microsoft\.VC145\.CRT\.$'
            New-OrtTestPe -Path "$redist\Microsoft.VC145.OpenMP\vcomp140.dll" -Machine $script:Arm64
            Assert-Equal 4 @(Copy-MsvcRuntime -Root $app -Arch arm64).Count 'the OpenMP folder beside the CRT is searched too'
        }
    }
}

Describe 'New-PortableBundle' {
    It 'installs, adds the imported DLLs, and copies the .msi, .zip and their NSIS .exe but no test binary' {
        Invoke-InTestDir { param($dir)
            $search = New-ClosureFixture -Dir $dir
            $fixture = New-CrossBundlePackageFixture -Dir $dir -SearchDirectory $search -InstallerName 'app.msi', 'app.zip', 'app.exe', 'unit_tests.exe'
            $bundleArgs = $fixture.Options
            $r = New-PortableBundle @bundleArgs
            Assert-Equal "cmake --install $($bundleArgs.BuildDir) --prefix $(Join-Path $dir 'dist' 'bundle') --config Release" (Get-Content -LiteralPath (Join-Path $dir 'install.log'))
            Assert-Equal 'app.msi,app.zip' (@($fixture.Checked | Sort-Object) -join ',') 'every CPack MSI and ZIP is checked for the MSVC runtime notice'
            Assert-Equal 'a.dll,B.DLL,c.dll,d.dll' (@($r.Added | Sort-Object) -join ',') 'the closure of app.exe'
            Assert-True (Test-Path -LiteralPath "$dir\dist\bundle\bin\d.dll") 'beside the binary'
            Assert-Equal 'app.exe,app.msi,app.zip' (@(Get-ChildItem -LiteralPath "$dir\dist\packages" -Name | Sort-Object) -join ',')
        }
    }

    It 'returns its result object alone: cmake''s output, from the default runner or a passed one, goes to the host' {
        Invoke-InTestDir { param($dir)
            $bundleArgs = @{ BuildDir = (Join-Path $dir 'build'); DistDir = (Join-Path $dir 'dist'); Arch = 'arm64'; SearchDirectory = (New-ClosureFixture -Dir $dir) }
            $null = New-Item -ItemType Directory -Force -Path $bundleArgs.BuildDir
            $tools = Join-Path $dir 'tools'
            $null = New-TestPwshTool -Directory $tools -Name 'cmake' -Body @('''-- Install configuration: "Release"''',
                '$bin = Join-Path $args[3] ''bin''; $null = New-Item -ItemType Directory -Force -Path $bin',
                "Copy-Item -LiteralPath '$(Join-Path $dir 'app' 'app.exe')' -Destination `$bin", '"-- Installing: $(Join-Path $bin ''app.exe'')"')
            $r = @(Invoke-WithEnv @{ PATH = "$tools$([IO.Path]::PathSeparator)$env:PATH" } { New-PortableBundle @bundleArgs })
            Assert-Equal 1 $r.Count 'the default runner: one object, no cmake line'
            Assert-Equal (Join-Path $dir 'dist' 'bundle') $r[0].Bundle
            Assert-Equal 4 @($r[0].Added).Count 'the fake cmake installed app.exe, and its closure followed'
            $install = New-CrossBundleInstallFixture $dir
            $chatty = { param($File, [string[]]$Arguments) '-- Installing: a line a logged runner returns'; & $install $File $Arguments }.GetNewClosure()
            $r = @(New-PortableBundle @bundleArgs -Runner $chatty)
            Assert-Equal 1 $r.Count 'a passed runner''s output does not join the result either'
            Assert-Equal (Join-Path $dir 'dist' 'packages') $r[0].Packages
            $null = New-Item -ItemType File -Force -Path (Join-Path $dir 'build' 'app.msi')
            $verbose = { param($Path, $RedistText) "verify-package-license: $Path ok" }
            $r = @(New-PortableBundle @bundleArgs -Runner $chatty -PackageCheck $verbose)
            Assert-Equal 1 $r.Count 'a package check''s output, a verifier''s stdout, does not join the result'
            Assert-Equal (Join-Path $dir 'dist' 'bundle') $r[0].Bundle
        }
    }

    It 'with -RequireCompleteInstall throws when the closure has to add a DLL, and passes a complete install tree' {
        Invoke-InTestDir { param($dir)
            $search = New-ClosureFixture -Dir $dir
            $null = New-Item -ItemType Directory -Force -Path "$dir\build"
            Assert-Throws { New-PortableBundle -BuildDir "$dir\build" -DistDir "$dir\dist" -Arch arm64 -SearchDirectory $search -Runner (New-CrossBundleInstallFixture $dir) -RequireCompleteInstall } `
                -MessagePattern 'The install tree lacks a\.dll, B\.DLL, c\.dll, d\.dll, which its binaries import'
            Copy-Item -LiteralPath "$dir\ort\bin\B.DLL" -Destination "$dir\runtime\bin\B.DLL"
            $r = New-PortableBundle -BuildDir "$dir\build" -DistDir "$dir\dist" -Arch arm64 -SearchDirectory $search -RequireCompleteInstall `
                -Runner (New-CrossBundleInstallFixture $dir -Extra 'a.dll', 'B.DLL', 'c.dll', 'd.dll')
            Assert-Equal 0 $r.Added.Count 'nothing missing'
        }
    }
}

Describe 'Assert-InstallTreeLayout' {
    It 'refuses headers, CMake and pkg-config packages and libraries, naming the count, and passes a runtime-only tree' {
        Invoke-InTestDir { param($dir)
            # Three runtime files, then gtest's header, CMake package, pkg-config file and import library.
            'bin\app.exe', 'bin\app.dll', 'licenses\app\LICENSE', 'include\gtest\gtest.h', 'lib\cmake\GTest\GTestConfig.cmake',
            'lib\pkgconfig\gtest.pc', 'lib\gtest.lib' | ForEach-Object { New-Item -ItemType File -Force -Path "$dir\$_" } | Out-Null
            Assert-Throws { Assert-InstallTreeLayout -Root $dir } -MessagePattern 'ships 4 build-time file'
            Assert-Throws { Assert-InstallTreeLayout -Root $dir -Allow 'include' } -MessagePattern 'ships 3 build-time file'
            Assert-InstallTreeLayout -Root $dir -Allow 'include', 'lib'
        }
    }
}
