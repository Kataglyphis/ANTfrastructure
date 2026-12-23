#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the step runners against a real cmake, ctest, clang-tidy, makeappx or signer, which need the Windows image.

$cmakeProductModuleDir = Join-Path (Get-RepoRoot) 'windows' 'scripts' 'modules'
# Unforced, so the runner keeps its copies; the lifted orchestration resolves the build log and step helpers from them.
foreach ($cmakeProductShared in 'WindowsBuild.Common', 'WindowsConfig.Common', 'WindowsCrossBundle.Common') {
    Import-Module (Join-Path $cmakeProductModuleDir "$cmakeProductShared.psm1") -DisableNameChecking
}
Import-Module (Join-Path $cmakeProductModuleDir 'WindowsCMakeProduct.Common.psm1') -Force -DisableNameChecking

# A psd1 literal for a fixture value: tables, lists, strings, numbers, booleans and $null.
function script:ConvertTo-CmakeProductPsd1 {
    param($Value)
    if ($null -eq $Value) { return '$null' }
    if ($Value -is [bool]) { return $(if ($Value) { '$true' } else { '$false' }) }
    if ($Value -is [int]) { return "$Value" }
    if ($Value -is [string]) { return "'$($Value.Replace("'", "''"))'" }
    if ($Value -is [System.Collections.IDictionary]) {
        return '@{ ' + (@($Value.Keys | ForEach-Object { "'$_' = $(ConvertTo-CmakeProductPsd1 -Value $Value[$_])" }) -join '; ') + ' }'
    }
    return '@(' + (@($Value | ForEach-Object { ConvertTo-CmakeProductPsd1 -Value $_ }) -join ', ') + ')'
}

function script:Write-CmakeProductSettings {
    param([string]$Path, [System.Collections.IDictionary]$Config)
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
    Set-Content -LiteralPath $Path -Value (ConvertTo-CmakeProductPsd1 -Value $Config)
}

# Three configurations and every section: release is the product, profile also builds on a cross target and runs the benchmarks.
function script:New-CmakeProductConfig {
    return @{
        Build = @{
            Order = @('debug', 'profile', 'release'); ProductRow = 'release'; CrossConfigurations = @('profile', 'release')
            CrossConfigureArgs = @('Corrosion'); CriticalGates = @('Format', 'Tests'); BuildOutputLogDir = 'logs/build-output'
            EarlyWebDavDownload = $true; Toolchain = @{ Required = @('cmake') }
            Configurations = @{
                debug = @{ BuildDir = 'build-debug'; Preset = 'x64-Debug'; Configuration = 'Debug' }
                profile = @{ BuildDir = 'build-profile'; Preset = 'x64-Profile'; Configuration = 'RelWithDebInfo' }
                release = @{ BuildDir = 'build-release'; Preset = 'x64-Release'; Configuration = 'Release'; ConfigureArgs = @('-DROW=1') }
            }
        }
        Format = @{ Mode = 'check' }
        ClangTidy = @{ Row = 'debug' }
        Tests = @{ Row = 'debug' }
        Coverage = @{ ConfigureArgs = @('-DCOV=ON'); Objects = @('core_test.exe', 'debug_test.exe'); IgnoreRegex = 'third_party' }
        Benchmarks = @{ Row = 'profile'; Exe = 'bench.exe' }
        Bundle = @{ PeHardening = $true }
        WarningCensus = @{ Census = 'census.txt' }
        StageTests = @{
            ConfigureArgs = @('-DSTAGE=1'); CrossConfigureArgs = @('-DSTAGE_CROSS=1')
            Suites = @(
                @{ Row = 'release'; Exe = 'core_test.exe'; Kind = 'gtest'; Args = @('--gtest_brief=1'); AllowedSkips = @() }
                @{ Row = 'release'; Glob = 'fuzz_*.exe'; Kind = 'exitcode'; MissingHint = 'FUZZ=ON' }
                @{ Row = 'release'; Exe = 'cross_only.exe'; Kind = 'exitcode'; CrossOnly = $true }
                @{ Row = 'debug'; Exe = 'debug_test.exe'; Kind = 'gtest' }
            )
            DebugSuite = @{ Row = 'debug'; Suite = 'core_test.exe'; Name = 'core_test-debug.exe' }
        }
        Msix = @{ ManifestTemplate = 'msix/AppxManifest.xml.in'; Logo = 'msix/logo.png'; FileName = 'product-{Version}-{PackageArch}{VariantSuffix}.msix' }
    }
}

# The Pgo section the training tests add: release is trained on two runs and reads its profile from the workspace.
function script:Add-CmakeProductPgo {
    param([System.Collections.IDictionary]$Config)
    $Config['Pgo'] = @{ Row = 'release'; Profile = 'pgo/product.profdata'; ConfigureArgs = @('-DTRAIN=1'); Train = @(@{ Exe = 'bench.exe'; Args = @('--min') }, @{ Exe = 'core_test.exe' }) }
    return $Config
}

# Config written to <Dir>\settings.psd1, then read and checked as the entry reads it.
function script:Read-CmakeProductFixtureSettings {
    param([string]$Dir, [System.Collections.IDictionary]$Config)
    Write-CmakeProductSettings -Path (Join-Path $Dir 'settings.psd1') -Config $Config
    return Read-CmakeProductSettings -RepoRoot $Dir -Path (Join-Path $Dir 'settings.psd1')
}

# A run's state from the fixture settings, with -Options as the entry passes them, x64 unless they say.
function script:New-CmakeProductFixture {
    param([string]$Dir, [System.Collections.IDictionary]$Config, [System.Collections.IDictionary]$Options = @{}, [System.Collections.IDictionary]$Hooks = @{})
    $settings = Read-CmakeProductFixtureSettings -Dir $Dir -Config $Config
    $all = @{ TargetArch = 'x64' }
    foreach ($key in $Options.Keys) { $all[$key] = $Options[$key] }
    return New-CmakeProductState -Settings $settings -RepoRoot $Dir -Options $all -Hooks $Hooks
}

# The plan of a run over Config with Options must be exactly Expected: per step its name, kind, configuration and whether it stops the run.
function script:Assert-CmakeProductPlan {
    param([string]$Dir, [System.Collections.IDictionary]$Config, [System.Collections.IDictionary]$Options, [string[]]$Expected)
    $plan = @(Get-CmakeProductStepPlan -Product (New-CmakeProductFixture -Dir $Dir -Config $Config -Options $Options) | ForEach-Object { "$($_.Name)|$($_.Kind)|$($_.Row)|$($_.Critical)" })
    Assert-Equal ($Expected -join "`n") ($plan -join "`n")
}

# Each case changes a fresh fixture config, and reading it must throw the message after the file's path.
function script:Assert-CmakeProductRefusals {
    param([string]$Dir, [object[]]$Case)
    $path = Join-Path $Dir 'settings.psd1'
    foreach ($entry in $Case) {
        $config = New-CmakeProductConfig
        & $entry.Change $config
        Write-CmakeProductSettings -Path $path -Config $config
        Assert-Throws { Read-CmakeProductSettings -RepoRoot $Dir -Path $path } -MessagePattern ('^' + [regex]::Escape($path) + ' ' + $entry.Pattern)
    }
}

# Each case's Body runs in a fresh test dir against the lifted module functions, with the case's keys in a fresh call state.
function script:Invoke-CmakeProductLiftedCase {
    param([string[]]$FunctionName, [string]$Prelude, [System.Collections.IDictionary[]]$Case, [scriptblock]$Body)
    foreach ($entry in $Case) {
        Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsCMakeProduct.Common.psm1' -FunctionName $FunctionName -Prelude $Prelude `
            -FixtureState (New-TestCallState -Properties $entry) -Body { param($state) Invoke-InTestDir { param($dir) & $Body $state $dir } }
    }
}

# Runs a case: with a Pattern it must throw a message that matches, and without one it must not throw.
function script:Assert-CmakeProductRun {
    param([scriptblock]$Run, [string]$Pattern)
    if ($Pattern) { Assert-Throws $Run -MessagePattern $Pattern } else { & $Run }
}

# An input the packager looks for: a file, a directory in its place, or nothing.
function script:New-CmakeProductInput {
    param([string]$Path, [ValidateSet('file', 'dir', 'none')][string]$Kind)
    if ($Kind -eq 'none') { return }
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
    if ($Kind -eq 'dir') { $null = New-Item -ItemType Directory -Path $Path } else { [IO.File]::WriteAllText($Path, 'fixture') }
}

# A product whose debug build holds the case's profiles, with the case's floor in its Coverage section.
function script:New-CmakeProductCoverageFixture {
    param([string]$Dir, $State)
    $raw = Join-Path $Dir 'build' 'coverage-profiles'
    $null = New-Item -ItemType Directory -Force -Path $raw
    foreach ($name in $State.Profiles) { [IO.File]::WriteAllText((Join-Path $raw $name), 'raw') }
    $coverage = @{ Objects = @('core_test.exe', 'debug_test.exe'); IgnoreRegex = 'third_party' }
    if ($null -ne $State.Floor) { $coverage['MinLinePercent'] = $State.Floor }
    return [pscustomobject]@{
        Workspace = $Dir; Context = $null; LogDir = 'logs'; LlvmBinPath = ''
        Rows = @{ debug = [pscustomobject]@{ BuildPath = (Join-Path $Dir 'build') } }; Settings = @{ Coverage = $coverage }
    }
}

# A lifted step's binary lookup, where State.Missing names the binaries the build lacks, and its log as calls.
function script:Get-CmakeProductResolveStub {
    return @'
function Resolve-TestExecutable { param($BuildRoot, $ExecutableName) if ($State.Missing -contains $ExecutableName) { return $null } Join-Path $BuildRoot $ExecutableName }
function Write-BuildLog { param($Context, $Message) $State.Calls.Add("log $Message") }
'@
}

Describe 'Read-CmakeProductSettings' {

    It 'reads -Path ahead of BUILD_WINDOWS_CONFIG, which beats the consumer''s own file, and keeps the repo root without a workspace variable' {
        Invoke-InTestDir { param($dir)
            $default = Join-Path $dir 'scripts' 'windows' 'Build-Windows.config.psd1'
            $fromEnv = Join-Path $dir 'env.psd1'
            $explicit = Join-Path $dir 'explicit.psd1'
            foreach ($path in $default, $fromEnv, $explicit) { Write-CmakeProductSettings -Path $path -Config (New-CmakeProductConfig) }
            Invoke-WithEnv @{ BUILD_WINDOWS_CONFIG = $null; WORKSPACE_ROOT_ENV = $null } {
                $read = Read-CmakeProductSettings -RepoRoot $dir
                Assert-Equal "$default|$dir" "$($read.ConfigPath)|$($read.WorkspaceRoot)"
                Invoke-WithEnv @{ BUILD_WINDOWS_CONFIG = $fromEnv } {
                    Assert-Equal $fromEnv (Read-CmakeProductSettings -RepoRoot $dir).ConfigPath
                    Assert-Equal $explicit (Read-CmakeProductSettings -RepoRoot $dir -Path $explicit).ConfigPath '-Path wins'
                    Assert-Equal $fromEnv $env:BUILD_WINDOWS_CONFIG 'and puts the variable back'
                }
            }
        }
    }

    It 'refuses an unknown key, a broken configuration or suite entry, a name Build.Order does not list, a staged configuration built after the product, a value outside its choices, a section without a setting it needs, and a broken Pgo training run' {
        Invoke-InTestDir { param($dir)
            Assert-CmakeProductRefusals -Dir $dir -Case @(
                @{ Change = { param($c) $c['Bogus'] = 1 }; Pattern = "sets 'Bogus', which is not a setting of Invoke-CmakeProductBuild\.ps1$" }
                @{ Change = { param($c) $c.Build['Bogus'] = 1 }; Pattern = "sets 'Build\.Bogus', which" }
                @{ Change = { param($c) $c.Build.Configurations.debug['Bogus'] = 1 }; Pattern = "sets 'Build\.Configurations\.debug\.Bogus', which" }
                @{ Change = { param($c) $c.StageTests.DebugSuite['Bogus'] = 1 }; Pattern = "sets 'StageTests\.DebugSuite\.Bogus', which" }
                @{ Change = { param($c) $c.StageTests.Suites[1]['Bogus'] = 1 }; Pattern = "sets 'StageTests\.Suites\[1\]\.Bogus', which" }
                @{ Change = { param($c) $c['Format'] = 'check' }; Pattern = "sets 'Format' to a value Invoke-CmakeProductBuild\.ps1 cannot read as a table$" }
                @{ Change = { param($c) $c.Build.Configurations.profile.Remove('Preset') }; Pattern = 'gives Build\.Configurations\.profile no Preset$' }
                @{ Change = { param($c) $c.StageTests.Suites[0]['Glob'] = '*.exe' }; Pattern = 'gives StageTests\.Suites\[0\] both or neither of Exe and Glob; it needs exactly one$' }
                @{ Change = { param($c) $c.StageTests.Suites[3].Remove('Kind') }; Pattern = 'gives StageTests\.Suites\[3\] no Kind$' }
                @{ Change = { param($c) $c.StageTests.Suites = @() }; Pattern = 'gives StageTests no Suites$' }
                @{ Change = { param($c) $c.Build.Remove('Order') }; Pattern = 'sets no Build\.Order, the configurations in the order they build$' }
                @{ Change = { param($c) $c.Build.Order += 'ghost' }; Pattern = "lists 'ghost' in Build\.Order, which Build\.Configurations does not define$" }
                @{ Change = { param($c) $c.Build.Order = @('debug', 'profile') }; Pattern = "names 'release' in Build\.ProductRow, which Build\.Order does not list$" }
                @{ Change = { param($c) $c['Hooks'] = @{ PreConfigure = @{ ghost = 'Invoke-Nothing' } } }; Pattern = "names 'ghost' in Hooks\.PreConfigure, which Build\.Order does not list$" }
                @{ Change = { param($c) $c['Hooks'] = @{ PostBuild = 'Invoke-Nothing' } }; Pattern = 'sets Hooks\.PostBuild to a value that maps no configuration to a hook$' }
                @{ Change = { param($c) $c.Format.Mode = 'fix' }; Pattern = "sets Format\.Mode to 'fix', which is none of check, rewrite$" }
                @{ Change = { param($c) $c.Build.CriticalGates = @('Bundle') }; Pattern = "sets Build\.CriticalGates to 'Bundle', which is none of Toolchain, Format, ClangTidy, Tests, Coverage, Benchmarks$" }
                @{ Change = { param($c) $c.Remove('Tests') }; Pattern = 'sets Coverage without Tests\.Row, the configuration whose test run it profiles$' }
                @{ Change = { param($c) $c.Coverage.Objects = @() }; Pattern = 'gives Coverage no Objects, the test binaries llvm-cov reads$' }
                @{ Change = { param($c) $c.Coverage['MinLinePercent'] = 'most' }; Pattern = "sets Coverage\.MinLinePercent to 'most', not a number from 0 to 100$" }
                @{ Change = { param($c) $c.Coverage['MinLinePercent'] = 101 }; Pattern = "sets Coverage\.MinLinePercent to '101', not a number from 0 to 100$" }
                @{ Change = { param($c) $c.Build.Remove('BuildOutputLogDir') }; Pattern = 'sets WarningCensus without Build\.BuildOutputLogDir, which it needs$' }
                @{ Change = { param($c) $c.Msix.Remove('FileName') }; Pattern = 'sets Msix without Msix\.FileName, which it needs$' }
                @{ Change = { param($c) $c.StageTests.DebugSuite.Suite = 'other.exe' }; Pattern = "names 'other\.exe' in StageTests\.DebugSuite\.Suite, which no StageTests\.Suites entry stages as its Exe$" }
                @{ Change = { param($c) $c.Build.Order = @('release', 'debug', 'profile') }; Pattern = "names 'debug' in StageTests\.Suites\[3\]\.Row, which Build\.Order builds after Build\.ProductRow 'release'$" }
                @{ Change = { param($c) $c.StageTests.Suites = @($c.StageTests.Suites[0..2]); $c.Build.Order = @('release', 'debug', 'profile') }; Pattern = "names 'debug' in StageTests\.DebugSuite\.Row, which Build\.Order builds after Build\.ProductRow 'release'$" }
                @{ Change = { param($c) $c.Remove('Bundle') }; Pattern = 'sets Msix without Bundle or Hooks\.MsixStage, one of which it needs$' }
                @{ Change = { param($c) (Add-CmakeProductPgo $c).Pgo.Remove('Row') }; Pattern = 'gives Pgo no Row$' }
                @{ Change = { param($c) (Add-CmakeProductPgo $c).Pgo.Remove('Profile') }; Pattern = 'gives Pgo no Profile$' }
                @{ Change = { param($c) (Add-CmakeProductPgo $c).Pgo.Train = @() }; Pattern = 'gives Pgo no Train, the runs that write its profiles$' }
                @{ Change = { param($c) (Add-CmakeProductPgo $c).Pgo.Train[1].Remove('Exe') }; Pattern = 'gives Pgo\.Train\[1\] no Exe$' }
                @{ Change = { param($c) (Add-CmakeProductPgo $c).Pgo.Train[0]['Bogus'] = 1 }; Pattern = "sets 'Pgo\.Train\[0\]\.Bogus', which" }
                @{ Change = { param($c) (Add-CmakeProductPgo $c).Pgo.Row = 'nightly' }; Pattern = "names 'nightly' in Pgo\.Row, which Build\.Order does not list$" }
            )
            $config = New-CmakeProductConfig
            $config.Remove('Bundle')
            $config['Hooks'] = @{ MsixStage = 'Invoke-Nothing' }
            Write-CmakeProductSettings -Path (Join-Path $dir 'settings.psd1') -Config $config
            Assert-Equal 'Invoke-Nothing' (Read-CmakeProductSettings -RepoRoot $dir -Path (Join-Path $dir 'settings.psd1')).Config.Hooks.MsixStage 'a MsixStage hook stands in for the bundle'
        }
    }
}

Describe 'New-CmakeProductState' {

    It 'takes -LogDir, then BUILD_LOG_DIR, then Build.LogDir, then logs; and -FastBuildDir and -LlvmBinPath ahead of the settings' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $config.Build['LogDir'] = 'settings-logs'
            $config.Build['FastBuildDir'] = Join-Path $dir 'fast-settings'
            $config.Build['LlvmBinPath'] = Join-Path $dir 'llvm-settings'
            $leaves = { param($Product) "$($Product.LogDir)|$(Split-Path -Leaf $Product.FastRoot)|$(Split-Path -Leaf $Product.LlvmBinPath)" }
            Invoke-WithEnv @{ BUILD_LOG_DIR = $null } {
                Assert-Equal 'settings-logs|fast-settings|llvm-settings' (& $leaves (New-CmakeProductFixture -Dir $dir -Config $config))
                $cli = @{ LogDir = 'cli-logs'; FastBuildDir = (Join-Path $dir 'fast-cli'); LlvmBinPath = (Join-Path $dir 'llvm-cli') }
                Assert-Equal 'cli-logs|fast-cli|llvm-cli' (& $leaves (New-CmakeProductFixture -Dir $dir -Config $config -Options $cli))
                Invoke-WithEnv @{ BUILD_LOG_DIR = 'env-logs' } {
                    Assert-Equal 'env-logs' (New-CmakeProductFixture -Dir $dir -Config $config).LogDir 'the variable beats the settings'
                    Assert-Equal 'cli-logs' (New-CmakeProductFixture -Dir $dir -Config $config -Options @{ LogDir = 'cli-logs' }).LogDir 'the parameter beats the variable'
                }
                $config.Build.Remove('LogDir')
                Assert-Equal 'logs' (New-CmakeProductFixture -Dir $dir -Config $config).LogDir
            }
        }
    }

    It 'selects configurations in Build.Order whatever the request''s order or case, refuses an unknown one, and builds none under -SkipBuild' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $picked = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Configurations = @('RELEASE,debug') }
            Assert-Equal 'debug,release|debug,release' "$($picked.Selected -join ',')|$($picked.Requested -join ',')"
            Assert-Equal 'debug,profile,release' ((New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Configurations = @('all') }).Selected -join ',')
            $skipped = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ SkipBuild = $true }
            Assert-Equal '|debug,profile,release' "$($skipped.Selected -join ',')|$($skipped.Requested -join ',')" 'nothing builds, but the request stands for the cross check'
            Assert-Throws { New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Configurations = @('ghost') } } -MessagePattern "^Unknown configuration 'ghost'\. Supported values: all, debug, profile, release$"
        }
    }

    It 'builds in place or under the fast dir''s variant subdirectory, with the arch suffix on a cross build''s dirs and the variant suffix on every dir' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $inPlace = New-CmakeProductFixture -Dir $dir -Config $config
            $ws = $inPlace.Workspace
            $release = $inPlace.Rows['release']
            Assert-Equal "$(Join-Path $ws 'build-release')|$(Join-Path $ws 'build-release')|" "$($release.BuildPath)|$($release.WorkspaceBuildPath)|$($inPlace.FastRoot)"
            Assert-Equal "$(Join-Path $ws 'dist' 'windows-x64')|$(Join-Path $ws 'dist' 'windows-x64-tests')" "$($inPlace.DistDir)|$($inPlace.TestsDir)"
            Assert-Equal 'amd64|x64|x86_64|False' "$($inPlace.Arch)|$($inPlace.PackageArch)|$($inPlace.CpackArch)|$($inPlace.IsCross)"
            $fast = Join-Path $dir 'fast'
            $variant = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ FastBuildDir = $fast; Variant = 'gpu-cuda' }
            Assert-Equal (Join-Path $fast 'gpu-cuda') $variant.FastRoot 'each variant gets its own fast subdirectory'
            Assert-Equal "$(Join-Path $fast 'gpu-cuda' 'build-release-gpu-cuda')|$(Join-Path $ws 'build-release-gpu-cuda')" "$($variant.Rows['release'].BuildPath)|$($variant.Rows['release'].WorkspaceBuildPath)"
            Assert-Equal "$(Join-Path $ws 'dist' 'windows-x64-gpu-cuda')|$(Join-Path $ws 'dist' 'windows-x64-tests')|-gpu-cuda" "$($variant.DistDir)|$($variant.TestsDir)|$($variant.VariantSuffix)"
            $cross = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ TargetArch = 'arm64'; FastBuildDir = $fast }
            Assert-Equal "$fast|$(Join-Path $fast 'build-release-arm64')" "$($cross.FastRoot)|$($cross.Rows['release'].BuildPath)"
            Assert-Equal "$(Join-Path $ws 'dist' 'windows-arm64')|$(Join-Path $ws 'dist' 'windows-arm64-tests')" "$($cross.DistDir)|$($cross.TestsDir)"
            Assert-Equal 'arm64|arm64|aarch64|True' "$($cross.Arch)|$($cross.PackageArch)|$($cross.CpackArch)|$($cross.IsCross)"
        }
    }
}

