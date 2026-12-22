#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Callers guard with `if (-not (Invoke-ManualTestExecutable ...))`, so it must return exactly one boolean.

BeforeAll {
    $modDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
    Import-Module (Join-Path $modDir 'WindowsTesting.Common.psm1') -Force -DisableNameChecking

    function Assert-ManualTestOutcome {
        param(
            [Parameter(Mandatory)][bool]$Expected,
            [string]$ExecutableName = 'x.exe'
        )
        Invoke-InTestDir -Prefix 'wtc-' -Files @{ 'x.exe' = "x$([Environment]::NewLine)" } -Body { param($root)
            $result = @(Invoke-ManualTestExecutable -Context ([pscustomobject]@{}) -BuildRoot $root -ExecutableName $ExecutableName)
            $result.Count | Should -Be 1
            $result[0] | Should -Be $Expected
        }
    }
}

# The module resolves Invoke-BuildExternal in its own scope, so only Mock -ModuleName can intercept it.
Describe 'Invoke-ManualTestExecutable' {
    BeforeEach { Mock -ModuleName 'WindowsTesting.Common' Write-BuildLogWarning { } }

    Context 'when the process cannot start (Windows loader/runtime mismatch)' {
        It 'returns exactly one $false instead of throwing' {
            # -1073741515 is STATUS_DLL_NOT_FOUND: an environment problem, not a test failure.
            Mock -ModuleName 'WindowsTesting.Common' Invoke-BuildExternal { throw 'Process exited with exit code -1073741515' }

            Assert-ManualTestOutcome -Expected $false
        }

        It 'also tolerates STATUS_ENTRYPOINT_NOT_FOUND' {
            Mock -ModuleName 'WindowsTesting.Common' Invoke-BuildExternal { throw 'Process exited with exit code -1073741511' }

            Assert-ManualTestOutcome -Expected $false
        }

        It 'names each DLL the program or one of its DLLs misses' {
            Mock -ModuleName 'WindowsTesting.Common' Invoke-BuildExternal { throw 'Process exited with exit code -1073741515' }
            # x.exe finds engine.dll beside it and codec.dll on PATH; only what codec.dll needs is nowhere.
            Mock -ModuleName 'WindowsTesting.Common' Get-PeImportNames {
                switch (Split-Path -Leaf $Path) {
                    'x.exe' { 'engine.dll', 'api-ms-win-crt-heap-l1-1-0.dll' }
                    'engine.dll' { 'codec.dll' }
                    'codec.dll' { 'absent.dll' }
                }
            }
            $files = @{ 'x.exe' = 'x'; 'engine.dll' = 'x'; 'lib/codec.dll' = 'x' }
            Invoke-InTestDir -Prefix 'wtc-' -Files $files -Body { param($root)
                Invoke-WithRuntimePath -RuntimeDirs (Join-Path $root 'lib') -Script {
                    Invoke-ManualTestExecutable -Context ([pscustomobject]@{}) -BuildRoot $root -ExecutableName 'x.exe' | Should -Be $false
                }
            }
            Should -Invoke -ModuleName 'WindowsTesting.Common' Write-BuildLogWarning -Times 1 -Exactly -ParameterFilter {
                $Message -like '*absent.dll, which codec.dll imports, was not found'
            }
            Should -Invoke -ModuleName 'WindowsTesting.Common' Write-BuildLogWarning -Times 1 -Exactly -ParameterFilter { $Message -like '*was not found' }
        }
    }

    Context 'when the process runs' {
        It 'returns exactly one $true' {
            Mock -ModuleName 'WindowsTesting.Common' Invoke-BuildExternal { }

            Assert-ManualTestOutcome -Expected $true
        }
    }

    Context 'when the test itself fails' {
        It 'rethrows anything that is not the loader/runtime mismatch' {
            # A real test failure must reach the caller, or a red suite turns green.
            Mock -ModuleName 'WindowsTesting.Common' Invoke-BuildExternal { throw 'Process exited with exit code 1' }

            Invoke-InTestDir -Prefix 'wtc-' -Files @{ 'x.exe' = "x$([Environment]::NewLine)" } -Body { param($root)
                Assert-Throws -MessagePattern 'exit code 1' -Body {
                    Invoke-ManualTestExecutable -Context ([pscustomobject]@{}) -BuildRoot $root -ExecutableName 'x.exe'
                }
            }
        }
    }

    Context 'when the executable does not exist' {
        It 'warns and returns $false rather than searching forever' {
            Assert-ManualTestOutcome -Expected $false -ExecutableName 'absent.exe'
        }
    }
}
