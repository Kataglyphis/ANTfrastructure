#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# The install checks around stand-in installers; the installed program is a real process. No package is installed here.
BeforeAll {
    foreach ($name in 'WindowsMsix.Signing', 'WindowsPackageInstall.Common') {
        Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) "modules/$name.psm1") -Force -DisableNameChecking -ErrorAction Stop
    }

    $script:Module = 'WindowsPackageInstall.Common'
    # Pester mocks a command only where it exists, and these are Windows' own.
    foreach ($name in 'Add-AppxPackage', 'Get-AppxPackage', 'Remove-AppxPackage', 'Import-Certificate', 'Get-AuthenticodeSignature') {
        if (-not (Get-Command $name -ErrorAction Ignore)) { Set-Item "function:global:$name" { [CmdletBinding()] param([string]$Path, [string]$LiteralPath, [string]$Name, [string]$FilePath, [string]$CertStoreLocation, [Parameter(ValueFromPipeline)]$Package) process { $null = $PSBoundParameters } } }
    }
    $script:Program = if ($IsWindows) { 'bin/app.cmd' } else { 'bin/app' }

    # Writes its argument, folder and PATH to KG_APP_REPORT, waits KG_APP_WAIT seconds, and exits KG_APP_EXIT.
    function Set-StandInProgram([string]$Root) {
        $exe = Join-Path $Root $script:Program
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $exe)
        if ($IsWindows) {
            # One redirection per line: inside ( ) the first ) of a PATH like C:\Program Files (x86) ends the block.
            Set-Content -LiteralPath $exe -Encoding ascii -Value @'
@echo off
>"%KG_APP_REPORT%" echo.%~1
>>"%KG_APP_REPORT%" echo.%CD%
>>"%KG_APP_REPORT%" echo.%PATH%
echo the program ran
if not "%KG_APP_WAIT%"=="0" "%SystemRoot%\System32\ping.exe" -n %KG_APP_WAIT% 127.0.0.1 >nul
exit /b %KG_APP_EXIT%
'@
            return
        }
        Set-Content -LiteralPath $exe -Value @'
