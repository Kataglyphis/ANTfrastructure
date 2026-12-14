#requires -Version 7.0
<#
.SYNOPSIS
    Builds a Rust bin, cdylib and build script with lld-link as the image's cargo linker, outside a VS dev shell.
.DESCRIPTION
    Passes when cargo succeeds and no output carries MSVC's Rich header. Not covered: arm64 targets, sccache, cc-rs C code.
#>
[CmdletBinding()]
param(
    [string]$LlvmBin = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Tools\Llvm\x64\bin',
    [string]$WorkDir = (Join-Path ([IO.Path]::GetTempPath()) "rust-lld-probe-$PID"),
    # 'link.exe' is the control run: it must end FAILED, or the probe cannot tell the linkers apart.
    [string]$Linker = 'lld-link'
)
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..\..')
Import-Module (Join-Path $repo 'windows\scripts\modules\WindowsTargetArch.Common.psm1') -DisableNameChecking
$linkerVar = 'CARGO_TARGET_{0}_LINKER' -f ((Get-RustTargetTriple -Arch amd64).ToUpperInvariant() -replace '-', '_')
New-Item -ItemType Directory -Force -Path (Join-Path $WorkDir 'src') | Out-Null
@"
[package]
name = "probe"
version = "0.0.0"
edition = "2021"
[lib]
name = "probe_lib"
crate-type = ["cdylib", "rlib"]
"@ | Set-Content -LiteralPath (Join-Path $WorkDir 'Cargo.toml') -Encoding ascii
'fn main() { println!("cargo:rustc-env=PROBE=42"); }' | Set-Content -LiteralPath (Join-Path $WorkDir 'build.rs') -Encoding ascii
'#[no_mangle] pub extern "C" fn answer() -> i32 { env!("PROBE").parse().unwrap() }' | Set-Content -LiteralPath (Join-Path $WorkDir 'src\lib.rs') -Encoding ascii
'fn main() { println!("{}", probe_lib::answer()); }' | Set-Content -LiteralPath (Join-Path $WorkDir 'src\main.rs') -Encoding ascii
$saved = @{ PATH = $env:PATH; LIB = $env:LIB; Linker = [Environment]::GetEnvironmentVariable($linkerVar) }
try {
    # No LIB: rustc must find the SDK libs itself, as it does for a container's cargo install.
    $env:LIB = $null
    $env:PATH = "$LlvmBin;$env:PATH"
    [Environment]::SetEnvironmentVariable($linkerVar, $Linker)
    & cargo build --release --manifest-path (Join-Path $WorkDir 'Cargo.toml') 2>&1 | Out-Host
    $built = $LASTEXITCODE -eq 0
} finally {
    $env:PATH = $saved.PATH; $env:LIB = $saved.LIB
    [Environment]::SetEnvironmentVariable($linkerVar, $saved.Linker)
}
$outputs = @(Get-ChildItem -LiteralPath (Join-Path $WorkDir 'target\release') -Recurse -File -Include '*.exe', '*.dll')
$rich = @($outputs | Where-Object { Test-PeRichHeader -Path $_.FullName } | ForEach-Object Name)
$ran = if ($built) { "$(& (Join-Path $WorkDir 'target\release\probe.exe'))".Trim() } else { '' }
$outputs | ForEach-Object { Write-Host ("{0}: Rich={1}" -f $_.Name, (Test-PeRichHeader -Path $_.FullName)) }
$ok = $built -and $outputs.Count -ge 3 -and $rich.Count -eq 0 -and $ran -eq '42'
Write-Host ("VERDICT: {0} (built={1}, outputs={2}, rich={3}, ran={4})" -f $(if ($ok) { "cargo links with $Linker, no Rich header" } else { 'FAILED' }), $built, $outputs.Count, ($rich -join ','), $ran)
if (-not $ok) { exit 1 }
