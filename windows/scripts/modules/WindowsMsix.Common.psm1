Set-StrictMode -Version Latest
#requires -Version 7.0


# No -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level
$sharedPath = Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1'
if (-not (Get-Module -Name 'WindowsScripts.Shared')) { Import-Module $sharedPath }

$script:MsiFrame = Join-Path (Split-Path $PSScriptRoot -Parent) 'wix' 'product.wxs'
$script:LicenseRtfScript = Join-Path $PSScriptRoot '..' '..' '..' 'cmake' 'WriteLicenseRtf.cmake'

function Resolve-WindowsSdkToolPath {
  param(
    [Parameter(Mandatory)]
    [string]$ToolName,
    [AllowNull()]
    [string]$OverridePath
  )

  if (-not [string]::IsNullOrWhiteSpace($OverridePath)) {
    if (Test-Path $OverridePath) {
      return (Resolve-Path $OverridePath).Path
    }

    throw "Configured SDK tool path does not exist for '$ToolName': $OverridePath"
  }

  $onPath = Get-Command $ToolName -ErrorAction SilentlyContinue
  if ($onPath) {
    return $onPath.Source
  }

  $candidateDirs = @()

  foreach ($envVar in @('WindowsSdkVerBinPath', 'WindowsSdkBinPath')) {
    $entry = Get-Item -Path "Env:$envVar" -ErrorAction SilentlyContinue
    if ($entry -and -not [string]::IsNullOrWhiteSpace($entry.Value)) {
      $candidateDirs += $entry.Value
      $candidateDirs += (Join-Path $entry.Value 'x64')
    }
  }

  $kitsRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
  if (Test-Path $kitsRoot) {
    $sdkVersion = $null
    $versionEntry = Get-Item -Path 'Env:WindowsSDKVersion' -ErrorAction SilentlyContinue
    if ($versionEntry -and -not [string]::IsNullOrWhiteSpace($versionEntry.Value)) {
      $sdkVersion = $versionEntry.Value.TrimEnd('\\')
    }

    if (-not [string]::IsNullOrWhiteSpace($sdkVersion)) {
      $candidateDirs += (Join-Path $kitsRoot $sdkVersion)
      $candidateDirs += (Join-Path (Join-Path $kitsRoot $sdkVersion) 'x64')
    }

    $versionDirs = Get-ChildItem -Path $kitsRoot -Directory -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending
    foreach ($versionDir in $versionDirs) {
      $candidateDirs += $versionDir.FullName
      $candidateDirs += (Join-Path $versionDir.FullName 'x64')
    }
  }

  foreach ($dir in ($candidateDirs | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)) {
    $candidate = Join-Path $dir $ToolName
    if (Test-Path $candidate) {
      return $candidate
    }
  }

  return $null
}

function Invoke-SdkTool {
  <#
    .SYNOPSIS
      Runs one Windows SDK tool, such as makeappx.exe or signtool.exe, and throws when it is missing or fails.
  #>
  param([Parameter(Mandatory)][string]$Tool, [Parameter(Mandatory)][string[]]$Arguments)
  $exe = Resolve-WindowsSdkToolPath -ToolName $Tool -OverridePath ''
  if (-not $exe) { throw "$Tool not found; it comes with the Windows SDK" }
  & $exe @Arguments
  if ($LASTEXITCODE -ne 0) { throw "$Tool $($Arguments[0]) failed (exit $LASTEXITCODE)" }
}

function ConvertTo-XmlEscapedText {
  param([AllowNull()][string]$Value)

  if ($null -eq $Value) { return '' }
  return [System.Security.SecurityElement]::Escape($Value)
}

function Expand-XmlTemplateTokens {
  param(
    [Parameter(Mandatory)]
    [string]$Template,
    [Parameter(Mandatory)]
    [hashtable]$TokenMap
  )

  $expanded = $Template
  foreach ($token in $TokenMap.Keys) {
    # Ordinal .Replace, not -replace, which reads the token as a regex and '$1' in the value as a template.
    $expanded = $expanded.Replace([string]$token, (ConvertTo-XmlEscapedText ([string]$TokenMap[$token])))
  }

  return $expanded
}

