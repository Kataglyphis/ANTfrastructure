#requires -Version 7.0
# Pins the meson args that keep the Linux-only wayland and VA-API lookups off; NOT covered: whether meson still runs a lookup, which the next setup log shows.
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.MesonArgsFixture.psm1') -ErrorAction Stop

Describe 'Get-GstMesonSetupArgs keeps the Linux-only lookups off' {
    Invoke-GstMesonSetupArgCases -Carried ([ordered]@{
            'gst-plugins-bad:wayland=disabled' = 'passes -Dgst-plugins-bad:wayland=disabled to meson setup'
            'gst-plugins-bad:vulkan-windowing=x11' = 'passes -Dgst-plugins-bad:vulkan-windowing=x11, the only value that skips the wayland-protocols lookup'
            'gst-plugins-bad:va=disabled' = 'passes -Dgst-plugins-bad:va=disabled so forcefallback does not build libva'
        })
}
