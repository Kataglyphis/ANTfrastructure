#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# XNNPACK's per-kernel arm64 flags against a stand-in build.ninja; no kernel is compiled.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsSourceBuild.Common.psm1') -DisableNameChecking
Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsXnnpack.Common.psm1') -DisableNameChecking

Describe 'XNNPACK arm64 kernels get the features of their family' {
    It 'gives both i8mm families fp16, as XNNPACK does, and the plain ones only their own (mutation)' {
        Invoke-InTestDir { param($d)
            $families = [ordered]@{ neoni8mm = 'i8mm+fp16'; neoni8mmbf16 = 'i8mm+fp16+bf16'; neondot = 'dotprod'; neonbf16 = 'bf16' }
            $ninja = foreach ($family in $families.Keys) {
                foreach ($i in 1..30) { "build xnnpack-x.dir/src/k$i-minmax-$family.c.obj: CC k$i.c`n  FLAGS = /O2`n" }
            }
            [IO.File]::WriteAllText("$d\build.ninja", ($ninja -join "`n"))
            foreach ($i in 1..10) { [IO.File]::WriteAllText("$d\k$i-asm-aarch64-neon.S", ".text`n") }
            Add-XnnpackArmFeature -BuildDir $d -SourceDir $d
            $text = [IO.File]::ReadAllText("$d\build.ninja")
            foreach ($family in $families.Keys) {
                $found = [regex]::Match($text, "k1-minmax-$family\.c\.obj:[^\n]*\n\s+FLAGS = ([^\n]*)").Groups[1].Value.Trim()
                Assert-Match ([regex]::Escape("armv8.2-a+$($families[$family])") + '(\s|$)') $found $family
            }
        }
    }
}
