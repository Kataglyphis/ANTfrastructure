#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# A CMake product's Windows build, driven by its settings file; Invoke-CmakeProductBuild.ps1 is the entry: see docs/cmake-product-build.md

Set-StrictMode -Version Latest

# No -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level
foreach ($sibling in 'WindowsScripts.Shared', 'WindowsBuild.Common', 'WindowsConfig.Common', 'WindowsTargetArch.Common',
    'WindowsCrossBundle.Common', 'WindowsMsiLicense.Common', 'WindowsCMake.Common', 'WindowsClang.Common', 'WindowsTesting.Common',
    'WindowsFormatting.Common', 'WindowsToolchain.Common', 'WindowsMsix.Common', 'WindowsPeHardening.Common',
    'WindowsWebDav.Common') {
    Import-Module (Join-Path $PSScriptRoot "$sibling.psm1") -DisableNameChecking -ErrorAction Stop
}

$script:Owner = 'Invoke-CmakeProductBuild.ps1'
$script:HubRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..' '..' '..'))
$script:GateKinds = @('Toolchain', 'Format', 'ClangTidy', 'Tests', 'Coverage', 'Benchmarks')
$script:SettingKeys = @{
    '' = 'Build', 'Format', 'ClangTidy', 'Tests', 'Coverage', 'Pgo', 'Benchmarks', 'Bundle', 'StageTests', 'Msix', 'WarningCensus', 'Hooks'
    'Build' = 'WorkspaceRootEnv', 'LogDir', 'FastBuildDir', 'LlvmBinPath', 'BuildOutputLogDir', 'Order', 'ProductRow',
        'CrossConfigurations', 'CrossConfigureArgs', 'Toolchain', 'CriticalGates', 'StopProcesses', 'EarlyWebDavDownload', 'Configurations'
    'Build.Toolchain' = 'Tools', 'Required'
    'Format' = 'Mode', 'CmakeExcludePattern'
    'ClangTidy' = 'Row', 'Checks', 'Extension', 'PreferCompilerTidy', 'FallbackModuleImportPattern'
    'Tests' = 'Row', 'AsanOptions'
    'Coverage' = 'ConfigureArgs', 'Objects', 'IgnoreRegex', 'MinLinePercent'
    'Pgo' = 'Row', 'Profile', 'ConfigureArgs', 'Train'
    'Benchmarks' = 'Row', 'Exe', 'Args'
    'Bundle' = 'RequireCompleteInstall', 'ForbidBuildTimeFiles', 'PeHardening'
    'StageTests' = 'ConfigureArgs', 'CrossConfigureArgs', 'SearchBuildBin', 'Suites', 'DebugSuite', 'Directories', 'Files'
    'StageTests.DebugSuite' = 'Row', 'Suite', 'Name'
    'Msix' = 'ManifestTemplate', 'Logo', 'VersionFile', 'Values', 'ValueEnv', 'ExeRelPath', 'FileName', 'Tokens'
    'WarningCensus' = 'Census'
    'Hooks' = 'Validate', 'PreConfigure', 'PostBuild', 'PostBundle', 'StageTests', 'MsixStage', 'MsixVerify', 'HubModules'
}
$script:RowKeys = @('BuildDir', 'BuildDirEnv', 'Preset', 'PresetEnv', 'Configuration', 'CleanBuildRoot', 'ConfigureArgs', 'Critical')
$script:SuiteKeys = @('Row', 'Exe', 'Glob', 'Kind', 'Args', 'AllowedSkips', 'Pdb', 'CrossOnly', 'MissingHint')

# A list setting without its null and empty entries, so an absent key yields no element at all.
function Get-CmakeProductList([System.Collections.IDictionary]$Config, [string]$Path) {
    return @(Get-ConfigValue -Config $Config -Path $Path | Where-Object { $null -ne $_ -and "$_" -ne '' })
}

# A key -From does not set stays absent, so the callee keeps its default; a key set to an empty list stays an empty list.
function Copy-CmakeProductListKey([System.Collections.IDictionary]$From, [System.Collections.IDictionary]$To, [string[]]$Key) {
    foreach ($name in $Key) { if ($From.Contains($name)) { $To[$name] = @($From[$name]) } }
}

function Assert-CmakeProductRequired {
    param([AllowNull()]$Table, [string[]]$Key, [string]$Path, [string]$Source)
    foreach ($name in $Key) {
        $value = if ($Table -is [System.Collections.IDictionary]) { $Table[$name] }
        if (-not "$value") { throw "$Source gives $Path no $name" }
    }
}

# One row or suite table: only the keys it may carry, and each one it needs.
function Assert-CmakeProductEntry {
    param([AllowNull()]$Table, [string[]]$Allowed, [string[]]$Key, [string]$Path, [string]$Source)
    Assert-ConfigKeySet -Config $Table -Allowed $Allowed -Path $Path -Source $Source -Owner $script:Owner
    Assert-CmakeProductRequired -Table $Table -Key $Key -Path $Path -Source $Source
}

function Assert-CmakeProductRows {
    param([System.Collections.IDictionary]$Config, [string]$Source, [string[]]$Order)
    $rows = Get-ConfigValue -Config $Config -Path 'Build.Configurations'
    if ($rows -isnot [System.Collections.IDictionary]) { throw "$Source sets no Build.Configurations table" }
    foreach ($name in $Order) {
        if (-not $rows.Contains($name)) { throw "$Source lists '$name' in Build.Order, which Build.Configurations does not define" }
    }
    foreach ($name in @($rows.Keys)) {
        Assert-CmakeProductEntry -Table $rows[$name] -Allowed $script:RowKeys -Key 'BuildDir', 'Preset', 'Configuration' -Path "Build.Configurations.$name" -Source $Source
    }
}

function Assert-CmakeProductReferences {
    param([System.Collections.IDictionary]$Config, [string]$Source, [string[]]$Order)
    $named = [ordered]@{}
    foreach ($path in 'Build.ProductRow', 'Build.CrossConfigurations', 'ClangTidy.Row', 'Tests.Row', 'Pgo.Row', 'Benchmarks.Row', 'StageTests.DebugSuite.Row') {
        $named[$path] = @(Get-CmakeProductList -Config $Config -Path $path)
    }
    foreach ($point in 'PreConfigure', 'PostBuild') {
        $map = Get-ConfigValue -Config $Config -Path "Hooks.$point"
        if ($null -ne $map -and $map -isnot [System.Collections.IDictionary]) { throw "$Source sets Hooks.$point to a value that maps no configuration to a hook" }
        $named["Hooks.$point"] = @(if ($map) { $map.Keys })
    }
    foreach ($path in $named.Keys) {
        foreach ($name in $named[$path]) {
            if ($Order -notcontains $name) { throw "$Source names '$name' in $path, which Build.Order does not list" }
        }
    }
}

# Staging runs in Build.ProductRow's steps, so a configuration built after it has no binaries yet.
function Assert-CmakeProductStagedRow {
    param([System.Collections.IDictionary]$Config, [string]$Source, [string[]]$Order, [string]$Row, [string]$Path)
    $product = [string](Get-ConfigValue -Config $Config -Path 'Build.ProductRow')
    if ($Order -notcontains $product) { return }
    if ($Order.IndexOf($Row) -gt $Order.IndexOf($product)) { throw "$Source names '$Row' in $Path, which Build.Order builds after Build.ProductRow '$product'" }
}

function Assert-CmakeProductSuites {
    param([System.Collections.IDictionary]$Config, [string]$Source, [string[]]$Order)
    $stage = Get-ConfigValue -Config $Config -Path 'StageTests'
    if ($null -eq $stage) { return }
    $suites = @($stage['Suites'] | Where-Object { $null -ne $_ })
    if ($suites.Count -eq 0) { throw "$Source gives StageTests no Suites" }
    for ($index = 0; $index -lt $suites.Count; $index++) {
        $path = "StageTests.Suites[$index]"
        Assert-CmakeProductEntry -Table $suites[$index] -Allowed $script:SuiteKeys -Key 'Row', 'Kind' -Path $path -Source $Source
        if ([bool]$suites[$index]['Exe'] -eq [bool]$suites[$index]['Glob']) { throw "$Source gives $path both or neither of Exe and Glob; it needs exactly one" }
        if ($Order -notcontains $suites[$index]['Row']) { throw "$Source names '$($suites[$index]['Row'])' in $path.Row, which Build.Order does not list" }
        Assert-CmakeProductStagedRow -Config $Config -Source $Source -Order $Order -Row $suites[$index]['Row'] -Path "$path.Row"
    }
    $debug = $stage['DebugSuite']
    if ($null -eq $debug) { return }
    Assert-CmakeProductRequired -Table $debug -Key 'Row', 'Suite', 'Name' -Path 'StageTests.DebugSuite' -Source $Source
    Assert-CmakeProductStagedRow -Config $Config -Source $Source -Order $Order -Row $debug['Row'] -Path 'StageTests.DebugSuite.Row'
    if (-not @($suites | Where-Object { $_['Exe'] -eq $debug['Suite'] })) {
        throw "$Source names '$($debug['Suite'])' in StageTests.DebugSuite.Suite, which no StageTests.Suites entry stages as its Exe"
    }
}

