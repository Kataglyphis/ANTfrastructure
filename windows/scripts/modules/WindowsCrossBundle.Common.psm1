#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# Apart from WindowsTargetArch.Common, which every media stage mounts; see docs/windows-cross-builds.md § Consumer cross lanes

Set-StrictMode -Version Latest

foreach ($sibling in 'WindowsTargetArch.Common', 'WindowsMsvcRuntimeNotice.Common', 'WindowsMsiLicense.Common', 'WindowsScripts.Shared') {
    Import-Module (Join-Path $PSScriptRoot "$sibling.psm1") -DisableNameChecking -ErrorAction Stop
}

# Where the family images install the media stack's DLLs, for the target arch of the image.
$script:ImageRuntimeBin = 'C:\runtime\bin'
$script:VsRoot = @('C:\Program Files (x86)\Microsoft Visual Studio', 'C:\Program Files\Microsoft Visual Studio')
# vcomp140.dll, the OpenMP runtime oneDNN and torch import, ships in Microsoft.VC*.OpenMP, not in the CRT folder.
$script:MsvcRedistFolderPattern = '^Microsoft\.VC\d+\.(CRT|OpenMP)$'
$script:LicenseTextPattern = '(^|/)licenses/|(^|/)(licen[cs]e|copying|notice|cc-by)[^/]*$|\.(licen[cs]e|notice)$'

<#
.SYNOPSIS
    The redistributable VC++ runtime folders in -ArchDirectory (a redist's x64 or arm64 folder): CRT and OpenMP.
#>
function Get-MsvcRedistRuntimeDirectory {
    param([Parameter(Mandatory)][string]$ArchDirectory)
    return @(Get-ChildItem -LiteralPath $ArchDirectory -Directory -ErrorAction SilentlyContinue |
            Where-Object Name -Match $script:MsvcRedistFolderPattern | Sort-Object Name | ForEach-Object FullName)
}

<#
.SYNOPSIS
    The VC++ runtime folders a closure searches without a VS developer shell: -CrtDirectory, else the newest toolset's redist CRT for -PackageArch, plus the OpenMP folder beside it.
#>
function Get-MsvcRedistSearchPath {
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][ValidateSet('x64', 'arm64')][string]$PackageArch,
        [string]$CrtDirectory = '',
        [string[]]$VsRoot = $script:VsRoot
    )

    if (-not $CrtDirectory) {
        $CrtDirectory = Get-ChildItem $VsRoot -Recurse -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match "[\\/]Redist[\\/]MSVC[\\/][^\\/]+[\\/]$PackageArch[\\/]" } |
            Sort-Object { $_.Parent.Parent.Name -as [version] } -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $CrtDirectory) { throw "No $PackageArch VC++ redist CRT directory below $($VsRoot -join ', '); pass -CrtDirectory (to Copy-MsvcRuntime: -RedistDirectory)" }
    # oneDNN's dnnl.dll imports vcomp140.dll, which sits in the OpenMP folder beside the CRT one.
    $beside = @(Get-MsvcRedistRuntimeDirectory -ArchDirectory (Split-Path $CrtDirectory -Parent))
    return [string[]]@(@($CrtDirectory) + $beside | Select-Object -Unique)
}

<#
.SYNOPSIS
    Where a product's DLL closure comes from, in the order Copy-PeImportClosure should search.
