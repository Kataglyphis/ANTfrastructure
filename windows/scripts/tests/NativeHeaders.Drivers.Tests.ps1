#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The drivers of shared/native/tests with clang-cl; the Linux suites never compile a header's _WIN32 half.

Import-TestRepoModule -Name 'WindowsScripts.Shared', 'WindowsSourceBuild.Common'

# One row a driver: a run for each scenario, '' for a driver that takes none.
$script:NativeDrivers = [ordered]@{
    environment    = ''
    file_read      = 'devices', 'missing', 'directory', 'device', 'exact'
    install_paths  = 'bin', 'flat', 'bundle', 'precedence', 'marker', 'order', 'user-dirs', 'self', 'modules'
    log_level      = ''
    ort_plugin_eps = ''
    ort_tensor_io  = ''
    temp_files     = ''
    usable_cpus    = 'walk', 'outside', 'v1', 'malformed', 'self'
    utf8_path      = ''
}

function script:Build-NativeDriver {
    param([string]$Name, [string]$Directory)
    $native = Join-Path (Get-RepoRoot) 'shared/native'
    $driver = Join-Path $Directory "$($Name.Replace('_', '-'))-driver.exe"
    # The consumers' standard, and the warnings of native-driver-fixture.sh.
    $output = & $script:ClangCl /nologo /std:c++latest /EHsc /W4 /WX -Wpedantic -Wshadow -Wconversion -Wsign-conversion `
        -Wold-style-cast -Wno-deprecated-declarations "/I$native" "/Fo$driver.obj" "/Fe$driver" "$native/tests/${Name}_test.cpp" 2>&1
    Assert-Equal 0 $LASTEXITCODE "clang-cl, ${Name}_test.cpp: $($output -join "`n")"
    return $driver
}

function script:Assert-NativeDriver {
    param([string]$Driver, [string]$Scenario, [string]$Directory)
    # A scenario finds its tree made; the other drivers make theirs or need none.
    $arguments = @(Join-Path $Directory 'tree')
    if ($Scenario) { $arguments = @($Scenario, (New-Item -ItemType Directory -Path (Join-Path $Directory "tree-$Scenario")).FullName) }
    $output = & $Driver @arguments 2>&1
    Assert-Equal 0 $LASTEXITCODE "$(Split-Path $Driver -Leaf) ${Scenario}: $($output -join "`n")"
}

# Visual Studio's own clang-cl, not the PATH's: the standard library beside it refuses an older one.
$script:ClangCl = Join-Path "$(Get-VisualStudioInstallPath -AllowMissing)" 'VC\Tools\Llvm\x64\bin\clang-cl.exe'
# CI must have the toolchain, another Windows host may lack it.
if ($env:GITHUB_ACTIONS -ne 'true' -and -not (Test-Path -LiteralPath $script:ClangCl)) {
    Write-Host '::notice::NativeHeaders.Drivers SKIPPED: it needs the C++ tools of Visual Studio with its Clang compiler'
    return
}

$before = @(Get-ChildItem Env:)
try {
    Enter-VsDevCmdEnvironment -Arch amd64
    Describe 'the shared C++ headers on Windows' {
        It 'every driver has its row' {
            $sources = Get-ChildItem -Path (Join-Path (Get-RepoRoot) 'shared/native/tests') -Filter '*_test.cpp'
            Assert-Equal (($sources.BaseName -replace '_test$' | Sort-Object) -join ' ') (($script:NativeDrivers.Keys | Sort-Object) -join ' ')
        }

        foreach ($name in $script:NativeDrivers.Keys) {
            It "$name.hpp" {
                Invoke-InTestDir {
                    param($dir)
                    $driver = Build-NativeDriver -Name $name -Directory $dir
                    $temp = (New-Item -ItemType Directory -Path (Join-Path $dir 'temp')).FullName
                    Invoke-WithEnv -Vars @{ TMP = $temp; TEMP = $temp } -Body {
                        foreach ($scenario in $script:NativeDrivers[$name]) { Assert-NativeDriver -Driver $driver -Scenario $scenario -Directory $dir }
                    }
                    Assert-Equal 0 @(Get-ChildItem -LiteralPath $temp).Count 'files left in the temp directory'
                }
            }
        }
    }
} finally {
    Get-ChildItem Env: | Where-Object Name -NotIn $before.Name | Remove-Item
    $before | ForEach-Object { Set-Item -LiteralPath "Env:$($_.Name)" -Value $_.Value }
}