Describe 'New-CmakeProductState PGO' {

    It 'resolves -PgoProfile ahead of Pgo.Profile against the workspace, keeps a rooted one, and builds Pgo.Row alone under -PgoTrain' {
        Invoke-InTestDir { param($dir)
            $config = Add-CmakeProductPgo (New-CmakeProductConfig)
            $plain = New-CmakeProductFixture -Dir $dir -Config $config
            Assert-Equal (Join-Path $plain.Workspace 'pgo' 'product.profdata') $plain.PgoProfile 'Pgo.Profile, under the workspace'
            Assert-Equal (Join-Path $plain.Workspace 'cli.profdata') (New-CmakeProductFixture -Dir $dir -Config $config -Options @{ PgoProfile = 'cli.profdata' }).PgoProfile
            $rooted = Join-Path $dir 'elsewhere' 'given.profdata'
            Assert-Equal $rooted (New-CmakeProductFixture -Dir $dir -Config $config -Options @{ PgoProfile = $rooted }).PgoProfile
            $train = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ PgoTrain = $true; Configurations = @('debug,profile') }
            Assert-Equal 'release|release' "$($train.Selected -join ',')|$($train.Requested -join ',')" 'the instrumented configuration alone, whatever was asked'
            $config.Remove('Pgo')
            Assert-Equal '' (New-CmakeProductFixture -Dir $dir -Config $config).PgoProfile 'no section, no profile'
        }
    }
}

