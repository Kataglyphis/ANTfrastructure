# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

Set-StrictMode -Version Latest

# No -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level
$sharedPath = Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1'
Import-Module $sharedPath -ErrorAction Stop

function Resolve-ContainerImageValue {
    param(
        [AllowEmptyString()]
        [string]$Value = '',
        [string]$EnvironmentVariable = '',
        [AllowEmptyString()]
        [string]$DefaultValue = '',
        # Strip a leading 'v' from the resolved value, so every version gate trims tags the same way.
        [switch]$TrimVPrefix
    )

    $resolved = Resolve-BuildValue -Value $Value -EnvironmentVariables @($EnvironmentVariable) -DefaultValue $DefaultValue
    if ($TrimVPrefix -and $null -ne $resolved) {
        $resolved = ([string]$resolved).TrimStart('v')
    }

    return $resolved
}

# One probe for Install-Vs.ps1 and the smoke test, so they cannot disagree on the Program Files roots.
function Resolve-VsBuildToolsRoot {
    param(
        [string]$VsMajor = ''
    )

    if ([string]::IsNullOrWhiteSpace($VsMajor)) {
        $VsMajor = if ($env:VISUAL_STUDIO_VERSION) { $env:VISUAL_STUDIO_VERSION } else { '18' }
    }

    foreach ($programFiles in @('C:\Program Files', 'C:\Program Files (x86)')) {
        $candidate = Join-Path $programFiles ("Microsoft Visual Studio\{0}\BuildTools" -f $VsMajor)
        if (Test-Path (Join-Path $candidate 'Common7\Tools\VsDevCmd.bat')) {
            return $candidate
        }
    }

    return $null
}

function Initialize-ContainerImageTempDirectory {
    param(
        [string]$TempDir = 'C:\temp'
    )

    return (Resolve-DirectoryPath -Path $TempDir)
}

function Clear-PendingFileHandle {
    # Flushes installer-held handles before a layer commit; best-effort, since a spawn flake must never fail a build.
    [System.GC]::Collect()
    [System.GC]::WaitForPendingFinalizers()
    try {
        & (Join-Path $env:SystemRoot 'System32\cmd.exe') /c 'ver > nul' 2>&1 | Out-Null
    } catch {
        Write-Warning "Clear-PendingFileHandle: no-op child spawn failed ($($_.Exception.Message)) — continuing (best-effort flush)"
    }
    $global:LASTEXITCODE = 0
}

function Sync-ContainerProcessPath {
    param(
        [string[]]$AdditionalPaths = @()
    )

    $entries = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    $addPathEntries = {
        param(
            [AllowEmptyString()]
            [string]$Value
        )

        if ([string]::IsNullOrWhiteSpace($Value)) {
            return
        }

        foreach ($entry in $Value -split ';') {
            if ([string]::IsNullOrWhiteSpace($entry)) {
                continue
            }

            $expandedEntry = [Environment]::ExpandEnvironmentVariables($entry.Trim())
            if ([string]::IsNullOrWhiteSpace($expandedEntry)) {
                continue
            }

            $normalizedEntry = $expandedEntry.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
            if ($seen.Add($normalizedEntry)) {
                $entries.Add($expandedEntry)
            }
        }
    }

    & $addPathEntries $env:PATH

    foreach ($scope in @([EnvironmentVariableTarget]::Machine, [EnvironmentVariableTarget]::User)) {
        & $addPathEntries ([Environment]::GetEnvironmentVariable('Path', $scope))
    }

    foreach ($path in $AdditionalPaths) {
        & $addPathEntries $path
    }

    $resolvedPath = $entries.ToArray() -join ';'
    [Environment]::SetEnvironmentVariable('Path', $resolvedPath, 'Process')
    $env:PATH = $resolvedPath

    return $resolvedPath
}

function Assert-ContainerCommandAvailable {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if (-not $command) {
        throw "Required command not found on PATH: $Name"
    }

    return $command.Source
}

<#
.SYNOPSIS
    The family CI container image reference, composed from ANTfrastructure's versions.env.
.DESCRIPTION
    Twin of linux/scripts/ci-image-ref.sh. No -RepoRoot: the answer comes from the ANTfrastructure the caller imported.
    A missing key throws, as an empty ref fails far from the cause in `docker run`.
