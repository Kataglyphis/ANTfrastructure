<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# CMake product builds on Windows

`windows/scripts/build/Invoke-CmakeProductBuild.ps1` builds a CMake product on Windows from one settings file.
It runs the product's configurations and gates, packs its portable bundle, stages its cross tests and signs its MSIX.
A consumer that adopts it keeps a thin `scripts\windows\Build-Windows.ps1` and a module of hook functions.
`WindowsCMakeProduct.Common.psm1` holds the logic, and the entry script only wires it.

## The wrapper

The consumer's `Build-Windows.ps1` imports its hook module, finds the driver beside the hub's modules and
forwards its own parameters:

```powershell
#requires -Version 7.0
[CmdletBinding()]
param([string[]]$Configurations = @('all'), [string]$TargetArch = '', [switch]$StageTests)
. (Join-Path $PSScriptRoot 'Resolve-BuildModule.ps1')
# At the top level, so the driver's Get-Command finds the hooks.
Import-Module (Join-Path $PSScriptRoot 'modules' 'ProductHooks.Common.psm1') -DisableNameChecking
$driver = Join-Path (Get-BuildModuleSearchRoot)[0] '..' 'build' 'Invoke-CmakeProductBuild.ps1'
& $driver -RepoRoot (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) @PSBoundParameters
exit $LASTEXITCODE
```

The hook module defines functions and imports no hub module. A forced import inside a module unloads the
copies its callers are bound to. So a hub module that a hook calls goes into `Hooks.HubModules`, and the
driver imports it at its own top level.

## Parameters

| Parameter | Effect |
|---|---|
| `-RepoRoot` | The consumer checkout; the current directory when empty |
| `-SettingsFile` | Read instead of `scripts\windows\Build-Windows.config.psd1`, and ahead of `BUILD_WINDOWS_CONFIG` |
| `-Configurations` (`-BuildTargets`) | Names from `Build.Order`, as a list or comma-separated, or `all` |
| `-WorkspaceDir` | The workspace; the settings' workspace root when empty |
| `-TargetArch` | `x64` or `arm64`; `WINDOWS_TARGET_ARCH`, then the `amd64` host, when empty |
| `-Variant` | Adds `-<Variant>` to the build dirs, the fast subdirectory and the dist dir |
| `-LogDir`, `-FastBuildDir`, `-LlvmBinPath` | Beat the `Build` keys of the same names; `BUILD_LOG_DIR` sits between the log dir pair |
| `-SkipFormat`, `-SkipTidy` (`-SkipClangTidy`), `-SkipTests`, `-SkipPerfTests`, `-SkipMsix` | Leave that step out |
| `-SkipBuild` | Builds no configuration, and leaves out the fast build cache and Environment Setup |
| `-ApplyFormat` | Rewrites where `Format.Mode` only checks |
| `-StageTests`, `-WarningCensus` | Run those steps; each needs its section |
| `-VerboseBuild`, `-DisableSccache`, `-ParallelJobs` | Passed to `Invoke-CmakeConfigureAndBuild` |
| `-ContinueOnError` | Runs on past a failed critical step, so one run lists every failure; the exit code is still 1 |
| `-Coverage` | Instruments `Tests.Row` and reports its tests' line cover; needs a `Coverage` section, and takes neither `-SkipTests` nor a cross `-TargetArch` |
| `-PgoTrain` | Builds `Pgo.Row` instrumented and alone, runs `Pgo.Train` and merges the profiles into `Pgo.Profile`; packages nothing, and takes no `-StageTests`, `-Coverage`, `-SkipBuild` or cross `-TargetArch` |
| `-PgoProfile` | The profile that `-PgoTrain` writes and a build reads, instead of `Pgo.Profile` |
| `-HookArguments` | A table the hooks read as `$Product.Arguments` |

Exit code 0 is green, and 1 is a failed step. A refusal before the log opens throws.

## Steps and what stops the run

The driver plans its steps first. Then it runs them under one log, `logs\build-windows-*.log`, with a
summary JSON beside it. Around them it moves `CI_COMPILER_CACHE`'s sccache in and back out, as
`container-ci-windows.yml`'s `compiler-cache` needs.

1. **Fast build cache**, with a fast directory only: `Initialize-BuildCacheEnvironment` on
   `<FastBuildDir>\<Variant>`. An in-place build keeps its own sccache and cargo homes.
