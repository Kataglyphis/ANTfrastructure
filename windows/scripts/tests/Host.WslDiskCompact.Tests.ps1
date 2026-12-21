#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:compactScript = 'windows/scripts/host/Compact-WslDisk.ps1'

Describe 'Compact-WslDisk resolves the vhdx from the Lxss registry' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:compactScript -FunctionName @('Get-OptionalProperty', 'Resolve-WslDistroVhdx'))
    $entries = @(
        [pscustomobject]@{ PSChildName = '{aaaa}'; DistributionName = 'Ubuntu'; BasePath = 'C:\wsl\ubuntu\' },
        [pscustomobject]@{ PSChildName = '{bbbb}'; DistributionName = 'Debian'; BasePath = '\\?\D:\wsl\debian'; VhdFileName = 'disk.vhdx' }
    )

    It 'takes the default distro when -Distro is empty' {
        $target = Resolve-WslDistroVhdx -Entry $entries -DefaultId '{aaaa}'
        Assert-Equal 'Ubuntu' $target.Name
        Assert-Equal 'C:\wsl\ubuntu\ext4.vhdx' $target.Vhdx
    }

    It 'takes a named distro, strips the long-path prefix and honours VhdFileName' {
        $target = Resolve-WslDistroVhdx -Entry $entries -DefaultId '{aaaa}' -Distro 'Debian'
        Assert-Equal 'Debian' $target.Name
        Assert-Equal 'D:\wsl\debian\disk.vhdx' $target.Vhdx
    }

    It 'refuses an unknown distro and a missing default' {
        Assert-Throws { Resolve-WslDistroVhdx -Entry $entries -DefaultId '{aaaa}' -Distro 'Arch' } -MessagePattern "Found 0 registry entries for WSL distro 'Arch'"
        Assert-Throws { Resolve-WslDistroVhdx -Entry $entries -DefaultId '' } -MessagePattern 'Found 0 registry entries for the default WSL distro'
    }

    It 'refuses an entry without BasePath' {
        $bare = @([pscustomobject]@{ PSChildName = '{cccc}'; DistributionName = 'Bare' })
        Assert-Throws { Resolve-WslDistroVhdx -Entry $bare -Distro 'Bare' } -MessagePattern 'has no BasePath'
    }
}

Describe 'Compact-WslDisk checks the room before it clears the sparse flag' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:compactScript -FunctionName 'Get-SparseClearRoom')

    # Sizes in bytes against a 5 GB reserve, then the expected holes, need and verdict.
    $roomCases = @(
        @{ Name = 'exactly enough room passes'; Length = 700GB; Allocated = 300GB; Free = 405GB; Hole = 400GB; Need = 405GB; Ok = $true },
        @{ Name = 'one byte short refuses'; Length = 700GB; Allocated = 300GB; Free = 405GB - 1; Hole = 400GB; Need = 405GB; Ok = $false },
        @{ Name = 'a fully allocated file has no holes'; Length = 100GB; Allocated = 120GB; Free = 5GB; Hole = 0; Need = 5GB; Ok = $true }
    )
    foreach ($case in $roomCases) {
        It "needs the holes plus the reserve: $($case.Name)" {
            $room = Get-SparseClearRoom -LengthBytes $case.Length -AllocatedBytes $case.Allocated -FreeBytes $case.Free -ReserveBytes 5GB
            Assert-Equal ([long]$case.Hole) $room.HoleBytes
            Assert-Equal ([long]$case.Need) $room.NeedBytes
            Assert-Equal $case.Ok $room.Ok
        }
    }
}

Describe 'Compact-WslDisk treats native stderr as output and lets the exit code decide' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:compactScript -FunctionName @('ConvertTo-NativeOutputLine', 'Invoke-NativeStep'))
    $pwshPath = (Get-Process -Id $PID).Path

    # A real native stderr line, and the error record Windows PowerShell 5.1 wraps it in, which Stop would turn fatal.
    $stderrCases = @(
        @{ Name = 'a native stderr line'; Command = { & $pwshPath -NoProfile -Command "[Console]::Error.WriteLine('Sparse VHDs are experimental'); exit 0" } },
        @{ Name = 'an error record on stderr'; Command = { Write-Error 'Sparse VHDs are experimental'; $global:LASTEXITCODE = 0 } }
    )
    foreach ($case in $stderrCases) {
        It "passes a zero exit code with $($case.Name) under ErrorActionPreference Stop" {
            $ErrorActionPreference = 'Stop'
            $shown = (Invoke-NativeStep -Name 'probe' -Command $case.Command 6>&1) -join "`n"
            Assert-Match 'Sparse VHDs are experimental' $shown
            Assert-Match 'probe exit code: 0' $shown
        }
    }

    It 'fails a non-zero exit code' {
        Assert-Throws {
            Invoke-NativeStep -Name 'probe' -Command { & $pwshPath -NoProfile -Command 'exit 3' } 6>$null
        } -MessagePattern 'probe failed with exit code 3'
    }

    It 'strips the NULs of UTF-16 output and drops blank lines' {
        $lines = @(ConvertTo-NativeOutputLine -Output @("U`0b`0u`0n`0t`0u`0", '', "`0"))
        Assert-Equal 'Ubuntu' ($lines -join '|')
    }
}

