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

Describe 'The dormant LiteRT-LM CMake lane carries no sentencepiece or tokenizers-cpp fix its pins already hold' {
    It 'pins LiteRT-LM 0.20.1 or later, which fetches sentencepiece v0.2.2 and tokenizers-cpp c586c52 (mutation)' {
        $pin = Get-TestVersionPin 'LITERT_LM_VERSION'
        Assert-True ($pin -ge [version]'0.20.1') "LITERT_LM_VERSION=$pin predates sentencepiece v0.2.2: -fPIC and minloglevel need their edits back"
    }

    It 'edits no -fPIC flag and no error.cc, which v0.2.2 no longer has, and keeps the spm CLI tool skip (mutation)' {
        $asset = Read-RepoText 'windows\scripts\patches\litert-lm\sentencepiece-winfix.cmake'
        Assert-False $asset.Contains('-fPIC') 'v0.2.2 sets -fPIC only under if(NOT WIN32)'
        Assert-False $asset.Contains('error.cc') 'a patch_regex_replace_required on a missing file fails the configure'
        Assert-Match 'add_executable\(spm_encode spm_encode_main\.cc\)' $asset 'the CLI tools still cannot link'
    }

    It 'renames no tokenizers-cpp library, which keys tokenizers_c.lib on WIN32 itself, but still LiteRT-LM''s own import (mutation)' {
        Assert-False (Test-Path -LiteralPath (Join-Path (Get-RepoRoot) 'windows\scripts\patches\litert-lm\tokenizers_libname_patch.cmake')) 'the PATCH_COMMAND asset is gone'
        $script = Read-RepoText 'windows\scripts\build\Build-LitertLmFromSource.ps1'
        Assert-False $script.Contains('tokenizers_libname_patch') 'no PATCH_COMMAND names it'
        Assert-True $script.Contains("`$tk.Replace('libtokenizers_c.a', 'tokenizers_c.lib')") 'v0.20.1''s tokenizers.cmake still imports libtokenizers_c.a'
    }
}
