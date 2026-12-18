#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The sitecustomize shim keeps its cross EXT_SUFFIX pin only; not covered: the native platform name itself, which Test-Container.ps1's smoke checks.

Describe 'Write-PythonDllDirectoryShim leaves the platform to CPython' {
    It 'patches no sysconfig.get_platform() and takes no platform override (mutation)' {
        Invoke-InTestDir { param($d)
            $shim = [System.IO.File]::ReadAllText((Write-PythonDllDirectoryShim -SitePackages $d -OpenCvArchDir 'arm64' -CrossExtTag 'win_arm64'))
            Assert-False ($shim -match 'get_platform\s*=') 'a patched get_platform() would hide a CPython that misnames its platform from the smoke'
            Assert-Match "_target_tag = 'win_arm64'" $shim 'the cross EXT_SUFFIX pin stays'
        }
        Assert-False ((Get-Command Write-PythonDllDirectoryShim).Parameters.ContainsKey('PlatformName')) 'no platform override to pass'
    }
}