Describe 'Compact-WslDisk waits for WSL to stop, with a deadline' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:compactScript -FunctionName @('ConvertTo-NativeOutputLine', 'Get-RunningWslDistro', 'Wait-WslStopped'))

    It 'counts only registered names, not the no-distro sentence' {
        $running = Get-RunningWslDistro -Line @('There are no running distributions.', "D`0e`0b`0i`0a`0n`0") -Known @('Ubuntu', 'Debian')
        Assert-Equal 'Debian' ($running -join '|')
    }

    It 'returns once the probe lists nothing known' {
        $script:probeCalls = 0
        Wait-WslStopped -Probe { $script:probeCalls++; if ($script:probeCalls -lt 3) { 'Ubuntu' } } -Known @('Ubuntu') -TimeoutSeconds 30 -PollMilliseconds 1
        Assert-Equal 3 $script:probeCalls
    }

    It 'throws after the deadline' {
        Assert-Throws { Wait-WslStopped -Probe { 'Ubuntu' } -Known @('Ubuntu') -TimeoutSeconds 1 -PollMilliseconds 50 } -MessagePattern 'WSL still runs after 1s: Ubuntu'
    }
}

Describe 'Compact-WslDisk native argument scope' {
    It 'passes the resolved distro name instead of the step label to wsl manage' {
        $script:wslCalls = @()
        Invoke-InTestDir {
            param($d)
            . (Get-ScriptFunctionDefinition -ScriptPath $script:compactScript -FunctionName @(
                'ConvertTo-NativeOutputLine',
                'Invoke-NativeStep',
                'Invoke-CompactWslDisk'
            ))
            $vhdx = Join-Path $d 'ext4.vhdx'
            New-Item -ItemType File -Path $vhdx | Out-Null
            function Get-WslRegistry {
                [pscustomobject]@{ Entry = @(); DefaultId = '' }
            }
            function Resolve-WslDistroVhdx {
                param($Entry, $DefaultId, $Distro)
                [pscustomobject]@{ Name = 'Ubuntu-26.04'; Vhdx = $vhdx }
            }
            function Show-VhdxState { param($Label, $Path) }
            function Wait-WslStopped { param($Probe, $Known, $TimeoutSeconds) }
            function Clear-SparseFlag { param($Path, $ReserveGB) }
            function Invoke-DiskpartCompact { param($Path) }
            function wsl.exe {
                $script:wslCalls += , @($args)
                $global:LASTEXITCODE = 0
            }
            Invoke-CompactWslDisk -Distro '' -ReserveGB 5 -ShutdownTimeoutSeconds 1
        }
        Assert-Equal 2 $script:wslCalls.Count
        Assert-Equal '--shutdown' ($script:wslCalls[0] -join ' ')
        Assert-Equal '--manage Ubuntu-26.04 --set-sparse true' ($script:wslCalls[1] -join ' ')
    }
}

Describe 'Compact-WslDisk refuses a UNC-hosted entry point' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:compactScript -FunctionName 'Assert-LocalScriptPath')

    It 'refuses both WSL UNC forms' {
        $bs = [string][char]92
        $localhost = $bs + $bs + (@('wsl.localhost', 'Ubuntu-26.04', 'home', 'jonas', 'repo') -join $bs)
        $legacy = $bs + $bs + (@('wsl$', 'Ubuntu-26.04', 'home', 'jonas', 'repo') -join $bs)
        $upper = $bs + $bs + (@('WSL.LOCALHOST', 'Ubuntu-26.04', 'home', 'jonas', 'repo') -join $bs)
        Assert-Throws { Assert-LocalScriptPath $localhost } -MessagePattern 'local Windows drive'
        Assert-Throws { Assert-LocalScriptPath $legacy } -MessagePattern 'local Windows drive'
        Assert-Throws { Assert-LocalScriptPath $upper } -MessagePattern 'local Windows drive'
    }

    It 'accepts local Windows and Linux paths' {
        $bs = [string][char]92
        $local = 'C:' + $bs + (@('GitHub', 'ANTfrastructure', 'windows', 'scripts', 'host') -join $bs)
        Assert-LocalScriptPath $local
        Assert-LocalScriptPath '/home/jonas/ANTfrastructure-parser-fix/windows/scripts/host'
    }

    It 'guards the script root before importing host modules' {
        $text = Get-RepoText $script:compactScript
        $guard = $text.IndexOf('Assert-LocalScriptPath -ScriptRoot $PSScriptRoot', [StringComparison]::Ordinal)
        $import = $text.IndexOf('Import-Module (Join-Path $scriptAssetRoot', [StringComparison]::Ordinal)
        Assert-True ($guard -ge 0) 'the entry point must call Assert-LocalScriptPath'
        Assert-True ($import -gt $guard) 'the UNC guard must run before module import'
    }
}