2. **Early WebDAV .pfx download**, with `Build.EarlyWebDavDownload`. It reads the `WEBDAV_*` variables,
   and a failed download fails nothing: the certificate only signs the MSIX.
3. **Environment Setup**, with a LLVM directory only. It puts that directory and the Scoop shims at the
   front of PATH. When the directory is missing, clang-cl's own directory goes instead.
4. **Tool versions**, with `Build.Toolchain`.
5. **Format**: a clang-format check, or a cmake-format and clang-format rewrite.
6. For each selected configuration, in `Build.Order`:
   - **Configure/Build**, plus the CPack `package` target for `Build.ProductRow`;
   - **Warning census**, under `-WarningCensus`;
   - **clang-tidy**, **Tests** and **Benchmarks**, each on its configuration; a cross build runs no tests
     or benchmarks, since they run on the device;
   - **Coverage**, under `-Coverage`, right after `Tests.Row`'s tests;
   - **PGO training**, under `-PgoTrain`, which plans only `Pgo.Row`'s build, this step and its sync;
   - for `Build.ProductRow`: **Portable bundle**, **PE hardening** and **Stage tests**;
   - **Sync**, with a fast directory: the build dir goes back to the workspace.
7. **MSIX packaging** on `Build.ProductRow`, or a log line when that configuration was not selected.

A failed step fails the run at its end, after the summary. These steps also stop it at once:
- Environment Setup, PGO training, and the producer steps: bundle, PE hardening, staged tests and MSIX;
- each configuration's build, unless its row sets `Critical = $false`;
- each gate that `Build.CriticalGates` lists: `Toolchain`, `Format`, `ClangTidy`, `Tests`, `Coverage` or `Benchmarks`.

A census never stops the run, so a red census still lets every later build and package run.

## Paths

A build dir is the row's `BuildDir`, plus `-<arch>` on a cross build, plus `-<Variant>`. With a fast
directory it builds under `<FastBuildDir>\<Variant>` and syncs back. Without one it builds in place. The
product lands in `dist\windows-<arch>` plus the variant suffix, and the staged tests in
`dist\windows-<arch>-tests`.

## The settings file

The file is `scripts\windows\Build-Windows.config.psd1`, and every section but `Build` is optional. These
throw before the log opens, naming the file:
- a key the driver does not know, with its full path;
- a configuration name that `Build.Order` does not list;
- a section without a key it needs.

### Build

| Key | Meaning |
|---|---|
| `Order` (required) | The configuration names in build order, since a psd1 table keeps none |
| `Configurations` (required) | Name → `BuildDir`, `Preset` and `Configuration` (required), and `BuildDirEnv`, `PresetEnv`, `CleanBuildRoot`, `ConfigureArgs`, `Critical` |
| `ProductRow` | The configuration that packages; the bundle, the staged tests and the MSIX need it |
| `CrossConfigurations` | What a cross build may select; anything else refuses the run |
| `CrossConfigureArgs` | `Corrosion` and `Vulkan`, the switches of `Get-CrossConfigureArgs` |
| `CriticalGates` | The gates whose failure stops the run |
| `WorkspaceRootEnv`, `LogDir`, `FastBuildDir`, `LlvmBinPath` | The workspace variable and the three directories |
| `BuildOutputLogDir` | One compiler-output log per build, which the census reads |
| `Toolchain` | `Tools` and `Required`, for `Invoke-ToolchainChecks` |
| `StopProcesses` | Stopped before the log opens: a running copy locks the files the build replaces |
| `EarlyWebDavDownload` | Fetches the signing `.pfx` before the build |

### The gate and bundle sections

| Section | Keys |
|---|---|
| `Format` | `Mode`, `check` or `rewrite`; `CmakeExcludePattern` |
| `ClangTidy` | `Row` (required), `Checks`, `Extension`, `PreferCompilerTidy`, `FallbackModuleImportPattern` |
| `Tests` | `Row` (required), `AsanOptions` |
| `Coverage` | `Objects` (required), `ConfigureArgs`, `IgnoreRegex`, `MinLinePercent`; needs `Tests.Row` |
| `Pgo` | `Row`, `Profile` and `Train` (required), `ConfigureArgs`; each `Train` entry is `Exe` (required) and `Args` |
| `Benchmarks` | `Row` and `Exe` (required), `Args` |
| `Bundle` | `RequireCompleteInstall`, `ForbidBuildTimeFiles`, `PeHardening` |
| `WarningCensus` | `Census` (required) |

