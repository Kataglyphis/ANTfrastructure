#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# Builds a consumer's Python app into a relocatable folder and proves it runs; see docs/python-app-bundles.md § What the builders do

[CmdletBinding()]
param(
    [string]$RepoRoot = (Get-Location).Path,
    [string]$Config = 'packaging/app.json',
    [string]$WheelDir = 'dist',
    # Empty: dist/windows-<x64|arm64>/bundle.
    [string]$OutDir = '',
    [string]$WorkDir = '',
    [string]$PythonSource = 'C:\temp\cpython',
    # The host build: the runtime itself on amd64, and on a cross lane the interpreter that lays out and compiles the target's.
    [string]$PythonBuild = 'C:\temp\cpython\PCbuild\amd64',
    # The target CPython a cross lane's image installs (Build-TargetCpython.ps1).
    [string]$TargetPython = 'C:\runtime\python',
    [string]$OrtWheelDir = '',
    [string]$VcRuntimeDir = '',
    # amd64 or arm64; empty takes the image's WINDOWS_TARGET_ARCH. arm64 lays the bundle out here and leaves the self-test to the device.
    [string]$TargetArch = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
# WindowsOrtPayload.Common first and top-level: the app module reuses it, and this script calls Assert-ChainOrtTree itself.
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsOrtPayload.Common.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsTargetArch.Common.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsCrossBundle.Common.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsPythonApp.Common.psm1') -Force -DisableNameChecking

# Whether this bundle carries the part -Key names. Windows arm64 has none, so an app names its platforms there instead of getting a bundle that silently lacks it.
function Test-PythonAppPlatformKey {
    param($App, [string]$Key, [string]$Part, [string]$Arch)
    $value = $App.ContainsKey($Key) ? $App[$Key] : $false
    if ($value -is [bool]) {
        $wanted = $value
    } else {
        $known = @('linux', 'windows-x64')
        $bad = @($value | Where-Object { $_ -isnot [string] -or $_ -cnotin $known })
        if ($value -isnot [array] -or $value.Count -eq 0 -or $bad.Count -gt 0) { throw "app.json $Key must be true, false or a list of $($known -join ', ')" }
        $wanted = "windows-$(Get-WindowsPackageArch -Arch $Arch)" -cin $value
    }
    if ($wanted -and $Arch -ne 'amd64') { throw "app.json $Key is true, and no $Part exists for Windows $Arch; list the platforms that have one" }
    return $wanted
}

function Test-PythonAppFletClient {
    param($App, [string]$Arch)
    return Test-PythonAppPlatformKey -App $App -Key 'flet_client' -Part 'Flet client' -Arch $Arch
}

# The image's one wheel that -Filter names; none or two stop the build.
function Get-PythonAppChainWheel {
    param([string]$Dir, [string]$Filter)
    $wheel = @(Get-ChildItem -LiteralPath $Dir -Filter $Filter -File)
    if ($wheel.Count -ne 1) { throw "Expected one chain $Filter in $Dir, found $($wheel.Count)" }
    Write-Host "Chain wheel: $($wheel[0].Name)"
    return $wheel[0]
}

# app.json's optional chain_genai: the image's ONNX Runtime GenAI wheel, which brings its own licence texts.
function Install-PythonAppChainGenAi {
    param($App, [string]$Arch, [string]$Python, [string]$WheelDir)
    if (-not (Test-PythonAppPlatformKey -App $App -Key 'chain_genai' -Part 'chain GenAI wheel' -Arch $Arch)) { return }
    $wheel = Get-PythonAppChainWheel -Dir $WheelDir -Filter 'onnxruntime_genai*.whl'
    & uv pip install --python $Python --compile-bytecode --no-index --no-deps $wheel.FullName | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "installing the chain GenAI wheel failed (exit $LASTEXITCODE)" }
}

