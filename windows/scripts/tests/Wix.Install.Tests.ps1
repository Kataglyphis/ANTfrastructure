#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Install-Wix.ps1 with stand-ins for dotnet and wix; the installer job of windows-x64.yml installs the real one.
BeforeAll {
    $script:Install = Join-Path (Split-Path $PSScriptRoot -Parent) 'host/Install-Wix.ps1'

    # The logged calls and the job's environment file of one run; -WixExit is the exit code of every wix call.
    function Invoke-InstallCase([hashtable]$Pins = @{}, [int]$WixExit = 0) {
        Invoke-InTestDir { param($dir)
            foreach ($tool in 'dotnet', 'wix') {
                $null = New-Item -ItemType Directory -Path "$dir/$tool"
                New-FakeToolShim -Dir "$dir/$tool" -Tool $tool
                Set-Content -LiteralPath "$dir/$tool/fake-$tool.ps1" -Value "exit $(if ($tool -eq 'wix') { $WixExit } else { 0 })"
            }
            $environment = @{ PATH = "$dir/dotnet$([IO.Path]::PathSeparator)$env:PATH"; FAKE_LOG = "$dir/calls.log"; GITHUB_ENV = "$dir/job.env" }
            foreach ($name in 'WIX_VERSION', 'WIX_UI_EXT_VERSION', 'WIX_FIREWALL_EXT_VERSION') { $environment[$name] = $Pins[$name] }
            $failure = Invoke-WithEnv $environment { try { & $script:Install -Destination "$dir/wix" | Out-Null; '' } catch { $_.Exception.Message } }
            [pscustomobject]@{
                Failure = $failure; Wix = "$dir/wix"
                Calls = @(Get-Content -LiteralPath "$dir/calls.log" -ErrorAction Ignore); Job = @(Get-Content -LiteralPath "$dir/job.env" -ErrorAction Ignore)
            }
        }
    }
    function Get-Pin([string]$Name) { return [regex]::Match((Get-RepoText 'linux/scripts/01-core/versions.env'), "(?m)^$Name=(\S+)").Groups[1].Value }
}

Describe 'Install-Wix' {
    It 'installs the pinned WiX with both extensions, and tells the job where it is' {
        $run = Invoke-InstallCase
        $run.Failure | Should -Be ''
        $run.Calls | Should -Be @(
            "dotnet tool install --tool-path $($run.Wix) wix --version $(Get-Pin 'WIX_VERSION')"
            'wix eula accept wix7'
            "wix extension add --global WixToolset.UI.wixext/$(Get-Pin 'WIX_UI_EXT_VERSION')"
            "wix extension add --global WixToolset.Firewall.wixext/$(Get-Pin 'WIX_FIREWALL_EXT_VERSION')"
        )
        $run.Job | Should -Be "WIX=$($run.Wix)"
    }

    It 'installs nothing when the pin is a major whose EULA nobody accepted' {
        $run = Invoke-InstallCase -Pins @{ WIX_VERSION = '8.0.0' }
        $run.Failure | Should -BeLike "WiX 8.0.0 needs the owner's decision on its EULA*"
        $run.Calls.Count | Should -Be 0
    }

    It 'stops at the first call that fails, and names no WiX to the job' {
        $run = Invoke-InstallCase -WixExit 3
        $run.Failure | Should -Not -Be ''
        $run.Calls.Count | Should -Be 2
        $run.Job.Count | Should -Be 0
    }
}
