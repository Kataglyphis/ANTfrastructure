#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Import-Module (Join-Path $PSScriptRoot '../modules/WindowsScripts.Shared.psm1') -ErrorAction Stop

function Get-OrtWebGpuTestPin {
    ConvertFrom-VersionsEnv -Path (Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent) 'linux/scripts/01-core/versions.env')
}

function Get-OrtWebGpuTestPython {
    $python = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $python) { throw 'python is not on PATH: the DEPS probe is Python and must run for real here' }
    return $python.Source
}

# A fake onnxruntime_pybind11_state whose unregister answers as ORT 1.31.1's does for the listed plugins.
function New-OrtWebGpuTestBinding {
    param([Parameter(Mandatory)][string]$CapiDir, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Registered)
    [void](New-Item -ItemType Directory -Force -Path $CapiDir)
    $names = ($Registered | ForEach-Object { "'$_'" }) -join ', '
    [IO.File]::WriteAllText((Join-Path $CapiDir 'onnxruntime_pybind11_state.py'), @"
class Fail(Exception):
    pass
_registered = set([$names])
def unregister_execution_provider_library(name):
    if name not in _registered:
        raise Fail("[ONNXRuntimeError] : 1 : FAIL : Execution provider library: %s was not registered." % name)
    _registered.discard(name)
"@)
}

Export-ModuleMember -Function Get-OrtWebGpuTestPin, Get-OrtWebGpuTestPython, New-OrtWebGpuTestBinding
