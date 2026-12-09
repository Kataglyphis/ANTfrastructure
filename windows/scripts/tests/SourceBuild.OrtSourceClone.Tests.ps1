#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
# Real disposable Git repositories cover identity, fallback, shallow recursion and failures; no network, compiler, GPU or image acceptance is covered.

Import-TestRepoModule -Name 'WindowsScripts.Shared', 'WindowsSourceBuild.Common', 'WindowsBuildDriver.Common'
Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.GitFixtures.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'WindowsOrt.SourceFixture.psm1') -ErrorAction Stop

Describe 'Pinned ONNX source clone' {
    It 'binds both unchanged releases to their independently recorded complete original commits' {
        $versions = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux/scripts/01-core/versions.env')
        $releases = @(Get-OrtSourceFixtureRelease)
        Assert-Equal 2 $releases.Count 'both core and GenAI source contracts'
        Assert-Equal 'VERSION_NUMBER,VERSION_INFO' (($releases | ForEach-Object { $_.VersionFile }) -join ',') 'independent version-file contracts'
        foreach ($release in $releases) {
            Assert-Equal ('v' + $release.Version) $versions[$release.VersionKey] 'unchanged reviewed release'
            Assert-Equal $release.Commit $versions[$release.Pin] 'full original release identity'
        }
    }

    It 'executes the shared fixture exercise for both release identities in order' {
        $visited = [Collections.Generic.List[string]]::new()
        Invoke-OrtSourceVariantFixture -Exercise ({
            param($fixture)
            $visited.Add($fixture.Options.Version)
        }.GetNewClosure())
        Assert-Equal '1.31.1,0.19.0' ($visited -join ',') 'both release callbacks execute'
    }

    It 'uses the primary release and never needs the invalid fallback' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly {
            param($fixture)
            $fixture.Options.FallbackRepoUrl = Join-Path $fixture.Directory 'must not be used'
            $expectedFile = if ($fixture.Options.Version -eq '0.19.0') { 'VERSION_INFO' } else { 'VERSION_NUMBER' }
            Assert-Equal $expectedFile $fixture.Options.VersionFile 'release-specific version file reaches the fixture'
            Assert-Equal $true (Invoke-OrtFixtureClone -Fixture $fixture) 'primary source accepted'
            Assert-OrtSourceFixtureCheckout -Fixture $fixture
        }
    }
    It 'recovers the exact commit without requiring a mirror tag or full history' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly {
            param($fixture)
            $fixture.Options.RepoUrl = Join-Path $fixture.Directory 'missing primary'
            $null = Invoke-TestGitCommand -Path $fixture.Repo -ArgumentList @('tag', '-d', "v$($fixture.Options.Version)")
            Assert-Equal $true (Invoke-OrtFixtureClone -Fixture $fixture) 'fallback source accepted'
            Assert-OrtSourceFixtureCheckout -Fixture $fixture -Shallow
        }
    }
    It 'tries each fallback in order and takes the first that serves the pinned commit' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly {
            param($fixture)
            $fixture.Options.RepoUrl = Join-Path $fixture.Directory 'missing primary'
            $fixture.Options.FallbackRepoUrl = @((Join-Path $fixture.Directory 'missing mirror'), $fixture.Repo)
            Assert-Equal $true (Invoke-OrtFixtureClone -Fixture $fixture) 'the fork after a missing mirror recovers the commit'
            Assert-OrtSourceFixtureCheckout -Fixture $fixture -Shallow
        }
    }
    It 'puts the tool-pins.env mirror before each fork and refuses a build without it' {
        $pins = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux/scripts/01-core/tool-pins.env')
        $cases = @(
            @{ Name = 'onnxruntime'; Key = 'ONNXRUNTIME_MIRROR_REPO'; Fork = 'https://github.com/ROCm/onnxruntime.git' },
            @{ Name = 'onnxruntime-genai'; Key = 'ONNXRUNTIME_GENAI_MIRROR_REPO'; Fork = 'https://github.com/CodeLinaro/onnxruntime-genai.git' },
            @{ Name = 'onnxruntime-extensions'; Key = 'ONNXRUNTIME_EXTENSIONS_MIRROR_REPO'; Fork = 'https://github.com/CodeLinaro/onnxruntime-extensions.git' }
        )
        foreach ($case in $cases) {
            Assert-Match "^https://github\.com/Kataglyphis/$($case.Name)\.git$" $pins[$case.Key] "$($case.Key) names our mirror"
            $urls = Invoke-WithEnv @{ $case.Key = $pins[$case.Key] } { Get-OrtSourceFallbackRepoUrl -Name $case.Name }.GetNewClosure()
            Assert-Equal "$($pins[$case.Key]) $($case.Fork)" (@($urls) -join ' ') "$($case.Name): mirror first, fork kept"
            Invoke-WithEnv @{ $case.Key = $null } {
                Assert-Throws { Get-OrtSourceFallbackRepoUrl -Name $case.Name } -MessagePattern "$($case.Key) is unset"
            }.GetNewClosure()
        }
    }
    It 'forwards each mirror key from tool-pins.env to the stage that clones it' {
        $root = Get-RepoRoot
        $driver = Get-Content -LiteralPath (Join-Path $root 'windows/Build-Buildkit.ps1') -Raw
        Assert-Match "-Target 'media-core-built-onnx'[^\n]*-Name 'DIRECTML_NUPKG_SHA256', 'ONNXRUNTIME_MIRROR_REPO'" $driver 'ORT and its QNN core clone'
        Assert-Match "-Target 'media-core-built' [^\n]*-Name 'ONNXRUNTIME_GENAI_MIRROR_REPO', 'ONNXRUNTIME_EXTENSIONS_MIRROR_REPO'" $driver 'GenAI and extensions clones'
        $genaiBuild = Get-Content -LiteralPath (Join-Path $root 'windows/scripts/build/Build-OnnxGenaiFromSource.ps1') -Raw
        Assert-Match "onnxruntime-extensions\.git' -FallbackRepoUrl \(Get-OrtSourceFallbackRepoUrl -Name onnxruntime-extensions\)" $genaiBuild 'extensions clone tries our mirror'
        $declared = Get-TestDockerfileStageFacts -Path (Join-Path $root 'windows/Dockerfile.media-builder')
        $forwarded = [regex]::Matches($driver, "-Target '(?<stage>[^']+)'[^\n]*?-Name (?<keys>'[A-Z0-9_]+'(?:, '[A-Z0-9_]+')*)")
        $checked = foreach ($stage in $forwarded) {
            foreach ($key in [regex]::Matches($stage.Groups['keys'].Value, '[A-Z0-9_]+_MIRROR_REPO').Value) {
                Assert-Equal 1 @($declared[$stage.Groups['stage'].Value].Args | Where-Object { $_ -ceq $key }).Count "$($stage.Groups['stage'].Value) declares $key for its clone"
                $key
            }
        }
        $mirrors = (ConvertFrom-VersionsEnv -Path (Join-Path $root 'linux/scripts/01-core/tool-pins.env')).Keys | Where-Object { $_ -like '*_MIRROR_REPO' }
        Assert-Equal ((@($mirrors) | Sort-Object) -join ',') ((@($checked) | Sort-Object) -join ',') 'every tool-pins.env mirror reaches a stage that declares it'
    }
    It 'retains three primary attempts before using the pinned fallback' {
        Invoke-OrtSourceFixture {
            param($fixture)
            $cloneArguments = $fixture.Options
            $cloneArguments.Remove('MaxAttempts')
            $cloneArguments.RepoUrl = Join-Path $fixture.Directory 'missing primary'
            $warnings = @()
            $null = Invoke-OrtSourceClone @cloneArguments -WarningVariable warnings 3>$null
            Assert-Equal 4 $warnings.Count 'two retry diagnostics, the primary failure and the one fallback fetch'
            Assert-Match 'after 3 attempts' $warnings[2].ToString() 'original primary failure retained'
            Assert-Match ([regex]::Escape($fixture.Repo)) $warnings[3].ToString() 'the fallback that was tried is named'
        }
    }
    It 'refuses invalid commit, release and version-file selectors before changing an existing destination' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly -Payload '1.31.1' -Exercise {
            param($fixture)
            Write-TestFileTree -Root $fixture.Options.SourceDir -Files @{ 'keep.txt' = 'unchanged' }
            $invalid = @(
                @{ Name = 'ExpectedCommit'; Values = @('', '6af1a93', ('F' * 40)) },
                @{ Name = 'Version'; Values = @('v1.31.1') },
                @{ Name = 'VersionFile'; Values = @('payload.txt') }
            )
            if ($fixture.PinnedOnly) { $invalid = @($invalid | Where-Object Name -EQ 'ExpectedCommit') }
            foreach ($option in $invalid) {
                $original = $fixture.Options[$option.Name]
                foreach ($value in $option.Values) {
                    $fixture.Options[$option.Name] = $value
                    Assert-FileUnchanged -Path (Join-Path $fixture.Options.SourceDir 'keep.txt') -Action {
                        Assert-Throws { Invoke-OrtFixtureClone -Fixture $fixture }
                    }
                }
                $fixture.Options[$option.Name] = $original
            }
            Assert-Throws {
                Assert-OrtSourceIdentity -SourceDir $fixture.Repo -Version '1.31.1' -ExpectedCommit $fixture.Commit -VersionFile 'payload.txt'
            }
        }
    }
    It 'refuses a primary tag whose commit differs from the pin' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly {
            param($fixture)
            $fixture.Options.ExpectedCommit = '0' * 40
            Assert-Throws { Invoke-OrtFixtureClone -Fixture $fixture } -MessagePattern 'ONNX source commit mismatch'
        }
    }
    It 'retains a failed fallback fetch instead of reporting a clone' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly {
            param($fixture)
            $fixture.Options.RepoUrl = Join-Path $fixture.Directory 'missing primary'
            $fixture.Options.ExpectedCommit = '0' * 40
            Assert-Throws { Invoke-OrtFixtureClone -Fixture $fixture } -MessagePattern 'Pinned ONNX fallback failed'
        }
    }
    It 'refuses a matching commit with the wrong release version' {
        Invoke-OrtSourceVariantFixture -WrongVersion -Exercise {
            param($fixture)
            Assert-Throws { Invoke-OrtFixtureClone -Fixture $fixture } -MessagePattern 'ONNX source version mismatch'
        }
    }
    It 'stages the actual pinned submodule through the fallback' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly {
            param($fixture)
            Add-OrtSourceFixtureSubmodule -Fixture $fixture
            Assert-Equal $true (Invoke-OrtFixtureClone -Fixture $fixture) 'recursive source accepted'
            Assert-Equal 'pinned child' (Get-Content -LiteralPath (Join-Path $fixture.Options.SourceDir 'dependency/payload.txt') -Raw) 'submodule payload present'
        }
    }
    It 'refuses a submodule fetch failure even when the root commit matches' {
        Invoke-OrtSourceVariantFixture -IncludePinnedOnly {
            param($fixture)
            Add-OrtSourceFixtureSubmodule -Fixture $fixture -Missing
            Assert-Throws { Invoke-OrtFixtureClone -Fixture $fixture } -MessagePattern 'Pinned ONNX fallback failed'
        }
    }
    It 'checks each original source unconditionally before its own patch entry point' {
        $genai = 'Invoke-OrtSourceClone -SourceDir $SourceDir -Version $OnnxGenAiVersion -ExpectedCommit $env:ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT' +
            ' -RepoUrl ''https://github.com/microsoft/onnxruntime-genai.git'' -FallbackRepoUrl (Get-OrtSourceFallbackRepoUrl -Name onnxruntime-genai) -VersionFile ''VERSION_INFO'''
        $scripts = @(
            @{ Path = 'windows/scripts/build/Build-OnnxFromSource.ps1'; Patch = 'Invoke-OrtSourcePatches'
                Clone = 'Invoke-OrtSourceClone -SourceDir $SourceDir -Version $OnnxVersion -ExpectedCommit $env:ONNXRUNTIME_WINDOWS_SOURCE_COMMIT' },
            @{ Path = 'windows/scripts/build/Build-OnnxGenaiFromSource.ps1'; Patch = 'Install-GenaiSourcePatches'; Clone = $genai }
        )
        foreach ($source in $scripts) {
            $commands = @('Invoke-OrtSourceClone', $source.Patch)
            $null = Get-TestScriptCommandMap -ScriptPath $source.Path -Name $commands -Order $commands `
                -UnconditionalText @{ 'Invoke-OrtSourceClone' = $source.Clone }
        }
    }
}
