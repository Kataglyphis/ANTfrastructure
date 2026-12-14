# Windows build matrix and commands

Part of [Windows builds](windows-builds.md): the build matrix, the build commands and the prerequisites.

## Several variants in one run

`windows\Invoke-BkVariantChain.ps1 [-Variant default,nvidia,rocm] [-TargetArch arm64] [-SerialPush]` runs
`Build-Buildkit.ps1` once per variant, in turn, and pushes each to `IMAGE_REGISTRY_PREFIX` (or `-Repository`). Each
build ends at its gates, and a `-PushOnly` child uploads it beside the next variant's build: the owner's standard.
`-SerialPush` makes each build push its own tag instead, as a direct driver call with `-PushRef` does.
Set `SCCACHE_WEBDAV_ENDPOINT` for the compiler cache; the push child does not use it.

- The child re-solves `final` with the build's `-BuildDate`, so the final stage, smoke gate and publish gate are cache
  hits of the graded solve. A cache miss rebuilds and re-grades instead of pushing ungraded bytes.
- A failed build or push fails the run, and no further variant starts. Pushes already under way may finish; an
  interrupted run kills their process trees.
- The child publishes no memory budget or preseed and writes no phase file: those belong to the building variant.
  Its logs are `bk-<chain>-push-<variant>-*`, its console `bk-<chain>-push-<variant>-console.{out,err}.log`.
- The concurrent push takes one `-BuildArg` at most, because an array cannot cross `pwsh -File`. `-BuildOption` takes
  only knobs that cannot change the final solve.

A build that ran without `-BuildDate` keeps its stamp only in the image's `org.opencontainers.image.created` label. `windows\scripts\host\Get-BkImageLabel.ps1 -Tag bk-winamd64,bk-winamd64-nvidia` reads it without admin: it starts the delegated `InspectBuildStorage` task ([Delegated maintenance](windows-stevedore-and-docker.md#delegated-maintenance-and-new-hosts)) and takes the label from that run's raw `image inspect` logs. It writes one JSON line per tag to `logs\bk-image-labels.txt` and ends with a `=== DONE exit N ===` line. Pass that value as the push child's `-BuildDate`; any other stamp rebuilds torch and final.

Not covered by its suite: a real upload beside a real build. BuildKit's behaviour under that load, and whether the
re-solve is the cache hit it should be, are read from the first chain's `final-push` log.

## Component Build Matrix

The **authoritative per-library build reference** for the Windows lane
(AGENTS.md § Windows Build Notes points here; update THIS table, never a copy). Versions are pinned
in `linux/scripts/01-core/versions.env`.

