<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# ONNX Runtime has one source: the chain

**Owner rule, 2026-09-23.** Every component that compiles against, links or
loads ONNX Runtime uses the ORT this repository builds from source. Nothing
downloads, restores or installs a second one: no NuGet package, no PyPI wheel,
no release zip, no apt package, no copy bundled inside another project, no
pyke build. There are no exceptions, and a plugin EP counts as ORT.

This page owns the mechanism: which consumers exist, how each one reaches the
chain ORT, which guard proves it, and what each guard cannot see. The rule
itself, as an agent must keep it, is
[`windows-build-invariants.md` § ONNX Runtime has exactly one source](windows-build-invariants.md#onnx-runtime-has-exactly-one-source-the-chain-owner-rule-2026-09-23)
for Windows and [§ The rules on Linux](#the-rules-on-linux) for Linux.

## The rules on Linux

The chain build is the only source of ONNX Runtime. On Linux that is
`/usr/local/lib/onnxruntime-cpu` on every variant, plus `/usr/local/lib/onnxruntime-gpu` on the
GPU variants, and its wheel.

- OpenCV, FFmpeg, gst-plugins-bad's `onnx` plugin and GenAI fail their build unless they resolve
  the chain. Each ends in `ort_assert_chain_only` (`03-media/ort-provenance.sh`, mounted per file,
  never under `core/` or `runtime/`).
- `/opt/opencv5/lib/libonnxruntime*` are links into the chain, never copies. The chain's conf is
  `000-onnxruntime.conf`.
- No apt package may provide ORT, and the soname deny is in code: never map a `libonnxruntime*`
  soname to a distro package.
- The app venv's ORT is the chain wheel byte for byte (`ort-venv-census.py`). A missing chain
  wheel fails the torch stage, with no PyPI fallback.
- The census's ORT fingerprint is a whole NUL-terminated `__FILE__` source path, never the bare
  `onnxruntime/core/` directory. Consumers name that directory as data (OxidANT's loader, FFmpeg's
  configure line) and must stay importers.
- A file that defines `OrtGetApiBase` (ELF dynamic symbol, PE export) is ORT under any name.
- Every EP that has a plugin is the plugin, on both lanes. The nvidia variant's CUDA EP is the ORT
  GPU build with `onnxruntime_BUILD_CUDA_EP_AS_PLUGIN=ON`, under the same module name. The in-tree
  module exports the two plugin entry points too, so only its `GetProvider` bridge tells them
  apart. `assert_onnx_cuda_plugin_ep`, the GPU verify stage and `gpu_cuda_plugin_verdict` read it.
- The nvidia variant's TensorRT EP is NVIDIA's plugin (`37-build-tensorrt-plugin-ep.sh`,
  `/usr/local/lib/onnxruntime-ep-tensorrt`, `ORT_TENSORRT_EP_ROOT`, G2 + census contract).
- amd64's OpenVINO EP is Intel's plugin over the CPU prefix and `/opt/openvino`
  (`38-build-openvino-plugin-ep.sh`, `ORT_OPENVINO_EP_ROOT`, G2 + census contract).
- The ORT CPU verify stage refuses an in-tree `libonnxruntime_providers_openvino.so`.
- The rocm variant's MIGraphX EP is AMD's plugin over the CPU prefix. The rocm variant has no ORT
  GPU build.
- Never pass `--use_tensorrt` or `--use_migraphx` again. Never ship
  `libonnxruntime_providers_tensorrt.so` or `libonnxruntime_providers_migraphx.so`: the media
  verify stage fails the TensorRT one, the runtime smoke both.
- Keep the plugin EP check free of `grep -q`. It closes the pipe on a module with thousands of
  symbols and `pipefail` fails `readelf`
  ([the plugin pages](linux-accelerator-images.md#the-cuda-plugin-ep)).
- Qualcomm's plugin QNN EP (`36-build-qnn-plugin-ep.sh`, arm64) is the chain's build of
  Qualcomm's ORT fork. It is built from the pinned tag tarball with `--ort_home` over the chain
  prefix, and it is a census root, never a downloaded wheel or archive. The ORT CPU build carries
  no in-tree QNN EP ([qnn-linux.md](qnn-linux.md#the-plugin-ep)).
- A package that keeps an ORT module unpatched (AMD's plugin, byte for byte the image's) states
  its launcher's library path to the bundle census:
  `check-ort-provenance.sh --library-path DIR[:DIR...] <bundle>`, entries relative to the bundle.
  Never patch a RUNPATH into the module, exempt the finding or hand the probe a host path
  ([contract](consumer-image-contract.md#prove-your-bundle-ships-the-images-onnx-runtime)).
- A Python bundle carries the chain core that AMD's module names, `capi/libonnxruntime.so.1`, as a
  byte-for-byte copy of the CPU prefix's. Its sha256 is checked against the chain's, so it is no second
  source. It is never a wheel member and never replaces one
  ([python-app-bundles.md](python-app-bundles.md#linux-gpu-bundles)).
- Linux ORT, GenAI and onnxruntime-extensions sources come through `source-fetch.sh` and its
  `source-pins.txt`. Every checkout must match its pinned commit, a moved upstream tag never falls
  back to a fork, and a version bump needs a new pin
  ([source pins](#source-pins-and-fork-fallback)).
- The image census (SHIPPED-TRUTH E) and `verify-critical-fixes.sh` fix11 enforce the single
  source.

## What "the chain ORT" is

| | Windows | Linux |
|---|---|---|
| Built by | `windows/scripts/build/Build-OnnxFromSource.ps1` | `linux/scripts/03-media/build/onnxruntime/` |
| Installed at | `C:\runtime\lib\onnxruntime-source` (`ONNX_ROOT`): `bin\onnxruntime.dll`, `lib\onnxruntime.lib`, flat headers in `include\onnxruntime\` | `/usr/local/lib/onnxruntime-cpu` on every variant, plus `/usr/local/lib/onnxruntime-gpu` on the GPU variants |
| Python wheel | `C:\runtime\wheels` (`PYTHON_WHEELS`) | `/opt/wheels` at build time; the installed flavour is kept in `/opt/onnxruntime-wheels` (`ORT_CHAIN_WHEEL_DIR`). Its `cp3XYt` twin, built natively from the same tree, ships in `/opt/wheels-free-threaded` ([`consumer-image-contract.md` § The free-threaded wheels](consumer-image-contract.md#the-free-threaded-wheels)) |
| Source root compiled into it | `C:\temp\onnx-src` | `/opt/onnxruntime` (`/opt/onnxruntime-android` for Android) |

For a Windows DirectML hardware profile with an **explicit** device ID, run
`python windows/scripts/diagnostics/verify-dxgi-adapter.py --vendor amd --index 0`
(or `--vendor nvidia`, `--vendor intel`) on the device. It checks that the selected `EnumAdapters1`
index is a physical GPU of that vendor. ONNX Runtime 1.31.0 uses that index when
DirectML is registered with an explicit device ID; a preference-selected default
is not proven by this check. Pair it with a model operator profile to prove execution.

The last row is the fingerprint every guard uses. ORT compiles its source paths
into its binaries through `__FILE__`, so the chain's DLL carries
`C:\temp\onnx-src\onnxruntime\core\...` and its `.so` carries
`/opt/onnxruntime/onnxruntime/core/...`. Measured on 2026-09-23: Windows ML's
`C:\Windows\System32\onnxruntime.dll` (1.17) carries `C:\__w\1\s\onnxruntime\...`,
and the PyPI GPU wheel carries `N:\_work\1\s`. Two consequences:

- Moving either source directory, or adding `-ffile-prefix-map` /
  `-fmacro-prefix-map` to the ORT build, breaks every guard and every consumer
  repo at once. They fail closed, but they all fail.
- A version is not provenance. PyPI publishes onnxruntime 1.31.0 for cp314 too,
  without DirectML, so a name-and-version check cannot tell it from the chain
  wheel. The guards compare bytes.

**The census (G1, G6) reads a whole source-file path, not the directory**
(since 2026-09-24). A fingerprint is `onnxruntime/core/` or
`onnxruntime/contrib_ops/`, then a path ending in `.cc`, `.cpp`, `.cxx`, `.c`,
`.h`, `.hpp`, `.inc`, `.cu` or `.cuh`, then a NUL byte. That is the shape
`__FILE__` leaves in a binary. Before, the directory alone counted, and that
failed OmniAccelerANT's Linux lane (run 35928030957, x64 and arm64):

- OxidANT's loader (`ort_runtime.rs`) keeps `/opt/onnxruntime/onnxruntime/core/`
  as a string, because it looks for that fingerprint in the ORT file it loads.
  The Windows build keeps `C:\temp\onnx-src\onnxruntime\core\`.
- rustc stores string literals back to back, with no NUL between them. The
  census read the text before the directory, `...invalid Once state`, as a
  relative build root and called `liboxidant.so` an ORT build without a
  fingerprint: `UNPROVEN`. On Windows the same string would have made
  `oxidant.dll` `STALE`.
- Now such a file is an importer. G6 checks that its `ld.so` lookup lands on
  the chain ORT, a check it used to skip for it.
- G1 had the same fault. FFmpeg compiles its configure line into every library
  and tool, and the chain's line holds
  `-I/usr/local/lib/onnxruntime-cpu/include/onnxruntime/core/session`, so every
  FFmpeg ELF counted as an ORT build with no fingerprint. Now `libavfilter` is
  the `ffmpeg` consumer in the contract, and the rest are not ORT.

Nothing real was lost. Measured on 2026-09-24, old rule against new:

- in a local `:latest-cross` (e8eb8a42, ORT 1.29.0), the chain
  `libonnxruntime.so` keeps all 592 of its fingerprints,
  `libonnxruntime_providers_dnnl.so` 23 of 23, the Android build 545 of 545;
- on a Windows host, a chain `onnxruntime.dll` (a consumer's runner copy, root
  `C:\temp\onnx-src`) keeps 608 of 608, and Windows ML's in-box 1.17 in
  System32 518 of 518.

The PyPI and DirectML wheels and the WebGPU EP were not measured.

**The rule for a consumer:** it may name the chain directory, but it must never
embed a whole ORT source-file path. A file that does is counted as an ORT build
and fails the census as `STALE` or `FOREIGN`, so the mistake fails closed.

**The same shape binds a consumer's test fixtures.** A fake ORT written as
`"$chainSrc OrtGetApiBase"` (a space after the `.cc`) has no fingerprint under
this rule. A chain fixture then no longer ties to the chain root, and a stale
one reads `UNPROVEN` where the test expects `STALE`. End the fake path with a
NUL, `` "$chainSrc`0OrtGetApiBase" ``: that passes the census before and after
the change, so it can land ahead of the pin bump. Three Windows ORT suites
needed it: OmniAccelerANT's `OrtRunner.Tests.ps1` (2 of 6 failed at the fix),
OxidANT's `OrtPayload.Tests.ps1` and AccelerANTgine's `OrtBundle.Tests.ps1`
(one case each).

### An ORT under another name

A fingerprint and a name are not the only way to recognise an ORT. Every ORT
build defines its entry point, `OrtGetApiBase`, and a consumer only imports it,
or looks it up with `dlsym`. So since 2026-09-24 the census also counts a file
that **defines** it as an ORT instance, whatever the file is called:

- Linux (`ort_census_probe.py`, `elf_defines`): the ELF's dynamic symbol table
  holds `OrtGetApiBase` with a section index (not `SHN_UNDEF`). The probe finds
  the symbol through `DT_GNU_HASH`, or `DT_HASH` when there is no GNU table, the
  same lookup `ld.so` makes. Its BIN line ends in `def`.
- Windows (`WindowsOrtProvenance.Common`, through `Get-PeExportNames` in
  `WindowsTargetArch.Common`): the PE's export table names `OrtGetApiBase`, and
  not as a forwarder. A forwarder (`onnxruntime.OrtGetApiBase`) runs
  `onnxruntime.dll`'s code, so it stays an importer and G6 resolves it.

Such a file is then graded by its bytes like any other ORT instance. With no
fingerprint and no chain match it is `UNPROVEN` ("an ORT under another name").
Before, it was an importer, and an `$ORIGIN` RUNPATH next to the chain ORT was
enough for G6 to pass it. OmniAccelerANT's packer gives exactly that RUNPATH to
every ELF that holds `OrtGetApiBase`. The narrower fingerprint of 2026-09-24
had widened the hole a little: an ORT whose paths lost their NUL passed too.

Measured on 2026-09-24 in a local `:latest-cross` (e8eb8a42). The image's chain
ORT was renamed to `libhelper.so`, given an `$ORIGIN` RUNPATH and put beside the
chain ORT, in two forms. In the first, every ORT directory string is overwritten.
In the second, the directories are kept and the NUL after each path is broken.
Both have one byte flipped. The fix branch before this change passed both
(`ORT census PASS`), and now both are `UNPROVEN`.

Nothing real moved. In a whole-image census of that image, no file changed its
verdict, apart from the scratch copies above. On real files:

- the chain `libonnxruntime.so` defines the symbol, found through both hash tables;
- `libAccelerANTgine.so` and `liboxidant.so` do not;
- the 2026-09-17 OmniAccelerANT release bundle still passes.

On Windows, the chain `onnxruntime.dll` and Windows ML's copy both export it,
and `oxidant.dll` and the 80-odd GStreamer and runtime DLLs of a runner do not.

**Not covered:** an ORT that is renamed, stripped of its fingerprints and
rebuilt so it no longer exports `OrtGetApiBase`. That is deliberate evasion,
not an accident this gate exists for. Archive members are still found by name
and by fingerprint only, because nothing loads them from inside the archive.

The Linux build-provenance and GenAI verifiers share the three ONNX Runtime
FetchContent directory names through `ort-provenance.sh`. Build-provenance keeps
its exact `ortlib` directory names and linked-root scans; GenAI keeps its `ortlib-*`
selector and `_deps` pruning. Directory-name sharing does not widen exemptions.

## What was wrong before 2026-09-23

- **Windows OpenCV** downloaded `onnxruntime-win-x64-1.25.1.zip` at configure
  time (`-win-arm64-` on the cross lane), with no pin and no SHA256, and linked
  dnn and G-API against it. The shipped image still looked clean: dnn's install
  glob reads `bin\`, and the zip keeps its DLLs in `lib\`.
- **Windows GenAI** compiled and linked against `Microsoft.ML.OnnxRuntime.DirectML`
  1.24.4, which `ortlib.cmake` restores from the aiinfra ORT-Nightly feed with no
  hash whenever `ORT_HOME` is unset.
- **The rocm venv** carried PyPI's `onnxruntime-ep-webgpu` 0.4.0.
- **The app venv reconcile** uninstalled fixed name lists and missed
  `-webgpu`, `-rocm`, `-qnn`, `-openvino`, `-training` and `-winml`. On Linux a
  missing chain wheel fell back to the app lock's PyPI 1.27.0 without a word.
- **The hub's Windows consumer API** (`WindowsOnnx.Common`) installed NuGet ORT,
  and `WindowsMediaRuntime.Common` staged only NuGet `runtimes\<rid>\native`
  layouts.
- **Linux** held the rule by accident: OpenCV built without ORT when the chain
  was missing; dnn's install copy in `/opt/opencv5/lib` won the `ld.so` lookup;
  an apt soname repair could pull `libonnxruntime1.x` (it did, on 2026-08-27);
  FFmpeg fell back to any vendor `libonnxruntime.pc`.
- **Consumer CI venvs** synced inside our images tested PyPI ORT.
- **Consumer repos**: OxidANT statically linked pyke's ORT 1.28.0; AccelerANTgine's
  CMake searched `C:/onnxruntime`, Program Files, vcpkg, `/usr` and pkg-config;
  OmniAccelerANT could load System32's Windows ML copy.

## Every consumer, and how it reaches the chain ORT

| Consumer | Lane | How it gets the chain ORT | Its own gate, then G2 |
|---|---|---|---|
| OpenCV dnn + G-API | Windows, every lane incl. the arm64 cross | § [OpenCV on Windows](#opencv-on-windows-the-shim-the-hook-and-the-gate) below | `Get-OpencvOrtConfigureFinding` |
| OpenCV | Linux, both passes | `opencv-ort.sh`: every ORT CMake input explicit (`HAVE_ONNXRUNTIME=1`, both `DOWNLOAD_*` off, `ONNXRUNTIME_PREFER_STATIC=OFF`, the CMake packages disabled, the version read from the chain library). A missing chain stops the build. dnn's install copies in `/opt/opencv5/lib` become links to the chain file | `opencv_ort_assert_configure`, `opencv_ort_assert_installed` |
| GenAI | Windows | an `ORT_HOME` shim at `<src>\ort-home` with the chain's headers, import lib and DLL; `FETCHCONTENT_SOURCE_DIR_ORTLIB` and `..._ONNXRUNTIME` point at an empty dir, so any fallback fails configure | `Get-GenaiOrtConfigureFinding`; `Get-GenaiOrtTreeFinding` reaches G2 through `-Finding` |
| GenAI | Linux | `60-build-genai.sh --ort_home <chain>` | `linux/scripts/03-media/verify-genai-ort.sh` in the genai verify RUN |
| FFmpeg | Windows | the chain headers in `compat\onnx`, the chain import lib | G2 reads `config.mak` and `config.log` |
| FFmpeg | Linux | the chain's `-L` goes ahead of every other `--extra-ldflags`; a missing chain, or a probe that cannot link it, stops the build | `ffmpeg_ort_link_findings` reads `ffbuild/config.mak` the way `ld` resolves it |
| GStreamer `onnx` plugin | Windows (merge stage) | the merged `ONNX_ROOT` | G2 reads `build.ninja`, `intro-dependencies.json` and the meson log |
| GStreamer `onnx` plugin | Linux | the chain `.pc` | `gst_onnx_ort_findings` reads `build.ninja` |
| AMD GPU plugin EP (`migraphx-ep.dll`) | Windows rocm spike | built against the image's ORT | G2 in phase 5 |
| Qualcomm plugin QNN EP (`libonnxruntime_providers_qnn.so`) | Linux arm64 | `36-build-qnn-plugin-ep.sh`: Qualcomm's ORT fork built with `--ort_home` over the chain prefix, no ORT core of its own | a chain root in the census, not a G2 consumer ([why](#a-plugin-ep-built-from-an-ort-fork-is-a-chain-root)) |
| Qualcomm plugin QNN EP (`onnxruntime_providers_qnn.dll`) | Windows amd64 and arm64 | `Build-OrtQnnEpFromSource.ps1`: the same fork with `-Donnxruntime_ORT_HOME` over the chain's DLLs and import libs, no ORT core of its own (`Get-OrtQnnEpForeignCore`) | a chain root (`C:\temp\ort-qnn-ep-src`) and a chain reference dir (`Get-OrtPluginEpDir`) in the census ([windows-cross-builds.md](windows-cross-builds.md#the-qnn-plugin-ep)) |
| CUDA plugin EP (`onnxruntime_providers_cuda.dll`) | Windows nvidia | built in the chain ORT itself (`onnxruntime_BUILD_CUDA_EP_AS_PLUGIN`), beside `onnxruntime.dll` | part of the chain prefix; `Assert-OrtCudaPluginEp` refuses a provider-bridge build ([windows-cross-builds.md](windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps)) |
| TensorRT plugin EP (`onnxruntime_ep_tensorrt.dll`) | Windows nvidia, amd64 | `Build-OrtTensorRtEpFromSource.ps1`: an `ORT_HOME` shim of the chain's headers and import lib, every FetchContent a pinned seed, offline | G2 over its tree, `CMakeCache.txt`, `build.ninja` and the configure log, its own `onnxruntime_ep_*` binaries and C# package exempt as a consumer's; census entry `tensorrt-ep` |
| AMD GPU plugin EP (`libmigraphx-ep.so`) | Linux rocm variant | `35-build-migraphx-plugin-ep.sh`: an imported `onnxruntime::onnxruntime` over the chain's CPU library (the rocm variant has no ORT GPU build), every FetchContent seeded from a pinned archive, offline | G2 over the work tree, `CMakeCache.txt`, `build.ninja` and the configure log; census entry `amdgpu-ep` |
| CUDA plugin EP (`libonnxruntime_providers_cuda.so`) | Linux nvidia variant | the ORT GPU build itself, with `onnxruntime_BUILD_CUDA_EP_AS_PLUGIN=ON`: chain bytes under the in-tree module's name, told apart by its exports | `assert_onnx_cuda_plugin_ep` after the build, the GPU verify stage, `gpu_cuda_plugin_verdict` in the runtime smoke |
| TensorRT plugin EP (`libonnxruntime_ep_tensorrt.so`) | Linux nvidia variant with TensorRT | `37-build-tensorrt-plugin-ep.sh`: `ORT_HOME` over the chain GPU prefix, four git dependencies seeded from pinned release archives | G2 (`tensorrt-ep`, both chain prefixes), the census contract row `tensorrt-ep`, `gpu_tensorrt_plugin_verdict` |
| WebGPU EP | Windows rocm spike | the static plugin, linked into the chain `onnxruntime.dll` | configure and wheel gates in `Build-OnnxFromSource.ps1` ([`windows-rocm.md` § ONNX Runtime WebGPU EP](windows-rocm.md#onnx-runtime-webgpu-ep-rocm-lane-spike)) |
| App venv (OrchestrANT) | both | purge every ORT distribution the census names, force-install the chain wheels, then the census check | `ort-venv-census.py` |
| Consumer CI venvs | both, inside our images | `uv_reconcile_chain_ort` / `Sync-UvChainOnnxRuntime` | census check plus an import proof ([`python-ci.md` § Trap 3](python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi)) |
| Rust `ort` / `ort-sys` built in our images | both | G3: the image ENV names the chain ORT | Test-Container § 19, contract row `ort-crate-env` |
| `WindowsOnnx.Common`, `WindowsMediaRuntime.Common` (AccelerANTgine's lane) | Windows | `Get-OnnxChainLayout`; NuGet ORT is refused | `WindowsOnnx.Common.Tests.ps1`, `WindowsMediaRuntime.Common.Tests.ps1` |
| apt and `ld.so` | Linux | the soname deny is in code; `000-onnxruntime.conf` sorts ahead of `000-opencv.conf` | `ort-runtime-gate.sh`, in `validate-media-runtime.sh` and `configure-runtime.sh` |

**FFmpeg on Linux stops; it never builds without ORT.** `ffmpeg_probe_libonnxruntime`
exits when the chain is missing or its synthesized-`.pc` probe cannot compile and
link it; before 2026-09-23 it skipped the backend. The probe runs after
`_ffmpeg_cross_args`, with the compiler and cross search directories FFmpeg's
configure gets, and the ORT stage leaves what it reads on every arch by the same
code: the flat `include/onnxruntime_c_api.h` (`copy_onnx_headers_to_output`) and
the `lib/libonnxruntime.so` link (`ensure_onnxruntime_symlink`). So it fails only
where FFmpeg's own `require libonnxruntime` would. The skip would stop the build
anyway, one step later: `ffmpeg_ort_link_findings` requires
`CONFIG_LIBONNXRUNTIME=yes`.

### OpenCV on Windows: the shim, the hook and the gate

Line numbers below are at the 5.1.0 tag. OpenCV 5 has two defects on every Windows lane:

- `modules/dnn/CMakeLists.txt:136` tests `HAVE_ONNXRUNTIME`, which `FindONNX`
  never sets. dnn then downloaded its own ORT, FORCE-rewrote `ONNXRT_ROOT_DIR`
  (`:274`) and re-ran FindONNX (`:282`). Evidence from the 5.0.0 build:
  `out/build-logs/rebuild-push-amd64-20260922-034439.log` lines 307666, 308144
  and 308502.
- G-API's `dml_ep.cpp` compiled to a stub that throws. `FindONNX.cmake:93` looks
  for `include/onnxruntime/core/providers/dml/`, but ORT (1.30 and 1.31 alike) installs
  `dml_provider_factory.h` flat into `include/onnxruntime/`.

`Build-OpencvFromSource.ps1` fixes both without a source patch:

- **The shim.** `New-OpencvOrtNestedInclude` rebuilds ORT's source-tree header
  layout at `C:\temp\opencv-src\ort-nested`. It throws when the chain lacks
  `onnxruntime_cxx_api.h` or `dml_provider_factory.h`.
- **The arguments**, the same on every lane (`Get-OpencvOrtCmakeArgs`): the shim
  as `ONNXRT_ROOT_DIR`, the chain's `lib` as `CMAKE_LIBRARY_PATH`,
  `-DHAVE_ONNXRUNTIME=ON`, the chain version, and
  `CMAKE_DISABLE_FIND_PACKAGE_onnxruntime` / `_ONNXRuntime`. The config packages
  stay off because the chain's `onnxruntimeConfig.cmake` names the DLL as its
  link library.
- **The hook.** `windows/scripts/patches/opencv/cmake-hooks/POST_CREATE_MODULE_LIBRARY_opencv_gapi.cmake`
  is loaded by OpenCV itself through `OPENCV_CMAKE_HOOKS_DIR`. It gives
  `opencv_gapi` `/DELAYLOAD` for `dxcore.dll`, `d3d12.dll`, `dxgi.dll` and
  `DirectML.dll`, the set ORT delay-loads. Without it `cv2` would fail to load
  wherever `dxcore.dll` is missing (Windows Server 2019). Only hook files may live
  in that directory: OpenCV registers every `*.cmake` in it.
- **The gate.** `Get-OpencvOrtConfigureFinding` reads the configure log,
  `CMakeCache.txt` and `build.ninja`. It stops the stage on a download line, a
  summary other than `ONNX Runtime: YES (ver <chain>)`, a cache entry naming
  `3rdparty/onnxruntime`, a `dml_ep.cpp` compile without `HAVE_ONNX_DML`, any
  `HAVE_ONNX_COREML` define, or a gapi link without the four `/DELAYLOAD`s.

What changes in the shipped bytes on every lane: `opencv_dnn500.dll` and
`opencv_gapi500.dll` compile against the chain's headers (1.31 since 2026-10-13) and need an
`onnxruntime.dll` of that version or later. `dml_ep.cpp` is compiled with
`HAVE_ONNX_DML` instead of the stub that throws; no DirectML session has run
yet. On the arm64 cross lane `opencv_gapi500.dll` is the first
PE that imports `dxcore.dll`. servercore:ltsc2025 carries it (measured
2026-09-23 at the image's own OS build), so the merge stage's import walk
resolves it. A future base without it fails that walk; the fix is a measured
`-ClientOsPattern` entry, never dropping the delay-load.

## The guards

Linux G6 can model a caller-declared launcher search path with
`--ld-library-path /lib` inside the scanned root, without rewriting an image-identical
plugin. Default tree lookup remains strict; the census does not verify the launcher
or establish actual loading. See the [consumer command](cross-build-verification.md#e-ort-single-source).

The six guards come in two orthogonal halves plus reach. **G1** judges the
shipped bytes and **G2** judges the build inputs. Neither is enough alone: G1
would pass the pre-2026-09-23 Windows OpenCV image, and G2 cannot see a
consumer nobody registered. The STAMP verdict joins them: every consumer G1 finds in an image
must carry a stamp G2 wrote against this image's chain ORT.

| Guard | What it proves | Where | What it does NOT cover |
|---|---|---|---|
| G1 ORT census | every ORT binary in the image is the chain's, byte for byte, and every importer resolves to it | Windows: `WindowsOrtProvenance.Common.psm1`, Test-Container § 25. Linux: `check-ort-provenance.sh` + `ort_census_probe.py`, smoke SHIPPED-TRUTH E ([`cross-build-verification.md` § E](cross-build-verification.md#e-ort-single-source)) | header-only provenance; files the image user cannot read; which file a `dlopen` by absolute path picks |
| G2 build gate + stamp | no foreign ORT in a consumer's tree, fetch caches, build records or logs; a pass writes the stamp | Windows: `Assert-ChainOrtOnly` in `WindowsOrtProvenance.Build.psm1`. Linux: `ort_assert_chain_only` in `linux/scripts/03-media/ort-provenance.sh` | an ORT under a non-ORT file name; what loads at run time; pip's pre-23.3 HTTP cache; on Linux the bytes in uv's cache, which is graded by where uv fetched a wheel ([§ The fetch caches G2 grades](#the-fetch-caches-g2-grades)) |
| G3 fetch-proof crate env | an `ort-sys` build in our images links the chain ORT and cannot download pyke's | `windows/Dockerfile`, `linux/Dockerfile.package`; asserted by Test-Container § 19 and the `ort-crate-env` contract row | Rust builds outside our images; a consumer that overrides the env |
| G4 static denylist | no script, Dockerfile or workflow re-arms a download, a NuGet/PyPI/apt ORT, a `download-binaries` crate or a re-arming env value; nothing deletes or patches an in-box ORT under `C:\Windows`; the G1/G2/G3 wiring stays in place | `fix11_ort_single_source_2026_09` in `linux/scripts/verify-critical-fixes.sh` (preflight slug `critical-fixes`) | an upstream bump that fetches by itself (G2/G1 catch it); names built at run time; a verb and an ORT token on different lines; `docker run -e`; a `Cargo.toml` outside this repo |
| G5 documented invariant | the next agent knows the rule | [`windows-build-invariants.md`](windows-build-invariants.md#onnx-runtime-has-exactly-one-source-the-chain-owner-rule-2026-09-23), `AGENTS.md`, this page | nothing mechanical, except that fix11 greps the invariant heading |
| G6 consumer bundle census | a shipped app carries the chain ORT of the image it was built in, and every importer finds it | `Test-OrtProvenanceTree -Root <dir>` (Windows), `check-ort-provenance.sh [--library-path DIR[:DIR...]] <dir>` (Linux) | which copy a bare host really loads beyond the modelled loader order; whether the launcher really hands the loader a `--library-path` the caller states ([when to pass it](consumer-image-contract.md#prove-your-bundle-ships-the-images-onnx-runtime)) |

G2 runs at the end of every consumer build, after the consumer's own gate and
before its tree is removed:

| Lane | Call sites | Stamp |
|---|---|---|
| Windows | `Build-OpencvFromSource.ps1`, `Build-OnnxGenaiFromSource.ps1`, `Build-FfmpegFromSource.ps1`, `Build-GstreamerFromSource.ps1`, `Build-OrtAmdgpuEpFromSource.ps1` | `C:\runtime\share\ort-provenance\<consumer>.json` |
| Linux | `build-opencv.sh` (both passes), `build-ffmpeg.sh`, `build-gstreamer-monorepo.sh`, `verify-genai-ort.sh`, `35-build-migraphx-plugin-ep.sh` | `<prefix>/ort-provenance/<consumer>.json` under `/opt/opencv5`, `/opt/ffmpeg`, `/opt/gstreamer`, `/usr/local/lib/onnxruntime-genai`, `/usr/local/lib/onnxruntime-ep-amdgpu` |

A stamp names the sha256 of the chain core library it was gated against. A
failing rerun deletes the old stamp first. G1 arms its STAMP verdict once the G2
code is present, and an image built before G2 therefore fails STAMP until its
consumer stages are rebuilt.

**The chain wheel manifest follows the wheel (Linux).** The runtime image never
holds the chain wheel, so `03-media/runtime/collect-artifacts.sh` hashes its
native members into `<prefix>/ort-provenance.sha256` for G1. The same RUN then
runs `repair-wheels.sh`, which on a cross build strips and repacks every wheel
(and natively may let auditwheel rewrite one), and the venvs install those
bytes. So `repair-wheels.sh` proves every manifest row against `/opt/wheels`
before it rewrites anything (`ort_manifest_rows check`) and re-points each row
at the rewritten wheel of the same name, platform tag aside, afterwards
(`follow`). A wheel under the chain wheel's name with other bytes, or a second
wheel of that name, platform tag aside, before or after the rewrite, stops the
media stage: the retag would rename such a twin onto the chain wheel. A wheel
the manifest never listed never enters it. The `cp3XYt` twins have their own manifest,
`<prefix>/ort-provenance-free-threaded.sha256`, which `repair-wheels.sh --free-threaded` proves and
follows against `/opt/wheels-free-threaded` the same way. G1 reads both, and accepts a chain member
of an ORT twin in that store.

**Placement is a cache rule.** Both G2 files import or source nothing, and each
is mounted per file into exactly its consumer RUNs: `C:\bkmnt\ortmods\` on
Windows, `/opt/scripts/03-media/ort-provenance.sh` on Linux. They stay out of
the census module, out of `buildmods`, `migraphxmods`, `WindowsSourceBuild.Common`
and `Build-MediaCoreAll.ps1`, and out of `03-media/core/` and `03-media/runtime/`,
which whole images copy. Otherwise one edit would re-key five compile RUNs.
fix11 enforces the mounts.

### How G4 runs: one judging pass

fix11 reads its scan set once into a corpus (`<path>:<line>:<text>`, comment lines
dropped). The `fix11_ort_*` checks do not grep it; they QUEUE rules, and
`_f11_judge` answers every rule in one awk pass, a verdict per rule in queue order:

| Helper | Rule | FAIL names |
|---|---|---|
| `_f11_deny <what> <re> [re2 re3 not path-in path-out]` | no live line matches | the first five lines |
| `_f11_require <path> <re> <want> <what> [not]` | `N` (exactly) or `N+` (at least) lines of one file match; a `^`-path is a path ERE | the count |
| `_f11_pair <what> <re> <re-b>` | every file with a line matching `<re>` also has one matching `<re-b>` | the files |
| `_f11_count <key> <path> <re>` | no verdict: the count lands in `_F11_N[<key>]` for a bash check that runs after the pass | — |

Until 2026-09-24 each rule was its own awk run over the corpus, about 50 per gate
run. `test-critical-fixes.sh` runs fix11 once per knocked-out row, so the suite went
from 4.4 s to 45-59 s on the CI runner, and the 68 mutation entries that re-run it
pushed the preflight job past its 45-minute timeout.

**Why one pass is written the way it is.** gawk (the runner's `awk`) caches a
dynamic regex per call site and recompiles it whenever the site sees a different
one. So the judge loops rules outside and lines inside: each rule's regexes are
compiled once. `_f11_env_writes` had one `match()` site shared by seven regexes,
recompiled seven times per line: 22 s of the runner's 32 s real-tree run. Each
form now has its own site, and lines naming no ort-sys variable are skipped first.
Measured 2026-09-24 in the CI-parity container, real tree: gawk 10.1 s → 0.7 s,
mawk 1.4 s → 0.4 s.

**A pass that dies is a FAIL.** If the judge returns fewer verdicts than rules,
fix11 fails (`the judging pass broke`); otherwise a broken awk would pass every
rule it was handed.

### The fetch caches G2 grades

Every G2 call also grades the fetch caches of the machine it runs on:
`Get-OrtGateDefaultCache` on Windows, `ort_gate_default_caches` on Linux. Each
root is read at its tool's override variable, else at the tool's default.

| Cache | Windows | Linux | What fails |
|---|---|---|---|
| pyke's ORT download (`ort.pyke.io`) | under `%LOCALAPPDATA%` | under `$XDG_CACHE_HOME`, else `~/.cache` | any file |
| pip (`PIP_CACHE_DIR`) | yes | yes | an HTTP body that is a wheel with a top-level `onnxruntime/` package; a body or directory it cannot read; an ORT-named file |
| uv (`UV_CACHE_DIR`) | yes | yes | Windows: an ORT file whose bytes are not the chain's. Linux: an ORT wheel uv fetched over HTTP |
| NuGet (`NUGET_PACKAGES`) | yes | yes | an ORT-named file or archive, a `microsoft.ml.onnxruntime*` directory (GenAI's and a plugin EP's `Microsoft.ML.OnnxRuntime.EP.*` are not ORT) |
| cargo's registry and git (`CARGO_HOME`) | no | yes | the same |
| FFmpeg's SDK cache (`FFMPEG_SDK_CACHE`) | no | yes | the same |

**Linux grades uv by source, not by bytes.** There uv and pip are BuildKit
cache mounts that outlive every build, so uv's cache holds the unpacked chain
wheels of earlier builds, whose bytes are not this build's. uv records a local
wheel (`/opt/wheels`, a `--find-links` directory) with a `.rev` entry and one it
downloaded with `.http`, under `wheels-v*/<bucket>/<package>/`; only the `.http`
kind can be foreign. A PyPI ORT that any earlier build downloaded into one of
these mounts fails every later G2 call until a RUN with the same mount removes it
(`uv cache clean onnxruntime`, or the pip body the finding names). That is
fail-closed on purpose.

Not graded: ccache and sccache (object files, no ORT names) and apt's archive,
which the apt-plan and dpkg gates own. `test-ort-provenance-build.sh` fails when
any other cache mount of a Linux G2 RUN is missing from the default list. GenAI's
G2 runs in its own RUN after the build RUN, so that RUN mounts the build RUN's uv
and pip caches under the same ids; the same test fails when one is missing.

**The venv census.** `linux/scripts/03-media/runtime/ort-venv-census.py` is the
one classifier for Python environments, on both lanes. It treats as ORT every
distribution named `onnxruntime` or `onnxruntime-*` and every owner of the
`onnxruntime`, `onnxruntime_genai` or `onnxruntime_extensions` package, never a
fixed list. `--check --store DIR` requires each of them to match the store wheel
of the same name and version file by file, `onnxruntime` to have exactly one
owner, and the import to resolve to it. The Windows torch Dockerfile stages the
same script beside `Build-TorchApp.ps1`; the driver reads its source and feeds
it to the venv interpreter. `TorchApp.OrtCensus.Tests.ps1` pins that handoff.

**The app `uv sync` installs no ORT.** On Windows every `onnxruntime` or
`onnxruntime-*` name in `uv.lock` goes to `--no-install-package`, and a locked
runtime or GenAI flavour with no chain wheel of its family stops the stage.
Linux skips `onnxruntime` and `onnxruntime-genai` when a chain wheel covers them.

## The in-box ONNX Runtime (Windows ML)

Windows 11 ships an ORT with the OS. This client host carries Windows ML's
`C:\Windows\System32\onnxruntime.dll` 1.17, a `SysWOW64` twin, and copies under
Edge WebView and the Windows App Runtime. The images carry none. A one-`RUN`
probe over `bk-windows-base` on 2026-09-23 (servercore:ltsc2025 at the
`WINDOWS_BASE_DIGEST` pin, OS build 26100.33438) found no `onnxruntime*`,
`Windows.AI.MachineLearning*.dll`, `Microsoft.AI.MachineLearning*.dll` or
`DirectML*.dll` anywhere on `C:\`, the VS Build Tools included. The only name
hits were vcpkg's port records `C:\vcpkg\versions\o-\onnxruntime*.json`, which
are not binaries.

Smoke § 25 asserts this on every amd64 lane, because the standard `LoadLibrary`
search puts System32 ahead of PATH: an in-box copy would take every importer
that reaches the chain ORT through PATH. The `INBOX` verdict fails on any ORT
instance under the Windows directory, and on Windows ML's API DLL, which carries
the ORT ABI under another name. No `$ortCensusExemption` entry can waive an
in-box path. The cross lane skips the assertion: the image's Windows directory
is not the device's, and G6 already assumes a client System32 copy.

If a base bump brings one, keep the previous `WINDOWS_BASE_DIGEST` in
`versions.env`. Do not exempt it, and never delete or patch files under
`C:\Windows` in a layer; fix11 refuses a script line doing so to an ORT or
Windows ML file. Staging the chain DLL beside each exe does not clear the
census today. Image mode searches
only an importer's own directory before System32, so a plugin still resolves to
the in-box copy (`UNRESOLVED`). A chain copy outside the prefix and the wheel
store is `ELSEWHERE`. The in-box file keeps its bytes verdict (`FOREIGN` for a
Windows ML build), which no exemption can waive. Admitting such a base is a
deliberate census change on three fronts: exe-directory chain copies as a
byte-checked allowed home, image mode modelling the host exes' directories, and
a decision on the in-box bytes verdict.

## Adding a new ORT consumer

1. **Build it against the chain.** Headers and import library come from
   `ONNX_ROOT` or the chain prefix. Close every fetch branch its build system has:
   a pre-set cache variable, an `ORT_HOME`, a `FETCHCONTENT_SOURCE_DIR_*` pointed at
   an empty directory, disabled CMake package lookups.
2. **Give it its own gate** when its build system has a known fetch branch, as
   OpenCV and GenAI do. Throw on any finding.
3. **Call G2 once**, after the build and before the tree is removed. Pass at
   least one log and every build record; a call without a log is a finding.
4. **Mount the G2 file per file** into that one RUN. Never widen a shared
   closure for it.
5. **Register it** in `Get-OrtConsumerContract` (Windows) or
   `ort_census_contract` (Linux), with its stamp path. Anything carrying the ORT
   ABI outside the contract is UNREGISTERED.
6. **Add its row to `F11_GATE_CALLS`** in `verify-critical-fixes.sh`. Renaming a
   gate function later means editing that table in the same change.
7. **Python:** its wheel goes into the chain store, and the census must pass.
   Never a PyPI ORT, never a prebuilt plugin-EP wheel.
8. **Run-time loading:** resolve the chain file by absolute path. A bare-name
   load on Windows reaches System32's Windows ML copy first.
   **Windows packaging:** stage the chain files beside the exe with
   `Copy-ChainOrtBeside` and prove what ships with `New-OrtProvenPayload` or
   `Assert-ChainOrtTree` ([the shared glue](#the-shared-windows-glue)), never
   by copying ORT by hand.
9. **Licences:** a `docs/deps/deps.json` row for anything it ships beside the
   chain ORT.
10. **Mutation-test it**: a suite that goes red when its check is removed, and a
    `docs/scripts/mutations.json` entry on Linux.

### A plugin EP built from an ORT fork is a chain root

Qualcomm's QNN plugin ([qnn-linux.md](qnn-linux.md#the-plugin-ep)) is not a consumer of the chain
ORT in the sense above: its source IS an ONNX Runtime fork, its build fetches microsoft/onnxruntime's
source for internal headers (`ort_core`), and its output carries an ORT name,
`libonnxruntime_providers_qnn.so`. G2 over that work tree would report the fork's own files and the
`ort_core` archive as foreign ORT, and the census would call the module an ORT the chain did not
build. Both would be right by the letter and wrong in substance: the chain built it, from a pinned
tarball, with the chain's library as its only ORT binary input (`--ort_home` over the chain prefix;
the build fails if it produces a `libonnxruntime.so` of its own) and the fork's own `ort_core`
headers at compile time, which is how a plugin EP is meant to be built.

So the rule for such a plugin is the rule for the ORT build itself, not the consumer checklist:
pinned source (`ORT_QNN_EP_VERSION`, `ORT_QNN_EP_SOURCE_SHA256`), upstream's `deps.txt` hashes for
its dependencies, its output root listed in `_ORT_CENSUS_REFS` (`check-ort-provenance.sh`; on Windows `Get-OrtPluginEpDir`,
with the fork tree in `Get-OrtChainSourceRoot`) so the census reads it as chain bytes, and no wheel, archive or PyPI package of it anywhere. A module that
needs an `libonnxruntime*` the chain prefix does not hold fails its build (`qnnep_verify_library`).
The AMD plugin is different: it is a small consumer of ORT's C API with a non-ORT name, so it takes
the consumer route (G2 + contract). NVIDIA's TensorRT plugin takes the same route under an ORT-looking
name: `libonnxruntime_ep_tensorrt.so` and its C# package `Microsoft.ML.OnnxRuntime.EP.TensorRT` are
consumers, which `_ortg_component_name` and the census's `INSTANCE` pattern (`_providers_` only) both
know. Intel's OpenVINO plugin is a consumer too. Its name has the `_providers_` shape, so both
guards read a provider name that ends `_plugin` as a consumer; the first in-image build failed its own G2 before that
([failure-modes](windows-gpu-ml-failures.md#a-plugin-module-with-both-exports-fails-its-export-check)).

## The shared Windows glue

`windows/scripts/modules/WindowsOrtPayload.Common.psm1`, a consumer-side module
(no image stage loads it). OxidANT, OmniAccelerANT and AccelerANTgine each carried
it under their own names until 2026-09-25.

- `Copy-ChainOrtBeside -OnnxRoot <root> -Destination <dir>` replaces every
  ORT-family DLL at the top of the directory with the chain install's: the core,
  the provider bridge and `DirectML.dll`. `-All` copies every DLL of the chain's
  `lib\` and `bin\` instead, EP sidecars included (QNN's backends, WebGPU's DXC).
  The DNNL provider ships whenever the chain has it, `-All` or not. Its `dnnl.dll`
  comes too. So do oneDNN's two texts, in `licenses\onednn`. A gap fails first.
  The install is `Get-OnnxChainLayout`'s, so an unset `ONNX_ROOT`, a NuGet tree
  and another arch's `onnxruntime.dll` all throw before anything is copied.
  `-RequiredProvider onnxruntime_providers_cuda.dll` adds that chain provider
  without copying unrelated SDK DLLs. An invalid name or missing provider fails
  before changing the destination. This stages the provider only; the CUDA
  runtime and GPU execution still need a separate host proof.
- `Copy-ChainGenAiBeside -OnnxRoot <root> -OnnxGenAiRoot <genai> -Destination <dir>`
  copies the chain's `onnxruntime-genai.dll` there; llguidance is linked into it. It runs
  after `Copy-ChainOrtBeside`, which removes GenAI as an ORT-family DLL, and refuses a
  destination without `onnxruntime.dll`. `Get-OrtPayloadFinding` admits the copy when
  `ONNX_GENAI_ROOT` names the same install. `-Provider cuda` adds `onnxruntime-genai-cuda.dll`
  and `-Provider dml` adds the `D3D12Core.dll` GenAI loads from its own directory. A GenAI
  without the one asked for throws. On Linux, `ort-package-proof.sh` skips
  `libonnxruntime-genai-*.so`, the GPU flavour, as it skips GenAI's own library.
- `Copy-OrtWheelLicenses -ProviderDll <paths>` additionally checks each selected
  provider's exact bytes in the same uniquely matched wheel as the core before copying
  notices. A missing, duplicate, empty or different provider fails the match. This is
  a staging check; completed packages still need their own binary-byte verification.
  `-DirectMlDll <path>` also requires the selected `DirectML.dll` to match that wheel.
- `Assert-ChainOrtTree -Root <tree>` is G6 over the tree, plus three checks G6
  does not make, in `-OrtDirectory`, where the exe loads ORT from:
  `onnxruntime.dll` missing there (MISSING), an ORT-family name the chain has not
  got (STRAY), and a `DirectML.dll` with other bytes than the chain's (CHANGED).
  The chain is ORT's prefix plus, when `ONNX_GENAI_ROOT` names it, the chain
  GenAI install, whose `onnxruntime-genai.dll` the media runtime stages beside ORT.
  `-WaiveUnresolved` is for a Python package whose `__init__` registers that
  directory with `os.add_dll_directory`. G6 models an exe's loader, not that
  call, so only its UNRESOLVED verdicts are waived.
- `New-OrtProvenPayload -ExePath <exe> -Destination <dir>` copies the exe, the
  DLLs beside it and each `-IncludeDirectory` tree (a GStreamer plugin tree) into
  a fresh directory and proves it there. A package that ships from that
  directory ships the bytes proved. An exe that loads no ORT, directly or through
  a DLL it ships, must carry none (UNEXPECTED).

What stays in each consumer is its layout: OmniAccelerANT's runner stamp, which a
host re-proves at launch, and AccelerANTgine's install tree and Python package.

## The ORT thread rule

A detector's session takes the **usable CPUs but one, at least 1 and at most 8**, for its intra-op
pool. A config value, a command-line flag or an environment variable still wins. The pool leaves
one CPU free because a pool that fills the mask loses its tail latency to whatever else needs a CPU.

The **usable CPUs** are `max(1, floor(min(affinity, quota)))`:

- `affinity` is the count of CPUs in the process's affinity mask, not the machine's. ORT's own
  default ignores the mask (CON218, CON240).
- `quota` is the smallest cgroup v2 `cpu.max` quota, divided by its period, on the path from the
  process's own cgroup up to the root. The kernel enforces every quota on that path, so a limited
  parent limits an unlimited child.
- A quota of `max` or a missing `cpu.max` sets no limit.

[`shared/contracts/usable-cpus.json`](../shared/contracts/usable-cpus.json) holds the cases, and
`test-usable-cpus.sh` replays them through a reference rule. Each binding replays the same file:
`genai-model-threads.py` in the hub (`usable_cpus`), `shared/native/usable_cpus.hpp` for C++
(`test-usable-cpus-native.sh`), and the consumers below at their next pin.

| Consumer | Where | Since |
| --- | --- | --- |
| OrchestrANT | `orchestrant/yolo/providers.py` `shipped_intra_op_threads` | before 2026-11 |
| AccelerANTgine | `shipped_ort_threads()` for `SessionConfig` and `YoloConfig`, intra- and inter-op alike (owner decision 2026-11-15; Sequential mode ignores inter-op) | 6e35dad |
| OxidANT | `kataglyphis_core::config::family_threads` when `KATAGLYPHIS_ORT_THREADS` is unset; `0` keeps ORT's own (owner decision 2026-11-15; Pi 5: ORT's default 237-247 ms, 3 threads 234-242 ms) | 75d0155 |

Measured: one Ryzen host pinned to 8 CPUs, two-cats p50, Python 24.1 ms with the rule against
51.3 ms at ORT's default (2026-11-12 baselines). A Pi 5 with 4 CPUs in the CI image, AccelerANTgine's
demo, p50 over two runs (2026-11-15): 3 threads 227-229 ms, 4 threads 235-252 ms, ORT's default
237-250 ms, 7 threads 520-542 ms.

A **language model beside a detector** is another case: OrchestrANT's `yolo-monitor --describe`
decodes on one thread unless `--describe-threads` says otherwise (owner decision 2026-11-14). On the
Pi 5 the detector took 238 ms alone, 1157 ms beside a seven-thread description and 570 ms beside a
one-thread one, and SmolLM2-135M decoded faster on one thread (104 against 34 tokens per second).

### The text thread rule

A **GenAI decoder** takes **half the detector's pool, at least 1 and at most 4** intra-op threads when
nothing sets a count, and a model whose `genai_config.json` names its own keeps it (CON218, owner decision
2026-11-17). Decoding is memory-bound: on a Pi 5 with all 4 CPUs, beside AccelerANTgine's DEIM detector
(417 ms alone, two runs), SmolLM2-135M on 1, 2, 3 and 4 threads made the detector take 568-600, 714-747,
778-781 and 689-698 ms, and a 200-token reply alone took 2.7, 3.1-3.4, 3.2-3.3 and 3.3-3.4 s. The
detector's rule (three on a Pi 5) would have slowed both. Where a detector runs beside it, the consumer
sets one thread.

| Consumer | Where |
| --- | --- |
| AccelerANTgine | `text_intra_op_threads()` through `OgaConfigOverlay` in `TextGenerator::initialize` |
| OxidANT | `kataglyphis_core::config::text_threads` in `GenaiGenerator` without a count; ObservANT's `llm_threads` 1 |
| OrchestrANT | `text_threads()` in `GenaiEngine` without `threads`; `yolo-monitor --describe` keeps 1 |

## The consumer repositories

These changes sit in the consumers' working trees. Their gitlinks move only
after each repo commits and pushes, and each repo's own `AGENTS.md` and
`CHANGELOG.md` carry the detail.

- **OxidANT.** Every `onnxruntime*` feature is `ort/load-dynamic` + `api-24`,
  declared on the workspace dependency, and `download-binaries` is gone.
  `kataglyphis_inference::ort_runtime::ensure_ort_loaded()` loads an absolute
  path only, from `ORT_DYLIB_PATH`, the exe directory, `ONNX_ROOT\bin` /
  `ORT_LIB_LOCATION` or the image prefix, and refuses a file without the chain
  source-root fingerprint. `scripts/linux/check-ort-chain-only.sh` gates
  `Cargo.lock` and the resolved feature graph in its Linux lane. The Windows zip,
  MSIX and MSI ship the chain `onnxruntime.dll`, `onnxruntime_providers_shared.dll`
  and `DirectML.dll`, staged from `ONNX_ROOT\bin`; each package's payload passes
  G6 first, and counts as loading ORT when its exe or any DLL it ships does.
- **AccelerANTgine.** `cmake/SystemLibDependencies.cmake` REQUIREs ORT from one
  prefix with `NO_DEFAULT_PATH`, and stops with FATAL_ERROR unless the runtime
  library carries the chain fingerprint. Its own Windows lane stages through the
  hub's `Copy-MediaRuntimeBundle`, which is chain-only once its hub pin moves, and
  runs G6 over each staged `bin\` and over the release install tree its
  NSIS/WiX/ZIP installers pack, into which the CMake file installs the proven
  `onnxruntime.dll`; its Python package ships the chain layout only, G6-proved.
- **OmniAccelerANT.** `Build-Windows.ps1` stages the chain ORT beside the runner
  exe on every build, after the `C:\runtime\bin` glob, which no longer copies ORT,
  and stamps the runner's G6 pass. `Start-Windows.ps1` re-runs G6 on the host
  against that stamped copy, refuses an unstamped, foreign or stray runner and an
  `ORT_DYLIB_PATH` of other bytes, and no longer puts `C:\onnxruntime\lib` on PATH.
  The runner's own chain copy therefore always wins over System32's.
  `runner\Release`, the MSIX copy, is rebuilt from a proven preset on every build
  and re-proved before `msix:create`. The Linux bundle takes `libonnxruntime*`
  from a fingerprinted chain directory only, and `check-bundle-closure.sh` runs
  G6 over it whenever a file is ORT-named or names the ORT ABI. The cat-stream
  pi-bundle is G6-proved in the image run that assembles it.
- **OrchestrANT** drops its Python 3.13 test legs (owner decision 2026-09-23):
  the chain wheels are cp314 and the images carry CPython 3.14 only. The hub's
  python-ci defaults (`PY_VERSIONS`, `COVERAGE_VERSION`) moved to 3.14 with it.

Two couplings to keep in mind:

- The consumers' packaging proof is this repo's G6, so it follows a move of
  `C:\temp\onnx-src` or `/opt/onnxruntime` (`Get-OrtChainSourceRoot`,
  `ort_census_chain_roots`). Literal copies of the fingerprint remain in their
  source pickers: AccelerANTgine's CMake, OmniAccelerANT's
  `rust_builder/linux/CMakeLists.txt` and `bundle-runtime.sh`, and OxidANT's
  `ort_runtime.rs`.
- Both images bake `ORT_DYLIB_PATH` (G3). Inside an image, OxidANT treats it as
  the only candidate, so an app's own staged copy is not the one loaded there,
  and a GPU consumer must point it at `onnxruntime-gpu`.

## Not proven by a build yet

- The TensorRT plugin EP on the arm64 nvidia (SBSA) lane: `37-build-tensorrt-plugin-ep.sh` takes the CUDA cross
  target's TensorRT root and nvcc defines (`trtep_enter_cross_env`, `trtep_cross_args`), but no arm64 nvidia media
  chain has run since the move (2026-11-08); the amd64 build is proved in the nvidia android image.

One lane has reached part of it: on 2026-09-25 the Windows rocm lane's AMDGPU
EP stage ran G2 and hit the third red below, on the EP's own intermediate `.tar`
(fixed the same day, [`windows-rocm.md`](windows-rocm.md)). For every other lane
the first run is still the real test. The likeliest first reds, all fail-closed:

- GenAI and OpenCV's G-API DirectML EP compiling against the 1.31 headers under
  clang-cl for the first time.
- A distro package in the Linux media closure that depends on `libonnxruntime1.x`
  (Ubuntu's `gstreamer1.0-plugins-bad` does).
- A G2 false positive on a real record path; the finding names the record and
  the path.
- A PyPI ORT that an earlier build left in a Linux uv or pip cache mount, now
  that G2 grades those mounts.

## Source pins and fork fallback

Since about 2026-11-17, `github.com/microsoft/onnxruntime`, `onnxruntime-genai` and
`onnxruntime-extensions` answered 404 without an announcement. The latest check found them
answering 200 again; the fallback stays. The Linux Media and Android
builds therefore fetch every ORT-family source through
`03-media/build/onnxruntime/build/lib/source-fetch.sh`, which reads one row per source from
`source-pins.txt` beside it: name, tag, full commit and fallback repositories.

- **The commit is the identity.** Each checkout must sit at the pinned commit, whichever
  repository served it. A Git commit hash covers the whole tree, so a fork that returns that
  commit returns Microsoft's bytes.
- **Microsoft first, our mirror second, forks last.** The upstream tag is tried three times.
  Only when it cannot be fetched at all does the helper fetch the pinned commit by hash from
  each fallback in order and recreate the tag name locally. An upstream tag that resolves to
  another commit is fatal and never falls back.
- **A version bump needs a new pin.** A tag in `versions.env` that differs from its pin fails
  before any fetch. Take the new commit from a trusted record (Software Heritage's snapshot of
  `https://github.com/microsoft/onnxruntime`, or the restored upstream), never from a fork.
- **GenAI's extensions dependency is pinned too.** GenAI's own `cmake/deps.txt` must name the
  pinned `onnxruntime-extensions` commit. `20-fetch.sh` fetches it beside the GenAI tree and
  `60-build-genai.sh` points `FETCHCONTENT_SOURCE_DIR_ONNXRUNTIME_EXTENSIONS` at it.
- **The QNN plugin's `ort_core` takes the same path.** The fork's `deps.txt` downloads ORT
  1.29.0 as a GitHub archive. `36-build-qnn-plugin-ep.sh` fetches `ORT_QNN_EP_CORE_COMMIT` from
  Microsoft, then from the `onnxruntime` row's fallbacks, and checks `VERSION_NUMBER`. It
  archives the commit as a local `refs/tags/v<ver>.zip` and points the `ort_core` row and its
  `URL_HASH` (SHA256) at it, so FetchContent still applies the fork's `ort_core` patches. A
  `FETCHCONTENT_SOURCE_DIR` would skip them. The Windows lane does the same
  (`Build-OrtQnnEpFromSource.ps1`).
- **Why not `versions.env`.** `Dockerfile.base` mounts `versions.env`, so a pin there re-keys
  the whole chain. The pins stay beside the Media scripts until the next full rebuild moves
  them (owner decision 2026-11-23). The ORT and GenAI rows are derived: `sync_versions.py
  --write` copies their tag and commit from `versions.env` (`ONNXRUNTIME_VERSION`,
  `ONNXRUNTIME_WINDOWS_SOURCE_COMMIT` and the GenAI pair), and `--check` fails on a row that
  differs. A held commit therefore holds the Linux row too. The first fallback of each row is
  copied from `tool-pins.env` the same way.

The 2026-11-23 pins were taken from Software Heritage's 2026-11-14 snapshot, before the
outage: ORT `v1.31.1` = `6af1a932…`, GenAI `v0.19.0` = `d01b2441…`, and the extensions commit
GenAI's `deps.txt` names. The Windows lane checks the same commits
(`Invoke-OrtSourceClone`) and falls back in the same order: our mirror, then `ROCm/onnxruntime`
or `CodeLinaro/onnxruntime-genai` and `-extensions`. The fixture suites prove selection and verification with
local repositories, not that a remote keeps the commit.

### Our mirrors

`tool-pins.env` names them: `ONNXRUNTIME_MIRROR_REPO`, `ONNXRUNTIME_GENAI_MIRROR_REPO` and
`ONNXRUNTIME_EXTENSIONS_MIRROR_REPO`. `sync_versions.py --write` puts each in front of its
row's forks in `source-pins.txt`. The Windows driver passes them to the stages that clone, and
`Test-PatchesApplyClean.ps1` reads the ORT one. A stage solved without its key fails.

The owner creates three repositories. They are public (owner decision), so CI clones without a token:

| Repository | Mirror of |
|---|---|
| `Kataglyphis/onnxruntime` | `microsoft/onnxruntime` |
| `Kataglyphis/onnxruntime-genai` | `microsoft/onnxruntime-genai` |
| `Kataglyphis/onnxruntime-extensions` | `microsoft/onnxruntime-extensions` |

Create each with `git clone --mirror <source>` and `git push --mirror` into the empty repository,
from upstream or, while upstream is gone, from a fork that holds the pinned commit. Keep them
synced the same way: a scheduled job that runs `git fetch --prune` in the mirror clone and
`git push --mirror`. Before a bump, check that the mirror has the new tag at the pinned commit:
`git ls-remote <mirror> refs/tags/<tag>`. A mirror never decides the
commit: the pin comes from upstream or Software Heritage.

The ORT mirror did not carry tag `v1.29.0` at the latest check. While upstream is down, the QNN
plugin's `ort_core` commit comes from ROCm or intel.

## Failure messages

| You see | Where | Meaning |
|---|---|---|
| `ORT gate (<consumer>): N finding(s), the build reached an ONNX Runtime other than the chain's` | Windows, end of a consumer build | G2; each `FAIL:` line above it names a file, record path or log line |
| `ORT-GATE FAIL (<consumer>): ...`, then `ORT-GATE FAILED` | Linux, end of a consumer build | G2, same rules |
| `uv's cache holds an ONNX Runtime wheel downloaded over HTTP`, `pip's HTTP cache holds an ONNX Runtime wheel` | Linux, G2 | a PyPI ORT in a cache mount, left by this build or an earlier one: [§ The fetch caches G2 grades](#the-fetch-caches-g2-grades) |
| `ERROR: ORT wheel manifest ...: no wheel in /opt/wheels holds these bytes any more` | Linux media runtime RUN, `repair-wheels.sh` | a wheel under the chain wheel's name replaced it after `collect-artifacts.sh` hashed it |
| `ERROR: ORT wheel manifest ...: other wheels share its name, platform tag aside` | the same | a second wheel of the chain wheel's name, version and ABI is in `/opt/wheels`; the retag or auditwheel would write it over the chain wheel |
| `ERROR: ORT wheel manifest ...: not exactly one rewritten wheel of that name carries it` | the same | after the strip and retag two wheels share the chain wheel's name, or its member is gone |
| `no build record names the chain ONNX Runtime` | either lane, G2 | the consumer built without ORT at all |
| `ORT census: STAMP ...` | smoke | the consumer's layer predates G2, or ran against another ORT build: rebuild that stage |
| `FOREIGN`, `STALE`, `UNPROVEN`, `ELSEWHERE`, `UNRESOLVED`, `UNREGISTERED`, `DIST`, `NONE` | smoke § 25 / SHIPPED-TRUTH E | G1 verdicts, defined in [`cross-build-verification.md` § E](cross-build-verification.md#e-ort-single-source) |
| `UNRESOLVED /lib/libmigraphx-ep.so -- no libonnxruntime.so.1 on its ld.so search path` | Linux, G6 over a package | the plugin module has no run path and must not get one; the census was not told the launcher's library path: [`consumer-image-contract.md`](consumer-image-contract.md#prove-your-bundle-ships-the-images-onnx-runtime) |
| `INBOX` | smoke § 25, `ORT in-box` (Windows amd64) | the base image now ships an ORT in its Windows directory: [§ The in-box ONNX Runtime](#the-in-box-onnx-runtime-windows-ml) |
| `ORT-CENSUS FAIL ...` | torch stage | [`failure-modes.md`](linux-cross-failures.md#the-torch-stage-fails-with-ort-census-fail) |
| `uv.lock pins ... has no chain wheel of that family` | Windows torch stage, before `uv sync` | the store lacks that flavour's chain wheel: a media-stage problem |
| `ERROR: chain ORT: ...` | a consumer's `uv sync` | [`python-ci.md` § Trap 3](python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi) |
| `FAIL fix11: ...` | preflight `critical-fixes` | G4 found a re-armed download or a lost wiring row |
| `<id> is an ONNX Runtime package and is refused` | `Install-OptionalNuGetPackage` | the NuGet facility is chain-only |

## WebGPU static-plugin proof covers every linker product

Pinned ORT v1.31.1 links its internal session/provider libraries, including the
linked-in WebGPU provider, into the Python extension as well as the native core
([the pinned Python target](https://github.com/microsoft/onnxruntime/blob/v1.31.1/cmake/onnxruntime_python.cmake)).
A hash or successful load of `libonnxruntime.so` alone therefore cannot establish
the mode of the Python GIL or free-threaded extension. Bind configured mode to the
actual native core and each Python extension, then prove factory registration
through the environment that owns that product. Provider advertisement alone is
not adapter availability or inference. Linux configured gates are implemented;
the corresponding runtime/product proofs remain open under CON233.

Native build prefixes now preserve `ort-webgpu-build.json` with separate native,
GIL and FT product hashes taken against each phase's checked configuration.
The FT receipt refuses changed GIL products or another source/mode. Wheel repair
now retains those original hashes and adds checked `wheel_delivery` mappings to
final Python hashes. A successful precheck binds source/mode, manifest and
wheelhouse; follow requires unchanged allocated code/data and normalized dynamic
symbol identity against the real loader mappings. Foreign code, changed symbol
names and section-only copies fail. Typed dynamic metadata changes remain outside
this fingerprint's loader-safety scope; the census and runtime checks remain
required. These source/fixture proofs do not complete actual factory registration
or the image matrix. A receipt's presence alone is no runtime PASS.
The Python runtime gate now checks the imported extension against one complete
delivery, then unregisters the factory and requires the exact ORT missing-library
negative control in its isolated process. Disabled mode requires absence twice;
FT checks require its own extension and keep the GIL disabled throughout. The
GIL image smoke and installed FT store call the same preserved gate. Stub-binding
regressions do not prove real ORT registration or replace the pending native-core
and image-matrix proofs. The native runtime phase now checks every selected
prefix's exact core and invokes its target-native C API executable. That probe
rejects the legacy compiled WebGPU provider, requires the CPU baseline, creates
the owning environment and checks registration plus the exact missing-key
negative control. The producer compiles it with the core's configured compiler,
flags and absolute header through shared cache/CMake helpers. API, build,
installation and resource-cleanup failures remain fatal. Executable fake-ABI
fixtures and an official-header compile do not prove actual target ORT factories.


Pinned Python `get_available_providers()` also enumerates environment devices
([the pinned binding](https://github.com/microsoft/onnxruntime/blob/v1.31.1/onnxruntime/python/onnxruntime_pybind_module.cc)).
It cannot distinguish a missing static factory from a registered factory with no
usable adapter. Its unregistration API initializes `GetEnv()` without requiring
that enumeration. Both legacy internal WebGPU and the static plugin register the
same name; unregistration alone still needs the configured product binding above.

## Build, plugin and WebGPU invariants

Rules for the ORT build, its plugin execution providers and its WebGPU and WASM products. Each item is one rule.

- ORT tree scans retain archive candidates. Record scans stay shallow and preserve component-name exclusions.
- The plugin QNN EP stage checks the module, both exports and the HTP backend beside it on arm64. The CPU prefix refuses an in-tree QNN provider.
- Native plugin appends keep external-device reuse explicit. Validate module and owned-path bindings first, retain raw enumeration failures and never claim an external registration as owned.
- Native module fallback compares the queried file-status type and preserves errors for dangling bundle links. Exact consumer mirrors keep their conservative filesystem guards.
- Native external-registration mutation controls compile and link each variant before requiring an assertion or independent count failure. Crashes, malformed reports and tool failures never count as semantic evidence.
- The GPU prefix refuses an in-tree TensorRT provider and requires the CUDA module's plugin exports. The TensorRT plugin stage runs on nvidia images with TensorRT.
- Native and C++ WASM WebGPU select `--use_webgpu static_plugin`. Retain native external Dawn and Emscripten's integrated Dawn.
- Check the configured flags on CPU, NVIDIA, free-threaded, Asyncify and JSPI builds. Explicit opt-outs prove OFF.
- Record both WASM products before their configured trees change. Reuse the shared pool only after its source, mode, direct recipe and every artifact hash pass.
- Both WASM factory receipts require the real linked C export, exact unregister/negative controls, raw Node success and unchanged module/loader/recipe bytes. Initialization or Dawn instance creation is insufficient.
- Instrumented WASM products carry the Hub probe's original MIT notice as a hash-bound sidecar. Keep the companion identical to the root LICENSE and refuse foreign or linked destinations.
- Media chains forward ORT_WEB_REQUIRED=1 and require fresh Node factory replays of both delivered flavors after JS staging. Preserve strict failures and the explicit disabled-flavor check.
- Python proof suites carry python-proof-fixture.sh. Raw zero, a nonempty executed unittest suite and its successful summary are all required.
- Native/GIL and free-threaded builds carry `ort-webgpu-build-proof.py`. Record each linker product before its configured tree changes.
- Build receipts retain pre-repair bytes. Wheel repair checks their source/mode and records validated final hashes before runtime registration proof.
- WebGPU delivery requires a matching precheck and unchanged loaded code/data. Loader metadata normalization does not prove loader safety or inference.
- Only unbuilt ORT prefixes containing directories and empty top-level census placeholders may omit WebGPU receipts. Payloads, unknown files and symlinks still fail.
- Runtime default-prefix discovery shares that unbuilt-prefix predicate. Explicit prefix requests are never silently filtered.
- Native WebGPU probes load each checked core directly, reject the legacy compiled provider and retain exact API failure and cleanup controls.
- Compile each shipped probe through shared cache/CMake helpers using its core's configured target compiler, flags and absolute C API header.
- Python WebGPU factory checks require a completed delivery and the loaded extension's own hash. Native core hashes do not prove Python modes.
- FT smoke dependencies use the separate pinned offline probe pool. Never add NumPy to the exact twin-family store or fetch it during acceptance.
- Keep factory unregistration isolated, its precise missing-registration control and FT GIL checks before and after loading and execution.
- Media factory replay selects collected wheels from completed delivery receipts and uses fresh GIL/FT environments with an explicit NumPy pin.
- Preserve raw child statuses and both streams, including timeout output. An existing evidence directory or partial phase set cannot publish a passed receipt.
- `finalize-media.sh` retains collection, both Python-mode repairs/verdicts and final smoke ordering. Native install failures stay fatal and foreign failures stay advisory.
- Shared CMake entry checks retain first-value launcher reads and strict typed, duplicate-refusing Boolean reads.
- Static-plugin WASM assets key the shared cache by build type and `-wgpu4`. An old completed artifact cache is not a rebuild.
- Its protobuf seed validates every C/C++ option argument, including mixed scoped inputs. None may reach rc.exe or its cmcldeps preprocessor.
- Shared plugin C++ flags retain /EHsc because the ORT C++ API throws.
- CUDA standard options stay joined so sccache does not parse the value as another input.
- Linux ORT patches both CUDA option branches and refuses source drift before configuration.
- TensorRT cross builds select target CXX before CUDAHOSTCXX is published. Failed setup stops the build.
- Plugin closure checks retain inspector failures. SBSA TensorRT uses the target loader under bounded QEMU, not native ldd.
- G6 accepts an explicit loader search path for launcher-based bundles. Retain strict defaults, byte identity and foreign-first refusal.
- G2 reads `onnxruntime_ep_*` modules and `Microsoft.ML.OnnxRuntime.EP.*` directories as ORT consumers, never as ORT.
- AMD Python bundles carry the plugin MIGraphX EP beside the chain core and prove it against the image's module. Their self-test proves registration, not availability.
- MIGraphX node cleanup retains its ownership patch and adjusting casts in all six C ABI callbacks. The SDK C base has no virtual destructor.
- The factory owns its cached kernel registry, serializes creation and releases it before its data transfer. Preserve the nonvirtual factory C ABI.
- GPU-less app-venv checks load the selected MIGraphX/TensorRT plugin and require both factory exports. Registration and inference need separate evidence.
- ONNX Runtime staging checks every selected provider before writing. External loader paths and dropping the default system list stay explicit opt-ins.
- Linux uv chain exclusions must recognize ORT entries in both LF and CRLF lockfiles.
- ORT and GenAI provenance checks share hashing and chain-byte membership. Keep their distinct archive and exemption policies.
- QNN plugin configure retries use the shared retry helper, retain every attempt in `build.log` and return the last raw configure failure after exhaustion. Keep compilation outside that retry. Fixtures prove transport and verdicts, not network recovery or hardware inference.
- The GenAI smoke catches only known binding and native failures. Unexpected exceptions stay fatal and cannot produce a green sentinel.
- GenAI's libraries name only absolute or `$ORIGIN` run path entries, in its lib dir and inside its wheel. CMake before 4.5 strips the cross toolchain's `CMAKE_SYSROOT=/` off each build-tree entry, and every CMake pads the list with empty ones. `60-build-genai.sh` undoes both, sets the result with `patchelf`, reads it back and repacks only a wheel it patched.
- The runtime smoke refuses a relative or empty run path entry on every shipped ORT and GenAI library. Only absolute and `$ORIGIN` entries pass.
- The venv census reports known input errors as findings. Unexpected implementation errors keep their traceback and cannot pass.
- Linux app bundles exclude PyPI ORT providers before exporting the lock and pass the chain wheel to the first requirements install. A later replacement cannot rescue a failed resolver.
- Python's opt-in host GPU runtime path must record exact provider imports, reject bundled SDK libraries and preserve external loader paths. Provider availability does not prove GPU execution.
- Debian app dependency scans fail on unsuccessful `readelf` or `ldconfig`. Only `dpkg -S` nonzero means no package owns a soname.
