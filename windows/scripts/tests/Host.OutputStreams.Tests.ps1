# NOT covered: a script outside windows/scripts/host, a Dockerfile-run script also run on the host, or a native tool writing to the console.

Describe 'Host scripts keep their output in the streams' {
    It 'never sends a host-run script''s output past the streams with Out-Host' {
        $root = Get-RepoRoot
        $dockerText = @(Get-ChildItem -LiteralPath (Join-Path $root 'windows') -Filter 'Dockerfile*' -File |
            ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
        # A script a Dockerfile runs writes to the build log, where Out-Host is captured.
        $hostRun = @(Get-ChildItem -LiteralPath (Join-Path $root 'windows/scripts/host') -Filter '*.ps1' -File |
            Where-Object { $dockerText -notmatch ('scripts[\\/]host[\\/]' + [regex]::Escape($_.Name)) })
        Assert-True ($hostRun.Count -ge 30) 'the scan covers the host scripts, not an empty folder'
        $offenders = @($hostRun | Where-Object { Select-String -LiteralPath $_.FullName -Pattern '\|\s*Out-Host\b' -Quiet } |
            ForEach-Object Name)
        Assert-Equal '' ($offenders -join ', ') 'an elevated run is read back from its *>&1 log file'
    }
}