function New-TransparentPng {
  param(
    [Parameter(Mandatory)]
    [string]$Path,
    [Parameter(Mandatory)]
    [int]$Width,
    [Parameter(Mandatory)]
    [int]$Height
  )

  Add-Type -AssemblyName System.Drawing
  $bmp = New-Object System.Drawing.Bitmap($Width, $Height)
  $gfx = [System.Drawing.Graphics]::FromImage($bmp)
  try {
    $gfx.Clear([System.Drawing.Color]::Transparent)
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
  } finally {
    $gfx.Dispose()
    $bmp.Dispose()
  }
}

# The version a file states, '' when none, as version_util.sh --file-version reads it; pyproject.toml is this twin's addition.
function Get-VersionFileText([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
  $text = Get-Content -LiteralPath $Path -Raw
  switch -Regex (Split-Path -Leaf $Path) {
    '^CMakeLists\.txt$' {
      if ($text -match '(?is)\bproject\s*\([^)]*?\bVERSION\s+([0-9]+(?:\.[0-9]+)*)') { return $Matches[1] }
      return ''
    }
    '^pubspec\.yaml$' { if ($text -match '(?m)^version:\s*([0-9][0-9.]*)') { return $Matches[1] }; return '' }
    '^(Cargo|pyproject)\.toml$' {
      # [workspace.package] beats [package]; "version.workspace = true" is no version.
      $want = if ($_ -eq 'pyproject.toml') { @('project') } else { @('workspace.package', 'package') }
      $found = @{}
      $section = ''
      foreach ($line in ($text -split '\r?\n')) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') { $section = $Matches[1].Trim(); continue }
        if ($section -in $want -and -not $found.ContainsKey($section) -and $line -match '^\s*version\s*=\s*"([^"]*)"') { $found[$section] = $Matches[1] }
      }
      foreach ($name in $want) { if ($found.ContainsKey($name)) { return $found[$name] } }
      return ''
    }
    default { return "$text".Trim() }
  }
}