#!/bin/sh
printf '%s\n' "$1" "$PWD" "$PATH" > "$KG_APP_REPORT"
echo the program ran
[ "$KG_APP_WAIT" = 0 ] || /bin/sleep "$KG_APP_WAIT"
exit "$KG_APP_EXIT"
'@
        [IO.File]::SetUnixFileMode($exe, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
    }

    # What msiexec, a setup or its uninstaller would do to the folder in its arguments; every call is recorded.
    function Invoke-StandInInstaller([string]$FilePath, [string[]]$ArgumentList) {
        $script:Calls.Add("$(Split-Path -Leaf ($FilePath -replace '\\', '/')) $($ArgumentList -join ' ')")
        $removes = $ArgumentList[0] -eq '/x' -or $ArgumentList[-1] -like '_[?]=*'
        if ($ArgumentList -contains '/l*v') { [IO.File]::WriteAllText($ArgumentList[-1].Trim('"'), 'the end of the log') }
        if (-not $removes) {
            $folder = ($ArgumentList -match '^(/D|[A-Z_]+)=') -replace '^[^=]+=' -replace '"'
            $script:Root = $folder[0]
            $null = New-Item -ItemType Directory -Force -Path $script:Root
            if (-not $script:Case.NoProgram) { Set-StandInProgram -Root $script:Root }
            if ($ArgumentList[0] -eq '/S') { [IO.File]::WriteAllText("$script:Root/Uninstall.exe", 'uninstaller') }
            return [pscustomobject]@{ ExitCode = [int]$script:Case.InstallExit }
        }
        # msiexec removes the folder it made; a setup's uninstaller stays, and its folder with it.
        $gone = if ($ArgumentList[0] -eq '/x') { $script:Root } else { "$script:Root/bin" }
        Remove-Item -LiteralPath $gone -Recurse -Force -ErrorAction Ignore
        if ($script:Case.Left) { $null = New-Item -ItemType Directory -Force -Path "$script:Root/$($script:Case.Left)" }
        return [pscustomobject]@{ ExitCode = [int]$script:Case.RemoveExit }
    }

    # What Windows would do with an MSIX: it knows the signer of a signed file, and one package under its manifest's name.
    function Set-StandInAppx {
        Mock -ModuleName $script:Module Get-AuthenticodeSignature {
            [pscustomobject]@{ SignerCertificate = $(if ($script:Case.Signed -or $LiteralPath -eq $script:SignedCopy) { $script:Signer }) }
        }
        Mock -ModuleName $script:Module Invoke-SdkTool { $script:Calls.Add("$Tool $($Arguments[0])"); $script:SignedCopy = $Arguments[-1] }
        Mock -ModuleName $script:Module Import-Certificate { $script:Calls.Add("trust in $CertStoreLocation"); [Security.Cryptography.X509Certificates.X509Certificate2]::new($FilePath) }
        Mock -ModuleName $script:Module Remove-Item { Microsoft.PowerShell.Management\Remove-Item @PesterBoundParameters }
        Mock -ModuleName $script:Module Remove-Item { $script:Calls.Add("distrust $($LiteralPath -replace '^.*\\')") } -ParameterFilter { $LiteralPath -like 'Cert:*' }
        Mock -ModuleName $script:Module Add-AppxPackage {
            $script:Calls.Add("add $(Split-Path -Leaf $Path)")
            $script:Added = $Path
            if ($script:Case.InstallExit) { throw "deployment failed with $($script:Case.InstallExit)" }
            $script:Root = Join-Path (Split-Path -Parent $script:Package) 'WindowsApps/Pub.App_1.0'
            Set-StandInProgram -Root $script:Root
        }
        Mock -ModuleName $script:Module Get-AppxPackage { if ($script:Root -and $Name -eq 'Pub.App') { [pscustomobject]@{ InstallLocation = $script:Root; PackageFullName = 'Pub.App_1.0' } } }
        Mock -ModuleName $script:Module Remove-AppxPackage { $script:Calls.Add('remove'); if (-not $script:Case.Left) { $script:Root = '' } }
    }

    # Runs one check on stand-in packages; returns the installer calls, the program's report, the output and the refusal.
    function Invoke-InstallCase([scriptblock]$Body, [hashtable]$Case = @{}) {
        $script:Case = @{ InstallExit = 0; RemoveExit = 0; Left = ''; NoProgram = $false; AppExit = 0; AppWait = 0; Throwaway = $true; Packages = @('App 1.0.pkg'); Signed = $true; Folders = @('ProgramFiles6432Folder', 'INSTALL_ROOT')
            UpgradeCode = @{ 'App 1.0.pkg' = '{U}'; 'Old 1.0.pkg' = '{U}' }; Installed = @('{APP}') }
        foreach ($key in $Case.Keys) { $script:Case[$key] = $Case[$key] }
        $script:Calls = [Collections.Generic.List[string]]::new()
        $script:Root = ''
        Mock -ModuleName $script:Module Start-Process { Invoke-StandInInstaller -FilePath $FilePath -ArgumentList $ArgumentList }
        Mock -ModuleName $script:Module Test-ThrowawaySystem { $script:Case.Throwaway }
        Mock -ModuleName $script:Module Get-MsiRow {
            if ($Query -match "'ProductCode'") { return , @('{APP}') }
            if ($Query -match "'ProductVersion'") { return , @('1.0') }
            if ($Query -match "'UpgradeCode'") { return , @($script:Case.UpgradeCode[(Split-Path -Leaf $Path)]) }
            foreach ($name in $script:Case.Folders) { , @($name) }
        }
        Mock -ModuleName $script:Module Get-RelatedProductCode { if ($UpgradeCode -eq '{U}') { $script:Case.Installed } }
        $script:SignedCopy = $script:Added = ''
        Set-StandInAppx
        Invoke-InTestDir { param($dir)
            $manifest = '<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"><Identity Name="Pub.App" Publisher="CN=Pub" Version="1.0.0.0" /></Package>'
            foreach ($name in $script:Case.Packages) { New-TestZipFile -Path "$dir/$name" -Member @{ 'AppxManifest.xml' = $manifest } }
            $script:Package = "$dir/App 1.0.pkg"
            $report = "$dir/report.txt"
            $output = Invoke-WithEnv @{ KG_APP_REPORT = $report; KG_APP_EXIT = "$($script:Case.AppExit)"; KG_APP_WAIT = "$($script:Case.AppWait)" } {
                try { & $Body "$dir/*.pkg" 6>&1 } catch { $_ }
            }
            [pscustomobject]@{
                Calls = $script:Calls; Root = $script:Root; Output = ($output -join "`n")
                Report = @(Get-Content -LiteralPath $report -ErrorAction SilentlyContinue)
                Failure = @($output | Where-Object { $_ -is [Management.Automation.ErrorRecord] } | ForEach-Object { $_.Exception.Message }) -join '|'
            }
        }
    }

    $script:Start = { param($root) Assert-InstalledProgram -Root $root -Program $script:Program -ArgumentList '--check' }
    $script:Body = @{
        MSI   = { param($package) Assert-MsiInstall -Msi $package -Check $script:Start }
        setup = { param($package) Assert-NsisInstall -Setup $package -Check $script:Start }
        MSIX  = { param($package) Assert-MsixInstall -Msix $package -Check $script:Start }
    }
    $pfx = Join-Path $TestDrive 'signer.pfx'
    $null = New-TestSigningCertificate -Subject 'CN=Pub' -PfxPath $pfx
    $script:Signer = Get-PfxCertificate -FilePath $pfx -NoPromptForPassword
}

