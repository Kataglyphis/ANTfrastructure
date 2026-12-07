#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# Cache-bust lever: any content change re-keys this layer past poisoned snapshotter debris; see docs/failure-modes.md.


param(
    [string]$TempDir = 'C:\temp',
    # Derived from GIT_VERSION by default; pass a URL only for a git-for-windows respin (.windows.2).
    [string]$GitInstallerUrl = '',
    [string]$CMakeVersion = '',
    [string]$VulkanVersion = '',
    # Compiled-output pins; empty falls through to scoop's manifest for a standalone run.
    [string]$LlvmVersion = '',
    [string]$NinjaVersion = '',
    [string]$NasmVersion = '',
    # '1' hard-gates the arm64 checks; a parameter, since a bare $env: read is unreachable from docker build.
    [string]$WindowsArm64Strict = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$ProgressPreference = 'SilentlyContinue'

# Local wrappers, not module exports: only the three modules COPY'd before this script exist in Dockerfile.base.

# Throws on a non-zero native exit, which $ErrorActionPreference never sees.
function Invoke-ScoopStep {
    param(
        [Parameter(Mandatory)][string]$Description,
        [Parameter(Mandatory)][scriptblock]$Command
    )
    Write-Host "==> $Description"
    $global:LASTEXITCODE = 0    # clear stale exit codes from earlier native calls
    & $Command
    if ($LASTEXITCODE -ne 0) { throw "$Description failed (exit code $LASTEXITCODE)" }
}

# Retries, since scoop has none; a dropped transfer leaves a partial file, hence the cache purge.
function Install-ScoopPackage {
    param(
        [Parameter(Mandatory)][string]$Package,
        [string]$Version = '',
        [switch]$Global,
        [int]$MaxAttempts = 3
    )
    $spec = if ([string]::IsNullOrWhiteSpace($Version)) { $Package } else { "$Package@$Version" }
    $flags = @(if ($Global) { '--global' })
    $desc = "scoop install $($flags -join ' ') $spec".Replace('  ', ' ')
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            Invoke-ScoopStep -Description $desc -Command {
                scoop install @flags $spec
            }.GetNewClosure()
            return
        } catch {
            if ($attempt -ge $MaxAttempts) { throw }
            Write-Warning "$desc failed (attempt $attempt/$MaxAttempts) - purging the app's scoop cache and retrying in 15s"
            $app = ($Package -split '/')[-1]
            scoop cache rm $app 2>$null | Out-Null
            $global:LASTEXITCODE = 0
            Start-Sleep -Seconds 15
        }
    }
}

# A LAN preseed under scoop's own cache name (app#version#sha7(url).ext); scoop still checks the hash, and a miss is fail-open.
function Copy-PreseedToScoopCache {
    param(
        [Parameter(Mandatory)][string]$App,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Url
    )
    if (-not $env:VULKAN_PRESEED_ENDPOINT) { return }
    try {
        $urlSha = [System.Security.Cryptography.SHA256]::Create()
        $tok = ([BitConverter]::ToString($urlSha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Url))) -replace '-', '').ToLower().Substring(0, 7)
        $leaf = Split-Path -Leaf $Url
        $ext = [System.IO.Path]::GetExtension($leaf)
        $cacheDir = Join-Path $env:USERPROFILE 'scoop\cache'
        $null = New-Item -ItemType Directory -Force -Path $cacheDir
        $src = "$($env:VULKAN_PRESEED_ENDPOINT)/preseed/$leaf"
        # Staged outside the cache, so a failed fetch leaves nothing that scoop would take for the installer.
        $null = New-Item -ItemType Directory -Force -Path $TempDir
        $staged = Join-Path $TempDir "$App-preseed$ext"
        & (Join-Path $env:SystemRoot 'System32\curl.exe') -sf --retry 3 --retry-delay 5 --retry-all-errors --remove-on-error -o $staged $src
        if ($LASTEXITCODE -eq 0) {
            $dest = Join-Path $cacheDir "$App#$Version#$tok$ext"
            Move-Item -LiteralPath $staged -Destination $dest -Force
            Write-Host "$App preseed: $dest ($([math]::Round((Get-Item $dest).Length / 1MB)) MB) from $src"
        } else {
            Write-Warning "$App preseed fetch failed (exit $LASTEXITCODE) - falling back to the direct download"
        }
    } catch {
        Write-Warning "$App preseed skipped: $($_.Exception.Message)"
    }
    $global:LASTEXITCODE = 0
}

