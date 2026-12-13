# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

param(
    [string]$SourceDir = 'C:\temp\iree-src',
    [string]$InstallDir = '',
    [string]$IreeVersion = '',
    [string]$BuildType = 'Release',
    [switch]$SkipPython
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'  # fail-fast when run standalone (Invoke-SourceBuildChain sets this in-scope for the media run)

# Shared assets sit beside this script in the flat container mount, one level up in the repo.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$modulePath = Join-Path $scriptAssetRoot 'modules\WindowsSourceBuild.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }

# The media-tvm RUN's cache mount, outside its 20 GB scratch; see docs/windows-build-resources.md#the-20-gb-run-scratch.
$script:IreeBuildMount = 'C:\iree-build'
# The fresh root keeps ninja's logs, which ninja renames over themselves; the bulk dirs below go to the mount.
$script:IreeBuildRoot = 'C:\temp\iree-build'
# Junctions from the root into the mount: plain writes work there, the log renames do not.
$script:IreeBulkDirs = @('llvm-project', 'compiler', 'runtime', 'CMakeFiles', 'lib', 'tools', 'llvm-external-projects', 'build_tools', 'third_party', '_deps')
# A dir an earlier RUN populated loses sccache's writes on the mount (os error 3); each RUN gets a fresh one.
$script:IreeBulkRun = 'r' + [guid]::NewGuid().ToString('N').Substring(0, 8)
# Off the cache mount: CMake's FetchContent subbuild renames there, and the rename fails with ERROR_PATH_NOT_FOUND.
$script:IreeFetchBase = 'C:\temp\iree-deps'
# Off the cache mount too: the binding DLLs' import libraries fail to write into _mlir_libs there.
$script:IreeMlirLibsLocal = 'C:\temp\iree-mlir-libs'

# A mounted tree outlives the RUN, so a run starts from an empty mount; without the mount the tree stays in the checkout.
function Resolve-IreeBuildDir {
    param([Parameter(Mandatory)][string]$SourceDir)
    if (-not (Test-Path -LiteralPath $script:IreeBuildMount -PathType Container)) { return Join-Path $SourceDir 'build' }
    Reset-IreeBuildRoot
    Reset-SourceBuildDirectory -Path $script:IreeBuildMount
    $null = New-Item -ItemType Directory -Path $script:IreeBuildRoot -Force
    foreach ($name in $script:IreeBulkDirs) {
        $target = Join-Path $script:IreeBuildMount (Join-Path $script:IreeBulkRun $name)
        $null = New-Item -ItemType Directory -Path $target -Force
        $null = New-Item -ItemType Junction -Path (Join-Path $script:IreeBuildRoot $name) -Target $target
    }
    return $script:IreeBuildRoot
}

# The links go first: a recursive delete of the root would walk through them into the mount.
function Reset-IreeBuildRoot {
    if (Test-Path -LiteralPath $script:IreeBuildRoot -PathType Container) {
        foreach ($link in @(Get-ChildItem -LiteralPath $script:IreeBuildRoot -Force | Where-Object { $_.LinkType -eq 'Junction' })) {
            [System.IO.Directory]::Delete($link.FullName, $false)
        }
    }
    Reset-SourceBuildDirectory -Path $script:IreeBuildRoot
}

# The host gets the space back once the wheels are out: the root is scratch, the mount holds the bulk.
function Clear-IreeBuildTree {
    Reset-IreeBuildRoot
    if (Test-Path -LiteralPath $script:IreeBuildMount -PathType Container) { Reset-SourceBuildDirectory -Path $script:IreeBuildMount }
}

# A bulk dir missing from IreeBulkDirs would fill the 20 GB scratch; this names it before the wheels fail.
function Assert-IreeBulkOnMount {
    param([long]$LimitBytes = 268435456)
    foreach ($dir in @(Get-ChildItem -LiteralPath $script:IreeBuildRoot -Force -Directory | Where-Object { $_.LinkType -ne 'Junction' })) {
        $bytes = [long](@(Get-ChildItem -LiteralPath $dir.FullName -Recurse -File -Force | Measure-Object -Property Length -Sum).Sum)
        if ($bytes -gt $LimitBytes) { throw "IREE build root holds $([math]::Round($bytes / 1MB)) MB in $($dir.Name), outside the mount: add it to IreeBulkDirs" }
    }
}

# Each _mlir_libs dir becomes a junction to a local target, so its import-library write never touches the mount.
function Set-IreeMlirLibsLocal {
    param(
        [Parameter(Mandatory)][string]$BuildDir,
        [string]$LocalRoot = $script:IreeMlirLibsLocal
    )
    $leaves = @(
        'compiler\bindings\python\iree\compiler\_mlir_libs'
        'llvm-project\tools\mlir\python_packages\mlir_core\mlir\_mlir_libs'
    )
    foreach ($rel in $leaves) {
        $leaf = Join-Path $BuildDir $rel
        $target = Join-Path $LocalRoot ($rel -replace '\\', '_')
        if (Test-Path -LiteralPath $leaf) {
            if (@(Get-ChildItem -LiteralPath $leaf -Force).Count -ne 0) { throw "IREE _mlir_libs holds files before its junction: $leaf" }
            Remove-Item -LiteralPath $leaf -Force
        }
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
        $null = New-Item -ItemType Directory -Path $target -Force
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $leaf) -Force
        $null = New-Item -ItemType Junction -Path $leaf -Target $target
    }
}

# clang-cl's forwarded baseline -march overrides /arch; only the dispatched AVX512 kernels get explicit feature flags.
function Set-IreeX86KernelCmakeFlags {
    param([Parameter(Mandatory)][string]$SourceDir)
    $path = Join-Path $SourceDir 'runtime/src/iree/builtins/ukernel/arch/x86_64/CMakeLists.txt'
    $header = '(?m)^(iree_select_compiler_opts\(IREE_UK_COPTS_X86_64_AVX512_BASE\r?\n)'
    $features = @('f', 'vl', 'cd', 'bw', 'dq')
    $flags = @($features | ForEach-Object { '    "/clang:-mavx512{0}"' -f $_ })
    $block = "  CLANG_CL`n" + ($flags -join "`n") + "`n"
    $tail = '  CLANG_OR_GCC\r?\n' +
        (($features | ForEach-Object { '    "-mavx512' + $_ + '"\r?\n' }) -join '') +
        '  MSVC_OR_CLANG_CL\r?\n    "/arch:AVX512"\r?\n\)'
    $ready = $header + '  CLANG_CL\r?\n' +
        (($flags | ForEach-Object { [regex]::Escape($_) + '\r?\n' }) -join '') + $tail
    if (-not (Invoke-InlineRegexPatch -Path $path -Pattern ($header + '(?=' + $tail + ')') `
                -Replacement ('${1}' + $block) -SkipIfMatch $ready -Require -Quiet `
                -Description 'IREE dispatched AVX512 base: explicit clang-cl feature flags')) {
        throw 'IREE AVX512 base options layout changed; explicit clang-cl kernel flags were not applied.'
    }
}

