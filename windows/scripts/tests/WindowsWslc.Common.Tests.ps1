#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: a real 'wsl --update' or a real wslc; fakes stand in for both.

Describe 'WindowsWslc.Common' {
  BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsWslc.Common.psm1') -Force
    $script:root = New-TestDir -Prefix 'wslc-'
    function global:FakeWslcOk { 'Copyright (c) Microsoft Corporation.'; 'wslc 3.0.5.0'; $global:LASTEXITCODE = 0 }
    function global:FakeWslcOld { 'wslc 3.0.1.0'; $global:LASTEXITCODE = 0 }
    function global:FakeWslcBroken { 'wslc 3.0.5.0'; $global:LASTEXITCODE = 1 }
  }

  AfterAll {
    Remove-Item Function:\FakeWslcOk, Function:\FakeWslcOld, Function:\FakeWslcBroken -ErrorAction SilentlyContinue
    Remove-TestDir -Path $script:root
  }

  It 'reads the version from wslc''s banner and nothing else' {
    ConvertFrom-WslcVersionText -Text @('Copyright (c) Microsoft', 'wslc 3.0.5.0') | Should -Be ([version]'3.0.5.0')
    ConvertFrom-WslcVersionText -Text @('WSL-Version: 3.0.5.0') | Should -BeNullOrEmpty
    ConvertFrom-WslcVersionText -Text $null | Should -BeNullOrEmpty
  }

  It 'takes the floor from tool-pins.env, and refuses a pins file without it' {
    (Get-WslcMinVersion) -is [version] | Should -BeTrue
    $pins = Join-Path $script:root 'tool-pins.env'
    Set-Content -LiteralPath $pins -Value @('# noforward', 'WSLC_MIN_VERSION=9.1.2')
    Get-WslcMinVersion -PinsPath $pins | Should -Be ([version]'9.1.2')
    Set-Content -LiteralPath $pins -Value 'OTHER=1'
    { Get-WslcMinVersion -PinsPath $pins } | Should -Throw -ExpectedMessage '*WSLC_MIN_VERSION is not pinned*'
    { Get-WslcMinVersion -PinsPath (Join-Path $script:root 'missing.env') } | Should -Throw -ExpectedMessage '*not found*'
  }

  It 'finds wslc on PATH first, then in the WSL install folder a fresh update created' {
    $pathDir = [IO.Directory]::CreateDirectory("$script:root\path").FullName
    $pf = "$script:root\pf"
    $installed = "$pf\WSL\wslc.exe"
    $null = [IO.Directory]::CreateDirectory("$pf\WSL")
    [IO.File]::WriteAllText($installed, '')
    Invoke-WithEnv @{ PATH = $pathDir } { Resolve-WslcExe -ProgramFiles $pf } | Should -Be $installed
    Invoke-WithEnv @{ PATH = $pathDir } { Resolve-WslcExe -ProgramFiles "$script:root\none" } | Should -BeNullOrEmpty
    Invoke-WithEnv @{ PATH = $pathDir } { Resolve-WslcExe -ProgramFiles '' } | Should -BeNullOrEmpty
    [IO.File]::WriteAllText("$pathDir\wslc.exe", '')
    Invoke-WithEnv @{ PATH = $pathDir } { Resolve-WslcExe -ProgramFiles $pf } | Should -Be "$pathDir\wslc.exe"
  }

  It 'reports no version for a missing or failing wslc' {
    Get-WslcVersion -Exe '' | Should -BeNullOrEmpty
    Get-WslcVersion -Exe 'FakeWslcBroken' | Should -BeNullOrEmpty
    Get-WslcVersion -Exe 'FakeWslcOk' | Should -Be ([version]'3.0.5.0')
  }

  It 'names Rancher Desktop''s distros and data folder, and nothing of other distros' {
    $local = [IO.Directory]::CreateDirectory("$script:root\local").FullName
    @(Get-RancherDesktopLeftover -Distro @('Ubuntu-26.04') -LocalAppData $local).Count | Should -Be 0
    $null = [IO.Directory]::CreateDirectory("$local\rancher-desktop")
    $found = @(Get-RancherDesktopLeftover -Distro @('Ubuntu-26.04', 'rancher-desktop', 'rancher-desktop-data') -LocalAppData $local)
    $found -join '|' | Should -BeExactly "WSL distro rancher-desktop|WSL distro rancher-desktop-data|folder $local\rancher-desktop"
  }

  It 'calls wslc current only at or above the floor' -ForEach @(
    @{ Exe = 'FakeWslcOk'; Current = $true }
    @{ Exe = 'FakeWslcOld'; Current = $false }
    @{ Exe = ''; Current = $false }
  ) {
    $state = Get-WslcHostState -Exe $Exe -MinVersion ([version]'3.0.5') -Leftover @()
    $state.Current | Should -Be $Current
    $state.Leftover.Count | Should -Be 0
  }
}

Describe 'Install-Wslc' {
  BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsWslc.Common.psm1') -Force
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\host\Install-Wslc.ps1' -FunctionName Write-Step, Update-Wsl)
    $script:low = [pscustomobject]@{ Exe = 'x'; Version = [version]'3.0.1'; MinVersion = [version]'3.0.5'; Current = $false; Leftover = @() }
    function global:wsl.exe { }
    Mock Write-Host { }
  }

  AfterAll { Remove-Item Function:\wsl.exe -ErrorAction SilentlyContinue }

  It 'only reports an update under -ReportOnly' {
    Set-Variable -Name ReportOnly -Value $true
    Mock wsl.exe { }
    (Update-Wsl -State $script:low).Current | Should -BeFalse
    Should -Invoke wsl.exe -Times 0 -Exactly
  }

  It 'fails loudly when wslc is still below the floor after the update' {
    Set-Variable -Name ReportOnly -Value $false
    Mock wsl.exe { $global:LASTEXITCODE = 0 }
    Mock Get-WslcHostState { $script:low }
    { Update-Wsl -State $script:low } | Should -Throw -ExpectedMessage '*still below 3.0.5*'
    Should -Invoke wsl.exe -Times 1 -Exactly
  }
}

Describe 'Test-HostSetup: Linux containers' {
  BeforeAll {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\host\Test-HostSetup.ps1' -FunctionName Write-Check, Test-HostLinuxContainers)
    Mock Write-Host { }
  }

  It 'passes a current wslc with its storage task, and warns on an old one, each Rancher leftover and a missing task, never failing' -ForEach @(
    @{ Exe = 'wslc.exe'; Version = [version]'3.0.5'; Current = $true; Leftover = @(); Task = 'T'; Warn = 0 }
    @{ Exe = 'wslc.exe'; Version = [version]'3.0.1'; Current = $false; Leftover = @('folder x'); Task = $null; Warn = 3 }
    @{ Exe = $null; Version = $null; Current = $false; Leftover = @('WSL distro rancher-desktop', 'folder x'); Task = $null; Warn = 3 }
  ) {
    $script:Fail = 0
    $script:Warn = 0
    $state = [pscustomobject]@{ Exe = $Exe; Version = $Version; MinVersion = [version]'3.0.5'; Current = $Current; Leftover = $Leftover; MaintenanceTask = $Task }
    Test-HostLinuxContainers -State $state
    $script:Warn | Should -Be $Warn
    $script:Fail | Should -Be 0
  }
}