<#
.SYNOPSIS
    Fails unless the files scoop downloaded for App@Version (its cache, app#version#*) hash exactly to Expected.
#>
function Assert-ScoopDownloadSha256 {
    param(
        [Parameter(Mandatory)][string]$CacheDir,
        [Parameter(Mandatory)][string]$App,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string[]]$Expected
    )
    $files = @(Get-ChildItem -LiteralPath $CacheDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name.StartsWith("$App#$Version#", [StringComparison]::Ordinal) })
    if ($files.Count -eq 0) { throw "scoop $App@${Version}: no download in $CacheDir to verify; the pin needs the bytes scoop installed" }
    $downloaded = foreach ($file in $files) { (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
    $mismatch = @(Compare-Object -ReferenceObject @($Expected.ToLowerInvariant()) -DifferenceObject @($downloaded))
    if ($mismatch.Count -ne 0) {
        throw "scoop $App@${Version}: downloaded SHA256 [$(@($downloaded) -join ', ')] is not the pinned [$($Expected -join ', ')] (versions.env)"
    }
    Write-Host "scoop $App@${Version}: $($files.Count) download(s) match the pinned SHA256"
}

<#
.SYNOPSIS
    The pins scoop-pins.json names for one entry, read from the environment; a missing or malformed value throws.
#>
function Get-ScoopPinValue {
    param([Parameter(Mandatory)]$Pin)
    $version = [Environment]::GetEnvironmentVariable($Pin.version)
    if ([string]::IsNullOrWhiteSpace($version)) { throw "$($Pin.package): $($Pin.version) is empty; Dockerfile.base passes it from versions.env" }
    $sha = @(foreach ($key in $Pin.sha256) {
            $value = [string][Environment]::GetEnvironmentVariable($key)
            if ($value -notmatch '^[0-9a-fA-F]{64}$') { throw "$($Pin.package): $key must be a 64-hex SHA256; got '$value'" }
            $value
        })
    return [pscustomobject]@{ Package = $Pin.package; App = ($Pin.package -split '/')[-1]; Version = $version; Sha256 = $sha }
}

# Pinned with every download hashed: a floating tool changed under a cached base without a trace (BACKLOG CON305).
function Install-ScoopPinnedTool {
    param([Parameter(Mandatory)]$Pin, [Parameter(Mandatory)][string]$CacheDir)
    $value = Get-ScoopPinValue -Pin $Pin
    Install-ScoopPackage -Package $value.Package -Version $value.Version
    Assert-ScoopDownloadSha256 -CacheDir $CacheDir -App $value.App -Version $value.Version -Expected $value.Sha256
}

# Shared assets sit one level up in the repo layout and beside the script in the flat container mounts.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$sharedModulePath = Join-Path $scriptAssetRoot 'modules\WindowsContainerImage.Common.psm1'
if (-not (Test-Path $sharedModulePath)) {
    throw "Required module not found: $sharedModulePath"
}

Import-Module $sharedModulePath -Force

$installerModulePath = Join-Path $scriptAssetRoot 'modules\WindowsInstaller.Common.psm1'
if (-not (Test-Path $installerModulePath)) { throw "Required module not found: $installerModulePath" }
Import-Module $installerModulePath -Force

# For Assert-FileSha256 and Get-PreferredToolPath, which the other modules do not re-export.
$sharedHelpersPath = Join-Path $scriptAssetRoot 'modules\WindowsScripts.Shared.psm1'
Import-Module $sharedHelpersPath -ErrorAction Stop

# Shared helpers (Invoke-DownloadWithRetry, etc.) come through the Common modules' re-export.

# Param wins, then the baked env; empty falls through to scoop's current manifest.
$CMakeVersion = Resolve-ContainerImageValue -Value $CMakeVersion -EnvironmentVariable 'CMAKE_VERSION'
$VulkanVersion = Resolve-ContainerImageValue -Value $VulkanVersion -EnvironmentVariable 'VULKAN_VERSION'
# Same resolution route for the compiled-output pins (param wins, then baked env).
$LlvmVersion  = Resolve-ContainerImageValue -Value $LlvmVersion  -EnvironmentVariable 'LLVM_WINDOWS_VERSION'
$NinjaVersion = Resolve-ContainerImageValue -Value $NinjaVersion -EnvironmentVariable 'NINJA_WINDOWS_VERSION'
$NasmVersion  = Resolve-ContainerImageValue -Value $NasmVersion  -EnvironmentVariable 'NASM_WINDOWS_VERSION'

$TempDir = Initialize-ContainerImageTempDirectory -TempDir $TempDir
$scoopPins = @(Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'scoop-pins.json') | ConvertFrom-Json)