.DESCRIPTION
    ONNX_ROOT\bin (the chain's ORT) first, then the image runtime bin, then the toolset's VC++ CRT and OpenMP redist dirs.
    Only existing directories are returned, so a missing variable narrows the search instead of failing it.
#>
function Get-ProductDllSearchPath {
    param([string]$Arch = '', [string]$RuntimeBin = $script:ImageRuntimeBin)
    $packageArch = Get-WindowsPackageArch -Arch $Arch
    $ordered = @(
        if ($env:ONNX_ROOT) { Join-Path $env:ONNX_ROOT 'bin' }
        $RuntimeBin
        if ($env:VCToolsRedistDir) {
            Get-MsvcRedistRuntimeDirectory -ArchDirectory (Join-Path $env:VCToolsRedistDir $packageArch)
        }
    )
    return @($ordered | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
}

<#
.SYNOPSIS
    The CMake configure arguments that make a consumer's build a cross build; empty on the host.
.DESCRIPTION
    Get-CMakeCrossArgs plus -Corrosion (Rust_CARGO_TARGET) and -Vulkan (per-arch Vulkan_LIBRARY), which follow the host otherwise.
#>
function Get-CrossConfigureArgs {
    param(
        [string]$Arch = '',
        [switch]$Corrosion,
        [switch]$Vulkan
    )
    $resolved = Get-WindowsTargetArch -Arch $Arch
    if (-not (Test-WindowsCrossTarget -Arch $resolved)) { return @() }
    $result = [System.Collections.Generic.List[string]]::new()
    foreach ($a in @(Get-CMakeCrossArgs -Arch $resolved)) { $result.Add($a) }
    if ($Corrosion) { $result.Add("-DRust_CARGO_TARGET=$(Get-RustTargetTriple -Arch $resolved)") }
    if ($Vulkan) {
        if ([string]::IsNullOrWhiteSpace($env:VULKAN_SDK)) { throw "-Vulkan needs VULKAN_SDK, and it is unset" }
        $lib = Join-Path $env:VULKAN_SDK (Join-Path (Get-VulkanLibDirName -Arch $resolved) 'vulkan-1.lib')
        if (-not (Test-Path -LiteralPath $lib -PathType Leaf)) {
            throw "No $lib`: the Vulkan SDK carries no $resolved import library (the optional com.lunarg.vulkan.arm64 component)"
        }
        $result.Add("-DVulkan_LIBRARY=$lib")
    }
    return $result.ToArray()
}

<#
.SYNOPSIS
    x64 or arm64: the target as AppxManifest, `wix build -arch` and the VC++ redist directory spell it.
#>
function Get-WindowsPackageArch {
    param([string]$Arch = '')
    return (WindowsTargetArch.Common\Get-WindowsPackageArch -Arch $Arch)
}

<#
.SYNOPSIS
    Copies the DLLs -Path imports, transitively, from -SearchDirectory into -Destination; returns the copies.
.DESCRIPTION
    Static and delay-load imports; pass run-time-loaded DLLs in -Path. Unfound names are left to the device, never guessed.
    First search directory wins; a copied DLL of the wrong machine throws.
#>
function Get-PeImportClosure {
    # The DLLs -Path pulls in from -SearchDirectory (first hit wins), transitively; a name found nowhere there is the OS's.
    param(
        [Parameter(Mandatory)][string[]]$Path,
        [Parameter(Mandatory)][string[]]$SearchDirectory,
        [ValidateSet('amd64', 'arm64')][string]$Arch = 'arm64'
    )
    $index = @{}
    foreach ($dir in $SearchDirectory) {
        foreach ($dll in @(Get-ChildItem -LiteralPath $dir -Filter '*.dll' -File -ErrorAction SilentlyContinue)) {
            $key = $dll.Name.ToLowerInvariant()
            if (-not $index.ContainsKey($key)) { $index[$key] = $dll.FullName }
        }
    }
    $assertMachine = Get-Command Assert-PeTargetMachine
    $resolve = {
        param($name)
        $source = $index[$name.ToLowerInvariant()]
        if ($source) {
            $null = & $assertMachine -Path $source -Arch $Arch -Context "closure DLL imported as $name, which the device could not load"
            return $source
        }
    }.GetNewClosure()
    Get-DllDependencyGraph -Path $Path -SearchDirectory $SearchDirectory -ResolveImport $resolve -SkipImportPattern '' -SystemDirectoryPattern '' |
        ForEach-Object { if ($_.Path) { $_.Path } }
}

function Copy-PeImportClosure {
    param(
        [Parameter(Mandatory)][string[]]$Path,
        [Parameter(Mandatory)][string[]]$SearchDirectory,
        [Parameter(Mandatory)][string]$Destination,
        [ValidateSet('amd64', 'arm64')][string]$Arch = 'arm64'
    )
    $null = New-Item -ItemType Directory -Force -Path $Destination
    $copied = foreach ($source in @(Get-PeImportClosure -Path $Path -SearchDirectory $SearchDirectory -Arch $Arch)) {
        $target = Join-Path $Destination (Split-Path $source -Leaf)
        Copy-Item -LiteralPath $source -Destination $target -Force
        $target
    }
    return @($copied)
}

<#
.SYNOPSIS
    Copies the VC++ runtime DLLs that the binaries below -Root import into -Root, from the redistributable; returns the copies.
.DESCRIPTION
    A clean Windows has no VC++ runtime, and System32's belongs to the building machine. A runtime DLL that a binary imports and that is
    neither in the redistributable nor below -Root throws.
.PARAMETER RedistDirectory
    The redistributable's folders. The default is VCToolsRedistDir's for -Arch or, when the variable is unset, what Get-MsvcRedistSearchPath finds.
.PARAMETER VsRoot
    Where that search looks for Visual Studio.
#>
function Copy-MsvcRuntime {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root, [string[]]$RedistDirectory = @(), [string]$Arch = '', [string[]]$VsRoot = $script:VsRoot)

    $packageArch = Get-WindowsPackageArch -Arch $Arch
    if (-not $RedistDirectory -and $env:VCToolsRedistDir) {
        $RedistDirectory = Get-MsvcRedistRuntimeDirectory -ArchDirectory (Join-Path $env:VCToolsRedistDir $packageArch)
        # Another toolset's runtime may be older than the one this shell builds with.
        if (-not $RedistDirectory) { throw "VCToolsRedistDir='$env:VCToolsRedistDir' holds no $packageArch VC++ runtime; install that target's, or pass -RedistDirectory" }
    }
    if (-not $RedistDirectory) { $RedistDirectory = Get-MsvcRedistSearchPath -PackageArch $packageArch -VsRoot $VsRoot }
    $native = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Include '*.pyd', '*.dll', '*.exe' | ForEach-Object FullName)
    $copied = @(Copy-PeImportClosure -Path $native -SearchDirectory $RedistDirectory -Destination $Root -Arch (Get-WindowsTargetArch -Arch $Arch))
    $present = @($native + $copied | Split-Path -Leaf)
    $missing = @($native | ForEach-Object { Get-PeImportNames -Path $_ -IncludeDelayLoad } | Sort-Object -Unique |
            Where-Object { (Test-MsvcRuntimeDllName $_) -and $_ -notin $present })
    if ($missing.Count -gt 0) { throw "$Root imports $($missing -join ', '), which is not in $($RedistDirectory -join ', ')." }
    return $copied
}

