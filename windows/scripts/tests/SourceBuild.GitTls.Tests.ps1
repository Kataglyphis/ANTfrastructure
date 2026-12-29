#requires -Version 7.0
# No build turns off git's certificate check; NOT covered: a tool that checks no certificate by its own default, or an image's git config.

Describe 'git checks certificates in every Windows build' {
    It 'finds no switch that turns the check off' {
        $root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
        $files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Include '*.ps1', '*.psm1', 'Dockerfile*' |
            Where-Object { $_.FullName -notlike (Join-Path $PSScriptRoot '*') })
        Assert-True ($files.Name -contains 'Build-GstreamerFromSource.ps1') 'the scan reads the build scripts'
        $found = @($files | Select-String -Pattern 'GIT_SSL_NO_VERIFY', 'sslVerify\s*[= ]\s*["'']?(false|0)')
        Assert-Equal '' (@($found | ForEach-Object { "$($_.Filename):$($_.LineNumber)" }) -join ', ') 'an unchecked download can carry foreign code into the image'
    }
}
