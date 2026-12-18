#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: real codec build or Meson; both Meson commands are stubbed here.

. (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsSourceBuild.Common.psm1' -FunctionName 'Find-TextLineIndexes')

Describe 'Add-CodecPcSystemLib (x265 4.2 static lib needs advapi32)' {
    BeforeAll {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-FfmpegCodecs.ps1' -FunctionName 'Get-CodecPcField', 'Add-CodecPcSystemLib')
        Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.TextPatchFixture.psm1') -ErrorAction Stop
        function Invoke-OnPc([string]$Text, [int]$Times = 1) {
            (Invoke-TestTextFilePatch 'x265.pc' $Text { param($root, $pc) Add-CodecPcSystemLib -Pc $pc -Name 'advapi32' } -Times $Times) -replace "`r`n", "`n"
        }
    }

    It 'appends the missing system lib to Libs: once, and leaves every other line alone' {
        # x265 4.2's generated x265.pc, trimmed but keeping its blank line, which once failed the chain's parameter binding.
        $pc = "prefix=C:/runtime/ffmpeg-codecs`n`nName: x265`nLibs: -L`${libdir} -lx265`nLibs.private: -lc++`n"
        $want = $pc.Replace('-lx265', '-lx265 -ladvapi32')
        Assert-Equal $want (Invoke-OnPc $pc -Times 2) 'appended exactly once across two runs; Libs.private untouched'
    }

    It 'treats only the whole -l`<name> as present (a longer name is not it)' {
        Assert-Equal "Libs: -lx265 -ladvapi32x -ladvapi32`n" (Invoke-OnPc "Libs: -lx265 -ladvapi32x`n") 'a prefix match does not count'
    }

    It 'refuses a .pc without exactly one Libs: line' {
        Assert-Throws { Invoke-OnPc "Name: x265`n" } -MessagePattern 'has 0 Libs: line'
        Assert-Throws { Invoke-OnPc "Libs: -lx265`nLibs: -lx265`n" } -MessagePattern 'has 2 Libs: line'
    }
}

Describe 'Assert-X265CmakeCompatible (x265 configures under CMake 4 without a policy minimum)' {
    BeforeAll {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-FfmpegCodecs.ps1' -FunctionName 'Assert-X265CmakeCompatible')
        function Test-Cml([string]$Text) {
            Invoke-InTestDir -Files @{ 'CMakeLists.txt' = $Text } -Body { param($d) Assert-X265CmakeCompatible (Join-Path $d 'CMakeLists.txt') }
        }
    }

    It 'passes x265 4.2''s own header and refuses what 4.1 shipped, so the dropped CMAKE_POLICY_VERSION_MINIMUM cannot be needed again (mutation)' {
        Test-Cml "if(POLICY CMP0042)`n    cmake_policy(SET CMP0042 NEW)`nendif()`ncmake_minimum_required (VERSION 2.8.8...3.10) # OBJECT libraries require 2.8.8`n"
        Assert-Throws { Test-Cml "cmake_minimum_required (VERSION 2.8.8) # OBJECT libraries require 2.8.8`n" } -MessagePattern 'policy version 2\.8\.8, below'
        Assert-Throws { Test-Cml "cmake_minimum_required (VERSION 2.8.8...3.4)`n" } -MessagePattern 'policy version 3\.4, below'
        Assert-Throws { Test-Cml "cmake_minimum_required (VERSION 3.10)`ncmake_policy(SET CMP0025 OLD)`n" } -MessagePattern 'sets a policy OLD'
        Assert-Throws { Test-Cml "project(x265)`n" } -MessagePattern 'no cmake_minimum_required'
    }

    It 'pins an x265 that declares the range, and the configure passes no policy minimum' {
        $pins = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')
        Assert-True ($pins -match '(?m)^X265_VERSION=(\d+\.\d+)\r?$') 'X265_VERSION is a plain release'
        Assert-True ([version]$Matches[1] -ge [version]'4.2') "X265_VERSION=$($Matches[1]) predates 4.2's 2.8.8...3.10: restore -DCMAKE_POLICY_VERSION_MINIMUM=3.5"
        $script = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-FfmpegCodecs.ps1')
        Assert-Match "(?m)^Assert-X265CmakeCompatible \(Join-Path \`$x265Root 'source\\CMakeLists\.txt'\)" $script 'the x265 source is checked before it configures'
    }
}

Describe 'FFmpeg codec Meson compiler environment' {
    BeforeAll {
        $sharedEnvironment = (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsScripts.Shared.psm1' -FunctionName 'Invoke-WithProcessEnvironment').ToString()
        $script:MesonEnvironmentPrelude = @"
`$script:WorkDir = Join-Path ([IO.Path]::GetTempPath()) 'codec-test'
`$script:Prefix = Join-Path ([IO.Path]::GetTempPath()) 'codec-prefix'
$sharedEnvironment
function Test-SccacheRemoteConfigured { return `$false }
function Get-WindowsTargetSimdFlags { param([string]`$Arch) return '/clang:-march=x86-64-v3' }
function meson {
    `$State.Calls.Add(@(`$args))
    `$State.CompilerStates.Add([pscustomobject]@{
        CCSet = Test-Path Env:CC
        CC = [Environment]::GetEnvironmentVariable('CC')
        CXXSet = Test-Path Env:CXX
        CXX = [Environment]::GetEnvironmentVariable('CXX')
        CFLAGS = [Environment]::GetEnvironmentVariable('CFLAGS')
        CXXFLAGS = [Environment]::GetEnvironmentVariable('CXXFLAGS')
        AR = [Environment]::GetEnvironmentVariable('AR')
    })
    `$global:LASTEXITCODE = `$State.Code
}
"@
    }

    It 'uses clang-cl and restores compiler variables after success and failure' {
        $cases = @(
            @{ Code = 0; CC = $null; CXX = ''; ExpectedCalls = 2; FailurePattern = '' }
            @{ Code = 23; CC = 'caller-cc'; CXX = 'caller-cxx'; ExpectedCalls = 1; FailurePattern = 'fixture meson setup failed \(23\)' }
        )
        $exercise = { param($fixture)
            $fixture.Calls.Clear()
            $fixture.CompilerStates.Clear()
            if ($fixture.FailurePattern) {
                Assert-Throws { Invoke-MutCodecMeson -Name 'fixture' -SourceDir 'C:\codec-source' -Options @() } -MessagePattern $fixture.FailurePattern
            } else {
                Invoke-MutCodecMeson -Name 'fixture' -SourceDir 'C:\codec-source' -Options @('-Dfixture=true')
            }
            Assert-Equal $fixture.ExpectedCalls $fixture.Calls.Count 'setup failure prevents install'
            Assert-Equal $fixture.ExpectedCalls $fixture.CompilerStates.Count
            foreach ($during in $fixture.CompilerStates) {
                Assert-Equal 'clang-cl' $during.CC
                Assert-True $during.CCSet
                Assert-Equal 'clang-cl' $during.CXX
                Assert-True $during.CXXSet
                Assert-Equal 'llvm-lib' $during.AR 'meson archives with llvm-lib, not lib.exe'
                Assert-Equal '/clang:-march=x86-64-v3' $during.CFLAGS 'meson sees the amd64 floor (CON265)'
                Assert-Equal '/clang:-march=x86-64-v3' $during.CXXFLAGS
            }
        }
        Invoke-InTestDir {
            foreach ($case in $cases) {
                $state = New-TestCallState @{ Code = $case.Code; ExpectedCalls = $case.ExpectedCalls; FailurePattern = $case.FailurePattern; CompilerStates = [Collections.Generic.List[object]]::new() }
                $module = @{ ScriptPath = 'windows\scripts\build\Build-FfmpegCodecs.ps1'; FunctionName = @('Invoke-CodecMeson'); FixtureState = $state; Prelude = $script:MesonEnvironmentPrelude }
                Invoke-WithEnv @{ CC = $case.CC; CXX = $case.CXX } {
                    Invoke-WithFunctionModule @module -Body $exercise
                    if ($null -eq $case.CC) { Assert-False (Test-Path Env:CC) 'unset CC remains unset' }
                    else { Assert-Equal $case.CC $env:CC 'CC returns to the caller value' }
                    if ($case.CXX -eq '') {
                        Assert-True (Test-Path Env:CXX) 'empty CXX remains defined'
                        Assert-Equal '' (Get-Item Env:CXX).Value
                    } else { Assert-Equal $case.CXX $env:CXX 'CXX returns to the caller value' }
                }
            }
            $mutationState = New-TestCallState @{ Code = 0; ExpectedCalls = 2; FailurePattern = ''; CompilerStates = [Collections.Generic.List[object]]::new() }
            $mutationModule = @{ ScriptPath = 'windows\scripts\build\Build-FfmpegCodecs.ps1'; FunctionName = @('Invoke-CodecMeson'); FixtureState = $mutationState; Prelude = $script:MesonEnvironmentPrelude }
            Invoke-WithEnv @{ CC = $null; CXX = '' } {
                Invoke-TestFunctionMutations -ModuleArguments $mutationModule `
                    -Find 'Invoke-WithProcessEnvironment -Environment @{ CC = $Compiler; CXX = $Compiler; AR = ''llvm-lib''; CFLAGS = $isa; CXXFLAGS = $isa } -ScriptBlock {' -Replace '& {' `
                    -Expected 'expected \[clang-cl\] but got' -Body $exercise
            }
        }
    }
}