Describe 'Assert-CmakeProductSelection' {

    It 'refuses -PgoTrain without a Pgo section, and with -StageTests, -Coverage, -SkipBuild or a cross build, naming every clash' {
        Invoke-InTestDir { param($dir)
            $config = Add-CmakeProductPgo (New-CmakeProductConfig)
            # The refusal's message, or nothing when the selection stands.
            $refusal = { param([hashtable]$Options) try { Assert-CmakeProductSelection -Product (New-CmakeProductFixture -Dir $dir -Config $config -Options $Options); '' } catch { $_.Exception.Message } }
            $why = '-PgoTrain builds and runs an instrumented Pgo.Row on this host that must not ship, so it takes no'
            Assert-Equal '' (& $refusal @{ PgoTrain = $true })
            Assert-Equal "$why StageTests, Coverage, SkipBuild" (& $refusal @{ PgoTrain = $true; StageTests = $true; Coverage = $true; SkipBuild = $true })
            Assert-Equal "$why -TargetArch arm64" (& $refusal @{ PgoTrain = $true; TargetArch = 'arm64' })
            $config.Remove('Pgo')
            Assert-Match '^-PgoTrain needs a Pgo section in .*settings\.psd1$' (& $refusal @{ PgoTrain = $true })
        }
    }

    It 'refuses on a cross build a configuration outside Build.CrossConfigurations and the benchmarks one without -SkipPerfTests, a switch without its section, and -Coverage on a cross build or without tests' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $all = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ TargetArch = 'arm64' }
            Assert-Throws { Assert-CmakeProductSelection -Product $all } -MessagePattern '^-TargetArch arm64 builds profile with -SkipPerfTests, release, not debug, profile \(third_party/ANTfrastructure/docs/windows-cross-builds\.md\)\.$'
            Assert-CmakeProductSelection -Product (New-CmakeProductFixture -Dir $dir -Config $config -Options @{ TargetArch = 'arm64'; Configurations = @('profile,release'); SkipPerfTests = $true })
            Assert-CmakeProductSelection -Product (New-CmakeProductFixture -Dir $dir -Config $config -Options @{ StageTests = $true; WarningCensus = $true })
            $config.Remove('WarningCensus')
            $config.Build.Remove('CrossConfigurations')
            $bare = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ WarningCensus = $true }
            Assert-Throws { Assert-CmakeProductSelection -Product $bare } -MessagePattern '^-WarningCensus needs a WarningCensus section in .*settings\.psd1$'
            $none = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ TargetArch = 'arm64'; Configurations = @('release') }
            Assert-Throws { Assert-CmakeProductSelection -Product $none } -MessagePattern '^-TargetArch arm64 builds no configuration, not release '
            Assert-CmakeProductSelection -Product (New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Coverage = $true })
            foreach ($options in @(@{ Coverage = $true; TargetArch = 'arm64'; Configurations = @('profile'); SkipPerfTests = $true }, @{ Coverage = $true; SkipTests = $true })) {
                $refused = New-CmakeProductFixture -Dir $dir -Config $config -Options $options
                Assert-Throws { Assert-CmakeProductSelection -Product $refused } -MessagePattern '^-Coverage profiles the test run on this host, so it takes neither a cross -TargetArch nor -SkipTests$'
            }
            $config.Remove('Coverage')
            $uncovered = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Coverage = $true }
            Assert-Throws { Assert-CmakeProductSelection -Product $uncovered } -MessagePattern '^-Coverage needs a Coverage section in .*settings\.psd1$'
        }
    }
}

