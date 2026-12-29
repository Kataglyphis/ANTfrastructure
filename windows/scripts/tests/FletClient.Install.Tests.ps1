#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Helpers over fakes and the RUN's wiring; flutter on a Windows host and the image build are not covered.

# The message a block throws, or '' when it does not throw: Should -Throw's wildcard rules differ across Pester majors.
function script:Get-ErrorText([scriptblock]$Block) {
    try { & $Block; return '' } catch { return $_.Exception.Message }
}

BeforeAll {
    # In BeforeAll, not at file scope: Pester 6 discovery does not carry file-scope functions into the It blocks.
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/build/Install-FletClient.ps1' -FunctionName @(
            'Get-FletHostArchitecture', 'Get-FletClientTarget', 'Get-FletBuildInputs', 'Get-FlutterFrameworkVersion',
            'Invoke-FletFlutter', 'Invoke-FletPluginPatch', 'Get-FletClangClTargets', 'Invoke-FletWindowsBuild', 'Invoke-FletTrim', 'Get-FletAppArgument', 'Get-FletClientSource', 'Get-AnthologySource', 'Copy-AnthologyTree', 'Get-AnthologyTreeCommit', 'Invoke-FletPubGet', 'Build-FletClient', 'Publish-FletClient'))
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/build/Save-PinnedTarball.ps1' -FunctionName 'Save-PinnedTarball')
    Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsScripts.Shared.psm1') -Force
    Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsTargetArch.Common.psm1') -Force
    $script:work = New-TestDir -Prefix 'flet-client-'

    # A PE header that names the machine and nothing else: enough for the check, not a program.
    function script:New-FakePe([string]$Path, [uint16]$Machine) {
        $bytes = [byte[]]::new(256)
        $bytes[0] = 0x4D; $bytes[1] = 0x5A; $bytes[0x3C] = 0x80
        $bytes[0x80] = 0x50; $bytes[0x81] = 0x45
        $bytes[0x84] = [byte]($Machine -band 0xFF); $bytes[0x85] = [byte](($Machine -shr 8) -band 0xFF)
        New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
        [IO.File]::WriteAllBytes($Path, $bytes)
    }

    function script:New-FlutterBin([string]$Name, [string]$FrameworkVersion) {
        $bin = Join-Path $script:work $Name
        New-Item -ItemType Directory -Path (Join-Path $bin 'cache') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path (Join-Path $bin 'cache') 'flutter.version.json') -Value "{`"frameworkVersion`": `"$FrameworkVersion`"}"
        return $bin
    }

    # What the real flutter leaves for the two builds the installer runs; the windows one carries the machine under test.
    function script:Write-FakeFlutterOutput([string]$ClientDir, [string[]]$Arguments, [uint16]$Machine = 0x8664, [switch]$MsvcPlugin) {
        $line = $Arguments -join ' '
        if ($line -eq 'build windows --release') {
            $rel = Join-Path $ClientDir 'build/windows/x64/runner/Release'
            New-FakePe (Join-Path $rel 'flet.exe') $Machine
            Set-Content -LiteralPath (Join-Path $rel 'flutter_windows.dll') -Value 'dll'
            if ($MsvcPlugin) { New-TestStubPeFile -Path (Join-Path $rel 'share_plus_plugin.dll') -Rich }
        }
        if ($line -eq 'build web --wasm --release') { Write-TestFileTree -Root $ClientDir -Files @{ 'build/web/main.dart.wasm' = 'wasm' } }
    }

    # Build-FletClient for amd64 on an X64 host, against the shared lock.
    function script:Invoke-FletAmd64Build([string]$ClientDir, [string]$Flutter, [string]$Python, [string]$TrimScript, [switch]$ForApp, [string[]]$AppArguments = @()) {
        Build-FletClient -ClientDir $ClientDir -Flutter $Flutter -Python $Python -TrimScript $TrimScript -Lock $script:lock `
            -Target ([pscustomobject]@{ Arch = 'amd64'; PeMachine = [uint16]0x8664; HostArchitecture = 'X64' }) -PatchDir $script:noPatches -PubCache $script:noPatches -ForApp:$ForApp -AppArguments $AppArguments
    }

    function script:New-ScratchDir([string]$Name) {
        $dir = Join-Path $script:work $Name
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        return $dir
    }

    # The lock a reviewer reads is the one pub was given.
    function script:Assert-SameLock([string]$Path) {
        (Get-FileHash -LiteralPath $Path).Hash | Should -Be (Get-FileHash -LiteralPath $script:lock).Hash
    }

    # The release archive's shape: client/ and packages/ are what the build reads.
    $src = Join-Path $script:work 'release-src'
    foreach ($dir in 'flet-9.9.9/client/lib', 'flet-9.9.9/packages/flet') {
        New-Item -ItemType Directory -Path (Join-Path $src $dir) -Force | Out-Null
    }
    Set-Content -LiteralPath (Join-Path $src 'flet-9.9.9/client/pubspec.yaml') -Value 'name: client'
    Set-Content -LiteralPath (Join-Path $src 'flet-9.9.9/packages/flet/pubspec.yaml') -Value 'name: flet'
    Push-Location $script:work
    try { tar -czf 'flet-9.9.9.tar.gz' -C $src 'flet-9.9.9' } finally { Pop-Location }
    $script:archive = Join-Path $script:work 'flet-9.9.9.tar.gz'
    $script:sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $script:archive).Hash
    $script:lock = Join-Path $script:work 'flet-client.pubspec.lock'
    Set-Content -LiteralPath $script:lock -Value 'lock fixture'
    # No patch to apply: the plugin patches have their own Describe.
    $script:noPatches = Join-Path $script:work 'no-patches'
    New-Item -ItemType Directory -Path $script:noPatches -Force | Out-Null
}

AfterAll {
    Remove-TestDir -Path $script:work
}

Describe 'Get-FletClientTarget' {
    It 'maps amd64 and arm64 to their PE machine, on their own host' {
        Mock Get-FletHostArchitecture { 'X64' }
        $amd = Get-FletClientTarget -Arch amd64
        $amd.PeMachine | Should -Be 0x8664
        $amd.HostArchitecture | Should -Be 'X64'
        Mock Get-FletHostArchitecture { 'Arm64' }
        $arm = Get-FletClientTarget -Arch arm64
        $arm.PeMachine | Should -Be 0xAA64
        $arm.HostArchitecture | Should -Be 'Arm64'
    }

    It 'refuses an arch with no Windows client' {
        Get-ErrorText { Get-FletClientTarget -Arch riscv64 } | Should -Match 'no Windows Flet client'
    }

    It 'refuses a target the running host cannot build, before anything is written' {
        Mock Get-FletHostArchitecture { 'Arm64' }
        Get-ErrorText { Get-FletClientTarget -Arch amd64 } | Should -Match 'builds only on a X64 host; this one is Arm64'
    }
}

Describe 'Get-FletBuildInputs' {
    It 'reads the version, the source pin and the Flutter root the image bakes into the environment' {
        $bin = New-FlutterBin 'inputs-env' '3.50.2'
        Invoke-WithEnv @{ FLET_BUILD_VERSION = '9.9.9'; FLET_CLIENT_SOURCE_SHA256 = $script:sha; ANTHOLOGY_COMMIT = 'abc'; ANTHOLOGY_SOURCE_SHA256 = 'def'; FLUTTER_BIN = $bin } {
            $inputs = Get-FletBuildInputs -VersionsEnvPath (Join-Path $script:work 'absent.env')
            $inputs.Version | Should -Be '9.9.9'
            $inputs.Sha256 | Should -Be $script:sha
            $inputs.FlutterBin | Should -Be $bin
            $inputs.AnthologyCommit | Should -Be 'abc'
            $inputs.AnthologySha256 | Should -Be 'def'
        }
    }

    It 'reads the pins from versions.env when the environment has none' {
        $envFile = Join-Path $script:work 'pins.env'
        Set-Content -LiteralPath $envFile -Value @('FLET_BUILD_VERSION=8.8.8', "FLET_CLIENT_SOURCE_SHA256=$script:sha", 'ANTHOLOGY_COMMIT=abc', 'ANTHOLOGY_SOURCE_SHA256=def')
        Invoke-WithEnv @{ FLET_BUILD_VERSION = $null; FLET_CLIENT_SOURCE_SHA256 = $null; ANTHOLOGY_COMMIT = $null; ANTHOLOGY_SOURCE_SHA256 = $null; FLUTTER_BIN = 'unused' } {
            (Get-FletBuildInputs -VersionsEnvPath $envFile).Version | Should -Be '8.8.8'
        }
    }

    It 'refuses a run without the Flutter root the base image bakes' {
        Invoke-WithEnv @{ FLET_BUILD_VERSION = '9.9.9'; FLET_CLIENT_SOURCE_SHA256 = $script:sha; FLUTTER_BIN = $null } {
            Get-ErrorText { Get-FletBuildInputs -VersionsEnvPath (Join-Path $script:work 'absent.env') } | Should -Match 'FLUTTER_BIN is not set'
        }
    }
}

Describe 'Get-FlutterFrameworkVersion' {
    It 'reads frameworkVersion from the SDK record' {
        $bin = New-FlutterBin 'sdk-record' '3.50.2'
        Get-FlutterFrameworkVersion -FlutterBin $bin | Should -Be '3.50.2'
    }
}

Describe 'Get-FletClientSource' {
    BeforeAll {
        Mock Invoke-DownloadWithRetry {
            param($Url, $DestinationPath, $Description, $ExpectedSha256)
            Copy-Item -LiteralPath $script:archive -Destination $DestinationPath
        }
    }

    It 'unpacks the release by its SHA256, keeping client/ and packages/ at the top' {
        $dest = New-TestDir -Prefix 'flet-src-'
        try {
            Get-FletClientSource -Version '9.9.9' -Sha256 $script:sha -WorkDir $dest
            (Join-Path $dest 'client/pubspec.yaml') | Should -Exist
            (Join-Path $dest 'packages/flet/pubspec.yaml') | Should -Exist
            Should -Invoke Invoke-DownloadWithRetry -Times 1 -Exactly -ParameterFilter { $ExpectedSha256 -eq $script:sha }
        } finally { Remove-TestDir -Path $dest }
    }

    It 'unpacks ANThology beside client/, where the trim points the dependency (mutation)' {
        $scratch = New-ScratchDir 'anthology'
        Get-AnthologySource -Commit 'abc' -Sha256 $script:sha -WorkDir $scratch
        Join-Path $scratch 'ANThology/packages/flet/pubspec.yaml' | Should -Exist
        Should -Invoke Invoke-DownloadWithRetry -ParameterFilter { $Url -match '/ANThology/archive/abc\.tar\.gz$' }
    }

    It 'refuses a pin that is not a SHA256 before anything is fetched' {
        $dest = New-TestDir -Prefix 'flet-src-bad-'
        try {
            Get-ErrorText { Get-FletClientSource -Version '9.9.9' -Sha256 'not-a-sha' -WorkDir $dest } | Should -Match 'has no 64-hex SHA256 pin'
            Should -Invoke Invoke-DownloadWithRetry -Times 0 -Exactly -ParameterFilter { $ExpectedSha256 -eq 'not-a-sha' }
        } finally { Remove-TestDir -Path $dest }
    }
}

Describe 'Build-FletClient over fakes' {
    BeforeAll {
        Mock Invoke-FletTrim { param($Python, $TrimScript, $ClientDir) }
        Mock Get-ClangClToolsetEnvironment { @{ LLVMInstallDir = 'C:\fake-llvm'; LLVMToolsVersion = '23' } }
        Mock Invoke-FletFlutter {
            param($Flutter, $ClientDir, $Arguments)
            $script:flutterCalls += ,($Arguments -join ' ')
            $rsp = Join-Path $ClientDir 'Directory.Build.rsp'
            $toolset = if (Test-Path -LiteralPath $rsp) { (Get-Content -Raw -LiteralPath $rsp).Trim() } else { 'none' }
            $script:toolsetSeen += ,"$($Arguments -join ' ')|$toolset|$env:LLVMInstallDir|$env:LLVMToolsVersion"
            Write-FakeFlutterOutput -ClientDir $ClientDir -Arguments $Arguments
        }
    }

    BeforeEach { $script:flutterCalls = @(); $script:toolsetSeen = @() }

    It 'builds the desktop client with the ClangCL toolset on the image''s LLVM, and only that build (mutation)' {
        $client = New-ScratchDir 'client-clangcl'
        $null = Invoke-FletAmd64Build $client 'flutter.bat' 'python3' 'trim-clangcl.py'
        ($script:toolsetSeen | Where-Object { $_ -like 'build windows*' }) | Should -Be 'build windows --release|/p:PlatformToolset=ClangCL|C:\fake-llvm|23'
        ($script:toolsetSeen | Where-Object { $_ -like 'pub get*' }) | Should -Be 'pub get --enforce-lockfile|none||'
        Should -Invoke Get-ClangClToolsetEnvironment -Times 1 -Exactly -ParameterFilter { $Label -eq 'Flet client' }
    }

    It 'refuses a client whose plugin MSVC''s link.exe linked (mutation)' {
        $client = New-ScratchDir 'client-msvc-plugin'
        Mock Invoke-FletFlutter {
            param($Flutter, $ClientDir, $Arguments)
            Write-FakeFlutterOutput -ClientDir $ClientDir -Arguments $Arguments -MsvcPlugin
        }
        Get-ErrorText { Invoke-FletAmd64Build $client 'flutter.bat' 'python3' 'trim-msvc.py' } |
            Should -Match "Flet client: MSVC's linker built share_plus_plugin\.dll, not lld-link"
    }

    It 'trims, locks and builds both clients in order, and returns the Release folder' {
        $client = New-ScratchDir 'client-ok'
        $release = Invoke-FletAmd64Build $client 'flutter.bat' 'python3' 'trim-ok.py'
        $release | Should -Match 'build[\\/]windows[\\/]x64[\\/]runner[\\/]Release$'
        (Join-Path $release 'flet.exe') | Should -Exist
        Assert-SameLock (Join-Path $client 'pubspec.lock')
        ($script:flutterCalls -join '|') | Should -Be 'pub get --enforce-lockfile|build windows --release|build web --wasm --release'
        Should -Invoke Invoke-FletTrim -Times 1 -Exactly -ParameterFilter { $TrimScript -eq 'trim-ok.py' }
    }

    It 'refuses a flet.exe of the other machine, and says both machines' {
        $client = New-ScratchDir 'client-mismatch'
        Mock Invoke-FletFlutter {
            param($Flutter, $ClientDir, $Arguments)
            Write-FakeFlutterOutput -ClientDir $ClientDir -Arguments $Arguments -Machine 0x8664
        }
        $arm = [pscustomobject]@{ Arch = 'arm64'; PeMachine = [uint16]0xAA64; HostArchitecture = 'Arm64' }
        Get-ErrorText { Build-FletClient -ClientDir $client -Flutter 'flutter.bat' -Python 'python3' -TrimScript 'trim-arm.py' -Lock $script:lock -Target $arm -PatchDir $script:noPatches -PubCache $script:noPatches } |
            Should -Match 'is PE machine 0x8664, not 0xAA64'
    }
}

Describe 'Invoke-FletPluginPatch: clang-cl fixes for the plugins the lock pins' {
    BeforeAll {
        $script:pluginLock = Join-Path $script:work 'plugin.pubspec.lock'
        Set-Content -LiteralPath $script:pluginLock -Value @('packages:', '  demo_plugin:', '    dependency: transitive', '    description:',
            '      name: demo_plugin', '    source: hosted', '    version: "1.2.3"', '  other_plugin:', '    version: "9.9.9"')
        # A pub cache holding demo_plugin 1.2.3, and a patch dir holding one patch named -PatchName.
        function script:New-PluginFixture([string]$Name, [string]$PatchName) {
            $root = New-ScratchDir $Name
            Write-TestFileTree -Root (Join-Path $root 'cache\hosted\pub.dev\demo_plugin-1.2.3') -Files @{ 'windows/demo.cpp' = "result->Success(list);`n" }
            $patches = Join-Path $root 'patches'
            $diff = (@('--- a/windows/demo.cpp', '+++ b/windows/demo.cpp', '@@ -1 +1 @@', '-result->Success(list);',
                    '+result->Success(flutter::EncodableValue(list));') -join "`n") + "`n"
            Write-TestFileTree -Root $patches -Files @{ $PatchName = $diff }
            return [pscustomobject]@{ Cache = Join-Path $root 'cache'; Patches = $patches
                Source = Join-Path $root 'cache\hosted\pub.dev\demo_plugin-1.2.3\windows\demo.cpp' }
        }
    }

    # Only the patch named for the version the lock pins reaches the pub cache copy; every other one is refused untouched.
    It '<Patch>: <Outcome> (mutation)' -ForEach @(
        @{ Patch = 'demo_plugin-1.2.3.patch'; Outcome = 'applied'; Why = ''; Source = 'result->Success(flutter::EncodableValue(list));' }
        @{ Patch = 'demo_plugin-1.2.2.patch'; Outcome = 'refused'; Why = 'the lock pins demo_plugin 1\.2\.3; regenerate the patch'; Source = 'result->Success(list);' }
        @{ Patch = 'fix.patch'; Outcome = 'refused'; Why = 'name it <package>-<version>\.patch'; Source = 'result->Success(list);' }
        @{ Patch = 'gone_plugin-1.0.0.patch'; Outcome = 'refused'; Why = 'the lock pins no gone_plugin'; Source = 'result->Success(list);' }
    ) {
        $fx = New-PluginFixture "plugin-$($Patch -replace '\W', '-')" $Patch
        $err = Get-ErrorText { Invoke-FletPluginPatch -PatchDir $fx.Patches -Lock $script:pluginLock -PubCache $fx.Cache 6>$null }
        if ($Why) { $err | Should -Match $Why } else { $err | Should -BeNullOrEmpty }
        (Get-Content -Raw -LiteralPath $fx.Source).Trim() | Should -Be $Source
    }

    It 'ships one patch per plugin version the shared lock pins' {
        $lock = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'linux/scripts/06-packaging/flet-client.pubspec.lock'))
        $shipped = @(Get-ChildItem -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/patches/flet-plugins') -Filter '*.patch' |
                ForEach-Object BaseName | Sort-Object)
        ($shipped -join ' ') | Should -Be 'battery_plus-7.1.1 connectivity_plus-7.3.1 share_plus-13.3.1'
        foreach ($name in $shipped) {
            $package, $version = $name -split '-', 2
            $lock | Should -Match "(?m)^  ${package}:\r?\n(?:    .*\r?\n)*?    version: `"$([regex]::Escape($version))`"" -Because $name
        }
    }

    It 'appends -Wno-error after the project''s own options, where it outranks the template''s /WX (mutation)' {
        ((Get-FletClangClTargets) -join "`n") | Should -Match '<AdditionalOptions>%\(AdditionalOptions\) -Wno-error</AdditionalOptions>'
    }
}

