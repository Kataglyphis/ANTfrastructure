#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Pins and scripts only; not covered: whether the upstream fixes build on a Windows host, which only a Windows chain run shows.

function script:Read-RepoText([string]$Path) { Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) $Path) }

Describe 'OpenCV builds dnn_superres again' {
    It 'pins an opencv_contrib whose dnn_superres no longer uses ENGINE_CLASSIC (opencv_contrib#4166, 5.1.0) (mutation)' {
        $pin = Get-TestVersionPin 'OPENCV_VERSION'
        Assert-True ($pin -ge [version]'5.1.0') "OPENCV_VERSION=$pin predates opencv_contrib#4166: dnn_superres fails to build on ENGINE_CLASSIC"
        Assert-False ((Read-RepoText 'windows\scripts\build\Build-OpencvFromSource.ps1') -match 'BUILD_opencv_dnn_superres=OFF') 'the module stays on; restore the pin instead'
    }
}

Describe 'The Flutter SDK''s own dartdoc writes the API docs' {
    It 'pins a Flutter whose bundled dartdoc survives a CRLF doc-import (dartdoc#4268, 3.50.0) (mutation)' {
        $pin = Get-TestVersionPin 'FLUTTER_VERSION'
        Assert-True ($pin -ge [version]'3.50.0') "FLUTTER_VERSION=$pin predates dartdoc#4268: dart doc crashes in _stripDocImports on a CRLF checkout"
    }
}