Describe 'Get-CmakeProductStepPlan' {

    It 'plans the cache, WebDAV, Environment Setup, the gates, each configuration''s steps, the producers, the syncs and MSIX in order' {
        Invoke-InTestDir { param($dir)
            $options = @{ FastBuildDir = (Join-Path $dir 'fast'); LlvmBinPath = (Join-Path $dir 'llvm'); StageTests = $true; WarningCensus = $true }
            $expected = @(
                'Fast build cache|Cache||False', 'Early WebDAV .pfx download|WebDav||False', 'Environment Setup|Environment||True',
                'Tool versions|Toolchain||False', 'clang-format check|ClangFormatCheck||True',
                'Configure/Build: x64-Debug|RowBuild|debug|True', 'Warning census (windows-x64-debug)|Census|debug|False',
                'clang-tidy (Src)|Tidy|debug|False', 'Tests: debug|Tests|debug|True', 'Sync debug artifacts|Sync|debug|False',
                'Configure/Build: x64-Profile|RowBuild|profile|True', 'Warning census (windows-x64-profile)|Census|profile|False',
                'Benchmarks|Benchmarks|profile|False', 'Sync profile artifacts|Sync|profile|False',
                'Configure/Build: x64-Release|RowBuild|release|True', 'Warning census (windows-x64-release)|Census|release|False',
                'Portable bundle (amd64)|Bundle|release|True', 'PE hardening (amd64)|PeHardening|release|True',
                'Stage tests (amd64)|StageTests|release|True', 'Sync release artifacts|Sync|release|False', 'MSIX packaging|Msix|release|True'
            )
            Assert-CmakeProductPlan $dir (New-CmakeProductConfig) $options $expected
        }
    }

    It 'plans neither the cache nor Environment Setup in place or under -SkipBuild, logs the MSIX skip without its configuration, and plans none under -SkipMsix' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $skip = 'DEBUG: MSIX packaging skipped because release was not selected.|Log||False'
            $expected = @('Early WebDAV .pfx download|WebDav||False', 'Tool versions|Toolchain||False', 'clang-format check|ClangFormatCheck||True',
                'Configure/Build: x64-Profile|RowBuild|profile|True', 'Benchmarks|Benchmarks|profile|False', $skip)
            Assert-CmakeProductPlan $dir $config @{ Configurations = @('profile') } $expected
            $options = @{ FastBuildDir = (Join-Path $dir 'fast'); LlvmBinPath = (Join-Path $dir 'llvm'); SkipBuild = $true; SkipFormat = $true }
            Assert-CmakeProductPlan $dir $config $options @('Early WebDAV .pfx download|WebDav||False', 'Tool versions|Toolchain||False', $skip)
            $options['SkipMsix'] = $true
            Assert-CmakeProductPlan $dir $config $options @('Early WebDAV .pfx download|WebDav||False', 'Tool versions|Toolchain||False')
        }
    }

    It 'plans no tests or benchmarks on a cross build, keeps producers critical and gates critical only through Build.CriticalGates, and rewrites under -ApplyFormat' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $config.Build.CriticalGates = @()
            $config.Build.Configurations.release['Critical'] = $false
            $config.Tests.Row = 'release'
            $config.ClangTidy.Row = 'release'
            $options = @{ TargetArch = 'arm64'; Configurations = @('profile,release'); StageTests = $true; WarningCensus = $true; ApplyFormat = $true }
            $expected = @(
                'Early WebDAV .pfx download|WebDav||False', 'Tool versions|Toolchain||False', 'cmake-format (rewrite)|CmakeFormat||False',
                'clang-format (rewrite)|ClangFormat||False', 'Configure/Build: x64-Profile (cross, arm64)|RowBuild|profile|True',
                'Warning census (windows-arm64-profile)|Census|profile|False', 'Configure/Build: x64-Release (cross, arm64)|RowBuild|release|False',
                'Warning census (windows-arm64-release)|Census|release|False', 'clang-tidy (Src)|Tidy|release|False',
                'Portable bundle (arm64)|Bundle|release|True', 'PE hardening (arm64)|PeHardening|release|True',
                'Stage tests (arm64)|StageTests|release|True', 'MSIX packaging|Msix|release|True'
            )
            Assert-CmakeProductPlan $dir $config $options $expected
            $gated = New-CmakeProductConfig
            $gated.Build.CriticalGates = @('Toolchain', 'Format', 'ClangTidy', 'Tests', 'Coverage', 'Benchmarks')
            $plan = @(Get-CmakeProductStepPlan -Product (New-CmakeProductFixture -Dir $dir -Config $gated -Options @{ Configurations = @('debug,profile'); Coverage = $true }))
            $gates = @($plan | Where-Object Kind -In 'Toolchain', 'ClangFormatCheck', 'Tidy', 'Tests', 'Coverage', 'Benchmarks' | ForEach-Object { "$($_.Kind)=$($_.Critical)" })
            Assert-Equal 'Toolchain=True,ClangFormatCheck=True,Tidy=True,Tests=True,Coverage=True,Benchmarks=True' ($gates -join ',')
            $debugSteps = @($plan | Where-Object Row -EQ 'debug' | ForEach-Object Kind) -join ','
            Assert-Equal 'RowBuild,Tidy,Tests,Coverage' $debugSteps '-Coverage reports right after Tests.Row''s tests'
        }
    }
}

Describe 'Get-CmakeProductStepPlan PGO' {

    It 'plans under -PgoTrain only the build of Pgo.Row, its critical training and its sync, with no format, gate, producer or MSIX step' {
        Invoke-InTestDir { param($dir)
            $config = Add-CmakeProductPgo (New-CmakeProductConfig)
            $fast = @{ PgoTrain = $true; FastBuildDir = (Join-Path $dir 'fast'); LlvmBinPath = (Join-Path $dir 'llvm'); WarningCensus = $true }
            Assert-CmakeProductPlan $dir $config $fast @('Fast build cache|Cache||False', 'Early WebDAV .pfx download|WebDav||False',
                'Environment Setup|Environment||True', 'Tool versions|Toolchain||False', 'Configure/Build: x64-Release|RowBuild|release|True',
                'PGO training: release|PgoTrain|release|True', 'Sync release artifacts|Sync|release|False')
            $plain = @(Get-CmakeProductStepPlan -Product (New-CmakeProductFixture -Dir $dir -Config $config) | ForEach-Object Kind)
            Assert-True ($plain -notcontains 'PgoTrain' -and $plain -contains 'Msix') 'without -PgoTrain the plan trains nothing and still packages'
        }
    }
}

Describe 'Get-CmakeProductConfigureArgs' {

    It 'gives Pgo.Row GENERATE and Pgo.ConfigureArgs under -PgoTrain, USE with the profile when it exists, OFF without one or on a cross build, and no other configuration a mode' {
        Invoke-InTestDir { param($dir)
            $config = Add-CmakeProductPgo (New-CmakeProductConfig)
            # The arguments one configuration gets from a fresh state, on one line.
            $line = { param([hashtable]$Options, [string]$Name, [string[]]$Hook = @()) $p = New-CmakeProductFixture -Dir $dir -Config $config -Options $Options; @(Get-CmakeProductConfigureArgs -Product $p -Row $p.Rows[$Name] -HookArgs $Hook) -join ' ' }
            Assert-Equal '-DROW=1 -DHOOK=1 -DKATAGLYPHIS_PGO=GENERATE -DTRAIN=1' (& $line @{ PgoTrain = $true } 'release' '-DHOOK=1')
            Assert-Equal '-DROW=1 -DKATAGLYPHIS_PGO=OFF' (& $line @{} 'release') 'OFF, so a reused tree drops a cached mode'
            Assert-Equal '' (& $line @{} 'debug') 'no mode off Pgo.Row'
            $trained = (New-CmakeProductFixture -Dir $dir -Config $config).PgoProfile
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $trained)
            [IO.File]::WriteAllText($trained, 'profdata')
            Assert-Equal "-DROW=1 -DKATAGLYPHIS_PGO=USE -DKATAGLYPHIS_PGO_PROFILE=$($trained.Replace('\', '/'))" (& $line @{} 'release')
            Assert-Equal '' (& $line @{} 'profile') 'the profile is Pgo.Row''s alone'
            $crossArgs = & $line @{ TargetArch = 'arm64' } 'release'
            Assert-True ($crossArgs -match '-DKATAGLYPHIS_PGO=OFF' -and $crossArgs -notmatch 'PGO_PROFILE') 'a host profile does not fit the target'
        }
    }

    It 'orders the configuration''s own arguments, the hook''s, the coverage or staged-test ones and then the cross ones' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $crossArgs = @(Get-CrossConfigureArgs -Arch 'arm64' -Corrosion)
            Assert-True ($crossArgs -contains '-DRust_CARGO_TARGET=aarch64-pc-windows-msvc') 'Build.CrossConfigureArgs asks for Corrosion''s target'
            $cross = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ TargetArch = 'arm64'; StageTests = $true }
            $expected = @('-DROW=1', '-DHOOK=1', '-DSTAGE=1', '-DSTAGE_CROSS=1') + $crossArgs
            Assert-Equal ($expected -join ' ') (@(Get-CmakeProductConfigureArgs -Product $cross -Row $cross.Rows['release'] -HookArgs '-DHOOK=1') -join ' ')
            Assert-Equal ($crossArgs -join ' ') (@(Get-CmakeProductConfigureArgs -Product $cross -Row $cross.Rows['profile']) -join ' ') 'the staged-test arguments are the product''s alone'
            $native = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ StageTests = $true }
            Assert-Equal '-DROW=1 -DHOOK=1 -DSTAGE=1' (@(Get-CmakeProductConfigureArgs -Product $native -Row $native.Rows['release'] -HookArgs '-DHOOK=1') -join ' ')
            $plain = New-CmakeProductFixture -Dir $dir -Config $config
            Assert-Equal '-DROW=1' (@(Get-CmakeProductConfigureArgs -Product $plain -Row $plain.Rows['release']) -join ' ') 'without -StageTests, no staged-test arguments'
            Assert-Equal '' (@(Get-CmakeProductConfigureArgs -Product $plain -Row $plain.Rows['debug']) -join ' ') 'without -Coverage, Tests.Row is not instrumented'
            $covered = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Coverage = $true }
            Assert-Equal '-DHOOK=1 -DCOV=ON' (@(Get-CmakeProductConfigureArgs -Product $covered -Row $covered.Rows['debug'] -HookArgs '-DHOOK=1') -join ' ') 'Coverage.ConfigureArgs after the hook''s, on Tests.Row'
            Assert-Equal '-DROW=1' (@(Get-CmakeProductConfigureArgs -Product $covered -Row $covered.Rows['release']) -join ' ') 'and on no other configuration'
        }
    }
}

