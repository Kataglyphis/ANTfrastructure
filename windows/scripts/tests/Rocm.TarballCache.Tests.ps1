#requires -Version 7.0
# The ROCm tarball lives on a cache mount; see docs/windows-build-resources.md § The 20 GB RUN scratch.

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.DockerFixtures.psm1') -DisableNameChecking

Describe 'Dockerfile.rocm: the tarball stays out of the RUN scratch' {
    $df = Get-Content -Raw (Join-Path (Get-RepoRoot) 'windows\Dockerfile.rocm')

    It 'keeps the tarball on a cache mount and extracts the tree into the layer (mutation)' {
        $run = [regex]::Match($df, '(?ms)^RUN (--mount=\S+) `\s+& ''C:\\temp\\scripts\\Install-Rocm\.ps1''([^\r\n]*)')
        Assert-True $run.Success 'the ROCm RUN carries one mount'
        Assert-Match '^--mount=type=cache,target=C:\\rocm-tarball-cache,' $run.Groups[1].Value 'the mount is a cache mount'
        Assert-Match "-TarballCacheDir 'C:\\rocm-tarball-cache'\s*$" $run.Groups[2].Value 'the installer downloads onto the mount'
        Assert-Match "-InstallDir 'C:\\TheRock\\build'" $run.Groups[2].Value 'the tree goes into the layer'
    }
}

Describe 'Install-Rocm: the tarball cache' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\host\Install-Rocm.ps1' -FunctionName 'Get-RocmWindowsTarball')
    $script:RocmUrl = 'https://stable.repo.amd.com/rocm/core/tarball/therock-dist-windows-multiarch-10.2.0.tar.gz'

    It 'reuses a cached tarball that matches the pin, and fetches over one that does not (mutation)' {
        Invoke-InTestDir { param($dir)
            $cached = Join-Path $dir 'therock-dist-windows-multiarch-10.2.0.tar.gz'
            Set-Content -LiteralPath $cached -Value 'tarball' -NoNewline
            $pin = (Get-FileHash -Algorithm SHA256 -LiteralPath $cached).Hash.ToLowerInvariant()
            $script:fetched = @()
            $fetch = { param($Source, $Destination, $Pin) $script:fetched += "$Source|$Destination|$Pin" }
            Assert-Equal $cached (Get-RocmWindowsTarball -Url $script:RocmUrl -CacheDir $dir -Sha256 $pin -Fetch $fetch 6>$null) 'the cached path'
            Assert-Equal 0 $script:fetched.Count 'a matching copy is not fetched again'
            $other = 'ab' * 32
            Assert-Equal $cached (Get-RocmWindowsTarball -Url $script:RocmUrl -CacheDir $dir -Sha256 $other -Fetch $fetch 6>$null) 'the same path'
            Assert-Equal "$script:RocmUrl|$cached|$other" ($script:fetched -join ';') 'a mismatching copy is fetched against the pin'
        }
    }

    It 'removes another release''s tarball from the cache and leaves other files alone' {
        Invoke-InTestDir { param($dir)
            $old = Join-Path $dir 'therock-dist-windows-multiarch-10.1.0.tar.gz'
            $keep = Join-Path $dir 'notes.txt'
            Set-Content -LiteralPath $old, $keep -Value 'x'
            [void](Get-RocmWindowsTarball -Url $script:RocmUrl -CacheDir $dir -Sha256 ('ab' * 32) -Fetch { } 6>$null)
            Assert-False (Test-Path -LiteralPath $old) 'the old release is gone'
            Assert-True (Test-Path -LiteralPath $keep) 'an unrelated file stays'
        }
    }
}
