#requires -Version 7.0
# The structured log stamps UTC, the clock sccache's own log lines use.

Describe 'Write-StructuredLogEntry stamps UTC' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsInstaller.Common.psm1' -FunctionName 'Write-StructuredLogEntry')

    It 'stamps the current UTC time, not the local clock with a Z' {
        Invoke-InTestDir { param($dir)
            $file = Join-Path $dir 'structured.log'
            Write-StructuredLogEntry -Context ([pscustomobject]@{ StructuredLogFile = $file }) -Text 'probe' 6>$null
            $stamp = (Get-Content -LiteralPath $file -TotalCount 1).Substring(0, 19)
            $parsed = [datetime]::ParseExact($stamp, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
            $skew = [Math]::Abs(($parsed - [datetime]::UtcNow).TotalSeconds)
            Assert-True ($skew -lt 120) "the stamp $stamp is $([int]$skew) s off the UTC clock"
        }
    }
}