Describe 'Get-CmakeProductCompilerTidy' {

    It 'finds the clang-tidy beside the cached C++ compiler in a CRLF or LF cache, and none without the cache or the tool' {
        Invoke-InTestDir { param($dir)
            $bin = Join-Path $dir 'llvm' 'bin'
            $compiler = Join-Path $bin 'clang-cl.exe'
            $tidy = Join-Path $bin 'clang-tidy.exe'
            Write-TestFileTree -Root $dir -Files @{ 'llvm/bin/clang-tidy.exe' = ''; 'crlf/CMakeCache.txt' = "A:BOOL=ON`r`nCMAKE_CXX_COMPILER:FILEPATH=$compiler`r`n"
                'lf/CMakeCache.txt' = "CMAKE_CXX_COMPILER:STRING=$compiler`n"; 'elsewhere/CMakeCache.txt' = "CMAKE_CXX_COMPILER:FILEPATH=$(Join-Path $dir 'cl.exe')`n" }
            $find = { param($Name) & (Get-Module WindowsCMakeProduct.Common) { param($BuildRoot) Get-CmakeProductCompilerTidy -BuildRoot $BuildRoot } (Join-Path $dir $Name) }
            $crlf = & $find 'crlf'
            Assert-Equal "$compiler|$tidy" "$($crlf.Compiler)|$($crlf.Tidy)" 'no CR left on the path'
            Assert-Equal $tidy (& $find 'lf').Tidy
            Assert-Equal '|' "$((& $find 'elsewhere').Tidy)|$((& $find 'none').Compiler)" 'no clang-tidy beside that compiler, and no cache'
        }
    }
}

# The staged suites' names in staging order, one line.
function script:Format-CmakeProductSuiteList {
    param([pscustomobject]$Staged)
    return @($Staged.Suites | ForEach-Object { $_.Name }) -join ','
}

Describe 'Get-CmakeProductTestSuites' {

    It 'stages the selected configurations'' suites, a glob in name order and CrossOnly ones only on a cross build, and names every missing binary in one throw' {
        Invoke-InTestDir { param($dir)
            $product = New-CmakeProductFixture -Dir $dir -Config (New-CmakeProductConfig) -Options @{ Configurations = @('release'); StageTests = $true }
            $build = $product.Rows['release'].BuildPath
            Write-TestFileTree -Root $build -Files @{ 'core_test.exe' = 'c'; 'fuzz_b.exe' = 'b'; 'fuzz_a.exe' = 'a'; 'cross_only.exe' = 'x' }
            $suites = Get-CmakeProductTestSuites -Product $product
            Assert-Equal 'core_test.exe,fuzz_a.exe,fuzz_b.exe' (Format-CmakeProductSuiteList $suites) 'no CrossOnly entry, no unselected configuration'
            $core = $suites.Suites[0]
            Assert-Equal "$(Join-Path $build 'core_test.exe')|gtest|--gtest_brief=1|0|False" "$($core.Source)|$($core.Kind)|$($core.Args -join ' ')|$(@($core.AllowedSkips).Count)|$($core.Pdb)"
            Assert-True $core.ContainsKey('AllowedSkips') 'an empty list stays, so the runner refuses every skip'
            Assert-Equal 'Kind,Name,Pdb,Source' (@($suites.Suites[1].Keys | Sort-Object) -join ',') 'an entry without Args or AllowedSkips passes neither'
            Assert-Null $suites.DebugSuite 'a native build stages no Debug suite'
            Remove-Item -LiteralPath (Join-Path $build 'core_test.exe'), (Join-Path $build 'fuzz_a.exe'), (Join-Path $build 'fuzz_b.exe')
            Assert-Throws { Get-CmakeProductTestSuites -Product $product } -MessagePattern '^The release build made no .*core_test\.exe; The release build made no .*fuzz_\*\.exe \(FUZZ=ON\)$'
        }
    }

    It 'adds the cross Debug suite under its own name with the runner''s debug CRT, only when a cross build selected its configuration' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $config.StageTests.Suites[0].AllowedSkips = @('Gpu.*')
            $options = @{ StageTests = $true; Configurations = @('debug,release'); TargetArch = 'arm64' }
            $cross = New-CmakeProductFixture -Dir $dir -Config $config -Options $options
            $native = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Configurations = @('debug,release'); StageTests = $true }
            foreach ($product in $cross, $native) {
                Write-TestFileTree -Root $product.Rows['release'].BuildPath -Files @{ 'core_test.exe' = 'r'; 'fuzz_a.exe' = 'a'; 'cross_only.exe' = 'x' }
                Write-TestFileTree -Root $product.Rows['debug'].BuildPath -Files @{ 'core_test.exe' = 'd'; 'debug_test.exe' = 'g' }
            }
            $suites = Get-CmakeProductTestSuites -Product $cross
            Assert-Equal 'core_test.exe,fuzz_a.exe,cross_only.exe,debug_test.exe' (Format-CmakeProductSuiteList $suites)
            $debug = $suites.DebugSuite
            $source = Join-Path $cross.Rows['debug'].BuildPath 'core_test.exe'
            Assert-Equal "$source|core_test-debug.exe|gtest|Gpu.*|False|arm64" "$($debug.Source)|$($debug.Name)|$($debug.Kind)|$($debug.AllowedSkips -join ',')|$($debug.Pdb)|$($debug.DebugCrt)"
            $options.Configurations = @('release')
            Assert-Null (Get-CmakeProductTestSuites -Product (New-CmakeProductFixture -Dir $dir -Config $config -Options $options)).DebugSuite 'its configuration was not built'
            $onHost = Get-CmakeProductTestSuites -Product $native
            Assert-Equal 'core_test.exe,fuzz_a.exe,debug_test.exe|' "$(Format-CmakeProductSuiteList $onHost)|$($onHost.DebugSuite)"
            Remove-Item -LiteralPath $source
            Assert-Throws { Get-CmakeProductTestSuites -Product $cross } -MessagePattern '^The debug build made no .*core_test\.exe$'
        }
    }
}

Describe 'Get-CmakeProductMsixPlan' {

    It 'fills the name and tokens from the build, Msix.Values and a set Msix.ValueEnv variable, and refuses an unknown placeholder' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $config.Msix = @{
                ManifestTemplate = 'm.xml'; Logo = 'l.png'; VersionFile = 'VERSION.txt'; ExeRelPath = 'bin/{Name}.exe'
                Values = @{ Name = 'Product'; Publisher = 'CN=Settings' }; ValueEnv = @{ Publisher = 'CMAKE_PRODUCT_TEST_PUBLISHER' }
                FileName = '{Name}-{VersionText}-Windows-{CpackArch}{VariantSuffix}.msix'
                Tokens = @{ '@PUBLISHER@' = '{Publisher}'; '@VERSION@' = '{Version}'; '@EXE@' = '{ExeRelPath}'; '@ARCH@' = '{PackageArch}' }
            }
            $product = New-CmakeProductFixture -Dir $dir -Config $config -Options @{ Variant = 'gpu-cuda' }
            $tokens = { param($Plan) @($Plan.TokenMap.Keys | Sort-Object | ForEach-Object { "$_=$($Plan.TokenMap[$_])" }) -join ';' }
            Invoke-WithEnv @{ CMAKE_PRODUCT_TEST_PUBLISHER = 'CN=Variable' } {
                $plan = Get-CmakeProductMsixPlan -Product $product -Version '1.2.3.0' -VersionText '1.2.3'
                Assert-Equal 'Product-1.2.3-Windows-x86_64-gpu-cuda.msix|bin/Product.exe' "$($plan.FileName)|$($plan.ExeRelPath)"
                Assert-Equal '@ARCH@=x64;@EXE@=bin/Product.exe;@PUBLISHER@=CN=Variable;@VERSION@=1.2.3.0' (& $tokens $plan)
            }
            Invoke-WithEnv @{ CMAKE_PRODUCT_TEST_PUBLISHER = ' ' } {
                Assert-Equal 'CN=Settings' (Get-CmakeProductMsixPlan -Product $product -Version '1.2.3.0' -VersionText '1.2.3').TokenMap['@PUBLISHER@'] 'a blank variable keeps the settings value'
            }
            $product.Settings.Msix.FileName = '{Nmae}.msix'
            Assert-Throws { Get-CmakeProductMsixPlan -Product $product -Version '1.2.3.0' } -MessagePattern "^The Msix setting '\{Nmae\}\.msix' names \{Nmae\}, which is none of CpackArch, ExeRelPath, Name, PackageArch, Publisher, VariantSuffix, Version, VersionText$"
            $product.Settings.Msix.Remove('VersionFile')
            $product.Settings.Msix.FileName = '{Name}-{VersionText}.msix'
            Assert-Throws { Get-CmakeProductMsixPlan -Product $product -Version '1.2.3.0' } -MessagePattern 'names \{VersionText\}, which is none of' 'only Msix.VersionFile provides the version text'
        }
    }
}