function Assert-CmakeProductValues {
    param([System.Collections.IDictionary]$Config, [string]$Source)
    $choices = [ordered]@{ 'Format.Mode' = @('check', 'rewrite'); 'Build.CriticalGates' = $script:GateKinds; 'Build.CrossConfigureArgs' = @('Corrosion', 'Vulkan') }
    foreach ($path in $choices.Keys) {
        foreach ($value in Get-CmakeProductList -Config $Config -Path $path) {
            if ($choices[$path] -notcontains $value) { throw "$Source sets $path to '$value', which is none of $($choices[$path] -join ', ')" }
        }
    }
    # Each section, then a setting it cannot run without.
    $needs = @('WarningCensus|Build.BuildOutputLogDir', 'WarningCensus|WarningCensus.Census', 'Bundle|Build.ProductRow', 'StageTests|Build.ProductRow',
        'Msix|Build.ProductRow', 'Msix|Msix.ManifestTemplate', 'Msix|Msix.Logo', 'Msix|Msix.FileName', 'ClangTidy|ClangTidy.Row',
        'Tests|Tests.Row', 'Benchmarks|Benchmarks.Row', 'Benchmarks|Benchmarks.Exe')
    foreach ($need in $needs) {
        $section, $key = $need -split '\|'
        if ($null -ne $Config[$section] -and -not "$(Get-ConfigValue -Config $Config -Path $key)") { throw "$Source sets $section without $key, which it needs" }
    }
    # Without a MsixStage hook the package stages the portable bundle, which only the Bundle section makes.
    if ($null -ne $Config['Msix'] -and $null -eq $Config['Bundle'] -and -not "$(Get-ConfigValue -Config $Config -Path 'Hooks.MsixStage')") {
        throw "$Source sets Msix without Bundle or Hooks.MsixStage, one of which it needs"
    }
}

function Assert-CmakeProductSettings {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [Parameter(Mandatory)][string]$Source)
    foreach ($path in $script:SettingKeys.Keys) {
        $section = if ($path) { Get-ConfigValue -Config $Config -Path $path } else { $Config }
        Assert-ConfigKeySet -Config $section -Allowed $script:SettingKeys[$path] -Path $path -Source $Source -Owner $script:Owner
    }
    $order = @(Get-CmakeProductList -Config $Config -Path 'Build.Order')
    # A psd1 table has no order, so the build order is a list of its own.
    if ($order.Count -eq 0) { throw "$Source sets no Build.Order, the configurations in the order they build" }
    Assert-CmakeProductRows -Config $Config -Source $Source -Order $order
    Assert-CmakeProductReferences -Config $Config -Source $Source -Order $order
    Assert-CmakeProductSuites -Config $Config -Source $Source -Order $order
    Assert-CmakeProductValues -Config $Config -Source $Source
    Assert-CmakeProductCoverage -Config $Config -Source $Source
    Assert-CmakeProductPgo -Config $Config -Source $Source
}

# Coverage profiles Tests.Row's run, so it needs that row and the binaries llvm-cov reads; a floor is a percentage.
function Assert-CmakeProductCoverage([System.Collections.IDictionary]$Config, [string]$Source) {
    $coverage = $Config['Coverage']
    if ($null -eq $coverage) { return }
    if (-not (Get-ConfigValue -Config $Config -Path 'Tests.Row')) { throw "$Source sets Coverage without Tests.Row, the configuration whose test run it profiles" }
    if (@(Get-CmakeProductList -Config $Config -Path 'Coverage.Objects').Count -eq 0) { throw "$Source gives Coverage no Objects, the test binaries llvm-cov reads" }
    $floor = $coverage['MinLinePercent']
    if ($null -ne $floor -and -not ($floor -is [ValueType] -and [double]$floor -ge 0 -and [double]$floor -le 100)) {
        throw "$Source sets Coverage.MinLinePercent to '$floor', not a number from 0 to 100"
    }
}

# Pgo trains and optimizes one configuration, writes one profile, and runs each Train binary by name with its Args.
function Assert-CmakeProductPgo([System.Collections.IDictionary]$Config, [string]$Source) {
    if ($null -eq $Config['Pgo']) { return }
    Assert-CmakeProductRequired -Table $Config['Pgo'] -Key 'Row', 'Profile' -Path 'Pgo' -Source $Source
    $train = @(Get-CmakeProductList -Config $Config -Path 'Pgo.Train')
    if ($train.Count -eq 0) { throw "$Source gives Pgo no Train, the runs that write its profiles" }
    foreach ($i in 0..($train.Count - 1)) { Assert-CmakeProductEntry -Table $train[$i] -Allowed 'Exe', 'Args' -Key 'Exe' -Path "Pgo.Train[$i]" -Source $Source }
}

<#
.SYNOPSIS
    Reads and checks a CMake product's settings file.
.DESCRIPTION
    Without -Path it reads <RepoRoot>\scripts\windows\Build-Windows.config.psd1, which BUILD_WINDOWS_CONFIG overrides; -Path wins
    over both. An unknown key in any section, a configuration Build.Order does not list or a section without what it needs throws.
.OUTPUTS
    [pscustomobject] ConfigPath, Config and WorkspaceRoot, as Get-BuildWorkspaceConfig returns them.
#>
function Read-CmakeProductSettings {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepoRoot, [string]$Path = '')
    $default = Join-Path $RepoRoot 'scripts' 'windows' 'Build-Windows.config.psd1'
    $settings = if ($Path) {
        Invoke-WithProcessEnvironment -Environment @{ BUILD_WINDOWS_CONFIG = $Path } -ScriptBlock { Get-BuildWorkspaceConfig -DefaultConfigPath $default -RepoRoot $RepoRoot }
    } else { Get-BuildWorkspaceConfig -DefaultConfigPath $default -RepoRoot $RepoRoot }
    Assert-CmakeProductSettings -Config $settings.Config -Source $settings.ConfigPath
    return $settings
}

function Resolve-CmakeProductHook([string]$Name, [string]$Point, [string]$Source) {
    $command = Get-Command -Name $Name -CommandType Function -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) {
        throw "$Source sets Hooks.$Point to '$Name', which no imported function answers: import the module that defines it before calling $script:Owner"
    }
    return $command
}

<#
.SYNOPSIS
    The hook functions Hooks names, resolved before the log opens.
.DESCRIPTION
    The consumer's Build-Windows.ps1 imports the module that defines them. PreConfigure and PostBuild map a configuration to a function.
.OUTPUTS
    [hashtable] hook point -> CommandInfo, or configuration -> CommandInfo for PreConfigure and PostBuild.
#>
function Import-CmakeProductHooks {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Settings)
    $hooks = @{}
    $section = Get-ConfigValue -Config $Settings.Config -Path 'Hooks'
    if ($null -eq $section) { return $hooks }
    foreach ($point in @($section.Keys | Where-Object { $_ -ne 'HubModules' })) {
        $value = $section[$point]
        if ($value -isnot [System.Collections.IDictionary]) {
            $hooks[$point] = Resolve-CmakeProductHook -Name $value -Point $point -Source $Settings.ConfigPath
            continue
        }
        $map = @{}
        foreach ($row in $value.Keys) { $map[$row] = Resolve-CmakeProductHook -Name $value[$row] -Point "$point.$row" -Source $Settings.ConfigPath }
        $hooks[$point] = $map
    }
    return $hooks
}

function New-CmakeProductRow {
    param([pscustomobject]$Settings, [string]$Name, [string]$Suffix, [string]$Workspace, [string]$FastRoot)
    $row = Get-BuildConfigurationRow -Config $Settings.Config -Name $Name -ConfigPath $Settings.ConfigPath
    $buildDir = "$($row.BuildDir)$Suffix"
    $root = if ($FastRoot) { $FastRoot } else { $Workspace }
    return [pscustomobject]@{
        Name = $Name; Preset = $row.Preset; Configuration = $row.Configuration; BuildDir = $buildDir
        BuildPath = Join-Path $root $buildDir; WorkspaceBuildPath = Join-Path $Workspace $buildDir
        CleanBuildRoot = [bool]$row.Row['CleanBuildRoot']; ConfigureArgs = @($row.Row['ConfigureArgs'] | Where-Object { $_ })
        Critical = $row.Row['Critical'] -ne $false
    }
}

<#
.SYNOPSIS
    The state every step and hook reads: paths, the target, the selected configurations and the options.
.DESCRIPTION
    A configuration's build dir gains -<arch> on a cross build and -<Variant> with a variant. With a fast directory it builds under
    <FastBuildDir>\<Variant> and syncs back to the workspace; without one it builds in place. A command-line value beats the
    settings: -LogDir, then BUILD_LOG_DIR, then Build.LogDir; also -FastBuildDir and -LlvmBinPath.
.PARAMETER Options
    The entry script's parameters by name.