#region 1. Git (pinned installer)
function Install-GitExecutable {
param([string]$Installer)
# Without the exit-code gate a failed install surfaces only as "git not recognized" in a media build.
$gitProc = Start-Process -FilePath $Installer -ArgumentList '/SILENT', '/NORESTART' -Wait -NoNewWindow -PassThru
if ($gitProc.ExitCode -ne 0) { throw "Git for Windows installer failed (exit $($gitProc.ExitCode))" }
Remove-Item $Installer -Force
Sync-ContainerProcessPath -AdditionalPaths @(
    'C:\Program Files\Git\cmd',
    'C:\Program Files\Git\bin',
    'C:\Program Files\Git\usr\bin'
) | Out-Null
}

function Get-PinnedGitPlan {
param([string]$TempDir, [string]$GitInstallerUrl)
# Derived from GIT_VERSION so the pin cannot drift in a default; .windows.1 covers normal releases.
$gitVer = Resolve-ContainerImageValue -EnvironmentVariable 'GIT_VERSION' -DefaultValue '2.56.1'
$GitInstallerUrl = Resolve-ContainerImageValue -Value $GitInstallerUrl -EnvironmentVariable 'GIT_INSTALLER_URL' `
    -DefaultValue "https://github.com/git-for-windows/git/releases/download/v$gitVer.windows.1/Git-$gitVer-64-bit.exe"

$gitInstaller = Join-Path $TempDir 'Git-64-bit.exe'
# An empty pin (a respun-release URL override) skips the hash check.
$gitSha = Resolve-ContainerImageValue -EnvironmentVariable 'GIT_WINDOWS_INSTALLER_SHA256' -DefaultValue ''
$plan = [pscustomobject]@{ Url = $GitInstallerUrl; Path = $gitInstaller; Sha256 = $gitSha }
return $plan
}

function Install-PinnedGit {
param([string]$TempDir, [string]$GitInstallerUrl)
$plan = Get-PinnedGitPlan -TempDir $TempDir -GitInstallerUrl $GitInstallerUrl
Invoke-DownloadWithRetry -Url $plan.Url -DestinationPath $plan.Path -Description 'Git for Windows installer' -ExpectSignature MZ -ExpectedSha256 $plan.Sha256
Install-GitExecutable -Installer $plan.Path

}

Install-PinnedGit -TempDir $TempDir -GitInstallerUrl $GitInstallerUrl
#endregion
#region 2. WiX toolset (dotnet tool, pinned)
function Install-PinnedWix {
# Shared with Test-Toolchain.ps1's assert; the defaults keep a standalone run working.
$WixVersion = Resolve-ContainerImageValue -EnvironmentVariable 'WIX_VERSION' -DefaultValue '7.0.1'
$WixUiExtVersion = Resolve-ContainerImageValue -EnvironmentVariable 'WIX_UI_EXT_VERSION' -DefaultValue '7.0.1'
# The owner accepted the wix7 OSMF EULA (2026-10-01); another major is a new licence decision, never accepted silently.
if ($WixVersion -notmatch '^7\.') { throw "WiX $WixVersion needs the owner's decision on its EULA; only wix7's was accepted (docs/dependency-updates.md, the WiX guard)" }
Invoke-ScoopStep -Description "dotnet tool install wix $WixVersion" -Command {
    dotnet tool install --tool-path C:\WiX wix --version $WixVersion
}
# Without it every wix 7 build stops with WIX7015; it is recorded per user, and the image's user is the one that builds.
Invoke-ScoopStep -Description 'wix eula accept wix7' -Command {
    & 'C:\WiX\wix.exe' eula accept wix7
}
Invoke-ScoopStep -Description "wix extension add WixToolset.UI.wixext/$WixUiExtVersion" -Command {
    & 'C:\WiX\wix.exe' extension add --global "WixToolset.UI.wixext/$WixUiExtVersion"
}

Enable-Tls12ForDownloads
}

Install-PinnedWix
$scoopInstallScript = Join-Path $TempDir 'install-scoop.ps1'
#endregion
#region 3. scoop bootstrap + shims
function Initialize-ScoopBootstrap {
param([string]$ScoopInstallScript, [string]$ScoopRoot, $SevenZipPin, [string]$CacheDir)
# Hash-pinned because it is executed: a mismatch means scoop revved it, so re-review before bumping.
$scoopSha = Resolve-ContainerImageValue -EnvironmentVariable 'SCOOP_INSTALLER_SHA256' -DefaultValue ''
Invoke-DownloadWithRetry -Url 'https://get.scoop.sh' -DestinationPath $scoopInstallScript -Description 'scoop installer script' -ExpectedSha256 $scoopSha
& $scoopInstallScript -RunAsAdmin
Sync-ContainerProcessPath -AdditionalPaths @(
    'C:\Users\ContainerAdministrator\scoop\shims',
    'C:\ProgramData\scoop\shims'
) | Out-Null
Assert-ContainerCommandAvailable -Name 'git' | Out-Null
Assert-ContainerCommandAvailable -Name 'scoop' | Out-Null
# Test the bucket directory: `scoop bucket add` exits 2 for an existing one, and the installer pre-adds main.
foreach ($bucket in @('main', 'extras', 'versions')) {
    if (Test-Path (Join-Path $scoopRoot "buckets\$bucket")) {
        Write-Host "==> scoop bucket add $bucket -- already present, skipped"
        continue
    }
    Invoke-ScoopStep -Description "scoop bucket add $bucket" -Command { scoop bucket add $bucket }.GetNewClosure()
}
Install-ScoopPinnedTool -Pin $SevenZipPin -CacheDir $CacheDir
Invoke-ScoopStep -Description 'scoop config use_external_7zip true' -Command { scoop config use_external_7zip true }

# No rust here: Install-RustToolchain.ps1's rustup is the single provider.

}

$scoopRoot = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $env:USERPROFILE 'scoop' }
$scoopCache = if ($env:SCOOP_CACHE) { $env:SCOOP_CACHE } else { Join-Path $scoopRoot 'cache' }
Initialize-ScoopBootstrap -ScoopInstallScript $scoopInstallScript -ScoopRoot $scoopRoot -CacheDir $scoopCache `
    -SevenZipPin ($scoopPins | Where-Object package -eq 'main/7zip')
#endregion
#region 4. Vulkan LAN preseed + pinned installs (cmake/vulkan/flutter)
function Install-PinnedVulkanAndFlutter {
param([string]$VulkanVersion, [string]$ArmStrict)
# Preseeded from the LAN under scoop's cache name, since sdk.lunarg.com stalls in containers; scoop still checks the hash.
if ($VulkanVersion) {
    Copy-PreseedToScoopCache -App 'vulkan' -Version $VulkanVersion -Url "https://sdk.lunarg.com/sdk/download/$VulkanVersion/windows/vulkansdk-windows-X64-$VulkanVersion.exe"
}
Install-ScoopPackage -Package 'main/vulkan' -Version $VulkanVersion

# The aarch64 libs are an optional SDK component; warn-only since this layer is shared with amd64 (docs/windows-cross-builds.md).
$vkRoot = Join-Path $env:USERPROFILE 'scoop\apps\vulkan\current'
$vkArm64Lib = Join-Path $vkRoot 'Lib-ARM64'
if (Test-Path $vkArm64Lib) {
    Write-Host "Vulkan ARM64 cross libraries already present ($vkArm64Lib)."
} else {
    $maintenanceTool = Join-Path $vkRoot 'maintenancetool.exe'
    if (Test-Path $maintenanceTool) {
        # Current Qt IFW long options first, the older short forms as a fallback.
        $argSets = @(
            @('--accept-licenses', '--default-answer', '--confirm-command', 'install', 'com.lunarg.vulkan.arm64'),
            @('--al', '--am', '-c', 'install', 'com.lunarg.vulkan.arm64')
        )
        foreach ($argSet in $argSets) {
            Write-Host "Adding Vulkan ARM64 component: maintenancetool $($argSet -join ' ')"
            & $maintenanceTool @argSet 2>&1 | ForEach-Object { Write-Host "  $_" }
            $global:LASTEXITCODE = 0
            if (Test-Path $vkArm64Lib) { break }
        }
    } else {
        Write-Warning "Vulkan maintenancetool.exe not found at $maintenanceTool - cannot add the ARM64 component."
    }

    Assert-VulkanArm64Library -Path $vkArm64Lib -Strict ($armStrict -eq '1') -Phase Install
}

# Pinned so the Windows image cannot silently diverge from the Linux lane.
Install-ScoopPackage -Package 'extras/flutter' -Version ([string]$env:FLUTTER_VERSION) -Global
}

$armStrict = if (-not [string]::IsNullOrWhiteSpace($WindowsArm64Strict)) { $WindowsArm64Strict } else { $env:WINDOWS_ARM64_STRICT }
Install-PinnedVulkanAndFlutter -VulkanVersion $VulkanVersion -ArmStrict $armStrict
#endregion
#region 5. PINNED compiled-output packages + floating toolset + cache scrub
# Pinned: they shape compiled output, and patches are written against one clang-cl (independent of Linux's LLVM_RELEASE).
Install-ScoopPackage -Package 'main/llvm'  -Version $LlvmVersion
Install-ScoopPackage -Package 'main/ninja' -Version $NinjaVersion
Install-ScoopPackage -Package 'main/nasm'  -Version $NasmVersion

# aarch64 compiler-rt builtins, unconditionally; see docs/windows-cross-builds.md § aarch64 compiler-rt is a base prerequisite.
function Install-ScoopArm64CompilerRt {
param([string]$LlvmVersion, [string]$ArmStrict)
$llvmAppRoot = Join-Path $env:USERPROFILE 'scoop\apps\llvm\current'
$rtHost = @(Find-InstalledCompilerRtLibrary -LlvmRoot $llvmAppRoot -LibraryName 'clang_rt.builtins-x86_64.lib')
$rtTarget = @(Find-InstalledCompilerRtLibrary -LlvmRoot $llvmAppRoot)
if ($rtTarget.Count -gt 0) {
    Write-Host "compiler-rt builtins for aarch64 already present ($($rtTarget[0].FullName))."
} elseif ($rtHost.Count -eq 0) {
    Write-Warning ("clang_rt.builtins-x86_64.lib not found under $llvmAppRoot\lib\clang - cannot determine where to " +
                   'place the aarch64 counterpart. The LLVM layout changed; arm64 links needing __udivti3 will fail.')
} else {
    # Beside the host library, the directory clang and every consumer already search.
    $rtDestDir = $rtHost[0].Directory.FullName
    # %2B, not '+', which 404s; probe with a ranged GET, since GitHub refuses HEAD here.
    $rtUrl = "https://github.com/llvm/llvm-project/releases/download/llvmorg-$LlvmVersion/clang%2Bllvm-$LlvmVersion-aarch64-pc-windows-msvc.tar.xz"
    try {
        Write-Host "Fetching aarch64 compiler-rt from $rtUrl (large, one-time; only clang_rt.builtins-aarch64.lib is kept)"
        # Verified-or-warn: the key is empty here, since base runs before versions.env is baked.
        $rtSha = Resolve-ContainerImageValue -EnvironmentVariable 'LLVM_WINDOWS_AARCH64_RT_SHA256' -DefaultValue ''
        $rtLibrary = Install-AArch64CompilerRt -Url $rtUrl -DestinationDir $rtDestDir -ExpectedSha256 $rtSha -WorkDir $env:TEMP
        $global:LASTEXITCODE = 0
        Write-Host "compiler-rt builtins for aarch64 installed -> $rtLibrary"
    } catch {
        Write-Warning "aarch64 compiler-rt fetch failed: $($_.Exception.Message)"
    }

    $rtTarget = @(Find-InstalledCompilerRtLibrary -LlvmRoot $llvmAppRoot)
    if ($rtTarget.Count -eq 0) {
        # Warn by default: an arm64-only prerequisite in a shared layer must not break amd64.
        $msg = ('compiler-rt builtins for aarch64 are NOT installed under ' + $llvmAppRoot + '\lib\clang. ' +
                'An arm64 target cannot link 128-bit integer arithmetic (__udivti3 / __umodti3 & co); ' +
                'GStreamer is known to need it. The amd64 lane is unaffected.')
        if ($armStrict -eq '1') { throw ($msg + ' WINDOWS_ARM64_STRICT=1 made this a hard gate.') }
        Write-Warning ($msg + ' Set WINDOWS_ARM64_STRICT=1 to make this a hard failure.')
    }
}
}

Install-ScoopArm64CompilerRt -LlvmVersion $LlvmVersion -ArmStrict $armStrict

# Both OpenSSL architectures follow the bucket manifest the x64 install reads: slproweb deletes superseded installers, so a literal pin 404s.
$sslManifest = $null
try {
    $sslManifest = Get-Content -Raw -LiteralPath (Join-Path $scoopRoot 'buckets\main\bucket\openssl.json') | ConvertFrom-Json
} catch {
    Write-Warning "the main bucket's openssl manifest is unreadable: $($_.Exception.Message)"
}
# aarch64 OpenSSL beside the host one, warn-only; see docs/windows-cross-builds.md § aarch64 OpenSSL is a base prerequisite too.
function Get-ScoopInnounpPath {
    $innounp = $null
    $innounpCmd = @(Get-Command 'innounp' -CommandType Application -ErrorAction SilentlyContinue)
    if ($innounpCmd.Count -gt 0) { $innounp = $innounpCmd[0].Source }
    if (-not $innounp) {
        $cand = Join-Path $env:USERPROFILE 'scoop\apps\innounp\current\innounp.exe'
        if (Test-Path $cand) { $innounp = $cand }
    }
    if (-not $innounp) { throw 'innounp not found (scoop installs it for innosetup manifests such as openssl) - cannot extract the aarch64 OpenSSL package.' }
    return $innounp
}

function Install-ScoopArm64OpenSsl {
param($SslManifest, [string]$ArmStrict)
$sslArm64Root = 'C:\opt\openssl-arm64'
$sslArm64Lib = Find-FirstTreeFile -Root $sslArm64Root -Filter 'libcrypto.lib'
if ($sslArm64Lib) {
    Write-Host "OpenSSL (aarch64) already present ($($sslArm64Lib.FullName))."
} else {
    $sslExe  = Join-Path $env:TEMP 'Win64ARMOpenSSL.exe'
    try {
        if (-not $sslManifest) { throw "no main bucket openssl manifest to read the arm64 url and hash from" }
        $sslUrl = $sslManifest.architecture.arm64.url
        $sslSha = $sslManifest.architecture.arm64.hash
        if (-not $sslUrl -or -not $sslSha) { throw "the main bucket's openssl manifest ($($sslManifest.version)) names no arm64 url and hash" }
        Write-Host "Fetching aarch64 OpenSSL $($sslManifest.version) from $sslUrl (installed beside the x64 build, never replacing it)"
        # The LAN preseed first: slproweb throttles each connection to ~20 KB/s. The hash check below covers either source.
        $global:LASTEXITCODE = 1
        if ($env:VULKAN_PRESEED_ENDPOINT) {
            $sslPreseed = "$($env:VULKAN_PRESEED_ENDPOINT)/preseed/$(Split-Path -Leaf $sslUrl)"
            & (Join-Path $env:SystemRoot 'System32\curl.exe') -sf --retry 3 --retry-delay 5 --retry-all-errors --remove-on-error -o $sslExe $sslPreseed
        }
        if ($LASTEXITCODE -eq 0) { Write-Host "  taken from the preseed $sslPreseed" } else { Invoke-DownloadWithRetry -Url $sslUrl -DestinationPath $sslExe }
        $global:LASTEXITCODE = 0
        $got = (Get-FileHash -LiteralPath $sslExe -Algorithm SHA256).Hash
        if ($got -ine $sslSha) { throw "sha256 mismatch: got $got, expected $sslSha (this is the hash scoop's own openssl manifest pins for the arm64 asset)" }
        # Extract with the pinned innounp, never run the installer: a silent run exits 0 and installs nothing.
        $innounp = Get-ScoopInnounpPath
        New-Item -Path $sslArm64Root -ItemType Directory -Force | Out-Null
        # Output logged, never swallowed: a silent failure here looks like success.
        $unpOut = & $innounp -x -y "-d$sslArm64Root" $sslExe 2>&1
        $unpCode = $LASTEXITCODE
        $global:LASTEXITCODE = 0
        Write-Host "innounp exit=$unpCode; last lines:"
        @($unpOut) | Select-Object -Last 6 | ForEach-Object { Write-Host "    $_" }
    } catch {
        Write-Warning "aarch64 OpenSSL fetch/install failed: $($_.Exception.Message)"
    } finally {
        Remove-Item -Path $sslExe -Force -ErrorAction SilentlyContinue
    }

    # Found by search, never by assuming slproweb's layout.
    $sslArm64Lib = Find-FirstTreeFile -Root $sslArm64Root -Filter 'libcrypto.lib'
    if ($sslArm64Lib) {
        Write-Host "OpenSSL (aarch64) installed -> $($sslArm64Lib.FullName)"
        # Log the shape once so the consumer side can be written against FACT.
        @('include', 'lib') | ForEach-Object {
            $d = Join-Path $sslArm64Root $_
            if (Test-Path $d) { Write-Host "  openssl-arm64/${_}: $((Get-ChildItem $d -Force | Select-Object -First 8 | ForEach-Object { $_.Name }) -join ', ')" }
        }
        $pcFound = @(Get-ChildItem -Path $sslArm64Root -Recurse -Filter '*.pc' -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
        Write-Host "  openssl-arm64 pkgconfig files: $(if ($pcFound) { $pcFound -join ', ' } else { 'NONE (the consumer authors its own .pc)' })"
    } elseif ($armStrict -eq '1') {
        throw "OpenSSL for aarch64 is not installed under $sslArm64Root. gst-plugins-bad's hls/dtls/aes and glib-networking's openssl backend cannot link on the cross lane. WINDOWS_ARM64_STRICT=1 made this a hard gate."
    } else {
        Write-Warning ("OpenSSL for aarch64 is not installed under $sslArm64Root. The amd64 lane is unaffected; on arm64, " +
                       "gst-plugins-bad's hls/dtls/aes and glib-networking's openssl TLS backend will fail to link. " +
                       'Set WINDOWS_ARM64_STRICT=1 to make this a hard failure.')
    }
}

}

# Before openssl, whose innosetup manifest would otherwise pull an unpinned innounp.
foreach ($pin in @($scoopPins | Where-Object package -ne 'main/7zip')) {
    Install-ScoopPinnedTool -Pin $pin -CacheDir $scoopCache
}

Install-ScoopArm64OpenSsl -SslManifest $sslManifest -ArmStrict $armStrict

# The x64 installer comes from the same throttled host: a 251 MB single stream ran 3.6 h and then failed (2026-09-30).
if ($sslManifest) {
    Copy-PreseedToScoopCache -App 'openssl' -Version $sslManifest.version -Url $sslManifest.architecture.'64bit'.url
}

# slproweb deletes superseded installers, so openssl follows the manifest scoop hash-checks; NSIS is the final stage's.
Install-ScoopPackage -Package 'main/openssl'

Install-ScoopPackage -Package 'main/cmake' -Version $CMakeVersion

# The installers are already unpacked into the apps dir; the cache would only bloat this layer.
Write-Host 'Clearing scoop download cache...'
scoop cache rm * 2>&1 | Out-Null

# In this layer, since a committed layer can never be shrunk by a later one.
foreach ($d in @("$env:USERPROFILE\.nuget\packages", "$env:LOCALAPPDATA\Temp")) {
    if (Test-Path $d) {
        Write-Host "Clearing $d ..."
        Remove-Item "$d\*" -Recurse -Force -ErrorAction SilentlyContinue
    }
}
#endregion