function Get-PackageVersion {
  <#
    .SYNOPSIS
      The version to stamp a package with, read from the workspace.
    .DESCRIPTION
      -VersionFile reads that one file as version_util.sh --file-version does (Cargo.toml, CMakeLists.txt, pubspec.yaml
      without its +build, pyproject.toml's [project], else its first version). Without it: VERSION.txt, or version.txt for
      the Rust consumers, else CMakeLists.txt's project() VERSION. None falls back to -Default, or throws with -Required.
    .PARAMETER Components
      Component count, 4 for an AppxManifest, which rejects fewer; extras dropped, missing ones zero-filled.
    .PARAMETER VersionFile
      A path, relative to -WorkspacePath unless rooted.
  #>
  param(
    [Parameter(Mandatory)] [string]$WorkspacePath,
    [string]$Default = '0.0.1.0',
    [int]$Components = 4,
    [string]$VersionFile = '',
    [switch]$Required
  )

  $text = ''
  $read = @()
  if ($VersionFile) {
    $path = Resolve-PathFromRoot -Root $WorkspacePath -Path $VersionFile
    $text = (Get-VersionFileText $path).Trim()
    $read = @($path)
  } else {
    # A CMake project without a version file: CPack stamps project()'s VERSION, so the MSIX takes the same.
    foreach ($name in @('VERSION.txt', 'version.txt', 'CMakeLists.txt')) {
      $candidate = Join-Path $WorkspacePath $name
      $read += $candidate
      if (Test-Path -LiteralPath $candidate -PathType Leaf) {
        $text = (Get-VersionFileText $candidate).Trim()
        if ($text) { break }
      }
    }
  }
  # A leading v, a -rc1 suffix or a newline is common in a version file and illegal in an AppxManifest.
  $digits = [regex]::Match($text, '[0-9]+(\.[0-9]+)*')
  if (-not $digits.Success -and $Required) {
    throw "Get-PackageVersion: no version in $($read -join ', '); -Required refuses the $Default fallback"
  }
  if (-not $digits.Success) { $digits = [regex]::Match($Default, '[0-9]+(\.[0-9]+)*') }
  $parts = @($digits.Value.Split('.'))
  while ($parts.Count -lt $Components) { $parts += '0' }
  return ($parts[0..($Components - 1)] -join '.')
}

# A relative file name has no parent to create.
function New-PackagerParentDirectory {
  param([Parameter(Mandatory)] [string]$Path)
  $parent = Split-Path -Parent $Path
  if ($parent) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
}

function Assert-PackagerInput {
  <#
    .SYNOPSIS
      Fail on the first missing input file, named by its role, before a packager runs.
  #>
  param([Parameter(Mandatory)] [string]$Kind, [Parameter(Mandatory)] [System.Collections.IDictionary]$Inputs)
  foreach ($name in $Inputs.Keys) {
    if (-not (Test-Path -LiteralPath $Inputs[$name] -PathType Leaf)) { throw "$Kind input not found, ${name}: $($Inputs[$name])" }
  }
}

# Runs one packager into a cleared -OutputPath; makeappx and wix can both exit 0 and write nothing.
function Invoke-PackagerTool {
  param(
    [Parameter(Mandatory)] [pscustomobject]$Context,
    [Parameter(Mandatory)] [string]$File,
    [Parameter(Mandatory)] [string[]]$Parameters,
    [Parameter(Mandatory)] [string]$OutputPath,
    [scriptblock]$InvokerScriptBlock
  )

  New-PackagerParentDirectory -Path $OutputPath
  if (Test-Path -LiteralPath $OutputPath) { Remove-Item -LiteralPath $OutputPath -Force }
  if ($InvokerScriptBlock) {
    & $InvokerScriptBlock $File $Parameters | Out-Null
  } else {
    Invoke-BuildExternal -Context $Context -File $File -Parameters $Parameters | Out-Null
  }
  if (-not (Test-Path -LiteralPath $OutputPath)) {
    throw "$([System.IO.Path]::GetFileNameWithoutExtension($File)) reported success but produced no package at $OutputPath"
  }
}

function Assert-MsixSigningReady {
  param([switch]$Sign, [switch]$RequireSignature, [string]$SigningRoot)
  $signing = $Sign -or $RequireSignature
  # Before any work, so a missing parameter cannot leave a packed package silently unsigned.
  if ($signing) {
    if ([string]::IsNullOrWhiteSpace($SigningRoot)) {
      throw '-Sign needs -SigningRoot: the directory holding the signing .pfx, normally the repository root.'
    }
    if (-not (Get-Command -Name 'Invoke-MsixSign' -ErrorAction SilentlyContinue)) {
      throw '-Sign needs WindowsMsix.Signing; import it before calling this.'
    }
  }
  return $signing
}

function Resolve-MsixPackager {
  param([string]$MakeAppxPath, [string]$ManifestTemplatePath)
  $makeappx = Resolve-WindowsSdkToolPath -ToolName 'makeappx.exe' -OverridePath $MakeAppxPath
  if ([string]::IsNullOrWhiteSpace($makeappx)) {
    throw 'makeappx.exe not found. Install the Windows SDK, or pass -MakeAppxPath.'
  }
  if (-not (Test-Path -LiteralPath $ManifestTemplatePath -PathType Leaf)) {
    throw "Manifest template not found: $ManifestTemplatePath"
  }
  return $makeappx
}

function Copy-MsixStageFiles {
  param([string]$StagingDir, [string]$ExePath, [string[]]$ExtraFiles, [string]$ResourcesDir)
  New-Item -ItemType Directory -Path $StagingDir -Force | Out-Null
  if ($ExePath) { Copy-Item -LiteralPath $ExePath -Destination $StagingDir -Force }
  foreach ($file in $ExtraFiles) {
    if ($file -and (Test-Path -LiteralPath $file)) {
      Copy-Item -LiteralPath $file -Destination $StagingDir -Force -Recurse
    }
  }
  if ($ResourcesDir -and (Test-Path -LiteralPath $ResourcesDir)) {
    Copy-Item -Path (Join-Path $ResourcesDir '*') -Destination $StagingDir -Force -Recurse
  }
}

function Resolve-PackageLicense {
  param([Parameter(Mandatory)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Project license not found: $Path" }
  $source = (Resolve-Path -LiteralPath $Path).Path
  if ([string]::IsNullOrWhiteSpace([IO.File]::ReadAllText($source))) { throw "Project license is empty: $Path" }
  return $source
}

# Every package needs the actual project terms, independent of the installer dialog.
function Copy-PackageLicense {
  param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][string]$Destination
  )
  $source = Resolve-PackageLicense -Path $Path
  New-Item -ItemType Directory -Path $Destination -Force | Out-Null
  $target = Join-Path (Resolve-Path -LiteralPath $Destination).Path 'LICENSE'
  Copy-Item -LiteralPath $source -Destination $target -Force -ErrorAction Stop
  return $target
}

# A visible logo is required, since a transparent bitmap silently produces a blank Start-menu icon.
function Test-MsixImageVisible {
  param([Parameter(Mandatory)][System.Drawing.Bitmap]$Image)
  for ($y = 0; $y -lt $Image.Height; $y++) {
    for ($x = 0; $x -lt $Image.Width; $x++) {
      if ($Image.GetPixel($x, $y).A -gt 0) { return $true }
    }
  }
  return $false
}

function Assert-MsixLogoContent {
  param([bool]$IsPng, [bool]$IsVisible, [string]$Path)
  if (-not $IsPng -or -not $IsVisible) { throw "MSIX logo must be a visible PNG: $Path" }
}

function Read-MsixLogo {
  param([string]$Path)
  if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "MSIX logo not found: $Path" }
  Add-Type -AssemblyName System.Drawing
  try { $logo = [System.Drawing.Bitmap]::new((Resolve-Path -LiteralPath $Path).Path) }
  catch { throw "MSIX logo is not a readable image: $Path" }
  try {
    Assert-MsixLogoContent -IsPng ($logo.RawFormat.Guid -eq [System.Drawing.Imaging.ImageFormat]::Png.Guid) -IsVisible (Test-MsixImageVisible -Image $logo) -Path $Path
    return $logo
  } catch {
    $logo.Dispose()
    throw
  }
}

