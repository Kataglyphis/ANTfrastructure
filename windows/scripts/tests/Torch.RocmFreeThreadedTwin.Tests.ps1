#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The rocm torch cp3XYt twin's plan, CMake arguments, define injection and wiring; NOT covered: the torch compile and import, which only a rocm-lane Dockerfile.torch build runs.

Import-TestRepoModule -Name 'WindowsPythonWheel.Common', 'WindowsSourceBuild.Common'
$script:TwinBuilder = 'windows\scripts\build\Build-TorchRocmFromSource.ps1'

Describe 'Build-TorchRocmFromSource: when the twin builds' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:TwinBuilder -FunctionName 'Get-TorchRocmTwinPlan')

    It 'builds a twin row, and a twin:<KNOB> row only while the knob is 1 (mutation)' {
        $knob = { param([string]$Name) $script:KnobValue }
        Assert-True (Get-TorchRocmTwinPlan -Verdict 'twin' -ReadKnob $knob).Build 'a plain twin row'
        foreach ($case in @(@{ V = '1'; B = $true }, @{ V = ' 1 '; B = $true }, @{ V = '0'; B = $false }, @{ V = ''; B = $false })) {
            $script:KnobValue = $case.V
            $plan = Get-TorchRocmTwinPlan -Verdict 'twin:FT_TORCH_TWIN' -ReadKnob $knob
            Assert-Equal $case.B $plan.Build "FT_TORCH_TWIN='$($case.V)'"
        }
        Assert-Match 'the FT_TORCH_TWIN knob is off' (Get-TorchRocmTwinPlan -Verdict 'twin:FT_TORCH_TWIN' -ReadKnob $knob).Reason 'says why'
        $script:KnobValue = '2'
        Assert-Throws { Get-TorchRocmTwinPlan -Verdict 'twin:FT_TORCH_TWIN' -ReadKnob $knob } 'a knob that is no switch' -MessagePattern "FT_TORCH_TWIN is '2', not 0 or 1"
    }

    It 'skips gil and none, and refuses a verdict it does not know (mutation)' {
        Assert-False (Get-TorchRocmTwinPlan -Verdict 'gil').Build 'gil'
        Assert-False (Get-TorchRocmTwinPlan -Verdict 'none').Build 'none'
        Assert-Throws { Get-TorchRocmTwinPlan -Verdict 'Twin' } 'case matters, as on Linux' -MessagePattern "verdict 'Twin'"
        Assert-Throws { Get-TorchRocmTwinPlan -Verdict 'twin:ft_torch_twin' } 'a knob is upper case' -MessagePattern 'verdict'
    }

    It 'the table''s torch row builds the twin with the knob the Dockerfile passes' {
        $row = Get-FreeThreadedTwinRow -Distribution 'torch'
        Assert-Equal 'twin:FT_TORCH_TWIN' $row.Verdict 'the row both lanes read'
        Assert-True (Invoke-WithEnv @{ FT_TORCH_TWIN = '1' } { Get-TorchRocmTwinPlan -Verdict $row.Verdict -Evidence $row.Evidence }).Build 'on'
    }
}

