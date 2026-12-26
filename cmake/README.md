<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Shared CMake modules

Reusable CMake modules, consumed by every Kataglyphis C++ project that vendors
this repo as a submodule.

## Consuming them

Put this directory on `CMAKE_MODULE_PATH` and include modules by name — never
by path. That is what lets a module move between the consumer and this repo
without its callers changing:

```cmake
set(KATAGLYPHIS_ANTFRASTRUCTURE_CMAKE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/ANTfrastructure/cmake")
if(NOT EXISTS "${KATAGLYPHIS_ANTFRASTRUCTURE_CMAKE_DIR}/Sanitizers.cmake")
  message(FATAL_ERROR "ANTfrastructure submodule not checked out. Run: git submodule update --init --recursive")
endif()

# Local first, so a project can override any module by dropping a same-named
# file in its own cmake/ without editing this repo.
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake" "${KATAGLYPHIS_ANTFRASTRUCTURE_CMAKE_DIR}")

include(PreventInSourceBuilds)
include(Sanitizers)
```

Keep the existence check: without it a missing submodule shows up as
`include could not find requested file: Sanitizers`, which reads like a typo.

## What is here

| Module | Provides |
| --- | --- |
| `Cache.cmake` | `myproject_enable_cache` — ccache/sccache launcher wiring |
| `CargoLicenseStager.cmake` | `kataglyphis_cargo_license_stager` — the hub's Cargo licence stager's path; `kataglyphis_cargo_license_command` — its command line from a consumer's workspace, root package, target, policy, output, `FORBID` globs and runtime budget; the lists stay in the consumer |
| `ChainOnnxRuntime.cmake` | `kataglyphis_assert_chain_onnxruntime`, `kataglyphis_assert_chain_genai`, `kataglyphis_amdgpu_ep_module` — refuses an ONNX Runtime or GenAI the family did not build, and finds AMD's plugin module — [`chain-onnxruntime-in-cmake.md`](../docs/chain-onnxruntime-in-cmake.md) |
| `CompilerBuildFlags.cmake` | `myproject_apply_compiler_build_flags` + flag-strip helpers; owns the clang-cl `-fms-compatibility-version` pin and applies it to Debug, Release **and RelWithDebInfo** (which is what every `*-Profile` preset actually resolves to) |
| `CompilerWarnings.cmake` | `myproject_set_project_warnings` — the per-compiler warning set |
| `CorrosionToolchain.cmake` | `kataglyphis_configure_corrosion_target(target ADDRESS_SANITIZER bool)` — the configured CC/CXX and matching native C++ bridge flags, Windows system libraries and CRT/iterator settings; clang-cl Debug ASan uses the release CRT. Consumers choose the target and sanitizer policy. |
| `CPackCommon.cmake` | `kataglyphis_cpack_common` — the CPack *wiring*: generator selection per platform, the architecture-normalised package name, and the NSIS, WiX, DEB and AppImage blocks. A **macro**, because CPack reads `CPACK_*` out of the scope that runs `include(CPack)`. Every per-product value is an argument; `VENDOR` and `WIX_UPGRADE_GUID` are mandatory. On Windows it also installs the DLL closure a build script staged in `KATAGLYPHIS_PACKAGE_DLL_DIR` beside the executables (`kataglyphis_install_package_dlls`), and an arm64 package gets the VC++ runtime without the ARM64EC `vcruntime<ver>_1.dll` (`kataglyphis_arm64_system_runtime_libs`) — [`windows-cross-builds.md`](../docs/windows-cross-builds.md#consumer-cross-lanes-container-ci-windowsyml). On Linux, `kataglyphis_install_linux_closure` bundles what a clean machine lacks into `lib/<PRIVATE_DIR>` — [`linux-build-basics.md`](../docs/linux-build-basics.md#linux-packages-that-run-outside-the-image) |
| `CrashDump.cmake` | `kataglyphis_add_crash_dump(<exe>)` — on Windows with cl or clang-cl, compiles a handler into the executable that, when `KATAGLYPHIS_CRASH_DUMP_DIR` is set at run time, writes `<exe>.<pid>.dmp` there for an unhandled exception on any thread, prints the exception and the faulting thread's `module+0xRVA` frames on stderr, and chains to the previous filter so the exit code stays. A Release link also writes a PDB (`/DEBUG /OPT:REF /OPT:ICF`). Not covered: a stack overflow, a crash under ASan (its own report wins) and a process that later replaces the filter — [`failure-modes.md`](../docs/failure-modes.md#a-windows-test-exits-0xc0000005-with-no-gtest-line-and-no-dump) |
| `Doxygen.cmake` | `enable_doxygen` — the target `doc_doxygen`, outside `ALL`; the caller's `Doxyfile.in` includes the shared `Doxyfile.base` |
| `EmbedTextFile.cmake` | `kataglyphis_embed_text_file` — a text file compiled in as `inline constexpr std::string_view`, written as a char array because MSVC refuses a string literal over 16380 bytes; CRLF embeds as LF |
| `FamilyDependencies.cmake` | `kataglyphis_declare_dependencies(<name>...)` — the one FetchContent pin of `abseil-cpp`, `googletest` and `Corrosion`; call `FetchContent_MakeAvailable` after it |
| `GccHeaderUnits.cmake` | `kataglyphis_enable_gcc_header_units(HEADER_MAP <map.json> [DROP_DEFINE_PREFIXES <name>...] [DROP_FLAG_PREFIXES <flag>...] [DROP_INCLUDE_PREFIXES <dir>...] [CANONICAL_FLAGS <from=to>...])` — GNU only: routes module compiles through `linux/scripts/gcc_header_unit_launcher.py`, which builds the mapped headers once per flag set — [`../docs/gcc-header-units.md`](../docs/gcc-header-units.md) |
| `GTestDiscovery.cmake` | `kataglyphis_register_gtest_target` — the one way to register a GoogleTest binary with CTest: `gtest_discover_tests` normally, an `add_test` + explicit-`PATH` fallback where clang-cl discovery dies with `0xc0000135`, and opt-in `WORKING_DIRECTORY`. Includes `GoogleTest` itself |
| `Hardening.cmake` | `myproject_enable_hardening`; under `MSVC` (which clang-cl sets) it leaves `/CETCOMPAT` off an ARM64 target, whose link refuses it; with GCC or Clang on Linux it turns on PIE and links with `-z relro -z now` (CON294), which `06-packaging/verify-elf-hardening.sh` checks in the package |
| `InterproceduralOptimization.cmake` | `myproject_enable_ipo` — IPO on when `check_ipo_supported` passes |
| `KataglyphisAppImage.cmake` | `kataglyphis_provision_appimagetool`, `kataglyphis_appimagetool_pin` — appimagetool from the immutable release tag pinned in `linux/scripts/01-core/versions.env`, checksum-verified, **fatal** on mismatch or download failure |
| `KataglyphisFuzzTest.cmake` | FuzzTest for a consumer: `kataglyphis_fuzztest_setup_flags` (coverage-guided mode under `KATAGLYPHIS_FUZZING_MODE`, at `-O1` in Debug, where `-O0` sends the trace-cmp hook into recursion), `kataglyphis_fuzztest_enabled` (clang or clang-cl, Debug or a `KATAGLYPHIS_RELEASE_TESTS` Release tree, never TSan), `kataglyphis_add_fuzztest` (FuzzTest and its ANTLR/RE2 fetches out of the default and install graphs, the tree's ASan on abseil and FuzzTest so their container layouts agree, a configure error below FuzzTest's Abseil, `NOMINMAX` on its Windows targets) and `kataglyphis_add_fuzz_suite` (one ctest-registered suite). `linux/scripts/fuzztest-run.sh` and the reusable `.github/workflows/fuzz.yml` run the coverage-guided tree from a kept corpus — [§ Fuzzing](#fuzzing) |
| `KataglyphisFetchData.cmake` | `kataglyphis_fetch_data` — the files or scenes a data lock pins, through the hub's `fetch-data-lock.py`, at configure or in `cmake -P` — [`data-repositories.md`](../docs/data-repositories.md#the-hubs-fetcher) |
| `KataglyphisFlutterUnwinder.cmake` | `kataglyphis_flutter_unwinder_first(<runner>)` — on Linux, links `gcc_s` with `--no-as-needed` ahead of `flutter`, so `libgcc_s.so.1` leads a Flutter runner's NEEDED list and its `_Unwind_*` win over the 3.50 engine's. Call it before the runner links `flutter`: a later call fails the configure. Windows and macOS runners are left alone. The gate for the built runner: [`code-quality-tooling.md`](../docs/code-quality-tooling.md#the-flutter-linux-unwinder-order) |
| `KataglyphisCMakeHelpers.cmake` | `kataglyphis_collect_module_interfaces` — globs C++20 module interface units; plus `kataglyphis_set_module_scan`, `kataglyphis_join_list`, `kataglyphis_append_prefixed_files`, `kataglyphis_add_source_group` and `kataglyphis_apply_runtime_compile_definitions` |
| `PreventInSourceBuilds.cmake` | in-source build guard |
| `MsvcRuntime.cmake` | `kataglyphis_force_msvc_runtime`, `kataglyphis_check_msvc_runtime` — one MSVC runtime per build: every compiled target under a directory (`kataglyphis_collect_compiled_targets`) takes the project's `CMAKE_MSVC_RUNTIME_LIBRARY`, and a configure fails naming any that would link another. A no-op outside MSVC; the consumer chooses the runtime |
| `NativeHeaders.cmake` | `kataglyphis_native_headers` — a target for the C++ headers of `shared/native` — [`../shared/native/README.md`](../shared/native/README.md#using-them) |
| `ProjectOptionsCommon.cmake` | `myproject_define_core_options` (the 14 core option names the other modules here read — `myproject_ENABLE_*` plus `myproject_WARNINGS_AS_ERRORS` — with the four contested defaults as **required** keyword arguments), `myproject_mark_core_options_advanced`, `myproject_cpp_modules_supported` and `myproject_require_cpp_modules`, and the per-target dispatch — `myproject_create_option_targets`, `myproject_set_exceptions`, `myproject_enable_profiling`, `myproject_apply_sanitizers`, `myproject_apply_unity_pch_cache`, `myproject_apply_static_analysis`, `myproject_apply_iwyu`, `myproject_apply_static_analyzer_flags`, `myproject_apply_warnings_as_errors_linker_check`, `myproject_set_output_directories`, `myproject_configure_lwyu_and_ipo`. Defines `MYPROJECT_PROJECT_OPTIONS_COMMON_VERSION` so a consumer can assert it did not load a stale local shadow |
| `SanitizerSupport.cmake` | `myproject_supports_sanitizers`, `myproject_default_debug_sanitizers` — what this toolchain can run, and Debug defaults |
| `Sanitizers.cmake` | `myproject_enable_sanitizers` — applies the selected set to a target, Debug-gated; clang-cl runtime story: [`../docs/windows-clang-cl-sanitizers.md`](../docs/windows-clang-cl-sanitizers.md) |
| `Speedup.cmake` | parallel build level from the detected core count |
| `toolchains/riscv64-linux-gnu.cmake` | the riscv64 cross toolchain for the amd64 image: the clang wrappers, the riscv64 sysroot, the distro LLVM's `clang-scan-deps` and binutils, and `/usr/bin/env` as the cross emulator because binfmt runs the tests. Needs `riscv64_cross_env` first; consumers name it as `$env{RISCV64_CMAKE_TOOLCHAIN_FILE}` — [`../docs/riscv64-cross-test-lanes.md`](../docs/riscv64-cross-test-lanes.md) |
| `StandardProjectSettings.cmake` | build-type default (`RelWithDebInfo`), `compile_commands.json`, colour diagnostics |
| `StaticAnalyzers.cmake` | `myproject_enable_clang_tidy` (optional 3rd arg: `--header-filter` regex; report-only, never `--fix`), `myproject_enable_cppcheck` (probes the binary, disables with a warning if unusable) |
| `Tests.cmake` | `myproject_enable_coverage` — per-compiler coverage flags (GNU, clang, clang-cl incl. explicit `clang_rt.profile` linkage); every build type except Release |
| `presets/KataglyphisPresets.json` | hidden `kataglyphis-*` configure presets and the `kataglyphis-test` test preset, which a consumer's `CMakePresets.json` includes and inherits — [§ Presets](#presets) |

The `myproject_` prefix is the upstream cpp-best-practices convention these
modules came from. It is kept deliberately: renaming would touch every call site
in every consumer for no behavioural gain.

## Presets

`presets/KataglyphisPresets.json` holds hidden base presets only. A consumer includes it and keeps every
visible preset, so no name a script or a workflow uses changes:

```json
{
  "version": 10,
  "include": ["third_party/ANTfrastructure/cmake/presets/KataglyphisPresets.json"],
  "configurePresets": [
    { "name": "linux-debug-clang", "inherits": ["kataglyphis-coverage", "kataglyphis-linux-debug-clang"] }
  ]
}
```

- CMake resolves an `include` relative to the file that names it. Inside the base, `${sourceDir}` is still the
  consumer's root.
- The bases come in layers. `kataglyphis-sccache` names the compiler cache. `kataglyphis-linux` and
  `kataglyphis-windows-clang-cl` add the generator and the host condition. `kataglyphis-linux-clang`,
  `kataglyphis-linux-gnu` and `kataglyphis-windows-clang-cl` name the compilers.
- `kataglyphis-debug`, `-profile`, `-relwithdebinfo` and `-release` set the build type and `BUILD_TESTING`.
  `kataglyphis-hardening`, `kataglyphis-coverage` and `kataglyphis-tsan` switch on one feature each.
- A composed base joins one platform and one build type, such as `kataglyphis-windows-debug-clang-cl`. A visible
  preset inherits one composed base plus feature blocks. The first parent wins, so the suite below fails a preset
  whose parents disagree on a value it does not set itself.
- Coverage stays off unless a preset inherits `kataglyphis-coverage`. No composed base does, and the fuzz and
  riscv64 bases set it off.
- Every composed base sets `binaryDir`. The plain Linux bases share `build/`; TSan, fuzz and riscv64 each have
  their own, and each Windows base has `build-clangcl-<config>/`. A `Build-Windows.config.psd1` row names it as
  `BuildDir`.
- `kataglyphis-test` prints the output of a failed test, stops at the first failure and fails when no test runs.
  A consumer names each visible test preset `test-<configure preset>`.
- Every configure preset caches through `kataglyphis-sccache`; a consumer does not override `COMPILER_CACHE`.

A move onto the bases keeps every resolved value. `Get-CMakePresetCensus` in
`windows/scripts/modules/WindowsCMakePresets.Common.psm1` prints each visible preset's resolved fields, one per
line. Its diff across the move, or across a pin bump, must be empty.

The shared suite `shared/windows/tests/CMakePresets.Integrity.Tests.ps1` grades a consumer's graph. Every parent
must exist and be reachable, and no value may depend on the order of a preset's parents. Build, test, package and
workflow presets must name visible, reachable presets, and each Windows configure preset needs its own `binaryDir`.
The suite also grades the rows of `scripts/windows/Build-Windows.config.psd1`. A consumer without that file
passes only while it has no visible Windows configure preset. `-BuildConfigPath` or `BUILD_WINDOWS_CONFIG` names
another file, which must then exist. Wiring: [`adopting-in-a-new-project.md` § 9](../docs/adopting-in-a-new-project.md#9-quality-gates).

## Sanitizers: what the modules actually do

- **Debug only, decided in one place.** Every branch of `myproject_enable_sanitizers` emits its
  flags through `$<$<CONFIG:Debug>:...>`: the GCC/Clang `-fsanitize=` pair, the clang-cl
  compile, link and define set, and MSVC's `/fsanitize=`. Profile and Release are never
  sanitized, and a multi-config generator never instruments its other configs. So the call site,
  `myproject_apply_sanitizers(<target>)`, runs for every build type on purpose; a
  `CMAKE_BUILD_TYPE` test around it would only restate the generator expressions.
- **Defaults.** `myproject_supports_sanitizers()` then `myproject_default_debug_sanitizers()` set
  `DEFAULT_ASAN` and `DEFAULT_UBSAN`, which a consumer passes as its option defaults: ASan ON for a
  Debug build with GCC or Clang on Linux, MSVC and clang-cl; UBSan ON on Linux and clang-cl only.
  Plain MSVC has no UBSan, and GCC 15 gets none (it ICEs on UBSan with C++20 modules).
- **Combinations.** TSan does not run with ASan or LSan: with either on, the module drops TSan
  with a warning, so a TSan build turns ASan off itself. MSan (Clang only) is dropped beside
  ASan, TSan or LSan. MSVC takes ASan only and warns on the rest.
- **clang-cl has no TSan** (`x86_64-pc-windows-msvc`): the request is dropped with a warning and
  the result is a plain Debug binary. A `tsan` preset there builds a duplicate of Debug whose
  green runs read as race-freedom; BeschleunigerBallett's cost ~185 s per full build until
  2026-07-20. LSan and MSan are dropped with a warning too.
- **clang-cl UBSan without ASan traps** (`-fsanitize-trap=undefined`, since 75645844 of
  2026-09-07): it links, but undefined behaviour is a fast-fail at the faulting instruction with
  no report. With ASan, the dynamic ASan runtime carries the UBSan handlers and reports, so on
  Windows keep UBSan beside ASan. ASan moves the whole Debug build to the release CRT:
  `myproject_apply_compiler_build_flags(<ASan option>)` strips `/MDd` and sets
  `CMAKE_MSVC_RUNTIME_LIBRARY`; a foreign build (a Rust bridge's `CXXFLAGS`) must follow too. Why there
  is no `/MD` UBSan runtime, and which ASan runtime links:
  [`../docs/windows-clang-cl-sanitizers.md`](../docs/windows-clang-cl-sanitizers.md).

## Warnings as errors: per target

- The family sets `COMPILE_WARNING_AS_ERROR` on its own targets: `-Werror`, or `/WX` under clang-cl.
  It does not use `myproject_WARNINGS_AS_ERRORS`. That option puts `-Werror` into `myproject_warnings`' interface,
  so it reaches every target that links it.
- Foreign trees come first: `add_subdirectory(<dir> SYSTEM)` or `FetchContent_Declare(... SYSTEM)`. Their headers
  then warn nowhere. Abseil stays non-SYSTEM under clang-cl, which misparses its `function_ref.h` as a system header.
- A target gets the property once its own warnings are at zero. Until then the census holds them:
  `linux/scripts/verify_warning_census.py`
  ([`code-quality-tooling.md` § The warning census](../docs/code-quality-tooling.md#the-warning-census)).
- `cmake --compile-no-warning-as-error` lifts the property for one configure.

## Fuzzing

One suite per consumer, in three kinds of tree:

| Tree | What runs | How |
| --- | --- | --- |
| Every clang or clang-cl Debug tree except TSan | the `FUZZ_TEST`s over their seeds (FuzzTest unit mode), under the tree's sanitizers | ctest, like any suite |
| A `KATAGLYPHIS_RELEASE_TESTS` Release tree (the arm64 cross lane) | the same, without sanitizers | the staged-test runner |
| `KATAGLYPHIS_FUZZING_MODE` (preset `linux-fuzz-clang` on the base `kataglyphis-linux-fuzz-clang`, Linux clang only) | coverage-guided fuzzing with FuzzTest's own ASan; the project's sanitizers must be off | `linux/scripts/fuzztest-run.sh`, from the reusable `fuzz.yml` |

```cmake
# Top level, after the project's options and before third_party:
include(KataglyphisFuzzTest)
kataglyphis_fuzztest_setup_flags("${CMAKE_CURRENT_SOURCE_DIR}/third_party/FUZZTEST")
# third_party/CMakeLists.txt, after abseil:
kataglyphis_fuzztest_enabled(_fuzz)
if(_fuzz)
  kataglyphis_add_fuzztest("${CMAKE_CURRENT_SOURCE_DIR}/FUZZTEST")
endif()
# After enable_testing(); the fuzz suite only where FuzzTest builds:
kataglyphis_add_test_suites(DEBUG commit fuzz RELEASE commit fuzz)
# Test/fuzz/CMakeLists.txt:
kataglyphis_add_fuzz_suite(fuzzTestSuite SOURCES ${sources} LINK myproject_options <lib> [WORKING_DIRECTORY <dir>])
```

Consumers track FuzzTest's `main`. Its `release_2026-06-29` reads an empty byte-vector corpus entry
past its buffer; a later `main` fixed that. FuzzTest from `main` needs no header overlay or force-include
with abseil `20260817.0`. That holds in unit mode, under ASan and in fuzzing mode.

The first `abseil-cpp` declaration wins over FuzzTest's own. So `kataglyphis_add_fuzztest` fails the configure
when that Abseil is not an LTS release, or is older than the `absl_TAG` in FuzzTest's
`cmake/BuildDependencies.cmake`. It also stops when FuzzTest pins no `absl_TAG`. An Abseil from `find_package`
stops it too, since the check reads a FetchContent `abseil-cpp`. On Windows it defines `NOMINMAX` on
FuzzTest's own targets, so a consumer needs no global define.

## What does NOT belong here

Anything encoding one project's *policy* rather than a reusable *mechanism*:
the option list and its defaults, the language standard, whether exceptions are
on, whether C++ modules are mandatory, packaging *values*, dependency lists.
`CPackCommon.cmake` and `ProjectOptionsCommon.cmake` are the worked examples of
that line rather than exceptions to it: the branch structure is here, while
every project-specific value arrives as an argument — the icons, the installer
copy, the MSI upgrade code and the `.desktop` name for the first; the four
contested option defaults for the second.

`ProjectOptionsCommon.cmake` does move one item off the list above: the option
*names*. They are here because they are the interface the rest of this
directory reads — `Sanitizers`, `StaticAnalyzers`, `Cache`, `Tests` and
`InterproceduralOptimization` all key off `myproject_ENABLE_*`, so a consumer
that spells one differently silently loses the feature. The *defaults* stay
policy and are required arguments. Policy lives in the consumer's own
`cmake/` — typically a `ProjectOptions.cmake` that includes the modules above
and composes them.

Presets follow the same line. A base in `presets/` carries only what every consumer sets alike: the generator,
the compilers, the compiler cache, a build type or one feature switch. Which presets exist, their visible names,
and every per-project value stay in the consumer's `CMakePresets.json`.

The dividing question is the same one the repo-wide rule asks: *would another
project want this verbatim?* A sanitizer-support probe, yes. "This project
disables exceptions", no.

## Relationship to Kataglyphis-CMakeTemplate

`Kataglyphis-CMakeTemplate` holds diverged copies of several of these modules.
It is a fork-once project template, not a consumed library — so drift there is
expected and is not reconciled from here. When a fix applies to both, land it
here first; this copy is the one real builds consume.

## Script API reference

`cmake/ProjectOptionsCommon.cmake`:

```text
Declares the core options; the four defaults the consumers disagree on are required, so none silently becomes OFF.
  myproject_define_core_options(ASAN_DEFAULT <ON|OFF> UBSAN_DEFAULT <ON|OFF> TSAN_DEFAULT <ON|OFF> CPPCHECK_DEFAULT <ON|OFF>)
```

`cmake/KataglyphisAppImage.cmake`:

```text
Resolves the pinned appimagetool release for a host arch (the tool runs on the build host, not the target).
  kataglyphis_appimagetool_pin(<out_version> <out_asset> <out_sha256> [ARCH <uname -m>] [VERSIONS_ENV <file>])
```

`cmake/KataglyphisAppImage.cmake`:

```text
Returns a verified appimagetool: -DKATAGLYPHIS_APPIMAGETOOL, else PATH (unless NO_SYSTEM_SEARCH), else the pinned download.
  kataglyphis_provision_appimagetool(<out_var> [DESTINATION <dir>] [VERSIONS_ENV <file>] [NO_SYSTEM_SEARCH])
```

`cmake/EmbedTextFile.cmake`:

```text
Writes <variable>.inc into the target's generated include folder; a changed source re-runs the configure.
  kataglyphis_embed_text_file(<target> <source file> <variable>)
```

`cmake/GTestDiscovery.cmake`:

```text
Registers a GoogleTest executable with CTest; KATAGLYPHIS_ENABLE_GTEST_DISCOVERY=OFF forces the add_test fallback.
  kataglyphis_register_gtest_target(<target> [WORKING_DIRECTORY <absolute dir>] [DISCOVERY_TIMEOUT <seconds, default 300>])
```

`cmake/KataglyphisFlutterUnwinder.cmake`, in a Flutter app's `linux/CMakeLists.txt`:

```cmake
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/ANTfrastructure/cmake")
include(KataglyphisFlutterUnwinder)
# Puts libgcc_s.so.1 ahead of the engine in the runner's NEEDED list; fails the configure when flutter is already linked.
kataglyphis_flutter_unwinder_first(${BINARY_NAME})
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
```

`cmake/KataglyphisFuzzTest.cmake`:

```text
kataglyphis_fuzztest_setup_flags(<FuzzTest source dir>)   # macro; a no-op unless KATAGLYPHIS_FUZZING_MODE
kataglyphis_fuzztest_enabled(<out_var>)
kataglyphis_add_fuzztest(<FuzzTest source dir>)
kataglyphis_add_fuzz_suite(<target> SOURCES <src>... [LINK <lib>...] [WORKING_DIRECTORY <dir>])
kataglyphis_add_test_suites([DEBUG <suite>...] [RELWITHDEBINFO <suite>...] [RELEASE <suite>...])   # Test/<suite>
```

`cmake/CrashDump.cmake`:

```text
Adds the crash handler to a Windows executable; KATAGLYPHIS_CRASH_DUMP_DIR at run time enables it, Linux and macOS skip it.
  kataglyphis_add_crash_dump(<executable target>)
```

`cmake/CompilerBuildFlags.cmake`:

```text
Applies Debug/Release/RelWithDebInfo flags (the *-Profile presets resolve to RelWithDebInfo).
  myproject_apply_compiler_build_flags(${myproject_ENABLE_SANITIZER_ADDRESS})  # ASan puts clang-cl on the release CRT
```

`cmake/CPackCommon.cmake`:

```text
Configures the shared CPack variables; sets KATAGLYPHIS_CPACK_ARCH, the normalised arch in the package name.
  kataglyphis_cpack_common(
    VENDOR                 <string>          # required: vendor + DEB maintainer
    WIX_UPGRADE_GUID       <guid>            # required, no default: products sharing one uninstall each other
    [EXECUTABLE            <name>]           # default ${PROJECT_NAME}
    [LICENSE_FILE          <path>]           # default ${PROJECT_SOURCE_DIR}/LICENSE
    [README_FILE           <path>]           # default ${PROJECT_SOURCE_DIR}/README.md
    [WELCOME_FILE          <path>]           # default ${PROJECT_SOURCE_DIR}/docs/packaging/WelcomeFile.txt
    [PACKAGE_ICON          <path>]           # installer icon; left unset if omitted
    [NSIS_WELCOME_TITLE    <string>]
    [NSIS_FINISH_TITLE     <string>]
    [NSIS_HEADER_IMAGE     <path.bmp>]
    [NSIS_MUI_ICON         <path.ico>]
    [WIX_PRODUCT_ICON      <path.ico>]
    [WIX_LICENSE_RTF       <path.rtf>]       # default generated from LICENSE_FILE in the build directory
    [WIX_DEFAULT           ON|OFF]           # default OFF: initial ENABLE_WIX_PACKAGING
    [NSIS_DEFAULT          ON|OFF]           # default ON:  initial ENABLE_NSIS_PACKAGING
    [NSIS_SIGN_PFX         <abs path.pfx>]   # signs setup + uninstaller via !finalize; password from the environment
    [APPIMAGE_DEFAULT      ON|OFF]           # default ON:  initial CPACK_ENABLE_APPIMAGE
    [APPIMAGE_DESKTOP_FILE <name.desktop>]   # required once AppImage packaging can run
    [APPIMAGE_ICON_NAME    <name>]           # installed icon name, NOT a path
    [DEBIAN_DEPENDS        <string>]         # default "libc6 (>= 2.31)"
    [DEBIAN_SECTION        <string>]         # default "devel"
    [DEBIAN_PRIORITY       <string>]         # default "optional"
    [UNIX_INSTALL_PREFIX   <path>]           # CPACK_PACKAGING_INSTALL_PREFIX; unset if omitted
    [SHORT_WINDOWS_FILE_NAME])               # Windows: <project>-<version>-<config>-<arch>, within NSIS's MAX_PATH
A Linux package that bundles libraries calls kataglyphis_install_linux_closure (below) as well.
```

Every CPack payload includes the original `LICENSE_FILE` under `share/licenses/<project>/LICENSE`.
NSIS and WiX show one licence page: the licence, then the MSVC runtime notice when the package
carries the runtime. NSIS setups: [NSIS setups](../docs/adopting-in-a-new-project.md#nsis-setups).
For WiX, the default RTF is generated from that UTF-8 text and preserves Unicode.
An explicit `WIX_LICENSE_RTF` remains supported and must name an existing RTF with the correct text.
These settings cover the project licence; bundled third-party notices still need their own staging.

`kataglyphis_install_linux_closure(PRIVATE_DIR <name> TARGETS <targets> [LOADER]
[EXTERNAL_LIBRARY_PATH] [NO_DEFAULT_SYSTEM] [PRESERVE_ORT_IN_APPIMAGE]
[SEARCH <dirs>] [SYSTEM <globs>] [PROTECT <globs>] [UNSET_ENV <names>]
[IMMUTABLE_HELPERS <installed-relative-paths>])` stages Linux runtime dependencies.
`UNSET_ENV` ([its launcher lines](../docs/linux-package-launchers.md#the-launchers-environment)) requires `LOADER`.
`IMMUTABLE_HELPERS` requires `LOADER`, validates relative paths and unique basenames, and works
with library-only targets. It shares the byte-preserving launcher, closure protection and
AppImage patcher; see [immutable helper layouts, refusals and proof limits](../docs/linux-build-basics.md#immutable-native-helpers).
A consumer can first require its pinned hub's `kataglyphis_linux_immutable_helpers` command.
Finished-package binary proofs remain required.

`kataglyphis_add_windows_icon(<target> <ico>)` adds the ICO resource to a Windows executable,
rejects a missing or invalid ICO, and does nothing for non-Windows targets. The real PE tests
link and inspect x64 and ARM64 resources; they require Clang, llvm-rc, lld-link and llvm-readobj.