#>
function New-CmakeProductState {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Settings,
        [Parameter(Mandatory)][string]$RepoRoot,
        [System.Collections.IDictionary]$Options = @{},
        [System.Collections.IDictionary]$Hooks = @{}
    )
    $build = $Settings.Config['Build']
    $arch = Get-WindowsTargetArch -Arch ([string]$Options['TargetArch'])
    $packageArch = Get-WindowsPackageArch -Arch $arch
    $isCross = Test-WindowsCrossTarget -Arch $arch
    $variant = [string]$Options['Variant']
    $variantSuffix = if ($variant) { "-$variant" } else { '' }
    $workspace = Resolve-WorkspacePath -Path (Get-OrDefault ([string]$Options['WorkspaceDir']) $Settings.WorkspaceRoot)
    $fastDir = Get-OrDefault ([string]$Options['FastBuildDir']) ([string]$build['FastBuildDir'])
    $fastRoot = if ($fastDir -and $variant) { Join-Path $fastDir $variant } else { $fastDir }
    $order = @(Get-CmakeProductList -Config $Settings.Config -Path 'Build.Order')
    $configurations = @(if ($Options.Contains('Configurations')) { $Options['Configurations'] } else { 'all' })
    $pgo = Get-OrDefault ([string]$Options['PgoProfile']) ([string](Get-ConfigValue -Config $Settings.Config -Path 'Pgo.Profile'))
    # An instrumented build must not reach a package, so training builds its configuration alone.
    $pgoRow = [string](Get-ConfigValue -Config $Settings.Config -Path 'Pgo.Row')
    if ($Options['PgoTrain'] -and $pgoRow) { $configurations = @($pgoRow) }
    $requested = Get-SelectedConfigurations -Configurations $configurations -AvailableConfigurations $order
    $rows = [ordered]@{}
    foreach ($name in $order) {
        $rows[$name] = New-CmakeProductRow -Settings $Settings -Name $name -Suffix "$(if ($isCross) { "-$arch" })$variantSuffix" -Workspace $workspace -FastRoot $fastRoot
    }
    return [pscustomobject]@{
        Context = $null; Settings = $Settings.Config; ConfigPath = $Settings.ConfigPath; Options = $Options; Hooks = $Hooks
        Arguments = $(if ($Options['HookArguments']) { $Options['HookArguments'] } else { @{} })
        Workspace = $workspace; RepoRoot = $RepoRoot; HubRoot = $script:HubRoot
        # CPack's processor name is the triple's first component.
        Arch = $arch; PackageArch = $packageArch; CpackArch = (Get-ClangTargetTriple -Arch $arch).Split('-')[0]; IsCross = $isCross
        Variant = $variant; VariantSuffix = $variantSuffix; FastRoot = $fastRoot
        LlvmBinPath = Get-OrDefault ([string]$Options['LlvmBinPath']) ([string]$build['LlvmBinPath'])
        LogDir = Get-OrDefault ([string]$Options['LogDir']) (Get-OrDefault $env:BUILD_LOG_DIR (Get-OrDefault ([string]$build['LogDir']) 'logs'))
        Requested = @($order | Where-Object { $requested.Contains($_) }); Rows = $rows
        Selected = @(if (-not $Options['SkipBuild']) { $order | Where-Object { $requested.Contains($_) } })
        ProductRow = [string]$build['ProductRow']; StageTests = [bool]$Options['StageTests']
        PgoProfile = $(if ($pgo) { [IO.Path]::GetFullPath(($pgo -replace '[\\/]', [IO.Path]::DirectorySeparatorChar), $workspace) } else { '' })
        DistDir = Join-Path $workspace 'dist' "windows-$packageArch$variantSuffix"; TestsDir = Join-Path $workspace 'dist' "windows-$packageArch-tests"
    }
}

# A cross build makes only Build.CrossConfigurations, and the benchmarks' one only without the benchmarks.
function Assert-CmakeProductCrossSelection([pscustomobject]$Product) {
    $cross = @(Get-CmakeProductList -Config $Product.Settings -Path 'Build.CrossConfigurations')
    $benchmarks = Get-ConfigValue -Config $Product.Settings -Path 'Benchmarks.Row'
    $skipPerf = [bool]$Product.Options['SkipPerfTests']
    $refused = @($Product.Requested | Where-Object { $cross -notcontains $_ -or ($_ -eq $benchmarks -and -not $skipPerf) })
    if ($refused.Count -eq 0) { return }
    $builds = @($cross | ForEach-Object { if ($_ -eq $benchmarks) { "$_ with -SkipPerfTests" } else { $_ } })
    $list = if ($builds.Count) { $builds -join ', ' } else { 'no configuration' }
    throw "-TargetArch $($Product.Arch) builds $list, not $($refused -join ', ') (third_party/ANTfrastructure/docs/windows-cross-builds.md)."
}

<#
.SYNOPSIS
    Refuses a run the settings cannot carry, before the log opens.
.DESCRIPTION
    A cross build refuses a configuration outside Build.CrossConfigurations, and the Benchmarks configuration without -SkipPerfTests.
    -WarningCensus and -StageTests need their sections.
#>
function Assert-CmakeProductSelection {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Product)
    foreach ($section in 'WarningCensus', 'StageTests', 'Coverage') {
        if ($Product.Options[$section] -and $null -eq $Product.Settings[$section]) { throw "-$section needs a $section section in $($Product.ConfigPath)" }
    }
    if ($Product.Options['PgoTrain']) {
        if ($null -eq $Product.Settings['Pgo']) { throw "-PgoTrain needs a Pgo section in $($Product.ConfigPath)" }
        $clash = @('StageTests', 'Coverage', 'SkipBuild' | Where-Object { $Product.Options[$_] }) + @(if ($Product.IsCross) { "-TargetArch $($Product.Arch)" })
        if ($clash.Count) { throw "-PgoTrain builds and runs an instrumented Pgo.Row on this host that must not ship, so it takes no $($clash -join ', ')" }
    }
    # The profiles come from the test run here, which a cross build and -SkipTests leave out.
    if ($Product.Options['Coverage'] -and ($Product.IsCross -or $Product.Options['SkipTests'])) {
        throw "-Coverage profiles the test run on this host, so it takes neither a cross -TargetArch nor -SkipTests"
    }
    if ($Product.IsCross) { Assert-CmakeProductCrossSelection $Product }
}

function New-CmakeProductStep([string]$Name, [string]$Kind, [string]$Row = '', [bool]$Critical = $false) {
    return [pscustomobject]@{ Name = $Name; Kind = $Kind; Row = $Row; Critical = $Critical }
}

# A gate fails the run at its end; listed in Build.CriticalGates it also stops the run.
function Test-CmakeProductCriticalGate([pscustomobject]$Product, [string]$Gate) {
    return (Get-CmakeProductList -Config $Product.Settings -Path 'Build.CriticalGates') -contains $Gate
}

function Get-CmakeProductFormatSteps([pscustomobject]$Product) {
    $format = $Product.Settings['Format']
    if ($Product.Options['SkipFormat'] -or $null -eq $format) { return }
    $critical = Test-CmakeProductCriticalGate $Product 'Format'
    # -ApplyFormat rewrites where the settings only check: a repo-wide sweep collides with work in flight, so it is the caller's call.
    if ($Product.Options['ApplyFormat'] -or $format['Mode'] -eq 'rewrite') {
        New-CmakeProductStep 'cmake-format (rewrite)' 'CmakeFormat' '' $critical
        New-CmakeProductStep 'clang-format (rewrite)' 'ClangFormat' '' $critical
        return
    }
    New-CmakeProductStep 'clang-format check' 'ClangFormatCheck' '' $critical
}

# Producer steps are always critical: a later step would only package or stage what is missing.
function Get-CmakeProductProducerSteps([pscustomobject]$Product) {
    $row = $Product.ProductRow
    if ($null -ne $Product.Settings['Bundle']) {
        New-CmakeProductStep "Portable bundle ($($Product.Arch))" 'Bundle' $row $true
        if ($Product.Settings['Bundle']['PeHardening']) { New-CmakeProductStep "PE hardening ($($Product.Arch))" 'PeHardening' $row $true }
    }
    if ($Product.StageTests) { New-CmakeProductStep "Stage tests ($($Product.Arch))" 'StageTests' $row $true }
}

function Get-CmakeProductCheckSteps([pscustomobject]$Product, [string]$Name) {
    $options = $Product.Options
    $native = -not $Product.IsCross
    $owns = { param($Path) (Get-ConfigValue -Config $Product.Settings -Path $Path) -eq $Name }
    # Non-critical, so a red census still lets every later build, package and stage run.
    if ($options['WarningCensus']) { New-CmakeProductStep "Warning census (windows-$($Product.PackageArch)-$Name)" 'Census' $Name }
    if (-not $options['SkipTidy'] -and (& $owns 'ClangTidy.Row')) { New-CmakeProductStep 'clang-tidy (Src)' 'Tidy' $Name (Test-CmakeProductCriticalGate $Product 'ClangTidy') }
    # A cross build's tests run on the target, from the staged tree.
    if ($native -and -not $options['SkipTests'] -and (& $owns 'Tests.Row')) { New-CmakeProductStep "Tests: $Name" 'Tests' $Name (Test-CmakeProductCriticalGate $Product 'Tests') }
    if ($options['Coverage'] -and (& $owns 'Tests.Row')) { New-CmakeProductStep "Coverage: $Name" 'Coverage' $Name (Test-CmakeProductCriticalGate $Product 'Coverage') }
    if ($native -and -not $options['SkipPerfTests'] -and (& $owns 'Benchmarks.Row')) { New-CmakeProductStep 'Benchmarks' 'Benchmarks' $Name (Test-CmakeProductCriticalGate $Product 'Benchmarks') }
}