Describe 'An app''s own ANThology' {
    BeforeAll {
        Mock Get-ClangClToolsetEnvironment { @{ LLVMInstallDir = 'C:\fake-llvm'; LLVMToolsVersion = '23' } }
        # flutter and the trim as commands, so the real calls' arguments are what is read.
        function script:Invoke-AppFlutter {
            $tool = @($args | Where-Object { $_ -ne '--suppress-analytics' })
            $script:appCalls += "flutter $tool"
            Write-FakeFlutterOutput -ClientDir (Get-Location).Path -Arguments $tool
            $global:LASTEXITCODE = 0
        }
        function script:Invoke-AppPython {
            $script:appCalls += if ($args -contains '--lock') { "lock check against $(Split-Path $args[-1] -Leaf)" } else { "trim $($args | Select-Object -Skip 4)".Trim() }
            $global:LASTEXITCODE = if ($args -contains '--lock') { $script:lockExit } else { 0 }
        }
    }

    BeforeEach { $script:appCalls = @(); $script:lockExit = 0 }

    It 'resolves with ANThology''s own version, holds pub.dev''s packages to the lock and builds the desktop client alone (mutation)' {
        $client = New-ScratchDir 'client-app'
        $release = Invoke-FletAmd64Build $client 'Invoke-AppFlutter' 'Invoke-AppPython' 'trim-app.py' -ForApp -AppArguments (Get-FletAppArgument -AnthologyTree 'tree' -AppConfig 'app.json' -AppRoot 'repo')
        ($script:appCalls -join '|') | Should -Be 'trim --app app.json --root repo|flutter pub get|lock check against flet-client.pubspec.lock|flutter build windows --release'
        $dest = New-ScratchDir 'app-dest'
        Publish-FletClient -ReleaseDir $release -ClientDir $client -Destination $dest -Stamp 'stamp' -ForApp
        Join-Path $dest 'windows/flet.exe' | Should -Exist
        Join-Path $dest 'web' | Should -Not -Exist
    }

    It 'gives the image''s client no app''s name, and refuses an app''s client without its app.json' {
        @(Get-FletAppArgument -AnthologyTree '' -AppConfig 'app.json' -AppRoot '.').Count | Should -Be 0
        Get-ErrorText { Get-FletAppArgument -AnthologyTree 'tree' -AppConfig '' -AppRoot '.' } | Should -Match 'needs -AppConfig'
    }

    It 'builds nothing when pub resolved a package the lock does not hold (mutation)' {
        $script:lockExit = 1
        Get-ErrorText { Invoke-FletAmd64Build (New-ScratchDir 'client-foreign') 'Invoke-AppFlutter' 'Invoke-AppPython' 'trim-app.py' -ForApp } |
            Should -Match 'pub resolved packages that .*flet-client\.pubspec\.lock does not hold'
        $script:appCalls | Should -Not -Contain 'flutter build windows --release'
    }

    It 'copies the checkout without git''s data and its submodules, names its commit, and refuses a folder that is no checkout (mutation)' {
        $tree = New-ScratchDir 'app-tree'
        Write-TestFileTree -Root $tree -Files @{ 'packages/anthology_flet/pubspec.yaml' = 'name: anthology_flet'; 'lib/anthology.dart' = 'widgets'; 'third_party/README' = 'submodule' }
        & git -C $tree init -q
        & git -C $tree add -A
        & git -C $tree -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=NUL commit -qm fixture
        $into = New-ScratchDir 'app-work'
        Copy-AnthologyTree -Tree $tree -WorkDir $into
        (Get-ChildItem -LiteralPath (Join-Path $into 'ANThology') -Force -Name | Sort-Object) -join ' ' | Should -Be 'lib packages'
        Join-Path $into 'ANThology/packages/anthology_flet/pubspec.yaml' | Should -Exist
        Get-AnthologyTreeCommit -Tree $tree | Should -Be (& git -C $tree rev-parse HEAD)
        Get-ErrorText { Copy-AnthologyTree -Tree (New-ScratchDir 'no-tree') -WorkDir $into } | Should -Match 'is ANThology checked out there'
    }
}