Describe 'every install check' {
    It 'install the <Kind> into a folder with a space, run the check, and remove it' -ForEach @(
        @{ Kind = 'MSI'; Install = '^msiexec\.exe /i ".*App 1\.0\.pkg" INSTALL_ROOT=".* .*app" /qn /norestart /l\*v ".*install\.log"$'
            Remove = '^msiexec\.exe /x ".*App 1\.0\.pkg" /qn /norestart /l\*v ".*uninstall\.log"$' }
        @{ Kind = 'setup'; Install = '^App 1\.0\.pkg /S /D=[^"]* [^"]*app$'; Remove = '^Uninstall\.exe /S _\?=[^"]* [^"]*app$' }
    ) {
        $run = Invoke-InstallCase $script:Body[$Kind]
        Assert-Equal '' $run.Failure
        Assert-Equal 2 $run.Calls.Count
        Assert-Match $Install $run.Calls[0]
        Assert-Match $Remove $run.Calls[1]
        Assert-Equal '--check' $run.Report[0]
        Assert-Match 'the program ran' $run.Output
        Assert-Match 'App 1\.0\.pkg: installed, checked, and removed' $run.Output
        Assert-False (Test-Path -LiteralPath (Split-Path -Parent $run.Root)) 'the work folder is gone'
    }

    It 'still remove the <Kind> after a failed check, and name a folder that stays' -ForEach @(@{ Kind = 'MSI'; Folders = 2 }, @{ Kind = 'setup'; Folders = 1 }) {
        $run = Invoke-InstallCase $script:Body[$Kind] @{ AppExit = 7 }
        Assert-Match '^App 1\.0\.pkg: .*app(\.cmd)? --check exited 7$' $run.Failure
        Assert-Equal 2 $run.Calls.Count
        Assert-Match "^App 1\.0\.pkg: the uninstall left $Folders item\(s\): .*data$" (Invoke-InstallCase $script:Body[$Kind] @{ Left = 'data' }).Failure
        Assert-Match "exited 7; the uninstall left $Folders item" (Invoke-InstallCase $script:Body[$Kind] @{ Left = 'data'; AppExit = 7 }).Failure
    }

    It 'need exactly one package, and a machine that is thrown away' {
        Assert-Match '^expected one package at .*, found 0$' (Invoke-InstallCase $script:Body.MSI @{ Packages = @() }).Failure
        Assert-Match 'found 2$' (Invoke-InstallCase $script:Body.setup @{ Packages = @('a.pkg', 'b.pkg') }).Failure
        foreach ($body in $script:Body.Values) {
            $run = Invoke-InstallCase $body @{ Throwaway = $false }
            Assert-Match '^An install check changes the machine' $run.Failure
            Assert-Equal 0 $run.Calls.Count
        }
    }
}