# rocm lane only: HIP HAL driver + rocm compiler target. @() on cpu/nvidia/cross keeps their configure unchanged.
function Get-IreeRocmCmakeArgs {
    param([Parameter(Mandatory)][hashtable]$GpuEnv, [bool]$Cross)
    if (-not $GpuEnv.HasRocm -or $Cross) { return @() }
    # The empty chip skips upstream's configure-time rocminfo probe (Windows ROCm has no rocminfo).
    return @('-DIREE_HAL_DRIVER_HIP=ON', '-DIREE_ROCM_TEST_TARGET_CHIP=', '-DIREE_TARGET_BACKEND_ROCM=ON')
}

# The HIP driver dlopens only amdhip64.dll, but TheRock and Adrenalin ship amdhip64_7/_6.dll; its path loop needs a per-name reset.
function Invoke-IreeHipDylibNamePatch {
    param([Parameter(Mandatory)][string]$Path)
    [void](Invoke-InlineRegexPatch -Path $Path -Require -SkipIfMatch '"amdhip64_7\.dll",' `
            -Pattern '(?m)^([ \t]*)"amdhip64\.dll",(\r?\n)' `
            -Replacement '$1"amdhip64_7.dll",$2$1"amdhip64_6.dll",$2$1"amdhip64.dll",$2' `
            -Description 'IREE HIP driver: try amdhip64_7.dll / amdhip64_6.dll before amdhip64.dll')
    if ([System.IO.File]::ReadAllText($Path) -notmatch '"amdhip64_7\.dll",') {
        throw "IREE HIP dylib name list not patched in $Path (upstream layout changed?) -- the hip driver would find no HIP runtime on Windows"
    }
    $resetDone = 'iree_string_builder_reset\(&path_builder\);\r?\n[ \t]*// Join the directory with a system specific library name\.'
    [void](Invoke-InlineRegexPatch -Path $Path -Require -SkipIfMatch $resetDone `
            -Pattern '(?m)^([ \t]*)(// Join the directory with a system specific library name\.)(\r?\n)' `
            -Replacement '${1}iree_string_builder_reset(&path_builder);${3}${1}${2}${3}' `
            -Description 'IREE HIP driver: one --hip_dylib_path candidate per name (reset the path builder)')
    if ([System.IO.File]::ReadAllText($Path) -notmatch $resetDone) {
        throw "IREE HIP dylib search-path loop not patched in $Path (upstream layout changed?) -- every name after the first would be tried as concatenated paths"
    }
}

# The rocm target's default ocml/ockl download points at a deleted repository; the pinned TheRock tree ships both.
function Get-IreeRocmDeviceBitcodeArg {
    param([Parameter(Mandatory)][string]$CMakeListsPath, [Parameter(Mandatory)][string]$BitcodeDir)
    if ([System.IO.File]::ReadAllText($CMakeListsPath) -notmatch 'set\(IREE_TARGET_BACKEND_ROCM_DEVICE_BC_PATH\s') {
        throw "IREE's rocm plugin no longer takes IREE_TARGET_BACKEND_ROCM_DEVICE_BC_PATH ($CMakeListsPath) -- re-derive where it reads ocml/ockl from"
    }
    $missing = @('ocml.bc', 'ockl.bc' | Where-Object { -not (Test-Path -LiteralPath (Join-Path $BitcodeDir $_) -PathType Leaf) })
    if ($missing) { throw "IREE rocm target: $($missing -join ', ') missing under $BitcodeDir -- the rocm layer ships no device bitcode" }
    return "-DIREE_TARGET_BACKEND_ROCM_DEVICE_BC_PATH=$($BitcodeDir -replace '\\', '/')"
}

# v3.12.0's profile statistics sink divides 128-bit integers (__udivti3), which lld-link finds only in compiler-rt's builtins.
function Get-IreeCompilerRtCmakeArgs {
    param([Parameter(Mandatory)][string]$Arch)
    $clang = Get-Command 'clang-cl' -ErrorAction SilentlyContinue
    if (-not $clang) { throw 'IREE: clang-cl is not on PATH, so there are no compiler-rt builtins to link' }
    $want = (Get-ClangTargetTriple -Arch $Arch) -replace '-.*$', ''
    $lib = @(Find-InstalledCompilerRtLibrary -LlvmRoot (Split-Path (Split-Path $clang.Source)) -LibraryName "clang_rt.builtins-$want.lib")
    if ($lib.Count -eq 0) { throw "IREE: no clang_rt.builtins-$want.lib beside $($clang.Source); the runtime tools would fail to link on __udivti3" }
    $path = $lib[0].FullName -replace '\\', '/'
    return @("-DCMAKE_EXE_LINKER_FLAGS=$path", "-DCMAKE_SHARED_LINKER_FLAGS=$path", "-DCMAKE_MODULE_LINKER_FLAGS=$path")
}

