#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: a real New-PythonAppBundle.ps1 run (it needs CPython and the wheels); the Flet refusal is tested as a function and by its call order.
Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsPythonApp.Common.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsMsix.Common.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.NativeArgs.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsCrossBundle.Common.psm1') -DisableNameChecking -ErrorAction Stop

function New-FletClientFixture([string]$Dir) {
    $null = New-Item -ItemType Directory -Force "$Dir/data/flutter_assets"
    'flet.exe', 'data/flutter_assets/NOTICES.Z' | ForEach-Object { Set-Content "$Dir/$_" "fixture $_" -NoNewline }
    return $Dir
}

Describe 'New-PythonAppBundle launcher and data staging' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/python/New-PythonAppBundle.ps1' -FunctionName @('Initialize-PythonAppBundleWorkspace', 'Initialize-PythonAppBundleIcon', 'New-PythonAppBundleLaunchers', 'Copy-PythonAppBundleData'))
    $script:bundleLaunches = [System.Collections.Generic.List[string]]::new()
    $script:bundleIcons = [System.Collections.Generic.List[string]]::new()
    $script:bundleResourceBuilds = 0
    function Get-PythonAppEntryPoint { @{ serve = 'package:main'; inspect = 'package:inspect' } }
    function New-PythonAppLauncher {
        param([string]$Name, [string]$EntryPoint, [string]$IconResource)
        $script:bundleLaunches.Add("$Name=$EntryPoint")
        $script:bundleIcons.Add($IconResource)
        return "$Name.exe"
    }
    function Resolve-PythonAppPath { param([string]$Root, [string]$Path) Join-Path $Root $Path }
    function New-WindowsIconResource {
        param([string]$PngPath, [string]$WorkDir)
        if (-not (Test-Path -LiteralPath $PngPath -PathType Leaf)) { throw "missing icon: $PngPath" }
        $script:bundleResourceBuilds++
        return (Join-Path $WorkDir 'compiled.res')
    }

    It 'writes only requested launchers and rejects a missing console script' {
        $script:bundleLaunches.Clear()
        $app = @{ distribution = 'fixture'; scripts = @('serve'); data_env = ''; data_dir = '' }
        $wanted = @(New-PythonAppBundleLaunchers -App $app -SitePackages fixture -Bundle fixture -WorkDir fixture -Arch amd64 6>$null)
        Assert-Equal 'serve' ($wanted -join ',')
        Assert-Equal 'serve=package:main' ($script:bundleLaunches -join ',')
        $app.scripts = @('missing')
        Assert-Throws { New-PythonAppBundleLaunchers -App $app -SitePackages fixture -Bundle fixture -WorkDir fixture -Arch amd64 6>$null } -MessagePattern 'declares no console script'
    }

    It 'compiles a configured icon once and passes it to every launcher, while absent icons stay optional' {
        Invoke-InTestDir { param($dir)
            $app = @{ distribution = 'fixture'; scripts = @('serve', 'inspect'); data_env = ''; data_dir = '' }
            Assert-Equal '' (Initialize-PythonAppBundleIcon -App $app -RepoRoot $dir -WorkDir $dir)
            $app['icon'] = ''
            Assert-Throws { Initialize-PythonAppBundleIcon -App $app -RepoRoot $dir -WorkDir $dir } -MessagePattern 'icon must name a file'
            $app['icon'] = 'logo.png'
            Assert-Throws { Initialize-PythonAppBundleIcon -App $app -RepoRoot $dir -WorkDir $dir } -MessagePattern 'missing icon'
            Set-Content -LiteralPath (Join-Path $dir 'logo.png') -Value 'fixture'
            $script:bundleResourceBuilds = 0
            $icon = Initialize-PythonAppBundleIcon -App $app -RepoRoot $dir -WorkDir $dir
            Assert-Equal 1 $script:bundleResourceBuilds
            Assert-Equal (Join-Path $dir 'compiled.res') $icon
            $script:bundleIcons.Clear()
            $null = @(New-PythonAppBundleLaunchers -App $app -SitePackages fixture -Bundle $dir -WorkDir $dir -Arch arm64 -IconResource $icon 6>$null)
            Assert-Equal "$icon,$icon" ($script:bundleIcons -join ',')
        }
    }

    It 'links a provided resource after linker flags and keeps the ARM64 target without changing the no-icon path' {
        Invoke-InTestDir { param($dir)
            $state = New-TestCallState @{ Root = $dir; Argv = @() }
            $prelude = @'
$script:LauncherSource = 'launcher.c'
function Get-ClangTargetTriple { param($Arch) return 'aarch64-pc-windows-msvc' }
function clang-cl { $State.Argv = @($args); $global:LASTEXITCODE = 0 }
'@
            Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsPythonApp.Common.psm1' `
                -FunctionName New-PythonAppLauncher -FixtureState $state -Prelude $prelude -Body { param($fixture)
                    $resource = Join-Path $fixture.Root 'icon file.res'
                    [IO.File]::WriteAllText($resource, 'resource')
                    $base = @{ Name = 'serve'; EntryPoint = 'package:main'; Destination = $fixture.Root;
                        DataEnv = 'DATA'; DataDir = 'share/data'; WorkDir = $fixture.Root; Arch = 'arm64' }
                    $null = New-MutPythonAppLauncher @base -IconResource $resource
                    Assert-TestNativeArgOrder -Arguments $fixture.Argv -First '/SUBSYSTEM:CONSOLE' -Second $resource -Adjacent
                    Assert-True ($fixture.Argv -contains '/clang:--target=aarch64-pc-windows-msvc') 'the cross target remains explicit'
                    $fixture.Argv = @()
                    $null = New-MutPythonAppLauncher @base
                    Assert-False ($fixture.Argv -contains $resource)
                    $header = Join-Path $fixture.Root 'serve.entry.h'
                    Assert-False ((Get-Content -Raw -LiteralPath $header) -match 'FLET_SUBDIR') 'an app without the client keeps the caller''s FLET_VIEW_PATH'
                    $null = New-MutPythonAppLauncher @base -FletClient $true
                    Assert-True (@(Get-Content -LiteralPath $header) -ccontains '#define FLET_SUBDIR L"flet-client\\windows"') 'the launcher names the client in the bundle'
                    $fixture.Argv = @()
                    Assert-Throws -MessagePattern 'icon resource not found' -Body { New-MutPythonAppLauncher @base -IconResource (Join-Path $fixture.Root 'missing.res') }
                    Assert-Equal 0 $fixture.Argv.Count
                }
        }
    }

    It 'checks the project licence before resetting the bundle and then installs the original bytes' {
        Invoke-InTestDir { param($dir)
            $bundle = Join-Path $dir 'bundle'
            New-Item -ItemType Directory -Path $bundle -Force | Out-Null
            $sentinel = Join-Path $bundle 'keep.txt'
            [IO.File]::WriteAllText($sentinel, 'old')
            $app = @{}
            Assert-Throws -MessagePattern 'license_file' -Body { Initialize-PythonAppBundleWorkspace -App $app -RepoRoot $dir -Bundle $bundle }
            $app['license_file'] = 'LICENSE'
            Assert-Throws -MessagePattern 'license not found' -Body { Initialize-PythonAppBundleWorkspace -App $app -RepoRoot $dir -Bundle $bundle }
            [IO.File]::WriteAllText((Join-Path $dir 'LICENSE'), '   ')
            Assert-Throws -MessagePattern 'license is empty' -Body { Initialize-PythonAppBundleWorkspace -App $app -RepoRoot $dir -Bundle $bundle }
            Assert-True (Test-Path -LiteralPath $sentinel) 'invalid inputs must not clear an existing bundle'
            [IO.File]::WriteAllText((Join-Path $dir 'LICENSE'), 'actual terms')
            Initialize-PythonAppBundleWorkspace -App $app -RepoRoot $dir -Bundle $bundle
            Assert-False (Test-Path -LiteralPath $sentinel)
            Assert-Equal 'actual terms' ([IO.File]::ReadAllText((Join-Path $bundle 'LICENSE')))
        }
    }

    It 'wires the validated workspace and generated icon into the actual bundle driver' {
        $commands = Get-TestScriptCommandMap -ScriptPath 'windows/scripts/python/New-PythonAppBundle.ps1' `
            -Name @('Test-PythonAppFletClient', 'Get-PythonAppFletSource', 'Assert-PythonAppFletSource', 'Initialize-PythonAppBundleWorkspace', 'Initialize-PythonAppBundleIcon', 'New-PythonAppBundleLaunchers', 'Copy-PythonAppFletClient') `
            -Order @('Test-PythonAppFletClient', 'Get-PythonAppFletSource', 'Assert-PythonAppFletSource', 'Initialize-PythonAppBundleWorkspace', 'Initialize-PythonAppBundleIcon') `
            -UnconditionalText @{ 'Test-PythonAppFletClient' = 'Test-PythonAppFletClient -App $app -Arch $arch' }
        foreach ($call in 'Test-PythonAppFletClient', 'Get-PythonAppFletSource', 'Assert-PythonAppFletSource', 'Copy-PythonAppFletClient') { Assert-True ($commands.ContainsKey($call)) "$call must be a call in the driver" }
        foreach ($call in 'Assert-PythonAppFletSource', 'Copy-PythonAppFletClient') { Assert-Equal '$fletSource' (Get-TestCommandArguments -Command $commands[$call])['Source'] }
        $arguments = Get-TestCommandArguments -Command $commands['New-PythonAppBundleLaunchers']
        Assert-True ($arguments.ContainsKey('IconResource')) 'the generated resource must reach the launchers'
        Assert-Equal '$launcherIcon' $arguments['IconResource']
        Assert-Equal '$fletClient' $arguments['FletClient']
    }

    It 'copies configured data to its bundle path' {
        Invoke-InTestDir {
            param($dir)
            $source = Join-Path $dir 'input.txt'
            Set-Content -LiteralPath $source -Value 'payload'
            $bundle = Join-Path $dir 'bundle'
            Copy-PythonAppBundleData -App @{ data = @(@{ from = 'input.txt'; to = 'share/data.txt' }) } -RepoRoot $dir -Bundle $bundle 6>$null
            Assert-True (Test-Path (Join-Path $bundle 'share/data.txt'))
            Assert-Equal 'payload' (Get-Content -LiteralPath (Join-Path $bundle 'share/data.txt') -Raw).Trim()
        }
    }

    It 'carries the Flet client on x64 for true or a list that names it, and refuses true on arm64 and any other value' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/python/New-PythonAppBundle.ps1' -FunctionName @('Test-PythonAppPlatformKey', 'Test-PythonAppFletClient'))
        Assert-Equal $false (Test-PythonAppFletClient -App @{ name = 'fixture' } -Arch amd64)
        Assert-Equal $false (Test-PythonAppFletClient -App @{ flet_client = $false } -Arch amd64)
        Assert-Equal $true (Test-PythonAppFletClient -App @{ flet_client = $true } -Arch amd64)
        Assert-Equal $true (Test-PythonAppFletClient -App @{ flet_client = @('linux', 'windows-x64') } -Arch amd64)
        Assert-Equal $false (Test-PythonAppFletClient -App @{ flet_client = @('linux') } -Arch amd64)
        Assert-Equal $false (Test-PythonAppFletClient -App @{ flet_client = @('linux', 'windows-x64') } -Arch arm64)
        Assert-Throws { Test-PythonAppFletClient -App @{ flet_client = $true } -Arch arm64 } -MessagePattern 'no Flet client exists for Windows arm64'
        foreach ($bad in 'yes', 'linux', 1, $null, @(), @('linux', 'macos'), @('linux', 1)) {
            Assert-Throws { Test-PythonAppFletClient -App @{ flet_client = $bad } -Arch amd64 } -MessagePattern 'true, false or a list'
        }
    }

    It 'installs the one chain GenAI wheel where chain_genai names x64, and nothing without the key' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/python/New-PythonAppBundle.ps1' -FunctionName @('Test-PythonAppPlatformKey', 'Get-PythonAppChainWheel', 'Install-PythonAppChainGenAi'))
        Invoke-InTestDir { param($dir)
            $script:genAiCalls = [System.Collections.Generic.List[string]]::new()
            function uv { $script:genAiCalls.Add($args -join ' '); $global:LASTEXITCODE = $script:genAiExit }
            $script:genAiExit = 0
            $wants = @{ App = @{ chain_genai = @('linux', 'windows-x64') }; Arch = 'amd64'; Python = 'python.exe'; WheelDir = $dir }
            Assert-Throws { Install-PythonAppChainGenAi @wants 6>$null } -MessagePattern 'Expected one chain onnxruntime_genai\*\.whl in .*, found 0'
            Set-Content -LiteralPath (Join-Path $dir 'onnxruntime_genai-1.0-cp315-cp315-win_amd64.whl') -Value 'fixture'
            Set-Content -LiteralPath (Join-Path $dir 'onnxruntime-1.0-cp315-cp315-win_amd64.whl') -Value 'fixture'
            Install-PythonAppChainGenAi @wants 6>$null
            Assert-Equal 1 $script:genAiCalls.Count
            Assert-Match '^pip install --python python\.exe --compile-bytecode --no-index --no-deps .*onnxruntime_genai-1\.0-cp315-cp315-win_amd64\.whl$' $script:genAiCalls[0]
            foreach ($app in @{}, @{ chain_genai = $false }, @{ chain_genai = @('linux') }) {
                Install-PythonAppChainGenAi -App $app -Arch amd64 -Python 'python.exe' -WheelDir $dir
            }
            Install-PythonAppChainGenAi -App $wants.App -Arch arm64 -Python 'python.exe' -WheelDir $dir
            Assert-Equal 1 $script:genAiCalls.Count 'no other app and no other platform installs it'
            Assert-Throws { Install-PythonAppChainGenAi -App @{ chain_genai = $true } -Arch arm64 -Python 'python.exe' -WheelDir $dir } -MessagePattern 'no chain GenAI wheel exists for Windows arm64'
            $script:genAiExit = 3
            Assert-Throws { Install-PythonAppChainGenAi @wants 6>$null } -MessagePattern 'chain GenAI wheel failed \(exit 3\)'
        }
    }

    It 'takes the image''s client, or builds the app''s own from the checkout flet_anthology names' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/python/New-PythonAppBundle.ps1' -FunctionName @('Get-PythonAppFletSource'))
        Invoke-InTestDir {
            param($dir)
            $callers = $env:FLET_VIEW_PATH
            $env:FLET_VIEW_PATH = 'C:\image\windows'
            try { Assert-Equal 'C:\image\windows' (Get-PythonAppFletSource -App @{} -RepoRoot $dir -WorkDir $dir -Arch amd64 -Python py) } finally { $env:FLET_VIEW_PATH = $callers }
            Assert-Throws { Get-PythonAppFletSource -App @{ flet_anthology = 'ANThology' } -RepoRoot $dir -WorkDir $dir -Arch amd64 -Python py } -MessagePattern 'names no ANThology checkout'
        }
        $source = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/python/New-PythonAppBundle.ps1')
        Assert-Match '-AppConfig \(Resolve-PythonAppPath \$RepoRoot \$Config\) -AppRoot \$RepoRoot' $source 'the client gets the name and icon of the app.json being packaged'
    }

    It 'refuses a missing or incomplete Flet client and an app without the licence text' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/python/New-PythonAppBundle.ps1' -FunctionName @('Assert-PythonAppFletSource'))
        Invoke-InTestDir { param($dir)
            $app = @{ data = @(@{ from = 'a'; to = 'licenses/flet-LICENSE' }) }
            Assert-Throws { Assert-PythonAppFletSource -App $app -Source '' } -MessagePattern 'needs FLET_VIEW_PATH'
            Assert-Throws { Assert-PythonAppFletSource -App $app -Source $dir } -MessagePattern 'no Flet client file at .*flet\.exe'
            $client = New-FletClientFixture $dir
            Assert-PythonAppFletSource -App $app -Source $client
            foreach ($bare in @{ name = 'fixture' }, @{ data = @(@{ from = 'a'; to = 'b' }) }) {
                Assert-Throws { Assert-PythonAppFletSource -App $bare -Source $client } -MessagePattern 'licenses/flet-LICENSE'
            }
            [IO.File]::WriteAllText((Join-Path $client 'data/flutter_assets/NOTICES.Z'), '')
            Assert-Throws { Assert-PythonAppFletSource -App $app -Source $client } -MessagePattern 'no Flet client file at .*NOTICES\.Z'
        }
    }

    It 'copies the client with its notices and closes its own VC++ imports' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/python/New-PythonAppBundle.ps1' -FunctionName @('Copy-PythonAppFletClient'))
        function Copy-PythonAppRuntimeClosure { param([string]$Runtime, [string[]]$SearchDirectory, [string]$Arch) "$Runtime|$($SearchDirectory -join ',')|$Arch" }
        Invoke-InTestDir { param($dir)
            $closed = Copy-PythonAppFletClient -Source (New-FletClientFixture (Join-Path $dir 'image')) -Bundle $dir -SearchDirectory 'redist' -Arch amd64
            Assert-Equal "$(Join-Path $dir 'flet-client/windows')|redist|amd64" $closed
            $expected = @{ 'flet-client/windows/flet.exe' = 'flet.exe'; 'flet-client/windows/data/flutter_assets/NOTICES.Z' = 'data/flutter_assets/NOTICES.Z'
                'licenses/flet-client/flutter-NOTICES.Z' = 'data/flutter_assets/NOTICES.Z' }
            foreach ($copy in $expected.GetEnumerator()) { Assert-Equal "fixture $($copy.Value)" ([IO.File]::ReadAllText((Join-Path $dir $copy.Key))) }
        }
    }
}

# A VS tree with an x64 and an arm64 redist, plus the onecore and debug folders the search must pass over.
function New-VcRedistFixture([string]$Dir) {
    $msvc = Join-Path $Dir 'vs/2026/BuildTools/VC/Redist/MSVC/14.51.36014'
    foreach ($rel in 'x64/Microsoft.VC145.CRT', 'x64/Microsoft.VC145.OpenMP', 'x64/Microsoft.VC145.CXXAMP', 'arm64/Microsoft.VC145.CRT',
        'arm64/Microsoft.VC145.OPENMP', 'onecore/x64/Microsoft.VC145.CRT', 'debug_nonredist/x64/Microsoft.VC145.DebugOpenMP') {
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $msvc $rel)
    }
    return $msvc
}

# The '|'-joined full paths of -Leaf under -Root, the form the search results are compared in.
function Join-RedistPath([string]$Root, [string[]]$Leaf) { return (@($Leaf | ForEach-Object { Join-Path $Root $_ }) -join '|') }

Describe 'The VC++ runtime closure finds the OpenMP runtime oneDNN imports' {
    It 'searches the CRT and the OpenMP folder beside it, found or given, and nothing else' {
        Invoke-InTestDir { param($d)
            $msvc = New-VcRedistFixture $d
            $pairs = @(
                @{ Want = Join-RedistPath $msvc 'x64/Microsoft.VC145.CRT', 'x64/Microsoft.VC145.OpenMP'; Got = Get-MsvcRedistRuntimeDirectory -ArchDirectory (Join-Path $msvc 'x64'); Why = 'CXXAMP is not a runtime any import names' }
                @{ Want = Join-RedistPath $msvc 'x64/Microsoft.VC145.CRT', 'x64/Microsoft.VC145.OpenMP'; Got = Get-MsvcRedistSearchPath -PackageArch x64 -VsRoot (Join-Path $d 'vs'); Why = 'the redist CRT, never onecore''s, then OpenMP' }
                @{ Want = Join-RedistPath $msvc 'arm64/Microsoft.VC145.CRT', 'arm64/Microsoft.VC145.OPENMP'; Got = Get-MsvcRedistSearchPath -PackageArch arm64 -CrtDirectory (Join-Path $msvc 'arm64/Microsoft.VC145.CRT') -VsRoot (Join-Path $d 'none'); Why = '-CrtDirectory keeps its OpenMP sibling, matched without case' }
            )
            foreach ($pair in $pairs) { Assert-Equal $pair.Want (@($pair.Got) -join '|') $pair.Why }
            Assert-Equal 0 @(Get-MsvcRedistRuntimeDirectory -ArchDirectory (Join-Path $d 'missing')).Count 'a missing redist offers nothing'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $d 'onecore-only/vs/VC/Redist/MSVC/14.51/onecore/x64/Microsoft.VC145.CRT')
            foreach ($root in 'none', 'onecore-only/vs') {
                Assert-Throws { Get-MsvcRedistSearchPath -PackageArch x64 -VsRoot (Join-Path $d $root) } -MessagePattern 'No x64 VC\+\+ redist CRT directory'
            }
        }
    }

    It 'puts vcomp140.dll beside python.exe when the DNNL runtime imports it' {
        Invoke-InTestDir { param($d)
            $msvc = New-VcRedistFixture $d
            $runtime = Join-Path $d 'bundle/runtime'
            $pe = [ordered]@{
                (Join-Path $msvc 'x64/Microsoft.VC145.CRT/vcruntime140.dll') = 'KERNEL32.dll'
                (Join-Path $msvc 'x64/Microsoft.VC145.OpenMP/vcomp140.dll') = 'KERNEL32.dll'
                (Join-Path $runtime 'python.exe') = 'VCRUNTIME140.dll'
                (Join-Path $runtime 'Lib/site-packages/onnxruntime/capi/dnnl.dll') = 'VCOMP140.DLL'
            }
            foreach ($path in $pe.Keys) { New-OrtTestPe -Path $path -Import @($pe[$path]) }
            $search = Get-MsvcRedistSearchPath -PackageArch x64 -VsRoot (Join-Path $d 'vs')
            $names = (Copy-PythonAppRuntimeClosure -Runtime $runtime -SearchDirectory $search -Arch amd64 | Split-Path -Leaf | Sort-Object) -join ' '
            Assert-Equal 'vcomp140.dll vcruntime140.dll' $names 'the loader looks in the application directory'
        }
    }

    It 'hands the bundle driver''s closure that search path, and every product closure the OpenMP folder too' {
        $driver = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/python/New-PythonAppBundle.ps1'))
        Assert-True ($driver.Contains('$vcSearch = @(Get-MsvcRedistSearchPath -PackageArch $packageArch -CrtDirectory $VcRuntimeDir)')) 'resolved once, honouring -VcRuntimeDir'
        Assert-True ($driver.Contains('Copy-PythonAppRuntimeClosure -Runtime $runtime -SearchDirectory $vcSearch ')) 'and searched whole'
        Invoke-InTestDir { param($d)
            $redist = Join-Path $d 'redist'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $redist 'x64/Microsoft.VC145.OpenMP'), (Join-Path $redist 'x64/Microsoft.VC145.CRT')
            Invoke-WithEnv @{ ONNX_ROOT = $null; VCToolsRedistDir = $redist } {
                $search = Get-ProductDllSearchPath -Arch amd64 -RuntimeBin (Join-Path $d 'missing')
                Assert-Equal (Join-RedistPath $redist 'x64/Microsoft.VC145.CRT', 'x64/Microsoft.VC145.OpenMP') (@($search) -join '|') 'a DNNL product finds vcomp140.dll'
            }
        }
    }
}
