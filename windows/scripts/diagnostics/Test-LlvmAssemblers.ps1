#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Whether LLVM's assemblers produce the same code as MSVC's for ORT's MLAS and for KleidiAI, at the pinned sources.
.DESCRIPTION
    Run through Invoke-DiagnosticProbe.ps1 against a finished image. MLAS amd64: each .asm through ml64 and llvm-ml.
    KleidiAI and MLAS arm64: each kernel through armasm64, as the chain and ORT run it, and its GNU twin through clang. A file both
    assemble is SAME when the disassembly matches byte for byte. Not covered: running any kernel.
#>
[CmdletBinding()]
param([string]$Nonce = '')
$ErrorActionPreference = 'Stop'
Import-Module 'C:\bkmnt\modules\WindowsScripts.Shared.psm1' -Force -DisableNameChecking
Import-Module 'C:\bkmnt\modules\WindowsToolchainProbe.Common.psm1' -Force -DisableNameChecking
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

# Each side's scriptblock takes the object path it must write.
function Invoke-AsmPair([string]$Group, [string]$Name, [scriptblock]$Msvc, [scriptblock]$Llvm) {
    $a = Join-Path $work "$Group-msvc-$Name.obj"; $b = Join-Path $work "$Group-llvm-$Name.obj"
    $baseline = Invoke-ProbeTool -Output $a -Command { & $Msvc $a }
    $twin = Invoke-ProbeTool -Output $b -Command { & $Llvm $b }
    $verdict = Get-ToolPairVerdict -Msvc $baseline -Llvm $twin -Fingerprint { param($o) Get-ObjectCode $o }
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
        Invoke-AsmPair 'mlas-amd64' $src.Name {
            param($o) & (Join-Path $msvcBin 'x64\ml64.exe') /nologo /c /I $dir /I $sdkShared "/Fo$o" $src.FullName
        } { param($o) & (Join-Path $llvmBin 'llvm-ml.exe') -m64 /nologo /c /I $llvmDir /I $sdkShared "/Fo$o" (Join-Path $llvmDir $src.Name) }
    }
}

# The GNU branch of the arm64 macros (_MSC_VER undefined), without the two ELF-only directives COFF has no use for.
function Invoke-ClangGnuArm64([string]$Source, [string]$Object, [string[]]$Include) {
    $pre = "$Object.s"
    # Assembler-with-cpp mode passes a '# comment' line through, where a C preprocessor stops at it.
    & clang --target=aarch64-pc-windows-msvc -E -P -x assembler-with-cpp -U_MSC_VER @($Include | ForEach-Object { "-I$_" }) -o "$pre.i" $Source
    if ($LASTEXITCODE -ne 0) { return }
    Set-Content -LiteralPath $pre -Value @(Get-Content -LiteralPath "$pre.i" | ForEach-Object { $_ -replace '(^|;)\s*\.(type|size)\s[^;]*', '$1' })
    & clang --target=aarch64-pc-windows-msvc '-march=armv9.2-a+sve2p1+sme2+i8mm+bf16+fp16+dotprod' -c $pre -o $Object
}

function Test-KleidiaiArm64([string]$Root) {
    foreach ($src in @(Get-ChildItem -LiteralPath (Join-Path $Root 'kai') -Recurse -Filter '*.S' -File)) {
        $inc = @($Root, $src.DirectoryName)
        Invoke-AsmPair 'kleidiai' $src.Name {
            param($o)
            & clang-cl --target=aarch64-pc-windows-msvc /nologo /P /EP /TC /U__clang__ @($inc | ForEach-Object { "/I$_" }) "/Fi$o.i" $src.FullName
            if ($LASTEXITCODE -eq 0) { & (Join-Path $msvcBin 'arm64\armasm64.exe') -nologo "$o.i" -o $o }
        } { param($o) Invoke-ClangGnuArm64 $src.FullName $o $inc }
    }
}

# ORT's Windows arm64 rule: MSVC's cl /P, then armasm64; the twin is the same kernel's GNU .S under aarch64/.
function Test-MlasArm64([string]$OrtRoot) {
    $lib = Join-Path $OrtRoot 'onnxruntime\core\mlas\lib'
    $gnuDir = Join-Path $lib 'aarch64'
    $sdkInc = @($sdkShared, (Join-Path (Split-Path $sdkShared -Parent) 'um'))
    $pairs = @(Get-ChildItem -LiteralPath (Join-Path $lib 'arm64') -Filter '*.asm' -File | ForEach-Object { , @($_.FullName, (Join-Path $gnuDir "$($_.BaseName).S")) }) +
        @(Get-ChildItem -LiteralPath $gnuDir -Filter '*_sve_asm.S' -File | ForEach-Object { , @($_.FullName, $_.FullName) })
    foreach ($pair in $pairs) {
        Invoke-AsmPair 'mlas-arm64' (Split-Path $pair[0] -Leaf) {
            param($o)
            & (Join-Path $msvcBin 'arm64\cl.exe') /nologo /P @(@((Split-Path $pair[0] -Parent)) + $sdkInc | ForEach-Object { "/I$_" }) "/Fi$o.i" $pair[0]
            if ($LASTEXITCODE -eq 0) { & (Join-Path $msvcBin 'arm64\armasm64.exe') -nologo "$o.i" $o }
        } { param($o) Invoke-ClangGnuArm64 $pair[1] $o @($gnuDir) }
    }
}

$commit = (ConvertFrom-VersionsEnv -Path 'C:\bkmnt\versions.env')['ONNXRUNTIME_WINDOWS_SOURCE_COMMIT']
Write-Host "ORT $commit; llvm $llvmBin; msvc $msvcBin"
$ort = Get-Tarball "https://github.com/microsoft/onnxruntime/archive/$commit.tar.gz" 'ort' @('*/onnxruntime/core/mlas/*', '*/cmake/deps.txt')
$verdicts = [ordered]@{ 'mlas-amd64' = @(Test-MlasAmd64 $ort) }
$row = @(Get-Content (Join-Path $ort 'cmake\deps.txt') | Where-Object { $_ -match '^kleidiai;' })[0].Trim() -split ';'
$verdicts['kleidiai'] = @(Test-KleidiaiArm64 (Get-Tarball $row[1] 'kleidiai'))
$verdicts['mlas-arm64'] = @(Test-MlasArm64 $ort)
$verdicts.GetEnumerator() | ForEach-Object { Write-Host (Format-VerdictSummary -Tag 'ASM-SUMMARY' -Group $_.Key -Verdict $_.Value) }
$global:LASTEXITCODE = 0