# CleanEggInfo deletes the egg-info its own build just made on Windows paths; a configure rewrites setup.py, so every pass re-applies this.
function Edit-IreeCleanEggInfo {
    param([Parameter(Mandatory)][string]$BuildDir)
    foreach ($setupPy in @((Join-Path $BuildDir 'compiler\setup.py'), (Join-Path $BuildDir 'runtime\setup.py'))) {
        if (Invoke-InlineRegexPatch -Path $setupPy -Pattern 'shutil\.rmtree\(d, ignore_errors=True\)' `
                -Replacement 'print(f"kataglyphis: keeping fresh egg-info {d}")' -Quiet) {
            Write-Host "Neutralized CleanEggInfo rmtree in $setupPy"
        }
    }
}

# The configure args for the cp3XYt twins: the GIL pass's, Python pointed at the free-threaded venv, and no abi3, which X.Yt cannot load.
function Get-IreeFreeThreadedCmakeArgs {
    param([Parameter(Mandatory)][string[]]$CmakeExtra, [Parameter(Mandatory)][hashtable]$Python, [Parameter(Mandatory)][string]$NumPyIncludeDir,
        # The cross lane's: CMake 4.4.5's FindPython empties Python_SOABI there, and nanobind reads SKBUILD_SOABI before it.
        [string]$Soabi = '')
    # Upstream turns abi3 on unless SOABI starts cpython-NNt, which Windows' cpXYt-win_amd64 never does (CMakeLists.txt:782-791).
    $abi3Off = @('-DIREE_ENABLE_PYTHON_STABLE_ABI=OFF', '-DMLIR_ENABLE_PYTHON_STABLE_ABI=OFF')
    # FindPython's search can miss a staged python3t.lib on the cross lane, so a present library is named outright; see docs/windows-builds.md.
    $stableLib = (Join-Path (Split-Path -Parent $Python.Lib) 'python3t.lib') -replace '\\', '/'
    $stableAbi = @(if (Test-Path -LiteralPath $stableLib -PathType Leaf) { "-DPython3_SABI_LIBRARY=$stableLib", "-DPython_SABI_LIBRARY=$stableLib" })
    # nanobind caches the GIL pass's .cpXY-win_amd64.pyd suffix, which X.Yt never imports; -U makes it ask the venv again.
    return @($CmakeExtra | Where-Object { $_ -notmatch '^-DPython3?_(EXECUTABLE|INCLUDE_DIR|LIBRARY|NumPy_INCLUDE_DIR)=' }) +
        @(Get-PythonCMakeHintArgs -Python $Python -Prefix @('Python3', 'Python') -ForwardSlash -NumPyIncludeDir $NumPyIncludeDir) +
        $stableAbi + $abi3Off + @('-UNB_SUFFIX', '-UNB_SUFFIX_S') + @(if ($Soabi) { "-DSKBUILD_SOABI=$Soabi" })
}

# The cp3XYt-<tag> SOABI of the target's free-threaded CPython, from its import library's name.
function Get-IreeTwinSoabi {
    param([Parameter(Mandatory)][string]$Lib, [Parameter(Mandatory)][string]$WheelTag)
    # Split by hand: on Linux pwsh, where the twin's tests run, a backslash is no separator.
    $leaf = ($Lib -split '[\\/]')[-1]
    if ($leaf -notmatch '^python(\d{3,})t\.lib$') { throw "the free-threaded import library $Lib is not a python3XYt.lib, so the twin's SOABI is unknown" }
    return "cp$($Matches[1])t-$WheelTag"
}

# NB_FREE_THREADED=0 builds nanobind without nb_ft.cpp and a module without Py_mod_gil, so the GIL comes back at import.
function Assert-IreeTwinFreeThreadedNanobind {
    param([Parameter(Mandatory)][string]$BuildDir)
    # The library name, not nb_ft.cpp: the GIL pass's abi3 library compiles that file too.
    if (-not (Select-String -LiteralPath (Join-Path $BuildDir 'build.ninja') -Pattern 'nanobind-static(-[a-z0-9]+)*-ft[\\/.]' -Quiet)) {
        throw 'IREE twin: build.ninja builds no nanobind-static-*-ft library, so nanobind configured without free-threading and the module re-enables the GIL'
    }
}

function Add-IreeNinjaTuFlag {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Label, [Parameter(Mandatory)][string]$Flag, [Parameter(Mandatory)][scriptblock]$Include)
    $pick = { param($line) if (& $Include $line) { $Flag } else { '' } }.GetNewClosure()
    [void](Add-NinjaPerTuFlags -NinjaFile (Join-Path $BuildDir 'build.ninja') -Label $Label -Floor 10 -AlreadyTaggedPattern ([regex]::Escape($Flag)) -Select $pick)
}

# Cross only: clang-cl counts as MSVC, so upstream drops each arm_64 ukernel's -march; every configure needs them back per TU, with a floor.
function Update-IreeCrossNinjaFile {
    param([Parameter(Mandatory)][string]$BuildDir)
    $ireeUkFeatureMap = [ordered]@{
        'mmt4d_arm_64_fullfp16' = 'fp16'
        'mmt4d_arm_64_fp16fml'  = 'fp16fml'
        'mmt4d_arm_64_bf16'     = 'bf16'
        'mmt4d_arm_64_dotprod'  = 'dotprod'
        'mmt4d_arm_64_i8mm'     = 'i8mm'
    }
    # -Dasm=__asm__ restores the GNU asm keyword MS compat turns off; a pattern matching nothing would pass silently.
    $ireeNinja = Join-Path $BuildDir 'build.ninja'
    $isArm64Uk = { param($line) $line -match 'ukernel[\\/]arch[\\/]arm_64[\\/]' -and $line -match '\.c\.obj' }
    Add-IreeNinjaTuFlag -BuildDir $BuildDir -Label 'IREE arm_64 ukernel (asm keyword)' -Flag '-Dasm=__asm__' -Include $isArm64Uk
    [void](Add-NinjaArmFeatureFlags -NinjaFile $ireeNinja -Label 'IREE arm_64 ukernel feature' -Floor 5 -FeatureMap $ireeUkFeatureMap -TokenPattern '{0}\.c\.obj' -Include $isArm64Uk)
}

# The cross configure gives the bindings no define, and global flags would recompile every runtime object; see docs/windows-builds.md.
function Add-IreeTwinFreeThreadedDefine {
    param([Parameter(Mandatory)][string]$BuildDir)
    Add-IreeNinjaTuFlag -BuildDir $BuildDir -Label 'IREE twin Python bindings' -Flag '-DPy_GIL_DISABLED=1' -Include {
        param($line) $line -match 'runtime[\\/]bindings[\\/]python[\\/]CMakeFiles[\\/]\S+\.(cc|cpp)\.obj'
    }
}

# The cp3XYt twins of the IREE wheels from the GIL tree, reconfigured, rebuilt where Python reaches and packed per package.
function Invoke-IreeFreeThreadedTwin {
    param(
        [Parameter(Mandatory)][hashtable]$GilPython,
        [Parameter(Mandatory)][object[]]$Package,
        [Parameter(Mandatory)][string[]]$CmakeExtra,
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$InstallDir,
        # Runtime-only for the target: the per-TU ukernel flags come back after the configure, and setup.py packs for --plat-name.
        [switch]$Cross,
        [string]$VenvDir = 'C:\temp\ft-venv-iree'
    )
    $ftPy = New-FreeThreadedBuildPython -GilPython $GilPython -VenvDir $VenvDir -Package pip, wheel, setuptools, numpy
    $numpyInc = (Invoke-ShieldedNative -Label 'numpy include probe (free-threaded)' -CommandLine """$($ftPy.Exe)"" -c ""import numpy; print(numpy.get_include())""" | Select-Object -Last 1)
    $soabi = if ($Cross) { Get-IreeTwinSoabi -Lib $ftPy.Lib -WheelTag (Get-WindowsTargetArchInfo -Arch (Get-WindowsTargetArch)).PythonWheelTag } else { '' }
    $ftArgs = Get-IreeFreeThreadedCmakeArgs -CmakeExtra $CmakeExtra -Python $ftPy -NumPyIncludeDir $numpyInc -Soabi $soabi
    Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $BuildDir -InstallPrefix $InstallDir -ExtraArgs $ftArgs | Out-Null
    if ($Cross) {
        Update-IreeCrossNinjaFile -BuildDir $BuildDir
        Add-IreeTwinFreeThreadedDefine -BuildDir $BuildDir
    }
    Assert-IreeTwinFreeThreadedNanobind -BuildDir $BuildDir
    [void](Assert-NinjaFreeThreadedDefine -BuildDir $BuildDir -Label 'IREE')
    # The GIL pass's abi3 modules (bare _runtime.pyd) are no output now; left in place, the twin would pack them (measured 2026-10-07).
    [void](Invoke-ShieldedNative -Label 'ninja -t cleandead (GIL-only outputs)' -CommandLine "ninja -C ""$BuildDir"" -t cleandead")
    # No -Install: the shipped C:\runtime\iree stays the GIL pass's.
    Invoke-NinjaBuildWithRetry -BuildDir $BuildDir -RetryJobs 1 -MemGBPerJob 2 -LogFile (Get-PersistentBuildLogPath -Name 'iree-build-ft.log' -FallbackDir $BuildDir)
    Edit-IreeCleanEggInfo -BuildDir $BuildDir
    foreach ($pkg in $Package) {
        # setup.py stages its install under build\ beside it; the GIL pass's copy holds the same stale modules.
        Remove-Item -LiteralPath (Join-Path $BuildDir "$($pkg.Dir)\build") -Recurse -Force -ErrorAction SilentlyContinue
        $out = Join-Path $SourceDir "dist-$($pkg.Dir)-ft"
        # pip wheel takes no --plat-name, so a cross twin packs as its GIL wheel does.
        $packArgs = if ($Cross) { "setup.py bdist_wheel -d ""$out""" } else { "-m pip wheel . --no-deps --no-build-isolation -w ""$out""" }
        [void](Invoke-PythonWheelBuild -Python $ftPy -WorkingDir (Join-Path $BuildDir $pkg.Dir) -DistDir $out `
                -Arguments $packArgs -ModuleName $pkg.Module -FreeThreaded -Distribution $pkg.Dist)
    }
    Remove-Item -LiteralPath $VenvDir -Recurse -Force -ErrorAction SilentlyContinue
}