Describe 'Import-CmakeProductHooks' {

    It 'resolves the named hooks, refuses a name no imported function answers, and hands back the last table a hook wrote' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            $config['Hooks'] = @{ Validate = 'Invoke-CmakeProductTestHook'; PreConfigure = @{ release = 'Invoke-CmakeProductTestHook' }; HubModules = @('WindowsUv.Common') }
            $settings = Read-CmakeProductFixtureSettings -Dir $dir -Config $config
            $hook = { param($Product, $Row, $Extra)
                $State.Calls.Add("$($Product.Arch)|$($Row.Name)|$Extra")
                'chatter'
                @{ ConfigureArgs = @('-DFIRST=1') }
                @{ ConfigureArgs = @('-DLAST=1') }
                'more chatter'
            }
            Invoke-WithTestFunction -Name 'Invoke-CmakeProductTestHook' -Definition $hook -FixtureState (New-TestCallState) -Body { param($state)
                $hooks = Import-CmakeProductHooks -Settings $settings
                Assert-Equal 'PreConfigure,Validate' (@($hooks.Keys | Sort-Object) -join ',') 'HubModules names hub modules, not a hook'
                $product = New-CmakeProductState -Settings $settings -RepoRoot $dir -Options @{ TargetArch = 'x64' } -Hooks $hooks
                $result = Invoke-CmakeProductHook -Product $product -Point 'PreConfigure' -Row 'release' -Arguments @{ Extra = 'x' }
                Assert-Equal '-DLAST=1' ($result['ConfigureArgs'] -join ' ') 'the last table, never the chatter around it'
                Assert-Equal 'amd64|release|x' ($state.Calls -join ';')
                Assert-Null (Invoke-CmakeProductHook -Product $product -Point 'PreConfigure' -Row 'debug') 'a configuration the map leaves out'
                Assert-Null (Invoke-CmakeProductHook -Product $product -Point 'PostBuild' -Row 'release') 'a point the settings leave out'
            }
            $config.Hooks.Remove('PreConfigure')
            $config.Hooks.Validate = 'Invoke-CmakeProductMissingHook'
            $missing = Read-CmakeProductFixtureSettings -Dir $dir -Config $config
            Assert-Throws { Import-CmakeProductHooks -Settings $missing } -MessagePattern "sets Hooks\.Validate to 'Invoke-CmakeProductMissingHook', which no imported function answers: import the module that defines it before calling Invoke-CmakeProductBuild\.ps1$"
        }
    }
}

Describe 'Invoke-CmakeProductMsix' {

    It 'refuses a missing makeappx and a manifest template or logo that is missing or a directory, and verifies only a signed package it made' {
        $prelude = @'
function Resolve-PathFromRoot { param($Root, $Path) Join-Path $Root $Path }
function Resolve-WindowsSdkToolPath { $State.MakeAppx }
function Get-PackageVersion { '1.2.3.0' }
function Get-CmakeProductMsixPlan { [pscustomobject]@{ FileName = 'product.msix'; TokenMap = @{}; ExeRelPath = 'product.exe' } }
function Get-CmakeProductMsixStage { $State.Calls.Add('stage'); @{ StagingDir = 'staging' } }
function Invoke-MsixPackage { param($OutputPath, [switch]$Sign) $State.Calls.Add("package $(Split-Path -Leaf $OutputPath) signed=$Sign") }
function Get-LicenseTextTable { param($Root) @{ LICENSE = "$(Split-Path -Leaf $Root) text" } }
function Assert-PackageLicenses { param($Path, $Text) $State.Calls.Add("licenses $(Split-Path -Leaf $Path) $($Text.LICENSE)") }
function Invoke-CmakeProductHook { param($Point, $Arguments) $State.Calls.Add("$Point $(Split-Path -Leaf $Arguments.Msix)") }
function Write-BuildLog { }
'@
        $cases = @(
            @{ MakeAppx = ''; Template = 'file'; Logo = 'file'; Hooks = @{}; Pattern = 'makeappx\.exe not found'; Expected = '' }
            @{ MakeAppx = 'makeappx.exe'; Template = 'none'; Logo = 'file'; Hooks = @{}; Pattern = 'MSIX manifest template not found'; Expected = '' }
            @{ MakeAppx = 'makeappx.exe'; Template = 'dir'; Logo = 'file'; Hooks = @{}; Pattern = 'MSIX manifest template not found'; Expected = '' }
            @{ MakeAppx = 'makeappx.exe'; Template = 'file'; Logo = 'none'; Hooks = @{}; Pattern = 'MSIX project logo not found'; Expected = '' }
            @{ MakeAppx = 'makeappx.exe'; Template = 'file'; Logo = 'dir'; Hooks = @{}; Pattern = 'MSIX project logo not found'; Expected = '' }
            @{ MakeAppx = 'makeappx.exe'; Template = 'file'; Logo = 'file'; Hooks = @{}; Pattern = ''; Expected = 'stage|package product.msix signed=True|licenses product.msix bundle text|MsixVerify product.msix' }
            @{ MakeAppx = 'makeappx.exe'; Template = 'file'; Logo = 'file'; Hooks = @{ MsixStage = 'New-Stage' }; Pattern = ''; Expected = 'stage|package product.msix signed=True|MsixVerify product.msix' }
        )
        Invoke-CmakeProductLiftedCase -FunctionName 'Invoke-CmakeProductMsix' -Prelude $prelude -Case $cases -Body { param($state, $dir)
            New-CmakeProductInput -Path (Join-Path $dir 'msix' 'AppxManifest.xml.in') -Kind $state.Template
            New-CmakeProductInput -Path (Join-Path $dir 'msix' 'logo.png') -Kind $state.Logo
            $product = [pscustomobject]@{
                Workspace = $dir; Context = $null; DistDir = (Join-Path $dir 'dist'); Hooks = $state.Hooks
                Settings = @{ Msix = @{ ManifestTemplate = 'msix/AppxManifest.xml.in'; Logo = 'msix/logo.png' } }
            }
            Assert-CmakeProductRun { Invoke-MutCmakeProductMsix -Product $product -Step $null } $state.Pattern
            Assert-Equal $state.Expected ($state.Calls -join '|') 'nothing without its inputs; else staged, packed and signed, its texts compared unless a hook staged it, then handed to MsixVerify'
        }
    }
}

Describe 'Invoke-CmakeProductCoverage' {

    It 'merges every profile, reports and exports the objects with the ignore regex, logs the line cover, and refuses no profile, a missing object or cover under the floor' {
        $prelude = (Get-CmakeProductResolveStub) + @'
function Invoke-BuildExternal { param($Context, $File, $Parameters, $OutputBuffer) $State.Calls.Add("$(Split-Path -Leaf $File) $($Parameters -join ' ')"); if ($null -ne $OutputBuffer) { $OutputBuffer.AddRange([string[]]$State.Report) }; 0 }
function llvm-cov { $State.Calls.Add("export $($args -join ' ')"); 'SF:Src/a.cpp'; 'end_of_record'; $global:LASTEXITCODE = 0 }
'@
        $report = @(
            'Filename  Regions  Missed Regions  Cover  Functions  Missed Functions  Executed  Lines  Missed Lines  Cover  Branches  Missed Branches  Cover'
            'Src/a.cpp      10      3   70.00%      4      1   75.00%      16      6   62.50%      8      4   50.00%'
            'TOTAL          10      3   70.00%      4      1   75.00%      16      6   62.50%      8      4   50.00%'
        )
        $incomplete = @(
            @{ Profiles = @(); Missing = @(); Report = $report; Floor = $null; Pattern = '^No test wrote a profile under .*coverage-profiles; does Coverage\.ConfigureArgs instrument debug\?$' }
            @{ Profiles = @('1-a.profraw'); Missing = @('debug_test.exe'); Report = $report; Floor = $null; Pattern = '^Coverage\.Objects not in .*build: debug_test\.exe$' }
        )
        $complete = @(
            @{ Profiles = @('1-a.profraw', '2-b.profraw'); Missing = @(); Report = $report; Floor = 70; Pattern = '^Line cover 62\.5% is under Coverage\.MinLinePercent 70%$' }
            @{ Profiles = @('1-a.profraw', '2-b.profraw'); Missing = @(); Report = $report; Floor = 60; Pattern = '' }
        )
        $lifted = 'Invoke-CmakeProductCoverage', 'Get-CmakeProductCoverageProfileDir', 'Merge-CmakeProductProfraw', 'Resolve-CmakeProductLlvmTool', 'Get-CmakeProductCoverageLinePercent'
        $step = [pscustomobject]@{ Row = 'debug' }
        Invoke-CmakeProductLiftedCase -FunctionName $lifted -Prelude $prelude -Case $incomplete -Body { param($state, $dir)
            $product = New-CmakeProductCoverageFixture -Dir $dir -State $state
            Assert-Throws { Invoke-MutCmakeProductCoverage -Product $product -Step $step } -MessagePattern $state.Pattern
            Assert-Equal '' ($state.Calls -join '|') 'nothing merged before the inputs are complete'
        }
        Invoke-CmakeProductLiftedCase -FunctionName $lifted -Prelude $prelude -Case $complete -Body { param($state, $dir)
            $product = New-CmakeProductCoverageFixture -Dir $dir -State $state
            Assert-CmakeProductRun { Invoke-MutCmakeProductCoverage -Product $product -Step $step } $state.Pattern
            $build = Join-Path $dir 'build'
            $raw = Join-Path $build 'coverage-profiles'
            $out = Join-Path $dir 'logs' 'coverage'
            $profdata = Join-Path $out 'coverage.profdata'
            $objects = "$(Join-Path $build 'core_test.exe') -object $(Join-Path $build 'debug_test.exe') -instr-profile=$profdata -ignore-filename-regex=third_party"
            Assert-Equal "llvm-profdata merge -sparse $(Join-Path $raw '1-a.profraw') $(Join-Path $raw '2-b.profraw') -o $profdata" $state.Calls[0]
            Assert-Equal "llvm-cov report $objects" $state.Calls[1]
            Assert-Equal "export export -format=lcov $objects" $state.Calls[3] 'the lcov export goes straight to its file'
            Assert-Equal ($state.Report -join "`n") ([IO.File]::ReadAllText((Join-Path $out 'report.txt')).TrimEnd() -replace "`r", '')
            Assert-Equal "SF:Src/a.cpp`nend_of_record" ([IO.File]::ReadAllText((Join-Path $out 'coverage.lcov')).TrimEnd() -replace "`r", '')
            Assert-Match '^log Coverage: 62\.5% of lines over 2 binaries from 2 profiles; ' $state.Calls[4]
        }
    }

    It 'reads the TOTAL row''s line cover, the tenth column, and refuses a report without one' {
        Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsCMakeProduct.Common.psm1' -FunctionName 'Get-CmakeProductCoverageLinePercent' -Body {
            Assert-Equal 62.5 (Get-MutCmakeProductCoverageLinePercent @('x', 'TOTAL  10  3  70.00%  4  1  75.00%  16  6  62.50%  8  4  50.00%'))
            Assert-Equal 100 (Get-MutCmakeProductCoverageLinePercent @('TOTAL  1  0  100.00%  1  0  100.00%  1  0  100.00%'))
            Assert-Throws { Get-MutCmakeProductCoverageLinePercent @('Filename  Regions') } -MessagePattern '^llvm-cov report printed no TOTAL row$'
            Assert-Throws { Get-MutCmakeProductCoverageLinePercent @('TOTAL  10  3  70.00%') } -MessagePattern '^llvm-cov report''s TOTAL row has no line cover: '
        }
    }

    It 'runs Tests.Row''s tests with one profile per process and binary in a fresh profile directory under -Coverage' {
        $prelude = @'
function Invoke-CtestDiscoveredTests { param($Context, $BuildRoot, $Configuration, $RuntimeFlavor) $State.Calls.Add("$env:LLVM_PROFILE_FILE|$(@(Get-ChildItem -LiteralPath (Join-Path $BuildRoot 'coverage-profiles') -ErrorAction SilentlyContinue).Count)") }
function Invoke-WithProcessEnvironment { param($Environment, $ScriptBlock) Invoke-WithEnv $Environment $ScriptBlock }
'@
        $cases = @(@{ Covered = $true; Expected = 'build/coverage-profiles/%p-%m.profraw|0' }, @{ Covered = $false; Expected = '|1' })
        $lifted = 'Invoke-CmakeProductTests', 'Get-CmakeProductCoverageProfileDir', 'Initialize-CmakeProductProfileDir'
        Invoke-CmakeProductLiftedCase -FunctionName $lifted -Prelude $prelude -Case $cases -Body { param($state, $dir)
            $build = Join-Path $dir 'build'
            New-CmakeProductInput -Path (Join-Path $build 'coverage-profiles' 'stale.profraw') -Kind 'file'
            $product = [pscustomobject]@{ Context = $null; Options = @{ Coverage = $state.Covered }; Settings = @{ Tests = @{ Row = 'debug' } }
                Rows = @{ debug = [pscustomobject]@{ BuildPath = $build; Configuration = 'Debug' } } }
            Invoke-WithEnv @{ LLVM_PROFILE_FILE = $null } { Invoke-MutCmakeProductTests -Product $product -Step ([pscustomobject]@{ Row = 'debug' }) }
            Assert-Equal $state.Expected ($state.Calls -join ';').Replace($build, 'build').Replace('\', '/') 'a stale profile from an earlier run never reaches the merge'
        }
    }
}