# Headers, CMake and pkg-config packages, import and static libraries: what a build needs and a user of the product never does.
$script:BuildTimePattern = '^(usr/)?(include|lib[^/]*(/[^/]+)?/(cmake|pkgconfig)|share/pkgconfig)/|\.(lib|a)$'

<#
.SYNOPSIS
    Throws when an install tree ships build-time files, naming them (CON299: a bundle shipped 52 gtest and gmock files).
.PARAMETER Allow
    Paths below Root that the product ships on purpose, such as an SDK's include tree.
#>
function Assert-InstallTreeLayout {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [string[]]$Allow = @()
    )
    $base = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\', '/')
    $kept = @($Allow | ForEach-Object { $_.Replace('\', '/').TrimEnd('/') })
    $found = @(Get-ChildItem -LiteralPath $base -File -Recurse | ForEach-Object { $_.FullName.Substring($base.Length + 1).Replace('\', '/') } |
            Where-Object { $_ -match $script:BuildTimePattern } |
            Where-Object { $rel = $_; -not ($kept | Where-Object { $rel -eq $_ -or $rel.StartsWith("$_/") }) })
    if ($found.Count -gt 0) {
        throw "$Root ships $($found.Count) build-time file(s) no user of the product needs: $(($found | Select-Object -First 8) -join ', '). Install only runtime files, or pass -Allow for what the product ships on purpose."
    }
}

<#
.SYNOPSIS
    The license texts of an install tree, as Assert-PackageLicenses takes them: path below -Root -> file.
.DESCRIPTION
    Every file below a licenses folder, and every other file that is named like a license text, such as a model's .NOTICE.
#>
function Get-LicenseTextTable {
    param([Parameter(Mandatory)][string]$Root)
    $texts = [ordered]@{}
    foreach ($file in Get-ChildItem -LiteralPath $Root -Recurse -File) {
        $path = [IO.Path]::GetRelativePath($Root, $file.FullName).Replace('\', '/')
        if ($path -match $script:LicenseTextPattern) { $texts[$path] = $file.FullName }
    }
    return $texts
}

# CPack's own layout: a ZIP holds one folder named like itself, and an MSI's program folder is INSTALL_ROOT.
function Assert-CpackPackageTexts {
    param([Parameter(Mandatory)][string]$Path, [string]$RedistText = '', [Parameter(Mandatory)][Collections.IDictionary]$Text)
    Assert-PackageMsvcRuntimeNotice -Path $Path -RedistText $RedistText
    $prefix = if ([IO.Path]::GetExtension($Path) -ieq '.zip') { "$([IO.Path]::GetFileNameWithoutExtension($Path))/" } else { '' }
    Assert-PackageLicenses -Path $Path -Text $Text -Prefix $prefix -MsiRoot 'INSTALL_ROOT'
}

<#
.SYNOPSIS
    <DistDir>\bundle, the -BuildDir install tree plus the DLLs its binaries import, and <DistDir>\packages, the build's installers.
.DESCRIPTION
    The bundle runs on a clean machine. The installers are the build dir's .msi, .zip and NSIS setups (found by their NSIS header),
    plus an .exe named like one of them; its other .exe files are tests. With -RequireCompleteInstall a DLL the closure has to add throws: the installers pack the
    install tree, so every one of them would lack it.
.PARAMETER PackageCheck
    Checks one finished .msi, .zip or NSIS setup as { param($Path, $RedistText, $Text) }. The default wants every license text of the install tree
    in it, and the MSVC runtime's notice beside the runtime.
.PARAMETER ForbidBuildTimeFiles
    Refuses an install tree with headers, CMake or pkg-config packages or libraries in it (Assert-InstallTreeLayout); AllowBuildTimeFile excepts paths.
.PARAMETER Runner
    Runs cmake as { param($File, [string[]]$Arguments) }; the default throws on a non-zero exit. A build passes its logged runner.
.OUTPUTS
    [pscustomobject] Bundle, Packages, Added (the DLL names the closure copied in) and Installers.
#>
function New-PortableBundle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$DistDir,
        [string]$Configuration = 'Release',
        [string]$Arch = '',
        [string[]]$SearchDirectory = @(),
        [switch]$RequireCompleteInstall,
        [switch]$ForbidBuildTimeFiles,
        [string[]]$AllowBuildTimeFile = @(),
        [scriptblock]$PackageCheck = { param($Path, $RedistText, $Text) Assert-CpackPackageTexts -Path $Path -RedistText $RedistText -Text $Text },
        [scriptblock]$Runner = { param($File, [string[]]$Arguments) & $File @Arguments; if ($LASTEXITCODE) { throw "$File $($Arguments -join ' ') exited $LASTEXITCODE" } }
    )

    $target = Get-WindowsTargetArch -Arch $Arch
    if ($SearchDirectory.Count -eq 0) { $SearchDirectory = @(Get-ProductDllSearchPath -Arch $target) }
    $bundle = Join-Path $DistDir 'bundle'
    $packages = Join-Path $DistDir 'packages'
    foreach ($dir in $bundle, $packages) { if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force } }
    # Out-Host: cmake's install lines must not join this function's result.
    & $Runner 'cmake' @('--install', $BuildDir, '--prefix', $bundle, '--config', $Configuration) | Out-Host
    if ($ForbidBuildTimeFiles) { Assert-InstallTreeLayout -Root $bundle -Allow $AllowBuildTimeFile }
    # Read here, because what the closure adds below reaches the bundle alone, not the installers.
    $texts = Get-LicenseTextTable -Root $bundle

    $bin = Join-Path $bundle 'bin'
    $installed = @(Get-ChildItem -LiteralPath $bin -File | ForEach-Object Name)
    $seeds = @(Get-ChildItem -LiteralPath $bin -File | Where-Object { $_.Extension -in '.exe', '.dll' } | ForEach-Object FullName)
    $added = @(Copy-PeImportClosure -Path $seeds -SearchDirectory $SearchDirectory -Destination $bin -Arch $target |
            ForEach-Object { Split-Path $_ -Leaf } | Where-Object { $_ -notin $installed })
    if ($RequireCompleteInstall -and $added.Count -gt 0) {
        throw "The install tree lacks $($added -join ', '), which its binaries import, so every installer would ship without it: seed the package DLL closure with the binary that imports it."
    }

    # CPack installs the notice itself; a closure-added runtime gets it here.
    $redist = Join-Path $bundle 'licenses\msvc-runtime\Redist.txt'
    if (-not (Test-Path -LiteralPath $redist -PathType Leaf)) { $redist = Copy-MsvcRuntimeNotice -Root $bundle }

    $null = New-Item -ItemType Directory -Force -Path $packages
    $cpack = @(Get-ChildItem -LiteralPath $BuildDir -File | Where-Object { $_.Extension -in '.msi', '.zip' -or ($_.Extension -eq '.exe' -and (Test-NsisSetup $_.FullName)) })
    # A check's own output (a verifier's stdout) must not join this function's result.
    foreach ($installer in $cpack) { & $PackageCheck $installer.FullName $redist $texts | Out-Host }
    $installers = $cpack + @($cpack | ForEach-Object { Join-Path $BuildDir "$($_.BaseName).exe" } | Select-Object -Unique |
            Where-Object { $_ -notin $cpack.FullName -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Get-Item)
    $installers | Copy-Item -Destination $packages
    return [pscustomobject]@{ Bundle = $bundle; Packages = $packages; Added = $added; Installers = @($installers | ForEach-Object Name) }
}

function Get-StagedTestName([System.Collections.IDictionary]$Suite) {
    if ($Suite['Name']) { return [string]$Suite['Name'] }
    return Split-Path -Leaf ([string]$Suite['Source'])
}

# One tests.json entry; args, allowed_skips and debug_crt appear only when the row names them.
function ConvertTo-StagedTestEntry {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Suite)
    if (-not $Suite['Kind']) { throw "The staged suite $(Get-StagedTestName $Suite) names no Kind (gtest, cargo, pytest or exitcode)" }
    $entry = [ordered]@{ exe = Get-StagedTestName $Suite; kind = [string]$Suite['Kind'] }
    if ($Suite.Contains('Args')) { $entry['args'] = [object[]]@($Suite['Args'] | Where-Object { $null -ne $_ }) }
    # Presence, never truthiness: [] refuses every skip, while an entry without the key has none graded.
    if ($Suite.Contains('AllowedSkips')) { $entry['allowed_skips'] = [object[]]@($Suite['AllowedSkips'] | Where-Object { $null -ne $_ }) }
    if ($Suite['DebugCrt']) { $entry['debug_crt'] = [string]$Suite['DebugCrt'] }
    return $entry
}

# Copies one suite under its staged name, plus its .pdb when the row asks; returns the source.
function Copy-StagedTestSuite {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Suite, [Parameter(Mandatory)][string]$Destination)
    $source = [string]$Suite['Source']
    # A crash dump's module+RVA frames get names only from the suite's PDB.
    $pdb = if ($Suite['Pdb']) { [IO.Path]::ChangeExtension($source, '.pdb') }
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "No staged suite at $source" }
    if ($pdb -and -not (Test-Path -LiteralPath $pdb -PathType Leaf)) { throw "No $pdb beside $source" }
    Copy-Item -LiteralPath $source -Destination (Join-Path $Destination (Get-StagedTestName $Suite)) -ErrorAction Stop
    if ($pdb) { Copy-Item -LiteralPath $pdb -Destination $Destination -ErrorAction Stop }
    return $source
}