Describe 'Build-TorchRocmFromSource: the warm tree''s second configure' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:TwinBuilder -FunctionName 'Get-TorchRocmTwinCmakeArgs', 'Get-TorchRocmTwinProjectInclude',
        'Assert-TorchRocmTwinBuildTree')

    It 'drops the GIL pass''s cached Python and names the free-threaded headers, library and include with forward slashes (mutation)' {
        $a = Get-TorchRocmTwinCmakeArgs -Include 'C:\python-freethreaded\include' -Library 'C:\python-freethreaded\libs\python315t.lib' -ProjectInclude 'C:\b\torch-free-threaded.cmake'
        Assert-Equal ('-U _Python* -U Python_NumPy* -U Python3_NumPy* -DPython_INCLUDE_DIR=C:/python-freethreaded/include ' +
            '-DPython_LIBRARY=C:/python-freethreaded/libs/python315t.lib -DCMAKE_PROJECT_INCLUDE=C:/b/torch-free-threaded.cmake') $a 'the CMAKE_ARGS string'
        Assert-Throws { Get-TorchRocmTwinCmakeArgs -Include 'C:\Program Files\py\include' -Library 'C:\l.lib' -ProjectInclude 'C:\p.cmake' } 'a space' -MessagePattern 'whitespace'
    }

    It 'the project include puts Py_GIL_DISABLED on Python::Module once, after every target exists, and fails without it (mutation)' {
        if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) { throw 'cmake is not on PATH, and this case configures a fixture with it' }
        Invoke-InTestDir { param($dir)
            $include = Join-Path $dir 'ft.cmake'
            [IO.File]::WriteAllText($include, (Get-TorchRocmTwinProjectInclude) + "`n")
            $fixture = {
                param([string]$Name, [string]$Body)
                $src = Join-Path $dir $Name
                Write-TestFileTree -Root $src -Files @{
                    'CMakeLists.txt' = "cmake_minimum_required(VERSION 3.27)`nproject(fixture NONE)`n$Body`nadd_subdirectory(sub)`n" +
                        'cmake_language(DEFER CALL _probe)' + "`n" + 'function(_probe)' + "`n" +
                        '  get_target_property(d Python::Module INTERFACE_COMPILE_DEFINITIONS)' + "`n" + '  message(STATUS "DEFS=[${d}]")' + "`n" + 'endfunction()' + "`n"
                    'sub/CMakeLists.txt' = "project(third_party NONE)`n"
                }
                $out = & cmake -S $src -B (Join-Path $src 'build') "-DCMAKE_PROJECT_INCLUDE=$($include -replace '\\', '/')" 2>&1 | Out-String
                [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
            }
            $ok = & $fixture 'ok' 'add_library(Python::Module INTERFACE IMPORTED)'
            Assert-Equal 0 $ok.Code "configure: $($ok.Out)"
            Assert-Match 'DEFS=\[Py_GIL_DISABLED=1\]' $ok.Out 'once, though a second project() includes the file again'
            $pre = & $fixture 'pre' "add_library(Python::Module INTERFACE IMPORTED)`nset_property(TARGET Python::Module PROPERTY INTERFACE_COMPILE_DEFINITIONS Py_GIL_DISABLED=1)"
            Assert-Match 'DEFS=\[Py_GIL_DISABLED=1\]' $pre.Out 'FindPython''s own define is not doubled'
            $none = & $fixture 'none' ''
            Assert-True ($none.Code -ne 0) 'no Python::Module fails the configure'
            Assert-Match 'BUILD_PYTHON is off' $none.Out 'and says why'
        }
    }

    It 'refuses a tree whose configure dropped BUILD_PYTHON or whose compile lines lack the define (mutation)' {
        Invoke-InTestDir { param($dir)
            $python = "  FLAGS = -DPy_GIL_DISABLED=1 -DNDEBUG`n"
            Write-TestFileTree -Root $dir -Files @{ 'CMakeCache.txt' = "BUILD_PYTHON:BOOL=OFF`n"; 'build.ninja' = $python * 2 }
            Assert-Throws { Assert-TorchRocmTwinBuildTree -BuildDir $dir } 'BUILD_PYTHON off' -MessagePattern 'no BUILD_PYTHON:BOOL=ON'
            Write-TestFileTree -Root $dir -Files @{ 'CMakeCache.txt' = "BUILD_PYTHON:BOOL=ON`n" }
            Assert-Equal 2 (Assert-TorchRocmTwinBuildTree -BuildDir $dir) 'the define line count'
            Write-TestFileTree -Root $dir -Files @{ 'build.ninja' = "  FLAGS = -DNDEBUG`n" }
            Assert-Throws { Assert-TorchRocmTwinBuildTree -BuildDir $dir } 'no define' -MessagePattern 'free-threaded torch: no line of'
        }
    }
}