Describe 'Invoke-CmakeProductPgoTrain' {

    It 'runs every training binary from the build with one profile per process in a fresh directory, merges them into the profile, and refuses a missing binary or no profile' {
        $prelude = (Get-CmakeProductResolveStub) + @'
function Invoke-BuildExternal {
    param($Context, $File, $Parameters)
    $State.Calls.Add("$(Split-Path -Leaf $File) $($Parameters -join ' ')|$(Split-Path -Leaf (Get-Location).Path)|$env:LLVM_PROFILE_FILE")
    if ($env:LLVM_PROFILE_FILE) { $State.Path = ($env:PATH -split ';')[0] }
    if ($State.Write -and $env:LLVM_PROFILE_FILE) { [IO.File]::WriteAllText($env:LLVM_PROFILE_FILE.Replace('%p-%m', "$($State.Calls.Count)"), 'raw') }
    0
}
function Invoke-WithProcessEnvironment { param($Environment, $ScriptBlock) Invoke-WithEnv $Environment $ScriptBlock }
'@
        $lifted = 'Invoke-CmakeProductPgoTrain', 'Initialize-CmakeProductProfileDir', 'Merge-CmakeProductProfraw', 'Resolve-CmakeProductLlvmTool', 'Invoke-CmakeProductBuildBinary'
        $cases = @(
            @{ Missing = @(); Write = $true; Path = ''; Pattern = '' }
            @{ Missing = @('core_test.exe'); Write = $true; Path = ''; Pattern = '^Pgo\.Train binaries not in .*build: core_test\.exe; does Pgo\.ConfigureArgs build them\?$' }
            @{ Missing = @(); Write = $false; Path = ''; Pattern = '^No training run wrote a profile under .*pgo-profiles; does KATAGLYPHIS_PGO reach release''s targets\?$' }
        )
        Invoke-CmakeProductLiftedCase -FunctionName $lifted -Prelude $prelude -Case $cases -Body { param($state, $dir)
            $raw = Join-Path $dir 'build' 'pgo-profiles'
            $null = New-Item -ItemType Directory -Force -Path $raw
            [IO.File]::WriteAllText((Join-Path $raw 'stale.profraw'), 'old run')
            $trained = Join-Path $dir 'pgo' 'product.profdata'
            $product = [pscustomobject]@{ Context = $null; LlvmBinPath = ''; PgoProfile = $trained; Settings = (Add-CmakeProductPgo @{})
                Rows = @{ release = [pscustomobject]@{ BuildPath = (Join-Path $dir 'build') } } }
            $train = { Invoke-WithEnv @{ LLVM_PROFILE_FILE = $null } { Invoke-MutCmakeProductPgoTrain -Product $product -Step ([pscustomobject]@{ Row = 'release' }) } }
            if ($state.Pattern) {
                Assert-Throws $train -MessagePattern $state.Pattern
                Assert-True (-not ($state.Calls -match '^llvm-profdata')) 'nothing merged, so the last profile stays'
                return
            }
            & $train
            $env = Join-Path $raw '%p-%m.profraw'
            Assert-Equal "bench.exe --min|build|$env" $state.Calls[0] 'from the build directory, one profile per process'
            Assert-Equal "core_test.exe |build|$env" $state.Calls[1]
            Assert-Equal (Join-Path $dir 'build' 'bin') $state.Path 'the DLLs the build staged come first'
            Assert-Equal "llvm-profdata merge $(Join-Path $raw '1.profraw') $(Join-Path $raw '2.profraw') -o $trained" ($state.Calls[2] -replace '\|[^|]*\|[^|]*$', '') 'the stale profile is gone'
            Assert-Equal "log PGO: 2 profiles from 2 runs merged into $trained" $state.Calls[3]
        }
    }

    It 'packages the product configuration after its build, but never the instrumented one under -PgoTrain' {
        $prelude = @'
function Invoke-CmakeProductHook { param($Product, $Point, $Row) $null }
function Get-CmakeProductConfigureArgs { param($Product, $Row, $HookArgs) @() }
function Get-CmakeProductBuildLog { param($Product, $Row) '' }
function Write-CmakeProductPgoMode { param($Product, $Row) $State.Calls.Add('pgo') }
function Invoke-CmakeConfigureAndBuild { $State.Calls.Add('build') }
function Invoke-CmakeProductPackage { param($Product, $Row) $State.Calls.Add('package') }
'@
        $cases = @(@{ Train = $false; Expected = 'pgo,build,package' }, @{ Train = $true; Expected = 'pgo,build' })
        Invoke-CmakeProductLiftedCase -FunctionName 'Invoke-CmakeProductRowBuild' -Prelude $prelude -Case $cases -Body { param($state, $dir)
            $row = [pscustomobject]@{ Name = 'release'; BuildPath = $dir; Preset = 'x64-Release'; Configuration = 'Release'; CleanBuildRoot = $true }
            $product = [pscustomobject]@{ Context = $null; Workspace = $dir; ProductRow = 'release'; Options = @{ PgoTrain = $state.Train }; Rows = @{ release = $row } }
            Invoke-MutCmakeProductRowBuild -Product $product -Step ([pscustomobject]@{ Row = 'release' })
            Assert-Equal $state.Expected ($state.Calls -join ',')
        }
    }

    It 'logs the profile a build reads, and warns when Pgo.Row builds without one or on a cross build' {
        $prelude = @'
function Write-BuildLog { param($Context, $Message) $State.Calls.Add("log $Message") }
function Write-BuildLogWarning { param($Context, $Message) $State.Calls.Add("warn $Message") }
'@
        Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsCMakeProduct.Common.psm1' -FunctionName 'Write-CmakeProductPgoMode', 'Get-CmakeProductPgoMode' `
            -Prelude $prelude -FixtureState (New-TestCallState) -Body { param($state)
            Invoke-InTestDir { param($dir)
                $trained = Join-Path $dir 'product.profdata'
                $base = @{ Context = $null; PgoProfile = $trained; IsCross = $false; Options = @{}; Settings = (Add-CmakeProductPgo @{}) }
                $release = [pscustomobject]@{ Name = 'release' }
                Write-MutCmakeProductPgoMode -Product ([pscustomobject]$base) -Row $release
                Write-MutCmakeProductPgoMode -Product ([pscustomobject]$base) -Row ([pscustomobject]@{ Name = 'debug' })
                [IO.File]::WriteAllText($trained, 'profdata')
                Write-MutCmakeProductPgoMode -Product ([pscustomobject]$base) -Row $release
                $base['IsCross'] = $true
                Write-MutCmakeProductPgoMode -Product ([pscustomobject]$base) -Row $release
                $base['Options'] = @{ PgoTrain = $true }
                Write-MutCmakeProductPgoMode -Product ([pscustomobject]$base) -Row $release
                $expected = @(
                    "warn PGO: release builds without PGO: no profile at $trained", "log PGO: release reads $trained",
                    'warn PGO: release builds without PGO: a cross build reads no profile trained on the host',
                    "log PGO: release is instrumented; the training merges into $trained"
                )
                Assert-Equal ($expected -join "`n") ($state.Calls -join "`n") 'nothing for a configuration PGO does not touch'
            }
        }
    }
}

