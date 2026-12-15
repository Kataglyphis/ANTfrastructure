#requires -Version 7.0
# cairo's win32 backend crashes clang-cl and has no off switch, so its requesters stay off; NOT covered: an unknown option name or a missed requester, which the next setup log shows.
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.MesonArgsFixture.psm1') -ErrorAction Stop

Describe 'Get-GstMesonSetupArgs keeps cairo out of the build' {
    Invoke-GstMesonSetupArgCases -Carried ([ordered]@{
            'gst-plugins-good:cairo=disabled' = 'disables the cairo-gobject requester in gst-plugins-good'
            'gst-plugins-base:pango=disabled' = 'disables the pangocairo requester in gst-plugins-base'
            'gst-plugins-bad:analyticsoverlay=disabled' = 'disables the pangocairo requester in gst-plugins-bad (analyticsoverlay)'
            'gst-plugins-bad:rsvg=disabled' = 'disables the librsvg and cairo requester in gst-plugins-bad (rsvg)'
            'gst-plugins-bad:ttml=disabled' = 'disables the pango and cairo requester in gst-plugins-bad (ttml)'
            'python=disabled' = 'disables python, so pygobject and pycairo never ask for cairo'
            'devtools=disabled' = 'disables devtools, so GstValidateVideo never asks for cairo'
        }) -Refused ([ordered]@{
            'cairo:win32' = 'does not pass -Dcairo:win32, which cairo 1.18.4 does not have'
            'gst-devtools:dots-viewer' = 'does not pass -Dgst-devtools:dots-viewer, which is not an option name (the option is dots_viewer)'
        })
}
