#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The presets reader path by path, for its coverage floor; NOT covered: real CMake (test-cmake-presets-base.sh) and the consumers' suite (Shared.CMakePresetsIntegrity.Tests.ps1).

Describe 'WindowsCMakePresets.Common' {
    BeforeAll {
        Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsCMakePresets.Common.psm1') -Force
        Import-Module (Join-Path $PSScriptRoot 'WindowsCMakePresets.Fixture.psm1') -Force -DisableNameChecking
        $script:Scratch = Join-Path ([IO.Path]::GetTempPath()) "presets-reader-$([guid]::NewGuid().ToString('N'))"

        # One-line bodies for what a committed tree cannot hold: refusals, and file names that depend on the host.
        function script:New-InlinePresets([hashtable]$Files) {
            $text = @{}
            foreach ($key in $Files.Keys) { $text[$key] = "{ `"version`": 10, $($Files[$key]) }" }
            return New-PresetsFixture -Root (Join-Path $script:Scratch ([guid]::NewGuid().ToString('N'))) -Files $text
        }

        function script:Get-HiddenBody([string]$Name, [string[]]$Include = @()) {
            $includes = if ($Include) { "`"include`": $(ConvertTo-Json -InputObject @($Include) -Compress), " } else { '' }
            return "$includes`"configurePresets`": [ { `"name`": `"$Name`", `"hidden`": true } ]"
        }

        function script:Read-Fixture([string]$Case) { Read-CMakePresetGraph -Path (Get-PresetsFixturePath $Case) }
    }

    AfterAll {
        if (Test-Path -LiteralPath $script:Scratch) { Remove-Item -LiteralPath $script:Scratch -Recurse -Force }
    }

    Context 'Read-CMakePresetGraph' {
        It 'expands every macro CMake allows in an include, against the including file, and reads a shared file once' {
            $hostName = if ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'Darwin' } else { 'Linux' }
            $includes = @('${sourceParentDir}/${sourceDirName}/a.json', '${sourceDir}/b.json', '${fileDir}/sub/c.json',
                '$penv{KATAGLYPHIS_PRESETS_INCLUDE}', 'host-${hostSystemName}.json', 'sep${pathListSep}.json')
            [Environment]::SetEnvironmentVariable('KATAGLYPHIS_PRESETS_INCLUDE', 'penv.json')
            try {
                $path = New-InlinePresets @{
                    'CMakePresets.json'                   = (Get-HiddenBody 'root' $includes)
                    'a.json'                              = (Get-HiddenBody 'a' @('shared.json'))
                    'b.json'                              = (Get-HiddenBody 'b' @('shared.json'))
                    'sub/c.json'                          = (Get-HiddenBody 'c' @('d.json'))
                    'sub/d.json'                          = (Get-HiddenBody 'd')
                    'shared.json'                         = (Get-HiddenBody 'shared')
                    'penv.json'                           = (Get-HiddenBody 'penv')
                    "host-$hostName.json"                 = (Get-HiddenBody 'host')
                    "sep$([IO.Path]::PathSeparator).json" = (Get-HiddenBody 'sep')
                }
                $graph = Read-CMakePresetGraph -Path $path
            } finally {
                [Environment]::SetEnvironmentVariable('KATAGLYPHIS_PRESETS_INCLUDE', $null)
            }
            ([string[]]@($graph.Presets['configure'].Keys) | Sort-Object) -join ',' | Should -BeExactly 'a,b,c,d,host,penv,root,sep,shared'
            $graph.SourceDir | Should -BeExactly (Split-Path $path -Parent)
            $graph.Files[$graph.RootFile].Reachable.Count | Should -Be 9
            $graph.Files[(Join-Path $graph.SourceDir 'a.json')].Reachable.Count | Should -Be 2
        }

        It 'refuses what CMake refuses when it loads the files, and what this reader does not model' {
            $cases = @(
                @{ Body = '"include": ["$env{HOME}/x.json"]'; Message = '*Unsupported macro $env{HOME} in include*' }
                @{ Body = '"include": ["${nope}/x.json"]'; Message = '*Unsupported macro ${nope} in include*' }
                @{ Body = '"include": ["missing.json"]'; Message = '*File not found: *missing.json' }
                @{ Body = '"nope": 1'; Message = "*Unsupported field 'nope' at the top of *" }
                @{ Body = '"configurePresets": [{ "hidden": true }]'; Message = '*A configure preset in * has no name.' }
                @{ Body = '"testPresets": ["t"]'; Message = '*A test preset in * has no name.' }
                @{ Body = '"configurePresets": [{ "name": "c", "debugger": true }]'; Message = "*Unsupported field 'debugger' in configure preset 'c'*" }
                @{ Body = '"configurePresets": [{ "name": "c", "architecture": null }]'; Message = "*Field 'architecture' in configure preset 'c' (*) is neither a string nor a JSON object." }
                @{ Body = '"configurePresets": [{ "name": "c", "toolset": { "host": "x64" } }]'; Message = "*Field 'toolset' in configure preset 'c' (*) has the unsupported field 'host'." }
                @{ Body = '"configurePresets": [{ "name": "c", "toolset": { "value": 1 } }]'; Message = "*Field 'toolset' in configure preset 'c' (*) has a value that is not a string." }
                @{ Body = '"configurePresets": [{ "name": "c", "architecture": { "strategy": "auto" } }]'; Message = "*Field 'architecture' in configure preset 'c' (*) has a strategy other than set or external." }
                @{ Body = '"workflowPresets": [{ "name": "w", "condition": null, "steps": [] }]'; Message = "*Unsupported field 'condition' in workflow preset 'w'*" }
                @{ Body = '"configurePresets": [{ "name": "c", "cacheVariables": "K=ON" }]'; Message = "*Field 'cacheVariables' in configure preset 'c' (*) is not a JSON object." }
                @{ Body = '"testPresets": [{ "name": "t", "filter": ["a"] }]'; Message = "*Field 'filter' in test preset 't' (*) is not a JSON object." }
                @{ Body = '"buildPresets": [{ "name": "x" }, { "name": "x" }]'; Message = '*Duplicate preset: "x" (build, in *' }
            )
            foreach ($case in $cases) {
                $path = New-InlinePresets @{ 'CMakePresets.json' = $case.Body }
                { Read-CMakePresetGraph -Path $path } | Should -Throw -ExpectedMessage $case.Message
            }
            $cycle = New-InlinePresets @{ 'CMakePresets.json' = '"include": ["a.json"]'; 'a.json' = '"include": ["CMakePresets.json"]' }
            { Read-CMakePresetGraph -Path $cycle } | Should -Throw -ExpectedMessage '*Cyclic include among presets files: *CMakePresets.json -> *a.json -> *CMakePresets.json'
            $broken = New-PresetsFixture -Root (Join-Path $script:Scratch 'broken') -Files @{ 'CMakePresets.json' = '{ "version": 10, ' }
            { Read-CMakePresetGraph -Path $broken } | Should -Throw -ExpectedMessage '*Could not read presets from *CMakePresets.json: *'
            $array = New-PresetsFixture -Root (Join-Path $script:Scratch 'array') -Files @{ 'CMakePresets.json' = '[ { "version": 10 } ]' }
            { Read-CMakePresetGraph -Path $array } | Should -Throw -ExpectedMessage '*the top level is not a JSON object.'
        }

        It 'reads a relative -Path against PowerShell''s location and drops $comment except as a map key' {
            $path = Get-PresetsFixturePath 'comments'
            Push-Location -LiteralPath (Split-Path $path -Parent)
            try { $graph = Read-CMakePresetGraph -Path 'CMakePresets.json' } finally { Pop-Location }
            $graph.RootFile | Should -BeExactly $path
            $census = 'configure c|configure c cacheVariables.$comment="a cache variable"|configure c cacheVariables.K="ON"|' +
            'configure c generator="Ninja"|configure c vendor={"x":1}|configure c warnings.dev=false'
            (Get-CMakePresetCensus -Graph $graph) -join '|' | Should -BeExactly $census
        }
    }

    Context 'Resolve-CMakePreset' {
        It 'takes a parent''s scalar where the preset''s is missing, empty or an empty list, and keeps false and 0' {
            $resolved = Resolve-CMakePreset -Graph (Read-Fixture 'scalars') -Kind build -Name b
            $resolved['targets'] -join ',' | Should -BeExactly 'all'
            $resolved['jobs'] | Should -Be 0
            $resolved['cleanFirst'] | Should -BeFalse
            $resolved['configuration'] | Should -BeExactly 'Debug'
            $resolved['verbose'] | Should -BeTrue
            $resolved['configurePreset'] | Should -BeExactly 'c'
            $resolved.Contains('hidden') | Should -BeFalse
            $resolved.Contains('inherits') | Should -BeFalse
        }

        It 'merges maps per key with an own null winning, objects per field, and test filters one level deeper' {
            $graph = Read-Fixture 'merges'
            $environment = (Resolve-CMakePreset -Graph $graph -Kind configure -Name c)['environment']
            $environment.Contains('B') | Should -BeTrue
            $environment['B'] | Should -BeNullOrEmpty
            $expected = @(
                'configure c', 'configure c cacheVariables.K={"type":"BOOL","value":"ON"}', 'configure c environment.A="1"',
                'configure c environment.C="3"', 'configure c warnings.deprecated=true', 'configure c warnings.dev=false'
                'package pk', 'package pk configurePreset="c"', 'package pk generators=["TGZ"]', 'package pk output.debug=true',
                'package pk output.verbose=true', 'package pk variables.V="1"', 'package pk variables.W="2"'
                'test t', 'test t configurePreset="c"', 'test t filter.exclude.name="x"', 'test t filter.include.label="L"',
                'test t filter.include.name="b"', 'test t output.verbosity="verbose"'
            )
            (Get-CMakePresetCensus -Graph $graph) -join "`n" | Should -BeExactly ($expected -join "`n")
        }

        It 'inherits a condition unless the preset holds its own, where null means none, and never description or displayName' {
            $graph = Read-Fixture 'conditions'
            $taken = Resolve-CMakePreset -Graph $graph -Kind configure -Name taken
            @($taken.Keys) -join ',' | Should -BeExactly 'name,condition'
            $taken['condition']['rhs'] | Should -BeExactly 'Linux'
            @((Resolve-CMakePreset -Graph $graph -Kind configure -Name nulled).Keys) -join ',' | Should -BeExactly 'name'
            (Resolve-CMakePreset -Graph $graph -Kind configure -Name own)['condition']['type'] | Should -BeExactly 'const'
        }

        It 'throws for a missing, unreachable or cyclic parent, an unknown preset and the workflow kind, and resolves each preset once' {
            $graph = Read-Fixture 'parents'
            { Resolve-CMakePreset -Graph $graph -Kind configure -Name orphan } | Should -Throw -ExpectedMessage "configure preset 'orphan' inherits 'nope', which does not exist."
            { Resolve-CMakePreset -Graph $graph -Kind configure -Name from-b } | Should -Throw -ExpectedMessage "*inherits 'from-a' from *a.json, a file *b.json does not include."
            { Resolve-CMakePreset -Graph $graph -Kind configure -Name x } | Should -Throw -ExpectedMessage "Cyclic preset inheritance for configure preset 'x': x -> y -> x"
            { Resolve-CMakePreset -Graph $graph -Kind configure -Name nope } | Should -Throw -ExpectedMessage "configure preset 'nope' does not exist."
            { Resolve-CMakePreset -Graph $graph -Kind workflow -Name ok } | Should -Throw
            $first = Resolve-CMakePreset -Graph $graph -Kind configure -Name ok
            [object]::ReferenceEquals($first, (Resolve-CMakePreset -Graph $graph -Kind configure -Name ok)) | Should -BeTrue
        }
    }

    Context 'Get-CMakePresetCensus' {
        It 'lists visible presets and workflows whole, skips hidden ones, and sorts ordinally by -Path or -Graph' {
            $path = Get-PresetsFixturePath 'census'
            $expected = @('configure B', 'configure b', "configure b displayName=`"Gr`u{00FC}`u{00DF}e`"", 'workflow wf', 'workflow wf description="W"',
                'workflow wf steps=[{"name":"b","type":"configure"}]')
            (Get-CMakePresetCensus -Path $path) -join "`n" | Should -BeExactly ($expected -join "`n")
            (Get-CMakePresetCensus -Graph (Read-CMakePresetGraph -Path $path)) -join "`n" | Should -BeExactly ($expected -join "`n")
        }
    }

    Context 'Get-CMakePresetIssue' {
        It 'reports a parent order that decides a value the preset does not set itself' {
            $expected = @(
                ("order: configure preset 'both': its parents 'l' and 'w' give condition different values " +
                '({"lhs":"${hostSystemName}","rhs":"Linux","type":"equals"} and {"lhs":"${hostSystemName}","rhs":"Windows","type":"equals"}), ' +
                "and CMake silently takes the first; set it in 'both' itself.")
                ("order: test preset 't': its parents 't1' and 't2' give output.verbosity different values (`"verbose`" and `"default`"), " +
                "and CMake silently takes the first; set it in 't' itself.")
            )
            Get-PresetsFixtureIssue 'order' | Should -BeExactly ($expected -join "`n")
        }

        It 'reports visible build, test and package presets without a usable configure preset, and a broken parent once' {
            $path = Get-PresetsFixturePath 'references'
            $expected = @(
                "inherits: configure preset 'base' inherits 'nope', which does not exist."
                "reference: build preset 'none' is visible but names no configurePreset."
                "reference: build preset 'up' names configure preset 'c', which lives in $path, a file $(Join-Path (Split-Path $path -Parent) 'a.json') does not include."
                "reference: package preset 'to-hidden' names configure preset 'h', which is hidden."
                "reference: test preset 'gone' names configure preset 'nope', which does not exist."
            )
            Get-PresetsFixtureIssue 'references' | Should -BeExactly ($expected -join "`n")
        }

        It 'reports workflow steps CMake would refuse to run' {
            $expected = @(
                "inherits: build preset 'bad' inherits 'nope', which does not exist."
                "workflow: workflow preset 'empty' has no steps."
                "workflow: workflow preset 'gone' step 2 names build preset 'nope', which does not exist."
                "workflow: workflow preset 'late' step 1 is build 'b'; CMake wants one configure step, first."
                "workflow: workflow preset 'other' step 2 names build preset 'b2', which configures 'c2', not the workflow's 'c'."
                "workflow: workflow preset 'twice' step 2 is configure 'c2'; CMake wants one configure step, first."
                "workflow: workflow preset 'typo' step 2 has type 'install'."
            )
            Get-PresetsFixtureIssue 'workflows' | Should -BeExactly ($expected -join "`n")
        }

        It 'finds Windows presets by either side of the condition and skips one without binaryDir' {
            $expected = 'windows-binarydir: visible Windows configure presets share one binaryDir: a (${sourceDir}/out), b (${sourceDir}/OUT/); each needs its own.'
            Get-PresetsFixtureIssue 'windows-sides' | Should -BeExactly $expected
        }
    }

    Context 'Get-CMakePresetBuildConfigIssue' {
        It 'passes rows that agree, and wants rows only while a Windows preset is visible' {
            $graph = Read-Fixture 'rows'
            $agree = @{ debug = @{ Preset = 'debug'; BuildDir = 'build-debug' }; broken = @{ Preset = 'broken'; BuildDir = 'b' } }
            @(Get-CMakePresetBuildConfigIssue -Graph $graph -Configurations $agree).Count | Should -Be 0
            foreach ($none in @($null, @{})) {
                $issues = @(Get-CMakePresetBuildConfigIssue -Graph $graph -Configurations $none)
                Format-PresetsFixtureIssue $issues | Should -BeLike 'psd1-missing: visible Windows configure presets debug but no Build-Windows.config.psd1 rows;*'
            }
            @(Get-CMakePresetBuildConfigIssue -Graph (Read-Fixture 'census') -Configurations $null).Count | Should -Be 0
        }

        It 'reports an empty, missing or hidden preset, a build directory, a shared BuildDir and a row CMake skips on Windows' {
            $rows = @{
                a = @{ Preset = 'debug'; BuildDir = 'BUILD-DEBUG' }
                b = @{ Preset = 'debug'; BuildDir = 'build-debug' }
                c = @{ Preset = 'lin'; BuildDir = 'lin' }
                d = @{ Preset = ''; BuildDir = 'x' }
                e = @{ Preset = 'w'; BuildDir = 'w' }
                f = @{ Preset = 'debug'; BuildDir = 'elsewhere' }
                g = @{ Preset = 'gone'; BuildDir = 'g' }
            }
            $expected = @(
                "psd1-builddir: row 'f' builds in 'elsewhere', but 'debug' resolves binaryDir to '`${sourceDir}\Build-Debug', not '`${sourceDir}/elsewhere/'."
                "psd1-duplicate: rows 'a' and 'b' share BuildDir 'build-debug'."
                "psd1-preset: row 'd' names configure preset '', which is empty."
                "psd1-preset: row 'e' names configure preset 'w', which is hidden."
                "psd1-preset: row 'g' names configure preset 'gone', which does not exist."
                "psd1-windows: row 'c' builds 'lin', whose resolved condition is not equals `${hostSystemName} Windows, so the Windows checks cannot see it."
            )
            Format-PresetsFixtureIssue @(Get-CMakePresetBuildConfigIssue -Graph (Read-Fixture 'rows') -Configurations $rows) | Should -BeExactly ($expected -join "`n")
        }
    }
}
