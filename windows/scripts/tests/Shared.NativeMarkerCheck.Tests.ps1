#requires -Version 7.0
# Real pwsh children cover the exit code and the marker line; what the checked command proves is its caller's business.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsScripts.Shared.psm1')

# Top level, not BeforeAll: the Linux mutation shards carry no Pester and skip a suite that uses it.
$script:pwsh = (Get-Process -Id $PID).Path

Describe 'Shared native marker check' {
    It 'passes when the command exits 0 and prints the marker' {
        Invoke-NativeMarkerCheck -Command { & $script:pwsh -NoProfile -Command "'noise'; 'MARK ok'" } -Pattern '^MARK ok$' -Failure 'no mark'
    }

    It 'fails a zero exit without the marker, and a marker with a non-zero exit' {
        Assert-Throws { Invoke-NativeMarkerCheck -Command { & $script:pwsh -NoProfile -Command "'MARK okay'" } -Pattern '^MARK ok$' -Failure 'no mark' } -MessagePattern '^no mark \(exit 0\)$'
        Assert-Throws { Invoke-NativeMarkerCheck -Command { & $script:pwsh -NoProfile -Command "'MARK ok'; exit 3" } -Pattern '^MARK ok$' -Failure 'no mark' } -MessagePattern '^no mark \(exit 3\)$'
    }
}

Describe 'Shared required-path check' {
    It 'names the first missing path with the reason, and passes when all exist' {
        Invoke-InTestDir { param($dir)
            Assert-RequiredPath -Path $dir -Reason 'unused'
            $missing = Join-Path $dir 'absent.py'
            Assert-Throws { Assert-RequiredPath -Path $dir, $missing -Reason 'the gate needs it' } -MessagePattern ([regex]::Escape("No ${missing}: the gate needs it"))
        }
    }
}