Describe 'Build-FletClient with tools that print' {
    BeforeAll {
        Mock Get-ClangClToolsetEnvironment { @{ LLVMInstallDir = 'C:\fake-llvm'; LLVMToolsVersion = '23' } }
        # Stand-ins that print like flutter and the trim; the real helpers must keep their output out of the result.
        function script:Invoke-ChattyFlutter {
            $tool = @($args | Where-Object { $_ -ne '--suppress-analytics' })
            Write-Output "Running flutter $tool in client..."
            Write-FakeFlutterOutput -ClientDir (Get-Location).Path -Arguments $tool
            $global:LASTEXITCODE = 0
        }
        function script:Invoke-ChattyPython {
            Write-Output 'trimmed 3 files'
            $global:LASTEXITCODE = 0
        }
    }

    It 'returns the Release folder alone when its tools print' {
        $client = New-ScratchDir 'client-chatty'
        $release = Invoke-FletAmd64Build $client 'Invoke-ChattyFlutter' 'Invoke-ChattyPython' 'trim-chatty.py'
        @($release).Count | Should -Be 1
        $release | Should -Match 'build[\\/]windows[\\/]x64[\\/]runner[\\/]Release$'
    }
}

Describe 'Publish-FletClient' {
    It 'replaces the destination with the desktop tree, the web build, the lock and the stamp' {
        $client = Join-Path $script:work 'pub-client'
        Write-FakeFlutterOutput -ClientDir $client -Arguments 'build', 'windows', '--release'
        Write-FakeFlutterOutput -ClientDir $client -Arguments 'build', 'web', '--wasm', '--release'
        Copy-Item -LiteralPath $script:lock -Destination (Join-Path $client 'pubspec.lock')
        $release = Join-Path $client 'build/windows/x64/runner/Release'
        $dest = New-ScratchDir 'pub-dest'
        Set-Content -LiteralPath (Join-Path $dest 'stale.txt') -Value 'old'

        Publish-FletClient -ReleaseDir $release -ClientDir $client -Destination $dest -Stamp 'flet=9.9.9 flutter=3.50.2 extensions=anthology_flet@aaaaaaaaaaaa'

        (Join-Path $dest 'stale.txt') | Should -Not -Exist
        foreach ($rel in 'windows/flet.exe', 'windows/flutter_windows.dll', 'web/main.dart.wasm', 'pubspec.lock') {
            (Join-Path $dest $rel) | Should -Exist
        }
        Assert-SameLock (Join-Path $dest 'pubspec.lock')
        (Get-Content -Raw -LiteralPath (Join-Path $dest 'BUILD')).Trim() | Should -Be 'flet=9.9.9 flutter=3.50.2 extensions=anthology_flet@aaaaaaaaaaaa'
    }
}