function Set-IreeGenrulePython {
    param([string]$SourceDir)
    # Genrules run a bare `python3`, which no Windows image has, and v3.13.0 added one 7,100 edges into the build; a command of another shape fails here.
    foreach ($tree in 'compiler', 'runtime', 'tests', 'samples') {
        $root = Join-Path $SourceDir $tree
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Filter 'CMakeLists.txt') {
            if (-not (Select-String -LiteralPath $file.FullName -SimpleMatch '"python3 ' -Quiet)) { continue }
            [void](Invoke-InlineRegexPatch -Path $file.FullName -Pattern '"python3 \$\(rootpath' `
                    -Replacement '"$${Python3_EXECUTABLE} $$(rootpath' -AssertGone '"python3 ' `
                    -Description 'IREE genrule: the configured Python3_EXECUTABLE, not a bare python3')
        }
    }
}

function Install-IreeSourcePatches {
    param([string]$SourceDir)

    # Upstream adds the x64 MASM trampoline whenever the arch ID MATCHES 64, which "ARM64" does; unconditional, a no-op on amd64.
    $ireeElfCmake = Join-Path $SourceDir 'runtime\src\iree\hal\local\elf\CMakeLists.txt'
    if (Test-Path $ireeElfCmake) {
        [void](Invoke-InlineRegexPatch -Path $ireeElfCmake `
                -SkipIfMatch 'MSVC_C_ARCHITECTURE_ID MATCHES "\^\(x64' `
                -Pattern 'MSVC_C_ARCHITECTURE_ID MATCHES 64 OR MSVC_CXX_ARCHITECTURE_ID MATCHES 64' `
                -Replacement 'MSVC_C_ARCHITECTURE_ID MATCHES "^(x64|X64|AMD64|x86_64)$" OR MSVC_CXX_ARCHITECTURE_ID MATCHES "^(x64|X64|AMD64|x86_64)$"' `
                -AssertGone 'MATCHES 64' `
                -Description 'IREE elf loader: x86_64_msvc.obj only for x64 targets (ARM64 matched "64")')
        # A literal ml64 becomes llvm-ml; -m64 is load-bearing, as llvm-ml defaults to i386 and rejects the .seh_* directives.
        if (-not (Invoke-InlineRegexPatch -Path $ireeElfCmake `
                    -SkipIfMatch 'IREE_MASM_COMPILER' `
                    -Pattern 'COMMAND ml64 ' `
                    -Replacement 'COMMAND ${IREE_MASM_COMPILER} -m64 ' `
                    -AssertGone 'COMMAND ml64 ' `
                    -Description 'IREE elf loader: x86_64_msvc.asm assembled by ${IREE_MASM_COMPILER} (llvm-ml) instead of a literal ml64 (#123)')) {
            if (-not (Select-String -Path $ireeElfCmake -Pattern 'IREE_MASM_COMPILER' -Quiet)) {
                throw "IREE elf CMakeLists: neither the literal ml64 command nor the IREE_MASM_COMPILER form is present -- upstream layout changed (#123); check $ireeElfCmake"
            }
        }
    }
    # Throws when absent rather than fall back to ml64; forward slashes for CMake's string expansion.
    $ireeMasm = Resolve-LlvmMasm
    if (-not $ireeMasm) { throw 'llvm-ml not found on PATH -- the pinned LLVM ships it (bin\llvm-ml.exe); IREE''s x86_64 ELF trampoline would fall back to ml64 (#123)' }
    $ireeMasm = $ireeMasm -replace '\\', '/'

    # A C99 `inline` definition emits no symbol, yet this ukernel is used by address; -fgnu89-inline did not help under clang-cl.
    $ireeI8mm = Join-Path $SourceDir 'runtime\src\iree\builtins\ukernel\arch\arm_64\mmt4d_arm_64_i8mm.c'
    [void](Invoke-InlineRegexPatch -IfPresent -Path $ireeI8mm `
            -SkipIfMatch '(?m)^void\s*\r?\niree_uk_mmt4d_tile_s8s4s32_1x8x16_arm_64_i8mm\(' `
            -Pattern 'IREE_UK_ATTRIBUTE_ALWAYS_INLINE inline void(\s*\r?\n)iree_uk_mmt4d_tile_s8s4s32_1x8x16_arm_64_i8mm\(' `
            -Replacement 'void$1iree_uk_mmt4d_tile_s8s4s32_1x8x16_arm_64_i8mm(' `
            -AssertGone 'ALWAYS_INLINE inline void\s*\r?\niree_uk_mmt4d_tile_s8s4s32_1x8x16_arm_64_i8mm\(' `
            -Description 'IREE ukernel: s8s4s32 1x8x16 i8mm tile is used by address -- plain external definition (C99 inline emitted no symbol)')

    Set-IreeGenrulePython -SourceDir $SourceDir

    return $ireeMasm
}

function Get-IreePythonBuildPlan {
    param([bool]$Cross, [bool]$SkipPython, [hashtable]$BuildPython)

    $pythonBindings = 'OFF'
    # Cross builds iree.runtime with the host interpreter against the target python314.lib; staged and PE-checked, never imported.
    $ireeTargetPy = $null
    $ireeNumpyInc = ''
    if ($Cross -and -not $SkipPython) {
        $ireeTargetPy = Get-TargetBuildPython
        if ($ireeTargetPy.Available) {
            $pythonBindings = 'ON'
            Install-CpythonPip -Python $BuildPython
            Initialize-PythonPlatformTag | Out-Null   # EXT_SUFFIX -> target tag for the .pyd name
            Install-CpythonPipPin -Python $BuildPython -Name wheel, packaging, setuptools, numpy
            $ireeNumpyInc = (Invoke-ShieldedNative -Label 'numpy include probe' -CommandLine """$($BuildPython.Exe)"" -c ""import numpy; print(numpy.get_include())""" | Select-Object -Last 1)
            if (-not $ireeNumpyInc -or -not (Test-Path (Join-Path $ireeNumpyInc 'numpy\arrayobject.h'))) {
                throw "IREE: numpy include dir not usable ('$ireeNumpyInc') -- numpy must be importable by the build interpreter $($BuildPython.Exe) before configure"
            }
            Write-Host "IREE cross: RUNTIME build + iree.runtime python bindings for the target (#133) -- host interpreter $($BuildPython.Exe), TARGET import lib $($ireeTargetPy.Lib); compiler + iree.compiler stay ABSENT"
        } else {
            Write-Host "IREE cross: RUNTIME-ONLY build, python OFF -- no target CPython import lib at $($ireeTargetPy.Lib) (Build-TargetCpython.ps1 did not run?)"
        }
    } elseif ($Cross) {
        Write-Host 'IREE cross: RUNTIME-ONLY build (compiler OFF, python OFF by -SkipPython); host tools first, then the target runtime via IREE_HOST_BIN_DIR (#116)'
    } elseif (-not $SkipPython) {
        # Bindings are expected here: only -SkipPython may turn them off, never a missing interpreter.
        if (-not (Test-Path $BuildPython.Exe)) {
            throw "IREE python bindings expected but source-built CPython is missing at $($BuildPython.Exe) (toolchain layer incomplete? pass -SkipPython for a deliberate no-python build)"
        }
        $pythonBindings = 'ON'
        Install-CpythonPip -Python $BuildPython
        # numpy: required by the runtime bindings at import; nanobind is vendored.
        Install-CpythonPipPin -Python $BuildPython -Name wheel, packaging, setuptools, numpy
    }
    return [pscustomobject]@{ Bindings = $pythonBindings; TargetPython = $ireeTargetPy; NumpyInclude = $ireeNumpyInc }
}

function Install-IreeHostTools {
    param([bool]$Cross, [string]$SourceDir, [string]$BuildType, [string]$EhscInclude, [string]$Masm)

    $ireeHostBinDir = $null
    if ($Cross) {
        # Phase A: host tools, a native runtime-only configure of the same tree (upstream's cross recipe).
        $hostBuildDir   = Join-Path $SourceDir 'build-host'
        $hostInstallDir = Join-Path $hostBuildDir 'install'
        Write-Host 'IREE cross: building HOST tools (native x64, runtime-only) for IREE_HOST_BIN_DIR...'
        $hostArgs = @(
            "-DCMAKE_BUILD_TYPE=$BuildType"
            "-DCMAKE_PROJECT_INCLUDE=$EhscInclude"
            '-DIREE_BUILD_COMPILER=OFF', '-DIREE_BUILD_TESTS=OFF', '-DIREE_BUILD_SAMPLES=OFF'
            '-DIREE_BUILD_PYTHON_BINDINGS=OFF', '-DLLVM_ENABLE_DIA_SDK=OFF'
        )
        $hostArgs += Get-LlvmArchiverCmakeArg
        $hostArgs += Get-IreeCompilerRtCmakeArgs -Arch (Get-WindowsHostArch)
        # The host tools include the x86_64 ELF trampoline.
        $hostArgs += "-DIREE_MASM_COMPILER=$Masm"
        # The helper also swaps in the host's LIB/LIBPATH, or the first try-compile links the arm64 CRT.
        $ireeHostBinDir = Invoke-HostToolCmakeBuild -SourceDir $SourceDir -BuildDir $hostBuildDir -InstallPrefix $hostInstallDir `
            -ExtraArgs $hostArgs -Install -InstallConfig $BuildType -LogName 'iree-host-tools-build.log' -Label 'IREE host tools'
        # The two tools the target build runs, under IREE 3.x's names; a missing one is layout drift, caught before ninja.
        foreach ($tool in @('iree-flatcc-cli.exe', 'iree-c-embed-data.exe')) {
            $toolPath = Join-Path $ireeHostBinDir $tool
            if (-not (Test-Path $toolPath)) { throw "IREE cross: host tool $tool missing in $ireeHostBinDir after the host install (upstream install layout drift?)" }
            # IREE names host tools without .exe and ninja wants that exact file; CreateProcess runs the twin fine.
            Copy-Item -Path $toolPath -Destination (Join-Path $ireeHostBinDir ([IO.Path]::GetFileNameWithoutExtension($tool))) -Force
        }
        Write-Host "IREE cross: host tools ready at $ireeHostBinDir"
    }
    return $ireeHostBinDir
}