# app.json's optional flet_anthology: an ANThology checkout in the repo, whose widgets this build's own client gets, beside the app's name and icon, instead of the image's client.
function Get-PythonAppFletSource {
    param($App, [string]$RepoRoot, [string]$Config, [string]$WorkDir, [string]$Arch, [string]$Python)
    if (-not $App['flet_anthology']) { return $env:FLET_VIEW_PATH }
    $tree = Resolve-PythonAppPath $RepoRoot $App['flet_anthology']
    if (-not (Test-Path -LiteralPath (Join-Path $tree 'packages/anthology_flet/pubspec.yaml') -PathType Leaf)) { throw "app.json flet_anthology names no ANThology checkout: $tree" }
    $client = Join-Path $WorkDir 'flet-client'
    & (Join-Path $PSScriptRoot '..\build\Install-FletClient.ps1') -Arch $Arch -Python $Python -Destination $client -AnthologyTree $tree `
        -AppConfig (Resolve-PythonAppPath $RepoRoot $Config) -AppRoot $RepoRoot | Out-Host
    return Join-Path $client 'windows'
}

# Before the bundle is reset: the client, Flutter's notices, and the app's own copy of Flet's licence, which no Flet wheel carries.
function Assert-PythonAppFletSource {
    param($App, [string]$Source)
    if (-not $Source) { throw "flet_client needs FLET_VIEW_PATH, the image's Flet client (Install-FletClient.ps1)" }
    $empty = @('flet.exe', 'data/flutter_assets/NOTICES.Z' | Where-Object { $file = [IO.FileInfo](Join-Path $Source $_); -not ($file.Exists -and $file.Length) })
    if ($empty.Count -gt 0) { throw "no Flet client file at $(Join-Path $Source $empty[0])" }
    $shipped = @($App['data'] | Where-Object { $_ } | ForEach-Object { $_['to'] })
    if ('licenses/flet-LICENSE' -cnotin $shipped) { throw "flet_client needs Flet's licence text: a data entry to licenses/flet-LICENSE" }
}

# The VC++ DLLs go beside flet.exe: it is a process of its own and does not search runtime\.
function Copy-PythonAppFletClient {
    param([string]$Source, [string]$Bundle, [string[]]$SearchDirectory, [string]$Arch)
    $client = Join-Path $Bundle 'flet-client/windows'
    $texts = Join-Path $Bundle 'licenses/flet-client'
    $null = New-Item -ItemType Directory -Force -Path $client, $texts
    Copy-Item -Path (Join-Path $Source '*') -Destination $client -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $client 'data/flutter_assets/NOTICES.Z') -Destination (Join-Path $texts 'flutter-NOTICES.Z')
    return Copy-PythonAppRuntimeClosure -Runtime $client -SearchDirectory $SearchDirectory -Arch $Arch
}

function Initialize-PythonAppBundleWorkspace {
    param($App, [string]$RepoRoot, [string]$Bundle)
    $license = Resolve-PackageLicense -Path (Get-PythonAppBundleInputPath -App $App -RepoRoot $RepoRoot -Name 'license_file' -Required)
    Initialize-PythonAppDirectory -Path $Bundle -Empty
    $null = Copy-PackageLicense -Path $license -Destination $Bundle
}

function Initialize-PythonAppBundleIcon {
    param($App, [string]$RepoRoot, [string]$WorkDir)
    $png = Get-PythonAppBundleInputPath -App $App -RepoRoot $RepoRoot -Name 'icon'
    if (-not $png) { return '' }
    return New-WindowsIconResource -PngPath $png -WorkDir $WorkDir
}

function New-PythonAppBundleLaunchers {
    param($App, [string]$SitePackages, [string]$Bundle, [string]$WorkDir, [string]$Arch, [string]$IconResource = '', [bool]$FletClient = $false)
    $entryPoints = Get-PythonAppEntryPoint -SitePackages $SitePackages -Distribution $App['distribution']
    $wanted = if ($App.ContainsKey('scripts')) { @($App['scripts']) } else { @($entryPoints.Keys) }
    foreach ($name in $wanted) {
        if (-not $entryPoints.Contains($name)) { throw "$($App['distribution']) declares no console script '$name'" }
        $exe = New-PythonAppLauncher -Name $name -EntryPoint $entryPoints[$name] -Destination $Bundle -DataEnv $App['data_env'] -DataDir $App['data_dir'] -WorkDir $WorkDir -Arch $Arch -IconResource $IconResource -FletClient $FletClient
        Write-Host "  $name -> $($entryPoints[$name]) ($exe)"
    }
    return $wanted
}

function Copy-PythonAppBundleLock {
    param($Item, [string]$RepoRoot, [string]$Bundle)
    $lock = Resolve-PythonAppPath $RepoRoot $Item['lock']
    $names = @(Get-Content -LiteralPath $lock | ForEach-Object { , ($_ -split '\s+' | Where-Object { $_ }) } |
        Where-Object { $_.Count -ge 3 -and -not $_[0].StartsWith('#') } | ForEach-Object { $_[1] })
    if ($names.Count -eq 0) { throw "$($Item['lock']) names no file" }
    $bad = @($names | Where-Object { $_ -ne [IO.Path]::GetFileName($_) -or $_ -match '[\\/]' -or $_ -in '.', '..' })
    if ($bad.Count -gt 0) { throw "$($Item['lock']) names a path, not a file: $($bad -join ', ')" }
    $to = Join-Path $Bundle $Item['to']
    $null = New-Item -ItemType Directory -Force -Path $to
    foreach ($name in @([IO.Path]::GetFileName($lock)) + $names) {
        Copy-Item -LiteralPath (Join-Path (Split-Path $lock -Parent) $name) -Destination (Join-Path $to $name) -Force
        Write-Host "  $($Item['lock']): $name -> $($Item['to'])/$name"
    }
}

# The chain's Windows builds and python.org's own dependencies differ in version, so each has its evidence.
function Copy-PythonAppBundleLicense {
    param($Item, [string]$RepoRoot, [string]$Bundle, [string]$Python, [string]$CatalogueReader)
    & $Python -I $CatalogueReader (Resolve-PythonAppPath $RepoRoot $Item['catalogue']) (Join-Path $Bundle $Item['to']) --platform windows --platform windows-python |
        ForEach-Object { Write-Host "  $($Item['catalogue']): $($Item['to'])/$_" }
    if ($LASTEXITCODE -ne 0) { throw "$($Item['catalogue']): the license texts of its components were not copied (exit $LASTEXITCODE)" }
}

function Copy-PythonAppBundleData {
    param($App, [string]$RepoRoot, [string]$Bundle, [string]$Python, [string]$CatalogueReader)
    foreach ($item in @($App['data'])) {
        if (-not $item) { continue }
        if ($item.ContainsKey('lock')) {
            Copy-PythonAppBundleLock -Item $item -RepoRoot $RepoRoot -Bundle $Bundle
            continue
        }
        if ($item.ContainsKey('catalogue')) {
            Copy-PythonAppBundleLicense -Item $item -RepoRoot $RepoRoot -Bundle $Bundle -Python $Python -CatalogueReader $CatalogueReader
            continue
        }
        $to = Join-Path $Bundle $item['to']
        $null = New-Item -ItemType Directory -Force -Path (Split-Path $to -Parent)
        Copy-Item -LiteralPath (Resolve-PythonAppPath $RepoRoot $item['from']) -Destination $to -Force
        Write-Host "  $($item['from']) -> $($item['to'])"
    }
}

$arch = Get-WindowsTargetArch -Arch $TargetArch
$cross = Test-WindowsCrossTarget -Arch $arch
$packageArch = Get-WindowsPackageArch -Arch $arch
$app = Get-PythonAppConfig -Path (Resolve-PythonAppPath $RepoRoot $Config)
$fletClient = Test-PythonAppFletClient -App $app -Arch $arch
if (-not $OutDir) { $OutDir = "dist/windows-$packageArch/bundle" }
$bundle = Resolve-PythonAppPath $RepoRoot $OutDir
$WorkDir = New-PythonAppWorkDirectory -Path $WorkDir -DefaultName "python-app-$($app['id'])-$arch"
if ($fletClient) {
    $fletSource = Get-PythonAppFletSource -App $app -RepoRoot $RepoRoot -Config $Config -WorkDir $WorkDir -Arch $arch -Python (Join-Path $PythonBuild 'python.exe')
    Assert-PythonAppFletSource -App $app -Source $fletSource
}
Initialize-PythonAppBundleWorkspace -App $app -RepoRoot $RepoRoot -Bundle $bundle
$launcherIcon = Initialize-PythonAppBundleIcon -App $app -RepoRoot $RepoRoot -WorkDir $WorkDir
$hostPython = Join-Path $PythonBuild 'python.exe'
# Host and target come from one CPython tree, so the host reports the target's version and ABI tag.
$pythonVersion = "$(& $hostPython -c 'import sys; print(sys.version.split()[0])')".Trim()
Write-Host "$($app['name']) for $arch$(if ($cross) { ' (cross)' }), CPython $pythonVersion"

# The compiled wheel for the runtime's ABI and platform when there is one: the bundle ships binaries, not source.
$wheels = @(Get-PythonAppWheelFile -Directory (Resolve-PythonAppPath $RepoRoot $WheelDir) |
    Where-Object { (($_.Name -split '-')[0] -replace '[-_.]+', '_').ToLowerInvariant() -eq ($app['distribution'] -replace '[-_.]+', '_').ToLowerInvariant() })
if ($wheels.Count -eq 0) { throw "No $($app['distribution']) wheel in $WheelDir; build it first (Invoke-CiPackaging.ps1)" }
$abiTag = Get-PythonAbiTag -Python $hostPython
$appWheel = Select-PythonAppWheel -Wheels $wheels -AbiTag $abiTag -PlatformTag (Get-PythonWheelTag -Arch $arch)
Write-Host "App wheel: $($appWheel.Name) (runtime ABI $abiTag)"

if (-not $OrtWheelDir) { $OrtWheelDir = @($env:ORT_CHAIN_WHEEL_DIR, $env:PYTHON_WHEELS, 'C:\runtime\wheels') | Where-Object { $_ } | Select-Object -First 1 }
$ortWheel = Get-PythonAppChainWheel -Dir $OrtWheelDir -Filter 'onnxruntime-*.whl'

$chainOpenCv = $app.ContainsKey('chain_opencv') -and $app['chain_opencv']
$runtime = Join-Path $bundle 'runtime'
$sitePackages = Join-Path $runtime 'Lib\site-packages'
Write-Host '== runtime'
if ($cross) {
    $python = New-PythonAppCrossRuntime -TargetPython $TargetPython -SourceDir $PythonSource -HostPython $hostPython -Arch $arch -WorkDir $WorkDir -Destination $runtime
} else {
    $python = New-PythonAppRuntime -SourceDir $PythonSource -BuildDir $PythonBuild -Destination $runtime
}

Write-Host '== packages'
if ($cross) {
    $exclude = @('onnxruntime') + @(if ($chainOpenCv) { 'opencv-python' })
    Install-PythonAppCrossPackage -HostPython $hostPython -SitePackages $sitePackages -RepoRoot $RepoRoot -AppWheel $appWheel.FullName -Extras $app['extras'] `
        -OrtWheel $ortWheel.FullName -WorkDir $WorkDir -Platform (Get-ClangTargetTriple -Arch $arch) -PythonVersion (($pythonVersion -split '\.')[0..1] -join '.') -Exclude $exclude
} else {
    Install-PythonAppPackage -Python $python -RepoRoot $RepoRoot -AppWheel $appWheel.FullName -Extras $app['extras'] -OrtWheel $ortWheel.FullName -WorkDir $WorkDir
}
Install-PythonAppChainGenAi -App $app -Arch $arch -Python $python -WheelDir $OrtWheelDir

