#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Which files the script installs and what it checks there, with the install itself mocked; the grade reads real PE headers.
BeforeAll {
    $script:Script = Join-Path (Split-Path $PSScriptRoot -Parent) 'build/Test-InstalledPackages.ps1'
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules/WindowsPackageInstall.Common.psm1') -DisableNameChecking -ErrorAction Stop

    # Runs the script over a packages folder; each mocked install hands its check a folder with one amd64 program.
    function Invoke-PackagesCase([string[]]$Package = @(), [string]$Arch = 'amd64', [string]$Command = '', [string]$UpgradeFrom = '', [switch]$NoFolder) {
        # Found through the caller's scope: inside the script $script: is the script's own.
        $record = @{ Installed = [Collections.Generic.List[string]]::new(); Root = '' }
        Mock Assert-MsiInstall { $record.Installed.Add("msi $(Split-Path -Leaf $Msi)$(if ($PreviousMsi) { " over $PreviousMsi" })"); & $Check $record.Root }
        Mock Get-ReleasedMsi { "the $(Split-Path -Leaf $Msi) of $Repository" }
        Mock Assert-NsisInstall { $record.Installed.Add("setup $(Split-Path -Leaf $Setup)"); & $Check $record.Root }
        Mock Assert-MsixInstall { $record.Installed.Add("msix $(Split-Path -Leaf $Msix)"); & $Check $record.Root }
        Invoke-InTestDir { param($dir)
            $record.Root = "$dir/installed here"
            New-TestPeFile -Path "$($record.Root)/bin/app.exe" -Machine 0x8664
            $packages = "$dir/packages"
            if (-not $NoFolder) { $null = New-Item -ItemType Directory -Path $packages, "$dir/msix" }
            foreach ($name in $Package) { [IO.File]::WriteAllText("$packages/$name", 'package') }
            $failure = ''
            $output = try { & $script:Script -Path $packages -Arch $Arch -Command $Command -UpgradeFrom $UpgradeFrom 6>&1 } catch { $failure = $_.Exception.Message }
            [pscustomobject]@{ Installed = $record.Installed -join ', '; Output = $output -join "`n"; Failure = $failure }
        }
    }
}

Describe 'the installers of a finished product' {
    It 'installs every MSI, setup and MSIX, one in the msix folder beside them too, and nothing else' {
        $run = Invoke-PackagesCase -Package 'app.msi', 'app-setup.exe', 'app.msix', 'app.zip', 'app.cer', '../msix/beside.msix'
        Assert-Equal '' $run.Failure
        Assert-Equal 'setup app-setup.exe, msi app.msi, msix app.msix, msix beside.msix' $run.Installed
    }

    It 'installs each MSI over the released one when it is told whose' {
        $run = Invoke-PackagesCase -Package 'app.msi', 'app-setup.exe', 'other.msi' -UpgradeFrom 'Owner/App'
        Assert-Equal '' $run.Failure
        Assert-Equal 'setup app-setup.exe, msi app.msi over the app.msi of Owner/App, msi other.msi over the other.msi of Owner/App' $run.Installed
    }

    It 'passes without an installer, unless a command waits for one' {
        foreach ($absent in $true, $false) {
            $run = Invoke-PackagesCase -Package $(if (-not $absent) { 'app.zip' }) -NoFolder:$absent
            Assert-Equal '' $run.Failure
            Assert-Match 'No MSI, setup \.exe or MSIX for' $run.Output
            Assert-Match '^no MSI, setup \.exe or MSIX for .*, so nothing ran: ./app$' (Invoke-PackagesCase -Command './app' -NoFolder:$absent).Failure
        }
    }

    It 'grades what was installed before the command runs there' {
        $run = Invoke-PackagesCase -Package 'app.msi' -Command '"in $(Split-Path -Leaf $PWD) with $((Get-Command Assert-InstalledProgram).Name)"'
        Assert-Equal '' $run.Failure
        Assert-Match '(?s)VERIFICATION PASSED for amd64 \(1 binaries\).*in installed here with Assert-InstalledProgram' $run.Output
        $run = Invoke-PackagesCase -Package 'app.msi' -Arch arm64 -Command '"ran anyway"'
        Assert-Match 'target-arch verification FAILED for arm64' $run.Failure
        Assert-False ($run.Output -match 'ran anyway')
    }

    It 'fails for any native command that fails, not just the last one' {
        $exe = (Get-Process -Id $PID).Path
        $run = Invoke-PackagesCase -Package 'app.msi' -Command "& '$exe' -NoProfile -Command 'exit 7'; & '$exe' -NoProfile -Command 'exit 0'"
        Assert-Match ': 7\b' $run.Failure 'in the language of the machine'
    }
}