.PARAMETER Windows
    Compose the Windows image reference instead of the Linux one.
.PARAMETER TargetArch
    With -Windows, arm64 composes the arm64 cross bundle; refused without -Windows.
.PARAMETER VersionsEnvPath
    Override the versions.env location. For tests; leave unset in production.
.OUTPUTS
    [string] '<IMAGE_REGISTRY_PREFIX>:<tag>'; no sample here, as verify_ci_image_refs.py reads comments too.
#>
function Get-CiImageReference {
    param(
        [switch]$Windows,
        [ValidateSet('amd64', 'arm64')][string]$TargetArch = 'amd64',
        [string]$VersionsEnvPath = ''
    )
    if ($TargetArch -eq 'arm64' -and -not $Windows) { throw '-TargetArch arm64 needs -Windows: only Windows has an arm64 cross bundle' }

    if ([string]::IsNullOrWhiteSpace($VersionsEnvPath)) {
        $hubRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
        $VersionsEnvPath = Join-Path $hubRoot 'linux/scripts/01-core/versions.env'
    }

    if (-not (Test-Path -LiteralPath $VersionsEnvPath -PathType Leaf)) {
        throw ("ANTfrastructure versions.env not found at $VersionsEnvPath. " +
            'If the whole directory is missing, the submodule is not checked out: ' +
            'git submodule update --init --recursive third_party/ANTfrastructure')
    }

    $versions = ConvertFrom-VersionsEnv -Path $VersionsEnvPath
    $tagKey = if (-not $Windows) { 'CI_IMAGE_LINUX_TAG' } elseif ($TargetArch -eq 'arm64') { 'CI_IMAGE_WINDOWS_ARM64_TAG' } else { 'CI_IMAGE_WINDOWS_TAG' }

    foreach ($key in @('IMAGE_REGISTRY_PREFIX', $tagKey)) {
        if (-not $versions.Contains($key) -or [string]::IsNullOrWhiteSpace($versions[$key])) {
            throw ("$key is not set in $VersionsEnvPath. That file is the fleet-wide owner " +
                'of the CI image tags; a missing key means the ANTfrastructure pin predates ' +
                'the convention.')
        }
    }

    return ('{0}:{1}' -f $versions['IMAGE_REGISTRY_PREFIX'], $versions[$tagKey])
}

# The PowerShell twin of linux/scripts/01-core/cross-stage-build.sh's _cross_stage_push_error_is_transient.
$script:TransientRegistryPattern = 'use of closed network connection|failed to do request|failed to copy|error reading from server|' +
    'unexpected EOF|i/o timeout|TLS handshake timeout|connection reset by peer|connection refused|temporarily unavailable|' +
    'forcibly closed by the remote host|(500|502|503|504) (Internal Server Error|Bad Gateway|Service Unavailable|Gateway Time-?out)|' +
    'too many requests|toomanyrequests|(status|code):? ?429([^0-9]|$)|could not resolve host|no such host|' +
    'temporary failure in name resolution|name or service not known|network is unreachable'

<#
.SYNOPSIS
    $true when a registry client's output names a failure a later attempt can clear: a rate limit, a 5xx, a timeout.
.DESCRIPTION
    No output also counts as transient, as in the bash classifier: there is nothing to prove the failure deterministic.
    "manifest unknown", "unauthorized" or "denied" match nothing here, so they fail at once.
#>
function Test-TransientRegistryError {
    param([AllowEmptyString()][AllowNull()][string]$Output)
    if ([string]::IsNullOrWhiteSpace($Output)) { return $true }
    return [bool]($Output -imatch $script:TransientRegistryPattern)
}

<#
.SYNOPSIS
    docker pull with bounded, classified retries; returns the last exit code (0 on success).
.DESCRIPTION
    A transient failure waits BaseDelaySeconds * 2^(attempt-1), capped at MaxDelaySeconds, plus up to a quarter more
    at random, then pulls again; layers already downloaded stay, so a retry resumes. The defaults wait about 23
    minutes in all, which outlasts GHCR's account limit while several lanes pull at once. Any other failure, or the
    last attempt, returns its exit code at once.
.PARAMETER Pull
    Runs one pull of its argument and emits its output; $LASTEXITCODE is its verdict. Tests swap it for a fake.
.PARAMETER Sleep
    Waits its argument in seconds. Tests swap it so no case sleeps.
