#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The consumers' presets suite run as they run it, a child pwsh per Pester version; NOT covered: the reader's rules one by one (WindowsCMakePresets.*.Tests.ps1).

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.SharedSuite.psm1') -DisableNameChecking

$script:PresetsSuite = Join-Path (Get-RepoRoot) 'shared\windows\tests\CMakePresets.Integrity.Tests.ps1'
$script:PresetsBase = Join-Path (Get-RepoRoot) 'cmake\presets\KataglyphisPresets.json'
$script:PresetsInclude = 'third_party\ANTfrastructure\cmake\presets'

# <Dir>\repo as one committed consumer tree, with the hub's base file where the submodule puts it.
function script:New-PresetsConsumer([string]$Dir, [string]$Case) {
    $repo = Join-Path $Dir 'repo'
    if (Test-Path -LiteralPath $repo) { Remove-Item -LiteralPath $repo -Recurse -Force }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "fixtures\cmake-presets\$Case") -Destination $repo -Recurse
    $null = New-Item -ItemType Directory -Force -Path (Join-Path $repo $script:PresetsInclude)
    Copy-Item -LiteralPath $script:PresetsBase -Destination (Join-Path $repo $script:PresetsInclude)
    return $repo
}

# Runs the suite and checks "<total>/<failed>" and that the failures name each -Pattern; BUILD_WINDOWS_CONFIG is cleared unless a case sets it.
function script:Assert-PresetsSuite {
    param([string]$Dir, [string]$Version, [string]$Result, [string[]]$Pattern = @(), [hashtable]$Data = @{}, [hashtable]$Environment = @{ BUILD_WINDOWS_CONFIG = $null })
    $r = Invoke-SharedSuite -Suite $script:PresetsSuite -Dir $Dir -Version $Version -Data $Data -Environment $Environment
    Assert-Equal $Result $r.Result $r.Text
    foreach ($p in $Pattern) { Assert-Match $p $r.Text }
}

$script:PesterVersions = @(Get-SharedSuitePesterVersion)

Describe 'shared CMakePresets.Integrity.Tests.ps1' {

    It 'runs under Pester 3.4.0, which run-pester-suite pins, and under Pester 5+' {
        Assert-True ($script:PesterVersions.Count -ge 1) 'no Pester 3.4.0 or 5+ to run the suite with'
        Write-Host "    Pester versions: $($script:PesterVersions -join ', ')"
    }

    foreach ($version in $script:PesterVersions) {
        It "passes a consumer on the hub's base presets whose rows agree, and one without Windows presets or rows (Pester $version)" {
            Invoke-InTestDir { param($d)
                foreach ($case in 'consumer', 'consumer-linux') {
                    $null = New-PresetsConsumer $d $case
                    Assert-PresetsSuite $d $version '10/0'
                }
            }
        }

        It "fails each check on its own defect and names it (Pester $version)" {
            Invoke-InTestDir { param($d)
                $null = New-PresetsConsumer $d 'consumer-broken'
                Assert-PresetsSuite $d $version '10/9' @(
                    "configure preset 'orphan' inherits 'kataglyphis-nope', which does not exist"
                    "'mixed': its parents 'kataglyphis-linux-debug-clang' and 'kataglyphis-linux-debug-gnu' give cacheVariables\.CMAKE_C_COMPILER"
                    "build preset 'on-base' names configure preset 'kataglyphis-debug', which is hidden"
                    "workflow preset 'build-first' step 1 is build 'linux-debug-clang'; CMake wants one configure step, first"
                    'share one binaryDir: x64-ClangCL-Windows-Debug \(\$\{sourceDir\}/build-clangcl-debug/\), x64-ClangCL-Windows-Debug-Copy'
                    "row 'gone' names configure preset 'x64-Gone', which does not exist"
                    "row 'clangcl-release' builds in 'build-release', but 'x64-ClangCL-Windows-Release' resolves binaryDir"
                    "rows 'clangcl-again' and 'clangcl-debug' share BuildDir 'build-clangcl-debug'"
                    "row 'linux' builds 'linux-debug-clang', whose resolved condition is not equals"
                )
            }
        }

        It "fails every case when CMake would refuse the file: a missing include, a name declared twice (Pester $version)" {
            Invoke-InTestDir { param($d)
                $repo = New-PresetsConsumer $d 'consumer'
                Remove-Item -LiteralPath (Join-Path $repo "$script:PresetsInclude\KataglyphisPresets.json")
                Assert-PresetsSuite $d $version '10/10' 'File not found: .*KataglyphisPresets\.json'
                $null = New-PresetsConsumer $d 'consumer-duplicate'
                Assert-PresetsSuite $d $version '10/10' 'Duplicate preset: "kataglyphis-debug"'
            }
        }

        It "wants rows behind Windows presets, takes BUILD_WINDOWS_CONFIG, and refuses a missing -BuildConfigPath (Pester $version)" {
            Invoke-InTestDir { param($d)
                $repo = New-PresetsConsumer $d 'consumer'
                $moved = Join-Path $d 'elsewhere.psd1'
                Move-Item -LiteralPath (Join-Path $repo 'scripts\windows\Build-Windows.config.psd1') -Destination $moved
                Assert-PresetsSuite $d $version '10/1' 'x64-ClangCL-Windows-Release but no Build-Windows\.config\.psd1 rows'
                Assert-PresetsSuite $d $version '10/0' -Environment @{ BUILD_WINDOWS_CONFIG = $moved }
                Assert-PresetsSuite $d $version '10/10' 'no Build-Windows\.config\.psd1 at .*nope\.psd1' -Data @{ BuildConfigPath = (Join-Path $d 'nope.psd1') }
            }
        }
    }
}
