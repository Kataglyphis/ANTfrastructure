#requires -Version 7.0
# Windows builds OpenCV's bundled libpng, and nothing else fails if its bump is no longer applied.

Describe 'OpenCV bundles libpng 1.6.59' {
    It 'applies the libpng patch with the general patches (mutation)' {
        $script = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\build\Build-OpencvFromSource.ps1') -Raw
        Assert-Match "(?m)^\s*Invoke-SourcePatch [^\r\n]*'opencv\\002-libpng-1\.6\.59\.patch'\) -SourceDir \`$mainSrc " $script 'the patch is applied to the main source'
        $patch = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\patches\opencv\002-libpng-1.6.59.patch') -Raw
        Assert-Match '(?m)^\+#define PNG_LIBPNG_VER_STRING "1\.6\.59"' $patch 'the patch raises the bundled version'
    }
}