Describe 'Invoke-CmakeProduct' {

    It 'returns 1 after a failed gate with every later step run, stops at a failed critical step unless -ContinueOnError, and returns 0 when green, the CI cache around every step' {
        $prelude = @'
function Get-CmakeProductStepPlan { param($Product) $State.Plan }
function Write-CmakeProductBanner { param($Product) }
function Invoke-CmakeProductPass { param($Product, $Step) $State.Calls.Add($Step.Name) }
function Invoke-CmakeProductFail { param($Product, $Step) $State.Calls.Add($Step.Name); throw "$($Step.Name) broke" }
function Stop-Process { [CmdletBinding()] param([string[]]$Name, [switch]$Force) $State.Calls.Add("stop $($Name -join ',')") }
function Restore-CiCompilerCache { param($Context) $State.Calls.Add('restore'); [pscustomobject]@{ Cache = 'sccache' } }
function Save-CiCompilerCache { param($Restored) $State.Calls.Add("save $($Restored.Cache)"); $true }
'@
        $step = { param($Name, $Kind, $Critical) [pscustomobject]@{ Name = $Name; Kind = $Kind; Row = ''; Critical = $Critical } }
        $cases = @(
            @{ Plan = @((& $step 'one' 'Pass' $false), (& $step 'two' 'Fail' $false), (& $step 'three' 'Pass' $true), (& $step 'a log line' 'Log' $false))
                Code = 1; Calls = 'one|two|three'; Failed = 'two'; Log = 'a log line[\s\S]*completed with failures \(1 steps failed\)\.' }
            @{ Plan = @((& $step 'one' 'Pass' $false), (& $step 'two' 'Fail' $true), (& $step 'three' 'Pass' $false))
                Code = 1; Calls = 'one|two'; Failed = 'two'; Log = "Unhandled critical error: Critical step 'two' failed: two broke" }
            @{ Plan = @((& $step 'one' 'Pass' $true), (& $step 'two' 'Pass' $false)); Code = 0; Calls = 'one|two'; Failed = ''; Log = 'Windows build orchestration completed\.' }
            @{ Plan = @((& $step 'one' 'Pass' $false), (& $step 'two' 'Fail' $true), (& $step 'three' 'Pass' $false)); Options = @{ ContinueOnError = $true }
                Code = 1; Calls = 'one|two|three'; Failed = 'two'; Log = 'completed with failures \(1 steps failed\)\.' }
        )
        foreach ($case in $cases) {
            Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsCMakeProduct.Common.psm1' -FunctionName 'Invoke-CmakeProduct', 'Invoke-CmakeProductPlanStep', 'Get-CmakeProductList' `
                -Prelude $prelude -FixtureState (New-TestCallState -Properties @{ Plan = $case.Plan }) -Body { param($state)
                Invoke-InTestDir { param($dir)
                    $product = [pscustomobject]@{ Context = $null; Settings = @{ Build = @{ StopProcesses = @('product', 'crash') } }; Workspace = $dir; LogDir = 'logs'
                        Options = $(if ($case.ContainsKey('Options')) { $case.Options } else { @{} }) }
                    Invoke-WithEnv @{ CTEST_NO_TESTS_ACTION = $null } {
                        Assert-Equal $case.Code (Invoke-MutCmakeProduct -Product $product 3>$null 6>$null)
                        Assert-Equal 'error' $env:CTEST_NO_TESTS_ACTION 'so ctest fails a tree that registered no test'
                    }
                    Assert-Equal "stop product,crash|restore|$($case.Calls)|save sccache" ($state.Calls -join '|') 'the locking processes, the cache in, every step up to a critical failure, the cache back'
                    Assert-Equal $case.Failed ($product.Context.Results.Failed -join '|')
                    Assert-Match $case.Log ([IO.File]::ReadAllText($product.Context.LogPath))
                }
            }
        }
    }
}

Describe 'Invoke-CmakeProductBuild.ps1' {

    It 'hands the hub cmake-format project to the module''s one Invoke-CmakeFormatStep call, and the module forces no import' {
        $module = Join-Path (Get-RepoRoot) 'windows' 'scripts' 'modules' 'WindowsCMakeProduct.Common.psm1'
        & (Join-Path (Get-RepoRoot) 'shared' 'windows' 'tests' 'Test-CmakeUvProjectWiring.ps1') -ScriptPath $module -CommandName Invoke-CmakeFormatStep
        $imports = @(Get-TestAstCommands -Ast (Get-TestScriptAst -ScriptPath $module) -Name 'Import-Module')
        Assert-True ($imports.Count -gt 0) 'the module imports its siblings'
        $isForce = { param($Element) $Element -is [System.Management.Automation.Language.CommandParameterAst] -and $Element.ParameterName -eq 'Force' }
        $forced = @($imports | Where-Object { @($_.CommandElements | Where-Object { & $isForce $_ }).Count -gt 0 } | ForEach-Object { $_.Extent.Text })
        Assert-Equal '' ($forced -join '; ') 'a forced import from a module unloads the copies its callers are bound to'
    }

    It 'runs as a consumer wrapper calls it: the wrapper''s hook module, the settings, the cross refusal before the Validate hook, the exit code, and no Hooks or HubModules' {
        Invoke-InTestDir { param($dir)
            $config = New-CmakeProductConfig
            foreach ($section in 'Format', 'ClangTidy', 'Tests', 'Coverage', 'Bundle', 'WarningCensus', 'StageTests', 'Msix') { $config.Remove($section) }
            foreach ($key in 'Toolchain', 'EarlyWebDavDownload') { $config.Build.Remove($key) }
            $config['Hooks'] = @{ Validate = 'Assert-CmakeProductFixture'; HubModules = @('WindowsPerfBaseline.Common') }
            Write-CmakeProductSettings -Path (Join-Path $dir 'scripts' 'windows' 'Build-Windows.config.psd1') -Config $config
            $hooks = Join-Path $dir 'scripts' 'windows' 'FixtureProduct.Common.psm1'
            $seen = Join-Path $dir 'validated.txt'
            Set-Content -LiteralPath $hooks -Value @(
                'function Assert-CmakeProductFixture {'
                '    param($Product)'
                '    $hub = [bool](Get-Command Format-BenchmarkDelta -ErrorAction SilentlyContinue)'
                "    Set-Content -LiteralPath '$seen' -Value ""`$(`$Product.Arch)|`$(`$Product.Selected -join ',')|`$([bool]`$Product.Options['SkipBuild'])|`$hub"""
                '}'
            )
            $wrapper = Join-Path $dir 'scripts' 'windows' 'Build-Windows.ps1'
            $entry = Join-Path (Get-RepoRoot) 'windows' 'scripts' 'build' 'Invoke-CmakeProductBuild.ps1'
            Set-Content -LiteralPath $wrapper -Value @("Import-Module '$hooks' -DisableNameChecking", "& '$entry' -RepoRoot '$dir' @args", 'exit $LASTEXITCODE')
            $run = { param([string[]]$Arguments)
                $output = @(& pwsh -NoProfile -File $wrapper @Arguments 2>&1 | ForEach-Object { "$_" })
                [pscustomobject]@{ Code = $LASTEXITCODE; Output = $output -join "`n" }
            }
            $green = & $run @('-TargetArch', 'x64', '-SkipBuild')
            Assert-Equal 0 $green.Code $green.Output
            Assert-Equal 'amd64||True|True' ([IO.File]::ReadAllText($seen).Trim()) 'the hook saw the state, the switch and the hub module the settings import'
            Assert-Equal 1 @(Get-ChildItem -LiteralPath (Join-Path $dir 'logs') -Filter 'build-windows-*.log').Count 'the run opened its log'
            Remove-Item -LiteralPath $seen
            $refused = & $run @('-TargetArch', 'arm64', '-Configurations', 'debug')
            Assert-Equal 1 $refused.Code $refused.Output
            # The host wraps a long error line, so whitespace and its continuation bars are dropped before matching.
            Assert-Match ([regex]::Escape('-TargetArcharm64buildsprofilewith-SkipPerfTests,release,notdebug')) ($refused.Output -replace '[\s|]', '')
            Assert-False (Test-Path -LiteralPath $seen) 'the cross refusal comes before the Validate hook'
            $config.Hooks.Remove('HubModules')
            Write-CmakeProductSettings -Path (Join-Path $dir 'scripts' 'windows' 'Build-Windows.config.psd1') -Config $config
            $bare = & $run @('-TargetArch', 'x64', '-SkipBuild')
            Assert-Equal 0 $bare.Code $bare.Output
            Assert-Equal 'amd64||True|False' ([IO.File]::ReadAllText($seen).Trim()) 'Hooks without HubModules imports no hub module'
            $config.Remove('Hooks')
            Write-CmakeProductSettings -Path (Join-Path $dir 'scripts' 'windows' 'Build-Windows.config.psd1') -Config $config
            $plain = & $run @('-TargetArch', 'x64', '-SkipBuild')
            Assert-Equal 0 $plain.Code $plain.Output
        }
    }
}
