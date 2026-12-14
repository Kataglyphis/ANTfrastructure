#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Harness-style, so the Linux mutation shards, which carry no Pester, can run the recipes that name it.

Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsConfig.Common.psm1') -Force -DisableNameChecking

Describe 'Assert-ConfigKeySet' {
    It 'passes a table of known keys and an absent table' {
        Assert-ConfigKeySet -Config @{ Mode = 'check'; MODE2 = 1 } -Allowed @('Mode', 'Mode2') -Path 'Format' -Source 'x.psd1' -Owner 'Run.ps1'
        Assert-ConfigKeySet -Config $null -Allowed @() -Path 'Format' -Source 'x.psd1' -Owner 'Run.ps1'
    }

    It 'names the file, the full path of an unknown key and the owner, and refuses a value that is no table' {
        Assert-Throws -MessagePattern ([regex]::Escape("x.psd1 sets 'Build.Rows.debug.Tpyo', which is not a setting of Run.ps1")) -Body {
            Assert-ConfigKeySet -Config @{ Tpyo = 1 } -Allowed @('BuildDir') -Path 'Build.Rows.debug' -Source 'x.psd1' -Owner 'Run.ps1'
        }
        Assert-Throws -MessagePattern ([regex]::Escape("x.psd1 sets 'Extra', which is not a setting of Run.ps1")) -Body {
            Assert-ConfigKeySet -Config @{ Build = @{}; Extra = 1 } -Allowed @('Build') -Source 'x.psd1' -Owner 'Run.ps1'
        }
        Assert-Throws -MessagePattern ([regex]::Escape("x.psd1 sets 'Format' to a value Run.ps1 cannot read as a table")) -Body {
            Assert-ConfigKeySet -Config 'check' -Allowed @('Mode') -Path 'Format' -Source 'x.psd1' -Owner 'Run.ps1'
        }
    }
}

Describe 'Get-BuildWorkspaceConfig without a workspace variable' {
    It 'uses the repo root when neither WORKSPACE_ROOT_ENV nor the file names a variable' {
        Invoke-InTestDir -Files @{ 'unnamed.psd1' = "@{ Build = @{ LogDir = 'logs' } }" } -Body { param($dir)
            Invoke-WithEnv @{ BUILD_WINDOWS_CONFIG = $null; WORKSPACE_ROOT_ENV = $null; ANT_CFG_ROOT_PROBE = 'C:\not-the-root' } {
                $result = Get-BuildWorkspaceConfig -DefaultConfigPath (Join-Path $dir 'unnamed.psd1') -RepoRoot 'C:\fallback'
                Assert-Equal 'C:\fallback' $result.WorkspaceRoot 'no named variable leaves the repo root'
            }
        }
    }
}
