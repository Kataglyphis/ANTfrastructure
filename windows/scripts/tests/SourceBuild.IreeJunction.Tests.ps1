#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Real junctions only Windows makes; NOT covered: the BuildKit cache mount, and the portable cases in SourceBuild.IreeScratch.

Describe 'IREE build root junctions into the cache mount' {
    $script:ireeScript = 'windows/scripts/build/Build-IreeFromSource.ps1'
    Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsSourceBuild.Common.psm1') -DisableNameChecking
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ireeScript -FunctionName 'Resolve-IreeBuildDir', 'Reset-IreeBuildRoot', 'Clear-IreeBuildTree', 'Assert-IreeBulkOnMount', 'Set-IreeMlirLibsLocal')

    It 'links each bulk dir by a junction whose writes land in the run dir, and the clear deletes through none of them' {
        Invoke-InTestDir -Files @{ 'src/keep.txt' = 'x' } -Body {
            param($root)
            $script:IreeBuildMount = Join-Path $root 'mount'
            $null = New-Item -ItemType Directory -Path $script:IreeBuildMount -Force
            $script:IreeBuildRoot = Join-Path $root 'root'
            $script:IreeBulkDirs = @('compiler', 'lib')
            $script:IreeBulkRun = 'r-junction'
            $null = Resolve-IreeBuildDir -SourceDir (Join-Path $root 'src')
            $run = Join-Path $script:IreeBuildMount $script:IreeBulkRun
            foreach ($name in $script:IreeBulkDirs) {
                $link = Get-Item -LiteralPath (Join-Path $script:IreeBuildRoot $name) -Force
                Assert-Equal 'Junction' $link.LinkType "$name is a junction"
                Assert-Equal (Join-Path $run $name) @($link.Target)[0] "$name points into the run's dir on the mount"
            }
            [IO.File]::WriteAllText((Join-Path $script:IreeBuildRoot 'compiler\built.obj'), 'x')
            Assert-True (Test-Path -LiteralPath (Join-Path $run 'compiler\built.obj')) 'bulk writes land on the mount'
            Clear-IreeBuildTree
            Assert-False (Test-Path -LiteralPath $script:IreeBuildRoot) 'the root goes with the RUN'
            Assert-False (Test-Path -LiteralPath $script:IreeBuildMount) 'the host gets the space back'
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

    It 'makes each _mlir_libs dir a junction whose writes land in the local target, not a plain dir' {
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