if ($chainOpenCv) {
    Write-Host '== chain OpenCV (no Media Foundation, unlike PyPI cv2)'
    $cv2Args = @{ Python = $python; SitePackages = $sitePackages; Arch = $arch }
    if ($cross) { $cv2Args['HostPython'] = $hostPython; $cv2Args['Source'] = Join-Path $TargetPython 'Lib\site-packages\cv2' }
    $cv2Copied = @(Install-PythonAppChainOpenCv @cv2Args)
    Write-Host "  cv2\bin: $($cv2Copied.Count) DLL(s)"
    # cv2\bin carries the image's GPL FFmpeg, which ships only with its texts and source offer.
    $offer = @(Copy-PythonAppFfmpegOffer -Bundle $bundle)
    Write-Host "  FFmpeg source offer: $($offer.Count) file(s) under licenses"
}

Write-Host '== launchers'
$wanted = @(New-PythonAppBundleLaunchers -App $app -SitePackages $sitePackages -Bundle $bundle -WorkDir $WorkDir -Arch $arch -FletClient $fletClient -IconResource $launcherIcon)

Write-Host '== data'
$catalogueReader = Join-Path $PSScriptRoot '..\..\..\linux\scripts\06-packaging\third_party_notices_catalogue.py'
Copy-PythonAppBundleData -App $app -RepoRoot $RepoRoot -Bundle $bundle -Python $hostPython -CatalogueReader $catalogueReader

