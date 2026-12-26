#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# XNNPACK's arm64 kernel features under clang-cl, shared by the LiteRT and LiteRT-LM builds.

Set-StrictMode -Version Latest

function Add-XnnpackArmAsmFeature {
    param([string]$BuildDir, [string]$SourceDir)

    # The full feature union is safe for assembler files because they emit only written mnemonics.
    $xnnAsmPatched = 0
    $xnnAsmDirs = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($asm in (Get-ChildItem -Path @($BuildDir, $SourceDir) -Recurse -Filter '*.S' -File -ErrorAction SilentlyContinue |
                      Where-Object { $_.Name -match 'asm-aarch64' })) {
        $asmText = Get-Content -LiteralPath $asm.FullName -Raw
        if ($asmText -match '(?m)^\s*\.arch\b') { continue }
        Set-Content -LiteralPath $asm.FullName -Encoding ASCII -Value (".arch armv8.2-a+fp16+dotprod+i8mm+bf16`n" + $asmText)
        [void]$xnnAsmDirs.Add($asm.Directory.Parent.FullName)
        $xnnAsmPatched++
    }
    if ($xnnAsmDirs.Count -gt 0) { Write-Host "XNNPACK asm: kernel roots: $(@($xnnAsmDirs) -join '; ')" }
    if ($xnnAsmPatched -lt 10) {
        throw ("XNNPACK asm: prepended .arch to only $xnnAsmPatched aarch64 .S kernel(s), expected >= 10. " +
               "Either the FetchContent layout moved (searched $BuildDir and $SourceDir) or the " +
               'filename convention changed; without the directive every asm-aarch64-neonfp16arith ' +
               'kernel fails in the integrated assembler.')
    }
    Write-Host "XNNPACK asm: prepended full-union .arch directives to $xnnAsmPatched aarch64 .S kernel(s)"
}

function Add-XnnpackArmFeature {
    <#
    .SYNOPSIS
        Gives a configured XNNPACK build under -BuildDir its per-kernel arm64 features; -SourceDir is searched for .S kernels too.
    #>
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$SourceDir)
    # Per TU, never blanket, and longest token first, because the names nest; see docs/windows-cross-builds.md § Cross machinery the LiteRT branch added
    $xnnFeatureMap = [ordered]@{
        'neoni8mmbf16'  = 'i8mm+fp16+bf16'
        'neonbf16'      = 'bf16'
        'neondotfp16arith' = 'dotprod+fp16'
        'neondot'       = 'dotprod'
        'neonfp16arith' = 'fp16'
        'neonfp16'      = 'fp16'
        'fp16arith'     = 'fp16'
        'neoni8mm'      = 'i8mm+fp16'
        'neonsme2'      = ''   # SME needs armv9 + streaming mode: skip, dispatcher-gated out
        'neonsme'       = ''
    }
    # .S files are excluded: their features come from in-source .arch directives, prepended below.
    [void](Add-NinjaArmFeatureFlags -NinjaFile (Join-Path $BuildDir 'build.ninja') -Label 'XNNPACK microkernel' -Floor 100 -FeatureMap $xnnFeatureMap -TokenPattern '-{0}[.-]' -Include {
        param($line) $line -match 'xnnpack-' -and $line -notmatch '\.S\.obj'
    })

    Add-XnnpackArmAsmFeature -BuildDir $BuildDir -SourceDir $SourceDir
}

Export-ModuleMember -Function Add-XnnpackArmFeature, Add-XnnpackArmAsmFeature
