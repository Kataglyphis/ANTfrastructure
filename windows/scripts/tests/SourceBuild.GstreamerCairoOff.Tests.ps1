#requires -Version 7.0
# cairo 1.18.4 breaks clang-cl attributes; NOT covered: unknown options or missed requesters, which setup logs show.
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

Describe 'Get-GstMesonSetupArgs keeps cairo independent of other media policy' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/build/Build-GstreamerFromSource.ps1' -FunctionName 'Get-GstMesonSetupArgs')
    function Get-GstGdkPixbufMesonArgs { param([switch]$Cross) @() }
    function Get-GstRocmMesonArgs { param($GpuEnv) @() }

    It 'removes only cairo in the mutant and preserves WASAPI and SVT-JPEG-XS (mutation)' {
        $script:GstTargetArch = 'amd64'
        $script:GstCross = $false
        $script:TfliteIncludeArg = ''
        $script:GstTfliteAvailable = $false
        $script:SkipPluginGate = $true
        $setup = Get-GstMesonSetupFixture
        $control = @(Get-GstMesonSetupArgs @setup)
        Assert-True ($control -contains '-Dgst-plugins-good:cairo=disabled') 'the control executes the real cairo disable'
        Assert-True ($control -contains '-Dgst-plugins-bad:wasapi=disabled') 'the control executes the WASAPI policy'
        Assert-True ($control -contains '-Dgst-plugins-bad:svtjpegxs=enabled') 'the control executes the SVT-JPEG-XS policy'

        $definition = (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/build/Build-GstreamerFromSource.ps1' -FunctionName 'Get-GstMesonSetupArgs').ToString()
        $cairoLine = "(?m)^[ \t]*'-Dgst-plugins-good:cairo=disabled',\r?\n"
        Assert-MatchCount -Expected 1 -Actual $definition -Pattern $cairoLine -Message 'the cairo mutation anchor must be unique'
        $mutant = [regex]::Replace($definition, $cairoLine, '', 1).Replace(
            'function Get-GstMesonSetupArgs {', 'function Get-MutGstCairoMesonSetupArgs {')
        Assert-True ($mutant -match 'function Get-MutGstCairoMesonSetupArgs') 'the mutant must define its own function'
        . ([scriptblock]::Create($mutant))
        $withoutCairo = @(Get-MutGstCairoMesonSetupArgs @setup)
        Assert-Throws {
            Assert-True ($withoutCairo -contains '-Dgst-plugins-good:cairo=disabled') 'the setup args carry the cairo disable'
        } -MessagePattern 'the setup args carry the cairo disable'
        Assert-True ($withoutCairo -contains '-Dgst-plugins-bad:wasapi=disabled') 'cairo removal must not remove WASAPI policy'
        Assert-True ($withoutCairo -contains '-Dgst-plugins-bad:svtjpegxs=enabled') 'cairo removal must not remove SVT-JPEG-XS policy'
        $expected = @($control | Where-Object { $_ -ne '-Dgst-plugins-good:cairo=disabled' }) -join "`n"
        Assert-Equal $expected ($withoutCairo -join "`n") 'no other setup argument may change with cairo'
    }
}
