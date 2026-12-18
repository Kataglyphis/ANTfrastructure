#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: that lld-link then exports every C API symbol; the merge's tflite plugin link proves that.

Describe 'Build-LitertFromSource: the injected tensorflowlite_c compiles what upstream''s C API target compiles' {
    $script:Script = 'windows\scripts\build\Build-LitertFromSource.ps1'
    . (Get-ScriptFunctionDefinition -ScriptPath $script:Script -FunctionName 'Assert-LitertCapiSourceParity')
    $script:Snippet = [regex]::Match([IO.File]::ReadAllText((Join-Path (Get-RepoRoot) $script:Script)), "(?s)\`$capiSnippet = @'(.*?)'@").Groups[1].Value
    Assert-Match 'add_library\(tensorflowlite_c' $script:Snippet 'the here-string was found'
    $upstream = "add_library(tensorflowlite_c `${TFLITE_C_LIBTYPE}`n  `${TFLITE_SOURCE_DIR}/core/c/c_api.cc`n  `${TFLITE_SOURCE_DIR}/core/c/c_api_create.cc`n" +
        "  `${TFLITE_SOURCE_DIR}/core/c/c_api_experimental.cc`n  `${TFLITE_SOURCE_DIR}/core/c/common.cc`n  `${TFLITE_SOURCE_DIR}/core/c/operator.cc`n)`n"

    $split = $upstream -replace 'operator\.cc', "operator.cc`n  `${TFLITE_SOURCE_DIR}/core/c/c_api_opaque.cc"
    $cases = @(
        @{ Name = 'v2.5.0'; Text = $upstream; Error = $null }
        @{ Name = 'a new split'; Text = $split; Error = 'lacks \$\{TFLITE_SOURCE_DIR\}/core/c/c_api_opaque\.cc' }
        @{ Name = 'no source'; Text = "add_library(tensorflowlite_c SHARED)`n"; Error = 'lists no core/c source' }
        @{ Name = 'no file'; Text = $null; Error = 'is missing' }
    )

    It 'passes v2.5.0''s list and refuses a new source, an empty list or a moved file (mutation)' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "capi-$([guid]::NewGuid().ToString('N'))"
        try {
            foreach ($case in $cases) {
                $file = Join-Path $root "$($case.Name -replace '\W', '-')/CMakeLists.txt"
                if ($null -ne $case.Text) { New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null; [IO.File]::WriteAllText($file, $case.Text) }
                $check = { Assert-LitertCapiSourceParity -UpstreamCmake $file -Snippet $script:Snippet }
                if ($null -eq $case.Error) { & $check } else { Assert-Throws $check $case.Name -MessagePattern $case.Error }
            }
        } finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It 'runs before the snippet is appended' {
        Assert-TestScriptContains -ScriptPath $script:Script -Literal @(
            "Assert-LitertCapiSourceParity -UpstreamCmake (Join-Path `$tfliteSrc 'c\CMakeLists.txt') -Snippet `$capiSnippet`nAdd-Content -Path `$mainCmake") -ReasonPrefix 'the parity gate'
    }
}
