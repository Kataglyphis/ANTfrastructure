#requires -Version 7.0
<#
.SYNOPSIS
    Builds a Rust bin, cdylib and build script with lld-link as the image's cargo linker, outside a VS dev shell.
.DESCRIPTION
    Passes when cargo succeeds and no output carries MSVC's Rich header. Not covered: arm64 targets, sccache, cc-rs C code.
#>
[CmdletBinding()]
param(
    # Default: the lld-link VS Build Tools ship; 'link.exe' is the control run, which must end FAILED.
    [string]$Linker = '',
    [string]$WorkDir = ''
)
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot\..\modules\WindowsTargetArch.Common.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\..\modules\WindowsSourceBuild.Common.psm1" -DisableNameChecking
if (-not $WorkDir) { $WorkDir = Join-Path $env:TEMP "rust-lld-probe-$PID" }
if (-not $Linker) { $Linker = Join-Path (Split-Path (Split-Path (Get-MsvcToolsRoot))) 'Llvm\x64\bin\lld-link.exe' }
$linkerVar = 'CARGO_TARGET_{0}_LINKER' -f ((Get-RustTargetTriple -Arch amd64).ToUpperInvariant() -replace '-', '_')
$probe = [ordered]@{
    'Cargo.toml'  = "[package]`nname = `"probe`"`nversion = `"0.0.0`"`nedition = `"2021`"`n[lib]`nname = `"probe_lib`"`ncrate-type = [`"cdylib`", `"rlib`"]`n"
    'build.rs'    = 'fn main() { println!("cargo:rustc-env=PROBE=42"); }'
    'src\lib.rs'  = '#[no_mangle] pub extern "C" fn answer() -> i32 { env!("PROBE").parse().unwrap() }'
    'src\main.rs' = 'fn main() { println!("{}", probe_lib::answer()); }'
}
$null = New-Item -ItemType Directory -Force -Path (Join-Path $WorkDir 'src')
foreach ($file in $probe.GetEnumerator()) { [IO.File]::WriteAllText((Join-Path $WorkDir $file.Key), $file.Value) }
$saved = @{ LIB = $env:LIB; Linker = [Environment]::GetEnvironmentVariable($linkerVar) }
try {
    # No LIB: rustc must find the SDK libs itself, as it does for a container's cargo install.
    $env:LIB = $null
    [Environment]::SetEnvironmentVariable($linkerVar, $Linker)
    & cargo build --release --manifest-path (Join-Path $WorkDir 'Cargo.toml') 2>&1 | Out-Host
    $built = $LASTEXITCODE -eq 0
} finally {
    $env:LIB = $saved.LIB
    [Environment]::SetEnvironmentVariable($linkerVar, $saved.Linker)
}
$outputs = @(Get-ChildItem -LiteralPath (Join-Path $WorkDir 'target\release') -Recurse -File -Include '*.exe', '*.dll')
$rich = @($outputs | Where-Object { Test-PeRichHeader -Path $_.FullName } | ForEach-Object Name)
$ran = if ($built) { "$(& (Join-Path $WorkDir 'target\release\probe.exe'))".Trim() } else { '' }
$outputs | ForEach-Object { Write-Host ("{0}: Rich={1}" -f $_.Name, (Test-PeRichHeader -Path $_.FullName)) }
$ok = $built -and $outputs.Count -ge 3 -and $rich.Count -eq 0 -and $ran -eq '42'
Write-Host ("VERDICT: {0} (built={1}, outputs={2}, rich={3}, ran={4})" -f $(if ($ok) { "cargo links with $Linker, no Rich header" } else { 'FAILED' }), $built, $outputs.Count, ($rich -join ','), $ran)
if (-not $ok) { exit 1 }