`PreferCompilerTidy` runs the clang-tidy beside the compiler, which reads the BMIs that compiler built.
Without one, `FallbackModuleImportPattern` picks the translation units to skip.

### Coverage

`-Coverage` adds `Coverage.ConfigureArgs` to `Tests.Row`'s configure, and to no other configuration. With
the hub's `cmake/Tests.cmake` that is `-Dmyproject_ENABLE_COVERAGE=ON`, which gives clang-cl
`-fprofile-instr-generate -fcoverage-mapping`. The test run writes one profile per process and binary
into `<build dir>\coverage-profiles`, which it empties first. The Coverage step then writes three files
to `<LogDir>\coverage`:
- `coverage.profdata`, from `llvm-profdata merge -sparse`;
- `report.txt`, from `llvm-cov report` over `Coverage.Objects`, the test binaries in the build dir;
- `coverage.lcov`, from `llvm-cov export -format=lcov`, for a coverage service.

Both tools come from the LLVM directory, and from PATH when it has none. `IgnoreRegex` leaves files such
as `third_party` out of both reports. The step fails when no test wrote a profile, when an object is
missing, or when the TOTAL line cover is under `MinLinePercent`.

### Pgo

Profile-guided optimization trains `Pgo.Row` in one run and optimizes it in the next. The CMake side is
the hub's `cmake/ProfileGuidedOptimization.cmake`. A consumer calls `myproject_apply_pgo(<options target>)`,
the macro from `ProjectOptionsCommon.cmake`, and the driver sets its cache variables on `Pgo.Row`'s configure:
- `-PgoTrain` passes `-DKATAGLYPHIS_PGO=GENERATE` and `Pgo.ConfigureArgs`. Each `Train` binary then runs
  from the build dir, its `bin\` first on the path, with one profile per process and binary in
  `<build dir>\pgo-profiles`, which the step empties first. `llvm-profdata merge` writes them into the profile.
- Without it, a build whose profile exists passes `-DKATAGLYPHIS_PGO=USE` and
  `-DKATAGLYPHIS_PGO_PROFILE=<profile>`, and the log names that profile.
- Otherwise it passes `-DKATAGLYPHIS_PGO=OFF` and logs a warning. A cross build stays OFF too: a profile
  trained on the host does not fit the target's code.

`Pgo.Profile` is relative to the workspace. Every `Pgo.Row` configure passes a mode, so a reused build
tree never keeps an older run's mode. The step fails when a `Train` binary is missing, when a run fails,
and when no run wrote a profile. Then nothing is merged, and the last profile stays.

In CI the profile comes from an earlier run. AccelerANTgine's training workflow uploads it as an artifact. A job
of `windows-x64.yml` then finds the newest unexpired one through the Actions API, which needs `actions: read`, and
uploads it again into its own run. `container-ci-windows.yml`'s `input-artifact` and `input-artifact-dir` unpack it
into the workspace before the build. A same-run download needs no `actions: read`, so the build job keeps
`contents: read` alone. A missing artifact is only a warning, and the Release build then warns that it builds
without PGO.

`KATAGLYPHIS_PGO` needs Clang. clang-cl gets `/clang:-fprofile-generate` plus `clang_rt.profile`, or
`/clang:-fprofile-use=<profile>`. USE also turns off the warnings of a stale profile:
`-Wno-profile-instr-out-of-date`, `-Wno-profile-instr-unprofiled` and `-Wno-backend-plugin`. A profile
trained on an older commit still helps, and these warnings would otherwise fail a warnings-as-errors
build.

### StageTests

`Suites` (required) lists the rows `New-StagedTestTree` stages:
- `Row` and `Kind` (required), and exactly one of `Exe` and `Glob`;
- `Args` and `AllowedSkips`, copied only when present, since an empty `AllowedSkips` still refuses every skip;
- `Pdb`, `CrossOnly` and `MissingHint`.

`DebugSuite` (`Row`, `Suite`, `Name`) stages the cross Debug build of one suite under its own name. Its
entry carries `debug_crt`, so the runner supplies the debug CRT. `ConfigureArgs` reach the product's
configure under `-StageTests`, and `CrossConfigureArgs` too on a cross build. `SearchBuildBin` searches the
build's `bin` first for the DLL closure. `Directories` and `Files` are the sources the suites read.
Staging runs in `ProductRow`'s steps, so `Build.Order` must not list a suite's `Row` after it.
The run job and the runner: [`windows-cross-builds.md` § Consumer cross lanes](windows-cross-builds.md#consumer-cross-lanes-container-ci-windowsyml).

### Licence texts

The driver wants every licence text in every package: all files below a `licenses` folder, and any other file named like
one, such as a model's `.NOTICE` (`Get-LicenseTextTable`). `New-PortableBundle` compares those of the install tree with
each ZIP, MSI and NSIS setup before it copies them out, and the driver compares those of the bundle with the MSIX. Two
checks stay with the product: a `PostBundle` hook that compares the bundle with the texts' sources, and `MsixVerify`
after a `MsixStage` hook, because only the product knows that payload's layout.

### Msix

| Key | Meaning |
|---|---|
| `ManifestTemplate`, `Logo` (required) | Paths in the workspace |
| `FileName` (required) | The package's file name |
| `ExeRelPath` | The executable's path in the staging tree |
| `VersionFile` | Read for the package version, and as `{VersionText}` |
| `Values`, `ValueEnv` | Named values, and the variables that override them when set and not blank |
| `Tokens` | Manifest token → its text |

`FileName`, `ExeRelPath` and `Tokens` take placeholders: `{Version}`, `{PackageArch}`, `{CpackArch}`,
`{VariantSuffix}`, `{ExeRelPath}`, `{VersionText}` and each `Values` name. An unknown one throws, so a
misspelt name never ships as text.

The package stages the `Bundle` output unless `Hooks.MsixStage` stages it, so `Msix` needs one of the two.

### Hooks

Each hook names a function that the wrapper's module defines. The driver resolves them all before the log
opens, and a missing one throws.

| Hook | Called with | Runs | Returns |
|---|---|---|---|
| `Validate` | `-Product` | after the cross check, before the log opens; throws to refuse | nothing |
| `PreConfigure` | `-Product -Row` | before a configuration's configure | `@{ ConfigureArgs }`, added after the row's own |
| `PostBuild` | `-Product -Row` | after a configuration's build, before its package target | nothing |
| `PostBundle` | `-Product -Bundle` | after `New-PortableBundle`, with its result | nothing |
| `StageTests` | `-Product -TestsDir -SearchDirectory` | inside `New-StagedTestTree`, after the DLL closure | the files it added |
| `MsixStage` | `-Product` | instead of the bundle copy the MSIX would pack | `@{ StagingDir; ExePath; ExtraFiles }` |
| `MsixVerify` | `-Product -Msix` | after the package is signed | nothing |

`PreConfigure` and `PostBuild` map a configuration to a function. `HubModules` lists hub modules, not a
hook. A hook's result is the last table it writes, so the output of a hub call inside it is ignored.
`$Product` carries the paths, the target, the selected configurations, the settings, the options and the
log context.

## The Pester lane

A consumer runs its Pester suites through the hub's reusable
[`cmake-product-pester.yml`](../.github/workflows/cmake-product-pester.yml), one job on `windows-2025`.
A second call can run the same suites on Linux:

```yaml
  pester-tests:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/cmake-product-pester.yml@develop
    with:
      formatter-wiring: true
      generated-artifacts: true
      cmake-presets: true

  pester-linux:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/cmake-product-pester.yml@develop
    with:
      runs-on: ubuntu-26.04
      pinned-python: true
```

`suites` is the caller's own suite path, `scripts/windows/tests` by default, and empty runs none. Each
boolean adds one of the hub's checks: `Test-CmakeUvProjectWiring.ps1` over this driver's format step, and the
`Repo.GeneratedArtifacts` and `CMakePresets.Integrity` suites. Every suite runs at `pester-version`, and
empty means the hub's `PESTER_VERSION`. The checkout is not recursive, since the hub's nested submodules
overflow Windows paths.

`pinned-python` is for suites that run `python`: a Linux runner has only `python3`, and no runner has the
family's version. It installs the one that the caller's hub submodule pins. Off Windows a suite has to skip
its Windows-only cases itself (`-Skip:(-not $IsWindows)`).

## Tests

`windows/scripts/tests/CmakeProductBuild.Tests.ps1` runs on Linux. It covers the settings checks, the
state, the plan, the configure arguments, the suites, the MSIX names, the hooks and the exit codes. The
step runners need the Windows image, so the Windows lane of a consumer that adopts the driver runs them.
