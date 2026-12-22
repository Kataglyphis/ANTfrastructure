#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# The install checks around stand-in installers; the installed program is a real process. No package is installed here.
BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules/WindowsPackageInstall.Common.psm1') -Force -DisableNameChecking -ErrorAction Stop

    $script:Module = 'WindowsPackageInstall.Common'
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

    # Runs one check on stand-in packages; returns the installer calls, the program's report, the output and the refusal.
    function Invoke-InstallCase([scriptblock]$Body, [hashtable]$Case = @{}) {
        $script:Case = @{ InstallExit = 0; RemoveExit = 0; Left = ''; NoProgram = $false; AppExit = 0; AppWait = 0; Throwaway = $true; Packages = @('App 1.0.pkg'); Folders = @('ProgramFiles6432Folder', 'INSTALL_ROOT') }
        foreach ($key in $Case.Keys) { $script:Case[$key] = $Case[$key] }
        $script:Calls = [Collections.Generic.List[string]]::new()
        $script:Root = ''
        Mock -ModuleName $script:Module Start-Process { Invoke-StandInInstaller -FilePath $FilePath -ArgumentList $ArgumentList }
        Mock -ModuleName $script:Module Test-ThrowawaySystem { $script:Case.Throwaway }
        Mock -ModuleName $script:Module Get-MsiRow { foreach ($name in $script:Case.Folders) { , @($name) } }
        Invoke-InTestDir { param($dir)
            foreach ($name in $script:Case.Packages) { [IO.File]::WriteAllText("$dir/$name", 'package') }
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
    }
}

Describe 'both install checks' {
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
