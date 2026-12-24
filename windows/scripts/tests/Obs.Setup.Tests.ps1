#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Set-StrictMode -Version Latest

Describe 'Install-ObsSetup' {
    BeforeAll {
        $script:installer = Join-Path $PSScriptRoot '../../../shared/obs/Install-ObsSetup.ps1'
        # The cmdlet exists only on Windows, and Pester mocks only a command that exists.
        function global:Get-PnpDevice { [CmdletBinding()] param([switch] $PresentOnly, [string[]] $Class) }
        function script:New-Device($Class, $Name, $Id) { [pscustomobject]@{ Class = $Class; FriendlyName = $Name; InstanceId = $Id } }
        function script:Install-Setup([hashtable] $With = @{}) {
            & $script:installer -ConfigRoot $script:root -RecordingPath 'D:\Videos' @With 3> $null
        }
        function script:Read-Scenes { Get-Content -Raw (Join-Path $script:root 'basic/scenes/Kataglyphis.json') | ConvertFrom-Json }
    }
    AfterAll {
        Remove-Item Function:\Get-PnpDevice -ErrorAction SilentlyContinue
    }
    BeforeEach {
        Mock Get-Process { }
        Mock Get-PnpDevice { $connected | Where-Object Class -In $Class }
        $script:root = Join-Path $TestDrive ([guid]::NewGuid())
        $connected = @(
            New-Device 'Camera' 'Cam: One' 'USB\VID_1234&PID_0001&MI_00\7&ABC&0&0000'
            New-Device 'Camera' 'Scanner' 'ROOT\IMAGE\0000'
            New-Device 'AudioEndpoint' 'Speakers (Desk)' 'SWD\MMDEVAPI\{0.0.0.00000000}.{AAAA}'
            New-Device 'AudioEndpoint' 'Microphone (Desk)' 'SWD\MMDEVAPI\{0.0.1.00000000}.{BBBB}'
        )
    }

    It 'writes the camera the way OBS stores it' {
        Install-Setup
        $webcam = (Read-Scenes).sources | Where-Object name -EQ 'Webcam'
        $webcam.settings.video_device_id | Should -BeExactly 'Cam#3A One:\\?\usb#22vid_1234&pid_0001&mi_00#227&abc&0&0000#22{65e8773d-8f56-11d0-a3b9-00a0c9223196}\global'
    }

    It 'uses the default microphone, or the named input and never an output' {
        Install-Setup
        (Read-Scenes).AuxAudioDevice1.settings.device_id | Should -BeExactly 'default'
        Install-Setup @{ Microphone = 'Desk'; Force = $true }
        (Read-Scenes).AuxAudioDevice1.settings.device_id | Should -BeExactly '{0.0.1.00000000}.{bbbb}'
    }

    It 'asks for a name when two cameras are connected, and writes nothing' {
        $connected += New-Device 'Image' 'Cam Two' 'USB\VID_1234&PID_0002\1'
        { Install-Setup } | Should -Throw '*found 2*Cam Two*'
        Test-Path $script:root | Should -BeFalse
        { Install-Setup @{ Camera = 'Two' } } | Should -Not -Throw
    }

    It 'keeps an installed copy unless -Force, which backs it up' {
        Install-Setup
        { Install-Setup } | Should -Throw '*already installed*'
        Install-Setup @{ Force = $true }
        @(Get-ChildItem (Join-Path $script:root 'kataglyphis') -Recurse -Filter 'Kataglyphis.json').Count | Should -Be 1
    }

    It 'refuses while OBS runs' {
        Mock Get-Process { [pscustomobject]@{ Name = 'obs64' } } -ParameterFilter { $Name -eq 'obs64' }
        { Install-Setup } | Should -Throw '*Close OBS first*'
    }

    It 'fills the profile' {
        Install-Setup @{ Encoder = 'x264' }
        $ini = Get-Content -Raw (Join-Path $script:root 'basic/profiles/Kataglyphis/basic.ini')
        $ini | Should -Match '(?m)^RecEncoder=x264\r?$'
        $ini | Should -Match '(?m)^FilePath=D:\\\\Videos\r?$'
    }

    It 'connects every scene item, and the silhouette filter to its camera and script' {
        Install-Setup
        $scenes = Read-Scenes
        $items = $scenes.sources | Where-Object id -EQ 'scene' | ForEach-Object { $_.settings.items }
        $items | ForEach-Object { $_.source_uuid | Should -BeIn $scenes.sources.uuid }
        $filters = ($scenes.sources | Where-Object name -EQ 'Webcam silhouette').filters
        $filters.id | Should -Be @('background_removal', 'kataglyphis_silhouette')
        $filters[1].settings.camera | Should -BeIn $scenes.sources.name
        Get-Content -Raw $scenes.modules.'scripts-tool'[0].path | Should -Match 'id = "kataglyphis_silhouette"'
    }
}