function Get-CmakeProductRowSteps([pscustomobject]$Product, [string]$Name) {
    $row = $Product.Rows[$Name]
    New-CmakeProductStep "Configure/Build: $($row.Preset)$(if ($Product.IsCross) { " (cross, $($Product.Arch))" })" 'RowBuild' $Name $row.Critical
    if ($Product.Options['PgoTrain']) {
        New-CmakeProductStep "PGO training: $Name" 'PgoTrain' $Name $true
    } else {
        Get-CmakeProductCheckSteps $Product $Name
        if ($Name -eq $Product.ProductRow) { Get-CmakeProductProducerSteps $Product }
    }
    if ($Product.FastRoot) { New-CmakeProductStep "Sync $Name artifacts" 'Sync' $Name }
}

<#
.SYNOPSIS
    The run's steps in order, as {Name, Kind, Row, Critical}; nothing runs.
.DESCRIPTION
    The fast-directory cache and the Environment Setup only when their directories are set and -SkipBuild is not; the early WebDAV
    download, Tool versions and the format steps; per selected configuration its build, census, clang-tidy, tests and benchmarks,
    then for Build.ProductRow the bundle, PE hardening and staged tests, then the sync; MSIX last. Cache and WebDav run outside
    Invoke-BuildStep, and Log is a line in the log.
#>
function Get-CmakeProductStepPlan {
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param([Parameter(Mandatory)][pscustomobject]$Product)
    $build = -not $Product.Options['SkipBuild']
    $steps = @(
        if ($Product.FastRoot -and $build) { New-CmakeProductStep 'Fast build cache' 'Cache' }
        if (Get-ConfigValue -Config $Product.Settings -Path 'Build.EarlyWebDavDownload') { New-CmakeProductStep 'Early WebDAV .pfx download' 'WebDav' }
        if ($Product.LlvmBinPath -and $build) { New-CmakeProductStep 'Environment Setup' 'Environment' '' $true }
        if ($null -ne (Get-ConfigValue -Config $Product.Settings -Path 'Build.Toolchain')) {
            New-CmakeProductStep 'Tool versions' 'Toolchain' '' (Test-CmakeProductCriticalGate $Product 'Toolchain')
        }
        if (-not $Product.Options['PgoTrain']) { Get-CmakeProductFormatSteps $Product }
        foreach ($name in $Product.Selected) { Get-CmakeProductRowSteps $Product $name }
    )
    if ($Product.Options['SkipMsix'] -or $Product.Options['PgoTrain'] -or $null -eq $Product.Settings['Msix']) { return $steps }
    if ($Product.Selected -contains $Product.ProductRow) { return $steps + @(New-CmakeProductStep 'MSIX packaging' 'Msix' $Product.ProductRow $true) }
    return $steps + @(New-CmakeProductStep "DEBUG: MSIX packaging skipped because $($Product.ProductRow) was not selected." 'Log')
}

<#
.SYNOPSIS
    KATAGLYPHIS_PGO for a configuration: empty off Pgo.Row, GENERATE under -PgoTrain, USE when the profile exists, else OFF.
.DESCRIPTION
    A cross build stays OFF: its profile would come from the host's architecture, not the target's.
#>
function Get-CmakeProductPgoMode {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Product, [Parameter(Mandatory)][string]$Name)
    if ($Name -ne (Get-ConfigValue -Config $Product.Settings -Path 'Pgo.Row')) { return '' }
    if ($Product.Options['PgoTrain']) { return 'GENERATE' }
    if (-not $Product.IsCross -and (Test-Path -LiteralPath $Product.PgoProfile -PathType Leaf)) { return 'USE' }
    return 'OFF'
}

<#
.SYNOPSIS
    A configuration's configure arguments: its own, the PreConfigure hook's, the staged-test ones, then the cross ones.
.DESCRIPTION
    StageTests.ConfigureArgs apply to Build.ProductRow under -StageTests, StageTests.CrossConfigureArgs also need a cross build, and
    Build.CrossConfigureArgs picks Get-CrossConfigureArgs' -Corrosion and -Vulkan.
#>
function Get-CmakeProductConfigureArgs {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Product, [Parameter(Mandatory)][pscustomobject]$Row, [string[]]$HookArgs = @())
    $staged = $Product.StageTests -and $Row.Name -eq $Product.ProductRow
    $covered = $Product.Options['Coverage'] -and $Row.Name -eq (Get-ConfigValue -Config $Product.Settings -Path 'Tests.Row')
    $pgo = Get-CmakeProductPgoMode -Product $Product -Name $Row.Name
    $flags = @{}
    foreach ($name in Get-CmakeProductList -Config $Product.Settings -Path 'Build.CrossConfigureArgs') { $flags[$name] = $true }
    return @(
        $Row.ConfigureArgs
        $HookArgs
        if ($covered) { Get-CmakeProductList -Config $Product.Settings -Path 'Coverage.ConfigureArgs' }
        # A mode on every Pgo.Row configure, so a reused build tree never keeps the cached one of an earlier run.
        if ($pgo) { "-DKATAGLYPHIS_PGO=$pgo" }
        if ($pgo -eq 'GENERATE') { Get-CmakeProductList -Config $Product.Settings -Path 'Pgo.ConfigureArgs' }
        if ($pgo -eq 'USE') { "-DKATAGLYPHIS_PGO_PROFILE=$($Product.PgoProfile.Replace('\', '/'))" }
        if ($staged) { Get-CmakeProductList -Config $Product.Settings -Path 'StageTests.ConfigureArgs' }
        if ($staged -and $Product.IsCross) { Get-CmakeProductList -Config $Product.Settings -Path 'StageTests.CrossConfigureArgs' }
        Get-CrossConfigureArgs -Arch $Product.Arch @flags
    ) | Where-Object { $_ }
}

# The binaries one suite entry names: its Exe, or every Glob match sorted by name.
function Resolve-CmakeProductSuiteSource([System.Collections.IDictionary]$Spec, [string]$BuildPath) {
    if ($Spec['Exe']) { return @(Join-Path $BuildPath $Spec['Exe'] | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }) }
    return @(Get-ChildItem -LiteralPath $BuildPath -Filter $Spec['Glob'] -File -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object FullName)
}

# A New-StagedTestTree row; Args and AllowedSkips are copied only when the entry has them, since an empty list still refuses every skip.
function ConvertTo-CmakeProductSuiteRow([System.Collections.IDictionary]$Spec, [string]$Source, [string]$Name) {
    $row = @{ Source = $Source; Name = $Name; Kind = $Spec['Kind']; Pdb = [bool]$Spec['Pdb'] }
    Copy-CmakeProductListKey -From $Spec -To $row -Key 'Args', 'AllowedSkips'
    return $row
}

# The cross build's Debug (ASan) suite, staged beside the release ones under its own name with the runner's debug CRT.
function Get-CmakeProductDebugSuite([pscustomobject]$Product, [System.Collections.IDictionary]$Stage, [System.Collections.Generic.List[string]]$Missing) {
    $debug = $Stage['DebugSuite']
    if (-not $Product.IsCross -or $null -eq $debug -or $Product.Selected -notcontains $debug['Row']) { return $null }
    $source = Join-Path $Product.Rows[$debug['Row']].BuildPath $debug['Suite']
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { $Missing.Add("The $($debug['Row']) build made no $source"); return $null }
    $spec = @($Stage['Suites'] | Where-Object { $_['Exe'] -eq $debug['Suite'] })[0]
    $row = ConvertTo-CmakeProductSuiteRow -Spec $spec -Source $source -Name $debug['Name']
    $row['Pdb'] = $false
    $row['DebugCrt'] = $Product.PackageArch
    return $row
}

<#
.SYNOPSIS
    The suites -StageTests stages, as New-StagedTestTree rows, and the cross Debug suite.
.DESCRIPTION
    An entry whose configuration is not selected, or a CrossOnly one on a native build, is left out. Every missing binary is named
    in one throw, with the entry's MissingHint.
.OUTPUTS
    [pscustomobject] Suites and DebugSuite ($null unless a cross build selected its configuration).
#>
function Get-CmakeProductTestSuites {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Product)
    $stage = $Product.Settings['StageTests']
    $suites = [System.Collections.Generic.List[object]]::new()
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($spec in @($stage['Suites'])) {
        if ($Product.Selected -notcontains $spec['Row'] -or ($spec['CrossOnly'] -and -not $Product.IsCross)) { continue }
        $buildPath = $Product.Rows[$spec['Row']].BuildPath
        $sources = @(Resolve-CmakeProductSuiteSource -Spec $spec -BuildPath $buildPath)
        if ($sources.Count -eq 0) {
            $missing.Add("The $($spec['Row']) build made no $(Join-Path $buildPath "$($spec['Exe'])$($spec['Glob'])")$(if ($spec['MissingHint']) { " ($($spec['MissingHint']))" })")
            continue
        }
        foreach ($source in $sources) { $suites.Add((ConvertTo-CmakeProductSuiteRow -Spec $spec -Source $source -Name (Split-Path -Leaf $source))) }
    }
    $debug = Get-CmakeProductDebugSuite -Product $Product -Stage $stage -Missing $missing
    if ($missing.Count -gt 0) { throw ($missing -join '; ') }
    return [pscustomobject]@{ Suites = $suites.ToArray(); DebugSuite = $debug }
}