function Write-MsixResizedLogo {
  param([System.Drawing.Bitmap]$Image, [string]$Path, [int]$Width, [int]$Height)
  $output = [System.Drawing.Bitmap]::new($Width, $Height)
  $graphics = $null
  try {
    $graphics = [System.Drawing.Graphics]::FromImage($output)
    $graphics.Clear([System.Drawing.Color]::Transparent)
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $scale = [Math]::Min($Width / [double]$Image.Width, $Height / [double]$Image.Height)
    $drawWidth = [Math]::Max(1, [int][Math]::Round($Image.Width * $scale))
    $drawHeight = [Math]::Max(1, [int][Math]::Round($Image.Height * $scale))
    $left = [int][Math]::Floor(($Width - $drawWidth) / 2)
    $top = [int][Math]::Floor(($Height - $drawHeight) / 2)
    $graphics.DrawImage($Image, [System.Drawing.Rectangle]::new($left, $top, $drawWidth, $drawHeight))
    if (-not (Test-MsixImageVisible -Image $output)) { throw "Resized MSIX logo has no visible pixels: $Path" }
    $output.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
  } finally {
    if ($graphics) { $graphics.Dispose() }
    $output.Dispose()
  }
}

function Write-MsixStageAssets {
  param([string]$StagingDir, [string]$LogoPath, [switch]$GenerateTransparentLogos)
  # All four conventional logo names, always: a missing one fails the install without naming it.
  $assetsDir = Join-Path $StagingDir 'Assets'
  New-Item -ItemType Directory -Path $assetsDir -Force | Out-Null
  $logos = @{ 'StoreLogo.png' = @(50, 50); 'Square44x44Logo.png' = @(44, 44)
              'Square150x150Logo.png' = @(150, 150); 'Wide310x150Logo.png' = @(310, 150) }
  if ($GenerateTransparentLogos) {
    foreach ($name in $logos.Keys) {
      New-TransparentPng -Path (Join-Path $assetsDir $name) -Width $logos[$name][0] -Height $logos[$name][1]
    }
    return
  }
  $logo = Read-MsixLogo -Path $LogoPath
  try {
    foreach ($name in $logos.Keys) {
      Write-MsixResizedLogo -Image $logo -Path (Join-Path $assetsDir $name) -Width $logos[$name][0] -Height $logos[$name][1]
    }
  } finally {
    $logo.Dispose()
  }
}