Describe 'the check of an installed MSI' {
    It 'passes the folder under the property the package''s own table names, and refuses an unclear one' {
        Assert-Match ' APPLICATIONFOLDER=".*app" ' (Invoke-InstallCase $script:Body.MSI @{ Folders = @('APPLICATIONFOLDER') }).Calls[0]
        foreach ($folders in @(), @('ONE', 'TWO'), @('dir4A5B')) {
            $run = Invoke-InstallCase $script:Body.MSI @{ Folders = $folders }
            Assert-Match '^App 1\.0\.pkg names no single public folder under Program Files: ' $run.Failure
            Assert-Equal 0 $run.Calls.Count
        }
    }

    It 'accepts msiexec''s restart code, and refuses any other with the end of the log' {
        Assert-Equal '' (Invoke-InstallCase $script:Body.MSI @{ InstallExit = 3010; RemoveExit = 3010 }).Failure
        $run = Invoke-InstallCase $script:Body.MSI @{ InstallExit = 1603 }
        Assert-Match '^msiexec /i .* exited 1603; see .*install\.log$' $run.Failure
        Assert-Match 'the end of the log' $run.Output
        Assert-Equal 1 $run.Calls.Count 'a failed install is neither checked nor removed'
        Assert-Match 'msiexec /x .* exited 1605' (Invoke-InstallCase $script:Body.MSI @{ RemoveExit = 1605 }).Failure
    }
}

Describe 'the check of an MSI over another build' {
    BeforeAll {
        $script:Over = { param($package)
            $folder = Split-Path -Parent $package
            Assert-MsiInstall -Msi "$folder/App*.pkg" -PreviousMsi "$folder/Old*.pkg" -Check $script:Start
        }
        $script:Builds = @{ Packages = @('App 1.0.pkg', 'Old 1.0.pkg') }
    }

    It 'installs the previous build first, both into one folder, and passes when Windows knows the new one alone' {
        $run = Invoke-InstallCase $script:Over $script:Builds
        Assert-Equal '' $run.Failure
        Assert-Equal 3 $run.Calls.Count
        $folder = [regex]::Escape($run.Root)
        Assert-Match "/i `".*Old 1\.0\.pkg`" INSTALL_ROOT=`"$folder`" " $run.Calls[0]
        Assert-Match "/i `".*App 1\.0\.pkg`" INSTALL_ROOT=`"$folder`" " $run.Calls[1]
        Assert-Equal '--check' $run.Report[0]
    }

    It 'refuses a build that lands beside the previous one, or leaves only that' {
        foreach ($installed in @('{OLD}', '{APP}'), @('{OLD}'), @()) {
            $run = Invoke-InstallCase $script:Over ($script:Builds + @{ Installed = $installed })
            Assert-Equal "App 1.0.pkg: it did not replace Old 1.0.pkg: $($installed.Count) builds are installed" $run.Failure
        }
        Assert-Equal '' (Invoke-InstallCase $script:Body.MSI @{ Installed = @('{OLD}', '{APP}') }).Failure 'a first install replaces nothing'
    }

    It 'refuses a build with another upgrade code, which could never replace it' {
        $run = Invoke-InstallCase $script:Over ($script:Builds + @{ UpgradeCode = @{ 'App 1.0.pkg' = '{U}'; 'Old 1.0.pkg' = '{V}' } })
        Assert-Equal 'App 1.0.pkg: its upgrade code is {U}, and {V} in Old 1.0.pkg' $run.Failure
    }
}

