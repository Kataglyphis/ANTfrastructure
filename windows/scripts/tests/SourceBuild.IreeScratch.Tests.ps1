#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# IREE's build root is scratch and its bulk sits on the media-tvm RUN's cache mount; host-portable for Linux pwsh.

Describe 'IREE build root and the cache mount' {
    $script:ireeScript = 'windows/scripts/build/Build-IreeFromSource.ps1'
    Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsSourceBuild.Common.psm1') -DisableNameChecking
    Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.OrderFixture.psm1') -ErrorAction Stop
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ireeScript -FunctionName 'Resolve-IreeBuildDir', 'Reset-IreeBuildRoot', 'Clear-IreeBuildTree', 'Assert-IreeBulkOnMount', 'Set-IreeMlirLibsLocal')

    function Get-IreeScriptAssignment {
        param([string]$Name)
        $assignments = @(Get-TestAstAssignment -Ast (Get-TestScriptAst -ScriptPath $script:ireeScript) -Left $Name)
        if ($assignments.Count -ne 1) { throw "expected one assignment to $Name, found $($assignments.Count)" }
        $assignments[0]
    }

    function Get-IreeBuildMountLiteral {
        (Get-IreeScriptAssignment -Name '$script:IreeBuildMount').Right.Extent.Text.Trim("'", '"')
    }

    function Get-IreeFetchBaseLiteral {
        (Get-IreeScriptAssignment -Name '$script:IreeFetchBase').Right.Extent.Text.Trim("'", '"')
    }

    function Get-IreeBulkDirsLiteral {
        $right = (Get-IreeScriptAssignment -Name '$script:IreeBulkDirs').Right
        @($right.FindAll({ param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value })
    }

    function Get-TvmStageRun {
        $parsed = Get-TestDockerfileStagesFromPath -Path (Join-Path (Get-RepoRoot) 'windows\Dockerfile.media-builder') -JoinContinuations -IgnoreComments -TrimLines
        @($parsed.ByName['media-tvm-built'].Lines | Where-Object { $_ -match '^RUN\s' -and $_ -match 'Build-MediaTvmAll\.ps1' })
    }

    function Get-TvmRunCacheTarget {
        $run = @(Get-TvmStageRun | Where-Object { $_ -match 'Build-IreeFromSource\.ps1' })
        if ($run.Count -ne 1) { throw "expected one RUN that builds IREE, found $($run.Count)" }
        foreach ($mount in [regex]::Matches($run[0], '--mount=type=cache,target=(?<target>[^,\s]+),id=(?<id>[^,\s]+)')) {
            [pscustomobject]@{ Target = $mount.Groups['target'].Value; Id = $mount.Groups['id'].Value }
        }
    }

    # The script body's calls only: a function's own calls run wherever that function is called.
    function Assert-IreeCallOrder {
        param([string[]]$Chain, [string[]]$Once = @(), [string[]]$Last = @(), [hashtable]$Filter = @{})
        Assert-TestScriptCallChain -Ast (Get-TestScriptAst -ScriptPath $script:ireeScript) -TopLevel -Chain $Chain -Once $Once -Last $Last -Filter $Filter
    }

    It 'clones IREE with its top-level submodules only, never the nested ones (mutation)' {
        $clones = @(Get-TestAstCommands -Ast (Get-TestScriptAst -ScriptPath $script:ireeScript) -Name 'Invoke-GitClone' | ForEach-Object { Get-TestCommandArguments -Command $_ })
        Assert-Equal 1 $clones.Count 'one IREE clone'
        Assert-True $clones[0].ContainsKey('TopLevelSubmodules') 'the submodules are fetched shallow, top level only'
        Assert-False $clones[0].ContainsKey('Recursive') 'torch-mlir''s nested LLVM would cost 2.9 GB of scratch'
    }

    It 'builds IREE in the RUN scratch: the media-tvm RUN mounts no IREE cache (mutation)' {
        # See docs/windows-compile-failures.md § sccache fails os error 3 writing IREE's objects.
        $literal = Get-IreeBuildMountLiteral
        Assert-True (@(Get-TvmRunCacheTarget).Count -gt 0) 'the scan still finds the RUN''s other cache mounts'
        $mount = @(Get-TvmRunCacheTarget | Where-Object { $_.Target -eq $literal -or $_.Id -like 'iree-build-*' })
        Assert-Equal 0 $mount.Count "renames fail on a cache mount, so $literal must stay unmounted"
    }

    It 'builds IREE in its own RUN, after a RUN that stops at TVM, so IREE gets a fresh scratch (mutation)' {
        # See docs/windows-build-resources.md § The 20 GB RUN scratch.
        $runs = @(Get-TvmStageRun)
        Assert-Equal 2 $runs.Count 'one RUN for CPython and TVM, one for IREE'
        Assert-Match "-Until 'TVM'" $runs[0] 'the first RUN stops after TVM'
        Assert-False ($runs[0] -match 'Build-IreeFromSource\.ps1') 'the first RUN cannot build IREE'
        Assert-Match "-ResumeFrom 'IREE'" $runs[1] 'the second RUN starts at IREE'
        Assert-False ($runs[1] -match 'Build-TvmFromSource\.ps1|Build-TargetCpython\.ps1') 'the IREE RUN rebuilds neither TVM nor CPython'
    }

    It 'gives each RUN a fresh bulk dir on the mount, never a name an earlier RUN populated (mutation)' {
        $run = Get-IreeScriptAssignment -Name '$script:IreeBulkRun'
        Assert-Match 'NewGuid' $run.Right.Extent.Text 'the run dir name comes from a new GUID on every RUN'
    }

    It 'lists every top-level build dir the logs show as a bulk dir on the mount (mutation)' {
        $dirs = Get-IreeBulkDirsLiteral
        foreach ($name in 'llvm-project', 'compiler', 'runtime', 'CMakeFiles', 'lib', 'tools', 'llvm-external-projects', 'build_tools', 'third_party') {
            Assert-True ($dirs -contains $name) "$name is a bulk dir"
        }
    }

    It 'resolves the checkout tree when there is no mount, and leaves the checkout alone' {
        Invoke-InTestDir -Files @{ 'src/keep.txt' = 'x' } -Body {
            param($root)
            $script:IreeBuildMount = Join-Path $root 'absent'
            Assert-Equal (Join-Path (Join-Path $root 'src') 'build') (Resolve-IreeBuildDir -SourceDir (Join-Path $root 'src')) 'no mount: the checkout tree, as before'
            Assert-True (Test-Path -LiteralPath (Join-Path $root 'src\keep.txt')) 'the checkout is left alone'
        }
    }

    It 'names an unlisted bulk dir above the limit and passes a small one (mutation)' {
        Invoke-InTestDir -Files @{ 'root/extra/big.bin' = 'xx'; 'root/small/tiny.txt' = 'x' } -Body {
            param($root)
            $script:IreeBuildRoot = Join-Path $root 'root'
            $threw = $false
            $message = ''
            try { Assert-IreeBulkOnMount -LimitBytes 1 } catch { $threw = $true; $message = $_.Exception.Message }
            Assert-True $threw 'a dir above the limit stops the check'
            Assert-Match 'extra' $message 'the error names the dir'
            $script:IreeBuildRoot = Join-Path $root 'small-only'
            Write-TestFileTree -Root $root -Files @{ 'small-only/tiny.txt' = 'x' }
            Assert-IreeBulkOnMount -LimitBytes 1024
        }
    }

    It 'resolves the root before configure and clears it after the cleanup, and fails when either call goes (mutation)' {
        Assert-IreeCallOrder -Chain 'Resolve-IreeBuildDir', 'Invoke-CmakeConfigure' -Once 'Resolve-IreeBuildDir'
        Assert-IreeCallOrder -Chain 'Remove-SourceBuildTree', 'Clear-IreeBuildTree' -Once 'Clear-IreeBuildTree' -Last 'Remove-SourceBuildTree'
    }

    It 'checks the bulk after the build, before the wheels (mutation)' {
        Assert-IreeCallOrder -Chain 'Invoke-NinjaBuildWithRetry', 'Assert-IreeBulkOnMount', 'Invoke-IreePythonWheelStage' -Once 'Assert-IreeBulkOnMount'
    }

    It 'keeps the FetchContent base dir off the cache mount, passes it to the configure and removes it with the source tree (mutation)' {
        Assert-False ((Get-IreeFetchBaseLiteral) -like "$(Get-IreeBuildMountLiteral)*") 'a subbuild rename on the mount fails with ERROR_PATH_NOT_FOUND'
        $text = Get-Content -LiteralPath (Join-Path (Get-RepoRoot) $script:ireeScript) -Raw
        Assert-Match '"-DFETCHCONTENT_BASE_DIR=\$\(\$script:IreeFetchBase -replace' $text 'the target configure gets the base dir; the twin reuses that list'
        Assert-IreeCallOrder -Chain 'Remove-SourceBuildTree', 'Clear-IreeBuildTree' -Once 'Remove-SourceBuildTree' -Filter @{ 'Remove-SourceBuildTree' = 'IreeFetchBase' }
    }

    It 'links both _mlir_libs dirs after the bulk junctions and before configure, and fails when that call goes (mutation)' {
        Assert-IreeCallOrder -Chain 'Resolve-IreeBuildDir', 'Set-IreeMlirLibsLocal', 'Invoke-CmakeConfigure' -Once 'Set-IreeMlirLibsLocal'
    }

    It 'the twin keeps the GIL pass''s tree: no emptying and no second link (mutation)' {
        $twin = @(Get-TestAstFunction -Ast (Get-TestScriptAst -ScriptPath $script:ireeScript) -Name 'Invoke-IreeFreeThreadedTwin') | Select-Object -First 1
        Assert-True ($null -ne $twin) 'the twin is a function of the build script'
        foreach ($case in @(
                @('Reset-SourceBuildDirectory', 0, 'the twin does not empty the root: its objects are the GIL pass''s'),
                @('Set-IreeMlirLibsLocal', 0, 'the junctions from the GIL pass stay in place'),
                @('Invoke-CmakeConfigure', 1, 'one configure in the twin'))) {
            Assert-Equal $case[1] @(Get-TestAstCommands -Ast $twin -Name $case[0]).Count $case[2]
        }
    }

    It 'stops on a _mlir_libs dir that already holds files, instead of writing over them' {
        Invoke-InTestDir -Body {
            param($root)
            Write-TestFileTree -Root $root -Files @{ 'build/compiler/bindings/python/iree/compiler/_mlir_libs/old.lib' = 'x' }
            $threw = $false
            try { Set-IreeMlirLibsLocal -BuildDir (Join-Path $root 'build') -LocalRoot (Join-Path $root 'local') } catch { $threw = $true }
            Assert-True $threw 'a leaf with files stops the link'
        }
    }

    if ($IsWindows) {
        It 'builds in a fresh root whose bulk dirs are junctions into the emptied mount, and clears both after (mutation)' {
            Invoke-InTestDir -Files @{ 'mount/stale/CMakeCache.txt' = 'old'; 'root/stale.txt' = 'old'; 'src/keep.txt' = 'x' } -Body {
                param($root)
                $script:IreeBuildMount = Join-Path $root 'mount'
                $script:IreeBuildRoot = Join-Path $root 'root'
                $script:IreeBulkDirs = @('compiler', 'lib')
                $script:IreeBulkRun = 'r-test'
                Assert-Equal $script:IreeBuildRoot (Resolve-IreeBuildDir -SourceDir (Join-Path $root 'src')) 'the root is the tree configure writes'
                Assert-False (Test-Path -LiteralPath (Join-Path $script:IreeBuildRoot 'stale.txt')) 'an earlier run''s root never reaches configure'
                Assert-False (Test-Path -LiteralPath (Join-Path $script:IreeBuildMount 'stale')) 'an earlier run''s bulk never reaches configure'
                foreach ($name in 'compiler', 'lib') {
                    $link = Get-Item -LiteralPath (Join-Path $script:IreeBuildRoot $name) -Force
                    Assert-Equal 'Junction' $link.LinkType "$name is a junction"
                    Assert-Equal (Join-Path (Join-Path $script:IreeBuildMount $script:IreeBulkRun) $name) @($link.Target)[0] "$name points into the run's fresh dir on the mount"
                }
                [IO.File]::WriteAllText((Join-Path $script:IreeBuildRoot 'compiler\built.obj'), 'x')
                Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $script:IreeBuildMount $script:IreeBulkRun) 'compiler\built.obj')) 'bulk writes land in the run dir on the mount'
                Clear-IreeBuildTree
                Assert-False (Test-Path -LiteralPath $script:IreeBuildRoot) 'the root goes with the RUN'
                Assert-False (Test-Path -LiteralPath $script:IreeBuildMount) 'the host gets the space back'
                Assert-True (Test-Path -LiteralPath (Join-Path $root 'src\keep.txt')) 'the checkout is left alone'
            }
        }

        It 'skips the junctions in the post-build check, so a bulk dir on the mount is not counted twice (mutation)' {
            Invoke-InTestDir -Files @{ 'mount/compiler/big.bin' = 'xx' } -Body {
                param($root)
                $script:IreeBuildRoot = Join-Path $root 'root'
                $null = New-Item -ItemType Directory -Path $script:IreeBuildRoot -Force
                $null = New-Item -ItemType Junction -Path (Join-Path $script:IreeBuildRoot 'compiler') -Target (Join-Path $root 'mount\compiler')
                Assert-IreeBulkOnMount -LimitBytes 1
            }
        }

        It 'makes each _mlir_libs dir a junction whose writes land in the local target, not a plain dir (mutation)' {
            Invoke-InTestDir -Body {
                param($root)
                $build = Join-Path $root 'build'
                Set-IreeMlirLibsLocal -BuildDir $build -LocalRoot (Join-Path $root 'local')
                foreach ($rel in 'compiler\bindings\python\iree\compiler\_mlir_libs', 'llvm-project\tools\mlir\python_packages\mlir_core\mlir\_mlir_libs') {
                    $leaf = Join-Path $build $rel
                    Assert-Equal 'Junction' (Get-Item -LiteralPath $leaf -Force).LinkType "$rel is a junction"
                    [IO.File]::WriteAllText((Join-Path $leaf 'nanobind.lib'), 'x')
                    Assert-True (Test-Path -LiteralPath (Join-Path $root ('local\' + ($rel -replace '\\', '_') + '\nanobind.lib'))) "$rel writes land in the local target"
                }
            }
        }
    }
}

Describe 'Get-IreePythonCmakeArgs' {
    It 'gives no Python args without bindings, the build interpreter natively, the target hints on cross, and the fetch base with either (mutation)' {
        $prelude = "`$script:IreeFetchBase = 'C:\fetch\base'`n" +
            'function Get-PythonCMakeHintArgs { param($Python, $Prefix, [switch]$ForwardSlash, $NumPyIncludeDir) "hints:$($Python.Lib):$($Prefix -join ''+''):$NumPyIncludeDir" }'
        $exercise = {
            $py = [pscustomobject]@{ Exe = 'C:\py\python.exe' }
            $off = [pscustomobject]@{ Bindings = 'OFF'; TargetPython = $null; NumpyInclude = '' }
            $on = [pscustomobject]@{ Bindings = 'ON'; TargetPython = [pscustomobject]@{ Lib = 'T.lib' }; NumpyInclude = 'C:\np' }
            Assert-Equal 0 @(Get-MutIreePythonCmakeArgs -Plan $off -Cross $false -BuildPython $py).Count 'bindings off'
            Assert-Equal '-DPython3_EXECUTABLE=C:/py/python.exe|-DFETCHCONTENT_BASE_DIR=C:/fetch/base' (@(Get-MutIreePythonCmakeArgs -Plan $on -Cross $false -BuildPython $py) -join '|') 'native'
            Assert-Equal 'hints:T.lib:Python3+Python:C:\np|-DFETCHCONTENT_BASE_DIR=C:/fetch/base' (@(Get-MutIreePythonCmakeArgs -Plan $on -Cross $true -BuildPython $py) -join '|') 'cross'
        }
        $cases = @(
            @{ Find = "if (`$Plan.Bindings -ne 'ON') { return @() }"; Replace = ''; Expected = 'bindings off' }
            @{ Find = 'if ($Cross) {'; Replace = 'if ($false) {'; Expected = 'hints:T\.lib' }
            @{ Find = ') + $fetch }'; Replace = ') }'; Expected = 'cross' }
            @{ Find = "/')`", `$fetch)"; Replace = "/')`")"; Expected = 'native' }
        )
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/build/Build-IreeFromSource.ps1' -FunctionName 'Get-IreePythonCmakeArgs' -Prelude $prelude -Case $cases -IncludeControl -Body $exercise
    }
}