Describe 'Build-TorchRocmFromSource: the twin''s wiring' {
    It 'runs after the GIL wheel is staged and before the runtime wheels go, gated by the table row (mutation)' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) $script:TwinBuilder))
        Assert-Match "(?s)Assert-TorchRocmStagedWheel -OutputDir \`$OutputDir.*Switch-BuildPhase '5\. free-threaded twin'.*Get-FreeThreadedTwinRow -Distribution 'torch'.*if \(\`$twinPlan\.Build\) \{\s*Clear-TorchRocmTwinRoom -BuiltWheel \`$torchWheel -StagedDir \`$OutputDir\s*\`$twin = Invoke-TorchRocmHardlinked \{\s*Invoke-TorchRocmFreeThreadedTwin .*-RuntimeDir \`$runtimeDir .*if \(Test-Path -LiteralPath \`$runtimeDir\) \{ Remove-Item -LiteralPath \`$runtimeDir" $text 'order'
        Assert-Match "Move-Item -LiteralPath \`$wheel -Destination \`$OutputDir -Force" $text 'the twin moves its wheel, which needs no free scratch'
        Assert-Match "(?s)Install-TorchRocmRuntimeRequirement -Python \`$venvPy -Requirement \`$RuntimeRequirement [^\r\n]*\s*Remove-Item -LiteralPath \`$RuntimeDir -Recurse -Force" $text 'the twin drops the downloads once its trio is in'
        Assert-Match "Get-TorchRocmTwinWheelFinding -Wheel \`$wheel -AbiTag ""\`$\{pyTag\}t""" $text 'the static gates run on the twin'
        Assert-Match 'assert not sys\._is_gil_enabled\(\)' $text 'the import proof keeps the GIL off'
    }

    It 'frees the GIL wheel''s build copy only when its staged copy matches, and hardlinks only inside the twin (mutation)' {
        foreach ($fn in 'Clear-TorchRocmTwinRoom', 'Invoke-TorchRocmHardlinked') { . (Get-ScriptFunctionDefinition -ScriptPath $script:TwinBuilder -FunctionName $fn) }
        $root = Join-Path ([IO.Path]::GetTempPath()) "twin-room-$PID"
        $dist = Join-Path $root 'dist'; $out = Join-Path $root 'out'
        New-Item -ItemType Directory -Force -Path $dist, $out | Out-Null
        try {
            $built = Join-Path $dist 't.whl'
            [IO.File]::WriteAllText($built, 'wheel'); [IO.File]::WriteAllText((Join-Path $out 't.whl'), 'whee')
            Assert-Throws { Clear-TorchRocmTwinRoom -BuiltWheel $built -StagedDir $out } 'a staged copy of another size'
            Assert-True (Test-Path -LiteralPath $built) 'the build copy stays when the staged one differs'
            [IO.File]::WriteAllText((Join-Path $out 't.whl'), 'wheel')
            Clear-TorchRocmTwinRoom -BuiltWheel $built -StagedDir $out
            Assert-False (Test-Path -LiteralPath $built) 'the matching build copy goes'
            Assert-True (Test-Path -LiteralPath (Join-Path $out 't.whl')) 'the staged copy stays'
        } finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
        $saved = $env:UV_LINK_MODE
        try {
            $env:UV_LINK_MODE = 'copy'
            Assert-Equal 'hardlink' (Invoke-TorchRocmHardlinked { $env:UV_LINK_MODE }) 'inside'
            Assert-Equal 'copy' $env:UV_LINK_MODE 'restored after'
            Assert-Throws { Invoke-TorchRocmHardlinked { throw 'boom' } } 'a failing twin'
            Assert-Equal 'copy' $env:UV_LINK_MODE 'restored after a throw, so torchvision''s venv still copies'
        } finally { $env:UV_LINK_MODE = $saved }
    }

    It 'the import gate takes torch_python.dll as the importer, since _C.pyd is a stub, and keeps every other finding (mutation)' {
        . (Get-ScriptFunctionDefinition -ScriptPath $script:TwinBuilder -FunctionName 'Get-TorchRocmTwinWheelFinding')
        function Get-FreeThreadedWheelFinding { param($Path, $PlatformTag) @() }
        function Get-FreeThreadedWheelImportFinding { param($Path, $AbiTag) @($script:ImportFinding) }
        function Get-PeImportNames { param($Path, [switch]$IncludeDelayLoad) @($script:DllImports) }
        $gate = { Get-TorchRocmTwinWheelFinding -Wheel 'C:\d\torch-1.0-cp314-cp314t-win_amd64.whl' -AbiTag 'cp314t' -TorchPythonDll 'C:\v\torch_python.dll' }
        $none = 'no module of torch-1.0-cp314-cp314t-win_amd64.whl imports python314t.dll'
        $script:ImportFinding = $none
        $script:DllImports = @('python314t.dll', 'KERNEL32.dll')
        Assert-Equal 0 @(& $gate).Count 'torch_python.dll carries python3XYt.dll'
        $script:DllImports = @('python314.dll')
        Assert-Equal $none "$(& $gate)" 'a DLL on the GIL runtime is no importer'
        $script:DllImports = @('python314t.dll')
        $pyd = 'torch/_C.pyd imports python314.dll, not python314t.dll'
        $script:ImportFinding = @($pyd, $none)
        Assert-Equal $pyd "$(& $gate)" 'the DLL clears the none finding alone; a .pyd on the GIL runtime still fails'
    }

    It 'Dockerfile.torch mounts the twin table beside the modules and passes the knob to the torch RUN only' {
        $docker = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\Dockerfile.torch')).Replace("`r", '')
        Assert-Match '(?m)^ARG FT_TORCH_TWIN=1$' $docker 'the knob, as versions.env sets it'
        Assert-Match 'source=linux/scripts/03-media/free-threaded-twins\.txt,target=C:\\bkmnt\\free-threaded-twins\.txt `\r?\n    & ''C:\\bkmnt\\Build-TorchRocmFromSource\.ps1'' [^\r\n]*-FreeThreadedOutputDir ''C:\\torch-rocm-wheels-free-threaded''' $docker 'the torch RUN'
        Assert-Equal 1 ([regex]::Matches($docker, 'source=linux/scripts/03-media/free-threaded-twins\.txt')).Count 'no other RUN re-keys on the table'
        $versions = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')
        Assert-Equal $versions['FT_TORCH_TWIN'] '1' 'the Dockerfile default follows versions.env'
    }
}
