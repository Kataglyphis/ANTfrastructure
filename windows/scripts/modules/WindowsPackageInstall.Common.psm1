#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Installs a finished MSI, NSIS setup or MSIX, checks it as a user finds it, and removes it; see docs/windows-installed-package-check.md
Set-StrictMode -Version Latest
foreach ($sibling in 'WindowsScripts.Shared', 'WindowsNative.Common', 'WindowsMsiLicense.Common', 'WindowsSmokeTest.Common', 'WindowsMsix.Common', 'WindowsMsix.Signing') {
    Import-Module (Join-Path $PSScriptRoot "$sibling.psm1") -DisableNameChecking -ErrorAction Stop
}

# cexecsvc, the container's exec agent, runs in no other Windows.
function Test-WindowsContainer { return [bool](Get-Service -Name cexecsvc -ErrorAction SilentlyContinue) }

function Test-ThrowawaySystem {
    <#
    .SYNOPSIS
        True where an install may change the machine: elevated, and in a Windows container or on a GitHub-hosted runner.
    #>
    [OutputType([bool])]
    param()
    return (Test-Elevated) -and ($env:RUNNER_ENVIRONMENT -eq 'github-hosted' -or (Test-WindowsContainer))
}

# An installer's exit code, once the process and everything it waits for has ended.
function Invoke-Installer([string]$FilePath, [string[]]$ArgumentList) {
    return (Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -Wait -PassThru).ExitCode
}