function Assert-IreeBuiltBinary {
    param([string]$InstallDir, [bool]$Cross, [string]$PythonBindings, [bool]$Rocm)

    # A real compile and run, not an existence check: on Server Core binaries can exist and still not run.
    $ireeCompile = Join-Path $InstallDir 'bin\iree-compile.exe'
    $ireeRun     = Join-Path $InstallDir 'bin\iree-run-module.exe'
    # Cross lane: the compiler is OFF by design, so only the runtime tool is required.
    $ireeRequiredTools = if ($Cross) { @($ireeRun) } else { @($ireeCompile, $ireeRun) }
    foreach ($tool in $ireeRequiredTools) {
        if (-not (Test-Path $tool)) { throw "IREE install incomplete: $tool missing" }
    }
    # One module for both gates; MLIR ignores whitespace, so the python gate embeds it on one line.
    $gateMlir = @'
func.func @abs(%input : tensor<f32>) -> (tensor<f32>) {
  %result = math.absf %input : tensor<f32>
  return %result : tensor<f32>
}
'@
    if ($Cross) {
        # Static gate: a leaked host tool or an empty install shows in the PE headers; the run proof is the arm64 job's.
        $ireeBinCount = Assert-DirectoryTargetArch -Path (Join-Path $InstallDir 'bin') -Include @('*.exe', '*.dll') -MinCount 1 -Context 'IREE cross (a host tool leaked into the target install?)'
        $absentComponent = if ($PythonBindings -eq 'ON') { 'iree-compile.exe and the iree.compiler python package' } else { 'iree-compile.exe and the iree.compiler / iree.runtime python packages' }
        [void](Write-CompilerAbsentMarker -Root $InstallDir -Component $absentComponent `
            -CompilerReason 'The compiler needs TARGET-arch LLVM libraries (an LLVM cross-built for aarch64-windows; backlog #116/#133) -- not attempted.' `
            -PythonShipped $(if ($PythonBindings -eq 'ON') { 'The iree.runtime python package IS built for the target (#133) and staged as a win_arm64 wheel in C:\runtime\wheels; only iree.compiler is missing.' } else { '' }) `
            -Shipped 'bin\ carries the runtime tools (iree-run-module & co.), lib\ the runtime libraries, include\ the headers.')
        Write-Host ('iree static gate OK (cross lane): {0} target binaries under bin\, all PE machine 0x{1:X4}; iree-compile + python ABSENT by design (#116)' -f $ireeBinCount, (Get-PeMachineType))
    } else {
    $mlirPath = Join-Path $env:TEMP 'iree-gate.mlir'
    $vmfbPath = Join-Path $env:TEMP 'iree-gate.vmfb'
    $gateMlir | Set-Content -Path $mlirPath -Encoding ascii
    [void](Invoke-ShieldedNative -Label 'iree-compile gate' -CommandLine """$ireeCompile"" --iree-hal-target-backends=llvm-cpu ""$mlirPath"" -o ""$vmfbPath""")
    $runOut = (Invoke-ShieldedNative -Label 'iree-run-module gate' -CommandLine """$ireeRun"" --module=""$vmfbPath"" --device=local-task --function=abs --input=f32=-5") | Out-String
    if ($runOut -notmatch 'f32=5') { throw 'iree-run-module gate failed (abs(-5) != 5)' }
    Write-Host 'iree native gate OK (llvm-cpu compile + local-task run, abs(-5)=5)'
    if ($Rocm) {
        # Compile and list only: no GPU in the build container. rocm-checks\IREE.ps1 re-checks the image.
        $hipVmfb = Join-Path $env:TEMP 'iree-gate-hip.vmfb'
        [void](Invoke-ShieldedNative -Label 'iree-compile rocm gate' -CommandLine """$ireeCompile"" --iree-hal-target-device=hip --iree-rocm-target=gfx1201 ""$mlirPath"" -o ""$hipVmfb""")
        if (-not (Test-Path $hipVmfb) -or (Get-Item $hipVmfb).Length -eq 0) { throw 'iree rocm gate: iree-compile produced no gfx1201 vmfb' }
        $driverList = (Invoke-ShieldedNative -Label 'iree-run-module --list_drivers' -CommandLine """$ireeRun"" --list_drivers") | Out-String
        if ($driverList -notmatch '(?m)^\s*hip:') { throw 'iree rocm gate: the hip HAL driver is not compiled into iree-run-module' }
        if (-not [System.Text.Encoding]::Latin1.GetString([System.IO.File]::ReadAllBytes($ireeRun)).Contains('amdhip64_7.dll')) {
            throw 'iree rocm gate: iree-run-module does not carry the amdhip64_7.dll name -- the dylib-name patch did not reach the build'
        }
        Write-Host 'iree rocm gate OK (hip->gfx1201 vmfb, hip driver listed, amdhip64_7.dll lookup compiled in)'
        Remove-Item $hipVmfb -Force -ErrorAction SilentlyContinue
    }
    Remove-Item $mlirPath, $vmfbPath -Force -ErrorAction SilentlyContinue
    }
    return $gateMlir
}

function Invoke-IreePythonWheelStage {
    param([string]$SourceDir, [string]$BuildDir, [hashtable]$Python, [string]$PythonBindings, [bool]$Cross, [bool]$Rocm, [string]$GateMlir)

    # Wheels from the build tree's synthesized packages; --no-build-isolation reuses the ninja objects instead of rebuilding LLVM.
    if ($PythonBindings -eq 'ON') {
        Edit-IreeCleanEggInfo -BuildDir $BuildDir
        if ($Cross) {
            # Cross: only the runtime wheel, built and staged by -CrossStage (win_arm64 tag, PE check), never imported.
            $pkgDir = Join-Path $BuildDir 'runtime'
            if (-not (Test-Path (Join-Path $pkgDir 'setup.py'))) { throw "IREE python package dir missing setup.py: $pkgDir" }
            Write-Host 'Building IREE runtime wheel for the target (cross lane; compiler package ABSENT by design)...'
            Invoke-PythonWheelBuild -Python $Python -WorkingDir $pkgDir -Arguments 'setup.py bdist_wheel' -ModuleName 'iree.runtime' -NoDeps -CrossStage | Out-Null
        } else {
        foreach ($pkg in @(
            @{ Dir = 'compiler'; Module = 'iree.compiler' },
            @{ Dir = 'runtime';  Module = 'iree.runtime' }
        )) {
            $pkgDir = Join-Path $BuildDir $pkg.Dir
            if (-not (Test-Path (Join-Path $pkgDir 'setup.py'))) {
                throw "IREE python package dir missing setup.py: $pkgDir"
            }
            $wheelOut = Join-Path $SourceDir "dist-$($pkg.Dir)"
            Write-Host ("Building IREE $($pkg.Dir) wheel (reusing the ninja build tree); C: has {0:N1} GB free..." -f ((Get-PSDrive C).Free / 1GB))
            Invoke-CpythonPip -Python $Python -Arguments @('wheel', $pkgDir, '--no-deps', '--no-build-isolation', '-w', $wheelOut)
            Install-StagedPythonWheel -Python $Python -SourceDir $wheelOut -ModuleName $pkg.Module | Out-Null
        }
        }
        # Native only: compile through the python compiler, run on the python runtime, proving the wheels interoperate.
        if (-not $Cross) {
        $pyGate = Join-Path $env:TEMP 'iree-py-gate.py'
        @"
import numpy as np
import iree.compiler.tools as tools
import iree.runtime as rt
MLIR = '$($GateMlir -replace '\s+', ' ')'
vmfb = tools.compile_str(MLIR, target_backends=["llvm-cpu"])
module = rt.load_vm_flatbuffer(vmfb, driver="local-task")
# tensor<f32> inputs must be numpy arrays -- a bare python float dies in the
# VM marshaling layer with FAILED_PRECONDITION (list.c), spike round 10.
value = float(module.abs(np.asarray(-5.0, dtype=np.float32)).to_host())
assert value == 5.0, value
print("iree python gate OK: abs(-5) =", value)
"@ | Set-Content -Path $pyGate -Encoding ascii
        if ($Rocm) {
            # Appended, so the cpu/nvidia gate file stays byte-identical: the wheels carry hip + the rocm plugin.
            Add-Content -Path $pyGate -Encoding ascii -Value @'
drivers = sorted(rt.query_available_drivers())
assert "hip" in drivers, drivers
hip = tools.compile_str(MLIR, target_backends=["rocm"], extra_args=["--iree-rocm-target=gfx1201"])
at = hip.find(b"\x7fELF")
assert at >= 0 and int.from_bytes(hip[at + 18:at + 20], "little") == 224, "no AMDGPU code object in the rocm vmfb"
print("iree python rocm gate OK: hip driver + gfx1201 code object")
'@
        }
        [void](Invoke-ShieldedNative -Label 'IREE python end-to-end gate' -CommandLine """$($Python.Exe)"" ""$pyGate""")
        Remove-Item $pyGate -Force -ErrorAction SilentlyContinue
        }
    }

}

function Get-IreeFreeThreadedTwinPackage {
    param([string]$PythonBindings, [bool]$Cross)

    return @(if ($PythonBindings -eq 'ON') {
            foreach ($pkg in @(@{ Dir = 'compiler'; Dist = 'iree-base-compiler'; Module = 'iree.compiler' }, @{ Dir = 'runtime'; Dist = 'iree-base-runtime'; Module = 'iree.runtime' })) {
                # Cross builds no compiler, so it has no compiler wheel to pair.
                if ($Cross -and $pkg.Dir -eq 'compiler') { continue }
                $plan = Get-FreeThreadedTwinPlan -Distribution $pkg.Dist
                Write-Host $plan.Reason
                if ($plan.Build) { $pkg }
            }
        })
}

$InstallDir = Initialize-SourceBuildScript -InstallDir $InstallDir -ScriptRoot $PSScriptRoot

$IreeVersion = Get-SourceBuildVersion -Value $IreeVersion -EnvironmentVariables @('IREE_VERSION') -DefaultValue 'v3.14.0'

function Get-IreePythonCmakeArgs {
    param([Parameter(Mandatory)]$Plan, [bool]$Cross, [Parameter(Mandatory)]$BuildPython)
    if ($Plan.Bindings -ne 'ON') { return @() }
    # Python bindings fetch nanobind through FetchContent; its subbuild must not rename on the mount.
    $fetch = "-DFETCHCONTENT_BASE_DIR=$($script:IreeFetchBase -replace '\\', '/')"
    # Both prefixes (FindPython3, then nanobind's FindPython), every value given: neither may probe the target.
    if ($Cross) { return @(Get-PythonCMakeHintArgs -Python $Plan.TargetPython -Prefix @('Python3', 'Python') -ForwardSlash -NumPyIncludeDir $Plan.NumpyInclude) + $fetch }
    return @("-DPython3_EXECUTABLE=$($BuildPython.Exe -replace '\\', '/')", $fetch)
}

Write-Host "=== IREE source build ($IreeVersion, Ninja+clang-cl) ==="

# A git clone, as the tarball lacks the submodules; not Invoke-GitClone, whose -Recursive has no --shallow-submodules.
Reset-SourceBuildDirectory -Path $SourceDir
$env:GIT_TERMINAL_PROMPT = '0'
[void](Invoke-ShieldedNative -Label "IREE clone $IreeVersion" -CommandLine "git clone --depth 1 --branch $IreeVersion --shallow-submodules --recurse-submodules --jobs 4 https://github.com/iree-org/iree.git `"$SourceDir`"")
if (-not (Test-Path (Join-Path $SourceDir 'third_party\llvm-project\llvm\CMakeLists.txt'))) {
    throw 'IREE submodules incomplete: third_party/llvm-project missing after clone'
}

$ireeMasm = Install-IreeSourcePatches -SourceDir $SourceDir
Set-IreeX86KernelCmakeFlags -SourceDir $SourceDir

# Also copies pyconfig.h into Include\, where FindPython looks; in-tree CPython keeps it in PC\.
$py = Initialize-ToolchainPythonEnvironment

$buildDir = Resolve-IreeBuildDir -SourceDir $SourceDir
$ireeInstallDir = Join-Path $InstallDir 'iree'

# Cross is runtime-only: host tools build natively for IREE_HOST_BIN_DIR, and the compiler would need target-arch LLVM.
$ireeCross = Test-WindowsCrossTarget
$ireePythonPlan = Get-IreePythonBuildPlan -Cross $ireeCross -SkipPython $SkipPython -BuildPython $py
$pythonBindings = $ireePythonPlan.Bindings

# Neither the CUDA HAL driver (dlopens nvcuda.dll) nor the NVPTX target needs nvcc.
$gpuEnv = Get-GpuEnvironment
$cudaFlag = if ($gpuEnv.HasCuda) { 'ON' } else { 'OFF' }
if ($cudaFlag -eq 'ON') { Write-Host 'NVIDIA lane -> enabling IREE CUDA HAL driver + CUDA target backend (PTX via NVPTX, no nvcc)' }
$ireeRocmArgs = @(Get-IreeRocmCmakeArgs -GpuEnv $gpuEnv -Cross $ireeCross)
$ireeRocm = $ireeRocmArgs.Count -gt 0
if ($ireeRocm) {
    Write-Host 'ROCm lane -> enabling IREE HIP HAL driver + rocm target backend (vendored HIP headers; no TheRock at build time)'
    Invoke-IreeHipDylibNamePatch -Path (Join-Path $SourceDir 'runtime\src\iree\hal\drivers\hip\dynamic_symbols.c')
    $ireeRocmArgs += Get-IreeRocmDeviceBitcodeArg -CMakeListsPath (Join-Path $SourceDir 'compiler\plugins\target\ROCM\CMakeLists.txt') `
        -BitcodeDir (Join-Path $gpuEnv.RocmRoot 'lib\llvm\amdgcn\bitcode')
}

$ireeEhscInclude = (Join-Path $scriptAssetRoot 'patches\iree\enable-ehsc.cmake') -replace '\\', '/'
$ireeHostBinDir = Install-IreeHostTools -Cross $ireeCross -SourceDir $SourceDir -BuildType $BuildType -EhscInclude $ireeEhscInclude -Masm $ireeMasm

$cmakeExtra = @(
    "-DCMAKE_BUILD_TYPE=$BuildType"
    # /EHsc for nanobind; see patches\iree\enable-ehsc.cmake for why it is injected this way.
    "-DCMAKE_PROJECT_INCLUDE=$ireeEhscInclude"
    '-DLLVM_ENABLE_RTTI=ON'
    "-DIREE_BUILD_COMPILER=$(if ($ireeCross) { 'OFF' } else { 'ON' })"
    '-DIREE_BUILD_TESTS=OFF'
    '-DIREE_BUILD_SAMPLES=OFF'
    # BuildTools ships DIA headers but no ATL, so an auto-enabled DIA dies on atlbase.h.
    '-DLLVM_ENABLE_DIA_SDK=OFF'
    "-DIREE_BUILD_PYTHON_BINDINGS=$pythonBindings"
    '-DIREE_HAL_DRIVER_VULKAN=ON'
    "-DIREE_HAL_DRIVER_CUDA=$cudaFlag"
    "-DIREE_TARGET_BACKEND_CUDA=$cudaFlag"
)
$cmakeExtra += @(Get-IreePythonCmakeArgs -Plan $ireePythonPlan -Cross $ireeCross -BuildPython $py)
# Before configure: the junctions must exist before CMake creates the _mlir_libs dirs.
if ($pythonBindings -eq 'ON') { Set-IreeMlirLibsLocal -BuildDir $buildDir }
$cmakeExtra += Get-LlvmArchiverCmakeArg
$cmakeExtra += Get-IreeCompilerRtCmakeArgs -Arch (Get-WindowsTargetArch)
# The cp3XYt twins re-configure this tree after the GIL wheels, so the GIL configure settles first (-Settle).
$ireeTwins = @(Get-IreeFreeThreadedTwinPackage -PythonBindings $pythonBindings -Cross $ireeCross)

# No QNN flags: IREE has no QNN backend; the QAIRT runtime staged below serves ORT's QNN EP.
$qnnSdk = Resolve-QnnSdk -DropDir 'C:\temp\qnn-sdk' -ExpectedSha256 $env:QNN_SDK_ZIP_SHA256
# Unused on cross, where the ARM64 branch never reaches the trampoline command.
$cmakeExtra += "-DIREE_MASM_COMPILER=$ireeMasm"
if ($ireeHostBinDir) { $cmakeExtra += "-DIREE_HOST_BIN_DIR=$($ireeHostBinDir -replace '\\', '/')" }
$cmakeExtra += $ireeRocmArgs

# Phase B (the only phase on amd64): the target configure.
Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $buildDir -InstallPrefix $ireeInstallDir -ExtraArgs $cmakeExtra -Settle:($ireeTwins.Count -gt 0) | Out-Null

# Cross: the arm_64 ukernels' per-TU flags, which every configure of this tree drops again.
if ($ireeCross) { Update-IreeCrossNinjaFile -BuildDir $buildDir }

Write-Host 'Building IREE (LLVM in-tree -- this may take 60-120 minutes)...'
# A persistent log: otherwise it dies with the failed solve, leaving a 50-line tail.
$buildLog = Get-PersistentBuildLogPath -Name 'iree-build.log' -FallbackDir $buildDir
Invoke-NinjaBuildWithRetry -BuildDir $buildDir -RetryJobs 1 -MemGBPerJob 2 -LogFile $buildLog -Install -InstallConfig $BuildType
if ($buildDir -eq $script:IreeBuildRoot) { Assert-IreeBulkOnMount }
# Hit-rate evidence on STDERR - survives the 2MiB step-log clip (backlog #3).
Write-SccacheStatsToStderr -Advanced -RequireRemote

$gateMlir = Assert-IreeBuiltBinary -InstallDir $ireeInstallDir -Cross $ireeCross -PythonBindings $pythonBindings -Rocm $ireeRocm

Invoke-IreePythonWheelStage -SourceDir $SourceDir -BuildDir $buildDir -Python $py -PythonBindings $pythonBindings -Cross $ireeCross -Rocm $ireeRocm -GateMlir $gateMlir

# After every GIL gate, since the twins rebuild this tree's python modules in place.
if ($ireeTwins.Count -gt 0) {
    Invoke-IreeFreeThreadedTwin -GilPython $py -Package $ireeTwins -CmakeExtra $cmakeExtra -SourceDir $SourceDir -BuildDir $buildDir -InstallDir $ireeInstallDir -Cross:$ireeCross
}

Remove-SourceBuildTree -Path $SourceDir, $script:IreeFetchBase, $script:IreeMlirLibsLocal
Clear-IreeBuildTree

if ($qnnSdk) { [void](Copy-QnnRuntime -Sdk $qnnSdk -OrtInstallDir $ireeInstallDir) }

Write-Host '=== IREE source build completed ==='
Write-Host "Artifacts at: $ireeInstallDir"

# Explicit success -- see Complete-SourceBuild in WindowsSourceBuild.Common.psm1 for why.
exit 0