Describe 'windows/Dockerfile: the final RUN builds the amd64 client into the paths its ENV names' {
    BeforeAll {
        $script:dockerfile = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/Dockerfile')
    }

    It 'mounts the builder, its helper and modules, the trim and the lock from the repo, and keeps pub off a cache mount' {
        $needles = @(
            'source=windows/scripts/build/Install-FletClient.ps1,target=C:\temp\flet\scripts\build\Install-FletClient.ps1',
            'source=windows/scripts/modules/WindowsScripts.Shared.psm1,target=C:\temp\flet\scripts\modules\WindowsScripts.Shared.psm1',
            'source=windows/scripts/modules/WindowsTargetArch.Common.psm1,target=C:\temp\flet\scripts\modules\WindowsTargetArch.Common.psm1',
            'source=windows/scripts/build/Save-PinnedTarball.ps1,target=C:\temp\flet\scripts\build\Save-PinnedTarball.ps1',
            'source=windows/scripts/patches/flet-plugins,target=C:\temp\flet\scripts\patches\flet-plugins',
            'source=linux/scripts/06-packaging/flet-client-trim.py,target=C:\temp\flet\flet-client-trim.py',
            'source=linux/scripts/06-packaging/flet-client.pubspec.lock,target=C:\temp\flet\flet-client.pubspec.lock'
        )
        foreach ($needle in $needles) { $script:dockerfile.Contains($needle) | Should -BeTrue -Because $needle }
        # pub's create-then-rename fails on a cache mount (os error 3); see docs/windows-script-failures.md
        $script:dockerfile.Contains('type=cache,target=C:\flet-client-pub') | Should -BeFalse
    }

    It 'runs the amd64 builder with the host CPython every lane has, and the mounted trim and lock' {
        $call = "& 'C:\temp\flet\scripts\build\Install-FletClient.ps1' -Arch amd64 -Python `"`$env:PYTHON_BUILD_BIN\python.exe`" " +
            "-Destination 'C:\opt\flet-client' -TrimScript 'C:\temp\flet\flet-client-trim.py' " +
            "-LockFile 'C:\temp\flet\flet-client.pubspec.lock'"
        $script:dockerfile.Contains($call) | Should -BeTrue
        $script:dockerfile.Contains("`$env:PUB_CACHE = 'C:\temp\flet-pub'; ``") | Should -BeTrue

        # The cross lane drops the torch stage, so its OrchestrANT venv is not there to run the trim.
        $script:dockerfile.Contains('OrchestrANT\.venv') | Should -BeFalse
        $toolchain = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/Dockerfile.toolchain-builder')
        $toolchain | Should -Match '(?m)^ENV PYTHON_BUILD_BIN="C:\\temp\\cpython\\PCbuild\\amd64"'
    }

    It 'names the client trees the builder writes, under the default destination' {
        $script:dockerfile.Contains('FLET_VIEW_PATH=C:\opt\flet-client\windows') | Should -BeTrue
        $script:dockerfile.Contains('FLET_WEB_PATH=C:\opt\flet-client\web') | Should -BeTrue
        $builder = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/build/Install-FletClient.ps1')
        $builder.Contains("[string]`$Destination = 'C:\opt\flet-client'") | Should -BeTrue
    }
}