function Invoke-Msiexec {
    <#
    .SYNOPSIS
        Runs msiexec silently with a verbose log; anything but 0 and 3010 (restart needed) prints the log's end and throws.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$ArgumentList, [Parameter(Mandatory)][string]$Log)
    $exit = Invoke-Installer "$env:SystemRoot\System32\msiexec.exe" (@($ArgumentList) + @('/qn', '/norestart', '/l*v', "`"$Log`""))
    if ($exit -in 0, 3010) { return }
    if (Test-Path -LiteralPath $Log) { Get-Content -LiteralPath $Log -Tail 40 | Write-Host }
    throw "msiexec $($ArgumentList -join ' ') exited $exit; see $Log"
}

function Assert-InstalledProgram {
    <#
    .SYNOPSIS
        Starts -Program under -Root from another folder, prints its output, and throws unless it exits 0 in time.
    .DESCRIPTION
        PATH holds Windows' own folders alone, as on a user's machine: a DLL the build machine has on PATH would hide one
        the package lacks. -KeepPath leaves PATH as it is. A program for the graphical subsystem is waited for too.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Program, [string[]]$ArgumentList = @(),
        [int]$TimeoutSeconds = 300, [switch]$KeepPath)
    $exe = Join-Path (Resolve-Path -LiteralPath $Root -ErrorAction Stop).ProviderPath $Program
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "$Root has no $Program" }
    $environment = if ($KeepPath) { @{} } else { @{ PATH = "$env:SystemRoot\System32;$env:SystemRoot" } }
    $run = Invoke-NativeProbeProcess -FilePath $exe -ArgumentList $ArgumentList -Environment $environment `
        -WorkingDirectory ([IO.Path]::GetTempPath()) -TimeoutSeconds $TimeoutSeconds
    Write-Host $run.Text
    if ($null -eq $run.ExitCode) { throw "$exe $($ArgumentList -join ' ') still ran after $TimeoutSeconds s" }
    if ($run.ExitCode -ne 0) { throw "$exe $($ArgumentList -join ' ') exited $($run.ExitCode)" }
}

# The one package Pattern names, on a machine an install may change.
function Resolve-InstallPackage([string]$Pattern) {
    if (-not (Test-ThrowawaySystem)) { throw 'An install check changes the machine: run it elevated, in a container or on a hosted runner' }
    $found = @(Get-ChildItem -Path $Pattern -File -ErrorAction SilentlyContinue)
    if ($found.Count -ne 1) { throw "expected one package at $Pattern, found $($found.Count)" }
    return $found[0].FullName
}

# Folders count too. Only a setup's uninstaller may stay, and with it the folder it is in.
function Assert-NothingLeft([string]$Root, [string]$Uninstaller = '') {
    $left = @(
        if (-not $Uninstaller) { Get-Item -LiteralPath $Root -Force -ErrorAction SilentlyContinue }
        Get-ChildItem -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
    ) | ForEach-Object FullName | Where-Object { $_ -ne $Uninstaller }
    if ($left) { throw "the uninstall left $(@($left).Count) item(s): $(($left | Select-Object -First 5) -join ', ')" }
}

# Best effort: Windows on Arm holds an emulated uninstaller open for a moment after its end.
function Remove-WorkFolder([string]$Path) { Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue }

# Runs every step of an install check, so a failed check still uninstalls and each problem is named.
function Complete-InstallCheck([string]$Package, [scriptblock[]]$Step) {
    $problems = [Collections.Generic.List[string]]::new()
    foreach ($one in $Step) { try { & $one | Out-Host } catch { $problems.Add($_.Exception.Message) } }
    if ($problems.Count) { throw "$(Split-Path -Leaf $Package): $($problems -join '; ')" }
    Write-Host "$(Split-Path -Leaf $Package): installed, checked, and removed without a trace"
}

# The public property an MSI names its folder by, INSTALL_ROOT in a CPack package: its one folder straight under Program Files.
function Get-MsiFolderProperty([string]$Msi) {
    # WiX nests ProgramFiles6432Folder in ProgramFiles64Folder when a package asks for the former, as CPack does.
    $query = 'SELECT `Directory` FROM `Directory` WHERE `Directory_Parent` = ''ProgramFiles64Folder'' OR `Directory_Parent` = ''ProgramFiles6432Folder'''
    $names = @(Get-MsiRow -Path $Msi -Query $query | ForEach-Object { $_[0] } | Where-Object { $_ -ne 'ProgramFiles6432Folder' })
    if ($names.Count -ne 1 -or $names[0] -cnotmatch '^[A-Z_][A-Z0-9_.]*$') { throw "$(Split-Path -Leaf $Msi) names no single public folder under Program Files: $($names -join ', ')" }
    return $names[0]
}

function Get-MsiPropertyValue([string]$Msi, [string]$Name) {
    return @(Get-MsiRow -Path $Msi -Query "SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = '$Name'")[0][0]
}

function Get-ReleasedMsi {
    <#
    .SYNOPSIS
        Downloads the build of -Msi from a repository's latest release, checked against its SHA256SUMS, and returns the file's path.
    .DESCRIPTION
        The released file has -Msi's name with its own version in place of -Msi's.
    .PARAMETER Repository
        Owner/Name on GitHub.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Msi, [Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][string]$Destination)
    $releases = "https://github.com/$Repository/releases"
    # The redirect names the release without the API and its rate limit.
    $latest = (Invoke-WebRequest -Uri "$releases/latest" -Method Head -MaximumRetryCount 4 -RetryIntervalSec 15).BaseResponse.RequestMessage.RequestUri.AbsoluteUri
    if ($latest -notmatch '/tag/v(\d+\.\d+\.\d+)$') { throw "$releases/latest leads to no release: $latest" }
    $version = $Matches[1]
    $name = (Split-Path -Leaf $Msi).Replace((Get-MsiPropertyValue $Msi 'ProductVersion'), $version)
    $sums = Join-Path $Destination 'SHA256SUMS'
    Invoke-DownloadWithRetry -Url "$releases/download/v$version/SHA256SUMS" -DestinationPath $sums
    $listed = @(Get-Content -LiteralPath $sums | Where-Object { $_ -match '^[0-9a-fA-F]{64} [ *](.+)$' -and $Matches[1] -ceq $name })
    if ($listed.Count -ne 1) { throw "the SHA256SUMS of $Repository $version lists $name $($listed.Count) times" }
    $path = Join-Path $Destination $name
    Invoke-DownloadWithRetry -Url "$releases/download/v$version/$name" -DestinationPath $path -ExpectedSha256 $listed[0].Substring(0, 64)
    return $path
}

# The product codes Windows Installer has installed under one upgrade code.
function Get-RelatedProductCode([string]$UpgradeCode) {
    $installer = New-Object -ComObject WindowsInstaller.Installer
    try { @($installer.RelatedProducts($UpgradeCode)) }
    finally { $null = [Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) }
}

# Windows knows both builds by their upgrade code, and -Msi alone must be left under it.
function Assert-MsiReplaced([string]$Msi, [string]$Previous) {
    $upgrade, $before = $Msi, $Previous | ForEach-Object { Get-MsiPropertyValue $_ 'UpgradeCode' }
    if ($before -ne $upgrade) { throw "its upgrade code is $upgrade, and $before in $(Split-Path -Leaf $Previous)" }
    $installed = @(Get-RelatedProductCode $upgrade)
    if ($installed.Count -ne 1 -or $installed[0] -ne (Get-MsiPropertyValue $Msi 'ProductCode')) {
        throw "it did not replace $(Split-Path -Leaf $Previous): $($installed.Count) builds are installed"
    }
}

function Assert-MsiInstall {
    <#
    .SYNOPSIS
        Installs the one MSI -Msi matches, runs -Check with its folder, removes it, and throws if a step failed or anything stayed.
    .DESCRIPTION
        The folder has a space in its name, as Program Files has.
    .PARAMETER PreviousMsi
        Another build of the product, older or of the same version, which is installed first and which -Msi must replace.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Msi, [Parameter(Mandatory)][scriptblock]$Check, [string]$PreviousMsi = '')
    $path = Resolve-InstallPackage $Msi
    $previous = if ($PreviousMsi) { Resolve-InstallPackage $PreviousMsi } else { '' }
    $work = New-TemporaryDirectory 'msi install '
    $root = Join-Path $work 'app'
    foreach ($build in @($previous, $path).Where({ $_ })) {
        $install = '/i', "`"$build`"", "$(Get-MsiFolderProperty $build)=`"$root`""
        Invoke-Msiexec -ArgumentList $install -Log (Join-Path $work 'install.log')
    }
    Complete-InstallCheck -Package $path -Step @(
        { if ($previous) { Assert-MsiReplaced -Msi $path -Previous $previous } }
        { & $Check $root }
        { Invoke-Msiexec -ArgumentList '/x', "`"$path`"" -Log (Join-Path $work 'uninstall.log') }
        { Assert-NothingLeft -Root $root }
    )
    Remove-WorkFolder $work
}

function Assert-NsisInstall {
    <#
    .SYNOPSIS
        Runs the one NSIS setup -Setup matches, runs -Check with its folder, uninstalls it, and throws if a step failed or anything stayed.
    .PARAMETER Upgrade
        Runs the setup and the check a second time, over the first install.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Setup, [Parameter(Mandatory)][scriptblock]$Check, [switch]$Upgrade)
    $path = Resolve-InstallPackage $Setup
    $work = New-TemporaryDirectory 'setup install '
    $root = Join-Path $work 'app'
    $uninstaller = Join-Path $root 'Uninstall.exe'
    # NSIS reads the folder last and unquoted, spaces included.
    $silent = { param($file, $folder)
        $exit = Invoke-Installer $file @('/S', $folder)
        if ($exit -ne 0) { throw "$(Split-Path -Leaf $file) exited $exit" }
    }
    & $silent $path "/D=$root"
    $again = @(if ($Upgrade) { { & $silent $path "/D=$root" }; { & $Check $root } })
    # _?= keeps the uninstaller in place, so the wait covers its work and it alone may stay.
    Complete-InstallCheck -Package $path -Step (@({ & $Check $root }) + $again + @(
            { & $silent $uninstaller "_?=$root" }
            { Assert-NothingLeft -Root $root -Uninstaller $uninstaller }
        ))
    Remove-WorkFolder $work
}

# Windows installs no unsigned MSIX, so a copy of one is signed as the publisher its manifest names.
function Copy-SignedMsix([string]$Msix, [string]$Publisher, [string]$Destination) {
    $copy = Join-Path $Destination (Split-Path -Leaf $Msix)
    Copy-Item -LiteralPath $Msix -Destination $copy
    $pfx = Join-Path $Destination 'test-signing.pfx'
    $null = New-TestSigningCertificate -Subject $Publisher -PfxPath $pfx
    Invoke-SdkTool 'signtool.exe' @('sign', '/fd', 'SHA256', '/f', $pfx, $copy) | Out-Host
    return $copy
}

function Assert-MsixInstall {
    <#
    .SYNOPSIS
        Installs the one MSIX -Msix matches, runs -Check with its folder, removes it, and throws if a step failed or it stayed.
    .DESCRIPTION
        The package's signer is trusted only meanwhile. An unsigned package is installed as a copy with a throwaway signature.
        A Windows container cannot install an MSIX.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Msix, [Parameter(Mandatory)][scriptblock]$Check)
    $path = Resolve-InstallPackage $Msix
    $work = New-TemporaryDirectory 'msix install '
    $identity = (Get-MsixArchiveInfo -Path $path).Manifest.SelectSingleNode('/*/*[local-name()="Identity"]')
    $name = $identity.GetAttribute('Name')
    # Not named $package: the steps run inside Complete-InstallCheck and would see its -Package instead.
    $signed = if ((Get-AuthenticodeSignature -LiteralPath $path).SignerCertificate) { $path } else { Copy-SignedMsix $path $identity.GetAttribute('Publisher') $work }
    $cer = Join-Path $work 'signer.cer'
    [IO.File]::WriteAllBytes($cer, (Get-AuthenticodeSignature -LiteralPath $signed).SignerCertificate.Export('Cert'))
    $trusted = Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\TrustedPeople'
    Complete-InstallCheck -Package $path -Step @(
        { Add-AppxPackage -Path $signed -ErrorAction Stop; & $Check (Get-AppxPackage -Name $name).InstallLocation }
        { Get-AppxPackage -Name $name | Remove-AppxPackage -ErrorAction Stop }
        { if (Get-AppxPackage -Name $name) { throw 'the package is still installed' } }
        { Remove-Item -LiteralPath "Cert:\LocalMachine\TrustedPeople\$($trusted.Thumbprint)" -ErrorAction Stop }
    )
    Remove-WorkFolder $work
}

Export-ModuleMember -Function Test-WindowsContainer, Test-ThrowawaySystem, Invoke-Msiexec, Assert-InstalledProgram, Get-ReleasedMsi, Assert-MsiInstall, Assert-NsisInstall, Assert-MsixInstall