Describe 'the released build of an MSI' {
    BeforeAll {
        # GitHub leads /latest to -Latest, and the release lists -Sums. Calls holds each request, a download with its hash.
        function Invoke-ReleasedCase([string]$Latest = 'tag/v1.2.3', [string[]]$Sums = @("$('a' * 64)  App 1.2.3.pkg", "$('b' * 64)  App 1.2.3-arm64.pkg", "$('c' * 64)  App 1.2.3.pkgx")) {
            Mock -ModuleName $script:Module Invoke-WebRequest {
                $script:Calls.Add("$Method $Uri")
                @{ BaseResponse = @{ RequestMessage = @{ RequestUri = [uri]"https://github.com/Owner/App/releases/$Latest" } } }
            }
            Mock -ModuleName $script:Module Invoke-DownloadWithRetry {
                $script:Calls.Add("$Url $($PesterBoundParameters['ExpectedSha256'])".TrimEnd())
                if ($Url -like '*/SHA256SUMS') { Set-Content -LiteralPath $DestinationPath -Value $Sums }
            }
            Invoke-InstallCase { Get-ReleasedMsi -Msi $script:Package -Repository 'Owner/App' -Destination (Split-Path -Parent $script:Package) }
        }
    }

    It 'is the latest release''s file of the same name, with the hash its SHA256SUMS lists' {
        $run = Invoke-ReleasedCase
        Assert-Equal 'App 1.2.3.pkg' (Split-Path -Leaf $run.Output)
        $files = 'https://github.com/Owner/App/releases/download/v1.2.3'
        Assert-Equal "Head https://github.com/Owner/App/releases/latest|$files/SHA256SUMS|$files/App 1.2.3.pkg $('a' * 64)" ($run.Calls -join '|')
    }

    It 'is refused without a final release, and when the release lists it never or twice' {
        foreach ($latest in '', 'tag/v1.2.3-rc1') { Assert-Match "releases/latest leads to no release: .*/$latest$" (Invoke-ReleasedCase -Latest $latest).Failure }
        foreach ($sums in @("$('b' * 64)  App 1.2.3-arm64.pkg"), @("$('a' * 64)  App 1.2.3.pkg", "$('b' * 64) *App 1.2.3.pkg")) {
            $run = Invoke-ReleasedCase -Sums $sums
            Assert-Match 'Owner/App 1\.2\.3 lists App 1\.2\.3\.pkg [02] times' $run.Failure
            Assert-Equal 2 $run.Calls.Count 'nothing unlisted is downloaded'
        }
    }
}

Describe 'the check of an installed NSIS setup' {
    It 'checks twice around a second run of the setup with -Upgrade' {
        $script:Seen = 0
        $run = Invoke-InstallCase { param($package) Assert-NsisInstall -Setup $package -Upgrade -Check { $script:Seen++ } }
        Assert-Equal '' $run.Failure
        Assert-Equal 2 $script:Seen
        Assert-Equal 'App,App,Uninstall.exe' (($run.Calls | ForEach-Object { ($_ -split ' ')[0] }) -join ',')
    }

    It 'names a setup or an uninstaller that fails' {
        $run = Invoke-InstallCase $script:Body.setup @{ InstallExit = 2 }
        Assert-Equal 'App 1.0.pkg exited 2' $run.Failure
        Assert-Equal 1 $run.Calls.Count
        Assert-Equal 'App 1.0.pkg: Uninstall.exe exited 1' (Invoke-InstallCase $script:Body.setup @{ RemoveExit = 1 }).Failure
    }
}