| Component | Generator | Compiler | Notes |
|---|---|---|---|
| CPython (pin: `PYTHON_VERSION`) | `PCbuild\build.bat` | ClangCL (v145→ClangCL via Directory.Build.props) | Requires VS ClangCL toolset; built GIL and free-threaded, [details](#the-free-threaded-cpython) |
| ONNX Runtime (pin: `ONNXRUNTIME_VERSION`) | Ninja | clang-cl, lld-link | [details](#onnx-runtime-pin-onnxruntime_version) |
| ONNX GenAI (pin: `ONNXRUNTIME_GENAI_VERSION`) | CMake (Ninja) | clang-cl, lld-link | [details](#onnx-genai-pin-onnxruntime_genai_version) |
| OpenCV 5.x | Ninja | clang-cl, lld-link | [details](#opencv-5x) |
| LiteRT (pin: `LITERT_VERSION`) | Ninja | clang-cl, lld-link | [details](#litert-pin-litert_version) |
| LiteRT-LM (pin: `LITERT_LM_VERSION`) | **Bazel** | clang-cl, lld-link, llvm-lib: Bazel 7's own clang-cl toolchain, proven by an aquery gate | [details](#litert-lm-pin-litert_lm_version) |
| ai-edge-litert wheel (pins: `LITERT_VERSION`, `LITERT_WINDOWS_SOURCE_COMMIT`, `LITERT_BAZEL_WINDOWS_*`) | **Bazel** | clang-cl, lld-link, llvm-lib: Bazel 7's own clang-cl toolchain, proven by an aquery gate | [details](#the-ai-edge-litert-wheel) |
| TVM (pin: `TVM_REF`) | Ninja | clang-cl, lld-link | [details](#tvm-pin-tvm_ref) |
| IREE (pin: `IREE_VERSION`) | Ninja | clang-cl, lld-link | Two configures on the arm64 cross lane (§ TVM and IREE in [`windows-cross-builds.md`](windows-cross-builds.md)) |
| HailoRT (pin: `HAILORT_VERSION`) | Ninja | clang-cl, lld-link | Four static patches (§ Source Patch Policy) |
| FFmpeg (pin: `FFMPEG_VERSION`) | MSYS2 `make` (MSVC toolchain) | clang-cl via `--toolchain=msvc` | [details](#ffmpeg-pin-ffmpeg_version) |
| GStreamer (pin: `GSTREAMER_VERSION`) | Meson | clang-cl | Downloaded as tarball + subproject wraps. CUDA auto-detected. |

### Per-component notes

Notes too long for a table cell, one linkable heading each.


#### The free-threaded CPython

The toolchain stage builds `PYTHON_VERSION` twice from one checkout with `PCbuild\build.bat` and the
ClangCL toolset: the GIL build in place, then the same command plus `--disable-gil` (owner request). Before that, every Windows `3.14t` leg had uv download a python-build-standalone
interpreter.

- **Own trees and prefix.** The free-threaded build writes `PCbuild\freethreaded\amd64` and
  `PCbuild\obj\freethreaded` (`Get-CpythonPcbuildArguments -FreeThreaded`). CPython's own
  `PC\layout --include-freethreaded --include-dev --include-venv --include-stable` installs it into
  `C:\python-freethreaded` (`PYTHON_FREETHREADED_BIN`), 38.7 MB at 3.15.0: `python3.15t.exe`,
  `python315t.dll`, `DLLs\*.cp315t-win_amd64.pyd`, `Lib`, `include` and `libs\python315t.lib`. Its
  `site-packages` starts empty, so the GIL tree's pip, cp315 wheels and `sitecustomize.py` never
  reach it.
- **PATH order picks the build.** `PYTHON_FREETHREADED_BIN` is last on `PATH` and holds no
  `python.exe`: a bare `python`, a `3.15` and a `3.15+gil` request stay on
  `C:\temp\cpython\PCbuild\amd64\python.exe`; only a `3.15t` request finds `python3.15t.exe`.
- **Measured in `:winamd64`** (`Build-ToolchainAll.ps1 -SourceDir` on a fresh v3.14.8
  checkout, `UV_PYTHON_DOWNLOADS=never`, two runs, 32 CPUs): the GIL build took 120-207 s with the
  externals download, the free-threaded one 104-124 s. `uv python find 3.14t`,
  `uv venv --python 3.14t` and `New-UvProjectEnvironment -PythonVersion 3.14t` all took
  `C:\python-freethreaded\python3.14t.exe`, and uv's managed store stayed empty without the variable
  too. `uv build --python 3.14t` built a `cp314-cp314t-win_amd64` wheel, `3.14+gil` a `cp314-cp314`
  one.
- **Import libraries.** `Select-CpythonImportLib` gives a GIL caller `python315.lib` and a
  `-FreeThreaded` one `python315t.lib`, never the other; `Get-SourceBuildPython -FreeThreaded`
  returns the install's exe, `include` and `libs`. `PC\pyconfig.h` (3.14 and 3.15) does not define
  `Py_GIL_DISABLED` itself, so an extension built against the install must pass
  `Py_GIL_DISABLED=1`: setuptools does, a hand-written CMake or clang-cl build must too. A clang-cl
  extension built that way imported with the GIL still off.
- **The GIL tree links extensions like an install**. Right after the GIL build,
  `Install-CpythonInTreeImportLib` copies `python3XY.lib` and `python3.lib` from `PCbuild\amd64`
  into `C:\temp\cpython\libs`. setuptools links an extension against `sys.base_exec_prefix\libs`,
  and its `PCbuild\<arch>` entry follows a venv's prefix, not the tree's. Without the copy, every
  sdist with a C extension failed `LNK1104 python315.lib` in a venv of the image's Python. Uv's
  isolated build environments included (probe P13); under 3.14 every locked package had
  a cp314 wheel, so nothing hit it. Smoke section 2 checks both files.
- **Checked twice.** `Build-ToolchainAll.ps1` stops unless both interpreters report
  `PYTHON_VERSION`, the `AMD64` marker and their GIL state after the scrub
  (`Assert-CpythonInterpreter`). Smoke section 2 checks the free-threaded one again and uv's
  resolution with downloads off. Tests: `SourceBuild.FreeThreadedCpython.Tests.ps1`.
- **The arm64 bundle carries one too.** In media-core, `Build-TargetCpython.ps1` builds the target
  interpreter twice (`Invoke-CpythonPcbuild -Platform ARM64`, `-FreeThreaded`, both with
  `/p:PreferredToolArchitecture=x64`). `Install-CpythonTargetTree` stages each tree
  right after its own build through PE validation, executable copy, redist repair,
  stdlib/launcher and CRT phases (tests: `SourceBuild.TargetCpythonTree.Tests.ps1`):
  - **`C:\runtime\python`**: the GIL build, unchanged.
  - **`C:\runtime\python-freethreaded`**: `python3.15t.exe`, `libs\python315t.lib` and the
    stable-ABI `libs\python3t.lib` (IREE's twin needs FindPython's `Development.SABIModule`), no
    `python.exe`, an empty `site-packages` without the DLL-directory shim, and `venvlaunchert.exe`
    and `venvwlaunchert.exe` in `Lib\venv\scripts\nt`, where `PC\layout --include-venv` puts them.
    With no `python.exe` to copy, `uv venv` refuses the tree without them: "Could not find a
    suitable Python executable".
  - **`BUNDLE-ENV`** sets `KATA_PYTHON_FREETHREADED` and appends the tree last to `PATH`.
  - **media-tvm builds both trees too.** The merge takes only media-core's, but TVM's and IREE's
    cross twins link the free-threaded tree's `python315t.lib`
    ([§ The arm64 cross twins](#the-arm64-cross-twins)).
- **Measured in `:winamd64`** on a fresh v3.14.8 checkout:
  - The ARM64 GIL build took 65-96 s with the externals fetch, the free-threaded one 67 s.
  - The GIL tree was byte-identical to the old staging code's on the same build output (2792 files
    plus 9 in `bin`).
  - The free-threaded tree: 2793 files, 82.5 MB, every one of its 61 PE files `0xAA64`.
  - The merge stage's arch gate passed with `-ImportWalk` over both trees. It extracts each tree's
    ensurepip `pip-*.whl` into its own directory; the second copy of the same name had made it throw.
  - The same function on an x64 free-threaded build of that checkout gave a tree that ran on the
    host: `uv venv --python 3.14t` with `UV_PYTHON_DOWNLOADS=never` took it, and its venv reported
    `sys._is_gil_enabled()` False.
  - Only `windows-11-arm` can run the ARM64 tree; `Test-Arm64Bundle.ps1` does so on every bundle and
    fails unless the GIL is off.

#### The free-threaded wheels

Every wheel the media stages build, on `:winamd64` and on the arm64 cross lane, gets a
`cp3XY-cp3XYt` twin beside its unchanged `cp3XY` wheel, but only when the package's own code
declares free-threading (owner request). The twins are built with the interpreter of
[§ The free-threaded CPython](#the-free-threaded-cpython), on the image's VS 2026 and clang-cl.

- **The list is data, shared with Linux.** `Get-FreeThreadedTwinTable` reads
  `linux/scripts/03-media/free-threaded-twins.txt`, the file Linux's `ft_wheel_table` reads, so both
  lanes hold one verdict per distribution. Each row also names the `versions.env` pin its evidence
  was read at, and that evidence; `PythonWheel.FreeThreadedTwin.Tests.ps1` fails when a pin moves,
  so a bump re-reads the evidence.
  - **twin**: `onnxruntime`, `av`, `apache-tvm-ffi`, `iree-base-runtime` and `iree-base-compiler`.
  - **none**: `apache-tvm` (a `py3` wheel with no extension, which an X.Yt venv installs as it is)
    and `torchvision`.
  - **gil**: `onnxruntime-genai`, `ai-edge-litert`, `hailort`, `libcamera` and `opencv`, whose
    modules re-enable the GIL.
  - **Where the file is.** The three twin RUNs of `Dockerfile.media-builder` mount it at
    `C:\bkmnt\free-threaded-twins.txt`, one level above `modules\` as the helper is; the final image
    bakes it into `C:\temp\scripts`, where section 20 reads it. A missing table throws, never reads
    as an empty list.
- **A separate store.** The twins go to `C:\runtime\wheels-free-threaded`
  (`PYTHON_WHEELS_FREE_THREADED`, as on Linux. Earlier images named it `wheels-cp314t` /
  `PYTHON_WHEELS_CP314T`, which every reader still takes), never into `PYTHON_WHEELS`, and
  `Save-PythonWheel` refuses a `cp3XYt` wheel there. An X.Yt venv can be given both stores: pip and
  uv take only `cp3XYt` and `py3-none` wheels on that interpreter. `Sync-UvChainOnnxRuntime` reads
  the twins' store for a `cp3XYt` venv
  ([`python-ci.md` § Free-threaded and GIL legs](python-ci.md#free-threaded-and-gil-legs-in-one-container)).
- **Nothing installs into `C:\python-freethreaded`.** Its `site-packages` stays empty, as the
  interpreter's contract says; a consumer installs the twins into a venv. The GIL interpreter is
  unchanged.
- **One path per twin.** Each build script asks `Get-FreeThreadedTwinPlan`, which skips, with a log
  line, a non-twin row and a cross lane without a target CPython. It throws when a twin is due but
  the image has no free-threaded install: the host's interpreter, or the `python3XYt.lib` the twin
  links (the target tree's on a cross lane).
  - `New-FreeThreadedBuildPython` makes a uv venv of `C:\python-freethreaded` holding the GIL build
    interpreter's versions of the build tools.
  - `Invoke-PythonWheelBuild -FreeThreaded` builds with it; `Save-FreeThreadedWheel` stores the one
    `cp3XYt` wheel after checking the tags (`Get-FreeThreadedWheelFinding`: the name, the target's
    platform, every tagged `.pyd`) and the imports (`Get-FreeThreadedWheelImportFinding`: a `.pyd`
    that imports a Python runtime imports `python3XYt.dll`, and at least one does).
    Setup removes a stale GIL wheel before twin selection; the cross plan adds the
    target tag once and stages the arm64 build without changing the native plan.
  - Then `Invoke-FreeThreadedWheelVenvProof` installs the wheel alone, offline, into a fresh venv
    and runs `linux/scripts/02-toolchain/python/free-threaded-wheel.py prove`, the helper the Linux
    lane runs. The proof venv's `sitecustomize.py` registers the image's DLL homes
    (`Get-PythonDllHome`, the list of the image's own shim) and the wheel's own DLL directories,
    which the package's `__init__` would load first.
- **`Py_GIL_DISABLED` is the build's job** (`pyconfig.h` leaves it undefined on Windows,
  § The free-threaded CPython). CMake 4.4's FindPython adds it to `Python::Module` when the
  interpreter it runs is free-threaded. ONNX Runtime only logs it, so
  `Assert-NinjaFreeThreadedDefine` checks `build.ninja` before the ORT and IREE twins compile.
- **No `win32` tag.** The clang-built X.Yt keeps the `AMD64` marker in `sys.version`, so
  `sysconfig`, setuptools and `packaging` all report `win-amd64` without the GIL tree's platform
  shim (measured on 3.14t; `sys.version` and `sysconfig` on 3.15t). The tag
  check still refuses any other platform.

How each twin is built:

- **A re-configured tree must settle first.** CMake 4.4's Ninja generator writes `\` paths into
  `build.ninja` on a tree's first configure and `/` on every later one. So a twin that re-configured
  the GIL tree changed every command line and ninja recompiled all 1474 ORT edges.
  `Invoke-CmakeConfigure -Settle` configures the GIL pass twice when a twin will follow, so both
  passes compile with one spelling.
- **ONNX Runtime** re-configures the GIL tree with the venv's Python and rebuilds only
  `onnxruntime_pybind11_state`:
  - `Update-OrtNinjaFile` re-applies the `build.ninja` edits a configure discards.
  - `Set-OrtNinjaCommandPython` keeps the GIL interpreter in the custom commands, so `gen_def.py`
    does not re-run and relink `onnxruntime.dll`.
  - `Get-WheelMemberDifference` then requires every DLL in the twin to be byte-identical to the GIL
    wheel's, so both wheels are one build. Without the two steps above it failed on
    `onnxruntime.dll` and `onnxruntime_providers_shared.dll`.
- **PyAV** runs the same sdist's `setup.py --ffmpeg-dir` with the venv, in a fresh `build\`
  (`Invoke-FreeThreadedTwinWheel`).
- **apache-tvm-ffi** is packed from TVM's vendored `3rdparty/tvm-ffi` with `pip wheel` in its own
  scikit-build directory, by the same function. Its GIL side still installs in place, so the twin is
  the only tvm-ffi wheel the image ships.
- **IREE** re-configures its tree for the venv (`Get-IreeFreeThreadedCmakeArgs`); the shipped
  `C:\runtime\iree` stays the GIL pass's.
  - `IREE_ENABLE_PYTHON_STABLE_ABI=OFF` and `MLIR_ENABLE_PYTHON_STABLE_ABI=OFF`: upstream turns abi3
    on unless `SOABI` starts `cpython-NNt` (`CMakeLists.txt:782-791`), Windows' is
    `cp3XYt-win_amd64`, and X.Yt loads no abi3 module.
  - `-UNB_SUFFIX -UNB_SUFFIX_S`: nanobind caches the GIL pass's `.cp3XY-win_amd64.pyd`, which X.Yt
    never imports.
  - `ninja -t cleandead` and a fresh `build\` beside each `setup.py`: the GIL pass's bare abi3
    `_runtime.pyd` is no output any more, and left in place it went into the twin, where it failed
    to load (`python3.dll`).

**The ORT census takes the twin as a chain artifact.** `Get-OrtChainWheel -Abi gil|free-threaded`
matches only its own store's ABI, and `Get-OrtChainReferenceWheel` gives the image census and
`Test-OrtProvenanceTree` both wheels as references. The image census also keeps the twins' store a
home and scans `C:\python-freethreaded` ([`onnxruntime-single-source.md`](onnxruntime-single-source.md)).

**Checked in the image.** Section 20 of `Test-Container.ps1` requires one wheel per twin in the
store, each with the right tags, no `cp3XYt` wheel in `PYTHON_WHEELS` and an empty free-threaded
`site-packages`, and proves every twin again with the image's copy of the helper in
`C:\temp\scripts`. Tests: `SourceBuild.FreeThreadedTwin.Tests.ps1`,
`PythonWheel.FreeThreadedTwin.Tests.ps1` and the twin cases of `Smoke.OrtCensus.Tests.ps1`.

**Measured in `:winamd64`**, the published image with a
`C:\python-freethreaded` built by `Build-ToolchainAll.ps1` from v3.14.8 (213 s for both CPython
builds):

- **ONNX Runtime v1.30.0**: GIL ninja 425-614 s on a shared host, twin pass 59.6 s. Fourteen
  compile lines carried `Py_GIL_DISABLED=1`, and the proof loaded one module with the GIL off.
- **PyAV 19.0.1** on the image's FFmpeg: 50 modules proved. **apache-tvm-ffi** at `daf594da`: one
  module, 100 s.
- **IREE v3.12.0**, runtime-only tree (`IREE_BUILD_COMPILER=OFF`): GIL pass 59 s, twin 20 s over 68
  ninja edges, one module proved.
- **IREE v3.12.0 with the compiler** and its in-tree LLVM, `Build-IreeFromSource.ps1` unchanged
  (`-j20` beside a Linux IREE build; 166 s for both CPython builds):
  - GIL pass: configured twice in 114 s, 8696 ninja edges in 23 min 9 s; the install, the native
    gate and both `cp312-abi3` wheels took 48 s more.
  - Twin pass: 94 s (configure 53 s, ninja 21 s over 137 edges, then both wheels packed and proved).
    80 of those edges reach Python: `nanobind-ft-mlir.dll`, MLIR's and IREE's bindings, the 14
    `.cp314t-win_amd64.pyd` modules. The other 56 follow the VM ISA genrule, whose command names
    `Python3_EXECUTABLE`, so it re-runs for the venv and relinks `IREECompiler.dll` and the tools;
    they differ from the GIL wheel's only in the COFF `TimeDateStamp`.
  - `prove` loaded all 13 compiled modules of `iree-base-compiler`, the MLIR nanobind ones included,
    and the one of `iree-base-runtime` with the GIL off.
  - In a 3.14t venv with the wheels' `Requires-Dist` (`numpy`, `ml_dtypes`, `sympy`),
    `iree.compiler` and `iree.runtime` import with the GIL off. `compile_str` plus `local-task` ran
    in eight threads at once, and the twins' `iree-compile` and `iree-run-module` gave
    `abs(-5) = 5`. The GIL wheels pass the same gate on the GIL interpreter.
  - The twin's configure logs `CMake IGNORED` for `IREE_ENABLE_PYTHON_STABLE_ABI` and the Python
    hints, yet all of them take effect: upstream declares the ABI switch only while it is unset, so
    the untyped `-D` stays `UNINITIALIZED`; the cache holds it `OFF`, and the twin has no abi3
    module.
- **A module that declares nothing about the GIL is refused**: a one-function `setup.py` extension
  failed with `the GIL was re-enabled, first by gilmod._c`, and nothing reached the store.
- **The ORT census over both stores** was clean with both wheels as references. With the GIL wheel
  alone, as before this change, the twin's `onnxruntime_pybind11_state.pyd` read as `STALE`.
- **IREE v3.12.0 needed two fixes on clang-cl, twin or not**: its genrules run a bare
  `python3`, which no Windows image has, so `Set-IreeGenrulePython` points every one in IREE's own
  tree at `Python3_EXECUTABLE` (v3.13.0 added `PluginABIHash.h`, 7,100 edges in, which also re-runs
  in the twin pass; the twin's edge count above is not re-measured); its profile statistics sink divides 128-bit integers, so every IREE link gets
  compiler-rt's `clang_rt.builtins-<arch>.lib` (`Get-IreeCompilerRtCmakeArgs`).

**Not yet:** the ROCm lane's torch twin.

#### The arm64 cross twins

The arm64 cross lane builds the same twins for `win_arm64`: `onnxruntime`,
`av`, `apache-tvm-ffi` and `iree-base-runtime`; with no IREE compiler built, there is no
`iree-base-compiler` wheel to pair. The host's x64 3.15t runs every build, and each module links the
target tree's `C:\runtime\python-freethreaded\libs\python315t.lib`
([§ The free-threaded CPython](#the-free-threaded-cpython)).

- **The venv names its modules for the target.** `New-FreeThreadedBuildPython` takes its link
  inputs from `Get-TargetBuildPython -FreeThreaded` and, on a cross lane, writes the platform shim
  into the venv's `site-packages` after uv installs the build tools. The shim pins `EXT_SUFFIX` to
  `.cp315t-win_arm64.pyd` (it keeps the `t` when `Py_GIL_DISABLED` is set, the one formula the GIL
  build interpreter's shim uses too); `get_platform()` stays the host's.
- **`--plat-name win_arm64`.** `Invoke-PythonWheelBuild -FreeThreaded` adds it to a `bdist_wheel`
  on a cross lane, as `-CrossStage` does for the GIL wheel. The IREE twin packs with
  `setup.py bdist_wheel` there, since `pip wheel` takes no platform.
- **PyAV links with `-L <target libs>`.** setuptools puts `C:\python-freethreaded\libs` on the link
  line too, and its x64 `python314t.lib` came first: `LNK2001: __imp_PyModuleDef_Init` (measured). `build_ext -L` puts the target's first.
- **ORT and IREE re-apply the lane's `build.ninja` edits** after the twin's re-configure (ORT's
  per-TU MLAS flags with `-Cross`, IREE's arm_64 ukernel flags, `Update-IreeCrossNinjaFile`). A
  configure drops them; without them the twin would recompile those objects and ORT would relink
  `onnxruntime.dll`, which the byte-for-byte check refuses.
- **tvm-ffi** is assembled for the target as its GIL wheel is (`New-TvmFfiCrossWheel`, one function
  for both): its own tvm-ffi tree, the Cython core linked against `python315t.lib`, and
  `Assert-NinjaFreeThreadedDefine` before ninja. `apache-tvm`'s assembled wheel is now
  `py3-none-win_arm64`, as upstream's `wheel.py-api = "py3"` builds it, so an X.Yt venv installs it
  too; it was tagged `cp314-cp314` before, which no 3.14t venv takes.

**Proved statically on the build host, on the device by the bundle gate.** No ARM64 module loads on
the x64 host, so `Save-FreeThreadedWheel` runs no venv proof on a cross lane. It stores a twin after
three static gates instead: the tags (`cp3XY-cp3XYt`, `win_arm64`, every tagged `.pyd`
`.cp3XYt-win_arm64.pyd`), the imports (every module imports `python3XYt.dll`, never
`python3XY.dll` or `python3.dll`), and `Assert-WheelTargetArch` (every PE member `0xAA64`).

- **The merge** checks the store twice. `Write-BundleManifest.ps1` refuses a cross bundle unless
  every twin-verdict GIL wheel in `C:\runtime\wheels` has exactly one tag-clean twin of its version,
  and no twin lacks its GIL wheel (`Get-FreeThreadedStoreFinding`). Smoke section 20, which checks
  that on `:winamd64`, cannot run a cross bundle. `Test-TargetArch.ps1 -ImportWalk` machine-checks
  every wheel's native members, which it only walked before, and fails a `cp3XYt` wheel module that
  imports a GIL runtime. The bundle ships both runtimes, so the walk alone resolves either.
- **The device.** `Export-Arm64Bundle.ps1` puts `free-threaded-wheel.py` beside
  `Test-Arm64Bundle.ps1`. The gate installs each twin offline into a `python3XYt.exe -m venv`, with
  its dependencies from `deps\` (below), and runs `free-threaded-wheel.py prove`, with the bundle's
  DLL homes registered in the venv's `sitecustomize.py`. A bundle without `deps\` gets each twin
  alone (`--no-deps`), as before.
- **What only the device proves:** that the ARM64 modules load and keep the GIL off. A module that
  declares nothing passes every static gate and fails only there.
- **Their dependencies sit in `wheels-free-threaded\deps`** (in source).
  After the GIL store, `Copy-TargetPythonDeps.ps1` reads each twin's `Requires-Dist` and downloads
  the requirements for the target as `cp3XYt` or ABI-free wheels, never `abi3`, which the
  free-threaded ABI cannot load. Today: numpy and ml_dtypes as `cp315t-win_arm64`, plus flatbuffers,
  packaging, protobuf and typing-extensions as pure wheels. It fails when a downloaded wheel carries
  another ABI, or when a twin's or a dependency's requirement resolves in neither directory. The
  store's top keeps the twins alone, which the mirror gate reads; a consumer installs a twin offline
  with `--find-links` on both directories.
- **`deps\` also holds the `cp3XYt` wheels PyPI lacks for the target**: psutil 7.2.2 ships
  `cp313t`/`cp314t` `win_arm64` wheels and no `cp315t` one, and OrchestrANT's and WebDavClient's
  free-threaded device legs lock it. `Build-TargetSdistWheel.ps1` builds it in the merge, before the
  gate above, from the sdist pinned by `PY_PSUTIL_SDIST_SHA256`. setuptools' compiler runs copies
  of clang-cl, lld-link and llvm-lib named `cl`, `link` and `lib` (as the torch stage's sdists do),
  and `CL` carries `--target=aarch64-pc-windows-msvc` and `/clang:-fcommon`: psutil's headers define
  their function pointers in every object, which `cl` merges and clang rejects as duplicates. The
  wheel passes the twins' three static gates, and fails when a member carries MSVC's Rich header.

**Measured in `:winarm64`**, the published image with an x64 3.14t built
from v3.14.7 (104 s) and the ARM64 trees of this checkout's `Build-TargetCpython.ps1` (212 s for
both). Each script ran unmodified with `versions.env`'s pins; PyAV ran its script's own wheel section
against the image's ARM64 FFmpeg. The twin pass is the time from the GIL wheel to the stored twin:

- **PyAV 19.0.1**: 107 s, 50 modules `.cp314t-win_arm64.pyd`. **apache-tvm-ffi** `0.1.14.post0`:
  72 s, a bare `core.pyd` that imports `python314t.dll`.
- **ONNX Runtime v1.30.0**: GIL ninja 427 s, twin 90 s; its four DLLs were byte-identical to the GIL
  wheel's. Fourteen compile lines carried `Py_GIL_DISABLED=1`.
- **IREE v3.12.0 runtime**: 36 s over 68 ninja edges, none of them an arm_64 ukernel;
  `_runtime.cp314t-win_arm64.pyd`. The first run stopped at configure
  (`Could NOT find Python3 (missing: Python3_SABI_LIBRARIES)`): the target tree held no
  `python3t.lib`, which `Install-CpythonTargetTree` stages now. The same message returned on a later run with the library staged (present in the image, checked); isolated FindPython runs on
  CMake 4.4.4 found it every time, so the cause stays unknown, and the twin now names it through
  `Python3_SABI_LIBRARY` and `Python_SABI_LIBRARY`. That configure then gave the bindings no
  `Py_GIL_DISABLED=1`, though the same isolated runs reported `Python_DEFINITIONS` correctly, with no
  compiler in them; `Add-IreeTwinFreeThreadedDefine` sets it per object, `Assert-NinjaFreeThreadedDefine` still gates it.
  The same missing interpreter query left `Python_SOABI` empty, from which nanobind reads free-threading (a trailing
  `t` in `NB_ABI`): it built its GIL library and a module without `Py_mod_gil`, and the ARM64 device gate reported `the GIL was re-enabled, first by iree._runtime_libs._runtime`. The cause is CMake 4.4.5:
  under IREE's policy range (CMP0190 unset) a cross configure queries no interpreter, and FindPython sets
  `Python_SOABI` to an empty normal variable, which hides a `-DPython_SOABI` cache value. 4.4.4 still queried the
  host interpreter, so an isolated 4.4.4 run looks healthy. A first fix passed `-DPython_SOABI`, and the chain stopped on the gate below. The cross twin now passes `SKBUILD_SOABI=cp3XYt-<tag>`
  (`Get-IreeTwinSoabi`, from the target's `python3XYt.lib`), which nanobind 2.9.0 reads before `Python_SOABI`.
  A two-pass configure with 4.4.5's FindPython gives `NB_ABI=cp315t-win_arm64` that way, and an empty one with
  the `Python_SOABI` spelling. `Assert-IreeTwinFreeThreadedNanobind` fails a twin configure without a
  `nanobind-static-*-ft` library; the file `nb_ft.cpp` alone proves nothing, because the abi3 library compiles it too.
- **Every member of the four twins is `0xAA64`, and every module imports `python314t.dll`.** The
  merge gates over the resulting tree: the manifest's store check passed with 4 twins for 4
  twin-verdict GIL wheels; the arch gate inspected 1275 binaries with 0 violations and 0 unresolved
  imports; 53 modules in 4 `cp3XYt` wheels imported their runtime. Over the published bundles the
  arch gate's new wheel-member check found nothing: 1000 → 1124 inspected on `:winarm64`, 982 → 1074
  on `:winamd64`, 0 violations each.
- **The device step**, run on the x64 3.14t there: a module declaring `Py_MOD_GIL_NOT_USED` passed
  in 4.8 s, one declaring nothing failed with `the GIL was re-enabled, first by gilneed`, and a
  missing helper stopped the step.
- **A GIL module dressed as a twin** (`ftmod.cp314-win_arm64.pyd` in a `cp3XYt` wheel) failed the
  tag gate, and the import gate named `python314.dll`. Without `-L`, the cross PyAV-style link
  failed `LNK2001: __imp_PyModuleDef_Init`.

#### ONNX Runtime (pin: `ONNXRUNTIME_VERSION`)

**Both lanes.** On `-TargetArch arm64`: CUDA is ON only when the image carries the
arm64 CUDA payload (`-Gpu`, #176), the TensorRT plugin EP builds beside it, the Python bindings are ON since #120 step 2, and
DirectML is **ON** as of backlog #113 ([`windows-cross-builds.md`](windows-cross-builds.md)).

- **DirectML EP enabled** (`USE_DML=ON`) via the 3-part clang-cl source patch
  `003-dml-clangcl-compat.patch` (§ Source Patch Policy): DirectMLHelpers incomplete-type
  out-lining, `.##Z` token-paste, `Dispatch<size_t>`. The EOL/context-tolerant inline regex patcher
  `Invoke-OnnxDmlClangClPatch` in `Build-OnnxFromSource.ps1` remains as the drift fallback.
- **The CUDA plugin EP** when the NVIDIA layer is the parent (`onnxruntime_BUILD_CUDA_EP_AS_PLUGIN`
  at `CUDA_VERSION`); TensorRT is its own plugin stage
  ([windows-cross-builds.md](windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps)).
- **XNNPACK and DNNL EPs, amd64 only** (`USE_XNNPACK`, `USE_DNNL`), as the Linux chain builds them; the arm64
  bundle keeps neither. `Get-OrtCpuEpConfigureFinding` fails the build when CMakeCache drops either switch.
  XNNPACK links into `onnxruntime.dll`. ORT's ExternalProject clones oneDNN by tag, with no checksum, under
  `build\dnnl`. `ORT_DNNL_WINDOWS_VERSION` and `ORT_DNNL_WINDOWS_COMMIT` pin that tag and its commit: the build
  refuses a `dnnl.cmake` naming another tag before configure, and a clone at another commit after it.
  `cmake --install` skips its `dnnl.dll`, so `Install-OrtDnnlRuntime` stages it beside
  `onnxruntime_providers_dnnl.dll` with oneDNN's `LICENSE` and `THIRD-PARTY-PROGRAMS` under
  `licenses\onednn`, writes `provenance\onednn.json` (clone commit and origin), and appends both texts to the
  wheel's `ThirdPartyNotices.txt`. `Get-OrtDnnlWheelFinding` requires the wheel's `capi\dnnl.dll` to be those
  bytes. The smoke opens a session on each EP and requires it in `get_providers()`, since a listed provider
  whose DLL fails to load is not registered.
- Patches build.ninja for the MSVC-only `/experimental:external`. Runs under VsDevCmd for MASM
  (`.asm` files).
- **AVX-512/AMX: per-TU only.** Global flags stay OFF: they crashed protoc AND ort's own DLL init at
  runtime on AVX2 hosts. The build script appends them post-configure to MLAS's runtime-dispatched
  arch TUs in build.ninja (`Get-WindowsTargetKernelSimdFlags -Arch`) and logs the tagged count. The
  old `Get-WindowsX86Avx512Flags` compat shim was deleted; the amd64 TU pattern was
  extended after under-matching broke the lane, and the tagged-count floor raised 4→8.
  Don't "simplify" in either direction (AGENTS.md § Windows Build Invariants).
- 1.28's `ScopedResource<INVALID_HANDLE_VALUE,...>` template arg (rejected by clang-cl) is bridged
  by an inline post-configure dep patch.
- Needs ~4 GB RAM/job; media-core runs with `--memory ${MediaMemoryGb}g`.

#### ONNX GenAI (pin: `ONNXRUNTIME_GENAI_VERSION`)

Source-built directly via CMake, bypassing `build.py` (which always builds examples).

- **DirectML enabled** (`USE_DML=ON`, on **both lanes** since #118), compiled straight
  into `onnxruntime-genai.dll` with 0 source patches (`src/dml` is clang-clean). The
  `D3D12Core.dll` staged beside the DLL is resolved through a **target-derived** filter (x64 on
  amd64, arm64 on the cross lane), not a hardcoded x64.
- **CUDA enabled** (`USE_CUDA=ON`): a separate `onnxruntime-genai-cuda.dll`. CUDA and DML are
  independent CMake blocks, so they coexist.
- `-DENABLE_TELEMETRY=OFF`: 0.15 defaults MS 1DS telemetry ON, and its bundled zlib also breaks
  clang-cl under -Werror.
- VsDevCmd environment loaded for MSVC STL headers.

**ONNX Runtime: the chain's, never NuGet's (owner rule).** Upstream `cmake/ortlib.cmake`
has two branches:

- **No `ORT_HOME`**: it downloads an ORT NuGet package with no hash
  (`Microsoft.ML.OnnxRuntime.DirectML` 1.24.4 from the aiinfra ORT-Nightly feed at v0.15.2, a NuGet
  restore into `__nuget` since v0.17.0) and compiles GenAI and onnxruntime-extensions against it.
  The image built that way until the rule changed.
- **With `ORT_HOME`**: it takes the headers and library from there. `ortlib.cmake` wants
  `ORT_HOME\include\onnxruntime_c_api.h` and `ORT_HOME\lib\onnxruntime.dll`, while the chain
  installs its headers flat under `include\onnxruntime\` and its DLL under `bin\`.

So `New-GenaiOrtHome` copies them into `<src>\ort-home\{include,lib}`, and configure gets
`-DORT_HOME:PATH=<shim>` (typed, because `ortlib.cmake` reads the variable without declaring it)
plus `-DFETCHCONTENT_SOURCE_DIR_ORTLIB` and `-DFETCHCONTENT_SOURCE_DIR_ONNXRUNTIME` pointing at an
empty `ort-fetch-blocked` dir. If GenAI or onnxruntime-extensions (a GitHub 1.19.2 zip) ever falls
back to a download, configure fails; CMake's "Manually-specified variables were not used" for the
two is expected. The configure log is teed to `onnx-genai-configure.log`, not discarded.

- `Get-GenaiOrtConfigureFinding` requires the shim in the log and in `CMakeCache.txt`,
  `-I<shim>/include` on every GenAI compile and `-LIBPATH:<shim>/lib` on every `onnxruntime.lib`
  link in `build.ninja`.
- `Get-GenaiOrtTreeFinding` runs after configure and after the build: chain bytes under every chain
  ORT file name, no ORT archive or FetchContent ORT dir, and no ORT file in the install dir. Its
  post-build findings throw through the ORT build gate.
- The DLL now needs an ONNX Runtime at least as new as the chain at run time, and
  `ORT_GENAI_HAS_MODEL_PACKAGE` code is compiled on Windows for the first time.
- Suite: `SourceBuild.GenaiOrt.Tests.ps1`.

**Still fetched, and not ORT:** `DirectML.h` and `D3D12Core.dll` come from GenAI's own
`Microsoft.AI.DirectML` 1.15.2 and `Microsoft.Direct3D.D3D12` 1.614.1 packages from nuget.org,
without a hash. Since v0.17.0 they are a NuGet restore into `<build>\__nuget\` (`cmake/nuget.cmake`)
by the `nuget.exe` the base image's scoop installs, which configure now requires on `PATH`
(`find_program(NUGET_PATH ... REQUIRED)`); `D3D12Core.dll` is staged from there, and the `_deps`
match covers the older layout. The `RESTORE_PACKAGES` dependency-drop patch still matches nothing
(upstream writes `add_dependencies(${ORTGENAI_COMPILE_TARGET} RESTORE_PACKAGES)`), so
`Microsoft.Direct3D.DXC` is restored too, from nuget.org now that the ORT-Nightly `nuget.config` is
gone. Hash-pinning these restores is an open follow-up.

#### OpenCV 5.x

Global SIMD flags: `/clang:-march=x86-64-v3` (amd64 only; empty on arm64 by design; CON265). CUDA
auto-detected. Custom `CMAKE_AR` path fix. ONNX Runtime: the chain's on every lane, through a
nested-header shim with `HAVE_ONNXRUNTIME` pre-set, so there is no configure-time download, and
G-API's ONNX DirectML EP is compiled in. `Get-OpencvOrtConfigureFinding` gates both after configure
([`onnxruntime-single-source.md` § OpenCV on Windows](onnxruntime-single-source.md#opencv-on-windows-the-shim-the-hook-and-the-gate)).

The chain's FFmpeg (`OPENCV_LINK_CHAIN_FFMPEG=1`): OpenCV runs `find_package(PkgConfig)` only on
UNIX, so on Windows its videoio pkg-config route never fires and it downloads its own prebuilt
FFmpeg. `patches/opencv/pkgconfig-shim.cmake`, injected through `CMAKE_PROJECT_INCLUDE`, runs that
probe. It works only together with `-DOPENCV_FFMPEG_SKIP_DOWNLOAD=ON`,
`-DOPENCV_FFMPEG_ENABLE_LIBAVDEVICE=ON`; OpenCV 5.1.0 reads FFmpeg 9's
`avcodec_get_supported_config()` itself (opencv#30513), so no source patch is needed.
`SKIP_DOWNLOAD` alone leaves `FFMPEG: NO`. Verify with CMake's own `pkg_check_modules`, not a shell
`pkg-config`, which can say yes while OpenCV still configures without FFmpeg.

#### LiteRT (pin: `LITERT_VERSION`)

GPU delegate enabled (Vulkan + OpenCL backends). XNNPACK enabled. CUDA paths exposed for external
delegate. Also builds the TFLite **C-API** shared lib `tensorflowlite_c` (target injected into the
main build, `WINDOWS_EXPORT_ALL_SYMBOLS` + `/EXPORT:TfLiteXNNPackDelegate*`) that gst-plugins-bad's
tflite plugin links.

#### LiteRT-LM (pin: `LITERT_LM_VERSION`)

On-device LLM inference, built by `Build-LitertLmBazel.ps1` → `litert_lm_main.exe`, through the
smoke-RUN gate.

- **Bazel**: the pinned `LITERT_LM_BAZEL_WINDOWS_VERSION`, which must equal the clone's
  `.bazelversion`, plus Temurin JDK. `bazel build //runtime/engine:litert_lm_main --config=windows`
  runs on Bazel's own clang-cl toolchain, the recipe of § The ai-edge-litert wheel. An aquery gate
  after the build throws on any action that is not clang-cl, lld-link or llvm-lib.
- `OPENVINO_NATIVE_DIR` names an empty dir, so LiteRT-LM's WORKSPACE no longer downloads the
  unhashed 744 MB OpenVINO nightly, which `litert_lm_main` never uses.
- Since 0.20 the exe links ML Drift's WebGPU accelerator and sampler, built from source on every
  lane. LiteRT's Dawn source download is pinned by `LITERT_LM_DAWN_SOURCE_SHA256`
  ([windows-rocm.md § LiteRT-LM GPU backend](windows-rocm.md#litert-lm-gpu-backend)).
- `--output_user_root=C:\bzl-user` keeps bazel's install base out of the profile, so the cleanup
  removes it with the rest.
- Probe LM2: 5244 actions in 539 s, all 3829 compile, link and archive actions on LLVM
  tools, `--help` OK.
- Bazel is the only path Google CI-tests, so it survives version bumps. Its actions are cached on
  the host's dufs, as the wheel's are (§ The ai-edge-litert wheel).
- The old CMake export-bridge path (`Build-LitertLmFromSource.ps1`, 5 condition-gated
  self-retiring patches for v0.14's never-functional OSS CMake export, § Source Patch Policy #7) is
  a **frozen fallback**.

#### The ai-edge-litert wheel

PyPI has no `ai-edge-litert` wheel or sdist for cp315, so the media-litert stage builds it for the
pinned Python (owner decision): upstream's own target
`//ci/tools/python/wheel:litert_wheel` at `LITERT_VERSION`, by `Build-LitertWheelBazel.ps1` in the
stage's second RUN. That RUN follows the LiteRT/LiteRT-LM one, so a wheel edit never re-runs them.
Its actions are cached on the host's dufs
([`windows-build-resources.md` § Bazel's cache](windows-build-resources.md#bazels-cache)).

- **Compiler.** Bazel 7's built-in clang-cl toolchain from `C:\llvm-patched`
  (`Get-BazelClangClArg`): `BAZEL_LLVM`, `--compiler=clang-cl`,
  `--extra_toolchains=@local_config_cc//:cc-toolchain-x64_windows-clang-cl`, and TF's
  `x64_windows-clang-cl` platform as target, host and execution platform. After the build,
  `Assert-BazelActionCompiler` reads an aquery and throws on any action that is not `clang-cl`,
  `lld-link` or `llvm-lib`. No shipped PE may carry MSVC's Rich header. `--linkopt=/DEBUG:NONE`
  drops the PDBs LiteRT's `.bazelrc` asks for; lld-link honours the last `/DEBUG` (probe P4).
- **Python.** Bazel's hermetic Python is the image's own CPython: a `PC\layout` copy, tarred and
  handed to rules_ml_toolchain through `HERMETIC_PYTHON_URL/SHA256/PREFIX/VERSION`. Its `@pypi`
  closure is numpy, setuptools and wheel, hash-pinned in
  `windows/scripts/patches/litert/requirements_lock_<X>_<Y>.txt` at the `PY_*` pins (probe P5b).
  - At v2.2.0, TF's rules_python ran its own pinned pip (24.3.1), which dies on 3.15's `typing`
    (probe P5). `@pypi__pip` stays overridden with CPython's `ensurepip` wheel, so the pip comes
    from the image too; the driver logs which pip it replaced (26.0.1 at v2.3.0).
  - Since v2.3.0, LiteRT pins rules_python 2.2.0 itself, which takes `base_urls`, while
    rules_ml_toolchain's `HERMETIC_PYTHON_URL` branch still passes `base_url` and fails the
    WORKSPACE. Patch `003` adds a fix for rules_ml_toolchain to LiteRT's own
    `litert_workspace.bzl`.
- **No floating fetch.** `@litert_prebuilts`, upstream's `latest` zip, is overridden with a local
  repo holding only `libLiteRtWebGpuAccelerator.dll`. That DLL is a prebuilt binary from the
  pinned PyPI wheel (`LITERT_WINDOWS_ACCELERATOR_WHEEL_*`, a cp314 wheel: an open exception to the 3.15 pin), checked against
  `LITERT_WINDOWS_WEBGPU_ACCELERATOR_SHA256`. `OPENVINO_NATIVE_DIR` names an empty directory, so
  the unhashed OpenVINO nightly is never downloaded (744 MB, probe P5b). Patch `001` drops the two
  OpenVINO plugins, which the wheel cannot ship. Every other external comes from upstream's
  WORKSPACE with its sha256 (probe P6: 175 repos fetched, none unhashed).
- **Source fixes.** Upstream's post-fetch rewrites for MSVC's STL, which clang-cl shares, run
  throw-on-miss in `Invoke-LitertExternalRewrite`: absl's `std::source_location` off, protobuf's
  java `field_common.h`, `UntypedMessage` held by `unique_ptr`, the protoc objc/rust generators
  dropped, and highwayhash's alignment as a leading `__declspec(align)`. Patch `002` puts
  `backports.strenum` behind `python_version<"3.11"`, where it is imported. snappy takes
  `_bzhi_u32` whenever `_MSC_VER` is set, and clang-cl wants the target feature, so snappy alone
  gets `-mbmi2`; the AVX2 floor already implies BMI2.
- **Measured (probe P12, 32 CPUs):** the production driver on the 3.15 toolchain image.
  The bazel build took 272 s from 5619 actions, all 4522 compile, link and archive actions on LLVM
  tools. The whole RUN took 530 s, and the work tree reached 6.0 GB before the cleanup removed it.
- **Measured at v2.3.0 (probe `probe-litert-230`):** the same driver, with the Pester
  suite running beside it. The bazel build took 390 s from 5655 actions, all 4545 compile, link and
  archive actions on LLVM tools, and the rewrites moved 21 `HH_ALIGNAS` lines. The whole RUN took
  799 s and peaked at 6.2 GB. v2.3.0 brings its own absl 20260526.0 and protobuf 6.31.1 (v2.2.0
  took TF's 20250814.1 and 33.6); every rewrite anchor is still there.
- **Gates.** The wheel must be `ai_edge_litert-<version>-cpXY-cpXY-win_amd64.whl`, hold the four
  `_pywrap_litert_*` extensions, have `pywrap_litert_common.dll` import `pythonXY.dll`, carry the
  pinned accelerator and no OpenVINO vendor dir, and no PE may import an ONNX Runtime. A CPU smoke
  then runs `simple_floor_op.tflite` through the `Interpreter` and `CompiledModel` APIs. Before the
  model runs, pinned `ty` checks `litert-wheel-smoke.py` against the **installed** built wheel,
  NumPy and ml_dtypes in the smoke target. The driver passes only `TY_VERSION` from
  `tool-pins.env` to this RUN. `uvx` prewarms the checker before Bazel work, storing downloads in
  the existing locked cache mount and its tool environment in the disposable build tree. The
  final check is offline and fails on a missing package, checker error or empty success report.
  This gate checks the smoke script's types and import resolution; it
  does not type-check LiteRT's upstream package internals. The Windows harness mutates its exit
  verdict to prove the gate fails closed.
- **Cross.** The arm64 lane leaves the store empty with an ABSENT marker: upstream has no
  windows-arm64 config.

#### TVM (pin: `TVM_REF`)

Auto-detects CUDA/Vulkan. Builds a Python wheel. VsDevCmd environment loaded for MSVC STL headers.

- **LLVM on amd64**: TVM links the llvm-config first on PATH, the toolchain's patched LLVM
  (`C:\llvm-patched`, `AArch64;X86`), so TVM's LLVM `nvptx` target is absent on the nvidia lane
  too; the CUDA source codegen does not need it.
- **The #47 heal** builds a minimal LLVM from the pinned llvm-project source (DIA off, RTTI on, no
  xml2/zlib/zstd, `USE_LLVM=<path>/llvm-config.exe`, SHA from `Get-LlvmSourceSha256` /
  `LLVM_WINDOWS_SRC_SHA256`). It runs in two cases only: when PATH has no llvm-config
  (`-StockLlvm`: `X86;AArch64;NVPTX`, ~6 min sccache-warm), and on the rocm lane's `TVM_ROCM=1`
  spike, whose PATH LLVM lacks AMDGPU (`X86;AArch64;NVPTX;AMDGPU`; built on the rocm
  run, inside a 2:55:07 media-tvm stage, its own share unmeasured;
  [`windows-rocm.md` § IREE and TVM](windows-rocm.md#iree-and-tvm-on-the-rocm-lane)).
- The arm64 cross lane builds runtime-only with no LLVM (#116).

#### FFmpeg (pin: `FFMPEG_VERSION`)

Source build from the pinned release tag (`FFMPEG_VERSION` in `versions.env`; a release TAG, previously tracked `master`).

- `--enable-libonnxruntime` links FFmpeg's DNN filter against the source-built ONNX Runtime, so ONNX
  models can run inside `ffmpeg` filters. DNN filters ship with the backend; there is no separate
  `--enable-dnn` flag.
- **x86asm ENABLED on amd64** (#119): nasm-assembled x86 SIMD via `--x86asmexe`.
  The old unconditional `--disable-x86asm` had no recorded reason. Proven the same evening:
  configure names nasm as the x86 assembler, 154 `X86ASM` objects linked under lld-link.
- The arm64 cross lane keeps `--disable-x86asm` explicitly (an x86-only knob) and assembles its
  NEON kernels through clang's integrated assembler.
- A failed source build **fails the stage** (fail-closed since #68). Only `FFMPEG_ALLOW_PREBUILT=1`
  opts into a BtbN pre-built GPL binary, never on the cross lane; it scrubs the prefix first and
  sets the sentinel `FFMPEG_SOURCE_BUILD=0`.

## Prerequisites

Stevedore (`winget install stevedore` or `choco install stevedore`) provides nerdctl + containerd
for Windows Containers; reboot after installing it. Docker Desktop works too,
with `docker` commands. nerdctl needs the CNI nat conf (`docs/windows-build-lanes.md` § Getting it
going, step 2) and runs from admin shells only; Stevedore's `docker.exe` stays the publish/inspect
tool. Run with `--isolation process` for the host's full CPU count (Hyper-V isolation is capped at
2 CPUs): § Running the Image.

The full native Windows test runner also builds `CrashDump.Native.Tests.ps1`'s
real x64 MSVC fixture. Run it with installed MSVC and a working Visual Studio
CMake generator. A host with only Stevedore may default to NMake, reject the
fixture's `-A x64` and lack `cl.exe`; that local run remains failed. The
Windows x64 CI runner provides the compiler environment.

**Provisioning a FRESH machine?** Follow the ordered checklist in
[Fresh Windows Host Bring-Up](windows-host-setup.md): it sequences everything on this page
(Stevedore install, CNI conf, debug flags, GC policy, Defender exclusions, dufs/sccache, gate
tooling) into one admin/non-admin-marked path with a verify command per step. After the interactive
steps, the scriptable half is one elevated `Install-NewHost.ps1` run.

Install [Stevedore](https://github.com/slonopotamus/stevedore):

```pwsh
# WinGet (recommended)
winget install stevedore

# WinGet — custom install directory (e.g. D: NVMe dev drive)
winget install stevedore --custom="INSTALLDIR=D:\Stevedore"

# or Chocolatey
choco install stevedore
```

With a custom `INSTALLDIR`, substitute `D:\Stevedore\bin\docker.exe` for
`"%ProgramFiles%\Stevedore\bin\docker.exe"` in all commands below.

Reboot after installation: it enables the Windows Containers feature and adds your user to the
`docker-users` group.

**Tool roles on this host.** Stevedore's bundled `docker.exe` publishes, inspects and runs images;
Docker Engine provides NAT networking natively, no CNI plugin needed. The CNI `nat`
**conf** (`C:\Program Files\containerd\cni\conf\0-containerd-nat.conf`; the `nat.exe` binary always
shipped in `...\cni\bin`) is installed on this host
([`windows-build-lanes.md`](windows-build-lanes.md) § Getting it going, step 2, including the
subnet-drift trap), so containerd-side networking works too and `nerdctl` (admin shell) runs the
`bk-*` images. Historical: before the conf, `nerdctl run` failed with `needs CNI plugin "nat"` and
`nerdctl build` had broken DNS.

| Tool | Build | Run |
|------|-------|-----|
| `"D:\Stevedore\bin\docker.exe"` (non-admin) | — (the classic lane, retired) | ✅ Works (NAT + DNS + process isolation) |
| `buildctl` via `windows\Build-Buildkit.ps1` (non-admin) | ✅ preferred lane | n/a |
| `nerdctl` (**admin shell only**) | ✅ Works (verified) — but the chain still uses `buildctl` on purpose, see [`windows-build-lanes.md`](windows-build-lanes.md) § nerdctl lane | ✅ Works — needs the CNI nat **conflist**, see [`windows-build-lanes.md`](windows-build-lanes.md) § nerdctl lane |

## Build Commands

The Windows lane is a separate staged build, `base → [nvidia|rocm] → toolchain → media →
[migraphx → llama] → torch → final`. The bracketed rocm stages run on `-Variant rocm` only; torch
assembles the OrchestrANT app env, `bk-windows-torch`, and final builds FROM it.
`windows/Build-Buildkit.ps1` drives it, through Stevedore's `buildctl` against buildkitd. The
docker-classic driver `windows/build.ps1` is deleted: the one-driver bullet in
[§ The Windows lane as AGENTS.md carried it](windows-sources-and-smoke.md#the-windows-lane-as-agentsmd-carried-it).
`bk-windows-sdk` is either a plain re-tag of `bk-windows-base` (CPU lane, default) or the NVIDIA
GPU stage `Dockerfile.nvidia` (`-Gpu` switch, same as `-Variant nvidia`) for a CUDA-enabled image.
`-Variant rocm` (amd64 only) puts `Dockerfile.rocm` in that sdk slot, under `-rocm` tags that never
overwrite the default ones. Every media feature it enables is gated on
`(Get-GpuEnvironment).HasRocm` ([`windows-rocm.md`](windows-rocm.md)).

**Use the BuildKit/containerd lane**, the only one since the docker-classic driver
`windows/build.ps1` went (§ The Windows lane as AGENTS.md carried it).
`.\windows\Build-Buildkit.ps1 -Gpu` builds the Dockerfiles with **process isolation** (full host
CPUs, no Hyper-V 2-CPU cap, no run+commit) and real per-stage layer caching. One-time host setup +
launch: [`windows-build-lanes.md`](windows-build-lanes.md) § BuildKit/containerd lane.

The driver writes stage and driver logs, its run manifest, phase marker and resource CSV to
the Git-ignored `logs/windows-build-logs/` directory. Python CI reports and coverage go to
`logs/test-results/`; host diagnostics use `logs/build-logs/` or `logs/host/`. See
[`windows-build-resources.md`](windows-build-resources.md) for the resource CSV and summary.
The repository's `windows/scripts/tests/Invoke-Tests.ps1` writes one parent-run result to
`logs/windows-tests/summary-<timestamp>-<pid>.json`, including counts, failed and skipped
suites, the discovery floor, targeted Pester coverage and the exit code. Child suites only
hand tallies to the parent; `-ResultFile` creates its parent directory and fails if it
cannot write the tally, including in a fresh mutation mirror. Coverage XML for the fifteen measured modules also stays under
`logs/windows-tests/`; Windows x64 CI uploads the test and coverage reports. The MSIX,
Slang and wasm-opt module floors are 80%, 65% and 80%, against measured command coverage
of 233/282, 229/342 and 87/108 respectively. The wasm-opt suite now exercises cached
installs, checksum failures, command arguments and retry verdicts. The runner requires
one measured report per target even when another target has a duplicate report. The
WebDAV bootstrap now has a 90% floor against 59/62 measured commands, including its
pinned archive, password redaction and advisory setup failures. MSIX signing has an
80% floor against 90/104 measured commands, including an in-memory signing certificate
and fatal missing-command versus advisory lookup failures.
The container image module resolver has a separate three-case Pester suite and a 100%
floor against 11/11 measured commands; its existing harness suite still checks installer
imports and Dockerfile mounts.
Vulkan validation has an 80% floor against 182/208 measured commands. Its Pester suite
uses short local executables to verify settings staging, child exit status, environment
restoration and redirected-file cleanup; it does not require a GPU or Vulkan SDK.
`Invoke-VulkanValidationRun -GpuAssisted` appends `Get-VulkanGpuAvLayerSetting`
(`gpuav_enable`, `gpuav_safe_mode`) to the staged copy only. GPU-assisted validation then
checks every shader's buffer-device-address and descriptor access for that run. The suite
proves the child sees it with the switch and not without. A source without a final newline
still gets each setting on its own line.
`Resolve-VulkanSdkBin` finds the directory a caller passes as `-LayerPath`. An explicit
`-VulkanSdkBin` wins as given. Next comes `$env:VULKAN_SDK\Bin`, if it holds
`VkLayer_khronos_validation.json`. Then the highest `[version]` under `-SdkRoot` (`C:\VulkanSDK`)
whose `Bin` holds it. Otherwise it throws, naming both places. A new SDK install needs no edit.

Run the driver from the repository root. It parses `linux/scripts/01-core/versions.env`, passes
every version as `--build-arg` (the Dockerfile ARG defaults are only fallbacks), builds the stages
in order and applies the tags:

```pwsh
# CPU lane (default): base -> tag sdk -> toolchain -> media -> torch -> final
.\windows\Build-Buildkit.ps1

# arm64 cross lane (clang-cl x64 host -> windows-arm64; torch is auto-dropped —
# `uv sync` must execute the target interpreter. -Gpu adds the arm64 CUDA/cuDNN
# payload since #176; -Variant rocm is refused):
.\windows\Build-Buildkit.ps1 -TargetArch arm64

# GPU lane: base -> nvidia (CUDA + cuDNN + TensorRT, tagged sdk) -> toolchain -> media -> torch -> final
# TensorRT is downloaded, or taken from windows/downloads/ (see § TensorRT setup (GPU lane) below).
.\windows\Build-Buildkit.ps1 -Gpu            # same as -Variant nvidia

# ROCm variant (amd64 only): base -> rocm (tagged sdk) -> toolchain -> media -> migraphx
# -> llama -> torch -> final, every tag after base with a -rocm infix; see § ROCm layer below.
.\windows\Build-Buildkit.ps1 -Variant rocm
# ...without the three spikes (MIGraphX stage, TVM ROCm, ORT WebGPU EP):
.\windows\Build-Buildkit.ps1 -Variant rocm -NoRocmSpikes
# ...only the app tail, reusing the rocm lane's llama image:
.\windows\Build-Buildkit.ps1 -Variant rocm -Stages torch,final

# Iterate on a single stage (layer cache makes this cheap):
.\windows\Build-Buildkit.ps1 -Gpu -Stages media,final

# One media branch only (the merge is skipped unless all three are asked for):
.\windows\Build-Buildkit.ps1 -Gpu -Stages media -MediaBranches media-tvm

# Deliberate clean rebuild (only when you really need it — this discards ALL layer
# caching and rebuilds everything from scratch, which takes many hours):
.\windows\Build-Buildkit.ps1 -Gpu -NoCache

# OrchestrANT app stage (windows/Dockerfile.torch, mirror of linux/Dockerfile.torch):
# a chain stage between media and final (media -> torch -> final) — it assembles the
# app env at APP_REF on windows-media, and the final image builds FROM it. A new app
# commit therefore rebuilds torch + the cheap final tail only (minutes, network-bound):
.\windows\Build-Buildkit.ps1 -Stages torch,final               # APP_REF (develop) at its current commit
.\windows\Build-Buildkit.ps1 -Stages torch,final -LatestApp    # newest release tag instead
```

- **Where results land.** Stage results go to the CONTAINERD store as
  `docker.io/local/kataglyphis:bk-<stage>` (torch -> `bk-windows-torch`, final -> `bk-winamd64` /
  `bk-winarm64`; the rocm lane adds a `-rocm` infix to every tag after base, e.g.
  `bk-windows-toolchain-rocm`), invisible to `docker`; use `-FinalTar` for a docker-loadable
  tarball.
- **No `-TorchBaseImage` equivalent.** The torch stage's `BASE_IMAGE` is pinned to the local
  `windows-media` tag (the rocm lane's `llama` image on `-Variant rocm`), so `-Stages torch,final`
  needs the local chain images and cannot be pointed at a published one.
- **`pwsh -File` cannot build arrays**: call the script directly, or
  `& .\windows\Build-Buildkit.ps1 -Gpu -Stages @('media','final')`.
- **Layer caching is on by default.** The Dockerfiles are ordered so that editing one build script
  rebuilds only that script's stage and later ones; `-NoCacheStage <label>` bypasses one stage
  without the chain-wide `-NoCache`.
- `-BuildCtl` overrides the buildctl path (default: the Stevedore install locations, then
  `buildctl` on PATH).
- `KEEP_BUILD_ARTIFACTS=1` (e.g. via a temporary `ENV` line in a media Dockerfile) keeps the
  `C:\temp\*-src` build trees for debugging. By default each build script removes its source tree
  after installing, so the trees don't bloat the image layers.

### TensorRT setup (GPU lane)

**The authoritative home of the TensorRT setup procedure and the `current/` rationale** (since
2026-08-24; it previously lived in AGENTS.md § TensorRT Setup, which now keeps the operational rules
and links here). Update THIS section, never a copy.

**The `-Gpu` lane downloads TensorRT itself** (since 2026-11-06, CON230). `Install-Tensorrt.ps1`
fetches `https://developer.nvidia.com/downloads/compute/machine-learning/tensorrt/<x.y.z>/zip/TensorRT-Enterprise-<TENSORRT_VERSION>-Windows-amd64-cuda-<CUDA_VERSION_MAJOR_MINOR>-Release-external.zip`
(`Get-TensorRtZipUrl`), which answered a plain request with the zip, no login.
NVIDIA's web page asks you to accept the TensorRT licence before downloading; the owner reviewed
it, and the image ships only the runtime DLLs it names distributable. Only the image's CUDA line
is tried: a zip for another CUDA major links a cudart the image does not carry. Before 11.x the
script guessed `tensorrt-<ver>.Windows10.x86_64.cuda-<x.y>.zip`, which 404s for 11.x, so every
nvidia image until then shipped without TensorRT while the log read "Continuing WITHOUT TensorRT".

A zip staged in `windows/downloads/` still wins and saves the ~1.9 GB download on a cold
`trt-extract` layer. Staging is optional: a GPU run fetches the zip itself. To stage or bump one:

1. Take the newest release (owner directive: never lower the pin to match a zip,
   [`../AGENTS.md`](../AGENTS.md) § TensorRT Setup).
2. Place the zip in `windows/downloads/` and **delete the superseded one**. The extract step
   version-sorts and takes the highest (a `[version]` cast, so `11.10.0.1` beats `11.2.1.2`; a
   plain string sort gets that backwards), but a stale ~2 GB zip still bloats the `COPY downloads`
   layer.
3. Set `TENSORRT_ZIP_SHA256` in `versions.env` to the new zip's hash
   (`Get-FileHash -Algorithm SHA256 windows\downloads\TensorRT-*.zip`, lowercase), or let
   `bump_versions.py --write-all` hash both arches' zips with the version. It was EMPTY
   until 2026-08-14, so ~2 GB of payload entered the image unverified. The download is graded by
   the same pin, and a stale hash fails the build loudly, by design.
4. The `Dockerfile.nvidia` build auto-detects it. `TENSORRT_VERSION` never derives a **filesystem**
   path (the tree is resolved from disk and normalized to `current`) and is otherwise used for
   drift REPORTING. One exception: `Install-Tensorrt.ps1` builds its download URL out of the pin.

**No TensorRT fails the nvidia lane** (owner). `Install-Tensorrt.ps1` throws when no
zip is staged and the download fails, `Set-TensorrtTree.ps1` throws on an absent root, and the
smoke gate's §7 fails an `-ExpectGpu` image whose `TENSORRT_ROOT` is empty. The graceful skip of
2026-08-05 existed because nothing could fetch the zip; with the download it only hid a missing
TensorRT. `Build-OrtTensorRtEpFromSource.ps1` builds the TensorRT plugin EP against the SDK mount
([windows-cross-builds.md](windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps)).

**The smoke's TensorRT assertions follow the staged state (plugins since 2026-11-08).**
With a tree staged they require the TensorRT plugin under `ORT_TENSORRT_EP_ROOT` and every TensorRT
DLL it delay-loads; without one they require the plugin's absence. Either way no in-tree
`onnxruntime_providers_tensorrt.dll` may remain. The key is `Test-TensorRtTreeStaged`, the same
presence rule `Resolve-TensorRtRoot` applies at build time; under `-ExpectGpu` an empty tree reds
.

**A PRESENT zip fails CLOSED.** `Set-TensorrtTree.ps1` (bind-mounted into the `trt-extract` stage)
renames the extracted `TensorRT-<version>` tree to a stable **`current`** and throws if it carries
no runtime DLLs. Absent zip = supported; half-extracted tree = build failure. `Resolve-TensorRtRoot`
prefers `current` and falls back to the versioned glob for older images.

**Only the runtime DLLs ship (owner).** TensorRT's SLA names "the runtime files .so
and .dll" distributable ([`linux-accelerator-images.md` § Redistribution](linux-accelerator-images.md#redistribution)).
`Copy-TensorrtRuntime.ps1` copies the DLLs the TensorRT EP loads into `C:\tensorrt-runtime\current\bin`:
`nvinfer_<M>.dll`, `nvonnxparser_<M>.dll` and `nvinfer_plugin_<M>.dll` (the plugin delay-loads all
three), and every
`nvinfer_builder_resource*_<M>.dll` (`nvinfer` loads them for an engine build), plus the licence
texts. For 11.4.0.106 that is 11 DLLs, 2.39 GB, the set NVIDIA's own `tensorrt_cu13_libs` win_amd64
wheel carries. The sdk image COPYs only that; headers, `.lib` import libraries, `trtexec`, the lean,
dispatch and version-compatibility runtimes, samples, Python wheels and docs stay in `trt-extract`.
`Build-Buildkit.ps1 -Gpu` tags `trt-extract` as `bk-windows-tensorrt-sdk-nvidia`, and the ORT RUN in
`Dockerfile.media-builder` bind-mounts its `C:\tensorrt` at `C:\tensorrt-sdk` (`TENSORRT_SDK_ROOT`,
read by `Resolve-TensorRtSdkRoot`), so no layer the image inherits holds the SDK. The tag stays in the
local containerd store: only `-PushRef` pushes, and an nvidia `-ExportCacheRef` in the public package
is refused. Without the tag the
mount is an empty dir and the TensorRT plugin stage refuses to build. The
smoke fails every image whose `TENSORRT_ROOT` holds anything but `current\bin\*.dll` and
`current\licenses\` (`Get-TensorRtShipViolation`), and a plugin whose TensorRT DLLs are missing there
(`Get-OrtNvidiaPluginFinding`, `Get-TensorRtEpGap` over its delay imports).

**Why `current` exists: two silent defects, both green for their whole life (fixed 2026-08-14,
backlog #38).** `Dockerfile.nvidia` used to build the runtime PATH as
`$TENSORRT_ROOT\TensorRT-$TENSORRT_VERSION\lib`, wrong twice over:

1. The VERSION came from the pin, so it named a nonexistent directory the moment the pin and the
   staged zip disagreed.
2. The DIRECTORY was `lib\`, but **TensorRT 10+ ships the runtime DLLs in `bin\`; `lib\` holds only
   link-time `.lib` import libraries** (measured: 14 DLLs vs 6 `.lib`). So even a correctly pinned
   image could never load the EP.

Neither failed a build: ORT resolves its BUILD-time root with a glob and compiles the EP fine. Only
the RUNTIME lookup broke, and ORT drops an EP with unreachable DLLs **silently**. PATH now carries
`current\bin` only, where `Copy-TensorrtRuntime.ps1` puts the DLLs of either layout.
**Never derive that PATH from the pin again.** A Machine-PATH write inside a RUN cannot substitute: `Dockerfile.base` sets
`ENV PATH=` and the image config wins.

### ROCm layer (`Dockerfile.rocm`)

`-Variant rocm` (amd64 only) installs AMD's TheRock ROCm for Windows tarball in the **sdk slot**,
like `Dockerfile.nvidia` on the GPU lane (since 2026-09-23). Toolchain and media build on top of it
and turn on ROCm and AMD-GPU features behind `(Get-GpuEnvironment).HasRocm`; the cpu and nvidia
lanes keep their flags and outputs. Every rocm tag after `bk-windows-base` carries a `-rocm` infix,
so a rocm run never overwrites a default image.

The lineage, tags, stages (`migraphx`, `llama`), `-NoRocmSpikes`, the CMake isolation of the ROCm
tree, the smoke checks and what each media component enables: [windows-rocm.md](windows-rocm.md).

### Mandatory GStreamer plugins (the contract)

`libav`, `opencv`, `onnx` and `tflite` are **required** in a shipped image. They were absent from
the published `winamd64` for months and nothing was red: meson's `auto` feature state means *skip
silently when the dependency is missing*, the build logged `[INFO] not available`, and the
healthcheck printed `[PASS]` for plugins that did not exist (it reports `[FAIL]` now).

The set lives in **one** place, `Get-RequiredGstPlugin`
(`windows/scripts/modules/WindowsGstPlugins.Common.psm1`), and is enforced at four points that used
to disagree. It moved out of `WindowsScripts.Shared.psm1` (named here until 2026-08-23) because
Shared sits in the compile closure of all three media branches and this set changes far too often
for that.

| Where | What it does | On failure |
|---|---|---|
| pre-flight, `Build-GstreamerFromSource.ps1` | emits the missing `.pc` files, disables `FFmpeg.wrap`, resolves every required pkg-config module | **throws in seconds** (54 s on its first live run), before a ~1 h configure+compile |
| meson setup | `-Dlibav=enabled`, `-Dgst-plugins-bad:opencv=enabled`, `-Dgst-plugins-bad:onnx=enabled` | configure fails loudly instead of skipping |
| post-install gate | `gst-inspect-1.0 <plugin>` for the whole set | **throws** — proves the plugin loads, not just that it configured |
| smoke test | same set, as assertions | **fails** the suite |

Four unrelated root causes, diagnosed against gstreamer 1.29.2 sources, one mechanism per plugin
(why the single "PKG_CONFIG_PATH" theory never explained it):

- **opencv**: `gst-plugins-bad/gst-libs/gst/opencv/meson.build` resolves
  `dependency('opencv4', '>= 4.0.0')`. OpenCV installs no `.pc` unless `OPENCV_GENERATE_PKGCONFIG`
  is set, and it would be named `opencv5.pc` anyway. Upstream dropped the old `< 4.x` upper bound,
  so OpenCV 5 is version-acceptable; it just needs a file under the name meson looks up. Measured on
  the gate's first live run: the emitter authored `opencv4.pc` with **64** import libs enumerated
  from the actual install.
- **onnx**: `ext/onnx/meson.build` resolves `dependency('libonnxruntime', '>=
  1.16.1')` then calls `subdir_done()`. ORT ships no `.pc` on any platform.
- **libav**: nothing to do with `.pc` files. `subprojects/FFmpeg.wrap` *provides* the four `libav*`
  modules pinned to **FFmpeg 7.1.1**, and `-Dwrap_mode=forcefallback` **forces** meson to use it. So
  pkg-config was never consulted: the build fetched and compiled a second, older FFmpeg instead of
  the `n9.0` it had just built. Even succeeding would have shipped gst-libav linked against a
  different FFmpeg than the image's own `ffmpeg.exe`. The wrap is now moved aside before configure.
  Our own FFmpeg `.pc` files then turned out to carry `Version: ..`, which `pkg-config --exists`
  accepts, so the pre-flight's `-MinimumVersion` floors caught it, not presence (fixed by a VERSION
  file + prefix rewrite).
- **tflite**: consults **no pkg-config at all**. `ext/tflite/meson.build` probes the compiler with
  `cc.find_library('tensorflowlite_c')` (fallback `tensorflow-lite`),
  `cc.has_function('TfLiteInterpreterCreate')` and `cc.has_header('tensorflow/lite/c/c_api.h')`.
  That header path is the **pre-rename TensorFlow** one, while LiteRT v2.x ships the post-rename
  layout: `Build-LitertFromSource.ps1` stages headers under `include\tflite\`, so upstream's probe
  could never find them, `.pc` file or not. A namespace mismatch, not a missing dependency, which is
  why it never looked like the opencv/onnx problem. The pre-flight mirrors the header tree to
  `include\tensorflow\lite\`, resolves the C API library by name (failing with the list of what *is*
  staged if neither candidate exists), and puts the LiteRT include/lib dirs on `INCLUDE`/`LIB` (the
  only mechanism `cc.find_library` and `cc.has_header` consult) as well as into
  `c_args`/`cpp_args` and the link args, so the plugin's own compile and link succeed. Both
  candidate names stay listed in upstream's order because only the FALLBACK
  (`tensorflow-lite`) existed; `Build-LitertFromSource.ps1` injects a real `tensorflowlite_c`
  target since, and asserts its import lib after install.

Both `.pc` files are authored by the **merge** stage, not by the OpenCV/ONNX builds: those are the
two most expensive layers in the chain (~30 and ~75 minutes). Emitting a text file is not worth
invalidating them. The emitter reads the canonical env contract (`OPENCV_ROOT`, `OPENCV_LIB`,
`ONNX_ROOT`, `ONNX_VERSION`) that the merge image already defines, finds the header root rather than
assuming it, and enumerates link names from the actual `lib` directory, so an OpenCV module-list
change cannot rot into a link error.

**`tensorfilter` is not a GStreamer plugin.** It is an NNStreamer element, and this repo does not
build NNStreamer; it appeared in the old probe lists only because the lying healthcheck "found" it.
Requiring it would fail every build forever. Wanting it means adding an NNStreamer source-build
stage.

**`vpx` joined the contract, fourteen entries.** gst-plugins-good reaches libvpx only
through `subprojects/vpx.wrap`'s `[provide]`. Wrap provisioning deletes each git wrap it extracts, so `auto`
skipped the plugin silently. `Install-GstVpxWrap` replaces the wrap with a hash-pinned wrap-file
(`LIBVPX_MESON_COMMIT`, `LIBVPX_MESON_SHA256` in `tool-pins.env`; the bump sweep moves both when
`GSTREAMER_VERSION` moves: [what one call does not move](dependency-pins-and-lockfiles.md#what-one-call-does-not-move)), and
`-Dvpx:default_library=static` answers the port's refusal of a shared build off ELF and Darwin.
`002-libvpx-clangcl-simd-flags.patch` keeps the per-file SIMD flags under clang-cl; without it SSSE3 and SSE4.1 files fail with
`always_inline function ... requires target feature`.

**Media Foundation is enabled in the final image.** Server Core lists `ServerMediaFoundation` as disabled,
not removed, and `gstmediafoundation.dll` imports `MFPlat.dll`, `MF.dll` and `MFReadWrite.dll`. `windows/Dockerfile`
enables it on the amd64 payload, and the smoke gate requires `mfvideosrc` to register. That proves the plugin loads,
not that a container can reach a camera.

### DirectML's wrong MatMul

`MatMul` of a matrix by a 1-D vector returns a wrong result with no error on upstream ONNX Runtime's DirectML
provider: `A[4,3]` times `[1, 10, 100]` gives `[6, 15, 24, 33]`, where the CPU gives `[321, 654, 987, 1320]`.
Seen on an RX 9070 XT and an RTX 2080, so it is not one vendor's driver.

`MatMulShapeMapping` pads the vector to `[n, 1]`, while `CreateTensorDescFromInput` broadcasts from the unpadded
`[n]`. The `n` axis then gets stride 0, so every row reads `B[0]`. `006-dml-matmul-1d-rhs.patch` gives that input
its padded physical shape. This diagnosis comes from the source and the numbers; a patched build has not run yet.

`WindowsOrtDmlCheck.Common.psm1` runs the shape on both providers. `Test-Container.ps1` and `Test-Arm64Bundle.ps1` fail
on a mismatch and report a missing adapter, which proves nothing. A chain's smoke gate has no adapter, so to grade
an image run its smoke with a GPU attached. The check covers this one shape on the adapter present, not every model.

**PROVEN 2026-08-13:** all four mandatory plugins (`libav`, `opencv`, `onnx`, `tflite`) build AND
load in the merge image; the post-install `gst-inspect` gate passes for all of them. `gst-libav`
compiles and loads against the image's own FFmpeg `n9.0` (the wrap is disabled, so it links our
FFmpeg, not upstream's pinned 7.1.1). Getting there took an OpenCV-4→5 header port of the opencv
plugin, a `tensorflowlite_c` C-API lib for tflite, and deploying the CUDA/cuDNN runtime so opencv's
`cudnn64_9.dll` resolves (the merge-stage notes above and the `gstreamer-merge-winfix` build
memory). `-SkipPluginGate` still exists as the escape hatch; an image built with it is not
shippable.

**Six entries since 2026-08-25 (#128):** `webrtc` (gst-plugins-bad) and `nice` (libnice's GStreamer
plugin) joined the contract on both lanes as meson-native entries: the build passes their meson
options as `=enabled`, the gate proves the DLL and (natively) the load. Proven on the arm64 lane on
run 28 after three meson build-only-subproject defects were patched around
(`docs/windows-refactor-backlog.md` #128), and on amd64 the same day (run 7: `gst-inspect` loads
`webrtcbin` and `nicesrc`/`nicesink`, smoke 222/0/0).

**Thirteen entries since 2026-10-05:** WebRTC needs more than `webrtcbin` and `nice`, and
each of these is loaded by element name at run time, so only a load probe sees one missing:

- `dtls`, `srtp`, `sctp`, `rtpmanager` and `openh264`: meson entries, passed as `=enabled`.
- `rswebrtc` (`webrtcsink`/`webrtcsrc`) and `rsrtp` (`rtpgccbwe`): two gst-plugins-rs crates with
  `Detection = 'cargo'`.
- The gate finds each DLL by its exact name, `gst<name>.dll`; the `gst*<name>*.dll` wildcard it used
  before would hand `gstrswebrtc.dll` to the `webrtc` entry.
- The smoke test's section 11 ends with a WebRTC loopback, the one assertion that would have caught
  the two defects below. It passes only a consumer that exits 0. A teardown error fails it too:
  webrtcsrc's signaller lost its end-session message to `stop()` (`send failed because receiver
  is gone`) in 1 run of 30 idle and 5 of 25 under load. `gst-plugins-rs/003-signaller-queue-before-stop.patch`
  fixes that race in the signaller, so the gate no longer excuses it.
- VP8 has its own two checks. A consumer's VP8 session decoded nothing while a plain
  `vp8enc ! vp8dec` passed. `Assert-GstVp8RealtimeRoundTrip` encodes 640x480 with `webrtcsink`'s
  own `vp8enc` and `rtpvp8pay` settings, payloads, decodes, and counts the frames `fakesink` took:
  `vp8dec` drops a stream without a key frame silently, so exit 0 proves nothing. On failure it
  reruns once per setting, each time without it, and prints the counts. A second loopback runs
  with `video-caps=video/x-vp8`. Neither covers the arm64 bundle.

### libffi's type exports

**Symptom.** WebRTC on Windows did nothing: `webrtcbin`'s `create-offer`, `get-stats` and
`create-data-channel` never replied, not even with the `closed` error a bare `webrtcbin` in NULL
state must send. Every GObject signal with arguments or a return value lost its C class handler,
while signals with none still worked. `ffi_prep_cif` in the image's `ffi-7.dll` returned
`FFI_BAD_TYPEDEF`, and the DLL's exported `ffi_type_*` descriptors were all zero:
`ffi_type_sint32 size=0 align=0 type=0`.

**Cause.** The libffi meson port (`LIBFFI_MESON_VERSION` 3.2.9999.4, and .5 alike) defines
`FFI_EXTERN` as a bare `__declspec(dllexport)` when it builds the DLL. Every libffi file that
includes `ffi.h` therefore holds a tentative definition of each of the twelve types; only `types.c`
holds the real, initialized ones. MSVC's `cl` turns tentative definitions into COMMON symbols and
the real definition wins. clang-cl defaults to `-fno-common`, so each file emits a strong zero
definition in `.bss`. The link then has six definitions of every type, and the 60
`duplicate symbol: ffi_type_*` errors were hidden by the `/FORCE:MULTIPLE` this lane added in June
for exactly those duplicates. lld-link kept the first copy, `prep_cif.c.obj`'s zeros. The image's
own build log carried the 60 warnings, the only lld-link diagnostics in the whole x64 build.

**Fix.** `-fcommon` is in the C arguments of both lanes, and in the native file's `c_args` for the
cross lane's build machine, which links its own `ffi-7.dll` as a default target. `/FORCE:MULTIPLE`
is gone, so a duplicate symbol fails the link again. After install, `Assert-LibffiTypeExport`
(`WindowsMeson.Common.psm1`) reads the shipped `ffi-7.dll` statically and fails the build unless
`ffi_type_sint32`, `_pointer` and `_void` are 4/4/10, 8/8/14 and 1/1/0. Being a static read, it is
also the only libffi proof the cross lane has. An upstream-style source patch (an
`FFI_API`/`FFI_EXTERN` split as in libffi 3.3, with `types.c` exporting its own definitions) gives
the same DLL, measured; `-fcommon` won because it is one token and matches what `cl` does.

### DTLS with OpenSSL 4

**Symptom.** With libffi fixed, signalling, the offer, the answer and ICE all completed, then both
peers died at the first DTLS step:
`dtlsconnection ... ssl error: ...:error:0A000126:SSL routines::unexpected eof
while reading:ssl\record\rec_layer_d1.c:254` and `GstDtlsEnc ... Fatal SSL
error`.

**Cause.** gstdtls links OpenSSL 4 (`libssl-4-x64.dll`). OpenSSL 4.0.0's `bread_conv`
(openssl/openssl#29290) treats a 0-byte read from an old-style `BIO_meth_set_read` callback as end
of file. GStreamer 1.29.2's `bio_method_read` returns 0 to mean "no datagram yet". OpenSSL 3.x
surfaced that as a `SSL_ERROR_SYSCALL` the plugin ignores; 4.0 makes it fatal.

**Fix.** Upstream GStreamer commit 17d22abe89 (MR !11897) makes the empty read
`BIO_set_retry_read (bio); return -1;`. It is 277 commits past the 1.29.2 tag, so
`Build-GstreamerFromSource.ps1` carries it through `Edit-SourceFile`. The build fails when the hunk
neither applies nor is already upstream, and logs a retirement note when upstream carries it.
**Retire the patch once `GSTREAMER_VERSION` moves past 1.29.2** to a release that contains the
commit. The OpenSSL DLLs gstdtls imports are staged into `<prefix>\bin` on both lanes. On amd64 they
used to load only when scoop's `openssl\current\bin` happened to be on `PATH`, which the image's
`PATH` does not carry.

### gst-plugins-rs on Windows

`webrtcsink`, `webrtcsrc` and the signalling server live in gst-plugins-rs, not in the meson
monorepo build. Phase `8b` of `Build-GstreamerFromSource.ps1` builds them as the Linux lane does: a
shallow clone of `github.com/GStreamer/gst-plugins-rs` at `gstreamer-$GSTREAMER_VERSION`, then a
plain `cargo build --release --locked -p gst-plugin-webrtc -p gst-plugin-rtp` against the prefix's
own `.pc` files. The cdylibs are the plugin DLLs, so no `cargo-c` is involved.
`Get-GstRustCargoPlan` (`WindowsGstPlugins.Common.psm1`) derives the packages from the contract's
`CargoPackage` fields and, on the cross lane, adds `--target aarch64-pc-windows-msvc`,
`PKG_CONFIG_ALLOW_CROSS=1`, `lld-link` as the target linker and `clang-cl --target=…` for the C
that `ring` compiles.

**cargo takes the cache wrapper again (owner decision 2026-12-09).** On the 2026-10-16 measurement the
wrapper saved no time: 125 s bare (2026-10-14), 131 s warm at 99 % Rust hits (230 of 250), because the
two plugin crates are cdylibs, which sccache cannot cache (57 `crate-type` calls). The owner wants the Rust
builds behind the wrapper alike, so `Get-GstRustCargoPlan` sets `RUSTC_WRAPPER`, `CARGO_INCREMENTAL=0`
and CC and CXX to the real `clang-cl` (`-RustcWrapper`, `-ClangCl`). The trap stays: cc-rs wraps whatever
`CC` names in the wrapper, and phase 3 leaves meson's sccache shim in `CC`, which sccache refuses
(`Compiler not supported: ""`). ring's C compiles now reach `sccache clang-cl` directly, not the shim.

- **Default features**, as on Linux: `janus`, `whip`, `web_server`, `whep`, `pixelstreaming`. TLS
  is rustls with `ring`; no AWS or LiveKit SDK, so no aws-lc and no OpenSSL in the crate graph.
- **`--locked`**, because upstream's `Cargo.lock` pins every crate and the two git dependencies
  (gstreamer-rs on gitlab.freedesktop.org, gtk-rs-core on GitHub) to commits.
- **gstreamer-rs comes from its GitHub mirror.** gitlab.freedesktop.org served the gstreamer-rs
  clone at 10-15 KiB/s. From the host and from the container alike, and cargo was
  still on it when the run was stopped after 20 minutes. `Get-GstRustSourceMirrorConfig` reads the
  lock's `gitlab.freedesktop.org/gstreamer/*` sources and writes a cargo `[source]` replacement onto
  `github.com/GStreamer/<repo>`, the official mirror with the same commits; the script passes it as
  `cargo build --config <file>`. `--locked` still holds, because a replaced source keeps the lock's
  commit, so a mirror that lacks the commit fails the build rather than resolving another one.
  Measured: the whole fetch and build took 3 min 7 s.
- **Network.** The merge RUN already fetches the GStreamer tarball, the wraps and rust-std, and the
  toolchain stage runs `cargo install` from crates.io, so cargo fetches at build time like
  everything else here; nothing is vendored. TLS verification stays on for this clone and for
  cargo: the `GIT_SSL_NO_VERIFY` the script sets for meson's wrap fetches is lifted for the step.
  (The `-Dgst-devtools:dots-viewer=disabled` comment's "fetch fails offline" is not about this RUN's
  network: at 1.29.2 the option is spelled `dots_viewer`.)
- **Layer hygiene.** Phase 10 removes the checkout, the target tree and only the cargo
  `registry`/`git` caches this run created, so nothing is whited out of a lower layer.

### Toolchain pins and the provenance manifest

Everything that **produces or shapes compiled output** is pinned in `versions.env` and asserted at
base-build time by `Test-Toolchain.ps1`:

| Pin | Installs | Why it is pinned |
|---|---|---|
| `LLVM_WINDOWS_VERSION` | scoop `main/llvm` in the base; since #135 the toolchain stage also builds the patched clang/LLVM from the same pinned source into `C:\llvm-patched`, ahead on PATH | clang-cl + lld-link compile the entire media chain, and five patches under `windows/scripts/patches/` are written against a specific clang-cl's diagnostics |
| `NINJA_WINDOWS_VERSION` | scoop `main/ninja` | build-graph executor for every CMake source build |
| `NASM_WINDOWS_VERSION` | scoop `main/nasm` | assembles the x86 SIMD of GStreamer subprojects that ship `.asm` (openh264 — see `Build-GstreamerFromSource.ps1:482`) **and, since #119, FFmpeg's hand-written x86 kernels on the amd64 lane** (`--x86asmexe=<nasm>`; before that day FFmpeg passed an unconditional `--disable-x86asm` and nasm assembled nothing for it) — a bump changes shipped object code in both |
| `CMAKE_VERSION`, `VULKAN_VERSION`, `FLUTTER_VERSION`, `GIT_VERSION` | scoop / installer | pre-existing pins, unchanged |

The LLVM pin landed **2026-08-07** and closed a real hole: the OS base is digest-pinned
(`WINDOWS_BASE_DIGEST`) for reproducibility, and the very next layer then installed whatever
clang-cl scoop served that day. A base rebuild months later would swap the compiler silently, and
the breakage surfaces ~2 h into media-core with no way to reproduce the image that worked. It was
pinned to the version scoop served at the time: a no-op for the next rebuild, a guarantee for every
one after. **Bump deliberately**, then re-run
`windows\scripts\tests\Test-PatchesApplyClean.ps1` against the rebuilt base.

The tools the build only invokes are pinned too. `windows/scripts/host/scoop-pins.json` names
each scoop package, its version key and one SHA256 key per file its manifest downloads.
`Install-ScoopTools.ps1` installs `<app>@<version>`, then hashes what scoop left in its cache
(`<app>#<version>#*`) and fails unless the set equals the pins. The driver forwards every key
from the same file. OpenSSL is pinned through the asset mirror
([below](#the-asset-mirror-on-windows)). NSIS is not in base; the final stage installs
the pinned one. `custom.scoop` moves a version and `bump_versions.py spec_scoop` its SHA256 keys,
each after the manifest's own hash matches the download. sccache is the exception
in a different direction: pinned (for a cache FEATURE, not output) and installed by
`Install-RustToolchain.ps1` from the official released 0.18.0 zip into `CARGO_BIN`; the source
build is retired ([`windows-build-resources.md`](windows-build-resources.md)
§ Persistent compile cache (sccache)). `LLVM_RELEASE` is a SEPARATE pin for the Linux lane; the two
lanes move independently.

One thing still floats by design and cannot be pinned the same way: the **MSVC toolset** inside VS
major 18 (Install-Vs.ps1 uses the `aka.ms/vs/18/release` channel, which refreshes within the major).
That is what the manifest is for, and its `scoopApps` lists every scoop app's
installed version:

```pwsh
# in any image built after 2026-08-07
nerdctl --namespace buildkit run --rm --entrypoint pwsh <image> `
  -NoProfile -Command "Get-Content C:\toolchain-manifest.json"
```

`Complete-Container.ps1` writes `C:\toolchain-manifest.json` in the base tail layer: pinned inputs
as `pin`/`resolved` pairs (so a mismatch is visible, not inferred), the floating ones as resolved
values only, plus the OS base digest and a UTC timestamp. It answers "which compiler built this
49 GB image" from the artifact rather than from `out\windows-build-logs\`, and it turns
classic-vs-BuildKit lane parity into a `diff` of two files. The smoke test asserts it exists and
records a resolved clang-cl (SKIP on older images).

### The asset mirror on Windows

slproweb deletes an OpenSSL installer once its successor ships, so a pin needs a copy we keep.
Owner decision 2026-12-07: pin OpenSSL through the hub's asset mirror
([`linux-cross-builds.md` § The asset mirror](linux-cross-builds.md#the-asset-mirror)).

- The pin: `OPENSSL_WINDOWS_VERSION` and one SHA256 per installer
  (`OPENSSL_WINDOWS_X64_EXE_SHA256`, `OPENSSL_WINDOWS_ARM64_EXE_SHA256`) in `versions.env`.
  `spec_openssl_windows` moves all three from slproweb's published hash list.
- The fetch: `Save-PinnedAsset` (`WindowsInstaller.Common.psm1`) asks
  `<ASSET_MIRROR_URL>/<sha256>/<name>` first, then the LAN preseed, then slproweb. The SHA256 is
  the only gate: a mirrored copy that does not match is dropped.
- The secrets: `Build-Buildkit.ps1` reads `~\.config\kataglyphis\asset-mirror.env`
  (`KATAGLYPHIS_ASSET_MIRROR_FILE` overrides it, `KATAGLYPHIS_ASSET_MIRROR=off` disables it) and
  passes the URL and key as BuildKit secrets. No layer, ENV or history carries them.
- The install: The x64 installer lands in scoop's cache under scoop's own name, and scoop
  installs a copy of the bucket manifest set to the pin. `Install-ScoopTools.ps1` then fails
  unless `openssl version` prints the pinned version. The arm64 one is extracted to
  `C:\opt\openssl-arm64`.
- Filling it: A miss logs `asset-mirror| miss <sha256> <url> file`, the line
  `fill-asset-mirror.sh` reads. After a bump, mirror both installers while slproweb still serves
  them: `linux/host-config/fill-asset-mirror.sh --apply --url <url> --sha <sha256>`.

### Rust toolchain (rustup WITH a default toolchain — never toolchain-less rustup)

Rust is provisioned **exclusively via rustup**: `Install-RustToolchain.ps1` runs
`rustup-init.exe -y --default-toolchain <RUST_VERSION> --profile minimal`, and bakes
`flutter_rust_bridge_codegen` at `FLUTTER_RUST_BRIDGE_VERSION` and `cxxbridge` at
`CXXBRIDGE_CMD_VERSION` alongside, so Flutter+Rust and cxx consumers skip a minutes-long cold
`cargo install` per fresh container. `CXXBRIDGE_CMD_VERSION` must equal the `cxx` OxidANT's
`kataglyphis_cxx_bridge` locks: the generated bridge and the `cxx` runtime are one ABI.

- **rustup is required**, not merely tolerated. Flutter's **Cargokit** (the build glue of
  `flutter_rust_bridge`-style plugins, e.g. `rust_builder/cargokit` in OmniAccelerANT) enumerates
  toolchains/targets via rustup and aborts with *"rustup not found in PATH."* otherwise; a
  scoop-only Rust (the previous setup) failed every Flutter+Rust consumer build at the CMake
  install step.
- **The old "never rustup" rule was broader than its failure mode.** A **toolchain-less** rustup
  (`rustup-init --default-toolchain none`) drops proxy shims (`cargo.exe`, `rustc.exe`, …) into
  `CARGO_BIN` that resolve **no** toolchain and fail with *"rustup could not choose a version of
  cargo … no default is configured"*. A rustup installed **with a default toolchain** resolves
  fine. `Dockerfile.base` points `CARGO_HOME`/`CARGO_BIN` at
  `C:\Users\ContainerAdministrator\.cargo`, ahead of scoop's shim dir on `PATH`, so the proxies
  winning is the *correct* outcome. Keep exactly one Rust provider: no `scoop install main/rust`
  alongside.
- **Pinned to `RUST_VERSION`, as on Linux** (owner decision 2026-10-05, CON60). Until then this lane
  installed `stable` at build time, so Windows and Linux built `oxidant` with different compilers
  after every Windows chain, and the toolchain was named `stable-x86_64-pc-windows-msvc`, which a
  `rustup update` would move silently. The mirror fetches `channel-rust-<RUST_VERSION>.toml`, and
  the toolchain is named `<RUST_VERSION>-x86_64-pc-windows-msvc`. OmniAccelerANT's Cargokit builds
  with whatever rustup resolves since 2026-10-05, so this pin is the app's too.
- `Dockerfile.base` declares `RUST_VERSION` and `FLUTTER_RUST_BRIDGE_VERSION` right above the Rust
  layer. The smoke test asserts both values, the Cargokit probe shape
  (`rustup show active-toolchain`, `rustup which cargo`) and a compile/link/run probe.

## Running the Image

Run with **process isolation** to get the host's full CPU count (Hyper-V isolation, the Windows
default, exposes only 2 logical CPUs). Process isolation is allowed here because the host build
(26200) is ≥ the container base build (`servercore:ltsc2025`, 26100):

```pwsh
& "D:\Stevedore\bin\docker.exe" run --memory 48g -it --rm --isolation process `
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:winamd64
```

Drop `--isolation process` to fall back to Hyper-V isolation (stronger boundary, but capped at 2
CPUs on this host). NAT networking and DNS work in both modes.
