#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The RDNA4 driver floor reads fakes only, so it runs on every lane, unlike the Windows-bound host gates.

function New-FakeGpuRow {
    param([Parameter(Mandatory)][string]$FriendlyName, [string]$Status = 'OK')
    return [pscustomobject]@{ FriendlyName = $FriendlyName; Status = $Status }
}

function Assert-FloorRefusal {
    param([string]$VersionText, [string]$MessagePattern)
    Assert-Throws -MessagePattern $MessagePattern -Message "an enabled RX 9070 XT with CNVersion '$VersionText' must refuse" -Body {
        Assert-Rdna4DriverFloor -Devices @(New-FakeGpuRow 'AMD Radeon RX 9070 XT') -AdrenalinVersionText $VersionText
    }
}

function Assert-Rdna4FixtureNamesRejected {
    param([string[]]$Name, [string]$Reason)
    foreach ($deviceName in $Name) {
        Assert-Throws -Body {
            Assert-Rdna4DriverFloor -Devices @(New-FakeGpuRow $deviceName) -AdrenalinVersionText '25.8.1'
        } -Message ("$deviceName $Reason")
    }
}

Describe 'Assert-Rdna4DriverFloor (docker/for-win#14977 is fixed from Adrenalin 26.11.2)' {

    # Fake PnP rows and CNVersion text: the gate never reads this host's real GPUs or registry.
    $rdna4On   = New-FakeGpuRow 'AMD Radeon RX 9070 XT'
    $rdna4Off  = New-FakeGpuRow 'AMD Radeon RX 9070 XT' 'Error'
    $igpu      = New-FakeGpuRow 'AMD Radeon(TM) Graphics'
    $nvidia    = New-FakeGpuRow 'NVIDIA GeForce RTX 4090'

    It 'refuses an enabled RDNA4 GPU on a driver older than the floor' {
        Assert-Throws -MessagePattern 'ActivateLayer 0x20' -Body {
            Assert-Rdna4DriverFloor -Devices @($rdna4On, $igpu) -AdrenalinVersionText '26.10.1'
        } -Message 'an enabled RX 9070 XT on a pre-fix driver must fail the preflight loudly'
    }

    It 'names the device, the floor, the found version and the override in the refusal' {
        foreach ($pattern in 'RX 9070 XT', 'Adrenalin 26\.11\.2 or newer', 'Adrenalin 25\.8\.1 under', '-SkipRdna4Gate') {
            Assert-FloorRefusal -VersionText '25.8.1' -MessagePattern $pattern
        }
    }

    It 'passes the floor itself and the release proved on the host' {
        Assert-Rdna4DriverFloor -Devices @($rdna4On) -AdrenalinVersionText '26.11.2'
        Assert-Rdna4DriverFloor -Devices @($rdna4On) -AdrenalinVersionText '26.20.29.02'
        Assert-Rdna4DriverFloor -Devices @($rdna4On) -AdrenalinVersionText '27.1.1'
    }

    It 'compares numerically, not as text' {
        # As text '26.2.1' sorts after '26.11.2'; as a version it is older.
        Assert-FloorRefusal -VersionText '26.2.1' -MessagePattern 'REFUSING'
        Assert-FloorRefusal -VersionText '26.11.1' -MessagePattern 'REFUSING'
    }

    It 'refuses a missing CNVersion and a driver package version in its place' {
        Assert-FloorRefusal -VersionText '' -MessagePattern 'no CNVersion'
        Assert-FloorRefusal -VersionText '32.0.32029.2010' -MessagePattern 'which is no Adrenalin release'
    }

    It 'passes a disabled RDNA4 GPU and hosts with no RDNA4 hardware, whatever the driver' {
        Assert-Rdna4DriverFloor -Devices @($rdna4Off, $igpu) -AdrenalinVersionText '25.8.1'
        Assert-Rdna4DriverFloor -Devices @($igpu, $nvidia) -AdrenalinVersionText ''
        Assert-Rdna4DriverFloor -Devices @() -AdrenalinVersionText ''
    }

    It '-Force downgrades the refusal to a warning (SkipHostChecks path)' {
        Assert-Rdna4DriverFloor -Devices @($rdna4On) -AdrenalinVersionText '25.8.1' -Force -WarningAction SilentlyContinue
    }

    It 'catches other RDNA4 SKUs via the pattern (RX 9060, AI PRO R9700)' {
        Assert-Rdna4FixtureNamesRejected -Name @('AMD Radeon RX 9060 XT', 'AMD Radeon AI PRO R9700') -Reason 'must be judged against the floor'
    }

    It 'survives Adrenalin (TM)-style renames of the FriendlyName' {
        # Drivers have shipped both 'Radeon (TM)' spellings; a rename must not disarm the gate.
        Assert-Rdna4FixtureNamesRejected -Name @('AMD Radeon(TM) RX 9070 XT', 'AMD Radeon (TM) RX 9070 XT') -Reason 'must still be judged against the floor'
    }
}

Describe 'ConvertTo-AdrenalinVersion and the CNVersion read' {

    It 'reads the Adrenalin release from its leading numeric fields' {
        Assert-Equal ([version]'26.20.29') (ConvertTo-AdrenalinVersion -Text '26.20.29.02')
        Assert-Equal ([version]'26.11.0') (ConvertTo-AdrenalinVersion -Text '26.11')
        Assert-Equal ([version]'26.11.2') (ConvertTo-AdrenalinVersion -Text ' 26.11.2 (WHQL)')
    }

    It 'rejects the driver package scheme and non-versions' {
        foreach ($text in '32.0.32029.2010', '31.0.24033.1003', '', 'unknown', '9.1.1') {
            Assert-Null (ConvertTo-AdrenalinVersion -Text $text) "'$text' is no Adrenalin release"
        }
    }

    It 'reads CNVersion from the AMD CN key, not the display driver version' {
        Assert-Equal 'HKLM:\SOFTWARE\AMD\CN' (& (Get-Module WindowsBuildDriver.Common) { $script:AmdCnRegistryPath })
        $state = New-TestCallState -Properties @{ Item = [pscustomobject]@{ CNVersion = '26.20.29.02'; DriverVersion = '32.0.32029.2010' } }
        $prelude = @'
function Get-ItemProperty { param($Path, $Name) $State.Calls.Add("$Path|$Name"); $State.Item }
'@
        Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsBuildDriver.Common.psm1' -FunctionName 'Get-AmdAdrenalinVersionText' -Prelude $prelude -FixtureState $state -Body { param($state)
            Assert-Equal '26.20.29.02' (Get-MutAmdAdrenalinVersionText -RegistryPath 'fixture key')
            Assert-Equal 'fixture key|CNVersion' ($state.Calls -join ',')
            $state.Item = $null
            Assert-Equal '' (Get-MutAmdAdrenalinVersionText -RegistryPath 'fixture key') 'a missing key reads as no version'
            $state.Item = [pscustomobject]@{ DriverVersion = '32.0.32029.2010' }
            Assert-Equal '' (Get-MutAmdAdrenalinVersionText -RegistryPath 'fixture key') 'a missing CNVersion never falls back to the driver package version'
        }
    }
}
