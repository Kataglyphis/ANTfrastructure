#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The free-threaded twin of a Cython wheel for Invoke-CiPackaging.ps1; see docs/python-ci.md § Two wheels: GIL and free-threaded

Set-StrictMode -Version Latest

# A file the Linux lane reads too: the checkout's copy, else the one image mounts put one level above modules\; with neither, the checkout path so the error names it.
function Resolve-SharedLinuxScriptFile {
    param([Parameter(Mandatory)][string]$RepoPath, [string]$ModuleDir = $PSScriptRoot)
    $repo = [IO.Path]::GetFullPath((Join-Path $ModuleDir "..\..\..\$RepoPath"))
    foreach ($candidate in @($repo, [IO.Path]::GetFullPath((Join-Path $ModuleDir "..\$(Split-Path $RepoPath -Leaf)")))) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $repo
}

# ci_packaging.sh runs the same helper, so the declaration and the proof exist once.
$script:FreeThreadedHelper = Resolve-SharedLinuxScriptFile -RepoPath 'linux\scripts\02-toolchain\python\free-threaded-wheel.py'
# ft_wheel_table reads the same twin table, so the two lanes hold one verdict per distribution.
$script:FreeThreadedTwinTable = Resolve-SharedLinuxScriptFile -RepoPath 'linux\scripts\03-media\free-threaded-twins.txt'
$script:PythonAbiProbeCode = 'import sys, sysconfig; print(''cp%d%d%s'' % (sys.version_info[0], sys.version_info[1], ''t'' if sysconfig.get_config_var(''Py_GIL_DISABLED'') else ''''))'

function Resolve-FreeThreadedWheelMode {
    <#
    .SYNOPSIS
        -Value, else PYTHON_FREE_THREADED_WHEEL, else auto; anything but auto, on or off throws.
    #>
    [OutputType([string])]
    param([string]$Value = '')
    $mode = if ($Value) { $Value } elseif ($env:PYTHON_FREE_THREADED_WHEEL) { $env:PYTHON_FREE_THREADED_WHEEL } else { 'auto' }
    if ($mode -cnotin @('auto', 'on', 'off')) { throw "PYTHON_FREE_THREADED_WHEEL must be auto, on or off, not '$mode'" }
    return $mode
}

function Get-FreeThreadedTarget {
    <#
    .SYNOPSIS
        The free-threaded twin of -PythonVersion as a uv request and a wheel ABI tag: X.Y and X.Y.Z give X.Yt and cpXYt.
    #>
    param([Parameter(Mandatory)][string]$PythonVersion)
    if ($PythonVersion -notmatch '^(\d+)\.(\d+)') { throw "$PythonVersion is not an X.Y[.Z] Python version" }
    return [pscustomobject]@{ Version = "$($Matches[1]).$($Matches[2])t"; AbiTag = "cp$($Matches[1])$($Matches[2])t" }
}

function Get-PinnedPythonVersion {
    <#
    .SYNOPSIS
        PYTHON_VERSION as Version, MajorMinor, AbiTag (cpXY) and FreeThreadedAbiTag (cpXYt): the image ENV, else versions.env; throws without either.
    #>
    [CmdletBinding()]
    param([string]$VersionsEnvPath = (Resolve-SharedLinuxScriptFile -RepoPath 'linux\scripts\01-core\versions.env'))
    $v = "$env:PYTHON_VERSION".Trim()
    if (-not $v -and (Test-Path -LiteralPath $VersionsEnvPath -PathType Leaf)) {
        $m = [regex]::Match([IO.File]::ReadAllText($VersionsEnvPath), '(?m)^PYTHON_VERSION=([^\r\n#]*)')
        if ($m.Success) { $v = $m.Groups[1].Value.Trim().Trim('"', "'") }
    }
    if ($v -notmatch '^(\d+)\.(\d+)(\.\d+)?$') { throw "no pinned Python: PYTHON_VERSION is '$v' (image ENV, else $VersionsEnvPath)" }
    $xy = "$($Matches[1])$($Matches[2])"
    return [pscustomobject]@{ Version = $v; MajorMinor = "$($Matches[1]).$($Matches[2])"; AbiTag = "cp$xy"; FreeThreadedAbiTag = "cp${xy}t" }
}

function Get-PythonWheelAbiTag {
    <#
    .SYNOPSIS
        The ABI field of a wheel file name: cpXYt, cpXY, abi3 or none.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    return (Split-PythonWheelName -Name $Name)[-2]
}

function Split-PythonCiList {
    <# .SYNOPSIS Splits comma or whitespace separated Python CI input, dropping empty entries. #>
    [OutputType([string[]])]
    param([AllowNull()][string]$Value = '')
    return [string[]]@($Value -split '[,\s]+' | Where-Object { $_ })
}

function Resolve-PythonLegList {
    <#
    .SYNOPSIS
        The legs of a comma or space separated -PythonVersions: `pinned` stands for the pinned X.Y and `pinnedt` its twin.
    .DESCRIPTION
        Empty is the pinned X.Y, plus X.Yt when -PyprojectPath declares free-threading, as ci_tests.sh's default_py_versions.
        -Python reads the classifier; empty takes the pinned X.Y that uv finds, which it never downloads.
    #>
    [OutputType([string[]])]
    param(
        [string]$PythonVersions = '',
        [string]$PyprojectPath = '',
        [string]$Python = '',
        [string]$VersionsEnvPath = (Resolve-SharedLinuxScriptFile -RepoPath 'linux\scripts\01-core\versions.env')
    )
    if (-not $PythonVersions -and $PyprojectPath -and (Test-Path -LiteralPath $PyprojectPath -PathType Leaf)) {
        if (-not $Python) { $Python = Find-UvPython -Request "$((Get-PinnedPythonVersion -VersionsEnvPath $VersionsEnvPath).MajorMinor)+gil" }
        $PythonVersions = if ((Get-FreeThreadedWheelPlan -Mode auto -PyprojectPath $PyprojectPath -Python $Python).Build) { 'pinned pinnedt' } else { 'pinned' }
    }
    if (-not $PythonVersions -or $PythonVersions -match 'pinned') {
        $mm = (Get-PinnedPythonVersion -VersionsEnvPath $VersionsEnvPath).MajorMinor
        $PythonVersions = if ($PythonVersions) { $PythonVersions -creplace 'pinned', $mm } else { $mm }
    }
    $legs = @(Split-PythonCiList -Value $PythonVersions)
    if ($legs.Count -eq 0) { throw '-PythonVersions names no leg' }
    return $legs
}
function Get-NativeWheelCheck {
    <#
    .SYNOPSIS
        The proof a leg's binary wheel takes, load for X.Y and prove for X.Yt; throws unless -Name is that leg's cpXY[t] -Platform wheel.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Leg, [Parameter(Mandatory)][string]$Platform)
    if ($Leg -notmatch '^(\d+)\.(\d+)(?:\.\d+)?(t?)$') { throw "$Leg is no X.Y or X.Yt Python leg" }
    $abi = "cp$($Matches[1])$($Matches[2])$($Matches[3])"
    $check = if ($Matches[3]) { 'prove' } else { 'load' }
    $parts = Split-PythonWheelName -Name $Name
    if ($parts[-2] -cne $abi -or $parts[-1] -cne $Platform) { throw "Python $Leg built $Name, not a $abi $Platform wheel" }
    return $check
}
# A wheel file name's dash-separated fields, the last three being its python, ABI and platform tags; throws for any other name.
function Split-PythonWheelName {
    param([Parameter(Mandatory)][string]$Name)
    $parts = [IO.Path]::GetFileNameWithoutExtension($Name).Split('-')
    if (-not $Name.EndsWith('.whl') -or $parts.Count -lt 5) { throw "$Name is not a wheel file name" }
    return $parts
}

function Get-PyprojectBuildInfo {
    <#
    .SYNOPSIS
        -PyprojectPath's [project] name and its [build-system] requires as declared, read by -Python; throws when either is missing.
    #>
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$PyprojectPath)
    $code = "import json, sys, tomllib; d = tomllib.load(open(sys.argv[1], 'rb')); " +
        "print(json.dumps({'name': d.get('project', {}).get('name', ''), 'requires': d.get('build-system', {}).get('requires', [])}))"
    $json = "$(& $Python -I -c $code $PyprojectPath)"
    if ($LASTEXITCODE -ne 0) { throw "$Python could not read $PyprojectPath (exit $LASTEXITCODE)" }
    $info = $json | ConvertFrom-Json
    if (-not $info.name -or @($info.requires).Count -eq 0) { throw "$PyprojectPath declares no [project] name or no [build-system] requires to build a wheel with" }
    return [pscustomobject]@{ Name = [string]$info.name; Requires = [string[]]@($info.requires) }
}

function Find-UvPython {
    <#
    .SYNOPSIS
        The interpreter uv finds for -Request, without downloading one; throws with -Hint when there is none.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Request, [string]$Hint = '')
    $found = @(& uv python find $Request 2>$null)
    if ($LASTEXITCODE -ne 0 -or $found.Count -eq 0) { throw "uv finds no $Request interpreter$(if ($Hint) { "; $Hint" })" }
    return "$($found[-1])".Trim()
}

function Invoke-PythonAbiProbe {
    param([Parameter(Mandatory)][string]$Python, [scriptblock]$Runner, [switch]$Isolated)
    $arguments = @('-c', $script:PythonAbiProbeCode)
    if ($Isolated) { $arguments = @('-I') + $arguments }
    [string[]]$output = @()
    if ($Runner) {
        $result = & $Runner $Python $arguments
        $exitCode = $result.ExitCode
        if ($result.PSObject.Properties['Output']) { $output = @($result.Output) }
    } else {
        $output = @(& $Python @arguments 2>&1 | ForEach-Object { "$_" })
        $exitCode = $LASTEXITCODE
    }
    $abi = if ($exitCode -eq 0 -and $output.Count -gt 0) { "$($output[-1])".Trim() } else { '' }
    return [pscustomobject]@{ ExitCode = $exitCode; Output = $output; Abi = $abi }
}

# Runs the shared helper (-Helper, else this checkout's or image's copy) with -Python; returns its exit code and output.
function Invoke-FreeThreadedHelper {
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string[]]$Arguments, [string]$Helper = '')
    if (-not $Helper) { $Helper = $script:FreeThreadedHelper }
    $text = @(& $Python -I $Helper @Arguments 2>&1 | ForEach-Object { "$_" }) -join "`n"
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = $text.Trim() }
}

function Get-FreeThreadedWheelPlan {
    <#
    .SYNOPSIS
        Whether this run builds the free-threaded wheel, and the one log line saying why.
    .PARAMETER Python
        Any 3.11+ interpreter, which reads -PyprojectPath for the Free Threading classifier; unused when off or a cross arch has no target tree.
    .PARAMETER TargetLib
        A cross arch's python3XYt.lib in the image's target tree (CON74); without it a cross arch builds no twin.
    #>
    param(
        [Parameter(Mandatory)][string]$Mode,
        [Parameter(Mandatory)][string]$PyprojectPath,
        [string]$Python = '',
        [string]$CrossArch = '',
        [string]$TargetLib = ''
    )
    $skip = { param([string]$Why) [pscustomobject]@{ Build = $false; Reason = "free-threaded wheel skipped: $Why" } }
    if ($Mode -ceq 'off') { return & $skip 'PYTHON_FREE_THREADED_WHEEL=off' }
    if ($CrossArch -and -not ($TargetLib -and (Test-Path -LiteralPath $TargetLib -PathType Leaf))) {
        return & $skip "the $CrossArch image carries no free-threaded target tree$(if ($TargetLib) { ": no $TargetLib" })"
    }
    if (-not $Python) { throw 'Get-FreeThreadedWheelPlan needs -Python to read the classifiers' }
    $verdict = Invoke-FreeThreadedHelper -Python $Python -Arguments @('declares', $PyprojectPath)
    if ($verdict.Code -eq 0) { return [pscustomobject]@{ Build = $true; Reason = "free-threaded wheel: the project declares '$($verdict.Text)'" } }
    if ($verdict.Code -ne 1) { throw "cannot tell whether the project declares free-threading support: $($verdict.Text)" }
    if ($Mode -ceq 'on') { return [pscustomobject]@{ Build = $true; Reason = "free-threaded wheel: PYTHON_FREE_THREADED_WHEEL=on, although $($verdict.Text)" } }
    return & $skip "the project does not declare support ($($verdict.Text))"
}

function Select-FreeThreadedWheel {
    <#
    .SYNOPSIS
        The one wheel a free-threaded build left: its -AbiTag binary, or $null when it is pure; anything else throws.
    #>
    param([IO.FileInfo[]]$Wheels = @(), [Parameter(Mandatory)][string]$AbiTag)
    if ($Wheels.Count -ne 1) { throw "the free-threaded build left $($Wheels.Count) wheels, not one" }
    $abi = Get-PythonWheelAbiTag -Name $Wheels[0].Name
    if ($abi -ceq $AbiTag) { return $Wheels[0] }
    if ($abi -ceq 'none') { return $null }
    throw "the free-threaded build produced $($Wheels[0].Name), not a $AbiTag wheel"
}

function Add-PythonLibPath {
    <#
    .SYNOPSIS
        Puts -PythonDir on LIB when an in-tree CPython keeps python3XY.lib beside python.exe, where setuptools never looks (LNK1104).
    #>
    param([Parameter(Mandatory)][string]$PythonDir)
    if (Get-ChildItem -LiteralPath $PythonDir -Filter 'python3*.lib' -File) { $env:LIB = "$PythonDir;$env:LIB" }
}

function Set-FreeThreadedWheelDllSearchPath {
    param(
        [Parameter(Mandatory)][IO.DirectoryInfo]$SitePackages,
        [AllowEmptyCollection()][string[]]$DllDirectory = @(),
        [ValidateSet('Existing', 'Container')][string]$PathKind = 'Existing'
    )
    $own = @(Get-ChildItem -LiteralPath $SitePackages.FullName -Recurse -Filter '*.dll' -File | ForEach-Object DirectoryName | Sort-Object -Unique)
    $pathType = if ($PathKind -eq 'Container') { 'Container' } else { 'Any' }
    [string[]]$dirs = @(@($DllDirectory) + $own | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType $pathType) })
    $shim = @('# Bundled DLL paths must be registered before native wheel modules load.', 'import os', 'for _d in (') +
        @($dirs | ForEach-Object { "    r'$_'," }) + @('):', '    os.add_dll_directory(_d)')
    Set-Content -LiteralPath (Join-Path $SitePackages.FullName 'sitecustomize.py') -Encoding ascii -Value $shim
}

function Invoke-FreeThreadedWheelProof {
    <#
    .SYNOPSIS
        Loads every compiled module of -Distribution in -Python's venv and returns the verdict; throws unless the GIL stays off.
    .PARAMETER Check
        prove (the default) or load, the helper's GIL-build twin, where every module need only load.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Distribution, [string]$Helper = '',
        [ValidateSet('prove', 'load')][string]$Check = 'prove')
    $verdict = Invoke-FreeThreadedHelper -Python $Python -Arguments @($Check, $Distribution) -Helper $Helper
    if ($verdict.Code -ne 0) { throw "$(if ($Check -eq 'load') { 'load' } else { 'free-threaded' }) proof failed for ${Distribution}: $($verdict.Text)" }
    return $verdict.Text
}

function Invoke-FreeThreadedWheelVenvProof {
    <#
    .SYNOPSIS
        Installs -Wheel alone, offline, into a fresh uv venv of -Interpreter and proves -Distribution there; returns the verdict.
    .DESCRIPTION
        The venv's sitecustomize registers -DllDirectory and the wheel's own DLL directories, which the package's __init__
        would load before the compiled modules the proof creates bare. The venv is removed either way.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Interpreter,
        [Parameter(Mandatory)][string]$Wheel,
        [Parameter(Mandatory)][string]$Distribution,
        [string[]]$DllDirectory = @(),
        [string]$Helper = '',
        [string]$VenvDir = (Join-Path ([IO.Path]::GetTempPath()) "ft-proof-$([guid]::NewGuid().ToString('N').Substring(0, 8))"),
        [ValidateSet('prove', 'load')][string]$Check = 'prove'
    )
    try {
        & uv venv --clear --no-cache --quiet --python $Interpreter $VenvDir 2>&1 | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "free-threaded proof: uv venv --python $Interpreter failed (exit $LASTEXITCODE)" }
        $python = Join-Path $VenvDir 'Scripts\python.exe'
        & uv pip install --no-cache --quiet --no-deps --no-index --python $python $Wheel 2>&1 | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "free-threaded proof: $([IO.Path]::GetFileName($Wheel)) does not install into a fresh $Interpreter venv" }
        $site = Join-Path $VenvDir 'Lib\site-packages'
        Set-FreeThreadedWheelDllSearchPath -SitePackages $site -DllDirectory $DllDirectory -PathKind Container
        return Invoke-FreeThreadedWheelProof -Python $python -Distribution $Distribution -Helper $Helper -Check $Check
    } finally {
        Remove-Item -LiteralPath $VenvDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Get-TwinInstallArgument {
    <#
    .SYNOPSIS
        pip's resolve arguments for the wheels in -Store: --find-links on it and its deps\ (CON79) when that exists, else --no-deps.
    .DESCRIPTION
        Always a [string[]]: a one-element array that an if/else unrolls to a string splats into its characters, and pip then
        refused '-' for every twin (device gate runs 38180134179 to 38209436310).
    #>
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Store)
    $deps = [IO.Path]::Combine($Store, 'deps')
    if ([IO.Directory]::Exists($deps)) { return , [string[]]@('--find-links', $Store, '--find-links', $deps) }
    return , [string[]]@('--no-deps')
}

function Invoke-TwinDeviceProof {
    <#
    .SYNOPSIS
        Proves every cp3XYt wheel in -Store on the device it was built for: a fresh venv of -Interpreter each, offline, then free-threaded-wheel.py prove.
    .DESCRIPTION
        No uv: a windows-11-arm runner has the bundle's interpreter and pip, nothing else. A deps\ beside the wheels (Copy-TargetPythonDeps.ps1,
        CON79) installs each one with its dependencies; without it each installs alone. Throws naming every wheel that failed.
    .PARAMETER DllDirectory
        The bundle's DLL homes; a venv's modules never search PATH, so its sitecustomize registers these and the wheel's own.
    #>
    param(
        [Parameter(Mandatory)][string]$Interpreter,
        [Parameter(Mandatory)][string]$Store,
        [Parameter(Mandatory)][string]$Helper,
        [string[]]$DllDirectory = @()
    )
    if (-not (Test-Path -LiteralPath $Helper -PathType Leaf)) { throw "no $Helper to prove the twins with (the packing step puts it beside the gate)" }
    # Exit codes are read below, so a failing proof keeps the helper's verdict instead of throwing it away.
    $PSNativeCommandUseErrorActionPreference = $false
    $resolve = Get-TwinInstallArgument -Store $Store
    $wheels = @(Get-ChildItem -LiteralPath $Store -Filter '*.whl' -File)
    if ($wheels.Count -eq 0) { throw "no wheel in $Store" }
    $failures = foreach ($whl in $wheels) {
        $venv = Join-Path ([IO.Path]::GetTempPath()) ('ft-twin-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        try {
            & $Interpreter -I -m venv $venv
            if ($LASTEXITCODE) { throw "venv exited $LASTEXITCODE" }
            $venvPy = Join-Path $venv 'Scripts\python.exe'
            & $venvPy -I -m pip install --quiet --disable-pip-version-check --no-index @resolve $whl.FullName
            if ($LASTEXITCODE) { throw "pip install exited $LASTEXITCODE" }
            $site = Join-Path $venv 'Lib\site-packages'
            Set-FreeThreadedWheelDllSearchPath -SitePackages $site -DllDirectory $DllDirectory -PathKind Existing
            $verdict = @(& $venvPy -I $Helper prove $whl.Name.Split('-')[0] 2>&1 | ForEach-Object { "$_" }) -join ' | '
            Write-Host "   $($whl.Name): $verdict"
            if ($LASTEXITCODE) { "$($whl.Name): $verdict" }
        } catch {
            "$($whl.Name): $($_.Exception.Message)"
        } finally {
            Remove-Item -LiteralPath $venv -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    if (@($failures).Count -gt 0) { throw "$(@($failures).Count) of $($wheels.Count) twin(s) failed: $($failures -join '; ')" }
}

function Get-FreeThreadedTwinTable {
    <#
    .SYNOPSIS
        The image's wheels and whether each gets a cp3XYt twin (twin), only while a versions.env knob is 1 (twin:<KNOB>), stays GIL-only (gil) or needs none (none).
    .DESCRIPTION
        The rows of linux/scripts/03-media/free-threaded-twins.txt, which the Linux lane's ft_wheel_table reads too. Pin is the
        versions.env key=value the evidence was read at; PythonWheel.FreeThreadedTwin.Tests.ps1 fails when it moves.
        See docs/windows-builds.md#the-free-threaded-wheels
    .PARAMETER Path
        The table file; empty takes the checkout's copy, else the one an image mounts or bakes one level above modules\.
    #>
    param([string]$Path = '')
    if (-not $Path) { $Path = $script:FreeThreadedTwinTable }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "free-threaded: the twin table $Path is missing; mount or copy linux/scripts/03-media/free-threaded-twins.txt one level above modules\"
    }
    foreach ($row in @(Get-Content -LiteralPath $Path | Where-Object { $_ -notmatch '^\s*(#|$)' })) {
        $dist, $verdict, $pin, $evidence = $row -split '\|', 4
        [pscustomobject]@{ Distribution = $dist; Verdict = $verdict; Pin = $pin; Evidence = $evidence }
    }
}

function Get-FreeThreadedExpectedTwin {
    <#
    .SYNOPSIS
        The distributions an image's free-threaded store must hold: every twin row, and a twin:<KNOB> row while the image's KNOB is 1 and ChainBuilt names it.
    .DESCRIPTION
        ChainBuilt is what the image installed from a chain wheel (Get-LocalWheelDistribution), as Linux pairs a knob twin with a GIL wheel it ships.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][object[]]$Rows, [string[]]$ChainBuilt = @())
    foreach ($row in $Rows) {
        if ($row.Verdict -ceq 'twin') { $row.Distribution; continue }
        if ($row.Verdict -notlike 'twin:*' -or [Environment]::GetEnvironmentVariable($row.Verdict.Substring(5)) -ne '1') { continue }
        if ($ChainBuilt -ccontains $row.Distribution) { $row.Distribution }
    }
}

function Get-LocalWheelDistribution {
    <#
    .SYNOPSIS
        The distributions in SitePackages that were installed from a local file (PEP 610 direct_url.json with a file: url), in PEP 503 form.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$SitePackages)
    $records = @(Get-ChildItem -Path (Join-Path ([WildcardPattern]::Escape($SitePackages)) '*.dist-info/direct_url.json') -File -ErrorAction SilentlyContinue)
    foreach ($record in $records) {
        $url = [string](Get-Content -Raw -LiteralPath $record.FullName | ConvertFrom-Json).url
        if ($url.StartsWith('file:', [StringComparison]::OrdinalIgnoreCase)) { ConvertTo-PythonDistributionName -Name ($record.Directory.Name -split '-')[0] }
    }
}

function ConvertTo-PythonDistributionName {
    # PEP 503's normal form, which is how the twin table spells every distribution.
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    return ($Name -replace '[-_.]+', '-').ToLowerInvariant()
}

function Get-FreeThreadedTwinRow {
    <#
    .SYNOPSIS
        The twin table's row for -Distribution (an ORT flavour reads as onnxruntime, a GenAI one as onnxruntime-genai); $null for none.
    #>
    param([Parameter(Mandatory)][string]$Distribution)
    $want = ConvertTo-PythonDistributionName -Name $Distribution
    if ($want -like 'onnxruntime-genai*') { $want = 'onnxruntime-genai' } elseif ($want -like 'onnxruntime-*') { $want = 'onnxruntime' }
    return Get-FreeThreadedTwinTable | Where-Object Distribution -ceq $want | Select-Object -First 1
}

function Get-FreeThreadedWheelFinding {
    <#
    .SYNOPSIS
        Why -Path is no cp3XYt wheel for -PlatformTag: its name tags, and every version-tagged .pyd inside; none = it passes.
    .DESCRIPTION
        An untagged .pyd passes here because CPython loads it on either ABI; the proof decides about those.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$PlatformTag)
    $name = [IO.Path]::GetFileName($Path)
    try { $py, $abi, $plat = (Split-PythonWheelName -Name $name)[-3..-1] } catch { return $_.Exception.Message }
    if ($py -notmatch '^cp\d+$' -or $abi -cne "${py}t") { "$name is tagged $py-$abi, not a cp3XY-cp3XYt pair" }
    if ($plat -cne $PlatformTag) { "$name is a $plat wheel, not $PlatformTag" }
    $suffix = ".$abi-$PlatformTag.pyd"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        foreach ($entry in $zip.Entries) {
            $base = $entry.Name
            $tagged = $base -match '\.(abi3|cp\d+t?-[a-z0-9_]+)\.pyd$'
            if ($tagged -and -not $base.EndsWith($suffix)) { "$($entry.FullName) is not a $suffix module" }
        }
    } finally { $zip.Dispose() }
}

function Get-WheelEntryHash {
    param([Parameter(Mandatory)]$Entry)
    $stream = $Entry.Open()
    try { return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)) }
    finally { $stream.Dispose() }
}

function Get-WheelMemberDifference {
    <#
    .SYNOPSIS
        The native members (-Include) of -Candidate whose bytes differ from, or are missing in, -Reference; none = one build.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Reference, [Parameter(Mandatory)][string]$Candidate, [string[]]$Include = @('*.dll'))
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $digest = {
        param([string]$Wheel)
        $map = @{}
        $zip = [System.IO.Compression.ZipFile]::OpenRead($Wheel)
        try {
            foreach ($e in @($zip.Entries | Where-Object { $n = $_.Name; @($Include | Where-Object { $n -like $_ }).Count -gt 0 })) {
                $map[$e.FullName] = Get-WheelEntryHash -Entry $e
            }
        } finally { $zip.Dispose() }
        return $map
    }
    $ref = & $digest $Reference
    $cand = & $digest $Candidate
    if ($cand.Count -eq 0) { return "$([IO.Path]::GetFileName($Candidate)) has no member matching $($Include -join ', ')" }
    foreach ($member in ($cand.Keys | Sort-Object)) {
        if (-not $ref.ContainsKey($member)) { "$member is not in $([IO.Path]::GetFileName($Reference))" }
        elseif ($ref[$member] -cne $cand[$member]) { "$member differs from the one in $([IO.Path]::GetFileName($Reference))" }
    }
}

Export-ModuleMember -Function Resolve-SharedLinuxScriptFile, Resolve-FreeThreadedWheelMode, Get-FreeThreadedTarget, Get-PinnedPythonVersion, Split-PythonCiList, Get-PythonWheelAbiTag, Get-PyprojectBuildInfo, Find-UvPython,
    Invoke-PythonAbiProbe,
    Resolve-PythonLegList, Get-NativeWheelCheck,
    Get-FreeThreadedWheelPlan, Select-FreeThreadedWheel, Add-PythonLibPath, Invoke-FreeThreadedWheelProof,
    Invoke-FreeThreadedWheelVenvProof, Get-TwinInstallArgument, Invoke-TwinDeviceProof, Get-FreeThreadedTwinTable, Get-FreeThreadedExpectedTwin, Get-LocalWheelDistribution, ConvertTo-PythonDistributionName, Get-FreeThreadedTwinRow, Get-FreeThreadedWheelFinding,
    Get-WheelMemberDifference, Get-WheelEntryHash