Write-Host '== VC++ runtime closure'
$vcSearch = @(Get-MsvcRedistSearchPath -PackageArch $packageArch -CrtDirectory $VcRuntimeDir)
$copied = @(Copy-PythonAppRuntimeClosure -Runtime $runtime -SearchDirectory $vcSearch -Arch $arch)
Write-Host "  copied: $(@($copied | ForEach-Object { Split-Path $_ -Leaf }) -join ', ')"
if ($fletClient) {
    Write-Host "== Flet client: $fletSource, under flet-client\windows"
    $fletCopied = @(Copy-PythonAppFletClient -Source $fletSource -SearchDirectory $vcSearch -Bundle $bundle -Arch $arch)
    Write-Host "  copied beside it: $(@($fletCopied | ForEach-Object { Split-Path $_ -Leaf }) -join ', ')"
}
$null = Copy-MsvcRuntimeNotice -Root $bundle

Write-Host '== import walk: every DLL a binary imports ships in the bundle or with Windows'
& (Join-Path $PSScriptRoot '..\build\Test-TargetArch.ps1') -Path $bundle -Arch $arch -ImportWalk -Standalone -MinInspected 20

Write-Host '== G6: ONNX Runtime is the chain build'
$null = Assert-ChainOrtTree -Root $bundle -OrtDirectory (Join-Path $sitePackages 'onnxruntime\capi') -WaiveUnresolved

if ($cross) {
    # No emulation runs an arm64 binary on this host: the device runs the checker, so it travels beside the bundle.
    Write-Host '== self-test: deferred to the device'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Test-PythonAppSelfTest.ps1') -Destination (Split-Path $bundle -Parent)
    $report = "deferred to the $arch device: Test-PythonAppSelfTest.ps1 -Bundle <bundle> -Command $(@($app['self_test']) -join ',')"
} else {
    Write-Host '== self-test'
    $report = Invoke-PythonAppSelfTest -Bundle $bundle -Command $app['self_test'] -Root $bundle
}

$manifest = [ordered]@{
    name = $app['name']
    arch = $arch
    wheel = $appWheel.Name
    ort_wheel = $ortWheel.Name
    python = $pythonVersion
    scripts = $wanted
    self_test = $report
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $bundle 'bundle.json') -Encoding utf8
Write-Host "Bundle ready: $bundle"
