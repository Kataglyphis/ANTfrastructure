#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# The shared steps of a Windows GPU package's check; a stand-in for Python records what it would run.

Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsGpuPackageCheck.Common.psm1') -Force -DisableNameChecking

# A candidate, its evidence folder and the variables of a hand run; Body gets the root and Python's calls.
function Invoke-InGpuCheck {
    param([string[]]$Archive = @('app.zip'), [string]$Provider = 'directml', [int]$PythonCode = 0, [Parameter(Mandatory)][scriptblock]$Body)
    $files = @{ 'tree/app-1/app.exe' = 'program'; 'packages/notes.txt' = ''; 'evidence/first_1.json' = '[]'; 'evidence/twice_1.json' = '[]'; 'evidence/twice_2.json' = '[]' }
    Invoke-InTestDir -Files $files -FixtureArgumentList $Archive, $Provider, $PythonCode, $Body -Body {
        param($dir, $names, $on, $code, $test)
        foreach ($name in $names) { [IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $dir 'tree'), (Join-Path $dir "packages/$name")) }
        $vars = @{ GPU_PACKAGE_DIR = Join-Path $dir 'packages'; GPU_EVIDENCE_DIR = Join-Path $dir 'evidence'; GPU_VENDOR = 'amd'; GPU_PROVIDER = $on; GPU_DEVICE_INDEX = '2' }
        $python = [pscustomobject]@{ Calls = [Collections.Generic.List[object]]::new(); Code = $code }
        $real = { param($state, $words) if (-not (Test-Path -LiteralPath $words[1])) { throw "no script $($words[1])" } }
        Invoke-WithEnv $vars { Invoke-WithTestNativeCommand -Name python -FixtureState $python -Implementation $real -Body { & $test $dir $python } }
    }
}

function Get-PythonCall([object]$Python) {
    return @($Python.Calls | ForEach-Object { "$($_[0]) $(Split-Path -Leaf $_[1]) $(($_ | Select-Object -Skip 2) -join ' ')" }) -join ';'
}

Describe 'The shared steps of a GPU package check' {
    It 'unpacks the ZIP beside the packages and leaves them alone' {
        Invoke-InGpuCheck -Body { param($dir)
            Assert-Equal (Join-Path $dir 'unpacked') (Expand-GpuPackage) 'the folder'
            Assert-Equal 'program' ([IO.File]::ReadAllText((Get-GpuPackageFile (Join-Path $dir 'unpacked') 'app.exe'))) 'the program'
            Assert-Equal 'app.zip notes.txt' ((Get-ChildItem -LiteralPath (Join-Path $dir 'packages') -Name) -join ' ') 'the packages'
        }
    }
    It 'refuses a candidate with no ZIP or two' {
        Invoke-InGpuCheck -Archive 'a.zip', 'b.zip' -Body { Assert-Throws { Expand-GpuPackage } 'two' -MessagePattern 'Expected one \*\.zip in .+, found 2' }
        Invoke-InGpuCheck -Archive @() -Body { Assert-Throws { Expand-GpuPackage } 'none' -MessagePattern 'Expected one \*\.zip in .+, found 0' }
    }
    It 'checks the adapter for DirectML only' {
        Invoke-InGpuCheck -Body { param($dir, $python)
            Assert-GpuAdapter
            Assert-Equal '-I verify-dxgi-adapter.py --vendor amd --index 2' (Get-PythonCall $python) 'the vendor and the adapter'
        }
        Invoke-InGpuCheck -Provider cuda -Body { param($dir, $python)
            Assert-GpuAdapter
            Assert-Equal 0 $python.Calls.Count 'CUDA has no adapter'
        }
        Invoke-InGpuCheck -PythonCode 1 -Body { Assert-Throws { Assert-GpuAdapter } 'another card' -MessagePattern 'DXGI adapter 2 is not a physical amd GPU' }
    }
    It 'wants one profile with operators on the provider' {
        Invoke-InGpuCheck -Provider cuda -Body { param($dir, $python)
            Assert-GpuProfile first
            Assert-Equal "-I verify_ort_profile.py $(Join-Path $dir 'evidence' 'first_1.json') --device cuda" (Get-PythonCall $python) 'the profile'
            Assert-Throws { Assert-GpuProfile twice } 'a second session' -MessagePattern 'Expected one twice\*\.json in .+, found 2'
            Assert-Throws { Assert-GpuProfile none } 'no profile' -MessagePattern 'Expected one none\*\.json in .+, found 0'
        }
        Invoke-InGpuCheck -PythonCode 1 -Body { Assert-Throws { Assert-GpuProfile first } 'the CPU only' -MessagePattern 'No model operator of first ran on directml' }
    }
}