function Assert-MsixPackageSignature {
  param($Context, [bool]$Signing, [string]$SigningRoot, [string]$OutputPath, [switch]$RequireSignature, [string]$SignerSubject)
  if ($signing) {
    Invoke-MsixSign -Context $Context -WorkspacePath $SigningRoot -MsixOutPath $OutputPath
  }
  if ($RequireSignature) {
    $signer = (Get-AuthenticodeSignature -LiteralPath $OutputPath).SignerCertificate
    if (-not $signer) { throw "$OutputPath is not signed: Invoke-MsixSign found no usable .pfx in $SigningRoot or signtool failed (see the log)" }
    if ($SignerSubject -and $signer.Subject -ne $SignerSubject) { throw "$OutputPath is signed by $($signer.Subject), not $SignerSubject" }
  }
}

function Invoke-MsixPackage {
  <#
    .SYNOPSIS
      Stage, manifest, pack and (optionally) sign one MSIX.
    .DESCRIPTION
      Staging stays with the caller; the output's existence is asserted, since makeappx can report success with no file.
    .PARAMETER TokenMap
      __TOKEN__ -> value for the AppxManifest template; values are XML-escaped.
    .PARAMETER GenerateTransparentLogos
      Write placeholder PNGs instead of copying -LogoPath; a missing logo fails the install without naming it.
    .PARAMETER SigningRoot
      Where -Sign looks for the *.pfx (non-recursive), normally the repository root; required with -Sign.
    .PARAMETER RequireSignature
      Implies -Sign, and throws unless the package comes out signed (by -SignerSubject when given): Invoke-MsixSign only
      warns, and an unsigned MSIX does not install.
  #>
  param(
    [Parameter(Mandatory)] [pscustomobject]$Context,
    [Parameter(Mandatory)] [string]$StagingDir,
    [Parameter(Mandatory)] [string]$ManifestTemplatePath,
    [Parameter(Mandatory)] [hashtable]$TokenMap,
    [Parameter(Mandatory)] [string]$OutputPath,
    [string]$ExePath = '',
    [string[]]$ExtraFiles = @(),
    [string]$ResourcesDir = '',
    [string]$LogoPath = '',
    [switch]$GenerateTransparentLogos,
    [string]$MakeAppxPath = '',
    [switch]$Sign,
    [string]$SigningRoot = '',
    [switch]$RequireSignature,
    [string]$SignerSubject = '',
    # Test seam: this module does not import Invoke-BuildExternal, and real packing needs a Windows SDK.
    [scriptblock]$InvokerScriptBlock
  )

  $signing = Assert-MsixSigningReady -Sign:$Sign -RequireSignature:$RequireSignature -SigningRoot $SigningRoot

  $makeappx = Resolve-MsixPackager -MakeAppxPath $MakeAppxPath -ManifestTemplatePath $ManifestTemplatePath

  Copy-MsixStageFiles -StagingDir $StagingDir -ExePath $ExePath -ExtraFiles $ExtraFiles -ResourcesDir $ResourcesDir

  Write-MsixStageAssets -StagingDir $StagingDir -LogoPath $LogoPath -GenerateTransparentLogos:$GenerateTransparentLogos

  $manifest = Expand-XmlTemplateTokens -Template (Get-Content -LiteralPath $ManifestTemplatePath -Raw) -TokenMap $TokenMap
  Set-Content -Path (Join-Path $StagingDir 'AppxManifest.xml') -Value $manifest -Encoding utf8

  $packArgs = @('pack', '/d', $StagingDir, '/p', $OutputPath, '/o')
  Invoke-PackagerTool -Context $Context -File $makeappx -Parameters $packArgs -OutputPath $OutputPath -InvokerScriptBlock $InvokerScriptBlock

  Assert-MsixPackageSignature -Context $Context -Signing $signing -SigningRoot $SigningRoot -OutputPath $OutputPath -RequireSignature:$RequireSignature -SignerSubject $SignerSubject


  return $OutputPath
}

