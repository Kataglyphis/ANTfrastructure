#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# The VP8 gates over a fake gst-launch (docs/windows-media-failures.md); a real webrtcsink session and libvpx's output are not covered.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsGstPlugins.Common.psm1') -Force -DisableNameChecking

# One fakesink chain line per frame, none when it is handed $env:FAKE_VP8_BREAKS; it always exits 0.
$script:fakeVp8Gst = @'
$frames = [int](("$args" | Select-String 'num-buffers=(\d+)').Matches[0].Groups[1].Value)
if ($env:FAKE_VP8_BREAKS -and ($args -contains $env:FAKE_VP8_BREAKS)) { $frames = 0 }
@(if ($frames -gt 0) { 1..$frames }) | ForEach-Object { '/GstPipeline:pipeline0/GstFakeSink:sink: last-message = chain   ******* (sink:sink)' }
exit 0
'@

Describe 'VP8 with webrtcsink''s encoder settings' {

    It 'encodes with every webrtcsink vp8enc and rtpvp8pay setting, then depayloads and decodes (mutation)' {
        $pipeline = @(Get-GstVp8RealtimePipeline -Frames 60)
        foreach ($setting in 'deadline=1', 'target-bitrate=2048000', 'cpu-used=-16', 'keyframe-max-dist=2000', 'keyframe-mode=disabled', 'end-usage=cbr',
            'buffer-initial-size=100', 'buffer-optimal-size=120', 'buffer-size=150', 'max-intra-bitrate=250', 'error-resilient=default', 'lag-in-frames=0',
            'mtu=1200', 'picture-id-mode=15-bit', 'rtpvp8depay', 'vp8dec', 'width=640,height=480,framerate=30/1', 'num-buffers=60') {
            Assert-True (@($pipeline | Where-Object { $_ -like "*$setting*" }).Count -eq 1) "the pipeline carries $setting"
        }
        $without = @(Get-GstVp8RealtimePipeline -Frames 60 -Without 'keyframe-mode')
        Assert-Equal ($pipeline.Count - 1) $without.Count '-Without drops exactly one setting'
        Assert-False ($without -contains 'keyframe-mode=disabled') '-Without drops the named setting'
    }

    It 'passes only when every frame decodes, and bisects a silent loss setting by setting (mutation)' {
        Invoke-InTestDir -Files @{ 'gst.ps1' = $script:fakeVp8Gst } -Body {
            param($root)
            $gst = Join-Path $root 'gst.ps1'
            try {
                Assert-GstVp8RealtimeRoundTrip -GstLaunch $gst -Frames 60
                $env:FAKE_VP8_BREAKS = 'keyframe-mode=disabled'
                $why = try { Assert-GstVp8RealtimeRoundTrip -GstLaunch $gst -Frames 60; '' } catch { "$_" }
                Assert-Match 'vp8dec decoded 0 of 60 frames' $why 'an exit code of 0 with no frames fails'
                Assert-Match 'without keyframe-mode: exit 0, 60 of 60 frames decoded' $why 'the bisect names the setting'
                Assert-Match 'without deadline: exit 0, 0 of 60 frames decoded' $why 'the other settings stay broken'
            } finally { Remove-Item Env:\FAKE_VP8_BREAKS -ErrorAction SilentlyContinue }
        }
    }

    It 'the smoke gate runs the settings round trip and a VP8 WebRTC session (mutation)' {
        $smoke = (Get-TestRepoText 'windows\scripts\build\Test-Container.ps1').Replace("`r", '')
        Assert-Match 'Assert-GstVp8RealtimeRoundTrip -GstLaunch ' $smoke 'the settings round trip'
        Assert-Match "Assert-WebRtcLoopbackSmoke [^\n]*-VideoCaps 'video/x-vp8'" $smoke 'the VP8 session'
        Assert-Match '\$loopback\.VideoCaps = \$VideoCaps' $smoke 'the helper hands the caps to the loopback'
        $module = (Get-TestRepoText 'windows\scripts\modules\WindowsGstPlugins.Common.psm1').Replace("`r", '')
        Assert-Match 'video-caps=\$VideoCaps ' $module 'webrtcsink is offered the caps the caller asks for'
        Assert-Match '-LogDir \$LogDir -VideoCaps \$VideoCaps' $module 'the assert hands its caps to the loopback'
    }
}