.PARAMETER Jitter
    Returns a whole number of seconds from 0 to its argument. Tests swap it for 0.
#>
function Invoke-ContainerImagePull {
    param(
        [Parameter(Mandatory)][string]$Image,
        [ValidateRange(1, 20)][int]$MaxAttempts = 9,
        [ValidateRange(0, 600)][int]$BaseDelaySeconds = 15,
        [ValidateRange(0, 600)][int]$MaxDelaySeconds = 300,
        [scriptblock]$Pull = { param($ref) docker pull $ref 2>&1 },
        [scriptblock]$Sleep = { param($seconds) Start-Sleep -Seconds $seconds },
        # Spreads lanes that hit the same account limit together, so they do not retry in step.
        [scriptblock]$Jitter = { param($most) Get-Random -Minimum 0 -Maximum ($most + 1) }
    )
    # docker writes progress to stderr; under Stop the first line would end the step.
    $ErrorActionPreference = 'Continue'
    $rc = 1
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        Write-Host "docker pull attempt $attempt/${MaxAttempts}: $Image"
        # 127 survives only when no docker ran at all, which is no success.
        $global:LASTEXITCODE = 127
        $lines = [System.Collections.Generic.List[string]]::new()
        & $Pull $Image | ForEach-Object { $line = "$_"; Write-Host $line; $lines.Add($line) }
        $rc = $global:LASTEXITCODE
        if ($rc -eq 0) { return 0 }
        # Only the tail: a long progress log must not turn an old line into the verdict.
        $tail = ($lines | Select-Object -Last 40) -join "`n"
        if (-not (Test-TransientRegistryError -Output $tail)) {
            Write-Host "docker pull attempt $attempt/$MaxAttempts failed (exit $rc), not transient: no retry"
            return $rc
        }
        if ($attempt -ge $MaxAttempts) {
            Write-Host "docker pull attempt $attempt/$MaxAttempts failed (exit $rc), transient, but no attempt left"
            return $rc
        }
        $delay = [int][Math]::Min($MaxDelaySeconds, $BaseDelaySeconds * [Math]::Pow(2, $attempt - 1))
        $delay += [int](& $Jitter ([int][Math]::Floor($delay / 4)))
        Write-Host "docker pull attempt $attempt/$MaxAttempts failed (exit $rc), transient: retrying in ${delay}s"
        $null = & $Sleep $delay
    }
    return $rc
}

<#
.SYNOPSIS
    The toolchain pins a local image's environment does not match, as 'NAME image=X pinned=Y' lines.
.DESCRIPTION
    A local tag can predate versions.env by weeks (a 2026-10-17 :winamd64 ran GenAI v0.17 against a lock of 0.19),
    and nothing said so. Compares the image's PYTHON_VERSION, ONNX_VERSION and ONNX_GENAI_VERSION with the pins.
.PARAMETER ImageEnv
    The image's environment as NAME=VALUE lines (`docker image inspect --format '{{range .Config.Env}}...'`).
.PARAMETER VersionsEnvPath
    Override the versions.env location. For tests; leave unset in production.
#>
function Get-CiImageVersionGap {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$ImageEnv,
        [string]$VersionsEnvPath = ''
    )
    if ([string]::IsNullOrWhiteSpace($VersionsEnvPath)) {
        $VersionsEnvPath = Join-Path ([System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))) 'linux/scripts/01-core/versions.env'
    }
    $pins = ConvertFrom-VersionsEnv -Path $VersionsEnvPath
    $image = @{}
    foreach ($line in $ImageEnv) {
        $at = $line.IndexOf('=')
        if ($at -gt 0) { $image[$line.Substring(0, $at)] = $line.Substring($at + 1) }
    }
    # The Windows image's names for what versions.env pins under the Linux names.
    $pairs = [ordered]@{ PYTHON_VERSION = 'PYTHON_VERSION'; ONNX_VERSION = 'ONNXRUNTIME_VERSION'; ONNX_GENAI_VERSION = 'ONNXRUNTIME_GENAI_VERSION' }
    foreach ($name in $pairs.Keys) {
        $pin = $pairs[$name]
        if ($image.ContainsKey($name) -and $pins.Contains($pin) -and $image[$name] -ne $pins[$pin]) {
            '{0} image={1} pinned={2}' -f $name, $image[$name], $pins[$pin]
        }
    }
}