# {Name} placeholders from -Values; an unknown name throws, so a misspelt one cannot ship as literal text.
function Expand-CmakeProductTemplate([string]$Text, [hashtable]$Values) {
    $unknown = @([regex]::Matches($Text, '\{(\w+)\}') | ForEach-Object { $_.Groups[1].Value } | Where-Object { -not $Values.ContainsKey($_) })
    if ($unknown.Count) { throw "The Msix setting '$Text' names {$($unknown[0])}, which is none of $(@($Values.Keys | Sort-Object) -join ', ')" }
    return $Text -replace '\{(\w+)\}', { [string]$Values[$_.Groups[1].Value] }
}

<#
.SYNOPSIS
    The MSIX file name, the manifest's token map and the executable's staged path, from the Msix section.
.DESCRIPTION
    {Version}, {PackageArch}, {CpackArch}, {VariantSuffix}, {ExeRelPath}, {VersionText} with Msix.VersionFile, and every Msix.Values
    name, each overridden by its Msix.ValueEnv variable when that is set and not blank.
#>
function Get-CmakeProductMsixPlan {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Product, [Parameter(Mandatory)][string]$Version, [string]$VersionText = '')
    $msix = $Product.Settings['Msix']
    $values = @{ Version = $Version; PackageArch = $Product.PackageArch; CpackArch = $Product.CpackArch; VariantSuffix = $Product.VariantSuffix }
    if ($msix['VersionFile']) { $values['VersionText'] = $VersionText }
    $defaults = if ($msix['Values']) { $msix['Values'] } else { @{} }
    foreach ($name in $defaults.Keys) { $values[$name] = [string]$defaults[$name] }
    $overrides = if ($msix['ValueEnv']) { $msix['ValueEnv'] } else { @{} }
    foreach ($name in $overrides.Keys) {
        $value = [Environment]::GetEnvironmentVariable($overrides[$name])
        if (-not [string]::IsNullOrWhiteSpace($value)) { $values[$name] = $value }
    }
    $values['ExeRelPath'] = Expand-CmakeProductTemplate -Text ([string]$msix['ExeRelPath']) -Values $values
    $templates = if ($msix['Tokens']) { $msix['Tokens'] } else { @{} }
    $tokens = @{}
    foreach ($token in $templates.Keys) { $tokens[$token] = Expand-CmakeProductTemplate -Text ([string]$templates[$token]) -Values $values }
    return [pscustomobject]@{ FileName = Expand-CmakeProductTemplate -Text $msix['FileName'] -Values $values; TokenMap = $tokens; ExeRelPath = $values['ExeRelPath'] }
}

<#
.SYNOPSIS
    Runs one hook with -Product, -Row for a configuration's hook and -Arguments by name; returns the last table it wrote.
.DESCRIPTION
    The last table, not all output, so a hub call's chatter inside a hook cannot become its result. A hook the settings do not name
    returns $null.
#>
function Invoke-CmakeProductHook {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Product,
        [Parameter(Mandatory)][string]$Point,
        [string]$Row = '',
        [System.Collections.IDictionary]$Arguments = @{}
    )
    $hook = $Product.Hooks[$Point]
    if ($hook -is [System.Collections.IDictionary]) { $hook = $hook[$Row] }
    if (-not $hook) { return $null }
    $splat = @{ Product = $Product }
    if ($Row) { $splat['Row'] = $Product.Rows[$Row] }
    foreach ($name in $Arguments.Keys) { $splat[$name] = $Arguments[$name] }
    return @(& $hook @splat) | Where-Object { $_ -is [System.Collections.IDictionary] } | Select-Object -Last 1
}

# Only with a fast directory: the hub's cache layout would otherwise move an in-place build's sccache and cargo homes.
function Invoke-CmakeProductCache([pscustomobject]$Product, [pscustomobject]$Step) {
    $null = Initialize-BuildCacheEnvironment -Context $Product.Context -FastBuildDir $Product.FastRoot
}

