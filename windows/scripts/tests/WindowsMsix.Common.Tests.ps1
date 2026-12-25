#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# Staging and tool wiring are tested here; this suite does not build or install a real MSI or MSIX.

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.TextFixtures.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'WindowsMsixLicenseFixture.psm1') -DisableNameChecking -ErrorAction Stop
function script:Assert-MsixRenderedImage {
  param([string]$Path, [int]$Width, [int]$Height)
  $image = [System.Drawing.Bitmap]::new($Path)
  try {
    $image.Width | Should -Be $Width
    $image.Height | Should -Be $Height
    $center = $image.GetPixel([int]($Width / 2), [int]($Height / 2))
    $center.A | Should -BeGreaterThan 0
    $center.R | Should -BeGreaterThan 200
    $image.GetPixel(0, 0).A | Should -Be 0
  } finally { $image.Dispose() }
}


Describe 'WindowsMsix.Common' {
  BeforeAll {
    $modulePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsMsix.Common.psm1'
    Import-Module $modulePath -Force

    $script:tmp = New-TestDir -Prefix 'msix-common-'

    # Neither PATH nor any candidate directory has the tool; Test-Path too, or a host install answers.
    function Set-MsixToolAbsentMock {
      Mock -ModuleName WindowsMsix.Common -CommandName Get-Command { return $null }
      Mock -ModuleName WindowsMsix.Common -CommandName Test-Path { return $false }
    }
  }

  AfterAll {
    Remove-TestDir -Path $script:tmp
  }
  Context 'Copy-PackageLicense' {
    It 'copies the complete licence and refuses missing or empty terms' {
      Invoke-InTestDir -Body { param($ws) Assert-TestPackageLicense -Root $ws }
    }
  }

  Context 'Expand-XmlTemplateTokens' {
    It 'XML-escapes the substituted value' {
      Expand-XmlTemplateTokens -Template '<root>__TOKEN__</root>' -TokenMap @{ '__TOKEN__' = 'A & B <C>' } |
        Should -Be '<root>A &amp; B &lt;C&gt;</root>'
    }
  }

  Context 'Resolve-WindowsSdkToolPath' {
    It 'returns $null when the tool is on neither PATH nor any SDK candidate directory' {
      Set-MsixToolAbsentMock

      Resolve-WindowsSdkToolPath -ToolName 'nonexistent.exe' -OverridePath $null | Should -BeNullOrEmpty
    }

    It 'throws when an explicit override path does not exist' {
      Mock -ModuleName WindowsMsix.Common -CommandName Test-Path { return $false }

      Assert-Throws -MessagePattern 'does not exist' -Body {
        Resolve-WindowsSdkToolPath -ToolName 'signtool.exe' -OverridePath 'C:\does\not\exist.exe'
      }
    }
  }

  Context 'Invoke-SdkTool' {
    It 'returns what the tool prints, and throws when it fails or is missing' {
      $pwsh = (Get-Process -Id $PID).Path
      Invoke-SdkTool $pwsh @('-NoProfile', '-Command', '"packed"; exit 0') | Should -Be 'packed'
      Assert-Throws -MessagePattern '-NoProfile failed \(exit 3\)$' -Body { Invoke-SdkTool $pwsh @('-NoProfile', '-Command', 'exit 3') }
      Mock -ModuleName WindowsMsix.Common -CommandName Resolve-WindowsSdkToolPath { }
      Assert-Throws -MessagePattern '^makeappx\.exe not found' -Body { Invoke-SdkTool 'makeappx.exe' @('pack') }
    }
  }

  Context 'New-TransparentPng' {
    It 'writes a non-empty PNG file' {
      $out = Join-Path $script:tmp 't.png'
      New-TransparentPng -Path $out -Width 16 -Height 16

      Test-Path $out | Should -BeTrue
      (Get-Item -LiteralPath $out).Length | Should -BeGreaterThan 0
    }
  }

  Context 'Get-PackageVersion' {
    BeforeAll {
      function Write-TestCargoManifest([string]$Workspace, [string]$VersionLine) {
        Write-TestFileTree -Root $Workspace -Files @{ 'Cargo.toml' = (ConvertTo-TestFileText -Line @('[package]', $VersionLine)) }
      }
    }

    It '<Title>' -ForEach @(
      @{ Title = 'pads a short version to the four components an AppxManifest needs'; File = 'version.txt'; Text = "1.2$([Environment]::NewLine)"; Want = '1.2.0.0' }
      @{ Title = 'takes the digits out of a decorated version, and drops extra components'; File = 'VERSION.txt'; Text = "v3.4.5.6.7-rc1`n$([Environment]::NewLine)"; Want = '3.4.5.6' }
    ) {
      Invoke-InTestDir -Files @{ $File = $Text } -Body { param($ws)
        Get-PackageVersion -WorkspacePath $ws | Should -Be $Want
      }
    }

    It 'takes CMakeLists.txt project() VERSION when there is no version file, as CPack does' {
      $cmake = @('cmake_minimum_required(VERSION 3.25)', 'project(', '  Demo', '  VERSION 0.0.2', '  LANGUAGES CXX)')
      Invoke-InTestDir -Files @{ 'CMakeLists.txt' = (ConvertTo-TestFileText -Line $cmake) } -Body { param($ws)
        Get-PackageVersion -WorkspacePath $ws -Default '0.0.1.0' | Should -Be '0.0.2.0'
      }
    }

    It 'lets a version file win over CMakeLists.txt' {
      Invoke-InTestLineDir -LineFiles @{ 'CMakeLists.txt' = @('project(Demo VERSION 9.9.9)'); 'VERSION.txt' = @('1.5.1') } -Body { param($ws)
        Get-PackageVersion -WorkspacePath $ws | Should -Be '1.5.1.0'
      }
    }

    It 'falls back to the default when there is no version file' {
      Invoke-InTestDir { param($ws)
        Get-PackageVersion -WorkspacePath $ws -Default '0.0.1.0' | Should -Be '0.0.1.0'
      }
    }

    It 'reads -VersionFile as version_util.sh --file-version does, pyproject.toml too' {
      Invoke-InTestDir -Body { param($ws)
        Set-Content -LiteralPath (Join-Path $ws 'Cargo.toml') -Encoding utf8 -Value @(
          '[package]', 'name = "x"', 'version = "2.3.4-rc1"', '[dependencies]', 'serde = { version = "1" }', '[workspace.package]', 'version = "5.6.7"')
        Set-Content -LiteralPath (Join-Path $ws 'pubspec.yaml') -Encoding utf8 -Value @('name: app', 'version: 2.0.0+2')
        Set-Content -LiteralPath (Join-Path $ws 'pyproject.toml') -Encoding utf8 -Value @(
          '[tool.other]', 'version = "9.9"', '[project]', 'name = "p"', 'version = "0.10.1"')
        Get-PackageVersion -WorkspacePath $ws -VersionFile 'Cargo.toml' -Required | Should -Be '5.6.7.0'
        Get-PackageVersion -WorkspacePath $ws -VersionFile 'pubspec.yaml' -Components 3 -Required | Should -Be '2.0.0'
        Get-PackageVersion -WorkspacePath $ws -VersionFile (Join-Path $ws 'pyproject.toml') | Should -Be '0.10.1.0'
        Write-TestCargoManifest $ws 'version = "2.3.4-rc1"'
        Get-PackageVersion -WorkspacePath $ws -VersionFile 'Cargo.toml' | Should -Be '2.3.4.0'
      }
    }

    It 'throws with -Required instead of falling back to the default' {
      Invoke-InTestDir { param($ws)
        Assert-Throws -MessagePattern 'no version in.*VERSION\.txt.*refuses the 0\.0\.1\.0 fallback' -Body {
          Get-PackageVersion -WorkspacePath $ws -Required
        }
        Assert-Throws -MessagePattern 'no version in.*pubspec\.yaml' -Body {
          Get-PackageVersion -WorkspacePath $ws -VersionFile 'pubspec.yaml' -Required
        }
        Write-TestCargoManifest $ws 'version.workspace = true'
        Assert-Throws -MessagePattern 'no version in.*Cargo\.toml' -Body {
          Get-PackageVersion -WorkspacePath $ws -VersionFile 'Cargo.toml' -Required
        }
        Get-PackageVersion -WorkspacePath $ws -VersionFile 'Cargo.toml' | Should -Be '0.0.1.0'
      }
    }
  }

  Context 'Invoke-MsixPackage' {
    BeforeAll {
      # Provides Invoke-MsixSign, which -Sign checks for; the -Sign cases mock it.
      Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsMsix.Signing.psm1') `
        -Force -DisableNameChecking
      # makeappx is absent on CI runners, so this stub creates the file it would.
      $script:fakeMakeappx = {
        param([string]$File, [string[]]$Parameters)
        Set-Content -LiteralPath $Parameters[$Parameters.IndexOf('/p') + 1] -Value 'msix' -Encoding utf8
      }
      # The smallest template, for the cases that never read the manifest back.
      $script:bareTemplate = Join-Path $script:tmp 'bare.template.xml'
      Set-Content -LiteralPath $script:bareTemplate -Value '<Package/>' -Encoding utf8

      # The cases share an empty token map and, unless they name one, the bare template.
      function Invoke-BareMsixPackage([string]$StagingDir, [string]$OutputPath, [hashtable]$With, [string]$Template = $script:bareTemplate) {
        Invoke-MsixPackage -Context ([pscustomobject]@{}) -StagingDir $StagingDir -ManifestTemplatePath $Template -OutputPath $OutputPath -TokenMap @{} @With
      }
    }

    BeforeEach {
      Mock -ModuleName WindowsMsix.Common -CommandName Resolve-WindowsSdkToolPath { 'C:\fake\makeappx.exe' }
    }

    It 'writes all four logo assets and an escaped manifest, then packs' {
      $ws = (New-Item -ItemType Directory -Path (Join-Path $script:tmp 'pkg') -Force).FullName
      $staging = Join-Path $ws 'staging'
      $template = Join-Path $ws 'AppxManifest.template.xml'
      Set-Content -LiteralPath $template -Encoding utf8 `
        -Value '<Package><Name>__PACKAGE_NAME__</Name><Desc>__DESCRIPTION__</Desc></Package>'
      $out = Join-Path $ws 'out\app_1.0.0.0_x64.msix'

      Invoke-MsixPackage -Context ([pscustomobject]@{}) -StagingDir $staging `
        -ManifestTemplatePath $template -OutputPath $out `
        -TokenMap @{ '__PACKAGE_NAME__' = 'App'; '__DESCRIPTION__' = 'A & B' } `
        -GenerateTransparentLogos -InvokerScriptBlock $script:fakeMakeappx | Out-Null

      foreach ($asset in @('StoreLogo.png', 'Square44x44Logo.png',
                           'Square150x150Logo.png', 'Wide310x150Logo.png')) {
        Test-Path (Join-Path $staging "Assets\$asset") | Should -BeTrue -Because "a package missing $asset fails to install with an error that names none of them"
      }
      (Get-Content -LiteralPath (Join-Path $staging 'AppxManifest.xml') -Raw) |
        Should -BeLike '*A &amp; B*'
      Test-Path $out | Should -BeTrue
    }

    It 'resizes a visible project logo to every required size without stretching it' {
      $ws = Join-Path $script:tmp 'real-logos'
      New-Item -ItemType Directory -Path $ws -Force | Out-Null
      $logoPath = Join-Path $ws 'logo.png'
      Copy-Item -LiteralPath (Join-Path (Get-RepoRoot) 'images/logo.png') -Destination $logoPath
      $staging = Join-Path $ws 'staging'
      Invoke-BareMsixPackage $staging (Join-Path $ws 'app.msix') @{ LogoPath = $logoPath; InvokerScriptBlock = $script:fakeMakeappx } | Out-Null
      $cases = @('StoreLogo.png 50 50', 'Square44x44Logo.png 44 44',
        'Square150x150Logo.png 150 150', 'Wide310x150Logo.png 310 150')
      foreach ($case in $cases) {
        $parts = $case -split ' '
        Assert-MsixRenderedImage -Path (Join-Path $staging "Assets\$($parts[0])") -Width $parts[1] -Height $parts[2]
      }
    }

    It 'rejects missing, malformed, non-PNG and fully transparent project logos' {
      $ws = Join-Path $script:tmp 'bad-logos'
      New-Item -ItemType Directory -Path $ws -Force | Out-Null
      $packageArguments = @{ Context = [pscustomobject]@{}; StagingDir = (Join-Path $ws 'stage');
        ManifestTemplatePath = $script:bareTemplate; OutputPath = (Join-Path $ws 'out.msix');
        TokenMap = @{}; InvokerScriptBlock = $script:fakeMakeappx }
      Assert-Throws -MessagePattern 'logo not found' -Body { Invoke-MsixPackage @packageArguments -LogoPath (Join-Path $ws 'missing.png') }
      $bad = Join-Path $ws 'bad.png'
      [IO.File]::WriteAllText($bad, 'not an image')
      Assert-Throws -MessagePattern 'not a readable image' -Body { Invoke-MsixPackage @packageArguments -LogoPath $bad }
      $transparent = Join-Path $ws 'transparent.png'
      New-TransparentPng -Path $transparent -Width 8 -Height 8
      Assert-Throws -MessagePattern 'visible PNG' -Body { Invoke-MsixPackage @packageArguments -LogoPath $transparent }
      $jpeg = Join-Path $ws 'logo.jpg'
      $image = [System.Drawing.Bitmap]::new(8, 8)
      try { $image.Save($jpeg, [System.Drawing.Imaging.ImageFormat]::Jpeg) } finally { $image.Dispose() }
      Assert-Throws -MessagePattern 'visible PNG' -Body { Invoke-MsixPackage @packageArguments -LogoPath $jpeg }
      Test-Path -LiteralPath $packageArguments.OutputPath | Should -BeFalse
    }

    It 'throws when makeappx reports success and produces nothing' {
      # Without this check the lane goes green and the artifact upload finds no file.
      $ws = Join-Path $script:tmp 'pkg2'

      Assert-Throws -MessagePattern 'produced no package' -Body {
        Invoke-BareMsixPackage (Join-Path $ws 'staging') (Join-Path $ws 'out\nothing.msix') @{ GenerateTransparentLogos = $true; InvokerScriptBlock = { } }
      }
    }

    # The certificate lives at the repository root, which only the caller knows.
    It 'refuses -Sign without -SigningRoot before it stages anything' {
      # Before the template is read, whose absence would otherwise be the error.
      $staging = Join-Path $script:tmp 'unrooted\staging'

      Assert-Throws -MessagePattern '-SigningRoot' -Body {
        Invoke-BareMsixPackage $staging (Join-Path $script:tmp 'unrooted\app.msix') @{ Sign = $true; InvokerScriptBlock = $script:fakeMakeappx } `
          -Template (Join-Path $script:tmp 'no-such-template.xml')
      }
      Test-Path -LiteralPath $staging | Should -BeFalse -Because 'the check runs before any work'
    }

    It 'hands -SigningRoot to Invoke-MsixSign, not the staging directory''s parent' {
      Mock -ModuleName WindowsMsix.Common -CommandName Invoke-MsixSign { }
      $build = Join-Path $script:tmp 'rooted\build'
      $root = Join-Path $script:tmp 'rooted\repo'

      Invoke-BareMsixPackage (Join-Path $build 'msix\staging') (Join-Path $build 'app.msix') @{
        GenerateTransparentLogos = $true; Sign = $true; SigningRoot = $root; InvokerScriptBlock = $script:fakeMakeappx } | Out-Null

      Should -Invoke -ModuleName WindowsMsix.Common -CommandName Invoke-MsixSign -Times 1 -Exactly `
        -ParameterFilter { $WorkspacePath -eq $root }
    }

    It 'with -RequireSignature signs and throws on a package that came out unsigned or signed by another subject' {
      Mock -ModuleName WindowsMsix.Common -CommandName Invoke-MsixSign { }
      $build = Join-Path $script:tmp 'required\build'
      $package = @{ Context = ([pscustomobject]@{}); StagingDir = (Join-Path $build 'staging'); ManifestTemplatePath = $script:bareTemplate
        OutputPath = (Join-Path $build 'app.msix'); TokenMap = @{}; GenerateTransparentLogos = $true; SigningRoot = $build
        InvokerScriptBlock = $script:fakeMakeappx; RequireSignature = $true; SignerSubject = 'CN=Pub' }
      Mock -ModuleName WindowsMsix.Common -CommandName Get-AuthenticodeSignature { [pscustomobject]@{ SignerCertificate = $null } }
      Assert-Throws -MessagePattern 'app\.msix is not signed' -Body { Invoke-MsixPackage @package }
      Should -Invoke -ModuleName WindowsMsix.Common -CommandName Invoke-MsixSign -Times 1 -Exactly
      Mock -ModuleName WindowsMsix.Common -CommandName Get-AuthenticodeSignature { [pscustomobject]@{ SignerCertificate = [pscustomobject]@{ Subject = 'CN=Other' } } }
      Assert-Throws -MessagePattern 'signed by CN=Other, not CN=Pub' -Body { Invoke-MsixPackage @package }
      Mock -ModuleName WindowsMsix.Common -CommandName Get-AuthenticodeSignature { [pscustomobject]@{ SignerCertificate = [pscustomobject]@{ Subject = 'CN=Pub' } } }
      Invoke-MsixPackage @package | Should -Be $package.OutputPath
      $package.Remove('SigningRoot')
      Assert-Throws -MessagePattern '-SigningRoot' -Body { Invoke-MsixPackage @package }
    }
  }

  Context 'Invoke-MsiPackage' {
    BeforeAll {
      $script:msiIn = Join-Path $script:tmp 'msi-in'
      Write-TestFileTree -Root $script:msiIn -Files @{ 'main.wxs' = ''; 'License.rtf' = ''; 'app.exe' = ''; 'wix.exe' = '' }
      # Records the argv and writes the -out file, as wix build does.
      $script:fakeWix = {
        param($exe, $argv)
        $script:wixCall = @{ Exe = $exe; Argv = $argv }
        $out = $argv[[array]::IndexOf($argv, '-out') + 1]
        Set-Content -LiteralPath $out -Value 'msi'
      }
      $script:msiArgs = @{
        Context = [pscustomobject]@{}; WxsFile = (Join-Path $script:msiIn 'main.wxs')
        LicenseFile = (Join-Path $script:msiIn 'License.rtf'); ExeSource = (Join-Path $script:msiIn 'app.exe')
        ProductName = 'App & Co'; Manufacturer = 'Kataglyphis'; Version = '1.2.3'; Arch = 'arm64'
        WixPath = (Join-Path $script:msiIn 'wix.exe'); InvokerScriptBlock = $script:fakeWix
      }

      # $With replaces or adds to the shared arguments; -BeforeWix also proves the tool never ran.
      function Assert-MsiPackageThrows([string]$Pattern, [string]$OutName, [hashtable]$With, [switch]$BeforeWix) {
        $arguments = Join-MsiArgument $With
        $script:wixCall = $null
        Assert-Throws -MessagePattern $Pattern -Body { Invoke-MsiPackage @arguments -OutFile (Join-Path $script:tmp "msi-out\$OutName") }
        if ($BeforeWix) { $script:wixCall | Should -BeNullOrEmpty }
      }

      function Join-MsiArgument([hashtable]$With) {
        $arguments = $script:msiArgs.Clone()
        foreach ($key in $With.Keys) { $arguments[$key] = $With[$key] }
        return $arguments
      }

      # What wix is given for one build with $With.
      function Get-WixArgument([hashtable]$With = @{}) {
        $arguments = Join-MsiArgument $With
        Invoke-MsiPackage @arguments -OutFile (Join-Path $script:tmp 'msi-out\build.msi') | Out-Null
        return $script:wixCall.Argv
      }

      # The fragment that one build writes for its payload and hands to wix last.
      function Get-PayloadFragment([object[]]$Files, [hashtable]$Facts = @{}) {
        $frag = Join-Path $script:tmp 'msi-frag\payload.wxs'
        (Get-WixArgument @{ PayloadFiles = $Files; FragmentPath = $frag; WixVariables = $Facts })[-1] | Should -Be $frag
        return Get-Content -LiteralPath $frag -Raw
      }
    }

    It 'hands every moving value to the .wxs as a preprocessor variable' {
      $out = Join-Path $script:tmp 'msi-out\app-1.2.3-arm64.msi'
      Invoke-MsiPackage @script:msiArgs -OutFile $out | Should -Be $out
      $argv = $script:wixCall.Argv -join ' '
      $argv | Should -BeLike 'build -arch arm64 -ext WixToolset.UI.wixext *'
      foreach ($d in 'Version=1.2.3', 'ProductName=App & Co', 'Manufacturer=Kataglyphis') {
        $script:wixCall.Argv | Should -Contain $d
      }
      $argv | Should -Not -BeLike '*PayloadFiles=1*' -Because 'no payload list means no fragment for main.wxs to include'
    }

    It 'passes additional WiX variables as distinct argv tokens and preserves spaces' {
      $icon = Join-Path $script:tmp 'icon dir\project icon.ico'
      Invoke-MsiPackage @script:msiArgs -OutFile (Join-Path $script:tmp 'msi-out\extra.msi') `
        -WixVariables @{ IconSource = $icon } | Out-Null
      $idx = [array]::IndexOf($script:wixCall.Argv, "IconSource=$icon")
      $idx | Should -BeGreaterThan 0
      $script:wixCall.Argv[$idx - 1] | Should -Be '-d'
    }

    It 'rejects invalid and reserved WiX variables before invoking the tool' {
      foreach ($name in 'Version', 'ExeSource', 'PayloadFiles', 'bad-name', 'x y') {
        Assert-MsiPackageThrows 'Invalid or reserved WiX variable name' 'invalid.msi' @{ WixVariables = @{ $name = 'x' } } -BeforeWix
      }
    }

    It 'writes one component per payload file, a Subdirectory only where one is given' {
      $xml = Get-PayloadFragment @(
        [pscustomobject]@{ Source = 'C:\p\a&b.dll'; Subdirectory = '' }
        [pscustomobject]@{ Source = 'C:\p\lib\c.dll'; Subdirectory = 'lib' }
      )
      $xml | Should -BeLike "*Id='payload0' Bitness='always64'><File Id='payloadFile0' Source='C:\p\a&amp;b.dll'*"
      $xml | Should -BeLike "*Id='payload1' Bitness='always64' Subdirectory='lib'>*"
    }

    It 'throws when wix build reports success and writes nothing' {
      Assert-MsiPackageThrows 'wix reported success but produced no package' 'none.msi' @{ InvokerScriptBlock = { } }
    }

    It 'names the missing input before it runs anything' {
      Assert-MsiPackageThrows 'the license' 'x.msi' @{ LicenseFile = 'C:\no\License.rtf' } -BeforeWix
    }

    It 'refuses a payload list without a fragment path' {
      Assert-MsiPackageThrows '-FragmentPath' 'y.msi' @{ PayloadFiles = @([pscustomobject]@{ Source = 'a'; Subdirectory = '' }) }
    }

    It 'builds from the hub''s own frame unless the project names a source' {
      $argv = Get-WixArgument @{ WxsFile = ''; WixVariables = @{ UpgradeCode = 'u' } }
      (Resolve-Path -LiteralPath @($argv -like '*.wxs')).Path | Should -Be (Join-Path (Split-Path $PSScriptRoot -Parent) 'wix\product.wxs')
      $argv -join ' ' | Should -BeLike '* -pdbtype none *'
      Get-WixArgument | Should -Not -Contain '-pdbtype' -Because 'a project with its own source keeps what it had'
    }

    It 'replaces an installed build for all users, also one of its own version, but no newer one' {
      $package = ([xml](Get-RepoText 'windows/scripts/wix/product.wxs')).Wix.Package
      "$($package.UpgradeCode) $($package.Scope) $($package.MajorUpgrade.AllowSameVersionUpgrades)" | Should -Be '$(var.UpgradeCode) perMachine yes'
      $package.MajorUpgrade.HasAttribute('AllowDowngrades') | Should -BeFalse
    }

    It 'shows one icon on the shortcut and in Apps & features, and goes from the welcome page to the features' {
      $package = ([xml](Get-RepoText 'windows/scripts/wix/product.wxs')).Wix.Package
      $package.Component.Shortcut.Icon.Id | Should -Be 'Product.ico'
      @($package.Property | Where-Object Id -CEQ 'ARPPRODUCTICON').Value | Should -Be 'Product.ico', 'AppIcon.exe'
      @($package.UI.Publish | ForEach-Object { "$($_.Dialog) $($_.Control) $($_.Value)" }) | Should -Be 'WelcomeDlg Next CustomizeDlg', 'CustomizeDlg Back WelcomeDlg'
    }

    It 'reads the facts that docs/msi-packages.md lists, with the defaults it names' {
      $frame = Get-RepoText 'windows/scripts/wix/product.wxs'
      $own = 'Version', 'ExeSource', 'LicenseRtf', 'ProductName', 'Manufacturer', 'PayloadFiles', 'Slot', 'IgnoreLanguage'
      $facts = [regex]::Matches($frame, '(?<=\$\(var\.|<\?ifn?def )\w+') | ForEach-Object Value | Where-Object { $_ -cnotin $own } | Sort-Object -Unique
      $listed = foreach ($row in [regex]::Matches((Get-RepoText 'docs/msi-packages.md'), '(?m)^\| (`\w+`(?:, `\w+`)*) \| ([^|]*)\| [^|]*\|')) {
        $names, $defaults = $row.Groups[1, 2] | ForEach-Object { , @([regex]::Matches($_.Value, '(?<=`)\w+(?=`)') | ForEach-Object Value) }
        $names
        if ($defaults.Count -ne $names.Count) { continue }
        foreach ($i in 0..($names.Count - 1)) { $frame | Should -BeLike "*<[?]define $($names[$i]) = $($defaults[$i])[?]>*" }
      }
      ($listed | Sort-Object -Unique) -join ' ' | Should -Be ($facts -join ' ')
    }

    It 'refuses a fact that neither the frame nor the product''s extras read' {
      $extras = Join-Path $script:msiIn 'extras.wxi'
      Set-Content -LiteralPath $extras -Value '<Include><?ifdef PageName?>$(var.PageUrl)<?endif?></Include>'
      $pages = @{ PageName = 'n'; PageUrl = 'u' }
      Assert-MsiPackageThrows 'takes no variable shortcutArguments;' 'case.msi' @{ WxsFile = ''; WixVariables = @{ shortcutArguments = 'gui' } } -BeforeWix
      Assert-MsiPackageThrows 'takes no variable PageName, PageUrl;' 'none.msi' @{ WxsFile = ''; WixVariables = $pages } -BeforeWix
      Get-WixArgument @{ WixVariables = $pages } | Should -Contain 'PageUrl=u' -Because 'a project''s own source may read any name'
      $argv = Get-WixArgument @{ WxsFile = ''; WixVariables = $pages + @{ Extras = $extras; ShortcutArguments = 'gui' } }
      foreach ($d in "Extras=$extras", 'PageUrl=u', 'ShortcutArguments=gui') { $argv | Should -Contain $d }
    }

    It 'refuses a name the frame sets itself, and any word but yes and no where it asks for one of them' {
      Assert-MsiPackageThrows 'takes no variable IgnoreLanguage, Slot;' 'own.msi' @{ WxsFile = ''; WixVariables = @{ IgnoreLanguage = 'no'; Slot = 'exe' } } -BeforeWix
      foreach ($word in 'Yes', $true, 1, '') {
        Assert-MsiPackageThrows 'takes only yes or no for Dialogs, PathEntry$' 'word.msi' @{ WxsFile = ''; WixVariables = @{ Dialogs = $word; PathEntry = $word } } -BeforeWix
      }
      $argv = Get-WixArgument @{ WxsFile = ''; WixVariables = @{ Dialogs = 'no'; PathEntry = 'yes' } }
      $argv | Should -Contain 'Dialogs=no'
      $argv | Should -Contain 'PathEntry=yes'
    }

    It 'refuses a file that Windows Installer could not create below Program Files' {
      $root = 'C:\Program Files\App & Co\lib\'
      foreach ($length in 259, 260) {
        $name = ('n' * ($length - $root.Length - 4)) + '.dll'
        $payload = @([pscustomobject]@{ Source = 'C:\p\a.dll'; Subdirectory = '' }, [pscustomobject]@{ Source = "C:\p\$name"; Subdirectory = 'lib' })
        $with = @{ WxsFile = ''; PayloadFiles = $payload; FragmentPath = (Join-Path $script:tmp 'msi-frag\long.wxs'); InvokerScriptBlock = { throw 'wix ran' } }
        Assert-MsiPackageThrows $(if ($length -eq 259) { 'wix ran' } else { 'is 260 characters; MSI stops at 259' }) 'long.msi' $with
      }
    }

    It 'installs the payload into the folder the product names' {
      $file = [pscustomobject]@{ Source = 'C:\p\a.dll'; Subdirectory = '' }
      Get-PayloadFragment $file | Should -BeLike "*<ComponentGroup Id='PayloadFiles' Directory='APPLICATIONFOLDER'>*"
      Get-PayloadFragment $file @{ FolderId = 'INSTALLFOLDER' } | Should -BeLike "*<ComponentGroup Id='PayloadFiles' Directory='INSTALLFOLDER'>*"
    }

    It 'turns a plain LICENSE into RTF for the build alone, and takes an .rtf as it is' {
      Mock -ModuleName WindowsMsix.Common -CommandName New-LicenseRtf { Set-Content -LiteralPath $Destination -Value "rtf of $(Split-Path $LicenseFile -Leaf)"; $Destination }
      $plain = Join-Path $script:msiIn 'LICENSE'
      Set-Content -LiteralPath $plain -Value 'MIT License'
      $state = @{ Rtf = ''; Text = '' }
      foreach ($fails in $false, $true) {
        $readRtf = {
          param($exe, $argv)
          $state.Rtf = @($argv -like 'LicenseRtf=*')[0].Substring(11)
          $state.Text = Get-Content -LiteralPath $state.Rtf
          if ($fails) { throw 'wix failed' }
          Set-Content -LiteralPath $argv[[array]::IndexOf($argv, '-out') + 1] -Value 'msi'
        }.GetNewClosure()
        try { $null = Get-WixArgument @{ LicenseFile = $plain; InvokerScriptBlock = $readRtf } } catch { $_.Exception.Message | Should -Be 'wix failed' }
        $state.Text | Should -Be 'rtf of LICENSE'
        Split-Path $state.Rtf -Parent | Should -Not -Exist
      }
      Get-WixArgument | Should -Contain "LicenseRtf=$($script:msiArgs.LicenseFile)"
      (Get-WixArgument @{ LicenseFile = '' }) -join ' ' | Should -Not -BeLike '*LicenseRtf*'
      Should -Invoke -CommandName New-LicenseRtf -ModuleName WindowsMsix.Common -Exactly -Times 2 -Scope It
    }
  }

  Context 'Get-WixPayloadFile' {
    It 'lists every file with its folder, except the exe however its path is written' {
      $root = Join-Path $script:tmp 'payload files'
      Write-TestFileTree -Root $root -Files @{ 'App.exe' = ''; 'LICENSE' = ''; 'lib/plugins/App.exe' = ''; 'lib/a.dll' = '' }
      Push-Location -LiteralPath $script:tmp
      try { $files = @(Get-WixPayloadFile -Root 'payload files' -ExeSource '.\payload files\app.exe') } finally { Pop-Location }
      ($files | Sort-Object Source | ForEach-Object { "$($_.Subdirectory)>$([IO.Path]::GetRelativePath($root, $_.Source))" }) -join ' ' |
        Should -Be 'lib>lib\a.dll lib\plugins>lib\plugins\App.exe >LICENSE'
      Assert-Throws -MessagePattern 'no\.exe' -Body { Get-WixPayloadFile -Root $root -ExeSource (Join-Path $root 'no.exe') }
    }
  }

  Context 'New-LicenseRtf' {
    It 'writes the licence as RTF with CMake, umlauts included, and stops on an empty one' {
      $licence = Join-Path $script:tmp 'LICENSE of Jörg'
      [IO.File]::WriteAllText($licence, "MIT License`n`nCopyright (c) 2026 Jörg {Example}`n")
      $rtf = Join-Path $script:tmp 'License.rtf'
      New-LicenseRtf -LicenseFile $licence -Destination $rtf | Should -Be $rtf
      $text = [IO.File]::ReadAllText($rtf)
      $text | Should -BeLike '{\rtf1*MIT License\par*Copyright (c) 2026 J\u246`?rg \{Example\}*'
      [IO.File]::WriteAllText($licence, " `n")
      Assert-Throws -MessagePattern 'could not write .*LICENSE of J.*rg as RTF' -Body { New-LicenseRtf -LicenseFile $licence -Destination $rtf 2>$null }
    }

    It 'also looks for CMake where a runner keeps the one it hides from PATH' {
      Mock -ModuleName WindowsMsix.Common -CommandName Get-PreferredToolPath { throw "$CommandName, or $CandidatePaths" }
      Invoke-WithEnv @{ ProgramFiles = 'C:\Programs' } {
        Assert-Throws -MessagePattern '^cmake, or C:\\Programs\\CMake\\bin\\cmake\.exe$' -Body { New-LicenseRtf -LicenseFile 'LICENSE' -Destination 'License.rtf' }
      }
    }
  }

  Context 'Resolve-WixExe' {
    It 'throws when an explicit path does not exist' {
      Assert-Throws -MessagePattern 'does not exist' -Body { Resolve-WixExe -OverridePath 'C:\does\not\wix.exe' }
    }

    It 'takes wix.exe from $env:WIX before PATH' {
      $wixDir = Join-Path $script:tmp 'wix-root'
      Write-TestFileTree -Root $wixDir -Files @{ 'wix.exe' = "x$([Environment]::NewLine)" }
      Mock -ModuleName WindowsMsix.Common -CommandName Get-Command { [pscustomobject]@{ Source = 'C:\elsewhere\wix.exe' } }
      Invoke-WithEnv @{ WIX = $wixDir } {
        Resolve-WixExe -OverridePath '' | Should -Be (Join-Path $wixDir 'wix.exe')
      }
    }

    It 'returns $null when neither WIX nor PATH has it' {
      Set-MsixToolAbsentMock
      Invoke-WithEnv @{ WIX = '' } {
        Resolve-WixExe -OverridePath '' | Should -BeNullOrEmpty
      }
    }
  }
}
