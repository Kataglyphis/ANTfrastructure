#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the live static.rust-lang.org download, rustup-init itself or a built base image.
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsScripts.Shared.psm1') -DisableNameChecking

$script:rustScript = 'windows/scripts/host/Install-RustToolchain.ps1'
. (Get-ScriptFunctionDefinition -ScriptPath $script:rustScript -FunctionName 'Save-PinnedRustupInit')
$script:pins = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')

# Serves static.rust-lang.org from a file:// tree through the real download helper, one attempt, no backoff.
function Invoke-DownloadWithRetry {
    param($Url, $DestinationPath, $Description, $ExpectSignature, $ExpectedSha256)
    $script:rustupCall = $PSBoundParameters
    $local = $Url -replace '^https://static\.rust-lang\.org/', $script:serverUri
    WindowsScripts.Shared\Invoke-DownloadWithRetry -Url $local -DestinationPath $DestinationPath -Description $Description `
        -ExpectSignature $ExpectSignature -ExpectedSha256 $ExpectedSha256 -MaxAttempts 1 -InitialDelaySeconds 0
}

function Invoke-RustupInitCase {
    param([string]$Version = '1.29.3', [string]$Sha256)
    $dir = New-TestDir -Prefix 'rustup-init-'
    try {
        $served = Join-Path $dir "server/rustup/archive/1.29.3/x86_64-pc-windows-msvc/rustup-init.exe"
        $null = New-Item -ItemType Directory -Force -Path (Split-Path $served)
        [IO.File]::WriteAllText($served, 'MZ fixture rustup-init')
        $script:servedSha = (Get-FileHash -Algorithm SHA256 -LiteralPath $served).Hash.ToLowerInvariant()
        $script:serverUri = [Uri]::new((Join-Path $dir 'server') + [IO.Path]::DirectorySeparatorChar, [UriKind]::Absolute).AbsoluteUri
        $script:rustupCall = $null
        $out = Join-Path $dir 'temp/rustup-init.exe'
        $sha = if ($PSBoundParameters.ContainsKey('Sha256')) { $Sha256 } else { $script:servedSha }
        $err = $null
        try { Save-PinnedRustupInit -Version $Version -Sha256 $sha -DestinationPath $out 6>$null } catch { $err = $_.Exception.Message }
        [pscustomobject]@{ Error = $err; Call = $script:rustupCall; Saved = (Test-Path -LiteralPath $out) }
    } finally { Remove-TestDir -Path $dir }
}

Describe 'Install-RustToolchain: rustup-init.exe pinned by version and SHA256' {

    It 'fetches the RUSTUP_VERSION archive with the MZ signature and the pin, never win.rustup.rs' {
        $ok = Invoke-RustupInitCase
        Assert-Null $ok.Error 'a matching download succeeds'
        Assert-True $ok.Saved 'the verified exe stays for rustup-init to run'
        Assert-Equal 'https://static.rust-lang.org/rustup/archive/1.29.3/x86_64-pc-windows-msvc/rustup-init.exe' $ok.Call.Url
        Assert-Equal 'MZ' $ok.Call.ExpectSignature
        Assert-Equal $script:servedSha $ok.Call.ExpectedSha256 'the pin is checked inside the retry loop'
        Assert-False ((Get-RepoText $script:rustScript) -match 'win\.rustup\.rs/') 'the moving installer URL is gone'
    }

    It 'refuses a hash mismatch and leaves no exe behind to execute' {
        $bad = Invoke-RustupInitCase -Sha256 ('0' * 64)
        Assert-Match 'SHA256 mismatch' $bad.Error
        Assert-False $bad.Saved 'a mismatched exe is deleted, so nothing can run it'
    }

    It 'refuses an unset or malformed pin before any download' {
        foreach ($case in @(@{ V = ''; S = ('a' * 64); P = 'RUSTUP_VERSION' }, @{ V = 'latest'; S = ('a' * 64); P = 'RUSTUP_VERSION' },
                @{ V = '1.29.3'; S = ''; P = 'RUSTUP_INIT_WIN_X64_SHA256' }, @{ V = '1.29.3'; S = 'abc'; P = 'RUSTUP_INIT_WIN_X64_SHA256' })) {
            $r = Invoke-RustupInitCase -Version $case.V -Sha256 $case.S
            Assert-Match $case.P $r.Error "refused by $($case.P)"
            Assert-Null $r.Call 'nothing was fetched'
        }
    }

    It 'downloads unconditionally before rustup-init runs, outside its try' {
        $map = Get-TestScriptCommandMap -ScriptPath $script:rustScript -Name 'Save-PinnedRustupInit', 'Invoke-RustProcessWithHeartbeat' `
            -TextContains @{ 'Invoke-RustProcessWithHeartbeat' = "-Description 'rustup-init'" } -Order 'Save-PinnedRustupInit', 'Invoke-RustProcessWithHeartbeat'
        Assert-True (Test-TestAstUnconditional -Node $map['Save-PinnedRustupInit']) 'the download is a top-level statement'
        Assert-Null (Get-TestAstAncestor -Node $map['Save-PinnedRustupInit'] -Type ([Management.Automation.Language.TryStatementAst]) -First) 'no catch can swallow a refusal'
    }
}

Describe 'Install-RustToolchain: the rustup pins come from versions.env' {

    It 'passes RUSTUP_VERSION and RUSTUP_INIT_WIN_X64_SHA256 from the environment' {
        $call = (Get-TestScriptCommands -ScriptPath $script:rustScript -Name 'Save-PinnedRustupInit').Extent.Text
        Assert-Match '-Version \$env:RUSTUP_VERSION\b' $call
        Assert-Match '-Sha256 \$env:RUSTUP_INIT_WIN_X64_SHA256\b' $call
    }

    It 'pins a 64-hex hash and hands both keys from versions.env to the base stage' {
        Assert-Match '^\d+\.\d+\.\d+$' $script:pins['RUSTUP_VERSION']
        Assert-Match '^[0-9a-f]{64}$' $script:pins['RUSTUP_INIT_WIN_X64_SHA256']
        $base = Get-RepoText 'windows\Dockerfile.base'
        $driver = Get-RepoText 'windows\Build-Buildkit.ps1'
        foreach ($key in 'RUSTUP_VERSION', 'RUSTUP_INIT_WIN_X64_SHA256') {
            Assert-True $base.Contains("ARG $key=$($script:pins[$key])") "Dockerfile.base declares $key at the versions.env value"
            Assert-Match "(?m)^\s+$key\s+= Get-Ver '$key'$" $driver "the base stage passes $key from versions.env"
        }
    }
}
