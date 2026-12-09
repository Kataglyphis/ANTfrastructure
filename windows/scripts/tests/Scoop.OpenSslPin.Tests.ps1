#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: scoop installing the pinned manifest, an S3-signed mirror read, an unreachable mirror, or a built base.
$script:moduleDir = Join-Path $PSScriptRoot '..\modules'
Import-Module (Join-Path $script:moduleDir 'WindowsScripts.Shared.psm1') -DisableNameChecking
Import-Module (Join-Path $script:moduleDir 'WindowsInstaller.Common.psm1') -DisableNameChecking
Import-Module (Join-Path $script:moduleDir 'WindowsBuildDriver.Common.psm1') -DisableNameChecking

foreach ($fn in 'Get-ScoopCacheFile', 'ConvertTo-PinnedOpenSslManifest') {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Install-ScoopTools.ps1' -FunctionName $fn)
}

$script:x64Sha = 'e3a54837735bdab319ab46de7a3473dca6ad1d8efcec12065b48034557ee6f79'
$script:armSha = 'DD5C4CFD54935E93B4F5F17C1AAB3FA174C42BF71580DCF8D8DBAFC08C55D57D'
$script:pin = Get-OpenSslPin -Version '4.1.1' -X64Sha256 $script:x64Sha -Arm64Sha256 $script:armSha

# Runs Save-PinnedAsset against a file:// mirror and upstream whose bytes a case sets; an empty Mirror leaves no mirror copy.
function Invoke-MirrorCase {
    param([string]$Mirror, [string]$Upstream)
    $dir = New-TestDir -Prefix 'asset-mirror-'
    try {
        $name = 'Win64OpenSSL-4_1_1.exe'
        $sha = (Get-FileHash -InputStream ([IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes('payload')))).Hash.ToLowerInvariant()
        $upstreamFile = Join-Path $dir "upstream/$name"
        $null = New-Item -ItemType Directory -Force -Path (Split-Path $upstreamFile)
        if ($Mirror) {
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $dir "mirror/$sha")
            [IO.File]::WriteAllText((Join-Path $dir "mirror/$sha/$name"), $Mirror)
        }
        [IO.File]::WriteAllText($upstreamFile, $Upstream)
        $url = [Uri]::new($upstreamFile, [UriKind]::Absolute).AbsoluteUri
        $out = Join-Path $dir 'out/asset.exe'
        $save = { Save-PinnedAsset -Url $url -Sha256 $sha -Destination $out 6>&1 }.GetNewClosure()
        $log = Invoke-WithEnv @{ KATAGLYPHIS_ASSET_MIRROR_URL = [Uri]::new((Join-Path $dir 'mirror'), [UriKind]::Absolute).AbsoluteUri } $save
        [pscustomobject]@{ Bytes = [IO.File]::ReadAllText($out); Log = ($log -join "`n"); Miss = "asset-mirror| miss $sha $url file" }
    } finally { Remove-TestDir -Path $dir }
}