function Resolve-WixExe {
  <#
    .SYNOPSIS
      wix.exe (WiX v4 or later): -OverridePath, then $env:WIX, then PATH; $null when none has it.
  #>
  param(
    [AllowNull()]
    [string]$OverridePath
  )

  # $env:WIX is where the WiX installer and the image put it; only an explicit path outranks it.
  if ([string]::IsNullOrWhiteSpace($OverridePath) -and -not [string]::IsNullOrWhiteSpace($env:WIX)) {
    $candidate = Join-Path $env:WIX 'wix.exe'
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
  }
  return Resolve-WindowsSdkToolPath -ToolName 'wix.exe' -OverridePath $OverridePath
}

function Get-WixPayloadFile {
  <#
    .SYNOPSIS
      Every file below -Root except -ExeSource, as Invoke-MsiPackage takes its -PayloadFiles.
  #>
  param([Parameter(Mandatory)] [string]$Root, [Parameter(Mandatory)] [string]$ExeSource)
  $base = (Resolve-Path -LiteralPath $Root -ErrorAction Stop).ProviderPath
  $exe = (Resolve-Path -LiteralPath $ExeSource -ErrorAction Stop).ProviderPath
  foreach ($file in Get-ChildItem -LiteralPath $base -Recurse -File) {
    if ($file.FullName -eq $exe) { continue }
    $folder = [IO.Path]::GetRelativePath($base, $file.DirectoryName)
    [pscustomobject]@{ Source = $file.FullName; Subdirectory = $(if ($folder -eq '.') { '' } else { $folder }) }
  }
}

function New-WixPayloadFragment {
  <#
    .SYNOPSIS
      Write a WiX fragment with one component per file, in ComponentGroup PayloadFiles under -DirectoryId.
    .PARAMETER PayloadFiles
      Objects with Source and Subdirectory; an empty Subdirectory installs beside the exe.
  #>
  param(
    [Parameter(Mandatory)] [object[]]$PayloadFiles,
    [Parameter(Mandatory)] [string]$Path,
    [ValidateSet('x64', 'arm64', 'x86')] [string]$Arch = 'x64',
    [string]$DirectoryId = 'APPLICATIONFOLDER'
  )

  $bitness = if ($Arch -eq 'x86') { 'always32' } else { 'always64' }
  $components = for ($i = 0; $i -lt $PayloadFiles.Count; $i++) {
    $src = [System.Security.SecurityElement]::Escape([string]$PayloadFiles[$i].Source)
    $dir = [string]$PayloadFiles[$i].Subdirectory
    $sub = if ($dir) { " Subdirectory='$([System.Security.SecurityElement]::Escape($dir))'" } else { '' }
    "      <Component Id='payload$i' Bitness='$bitness'$sub><File Id='payloadFile$i' Source='$src' KeyPath='yes'/></Component>"
  }
  New-PackagerParentDirectory -Path $Path
  @(
    "<Wix xmlns='http://wixtoolset.org/schemas/v4/wxs'><Fragment>"
    "    <ComponentGroup Id='PayloadFiles' Directory='$DirectoryId'>"
    $components
    '    </ComponentGroup>'
    '</Fragment></Wix>'
  ) | Set-Content -LiteralPath $Path -Encoding utf8
  return $Path
}

# Preprocessor values are separate native argv tokens so spaces in paths cannot be split.
function Get-WixVariableArguments {
  param([hashtable]$Variables)
  $reserved = @('Version', 'ExeSource', 'LicenseRtf', 'ProductName', 'Manufacturer', 'PayloadFiles')
  foreach ($name in $Variables.Keys) {
    if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$' -or $name -in $reserved) {
      throw "Invalid or reserved WiX variable name: $name"
    }
    '-d'
    "{0}={1}" -f $name, $Variables[$name]
  }
}