$script:OpenClIcdRegistrySubKey = 'SOFTWARE\Khronos\OpenCL\Vendors'

function Open-OpenClVendorsKey {
    param(
        [Microsoft.Win32.RegistryKey]$BaseKey,
        [switch]$Writable
    )
    $ownedBaseKey = $null
    if ($null -eq $BaseKey) {
        $ownedBaseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', [Microsoft.Win32.RegistryView]::Registry64)
        $BaseKey = $ownedBaseKey
    }
    try {
        if ($Writable) { return $BaseKey.CreateSubKey($script:OpenClIcdRegistrySubKey, $true) }
        return $BaseKey.OpenSubKey($script:OpenClIcdRegistrySubKey)
    } finally {
        if ($ownedBaseKey) { $ownedBaseKey.Dispose() }
    }
}

function Register-OpenClIcd {
    param(
        [Parameter(Mandatory)][string]$IcdPath,
        [Microsoft.Win32.RegistryKey]$BaseKey
    )
    if (-not [System.IO.Path]::IsPathFullyQualified($IcdPath) -or -not [System.IO.File]::Exists($IcdPath)) {
        throw "Install-Rocm: OpenCL ICD '$IcdPath' is not an existing absolute path; the loader LoadLibrary's the value name as is"
    }
    $key = Open-OpenClVendorsKey -BaseKey $BaseKey -Writable
    if ($null -eq $key) { throw 'OpenCL ICD Vendors registry key could not be created' }
    try { $key.SetValue($IcdPath, 0, [Microsoft.Win32.RegistryValueKind]::DWord) } finally { $key.Dispose() }
}

function Get-OpenClIcdRegistryEntry {
    param([Microsoft.Win32.RegistryKey]$BaseKey)
    $key = Open-OpenClVendorsKey -BaseKey $BaseKey
    if ($null -eq $key) { return }
    try {
        foreach ($name in $key.GetValueNames()) {
            [pscustomobject]@{ Name = $name; Kind = "$($key.GetValueKind($name))"; Value = $key.GetValue($name) }
        }
    } finally { $key.Dispose() }
}

<#
.SYNOPSIS
    Extracts named files from LunarG's Runtime Components zip, flat, under a per-arch prefix.
.DESCRIPTION
    The x64 zip nests its binaries under x64\ beside an x86\ pair; the arm64 one keeps them at the
    component root. Each wanted name must match exactly one entry, or the caller gets a throw.
