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

    It 'needs the holes plus the reserve' {
        $room = Get-SparseClearRoom -LengthBytes 700GB -AllocatedBytes 300GB -FreeBytes 405GB -ReserveBytes 5GB
        Assert-Equal ([long]400GB) $room.HoleBytes
        Assert-Equal ([long]405GB) $room.NeedBytes
        Assert-True $room.Ok 'exactly enough room passes'
    }

    It 'refuses one byte short' {
        $room = Get-SparseClearRoom -LengthBytes 700GB -AllocatedBytes 300GB -FreeBytes (405GB - 1) -ReserveBytes 5GB
        Assert-False $room.Ok 'one byte short must refuse'
    }

    It 'counts no holes when the file is fully allocated' {
        $room = Get-SparseClearRoom -LengthBytes 100GB -AllocatedBytes 120GB -FreeBytes 5GB -ReserveBytes 5GB
        Assert-Equal ([long]0) $room.HoleBytes
        Assert-True $room.Ok
    }
}

Describe 'Compact-WslDisk treats native stderr as output and lets the exit code decide' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:compactScript -FunctionName @('ConvertTo-NativeOutputLine', 'Invoke-NativeStep'))
    $pwshPath = (Get-Process -Id $PID).Path

    It 'passes a zero exit code with a stderr line under ErrorActionPreference Stop' {
        $ErrorActionPreference = 'Stop'
        $shown = Invoke-NativeStep -Name 'probe' -Command {
            & $pwshPath -NoProfile -Command "[Console]::Error.WriteLine('Sparse VHDs are experimental'); exit 0"
        } 6>&1
        Assert-Match 'Sparse VHDs are experimental' ($shown -join "`n")
        Assert-Match 'probe exit code: 0' ($shown -join "`n")
    }

    It 'keeps going past an error record on stderr, as Windows PowerShell 5.1 wraps a native stderr line' {
        $ErrorActionPreference = 'Stop'
        $shown = Invoke-NativeStep -Name 'probe' -Command {
            Write-Error 'Sparse VHDs are experimental'
            $global:LASTEXITCODE = 0
        } 6>&1
        Assert-Match 'Sparse VHDs are experimental' ($shown -join "`n")
        Assert-Match 'probe exit code: 0' ($shown -join "`n")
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

Describe 'Compact-WslDisk runs under Windows PowerShell 5.1' {
    $path = Join-Path (Get-RepoRoot) $script:compactScript
    $content = Get-Content -LiteralPath $path -Raw

    It 'tokenizes with the 5.1-compatible parser' {
        $parseErrors = $null
        $null = [System.Management.Automation.PSParser]::Tokenize($content, [ref]$parseErrors)
        Assert-Equal 0 @($parseErrors).Count "first error: $(@($parseErrors) | Select-Object -First 1 | ForEach-Object { $_.Message })"
    }

    It 'does not demand PowerShell 7' {
        Assert-True ($content -notmatch '#requires\s+-Version\s+7') 'a fresh Administrator shell is 5.1, which would refuse the script'
        Assert-Match '(?m)^#requires -Version 5\.1' $content
    }

    It 'uses no PS7-only operators' {
        Assert-True ($content -notmatch '\$\w+\?\.') 'null-conditional member access'
        Assert-True ($content -notmatch '\?\?') 'null-coalescing'
        Assert-True ($content -notmatch '\s&&\s|\s\|\|\s') 'pipeline chain operators'
    }
}