function New-LicenseRtf {
  <#
    .SYNOPSIS
      Write a UTF-8 licence as RTF, which WiX wants, with the encoder a CPack MSI uses.
  #>
  param([Parameter(Mandatory)] [string]$LicenseFile, [Parameter(Mandatory)] [string]$Destination)
  # A runner that builds in the image hides its own CMake from PATH but keeps it installed.
  $cmake = Get-PreferredToolPath -CommandName 'cmake' -CandidatePaths "$env:ProgramFiles\CMake\bin\cmake.exe" -Required
  $source = (Resolve-Path -LiteralPath $LicenseFile -ErrorAction Stop).ProviderPath
  & $cmake "-DLICENSE_INPUT=$source" "-DLICENSE_OUTPUT=$Destination" -P $script:LicenseRtfScript | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "cmake could not write $source as RTF (exit $LASTEXITCODE)" }
  return $Destination
}

# WiX takes a misspelt fact or value without a word, and a file whose path Windows Installer cannot create.
function Assert-MsiFrameInput {
  param([string]$FrameFile, [hashtable]$Variables, [string]$ProductName, [object[]]$PayloadFiles)
  $sources = @($FrameFile) + @($Variables['Extras'] | Where-Object { $_ })
  $text = ($sources | ForEach-Object { Get-Content -LiteralPath $_ -Raw -ErrorAction Stop }) -join "`n"
  $find = { param($pattern) [regex]::Matches($text, $pattern) | ForEach-Object Value }
  $read = & $find '(?<=\$\(var\.|<\?ifn?def )\w+'
  $defaults = & $find '(?<=<\?ifndef )\w+'
  # A definition that is no default would overwrite what the caller passes.
  $own = & $find '(?<=<\?define )\w+' | Where-Object { $_ -cnotin $defaults }
  $unknown = @($Variables.Keys | Where-Object { $_ -cnotin $read -or $_ -cin $own } | Sort-Object)
  if ($unknown.Count -gt 0) { throw "The MSI frame takes no variable $($unknown -join ', '); docs/msi-packages.md lists its facts" }
  $yesOrNo = & $find '(?<=\$\(var\.)\w+(?=\) = yes\?>)'
  $vague = @($Variables.Keys | Where-Object { $_ -cin $yesOrNo -and "$($Variables[$_])" -cnotin 'yes', 'no' } | Sort-Object)
  if ($vague.Count -gt 0) { throw "The MSI frame takes only yes or no for $($vague -join ', ')" }
  $longest = $PayloadFiles | ForEach-Object { @('C:\Program Files', $ProductName, $_.Subdirectory, (Split-Path $_.Source -Leaf)).Where({ $_ }) -join '\' } |
    Sort-Object Length -Descending | Select-Object -First 1
  if ($longest -and $longest.Length -gt 259) { throw "$longest is $($longest.Length) characters; MSI stops at 259" }
}

function Invoke-MsiPackage {
  <#
    .SYNOPSIS
      Build one MSI with wix build, from the hub's frame or a project's own .wxs; the output's existence is asserted.
    .DESCRIPTION
      The source takes every moving value as a preprocessor variable: Version, ExeSource, ProductName and Manufacturer,
      LicenseRtf when -LicenseFile is given, and PayloadFiles=1 when -PayloadFiles is. See docs/msi-packages.md for the frame's own.
    .PARAMETER WxsFile
      A project's own source; without it, the hub's windows/scripts/wix/product.wxs.
    .PARAMETER LicenseFile
      An .rtf as it is, or any other text, such as LICENSE, turned into RTF.
    .PARAMETER PayloadFiles
      Objects with Source and Subdirectory, written to -FragmentPath by New-WixPayloadFragment.
    .PARAMETER WixVariables
      Additional WiX preprocessor values. Reserved names and malformed identifiers fail before invoking WiX, and so
      does a name or a value the frame does not take. FolderId also names the payload's folder.
  #>
  param(
    [Parameter(Mandatory)] [pscustomobject]$Context,
    [string]$WxsFile = '',
    [string]$LicenseFile = '',
    [Parameter(Mandatory)] [string]$ProductName,
    [Parameter(Mandatory)] [string]$Manufacturer,
    [Parameter(Mandatory)] [string]$ExeSource,
    [Parameter(Mandatory)] [string]$Version,
    [Parameter(Mandatory)] [string]$OutFile,
    [Parameter(Mandatory)] [ValidateSet('x64', 'arm64', 'x86')] [string]$Arch,
    [object[]]$PayloadFiles = @(),
    [string]$FragmentPath = '',
    [string[]]$Extensions = @('WixToolset.UI.wixext'),
    [string]$WixPath = '',
    [hashtable]$WixVariables = @{},
    # Test seam, as in Invoke-MsixPackage: real builds need WiX.
    [scriptblock]$InvokerScriptBlock
  )

  $wixArgs = @('build', '-arch', $Arch)
  if (-not $WxsFile) {
    $WxsFile = $script:MsiFrame
    Assert-MsiFrameInput -FrameFile $WxsFile -Variables $WixVariables -ProductName $ProductName -PayloadFiles $PayloadFiles
    # The debug database names the build machine's folders and must not land beside the package.
    $wixArgs += @('-pdbtype', 'none')
  }
  $inputs = [ordered]@{ 'the .wxs' = $WxsFile; 'the exe' = $ExeSource }
  if ($LicenseFile) { $inputs['the license'] = $LicenseFile }
  Assert-PackagerInput -Kind 'MSI' -Inputs $inputs
  if ($PayloadFiles.Count -gt 0 -and [string]::IsNullOrWhiteSpace($FragmentPath)) {
    throw '-PayloadFiles needs -FragmentPath: where to write the generated component fragment.'
  }
  $wix = Resolve-WixExe -OverridePath $WixPath
  if (-not $wix) {
    throw "wix.exe (WiX v4 or later) not found under `$env:WIX ('$env:WIX') or on PATH; the Windows image has it, and Install-Wix.ps1 brings it to a host."
  }

  foreach ($ext in $Extensions) { $wixArgs += @('-ext', $ext) }
  $wixArgs += @(Get-WixVariableArguments -Variables $WixVariables)
  $wixArgs += @(
    '-d', "Version=$Version", '-d', "ExeSource=$ExeSource",
    '-d', "ProductName=$ProductName", '-d', "Manufacturer=$Manufacturer", '-out', $OutFile, $WxsFile)
  $scratch = ''
  try {
    if ($LicenseFile) {
      if ([IO.Path]::GetExtension($LicenseFile) -ine '.rtf') {
        $scratch = New-TemporaryDirectory -Prefix 'msi-license-'
        $LicenseFile = New-LicenseRtf -LicenseFile $LicenseFile -Destination (Join-Path $scratch 'License.rtf')
      }
      $wixArgs += @('-d', "LicenseRtf=$LicenseFile")
    }
    if ($PayloadFiles.Count -gt 0) {
      $folder = if ($WixVariables['FolderId']) { @{ DirectoryId = $WixVariables['FolderId'] } } else { @{} }
      $wixArgs += @('-d', 'PayloadFiles=1', (New-WixPayloadFragment -PayloadFiles $PayloadFiles -Path $FragmentPath -Arch $Arch @folder))
    }
    Invoke-PackagerTool -Context $Context -File $wix -Parameters $wixArgs -OutputPath $OutFile -InvokerScriptBlock $InvokerScriptBlock
  } finally {
    if ($scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue }
  }
  return $OutFile
}

# Approved-verb wrappers to improve discoverability while preserving existing function names.
function Get-WindowsSdkToolPath { param($ToolName,$OverridePath) return Resolve-WindowsSdkToolPath -ToolName $ToolName -OverridePath $OverridePath }

function ConvertTo-XmlSafeText { param($Text) return ConvertTo-XmlEscapedText -Value $Text }

function New-TransparentImage { param($Path,$Width,$Height) return New-TransparentPng -Path $Path -Width $Width -Height $Height }

Export-ModuleMember -Function Resolve-WindowsSdkToolPath, Invoke-SdkTool, Expand-XmlTemplateTokens, New-TransparentPng, Get-WindowsSdkToolPath, ConvertTo-XmlSafeText, New-TransparentImage, Get-PackageVersion, Invoke-MsixPackage, Resolve-WixExe, Get-WixPayloadFile, New-WixPayloadFragment, New-LicenseRtf, Invoke-MsiPackage, Resolve-PackageLicense, Copy-PackageLicense, Write-MsixStageAssets, Read-MsixLogo, Invoke-PackagerTool, Assert-PackagerInput, New-PackagerParentDirectory