#>
function Expand-VulkanRuntimeComponents {
    param(
        [Parameter(Mandatory)][string]$ZipPath,
        [Parameter(Mandatory)][string]$Destination,
        # '' for the arm64 zip's component root; 'x64/' for the x64 zip's nested pair (never x86/).
        [AllowEmptyString()][string]$BinPrefix = '',
        [string[]]$BinNames = @('vulkan-1.dll')
    )
    $wanted = [ordered]@{}
    foreach ($name in $BinNames) { $wanted[$name] = ('(^|/)' + $BinPrefix + [regex]::Escape($name) + '$') }
    # The licence sits at the component root on both arches, never under the bin prefix.
    $wanted['VulkanRT-License.txt'] = '(^|/)VulkanRT-License\.txt$'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $plan = @(foreach ($name in $wanted.Keys) {
                $hits = @($zip.Entries | Where-Object { $_.FullName.Replace('\', '/') -match $wanted[$name] })
                if ($hits.Count -ne 1) {
                    throw "Expand-VulkanRuntimeComponents: $ZipPath holds $($hits.Count) entries matching $($wanted[$name]), expected exactly 1"
                }
                @{ Entry = $hits[0]; Name = $name }
            })
        New-Item -ItemType Directory -Force -Path $Destination | Out-Null
        foreach ($p in $plan) {
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($p.Entry, (Join-Path $Destination $p.Name), $true)
        }
    } finally { $zip.Dispose() }
}

function Get-LavapipeArchFact {
    param([Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch)
    if ($Arch -eq 'amd64') {
        return @{ MesaAssetArch = 'x64'; VulkanDirectory = 'windows'; VulkanAssetArch = 'X64'; MesaPinArch = 'X64'
            LoaderPinName = 'VULKAN_RT_WINDOWS_ZIP_SHA256'; IcdArch = 'x86_64'; BinPrefix = 'x64/' }
    }
    return @{ MesaAssetArch = 'arm64'; VulkanDirectory = 'warm'; VulkanAssetArch = 'ARM64'; MesaPinArch = 'ARM64'
        LoaderPinName = 'VULKAN_RT_WINDOWS_ARM64_ZIP_SHA256'; IcdArch = 'aarch64'; BinPrefix = '' }
}

function Assert-LavapipeReleaseVersion {
    param([AllowEmptyString()][string]$Version, [Parameter(Mandatory)][string]$Pattern, [Parameter(Mandatory)][string]$FailureMessage)
    if ($Version -notmatch $Pattern) { throw $FailureMessage }
}

<#
.SYNOPSIS
    The mmozeiko/build-mesa release asset for an arch.
#>
function Get-LavapipeWindowsUrl {
    param([AllowEmptyString()][string]$Version, [Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch)
    return Get-LavapipeAssetUrl mesa $Version $Arch
}

<#
.SYNOPSIS
    LunarG's Runtime Components zip for an arch: x64 under `windows`, arm64 under `warm`.
#>
function Get-VulkanRuntimeComponentsUrl {
    param([AllowEmptyString()][string]$Version, [Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch)
    return Get-LavapipeAssetUrl loader $Version $Arch
}

function Get-LavapipeAssetUrl {
    param([Parameter(Mandatory)][ValidateSet('mesa', 'loader')][string]$Kind, [AllowEmptyString()][string]$Version,
        [Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch)
    if ($Kind -eq 'mesa') {
        Assert-LavapipeReleaseVersion -Version $Version -Pattern '^\d+\.\d+\.\d+$' `
            -FailureMessage "Get-LavapipeWindowsUrl: LAVAPIPE_VERSION must be an x.y.z release like 26.2.3; got '$Version'"
        $fact = Get-LavapipeArchFact -Arch $Arch
        return "https://github.com/mmozeiko/build-mesa/releases/download/$Version/mesa-lavapipe-$($fact.MesaAssetArch)-$Version.7z"
    }
    Assert-LavapipeReleaseVersion -Version $Version -Pattern '^\d+\.\d+\.\d+\.\d+$' `
        -FailureMessage "Get-VulkanRuntimeComponentsUrl: VULKAN_RT_WINDOWS_VERSION must be a four-part LunarG SDK version like 1.4.357.0; got '$Version'"
    $fact = Get-LavapipeArchFact -Arch $Arch
    return "https://sdk.lunarg.com/sdk/download/$Version/$($fact.VulkanDirectory)/VulkanRT-$($fact.VulkanAssetArch)-$Version-Components.zip"
}

<#
.SYNOPSIS
    The versions.env key holding a download's SHA256 for an arch.
#>
function Get-LavapipePinName {
    param([Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch, [Parameter(Mandatory)][ValidateSet('mesa', 'loader')][string]$Kind)
    $fact = Get-LavapipeArchFact -Arch $Arch
    if ($Kind -eq 'mesa') { return "LAVAPIPE_WINDOWS_$($fact.MesaPinArch)_SHA256" }
    return $fact.LoaderPinName
}

<#
.SYNOPSIS
    Validates the lavapipe and loader pins and derives their URLs, ICD name and bin prefix for an arch.
#>
function Resolve-LavapipeAssets {
    param(
        [Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch,
        [Parameter(Mandatory)][AllowEmptyString()][string]$MesaVersion,
        [Parameter(Mandatory)][AllowEmptyString()][string]$VulkanVersion,
        [Parameter(Mandatory)][AllowEmptyString()][string]$MesaSha256,
        [Parameter(Mandatory)][AllowEmptyString()][string]$LoaderSha256
    )
    foreach ($value in @($MesaVersion, $VulkanVersion, $MesaSha256, $LoaderSha256)) {
        if ([string]::IsNullOrWhiteSpace($value)) { throw 'Resolve-LavapipeAssets: a pin is unset -- versions.env was not loaded' }
    }
    if ($MesaSha256 -notmatch '^[0-9a-fA-F]{64}$' -or $LoaderSha256 -notmatch '^[0-9a-fA-F]{64}$') {
        throw 'Resolve-LavapipeAssets: the SHA256 pins must be 64 hex (see versions.env)'
    }
    $fact = Get-LavapipeArchFact -Arch $Arch
    return @{
        MesaUrl   = Get-LavapipeWindowsUrl -Version $MesaVersion -Arch $Arch
        LoaderUrl = Get-VulkanRuntimeComponentsUrl -Version $VulkanVersion -Arch $Arch
        IcdName   = "lvp_icd.$($fact.IcdArch).json"
        BinPrefix = $fact.BinPrefix
    }
}

<#
.SYNOPSIS
    Unpacks a lavapipe 7z with the 7-Zip on PATH or in Program Files.
#>
function Expand-LavapipeArchive {
    param([Parameter(Mandatory)][string]$ArchivePath, [Parameter(Mandatory)][string]$Destination)
    $sevenZip = @((Get-Command 7z -ErrorAction SilentlyContinue | ForEach-Object Source), "$env:ProgramFiles\7-Zip\7z.exe") |
        Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    if (-not $sevenZip) { throw 'Expand-LavapipeArchive: 7-Zip is needed to unpack lavapipe, and neither 7z on PATH nor Program Files\7-Zip has it' }
    & $sevenZip x -y "-o$Destination" $ArchivePath | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Expand-LavapipeArchive: 7-Zip exited $LASTEXITCODE unpacking $ArchivePath" }
}

function Assert-VulkanArm64Library {
    param([Parameter(Mandatory)][string]$Path, [bool]$Strict,
        [Parameter(Mandatory)][ValidateSet('Install', 'Verify')][string]$Phase, [string]$DisplayPath = $Path)
    if ($Phase -eq 'Install') {
        $success = "Vulkan ARM64 cross libraries installed ($Path)."
        $required = "Vulkan ARM64 component (com.lunarg.vulkan.arm64) is not installed: $Path is missing. " +
            'It is an optional component of the x64 SDK and is required to link an aarch64 target. ' +
            'WINDOWS_ARM64_STRICT=1 made this a hard gate.'
        $advisory = "Vulkan ARM64 component (com.lunarg.vulkan.arm64) not installed: $Path is missing. " +
            'The amd64 lane is unaffected; an arm64 target cannot link Vulkan until this is resolved. ' +
            'Set WINDOWS_ARM64_STRICT=1 to make this a hard failure.'
    } else {
        $success = "Vulkan ARM64 import library OK: $DisplayPath"
        $required = "Vulkan ARM64 import library missing at $DisplayPath. The com.lunarg.vulkan.arm64 component " +
            'is optional in the x64 SDK and Install-ScoopTools.ps1 must add it. ' +
            'WINDOWS_ARM64_STRICT=1 made this a hard gate.'
        $advisory = "Vulkan ARM64 import library missing at $DisplayPath - an arm64 target cannot link Vulkan. " +
            'The amd64 lane is unaffected. Set WINDOWS_ARM64_STRICT=1 to make this a hard failure.'
    }
    if (Test-Path $Path) { Write-Host $success }
    elseif ($Strict) { throw $required }
    else { Write-Warning $advisory }
}

function Register-LavapipeIcd {
    param([Parameter(Mandatory)][string]$IcdPath)
    $key = 'HKLM:\SOFTWARE\Khronos\Vulkan\Drivers'
    New-Item -Path $key -Force | Out-Null
    New-ItemProperty -LiteralPath $key -Name $IcdPath -Value 0 -PropertyType DWord -Force | Out-Null
}

<#
.SYNOPSIS
    Reads the four lavapipe pins through a caller-supplied lookup (env vars in the image, versions.env on a host).
#>
function Get-LavapipePinValues {
    param(
        [Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch,
        [Parameter(Mandatory)][scriptblock]$Lookup
    )
    $read = { param([string]$name) "$(& $Lookup $name)".Trim() }
    return @{
        MesaVersion   = & $read 'LAVAPIPE_VERSION'
        VulkanVersion = & $read 'VULKAN_RT_WINDOWS_VERSION'
        MesaSha256    = & $read (Get-LavapipePinName -Arch $Arch -Kind 'mesa')
        LoaderSha256  = & $read (Get-LavapipePinName -Arch $Arch -Kind 'loader')
    }
}

function Install-LavapipeRuntime {
    param(
        [Parameter(Mandatory)][ValidateSet('amd64', 'arm64')][string]$Arch,
        [Parameter(Mandatory)][scriptblock]$Lookup,
        [Parameter(Mandatory)][string]$ArchiveDirectory,
        [Parameter(Mandatory)][string]$Destination,
        [ValidateNotNullOrEmpty()][string]$Operation = 'Install-Lavapipe',
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$RequiredFile,
        # No Mesa and no ICD: a binary that imports vulkan-1.dll starts, and the loader finds no device.
        [switch]$LoaderOnly
    )
    $pins = Get-LavapipePinValues -Arch $Arch -Lookup $Lookup
    $assets = Resolve-LavapipeAssets -Arch $Arch -MesaVersion $pins.MesaVersion -VulkanVersion $pins.VulkanVersion -MesaSha256 $pins.MesaSha256 -LoaderSha256 $pins.LoaderSha256
    $mesaArchive = Join-Path $ArchiveDirectory ([IO.Path]::GetFileName($assets.MesaUrl))
    $loaderZip = Join-Path $ArchiveDirectory ([IO.Path]::GetFileName($assets.LoaderUrl))
    if (-not $LoaderOnly) {
        Write-Host "Downloading lavapipe $($pins.MesaVersion) ($Arch): $($assets.MesaUrl)"
        Invoke-DownloadWithRetry -Url $assets.MesaUrl -DestinationPath $mesaArchive -Description "lavapipe $($pins.MesaVersion)" -ExpectedSha256 $pins.MesaSha256
        Expand-LavapipeArchive -ArchivePath $mesaArchive -Destination $Destination
    }
    Write-Host "Downloading the Vulkan loader $($pins.VulkanVersion): $($assets.LoaderUrl)"
    Invoke-DownloadWithRetry -Url $assets.LoaderUrl -DestinationPath $loaderZip -Description "Vulkan Runtime Components $($pins.VulkanVersion)" -ExpectSignature PK -ExpectedSha256 $pins.LoaderSha256
    Expand-VulkanRuntimeComponents -ZipPath $loaderZip -Destination $Destination -BinPrefix $assets.BinPrefix -BinNames @('vulkan-1.dll', 'vulkaninfo.exe')
    Remove-Item -LiteralPath $mesaArchive, $loaderZip -Force -ErrorAction SilentlyContinue
    $requiredFiles = if ($LoaderOnly) { $RequiredFile } else { @($assets.IcdName) + $RequiredFile }
    foreach ($file in $requiredFiles) {
        $path = Join-Path $Destination $file
        if (-not (Test-Path -LiteralPath $path -ErrorAction Stop)) {
            throw ("{0}: {1} is missing after the unpack" -f $Operation, $path)
        }
    }
    if ($LoaderOnly) { return @{ MesaVersion = ''; VulkanVersion = $pins.VulkanVersion; IcdName = '' } }
    return @{ MesaVersion = $pins.MesaVersion; VulkanVersion = $pins.VulkanVersion; IcdName = $assets.IcdName }
}

Export-ModuleMember -Function @(
    'Resolve-ContainerImageValue',
    'Resolve-VsBuildToolsRoot',
    'Initialize-ContainerImageTempDirectory',
    'Clear-PendingFileHandle',
    'Sync-ContainerProcessPath',
    'Assert-ContainerCommandAvailable',
    'Assert-VulkanArm64Library',
    'Register-LavapipeIcd',
    'Register-OpenClIcd',
    'Get-OpenClIcdRegistryEntry',
    'Get-CiImageReference',
    'Get-CiImageVersionGap',
    'Test-TransientRegistryError',
    'Invoke-ContainerImagePull',
    'Expand-VulkanRuntimeComponents',
    'Get-LavapipeWindowsUrl',
    'Get-VulkanRuntimeComponentsUrl',
    'Get-LavapipePinName',
    'Resolve-LavapipeAssets',
    'Expand-LavapipeArchive',
    'Get-LavapipePinValues',
    'Install-LavapipeRuntime',
    # Re-exported from WindowsScripts.Shared, so one Import-Module suffices.
    'Find-FirstTreeFile',
    'Invoke-SystemTarExtract',
    'Resolve-DirectoryPath',
    'New-Timestamp',
    'ConvertTo-ParameterList',
    'Invoke-DownloadWithRetry',
    'ConvertFrom-VersionsEnv',
    'Expand-ArchiveSubdirectory'
)

