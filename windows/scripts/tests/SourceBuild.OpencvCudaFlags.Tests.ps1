#requires -Version 7.0
# OpenCV 5.1's clang warning flags reach nvcc, which forwards them to cl.exe; see docs/windows-compile-failures.md § cl.exe rejects /Wcast-function-type-strict.

Describe 'OpenCV clang warning flags stay off the CUDA objects' {
    It 'guards both module-wide warning flags from CUDA in the OpenCV patch (mutation)' {
        $patch = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\patches\opencv\001-cmake-clang-cl-compat.patch') -Raw
        Assert-Match '(?m)^\+\+\+ b/cmake/OpenCVCompilerOptions\.cmake' $patch 'the patch edits OpenCVCompilerOptions.cmake'
        foreach ($flag in '-Wcast-function-type-strict', '-Wimplicit-fallthrough') {
            $guarded = [regex]::Escape("add_compile_options(`$<`$<NOT:`$<COMPILE_LANGUAGE:CUDA>>:$flag>)")
            Assert-Match "(?m)^\+\s*$guarded" $patch "$flag is guarded from CUDA, or cl.exe fails with D8021"
            Assert-False ($patch -match "(?m)^\+\s*add_compile_options\($([regex]::Escape($flag))\)") "$flag has no unguarded twin"
        }
    }
}
