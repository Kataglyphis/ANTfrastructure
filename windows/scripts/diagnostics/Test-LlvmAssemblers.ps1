#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Whether LLVM's assemblers produce the same code as MSVC's for ORT's MLAS and for KleidiAI, at the pinned sources.
.DESCRIPTION
    Run through Invoke-DiagnosticProbe.ps1 against a finished image. MLAS amd64: each .asm through ml64 and llvm-ml.
    KleidiAI: each .S through the chain's route (clang-cl /EP, then armasm64) and through clang-cl alone. A file both
    assemble is SAME when the disassembly matches byte for byte. Not covered: MLAS's arm64 .asm, which only armasm reads.
#>
[CmdletBinding()]
param([string]$Nonce = '')
$ErrorActionPreference = 'Stop'
Import-Module 'C:\bkmnt\modules\WindowsScripts.Shared.psm1' -Force -DisableNameChecking
Write-Host "LLVM assembler probe, nonce $Nonce"

$llvmBin = Split-Path (Get-Command clang-cl.exe -ErrorAction Stop).Source -Parent
$msvcBin = @(Get-ChildItem 'C:\Program Files*\Microsoft Visual Studio\*\*\VC\Tools\MSVC\*\bin\Hostx64' -Directory | Sort-Object FullName)[-1].FullName
$sdkShared = @(Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\Include\*\shared' -Directory | Sort-Object FullName)[-1].FullName
$work = New-TemporaryDirectory -Prefix 'asm-probe-'

# The disassembly of every code section plus the exported symbol names, with file names and section headers dropped.
function Get-ObjectCode([string]$Object) {
    $lines = & (Join-Path $llvmBin 'llvm-objdump.exe') -d --no-show-raw-insn=false $Object 2>&1
    $symbols = & (Join-Path $llvmBin 'llvm-nm.exe') --defined-only --extern-only $Object 2>&1
    return (@($lines | Where-Object { $_ -match '^\s+[0-9a-f]+:' }) + @($symbols | ForEach-Object { ($_ -split '\s+')[-1] } | Sort-Object)) -join "`n"
}

# Runs one assembler; returns the object path, or the first error line.
function Invoke-Assembler([scriptblock]$Command, [string]$Object) {
    $out = & $Command 2>&1
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $Object)) { return [pscustomobject]@{ Ok = $true; Detail = $Object } }
    $first = @($out | Where-Object { "$_" -match 'error' } | Select-Object -First 1)
    return [pscustomobject]@{ Ok = $false; Detail = $(if ($first) { "$($first[0])".Trim() } else { "exit $LASTEXITCODE" }) }
}

function Write-AsmVerdict([string]$Group, [string]$Name, $Msvc, $Llvm) {
    $verdict = if (-not $Msvc.Ok) { "MSVC-FAILS $($Msvc.Detail)" }
    elseif (-not $Llvm.Ok) { "LLVM-FAILS $($Llvm.Detail)" }
    elseif ((Get-ObjectCode $Msvc.Detail) -eq (Get-ObjectCode $Llvm.Detail)) { 'SAME' }
    else { 'DIFFERENT' }
    Write-Host "ASM $Group $Name $verdict"
    return $verdict
}

function Get-Tarball([string]$Url, [string]$Name, [string[]]$Pattern = @()) {
    $archive = Join-Path $work "$Name.tar.gz"
    Invoke-WebRequest -Uri $Url -OutFile $archive -UseBasicParsing
    $dest = [IO.Directory]::CreateDirectory((Join-Path $work $Name)).FullName
    # GNU tar on PATH reads C: as a remote host; Windows' bsdtar does not.
    & (Join-Path $env:SystemRoot 'System32\tar.exe') -xzf $archive -C $dest @Pattern
    if ($LASTEXITCODE -ne 0) { throw "tar failed on $Url" }
    return @(Get-ChildItem -LiteralPath $dest -Directory)[0].FullName
}

function Test-MlasAmd64([string]$OrtRoot) {
    $dir = Join-Path $OrtRoot 'onnxruntime\core\mlas\lib\amd64'
    # llvm-ml wants a section before .xlist/.list, which only steer a listing file, so its copy drops them.
    $llvmDir = [IO.Directory]::CreateDirectory((Join-Path $work 'mlas-llvm')).FullName
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Include '*.asm', '*.inc' -Recurse)) {
        Set-Content -LiteralPath (Join-Path $llvmDir $f.Name) -Value @(Get-Content -LiteralPath $f.FullName | Where-Object { $_ -notmatch '^\s*\.x?list\s*$' })
    }
    foreach ($src in @(Get-ChildItem -LiteralPath $dir -Filter '*.asm' -File)) {
        $a = Join-Path $work "ml64-$($src.BaseName).obj"; $b = Join-Path $work "llvmml-$($src.BaseName).obj"
        $msvc = Invoke-Assembler { & (Join-Path $msvcBin 'x64\ml64.exe') /nologo /c /I $dir /I $sdkShared "/Fo$a" $src.FullName } $a
        $llvm = Invoke-Assembler { & (Join-Path $llvmBin 'llvm-ml.exe') -m64 /nologo /c /I $llvmDir /I $sdkShared "/Fo$b" (Join-Path $llvmDir $src.Name) } $b
        Write-AsmVerdict 'mlas-amd64' $src.Name $msvc $llvm
    }
}