<#
.SYNOPSIS
    Copies -Directories recursively, then -Files, from -SourceRoot to the same relative paths under -Destination.
.DESCRIPTION
    The sources a staged suite reads at run time, which it finds by walking up from its own directory. / and \ both
    separate a relative path.
#>
function Copy-StagedTestSources {
    [CmdletBinding()]
    param(
        [string]$SourceRoot = '',
        [Parameter(Mandatory)][string]$Destination,
        [string[]]$Directories = @(),
        [string[]]$Files = @()
    )
    $copies = @($Directories | ForEach-Object { @{ Rel = $_; Recurse = $true } }) + @($Files | ForEach-Object { @{ Rel = $_; Recurse = $false } })
    if ($copies.Count -gt 0 -and -not $SourceRoot) { throw 'Copy-StagedTestSources needs -SourceRoot to copy from' }
    foreach ($copy in $copies) {
        $rel = $copy.Rel -replace '[\\/]', [IO.Path]::DirectorySeparatorChar
        $target = Join-Path $Destination $rel
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target)
        Copy-Item -LiteralPath (Join-Path $SourceRoot $rel) -Destination $target -Recurse:$copy.Recurse -Force -ErrorAction Stop
    }
}

<#
.SYNOPSIS
    The staged test tree container-ci-windows.yml's run job downloads: suites, their DLL closure, the runner and tests.json.