Describe 'OpenSSL on Windows: pinned in versions.env, fetched through the asset mirror' {

    It 'derives both slproweb installers from the pin, and refuses a malformed pin by its key' {
        Assert-Equal 'https://slproweb.com/download/Win64OpenSSL-4_1_1.exe' $script:pin.Assets['64bit'].Url
        Assert-Equal 'https://slproweb.com/download/Win64ARMOpenSSL-4_1_1.exe' $script:pin.Assets['arm64'].Url
        Assert-Equal $script:armSha.ToLowerInvariant() $script:pin.Assets['arm64'].Sha256
        Assert-Throws { Get-OpenSslPin -Version '' -X64Sha256 $script:x64Sha -Arm64Sha256 $script:armSha } -MessagePattern 'OPENSSL_WINDOWS_VERSION must be'
        Assert-Throws { Get-OpenSslPin -Version '4.1.1' -X64Sha256 'abc' -Arm64Sha256 $script:armSha } -MessagePattern 'OPENSSL_WINDOWS_X64_EXE_SHA256 must be'
        Assert-Throws { Get-OpenSslPin -Version '4.1.1' -X64Sha256 $script:x64Sha -Arm64Sha256 '' } -MessagePattern 'OPENSSL_WINDOWS_ARM64_EXE_SHA256 must be'
    }

    It 'takes a matching mirror copy without upstream, logs the miss line fill-asset-mirror.sh reads, and drops a tampered copy' {
        $hit = Invoke-MirrorCase -Mirror 'payload' -Upstream 'upstream must not be read'
        Assert-Equal 'payload' $hit.Bytes 'a hit never reads upstream'
        Assert-Match 'asset-mirror\| hit Win64OpenSSL-4_1_1\.exe' $hit.Log
        $miss = Invoke-MirrorCase -Mirror '' -Upstream 'payload'
        Assert-Equal 'payload' $miss.Bytes
        Assert-True $miss.Log.Contains($miss.Miss) "the miss line: $($miss.Miss)"
        $tampered = Invoke-MirrorCase -Mirror 'tampered' -Upstream 'payload'
        Assert-Equal 'payload' $tampered.Bytes 'upstream replaces a tampered mirror copy'
        Assert-Match 'failed its checksum -- fetching upstream' $tampered.Log
        Assert-Throws { Invoke-MirrorCase -Mirror 'tampered' -Upstream 'tampered too' } -MessagePattern 'SHA256 mismatch'
    }

    It 'pins the bucket manifest to the version and x64 installer, keeping its install steps' {
        $bucket = '{"version":"4.2.0","architecture":{"64bit":{"url":"u","hash":"h"},"arm64":{"url":"a","hash":"b"}},' +
            '"innosetup":true,"env_set":{"OPENSSL_ROOT_DIR":"$dir"},"checkver":{},"autoupdate":{}}'
        $m = ConvertTo-PinnedOpenSslManifest -BucketManifest $bucket -SslPin $script:pin
        Assert-Equal '4.1.1' $m.version
        Assert-Equal '64bit' (@($m.architecture.PSObject.Properties.Name) -join ',')
        Assert-Equal $script:pin.Assets['64bit'].Url $m.architecture.'64bit'.url
        Assert-Equal $script:x64Sha $m.architecture.'64bit'.hash
        Assert-Equal '$dir' $m.env_set.OPENSSL_ROOT_DIR
        Assert-False ([bool]$m.PSObject.Properties['autoupdate']) 'scoop cannot regenerate the manifest from its template'
        Assert-Throws { ConvertTo-PinnedOpenSslManifest -BucketManifest '{"version":"4.2.0","innosetup":true}' -SslPin $script:pin } -MessagePattern 'no longer sets env_set'
    }

    It 'puts the installer where scoop''s cache looks for it' {
        $dir = New-TestDir -Prefix 'scoop-cache-'
        try {
            $file = Get-ScoopCacheFile -CacheDir $dir -App 'openssl' -Version '4.1.1' -Url $script:pin.Assets['64bit'].Url
            Assert-Equal 'openssl#4.1.1#197c834.exe' (Split-Path -Leaf $file)
        } finally { Remove-TestDir -Path $dir }
    }

    It 'passes the host''s mirror config to buildctl as secrets, and nothing without a URL or when switched off' {
        $dir = New-TestDir -Prefix 'asset-mirror-env-'
        try {
            $file = Join-Path $dir 'asset-mirror.env'
            Set-Content -LiteralPath $file -Value @('ASSET_MIRROR_URL=http://garage:3900/release-assets', 'AWS_ACCESS_KEY_ID=GK1', 'AWS_SECRET_ACCESS_KEY=s3cr3t', 'AWS_REGION=garage')
            $on = Get-BkAssetMirrorConfig -File $file
            Assert-Equal 'http://garage:3900/release-assets' $on.Url
            Assert-Equal 'id=asset_mirror_url,env=KATAGLYPHIS_BK_ASSET_MIRROR_URL id=asset_mirror_key_id,env=KATAGLYPHIS_BK_ASSET_MIRROR_KEY_ID id=asset_mirror_secret,env=KATAGLYPHIS_BK_ASSET_MIRROR_SECRET id=asset_mirror_region,env=KATAGLYPHIS_BK_ASSET_MIRROR_REGION' (@($on.Secrets | Where-Object { $_ -ne '--secret' }) -join ' ')
            Assert-Equal 's3cr3t' $on.SecretEnv['KATAGLYPHIS_BK_ASSET_MIRROR_SECRET']
            Assert-Equal 0 @((Get-BkAssetMirrorConfig -File $file -Switch 'off').Secrets).Count
            Set-Content -LiteralPath $file -Value 'AWS_ACCESS_KEY_ID=GK1'
            $none = Get-BkAssetMirrorConfig -File $file
            Assert-Equal 0 @($none.Secrets).Count
            Assert-Null $none.SecretEnv['KATAGLYPHIS_BK_ASSET_MIRROR_KEY_ID'] 'a stale key from an earlier run is cleared'
        } finally { Remove-TestDir -Path $dir }
    }
}

Describe 'OpenSSL on Windows: the pin reaches the base' {
    $script:root = Get-RepoRoot

    It 'mounts the mirror secrets on the scoop RUN' {
        $base = Get-Content -Raw (Join-Path $script:root 'windows/Dockerfile.base')
        foreach ($id in 'url', 'key_id', 'secret', 'region') {
            Assert-Match "--mount=type=secret,id=asset_mirror_$id,env=KATAGLYPHIS_ASSET_MIRROR_$($id.ToUpperInvariant())" $base "the scoop RUN mounts asset_mirror_$id"
        }
    }

    It 'installs both architectures from the pin and the x64 one from the pinned manifest' {
        $installer = Get-Content -Raw (Join-Path $script:root 'windows/scripts/host/Install-ScoopTools.ps1')
        Assert-Match 'Get-OpenSslPin -Version \$env:OPENSSL_WINDOWS_VERSION -X64Sha256 \$env:OPENSSL_WINDOWS_X64_EXE_SHA256 -Arm64Sha256 \$env:OPENSSL_WINDOWS_ARM64_EXE_SHA256' $installer
        Assert-Match "(?s)function Install-ScoopPinnedOpenSsl.*Save-PinnedAsset -Url \`$x64\.Url -Sha256 \`$x64\.Sha256 -Destination \`$cached.*Install-ScoopPackage -Package \`$manifestPath" $installer
        Assert-Match "(?s)function Install-ScoopArm64OpenSsl.*Save-PinnedAsset -Url \`$asset\.Url -Sha256 \`$asset\.Sha256" $installer
        Assert-Match 'StartsWith\("OpenSSL \$\(\$SslPin\.Version\) "' $installer 'the installed openssl reports the pin'
    }
}