function Test-KleidiaiArm64([string]$Root) {
    $triple = 'aarch64-pc-windows-msvc'
    foreach ($src in @(Get-ChildItem -LiteralPath (Join-Path $Root 'kai') -Recurse -Filter '*.S' -File)) {
        $inc = $src.DirectoryName
        $a = Join-Path $work "armasm-$($src.BaseName).obj"; $b = Join-Path $work "clang-$($src.BaseName).obj"; $pre = "$a.i"
        $msvc = Invoke-Assembler {
            & clang-cl --target=$triple /nologo /P /EP /TC /U__clang__ "/I$Root" "/I$inc" "/Fi$pre" $src.FullName
            if ($LASTEXITCODE -eq 0) { & (Join-Path $msvcBin 'arm64\armasm64.exe') -nologo $pre -o $a }
        } $a
        # The GNU branch of KleidiAI's macros, without the two ELF-only directives COFF has no use for.
        $gnu = "$b.s"
        $llvm = Invoke-Assembler {
            & clang-cl --target=$triple /nologo /P /EP /TC /U_MSC_VER "/I$Root" "/I$inc" "/Fi$gnu.i" $src.FullName
            if ($LASTEXITCODE -eq 0) {
                Set-Content -LiteralPath $gnu -Value @(Get-Content -LiteralPath "$gnu.i" | ForEach-Object { $_ -replace '(^|;)\s*\.(type|size)\s[^;]*', '$1' })
                & clang --target=$triple '-march=armv9.2-a+sve2p1+sme2+i8mm+bf16+fp16+dotprod' -c $gnu -o $b
            }
        } $b
        Write-AsmVerdict 'kleidiai' $src.Name $msvc $llvm
        $raw = Join-Path $work "raw-$($src.BaseName).obj"
        & clang-cl --target=$triple /nologo /c /U_MSC_VER '/clang:-march=armv9.2-a+sve2p1+sme2+i8mm+bf16+fp16+dotprod' "/I$Root" "/I$inc" "/Fo$raw" $src.FullName 2>&1 | Out-Null
        $rawOk = $LASTEXITCODE -eq 0 -and $msvc.Ok -and (Get-ObjectCode $msvc.Detail) -eq (Get-ObjectCode $raw)
        $script:unfiltered.Add($(if ($rawOk) { 'SAME' } else { 'FAILS' }))
    }
}

$pins = Get-Content 'C:\bkmnt\versions.env'
$commit = ($pins | Where-Object { $_ -match '^ONNXRUNTIME_WINDOWS_SOURCE_COMMIT=' }) -replace '^[^=]+=', ''
Write-Host "ORT $commit; llvm $llvmBin; msvc $msvcBin"
$ort = Get-Tarball "https://github.com/microsoft/onnxruntime/archive/$commit.tar.gz" 'ort' @('*/onnxruntime/core/mlas/*', '*/cmake/deps.txt')
$mlas = @(Test-MlasAmd64 $ort)
$row = @(Get-Content (Join-Path $ort 'cmake\deps.txt') | Where-Object { $_ -match '^kleidiai;' })[0].Trim() -split ';'
$kai = Get-Tarball $row[1] 'kleidiai'
$unfiltered = [Collections.Generic.List[string]]::new()
$kleidi = @(Test-KleidiaiArm64 $kai)
foreach ($set in @(@('mlas-amd64', $mlas), @('kleidiai', $kleidi), @('kleidiai-clang-cl-direct', @($unfiltered)))) {
    $groups = $set[1] | ForEach-Object { ($_ -split ' ')[0] } | Group-Object | ForEach-Object { "$($_.Name)=$($_.Count)" }
    Write-Host "ASM-SUMMARY $($set[0]) files=$($set[1].Count) $($groups -join ' ')"
}
$global:LASTEXITCODE = 0
Write-Host "ASM-SUMMARY mlas-arm64 asm=$(@(Get-ChildItem (Join-Path $ort 'onnxruntime\core\mlas\lib\arm64') -Filter '*.asm' -ErrorAction SilentlyContinue).Count) aarch64-S=$(@(Get-ChildItem (Join-Path $ort 'onnxruntime\core\mlas\lib\aarch64') -Filter '*.S' -ErrorAction SilentlyContinue).Count)"