Describe 'the check of an installed MSIX' {
    It 'trusts the signer only while the package is installed' {
        $run = Invoke-InstallCase $script:Body.MSIX
        Assert-Equal '' $run.Failure
        Assert-Equal "trust in Cert:\LocalMachine\TrustedPeople,add App 1.0.pkg,remove,distrust $($script:Signer.Thumbprint)" ($run.Calls -join ',')
        Assert-Equal '--check' $run.Report[0]
        Assert-Match 'App 1\.0\.pkg: installed, checked, and removed' $run.Output
    }

    It 'installs a signed copy of an unsigned package, and leaves the package as it was' {
        $run = Invoke-InstallCase $script:Body.MSIX @{ Signed = $false }
        Assert-Equal '' $run.Failure
        Assert-Equal 'signtool.exe sign' $run.Calls[0]
        Assert-Equal $script:SignedCopy $script:Added
        Assert-False ($script:Added -eq $script:Package) 'the package itself is not signed'
    }

    It 'removes the package and the trust after a failure, and names what went wrong' {
        $run = Invoke-InstallCase $script:Body.MSIX @{ AppExit = 7; Left = 'package' }
        Assert-Match '^App 1\.0\.pkg: .*--check exited 7; the package is still installed$' $run.Failure
        Assert-Match 'remove,distrust \w+$' ($run.Calls -join ',')
        $run = Invoke-InstallCase $script:Body.MSIX @{ InstallExit = 5 }
        Assert-Equal 'App 1.0.pkg: deployment failed with 5' $run.Failure
        Assert-Match '^distrust ' $run.Calls[-1]
    }
}

Describe 'the start of an installed program' {
    It 'starts it outside its folder on Windows'' own PATH, and on the caller''s only on request' {
        $run = Invoke-InstallCase $script:Body.MSI
        Assert-False ($run.Report[1].StartsWith((Split-Path -Parent $run.Root))) 'the program starts outside its own folder'
        Assert-Equal "$env:SystemRoot\System32;$env:SystemRoot" $run.Report[2]
        $run = Invoke-InstallCase { param($package) Assert-MsiInstall -Msi $package -Check { param($root) Assert-InstalledProgram $root $script:Program -KeepPath } }
        Assert-Equal $env:PATH $run.Report[2]
    }

    It 'refuses a program that hangs or is missing' {
        $run = Invoke-InstallCase { param($package) Assert-MsiInstall -Msi $package -Check { param($root) Assert-InstalledProgram $root $script:Program -TimeoutSeconds 1 } } @{ AppWait = 30 }
        Assert-Match 'still ran after 1 s$' $run.Failure
        Assert-Match 'has no bin/app' (Invoke-InstallCase $script:Body.MSI @{ NoProgram = $true }).Failure
    }
}

Describe 'a machine an install may change' {
    It 'is <Expected> for elevated <Elevated>, container <Container> and runner "<Runner>"' -ForEach @(
        @{ Elevated = $true; Container = $true; Runner = ''; Expected = $true }
        @{ Elevated = $true; Container = $false; Runner = 'github-hosted'; Expected = $true }
        @{ Elevated = $true; Container = $false; Runner = 'self-hosted'; Expected = $false }
        @{ Elevated = $true; Container = $false; Runner = ''; Expected = $false }
        @{ Elevated = $false; Container = $true; Runner = 'github-hosted'; Expected = $false }
    ) {
        Mock -ModuleName $script:Module Test-Elevated { $Elevated }
        Mock -ModuleName $script:Module Test-WindowsContainer { $Container }
        Assert-Equal $Expected (Invoke-WithEnv @{ RUNNER_ENVIRONMENT = $Runner } { Test-ThrowawaySystem })
    }
}
