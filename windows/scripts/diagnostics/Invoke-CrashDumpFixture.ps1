#requires -Version 7.0
# Runs in the toolchain image through Dockerfile.probe: the host has no MSVC, so the fixture is built and crashed here.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Nonce)

$ErrorActionPreference = 'Stop'
Write-Host "nonce=$Nonce"
Import-Module 'C:\bkmnt\modules\WindowsSourceBuild.Common.psm1' -DisableNameChecking
Enter-VsDevCmdEnvironment

$fixture = 'C:\fixture'
$src = Join-Path $fixture 'src'
$build = Join-Path $fixture 'build'
$dumps = Join-Path $fixture 'dumps'
New-Item -ItemType Directory -Force -Path $src, $dumps | Out-Null

# The address comes from argc, so the compiler cannot turn the store into a trap instruction.
Set-Content -LiteralPath (Join-Path $src 'main.cpp') -Encoding ascii -Value @(
    '#include <cstdint>', '#include <thread>',
    'int main(int argc, char **) {',
    '  std::thread worker([argc] { *reinterpret_cast<volatile int *>(static_cast<std::uintptr_t>(argc - 1)) = 1; });',
    '  worker.join();', '  return 0;', '}')
# A copy outside the module's source properties, so /W4 /WX reaches the handler's own code.
Copy-Item -LiteralPath 'C:\bkmnt\cmake\crash_dump\kataglyphis_crash_dump.cpp' -Destination (Join-Path $src 'strict.cpp')
Set-Content -LiteralPath (Join-Path $src 'CMakeLists.txt') -Encoding ascii -Value @(
    'cmake_minimum_required(VERSION 3.20)', 'project(fixture LANGUAGES CXX)', 'include("C:/bkmnt/cmake/CrashDump.cmake")',
    'add_executable(crash_fixture main.cpp)', 'kataglyphis_add_crash_dump(crash_fixture)',
    'add_library(strict_handler OBJECT strict.cpp)', 'target_compile_options(strict_handler PRIVATE /W4 /WX)')

# Ninja with clang-cl: the image's CMake knows no VS generator the host's CMake would need.
& cmake -S $src -B $build -G Ninja -DCMAKE_CXX_COMPILER=clang-cl -DCMAKE_BUILD_TYPE=Release
if ($LASTEXITCODE) { throw "cmake configure failed ($LASTEXITCODE)" }
& cmake --build $build
if ($LASTEXITCODE) { throw "cmake build failed ($LASTEXITCODE)" }

# @@ marks the lines the host parses: a stderr line without a final newline would glue the next value onto it.
function Invoke-FixtureRun {
    param([string]$Exe, [string]$Label)
    $errFile = Join-Path $fixture "$Label.stderr.txt"
    $p = Start-Process -FilePath $Exe -Wait -PassThru -NoNewWindow -RedirectStandardError $errFile
    Get-Content -LiteralPath $errFile | ForEach-Object { Write-Host "@@$Label| $_" }
    Write-Host "@@$Label-exit=$($p.ExitCode)"
}

function Write-DumpReport {
    param([string]$Dir)
    $files = @(Get-ChildItem -LiteralPath $Dir -Filter 'crash_fixture.exe.*.dmp' -File)
    Write-Host "@@dumps=$($files.Count)"
    if ($files.Count) { Write-Host ('@@dump-magic=' + [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($files[0].FullName), 0, 4)) }
}

$exe = Join-Path $build 'crash_fixture.exe'
Write-Host ('@@pdb=' + [int](Test-Path -LiteralPath ([IO.Path]::ChangeExtension($exe, 'pdb'))))
$env:KATAGLYPHIS_CRASH_DUMP_DIR = $dumps
Invoke-FixtureRun -Exe $exe -Label 'crash'
Write-DumpReport -Dir $dumps
Remove-Item Env:KATAGLYPHIS_CRASH_DUMP_DIR
Invoke-FixtureRun -Exe $exe -Label 'plain'
Write-Host ('@@dumps-after-plain=' + @(Get-ChildItem -LiteralPath $dumps -Filter '*.dmp' -File).Count)