.DESCRIPTION
    In this order: -Suites, each with its .pdb when Pdb is set, then the DLLs they import, -Extra, the -DebugSuite with the
    VS-toolset runtimes beside it, -Directories and -Files from -SourceRoot, Invoke-StagedTests.ps1, tests.json. A row is
    @{ Source; Name; Kind; Args; AllowedSkips; Pdb; DebugCrt }, Name defaulting to Source's leaf; its entry carries args,
    allowed_skips and debug_crt only when the row does. See docs/windows-cross-builds.md § Consumer cross lanes.
.PARAMETER Extra
    { param($Tests, $SearchDirectory) } after the closure: stages run-time files and returns the closure paths it copied.
.OUTPUTS
    [pscustomobject] Tests, Staged (the staged suite names), Closure and Manifest (the tests.json entries).
#>
function New-StagedTestTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][System.Collections.IDictionary[]]$Suites,
        [Parameter(Mandatory)][string[]]$SearchDirectory,
        [ValidateSet('amd64', 'arm64')][string]$Arch = 'arm64',
        [scriptblock]$Extra,
        [System.Collections.IDictionary]$DebugSuite,
        [string]$SourceRoot = '',
        [string[]]$Directories = @(),
        [string[]]$Files = @(),
        [string]$VsRuntimeScript = (Join-Path $PSScriptRoot '..' 'build' 'Copy-Arm64VsRuntime.ps1'),
        [string]$RunnerScript = (Join-Path $PSScriptRoot '..' 'build' 'Invoke-StagedTests.ps1')
    )
    $rows = @($Suites) + @(if ($DebugSuite) { $DebugSuite })
    # Before the first copy, so a row without a Kind leaves no half-staged tree behind.
    $manifest = @($rows | ForEach-Object { ConvertTo-StagedTestEntry -Suite $_ })
    Initialize-BuildDirectory -Path $Destination -Empty
    $sources = @(foreach ($suite in $Suites) { Copy-StagedTestSuite -Suite $suite -Destination $Destination })
    $closure = @(Copy-PeImportClosure -Path $sources -SearchDirectory $SearchDirectory -Destination $Destination -Arch $Arch)
    if ($Extra) { $closure += @(& $Extra $Destination $SearchDirectory) }
    # The Debug (ASan) suite cannot run in the container; its VS-toolset runtimes travel beside it, the debug CRT does not.
    if ($DebugSuite) {
        $null = Copy-StagedTestSuite -Suite $DebugSuite -Destination $Destination
        & $VsRuntimeScript -InstallDir $Destination -Flat | Out-Host
    }
    Copy-StagedTestSources -SourceRoot $SourceRoot -Destination $Destination -Directories $Directories -Files $Files
    Copy-Item -LiteralPath $RunnerScript -Destination $Destination -ErrorAction Stop
    ConvertTo-Json -InputObject $manifest -Depth 4 | Set-Content -LiteralPath (Join-Path $Destination 'tests.json') -Encoding utf8
    return [pscustomobject]@{
        Tests = $Destination; Staged = @($rows | ForEach-Object { Get-StagedTestName $_ }); Closure = $closure; Manifest = $manifest
    }
}

Export-ModuleMember -Function Get-CrossConfigureArgs, Get-WindowsPackageArch, Get-MsvcRedistRuntimeDirectory, Get-MsvcRedistSearchPath, Get-ProductDllSearchPath, Copy-MsvcRuntime, Get-PeImportClosure, Copy-PeImportClosure,
    Get-LicenseTextTable, New-PortableBundle, Assert-InstallTreeLayout, New-StagedTestTree, Copy-StagedTestSources