# Optional: the .pfx only signs the MSIX, so a failed download must not fail the build.
function Invoke-CmakeProductWebDav([pscustomobject]$Product, [pscustomobject]$Step) {
    $webDav = Get-WebDavEnvironmentSettings -WorkspacePath $Product.Workspace
    if (-not $webDav) {
        Write-BuildLog -Context $Product.Context -Message 'DEBUG: Early WebDAV step skipped: missing WebDAV parameters.'
        return
    }
    Invoke-BuildOptional -Context $Product.Context -Name $Step.Name -Script {
        Invoke-EarlyWebDavDownload -Context $Product.Context -WorkspacePath $Product.Workspace -WebDavHost $webDav.Host -WebDavUser $webDav.User `
            -WebDavPass $webDav.Pass -WebDavRemote $webDav.Remote -WebDavLocal $webDav.Local
    }
}

function Invoke-CmakeProductEnvironment([pscustomobject]$Product, [pscustomobject]$Step) {
    $llvm = $Product.LlvmBinPath
    if (-not (Test-Path -LiteralPath $llvm)) {
        $clangCl = Get-Command 'clang-cl.exe' -ErrorAction SilentlyContinue
        if ($clangCl) { $llvm = Split-Path -Parent $clangCl.Source }
    }
    Add-DirectoriesToPath @(@($llvm) + @(if ($env:USERPROFILE) { Join-Path $env:USERPROFILE 'scoop\shims' }))
    Write-BuildLog -Context $Product.Context -Message "PATH front: $llvm and the Scoop shims (when present)"
}

function Invoke-CmakeProductToolchain([pscustomobject]$Product, [pscustomobject]$Step) {
    $toolchain = $Product.Settings['Build']['Toolchain']
    $required = @(Get-CmakeProductList -Config $toolchain -Path 'Required')
    $tools = if ($toolchain['Tools']) { $toolchain['Tools'] } else { @{} }
    Invoke-ToolchainChecks -Context $Product.Context -ToolArguments $tools -RequiredTools $required -FailOnMissingRequiredTools:($required.Count -gt 0)
}

function Invoke-CmakeProductCmakeFormat([pscustomobject]$Product, [pscustomobject]$Step) {
    $WorkspacePath = $Product.Workspace
    # The Linux lane's pinned cmake-format, so both lanes format the same bytes.
    $cmakeFormatProject = Join-Path $WorkspacePath 'third_party\ANTfrastructure\quality\cmake-format'
    Invoke-CmakeFormatStep -Context $Product.Context -WorkspacePath $WorkspacePath -UvProjectPath $cmakeFormatProject `
        -ExcludePattern @(Get-CmakeProductList -Config $Product.Settings -Path 'Format.CmakeExcludePattern')
}

function Invoke-CmakeProductClangFormat([pscustomobject]$Product, [pscustomobject]$Step) {
    Invoke-ClangFormatStep -Context $Product.Context -WorkspacePath $Product.Workspace
}

# The hub requires its LLVM_WINDOWS_VERSION clang-format, so Linux grades the same bytes.
function Invoke-CmakeProductClangFormatCheck([pscustomobject]$Product, [pscustomobject]$Step) {
    Invoke-ClangFormatCheck -Context $Product.Context -WorkspacePath $Product.Workspace -FailOnDeviation
}

# This build's compiler output alone, beside the combined log, which the warning census reads.
function Get-CmakeProductBuildLog([pscustomobject]$Product, [pscustomobject]$Row) {
    $dir = Get-ConfigValue -Config $Product.Settings -Path 'Build.BuildOutputLogDir'
    if (-not $dir) { return '' }
    return Join-Path $Product.Workspace ($dir -replace '[\\/]', [IO.Path]::DirectorySeparatorChar) "$(Split-Path -Leaf $Row.BuildPath).log"
}

# Inside the configuration's step, so a CPack failure fails the producer with the generator's own log.
function Invoke-CmakeProductPackage([pscustomobject]$Product, [pscustomobject]$Row) {
    $packageArgs = @(Get-CmakeBuildArgs -Context $Product.Context -BuildPath $Row.BuildPath -Target 'package' -Configuration $Row.Configuration `
            -ParallelJobs ([int]$Product.Options['ParallelJobs']) -CpuCount ([Environment]::ProcessorCount))
    Write-BuildLog -Context $Product.Context -Message "DEBUG: Package command: cmake $($packageArgs -join ' ')"
    try { $null = Invoke-BuildExternal -Context $Product.Context -File 'cmake' -Parameters $packageArgs }
    catch {
        Write-CPackGeneratorLog -Context $Product.Context -BuildPath $Row.BuildPath
        throw
    }
}

function Invoke-CmakeProductRowBuild([pscustomobject]$Product, [pscustomobject]$Step) {
    $row = $Product.Rows[$Step.Row]
    $pre = Invoke-CmakeProductHook -Product $Product -Point 'PreConfigure' -Row $row.Name
    $build = @{
        Context = $Product.Context; BuildPath = $row.BuildPath; Preset = $row.Preset; Configuration = $row.Configuration
        CleanBuildRoot = $row.CleanBuildRoot; ParallelJobs = [int]$Product.Options['ParallelJobs']
        VerboseOutput = [bool]$Product.Options['VerboseBuild']; DisableSccache = [bool]$Product.Options['DisableSccache']
        ConfigureExtraArgs = @(Get-CmakeProductConfigureArgs -Product $Product -Row $row -HookArgs @(if ($pre) { $pre['ConfigureArgs'] }))
    }
    $log = Get-CmakeProductBuildLog -Product $Product -Row $row
    if ($log) { $build['BuildOutputLog'] = $log }
    Write-CmakeProductPgoMode -Product $Product -Row $row
    # No -S is passed, so the preset's sourceDir applies and the workspace must be the current directory.
    Push-Location -LiteralPath $Product.Workspace
    try { Invoke-CmakeConfigureAndBuild @build } finally { Pop-Location }
    $null = Invoke-CmakeProductHook -Product $Product -Point 'PostBuild' -Row $row.Name
    if ($row.Name -eq $Product.ProductRow -and -not $Product.Options['PgoTrain']) { Invoke-CmakeProductPackage -Product $Product -Row $row }
}

# The log names the profile a build read, and warns when Pgo.Row builds without one.
function Write-CmakeProductPgoMode([pscustomobject]$Product, [pscustomobject]$Row) {
    $context = $Product.Context
    switch (Get-CmakeProductPgoMode -Product $Product -Name $Row.Name) {
        'GENERATE' { Write-BuildLog -Context $context -Message "PGO: $($Row.Name) is instrumented; the training merges into $($Product.PgoProfile)" }
        'USE' { Write-BuildLog -Context $context -Message "PGO: $($Row.Name) reads $($Product.PgoProfile)" }
        'OFF' {
            $why = if ($Product.IsCross) { "a cross build reads no profile trained on the host" } else { "no profile at $($Product.PgoProfile)" }
            Write-BuildLogWarning -Context $context -Message "PGO: $($Row.Name) builds without PGO: $why"
        }
    }
}

function Invoke-CmakeProductCensus([pscustomobject]$Product, [pscustomobject]$Step) {
    $row = $Product.Rows[$Step.Row]
    $census = Join-Path $Product.Workspace (Get-ConfigValue -Config $Product.Settings -Path 'WarningCensus.Census')
    $arguments = @((Join-Path $Product.HubRoot 'linux' 'scripts' 'verify_warning_census.py'), '--lane', "windows-$($Product.PackageArch)-$($row.Name)",
        '--census', $census, (Get-CmakeProductBuildLog -Product $Product -Row $row))
    $null = Invoke-BuildExternal -Context $Product.Context -File 'python' -Parameters $arguments
}

# The compiler's own clang-tidy reads the BMIs that compiler built; any other must skip every TU that imports a module.
function Get-CmakeProductCompilerTidy([string]$BuildRoot) {
    $cache = Join-Path $BuildRoot 'CMakeCache.txt'
    $text = if (Test-Path -LiteralPath $cache -PathType Leaf) { [IO.File]::ReadAllText($cache) } else { '' }
    $compiler = [regex]::Match($text, '(?m)^CMAKE_CXX_COMPILER:[A-Z]+=(.+?)\r?$').Groups[1].Value
    $tidy = if ($compiler) { Join-Path (Split-Path -Parent $compiler) 'clang-tidy.exe' } else { '' }
    $found = $tidy -and (Test-Path -LiteralPath $tidy -PathType Leaf)
    return [pscustomobject]@{ Cache = $cache; Compiler = $compiler; Tidy = $(if ($found) { $tidy } else { '' }) }
}

function Invoke-CmakeProductTidy([pscustomobject]$Product, [pscustomobject]$Step) {
    $settings = $Product.Settings['ClangTidy']
    $context = $Product.Context
    $tidyArgs = @{ Context = $context; WorkspacePath = $Product.Workspace; BuildRoot = $Product.Rows[$Step.Row].BuildPath }
    Copy-CmakeProductListKey -From $settings -To $tidyArgs -Key 'Checks', 'Extension'
    $path = $env:PATH
    $own = Get-CmakeProductCompilerTidy -BuildRoot $tidyArgs.BuildRoot
    if ($settings['PreferCompilerTidy'] -and $own.Tidy) {
        $path = "$(Split-Path -Parent $own.Tidy)$([IO.Path]::PathSeparator)$path"
        $tidyArgs['ModuleImportPattern'] = '(?!)'
        Write-BuildLog -Context $context -Message "clang-tidy: the compiler's own, $($own.Tidy); every Src/ TU analysed"
    } elseif ($settings['FallbackModuleImportPattern']) {
        $tidyArgs['ModuleImportPattern'] = $settings['FallbackModuleImportPattern']
        $compiler = if ($own.Compiler) { $own.Compiler } else { "no CMAKE_CXX_COMPILER in $($own.Cache)" }
        Write-BuildLog -Context $context -Message "clang-tidy: none beside the compiler ($compiler); every TU that needs a BMI is skipped"
    }
    Invoke-WithProcessEnvironment -Environment @{ PATH = $path } -ScriptBlock { Invoke-ClangTidyFixStep @tidyArgs }
}

function Invoke-CmakeProductTests([pscustomobject]$Product, [pscustomobject]$Step) {
    $row = $Product.Rows[$Step.Row]
    $environment = @{}
    # The hub logs sanitizer reports to files beside the tests; a later log_path wins, so they reach ctest's output.
    $asan = Get-ConfigValue -Config $Product.Settings -Path 'Tests.AsanOptions'
    if ($asan) { $environment['ASAN_OPTIONS'] = $asan }
    if ($Product.Options['Coverage']) { $environment['LLVM_PROFILE_FILE'] = Initialize-CmakeProductProfileDir (Get-CmakeProductCoverageProfileDir $row) }
    Invoke-WithProcessEnvironment -Environment $environment -ScriptBlock {
        Invoke-CtestDiscoveredTests -Context $Product.Context -BuildRoot $row.BuildPath -Configuration $row.Configuration -RuntimeFlavor 'Clang'
    }
}

function Get-CmakeProductCoverageProfileDir([pscustomobject]$Row) { return Join-Path $Row.BuildPath 'coverage-profiles' }

# An empty profile directory and the LLVM_PROFILE_FILE into it; %p and %m keep parallel processes and binaries apart.
function Initialize-CmakeProductProfileDir([string]$Path) {
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
    $null = New-Item -ItemType Directory -Force -Path $Path
    return Join-Path $Path '%p-%m.profraw'
}

# Every profile under Path merged into Output; Missing is thrown before llvm-profdata runs when no process wrote one.
function Merge-CmakeProductProfraw([pscustomobject]$Product, [string]$Path, [string]$Output, [string]$Missing, [string[]]$Flags = @()) {
    $profiles = @(Get-ChildItem -LiteralPath $Path -Filter '*.profraw' -File -ErrorAction SilentlyContinue | ForEach-Object FullName)
    if ($profiles.Count -eq 0) { throw $Missing }
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Output)
    $null = Invoke-BuildExternal -Context $Product.Context -File (Resolve-CmakeProductLlvmTool $Product 'llvm-profdata') -Parameters (@('merge') + $Flags + $profiles + @('-o', $Output))
    return $profiles.Count
}

# The LLVM tool beside the configured clang, or the one on PATH when Build.LlvmBinPath names none.
function Resolve-CmakeProductLlvmTool([pscustomobject]$Product, [string]$Name) {
    if ($Product.LlvmBinPath) {
        $path = Join-Path $Product.LlvmBinPath "$Name.exe"
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    return $Name
}

# The TOTAL row's line cover, the tenth column of llvm-cov report: regions (3), functions (3), lines (3).
function Get-CmakeProductCoverageLinePercent([string[]]$Report) {
    $total = @($Report | Where-Object { $_ -match '^TOTAL\s' }) | Select-Object -Last 1
    if (-not $total) { throw 'llvm-cov report printed no TOTAL row' }
    $fields = @(-split $total)
    if ($fields.Count -lt 10 -or $fields[9] -notmatch '^([0-9.]+)%$') { throw "llvm-cov report's TOTAL row has no line cover: $total" }
    return [double]$Matches[1]
}

<#
.SYNOPSIS
    Merges Tests.Row's profiles and writes the line cover of Coverage.Objects under <LogDir>\coverage.
.DESCRIPTION
    coverage.profdata, report.txt (llvm-cov report) and coverage.lcov; Coverage.IgnoreRegex leaves files out of both. A run
    that wrote no profile, a missing object, or line cover under Coverage.MinLinePercent throws.
#>
function Invoke-CmakeProductCoverage([pscustomobject]$Product, [pscustomobject]$Step) {
    $context = $Product.Context
    $coverage = $Product.Settings['Coverage']
    $row = $Product.Rows[$Step.Row]
    $found = [ordered]@{}
    foreach ($name in @($coverage['Objects'])) { $found[$name] = Resolve-TestExecutable -BuildRoot $row.BuildPath -ExecutableName $name }
    $missing = @($found.Keys | Where-Object { -not $found[$_] })
    if ($missing.Count -gt 0) { throw "Coverage.Objects not in $($row.BuildPath): $($missing -join ', ')" }
    $objects = @($found.Values)
    $logs = if ([IO.Path]::IsPathRooted($Product.LogDir)) { $Product.LogDir } else { Join-Path $Product.Workspace $Product.LogDir }
    $out = Join-Path $logs 'coverage'
    $null = New-Item -ItemType Directory -Force -Path $out
    $profdata = Join-Path $out 'coverage.profdata'
    $raw = Get-CmakeProductCoverageProfileDir $row
    $count = Merge-CmakeProductProfraw $Product $raw $profdata "No test wrote a profile under $raw; does Coverage.ConfigureArgs instrument $($Step.Row)?" @('-sparse')
    $common = @($objects[0]) + @($objects | Select-Object -Skip 1 | ForEach-Object { '-object', $_ }) + @("-instr-profile=$profdata")
    if ($coverage['IgnoreRegex']) { $common += "-ignore-filename-regex=$($coverage['IgnoreRegex'])" }
    $cov = Resolve-CmakeProductLlvmTool $Product 'llvm-cov'
    $report = [System.Collections.Generic.List[string]]::new()
    $null = Invoke-BuildExternal -Context $context -File $cov -Parameters (@('report') + $common) -OutputBuffer $report
    [IO.File]::WriteAllLines((Join-Path $out 'report.txt'), [string[]]$report)
    # The lcov text runs to megabytes, so it goes to its file and not line by line through the build log.
    $lcov = Join-Path $out 'coverage.lcov'
    Write-BuildLog -Context $context -Message "CMD: $cov export -format=lcov $($common -join ' ') > $lcov"
    & $cov export -format=lcov @common > $lcov
    if ($LASTEXITCODE -ne 0) { throw "llvm-cov export exited $LASTEXITCODE" }
    $percent = Get-CmakeProductCoverageLinePercent $report
    Write-BuildLog -Context $context -Message "Coverage: $percent% of lines over $($objects.Count) binaries from $count profiles; $out"
    $floor = $coverage['MinLinePercent']
    if ($null -ne $floor -and $percent -lt [double]$floor) { throw "Line cover $percent% is under Coverage.MinLinePercent $floor%" }
}

<#
.SYNOPSIS
    Runs each Pgo.Train binary in the instrumented Pgo.Row and merges their profiles into the one the next build reads.
.DESCRIPTION
    A missing binary, a failed run or a run that wrote no profile throws, so a stale profile is never replaced by nothing.
#>
function Invoke-CmakeProductPgoTrain([pscustomobject]$Product, [pscustomobject]$Step) {
    $context = $Product.Context
    $row = $Product.Rows[$Step.Row]
    $train = @($Product.Settings['Pgo']['Train'])
    # Every binary first, so one missing fails before any run spends its time, and the refusal names them all.
    $runs = @($train | ForEach-Object { [pscustomobject]@{ Name = $_['Exe']; Exe = (Resolve-TestExecutable -BuildRoot $row.BuildPath -ExecutableName $_['Exe']); Parameters = @($_['Args'] | Where-Object { $_ }) } })
    $absent = ($runs | Where-Object { -not $_.Exe } | ForEach-Object Name) -join ', '
    if ($absent) { throw "Pgo.Train binaries not in $($row.BuildPath): $absent; does Pgo.ConfigureArgs build them?" }
    $dir = Join-Path $row.BuildPath 'pgo-profiles'
    $environment = @{ LLVM_PROFILE_FILE = Initialize-CmakeProductProfileDir $dir }
    foreach ($run in $runs) { Invoke-CmakeProductBuildBinary $Product $row $run.Exe $run.Parameters $environment }
    $count = Merge-CmakeProductProfraw $Product $dir $Product.PgoProfile "No training run wrote a profile under $dir; does KATAGLYPHIS_PGO reach $($Step.Row)'s targets?"
    Write-BuildLog -Context $context -Message "PGO: $count profiles from $($train.Count) runs merged into $($Product.PgoProfile)"
}

# From the configuration's build dir, where a binary's relative inputs and outputs live; its bin\ holds the DLLs the build staged.
function Invoke-CmakeProductBuildBinary([pscustomobject]$Product, [pscustomobject]$Row, [string]$Exe, [string[]]$Parameters, [hashtable]$Environment = @{}) {
    $run = @{ PATH = "$(Join-Path $Row.BuildPath 'bin');$env:PATH" } + $Environment
    Push-Location -LiteralPath $Row.BuildPath
    try { Invoke-WithProcessEnvironment -Environment $run -ScriptBlock { $null = Invoke-BuildExternal -Context $Product.Context -File $Exe -Parameters $Parameters } }
    finally { Pop-Location }
}

function Invoke-CmakeProductBenchmarks([pscustomobject]$Product, [pscustomobject]$Step) {
    $row = $Product.Rows[$Step.Row]
    $benchmarks = $Product.Settings['Benchmarks']
    $exe = Resolve-TestExecutable -BuildRoot $row.BuildPath -ExecutableName $benchmarks['Exe']
    if (-not $exe) {
        Write-BuildLog -Context $Product.Context -Message 'Benchmark executable not found. Skipping benchmark run.'
        return
    }
    Invoke-CmakeProductBuildBinary $Product $row $exe @($benchmarks['Args'] | Where-Object { $_ })
}

# The install tree plus the DLL closure a clean machine lacks; packages\ gets the installers, arm64's NSIS stub included.
function Invoke-CmakeProductBundle([pscustomobject]$Product, [pscustomobject]$Step) {
    $row = $Product.Rows[$Product.ProductRow]
    $bundle = $Product.Settings['Bundle']
    $context = $Product.Context
    $result = New-PortableBundle -BuildDir $row.BuildPath -DistDir $Product.DistDir -Configuration $row.Configuration -Arch $Product.Arch `
        -RequireCompleteInstall:([bool]$bundle['RequireCompleteInstall']) -ForbidBuildTimeFiles:([bool]$bundle['ForbidBuildTimeFiles']) `
        -Runner { param($File, [string[]]$Arguments) $null = Invoke-BuildExternal -Context $context -File $File -Parameters $Arguments } |
        Select-Object -Last 1
    $null = Invoke-CmakeProductHook -Product $Product -Point 'PostBundle' -Arguments @{ Bundle = $result }
    Write-BuildLog -Context $context -Message "Portable bundle $($result.Bundle); DLL closure: $($result.Added -join ', '); packages: $($result.Installers -join ', ')"
}

# Every shipped .exe and .dll, the redist DLLs included, has ASLR, DEP and CFG.
function Invoke-CmakeProductPeHardening([pscustomobject]$Product, [pscustomobject]$Step) {
    $bundle = Join-Path $Product.DistDir 'bundle'
    $binaries = @(Get-ChildItem -LiteralPath $bundle -Recurse -File -Include '*.exe', '*.dll' | ForEach-Object FullName)
    if ($binaries.Count -eq 0) { throw "No .exe or .dll in $bundle to check" }
    Assert-PeHardening -Path $binaries
    Write-BuildLog -Context $Product.Context -Message "PE hardening: $($binaries.Count) binaries carry DYNAMIC_BASE, NX_COMPAT, HIGH_ENTROPY_VA and GUARD_CF"
}

# Beside the product, not in it: the run job downloads both, and the hub grades this tree with the same arch gate.
function Invoke-CmakeProductStageTests([pscustomobject]$Product, [pscustomobject]$Step) {
    $stage = $Product.Settings['StageTests']
    $suites = Get-CmakeProductTestSuites -Product $Product
    # The build's own bin first, so a suite that imports the product's DLL gets this build's copy.
    $search = @(if ($stage['SearchBuildBin']) { Join-Path $Product.Rows[$Product.ProductRow].BuildPath 'bin' }) + @(Get-ProductDllSearchPath -Arch $Product.Arch)
    $tree = @{
        Destination = $Product.TestsDir; Suites = $suites.Suites; SearchDirectory = $search; Arch = $Product.Arch; SourceRoot = $Product.Workspace
        Directories = @(Get-CmakeProductList -Config $stage -Path 'Directories'); Files = @(Get-CmakeProductList -Config $stage -Path 'Files')
    }
    if ($suites.DebugSuite) { $tree['DebugSuite'] = $suites.DebugSuite }
    $hook = $Product.Hooks['StageTests']
    if ($hook) { $tree['Extra'] = { param($Tests, $SearchDirectory) & $hook -Product $Product -TestsDir $Tests -SearchDirectory $SearchDirectory } }
    $staged = New-StagedTestTree @tree
    $closure = @($staged.Closure | ForEach-Object { Split-Path $_ -Leaf })
    Write-BuildLog -Context $Product.Context -Message "Staged $($staged.Staged -join ', ') in $($staged.Tests) with $($closure.Count) closure DLL(s): $($closure -join ', ')"
}

function Invoke-CmakeProductSync([pscustomobject]$Product, [pscustomobject]$Step) {
    $row = $Product.Rows[$Step.Row]
    Sync-BuildArtifacts -Context $Product.Context -Source $row.BuildPath -Destination $row.WorkspaceBuildPath -ExcludeCommonRustAndCppCache
}

# The MsixStage hook's staging, else a copy of the bundle under the product's build tree.
function Get-CmakeProductMsixStage([pscustomobject]$Product, [pscustomobject]$Plan) {
    if ($Product.Hooks['MsixStage']) {
        $stage = Invoke-CmakeProductHook -Product $Product -Point 'MsixStage'
        if (-not $stage -or -not $stage['StagingDir']) { throw 'Hooks.MsixStage returned no table with a StagingDir' }
        return $stage
    }
    $staging = Join-Path $Product.Rows[$Product.ProductRow].BuildPath 'msix-staging'
    if (Test-Path -LiteralPath $staging) { $null = Remove-BuildRoot -Context $Product.Context -Path $staging }
    # The bundle's bin\ already carries the DLL closure a clean machine lacks.
    Copy-Item -LiteralPath (Join-Path $Product.DistDir 'bundle') -Destination $staging -Recurse
    # Asserted first, or the hub packs a manifest naming a missing executable.
    if (-not (Test-Path -LiteralPath (Join-Path $staging $Plan.ExeRelPath) -PathType Leaf)) { throw "Expected executable not found in MSIX staging: $($Plan.ExeRelPath)" }
    return @{ StagingDir = $staging }
}

function Invoke-CmakeProductMsix([pscustomobject]$Product, [pscustomobject]$Step) {
    $msix = Get-ConfigValue -Config $Product.Settings -Path 'Msix'
    $makeAppx = Resolve-WindowsSdkToolPath -ToolName 'makeappx.exe' -OverridePath $null
    if (-not $makeAppx) { throw 'makeappx.exe not found. Install Windows SDK or add it to PATH.' }
    $template = Resolve-PathFromRoot -Root $Product.Workspace -Path ([string]$msix['ManifestTemplate'])
    if (-not (Test-Path -LiteralPath $template -PathType Leaf)) { throw "MSIX manifest template not found: $template" }
    $logo = Resolve-PathFromRoot -Root $Product.Workspace -Path ([string]$msix['Logo'])
    if (-not (Test-Path -LiteralPath $logo -PathType Leaf)) { throw "MSIX project logo not found: $logo" }
    $versionFile = [string]$msix['VersionFile']
    $version = Get-PackageVersion -WorkspacePath $Product.Workspace -VersionFile $versionFile -Required
    $versionText = if ($versionFile) { (Get-Content -LiteralPath (Resolve-PathFromRoot -Root $Product.Workspace -Path $versionFile) -Raw).Trim() } else { '' }
    $plan = Get-CmakeProductMsixPlan -Product $Product -Version $version -VersionText $versionText
    $stage = Get-CmakeProductMsixStage -Product $Product -Plan $plan
    $output = Join-Path $Product.DistDir 'msix' $plan.FileName
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $output)
    Write-BuildLog -Context $Product.Context -Message "Creating MSIX package (version $version)..."
    $package = @{
        Context = $Product.Context; StagingDir = $stage['StagingDir']; ManifestTemplatePath = $template; TokenMap = $plan.TokenMap
        OutputPath = $output; LogoPath = $logo; MakeAppxPath = $makeAppx; Sign = $true; SigningRoot = $Product.Workspace
    }
    if ($stage['ExePath']) { $package['ExePath'] = $stage['ExePath'] }
    if ($stage['ExtraFiles']) { $package['ExtraFiles'] = @($stage['ExtraFiles']) }
    $null = Invoke-MsixPackage @package
    # Only a MsixStage hook knows its payload's layout, so its product compares the texts in MsixVerify.
    if (-not $Product.Hooks['MsixStage']) { Assert-PackageLicenses -Path $output -Text (Get-LicenseTextTable -Root (Join-Path $Product.DistDir 'bundle')) | Out-Host }
    $null = Invoke-CmakeProductHook -Product $Product -Point 'MsixVerify' -Arguments @{ Msix = $output }
    Write-BuildLog -Context $Product.Context -Message "MSIX package created: $output"
}

function Write-CmakeProductBanner([pscustomobject]$Product) {
    $context = $Product.Context
    $options = $Product.Options
    if ($options['SkipBuild']) { Write-BuildLogWarning -Context $context -Message 'Skipping all configure/build steps due to -SkipBuild.' }
    Write-BuildLog -Context $context -Message "=== Windows CMake product build: $($Product.Workspace) ==="
    Write-BuildLog -Context $context -Message "Settings: $($Product.ConfigPath)"
    Write-BuildLog -Context $context -Message "TargetArch: $($Product.Arch)$(if ($Product.IsCross) { ' (cross)' })$(if ($Product.Variant) { ", variant $($Product.Variant)" })"
    Write-BuildLog -Context $context -Message "FastBuildDir: $(if ($Product.FastRoot) { $Product.FastRoot } else { '(none: builds in place)' })"
    Write-BuildLog -Context $context -Message "Configurations=$($Product.Selected -join ', ')"
    foreach ($name in $Product.Selected) {
        $row = $Product.Rows[$name]
        Write-BuildLog -Context $context -Message ('Configuration {0,-16} -> {1} / {2} / {3}' -f $name, $row.BuildPath, $row.Preset, $row.Configuration)
    }
    Write-BuildLog -Context $context -Message "DEBUG: ParallelJobs=$([int]$options['ParallelJobs']) (0=all cores)"
    Write-BuildLog -Context $context -Message "DEBUG: VerboseBuild=$([bool]$options['VerboseBuild']) DisableSccache=$([bool]$options['DisableSccache'])"
    Write-BuildLog -Context $context -Message "DEBUG: System ProcessorCount=$([Environment]::ProcessorCount)"
}

# Each Kind runs as Invoke-CmakeProduct<Kind>; Cache and WebDav run outside a step, where the consumers' scripts ran them.
function Invoke-CmakeProductPlanStep([pscustomobject]$Product, [pscustomobject]$Step) {
    if ($Step.Kind -eq 'Log') {
        Write-BuildLog -Context $Product.Context -Message $Step.Name
        return
    }
    $runner = "Invoke-CmakeProduct$($Step.Kind)"
    if ($Step.Kind -in 'Cache', 'WebDav') {
        $null = & $runner -Product $Product -Step $Step
        return
    }
    $null = Invoke-BuildStep -Context $Product.Context -StepName $Step.Name -Critical:$Step.Critical -Script { & $runner -Product $Product -Step $Step }
}

<#
.SYNOPSIS
    Runs the plan under one build log and returns the exit code: 0, or 1 when a step failed or an error escaped every step.
.DESCRIPTION
    Build.StopProcesses are stopped before the log opens. CI_COMPILER_CACHE's sccache moves in before the first step and back after
    the last. A critical step's failure stops the run; any other failed step fails it at its end, after the summary.
#>
function Invoke-CmakeProduct {
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][pscustomobject]$Product)
    $locking = @(Get-CmakeProductList -Config $Product.Settings -Path 'Build.StopProcesses')
    # A running copy of the product or its crash handler locks the files the build replaces.
    if ($locking.Count -gt 0) { Stop-Process -Name $locking -Force -ErrorAction SilentlyContinue }
    $Product.Context = New-BuildContext -Workspace $Product.Workspace -LogDir $Product.LogDir -StopOnError:(-not $Product.Options['ContinueOnError'])
    $context = $Product.Context
    Open-BuildLog -Context $context
    $unhandled = $false
    $ciCache = $null
    Push-Location -LiteralPath $Product.Workspace
    try {
        # sccache cannot write to CI's mounted cache directory, so the cache moves into the container and back after the run.
        $ciCache = Restore-CiCompilerCache -Context $context
        # ctest exits 0 on a tree that registered no test, so every ctest run here fails that instead.
        $env:CTEST_NO_TESTS_ACTION = 'error'
        Write-CmakeProductBanner $Product
        foreach ($step in Get-CmakeProductStepPlan -Product $Product) { Invoke-CmakeProductPlanStep $Product $step }
        Write-BuildLogSuccess -Context $context -Message 'Windows build orchestration completed.'
    } catch {
        # A critical step that failed is in the failure list already; an error outside every step is in none.
        $unhandled = $true
        Write-BuildLogError -Context $context -Message "Unhandled critical error: $($_.Exception.Message)"
    } finally { Pop-Location }
    # Warns itself when a move fails: a lost cache costs the next run time, never this build's verdict.
    $null = Save-CiCompilerCache -Restored $ciCache
    $failed = $context.Results.Failed.Count
    if ($failed -gt 0) { Write-BuildLogError -Context $context -Message "Windows build completed with failures ($failed steps failed)." }
    if ((Complete-CiBuildSession -Context $context) -or $unhandled) { return 1 }
    return 0
}

Export-ModuleMember -Function Read-CmakeProductSettings, Import-CmakeProductHooks, New-CmakeProductState, Assert-CmakeProductSelection,
    Get-CmakeProductStepPlan, Get-CmakeProductConfigureArgs, Get-CmakeProductTestSuites, Get-CmakeProductMsixPlan, Invoke-CmakeProductHook,
    Invoke-CmakeProduct
