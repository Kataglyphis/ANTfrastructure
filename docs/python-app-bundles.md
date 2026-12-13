<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Python app bundles — a consumer's app as a relocatable folder

**What this gives a Python consumer:** one folder that holds its own CPython, exactly the
locked wheels, the chain ONNX Runtime, the app's data and one launcher per console script.
It runs from any directory on a host with no Python installed, and the packagers
(zip/MSI/MSIX, tar.gz/deb/AppImage) wrap that folder; they do not rebuild it.

It is not PyInstaller or Nuitka. Nothing is frozen or recompiled, so the bundle runs the same
wheels the consumer's CI tested, the Cython-compiled app wheel included.

| Lane | Builder | Runtime |
|---|---|---|
| Windows (`:winamd64`) | [`windows/scripts/python/New-PythonAppBundle.ps1`](../windows/scripts/python/New-PythonAppBundle.ps1) | the image's own source-built CPython, laid out by `PC\layout` |
| Linux (`:latest`) | [`linux/scripts/06-packaging/python-app-bundle.sh`](../linux/scripts/06-packaging/python-app-bundle.sh) | the image's own source-built CPython, staged as a movable tree by [`python-relocate.py`](../linux/scripts/06-packaging/python-relocate.py) ([below](#the-relocated-image-cpython)); `--python-runtime standalone` takes python-build-standalone via `uv python install` instead, on a host without the image |

First consumer: OrchestrANT (`yolo-monitor`, `orchestrant-bench`, `orchestrant-smoke`).
Measured on 2026-09-30/10-01: Windows 561 MB, Linux x86_64 666 MB. Both builders were also
proven by moving the bundle elsewhere and running it again.

## The consumer's side: `packaging/app.json`

```json
{
  "name": "OrchestrANT",
  "id": "orchestrant",
  "distribution": "OrchestrANT",
  "license_file": "LICENSE",
  "extras": ["app"],
  "chain_opencv": true,
  "scripts": ["yolo-monitor", "orchestrant-bench", "orchestrant-smoke"],
  "data_env": "ORCHESTRANT_DATA_DIR",
  "data_dir": "share/orchestrant",
  "data": [{ "lock": "resources/models/models.lock", "to": "share/orchestrant/models" },
           { "from": "packaging/THIRD-PARTY-NOTICES.txt", "to": "THIRD-PARTY-NOTICES.txt" }],
  "self_test": ["yolo-monitor", "--self-test"]
}
```

`name`, `id`, `distribution`, `extras`, `data_env`, `data_dir`, `license_file` and `self_test` are required.
The packagers read `description`, `publisher`, `homepage`, `license_file`, `icon`,
`gui_script` and `msi_upgrade_code`.
The Linux and Windows builders validate the declared project license before
resetting an existing bundle, and stage its original text at `LICENSE`. A missing,
empty or whitespace-only source fails. Linux copies carry
`lib/app-packaging-license.sh` and `lib/log-bootstrap.sh`; Windows copies of `WindowsPythonApp.Common.psm1`
carry `WindowsIcon.Common.psm1` and `WindowsMsix.Common.psm1`.
When `icon` is set, the Windows builder compiles it once and links the resource
into each launcher; an omitted icon retains the old behavior. `WindowsIcon.Common`
imports `WindowsMsix.Common` and its `WindowsScripts.Shared` companion to decode
the PNG and reject corrupt or fully transparent images.
A `data` row copies one file `from` → `to`; a `lock` row copies a `sha256 file url` lock and
every file it names from the lock's directory into the `to` directory, so the bundled model's
file name has one owner and the app reads it from the shipped lock. An empty lock, a row naming
a path or a named file the checkout lacks fails the build. Linux runs the rows through
`06-packaging/python-app-data.py` (`test-python-app-data.sh`), Windows through
`New-PythonAppBundle.ps1` (`PythonApp.BundleLockData.Tests.ps1`).
An app that runs GStreamer adds a `gstreamer` block (Linux; [below](#gstreamer)).

An app that opens a Flet window adds `"flet_client": true` (Linux). The builder copies the
image's desktop client ([consumer contract](consumer-image-contract.md#flets-desktop-and-web-client))
from `$FLET_VIEW_PATH` to `flet-client/linux/`. Every launcher sets `FLET_VIEW_PATH` to that copy,
and overrides a caller's value.

The bundle does not rely on flet_desktop's own lookup, which unpacks an archive into `~/.flet/client`.
flet_desktop still checks `<cwd>/build/linux` before `FLET_VIEW_PATH`. The bundle does not change that.

The loader wraps the client beside its `data/`. The ELF closure walks the client too, so the
libraries it needs join `runtime/lib`.

The value must be `true` or `false`. With `true`, an unset `FLET_VIEW_PATH`, one without a
`flet` executable, or licence texts that do not verify fails before the bundle is reset.

The client's licence texts travel in `licenses/flet-client/`. They are Flet's Apache-2.0 `LICENSE`,
Flutter's `NOTICES.Z` (the pub packages' and the engine's notices) and `notices.tsv`. The manifest
holds each text's sha256. The image writes them. The builder checks each text against its row before
the reset and again after the copy. See [third-party-licenses.md](third-party-licenses.md).

Windows refuses `"flet_client": true` before the reset. Its bundle does not carry the client.

GTK 3 is a NEEDED library of the client. The ELF closure copies it and the libraries it needs into
`runtime/lib`. The walk copies no dlopen'd module, because no NEEDED entry names one.

`gtk-runtime.py` adds two things. It stages the licence texts that each copied library's copyright names (LGPL,
GPL, the GCC Runtime Library Exception) under `licenses/gtk-runtime/`. The build re-hashes the `notices.tsv` beside them. It compiles the four
`org.gtk.Settings.*` schemas into `runtime/share/glib-2.0/schemas`. The launcher sets
`GSETTINGS_SCHEMA_DIR` to that directory.

libsecret-1.so.0 travels too, beside the GTK libraries. No bundled ELF NEEDs it, so the builder copies it before the ELF closure.
The closure then adds what it needs: libgcrypt and libgpg-error. The builder adds its row to the copies list after the closure,
so `gtk-runtime.py` stages its LGPL text. The launchers set no library path for it, as they set none for the GTK libraries.
A program that loads it by name finds the copy only through the bundled loader.

The gdk-pixbuf loaders are not bundled. gdk-pixbuf 2.44 decodes PNG and JPEG in glycin loaders at
absolute paths. The build host has no `gdk-pixbuf-query-loaders`, so no `loaders.cache` can be
generated. The client decodes images only through the target's own gdk-pixbuf.

What the app itself must do:

- **Find its data through `data_env`.** Each launcher sets that variable to `<bundle>/<data_dir>`,
  and overrides any value the caller set, so a bundle always reads its own data. Overrides
  belong in an app-specific variable (OrchestrANT: `ORCHESTRANT_MODEL`). Never look for data
  relative to the source tree.
- **Write logs to a user directory**, not beside the code. An installed bundle is read-only.
- **Answer `self_test` with a JSON object** on stdout, as the last block that runs from a bare
  `{` line to a bare `}` line, with `"ok": true`. If it includes `onnxruntime_module`, the
  Windows builder also checks that the path lies inside the bundle. The block rule exists
  because ONNX Runtime prints notices containing braces before the report: on a host without a
  GPU, the DirectML provider prints one when it falls back to CPU.
- **Keep an extra that installs only what the app needs.** OrchestrANT's `app` extra asks for
  `opencv-python>=5` and declares conflicts with every `ml-ai*` extra. Without those
  conflicts, uv reuses the riscv64 git build of opencv-python (4.13) from other forks.

## What the builders do

The Linux drivers source the sibling `python-app-cli.sh`. It owns shared option parsing while
each driver retains its defaults and usage. Bundle-only options remain invalid for packaging,
and packaging's `--no-test` remains invalid for bundling. Keep the sibling with the drivers;
normal hub and submodule checkouts already provide it.

Both run in the family image, from a built app wheel (`--wheel-dir`, default `dist`):

1. **Runtime.**
   - Windows: `PC\layout --include-stable --include-venv --precompile`, then empty
     `Lib\site-packages`, because the layout copies the image's own packages along with it.
   - Linux: the image's `/usr/local` CPython, staged and checked by `python-relocate.py`
     ([§ The relocated image CPython](#the-relocated-image-cpython)). It is the interpreter
     that built the wheels, so the version cannot drift and nothing is downloaded.
2. **Packages.**
   - `uv export --locked --extra <extras>`, then install into the runtime. Both lanes leave
     PyPI `onnxruntime` out of the export: its 1.31.0 release has no CPython 3.15 wheel, so
     resolving it first fails before a later replacement could run.
   - Linux omits the ORT provider packages present in `uv.lock` with `--no-emit-package`
     and passes the chain wheel to the first `uv pip install` alongside the remaining locked
     requirements. Locked transitive dependencies and the separate GenAI distribution remain.
   - The app wheel goes in with `--no-deps`; the compiled wheel wins over the pure one.
     It must carry the runtime's ABI tag (`cp3XY`, or `abi3`), so the `cp3XYt` twin beside it
     is never taken. A `cp3XYt` wheel alone is refused, not swapped for the pure one
     (`Select-PythonAppWheel`, and `select_app_wheel` in `python-app-bundle.sh`).
   - The runtime's `onnxruntime` comes from the chain wheel. See
     [`onnxruntime-single-source.md`](onnxruntime-single-source.md).
3. **Chain OpenCV** (Windows, `"chain_opencv": true`). The next section explains it.
4. **Launchers.**
   - Windows: a small C program per script (`windows/scripts/python/app-launcher/launcher.c`),
     compiled with clang-cl `/MT`. It starts `runtime\python.exe -I` on the entry point and
     passes the arguments, Ctrl+C and the exit code through. A job object makes the child die
     with the launcher.
   - Linux: a shell script in `bin/`.
5. **Data**, copied as `app.json` lists it.
   - The Windows builder keeps launcher selection and data copying in separate steps; a
     fixture checks requested console scripts, missing names and the copied payload path.
6. **Native closure.**
   - Windows: the VC++ runtime goes beside `python.exe`, with its notice under
     `licenses/msvc-runtime/` ([`third-party-licenses.md` § The MSVC runtime notice](third-party-licenses.md#the-msvc-runtime-notice)).
   - Windows: the image's GPL FFmpeg in `cv2\bin` brings its texts under `licenses/{ffmpeg,x264,x265,dav1d,libvpl}/`.
     Its source offer goes to `licenses/ffmpeg-source/`. Every package is checked for both
     ([`consumer-image-contract.md` § The FFmpeg source offer](consumer-image-contract.md#the-ffmpeg-source-offer)).
   - Linux: `python-app-closure.sh` copies every missing shared library into `runtime/lib` and
     gives each user an `$ORIGIN` RUNPATH.
   - Linux: `bundle-loader.sh --beside` puts the image's loader and glibc in front of the
     runtime's interpreter (below, *The image's glibc travels*).
7. **Gates**, all fatal:
   - **Import walk** (Windows): `Test-TargetArch.ps1 -ImportWalk -Standalone`. Every DLL that
     any binary imports must be in the bundle or ship with Windows. `-Standalone` makes the
     walk fatal on a native lane, as it is on a cross lane: a bundle has no image `PATH`
     behind it.
   - **G6**: the bundle's ORT is byte-identical to the chain build.
   - **The self-test**, run from the finished bundle; on Linux twice, the second time through the
     bundled loader (`KATAGLYPHIS_BUNDLED_GLIBC=1`), as on a host with an older glibc.
8. **`bundle.json`**: the wheels, the Python version, the bundled glibc's version (Linux) and the
   self-test report.

### Linux GPU bundles

A Linux NVIDIA image requires `CUDAExecutionProvider` in the self-test's `available_providers`
report (the CUDA plugin EP keeps its place in ORT's compile-time list and the GPU wheel registers it
on import). A ROCm image requires the plugin MIGraphX EP, `MIGraphX`, in the report's
`registered_plugin_eps`: ORT's available list never names a plugin, so the self-test registers
`onnxruntime/capi/libmigraphx-ep.so` (the builder copies the image's module there, byte for byte
`${ORT_AMDGPU_EP_ROOT}/lib/libmigraphx-ep.so`) and reports what it registered. Both hold for the
packaged launchers too. Neither proves GPU inference.

**A host without the GPU.** AMD's module asks HIP for its devices while it registers. Where
`/dev/kfd` is missing, it fails with `HIP failure 100: no ROCm-capable device is detected`. Only
there does `python_app_selftest` (`python-app-cli.sh`) pass `--deviceless-plugin-error`. The
report's `plugin_ep_errors["MIGraphX"]` then stands in for the registration. It must carry that
reason and name a module under the bundle. That proves the bundled module loads, resolves its
imports and reaches HIP. Any other reason fails, and so does the image's copy. The self-test runs
with `ORT_AMDGPU_EP_ROOT` unset. Inside the ROCm image that variable names the image's module, and
the app would register that one instead. `python-app-selftest.py` itself also starts the app with
`ORT_AMDGPU_EP_ROOT=` ([which module](consumer-image-contract.md#which-module-a-package-loads)).

`PYTHON_APP_REQUIRE_PROVIDER` (`CUDAExecutionProvider` or `MIGraphX`) can require the
EP explicitly and must agree with the image variant. The bundle manifest records the
requirement, and a package from that bundle cannot use `--no-test` to bypass it.
On a host with a compatible GPU, set `PYTHON_APP_REQUIRE_ACTIVE_PROVIDER=true` while running the
packager to require the provider in the actual inference session. A CPU fallback then fails, but
session activation alone does not prove that any operator ran on the GPU. Profile an inference
with a GPU-supported operator and confirm its placement before releasing the package.

**The plugin's own core travels beside it.** AMD's module names `libonnxruntime.so.1` in
`DT_NEEDED`. The wheel holds its core under the full version (`libonnxruntime.so.1.<minor>.<patch>`), and the
module must stay the image's bytes, so no RUNPATH can be added to it. The builder therefore copies the
chain's `${ONNXRUNTIME_OUTPUT_DIR:-/usr/local/lib/onnxruntime-cpu}/lib/libonnxruntime.so.1` byte for
byte to `onnxruntime/capi/libonnxruntime.so.1` (`ort_stage_plugin_core`). It is the same build,
stripped, so it is no second ORT source. The builder compares the copy's sha256 with the chain's, and it
refuses to overwrite a file the wheel already ships under that name. Every launcher puts `capi` on
the loader's library path on both glibc paths (`bundle-loader.sh --library-path`), and the
closure and G6 take the same path (`elf-closure.sh --library-path`,
`check-ort-provenance.sh --library-path`). The DEB dependency scan reads it from the interpreter's
launcher. The finished-package check (`verify-python-gpu-package.py`) proves the copy against the
chain core. It leaves the copy out of the wheel proof. The builder also copies the plugin root's licence
texts and provenance to `licenses/onnxruntime-ep-amdgpu/`
([`stage_plugin_ep_notices`](third-party-licenses.md#a-plugin-eps-own-texts)). The finished-package check
proves them against the image's plugin root, file for file and byte for byte, with nothing extra.
The package must carry each of them unchanged.

The process then holds two ORT cores: the binding's static one and this copy. That is safe only while
the module uses nothing but the `OrtApi` it is handed. The module AMD's source builds at
`ORT_AMDGPU_EP_COMMIT` imports no symbol of `libonnxruntime.so.1`, not even `OrtGetApiBase`. Its
undefined dynamic symbols are glibc, libstdc++, libgcc, HIP and the MIGraphX C API. This was
checked with `readelf --dyn-syms` on the modules of two `:latest-rocm` builds. Recheck it when
the pin moves: compare the module's `UND` symbols (`readelf --dyn-syms -W`) with the core's
exports.

By default the ELF walker resolves transitive dependencies from the image and refuses
external absolute `NEEDED` paths. This static closure does not prove that dynamically loaded GPU
assets travel with the package, nor does it cover third-party licence inventory. Verify those
assets and notices and run the package on a clean host with the compatible vendor driver and GPU
before distributing it. The build container's GPU SDK or its available-provider list alone is not evidence of GPU inference or a portable package.
The default CPU bundle path is unchanged.

`PYTHON_APP_HOST_GPU_RUNTIME=true` instead leaves the selected GPU EP's vendor libraries to the
host. The option requires a GPU EP and a matching SDK tree in the build image. The builder matches
the core (and, for CUDA, the shared bridge and the CUDA plugin EP) to one unstripped wheel, proves
the MIGraphX plugin module against the image's copy, reads the EP's direct imports, refuses unknown
imports (the MIGraphX plugin's `libonnxruntime.so.1` is the chain core beside it, not a host import),
records the exact vendor SONAMEs in `bundle.json` and `REQUIRES-GPU-RUNTIME.txt`, and rejects
accidentally bundled SDK libraries. The TensorRT EP is no longer a venv provider: it is the image's
plugin module under `ORT_TENSORRT_EP_ROOT`, which a bundle does not carry. It preserves nonempty `LD_LIBRARY_PATH` entries
through either bundled-loader path. The installed host needs a compatible GPU driver and
CUDA/cuDNN or ROCm/MIGraphX runtime, including dynamically loaded assets; the package does
not install that runtime. CUDA and MIGraphX package filenames carry `-gpu-nvidia` and
`-gpu-amd` respectively. The installed application ID stays the same, so a GPU DEB replaces
the CPU DEB rather than installing beside it. Provider-wheel notices, clean-host tests and
actual GPU inference remain the consumer's responsibility.
The reusable `python-ci-linux.yml` workflow exposes this as the boolean
`host-gpu-runtime` input, defaulting to `false`. A GPU caller also sets
`gpu-artifact-label` to `nvidia` or `amd` and supplies `container-image`. The lane
requires the corresponding provider and permits NVIDIA on x64/arm64 and AMD on x64.
`app-python-runtime` defaults to `image`; a GPU inventory may explicitly select
`standalone` when its image lacks a relocatable CPython. The standalone interpreter
is downloaded for the image's Python version, so its native dependencies and license
inventory must be checked from the resulting package.
<a id="build-host-run-paths"></a>Its TCL and Tk libraries keep the build host's `/tools/deps/lib`
as DT_RPATH, which `ld.so` searches before the launcher's library path. Right after the copy,
`python-relocate.py scrub --tree <runtime>` drops every run path entry not anchored at `$ORIGIN`.
It keeps the tag, and rereads each file to check the result. The GPU closure (`elf-closure.sh
--relocatable`) also drops such an entry from any file it may patch. It refuses one in the DT_RPATH
of a file it must not patch
([linux-build-basics.md](linux-build-basics.md#dead-run-path-entries)).
Before pulling the GPU image it requires `packaging/app.json` and a hub pin with the
GPU bundle and package APIs. It skips docs publication, uses full runner cleanup and
requires a vendor-matched tar, DEB and AppImage. Its uploads are named
`unverified-gpu-*` and occur only after the build succeeds. Image size may still exceed
hosted-runner storage; the lane and finished packages need a real run, complete notice
checks and GPU execution before release.

With `gpu-attempt-artifacts: true`, the package and test-result upload names append
`-attempt-<run attempt>` and cannot overwrite an existing upload. Downstream jobs must
select that same attempt and fail when it is missing; rerunning only a downstream job
therefore needs a fresh build in that attempt. The option requires `host-gpu-runtime`.
Without it the existing names and GPU overwrite behavior remain unchanged, as do CPU
uploads. A matching name does not prove that earlier checks ran on those bytes: release
promotion needs immutable artifact identity and [verification receipts](gpu-artifact-receipts.md).
When calling the lane multiple times in one parent run, set a distinct
`gpu-invocation-scope` for each overlapping call. A nondefault scope requires
`host-gpu-runtime` and `gpu-attempt-artifacts`; the plan validates it with the caller's
pinned shared helper before starting any build and appends its suffix to both report and
package uploads. Default CPU and GPU calls remain unchanged and do not add a checkout to
the plan. Scope validation does not verify the artifact's bytes or GPU behavior.

```powershell
# Windows, inside :winamd64
& <hub>\windows\scripts\python\New-PythonAppBundle.ps1 -RepoRoot <repo> -WheelDir dist -OutDir dist\windows-x64\bundle
```

```bash
# Linux, inside :latest
bash <hub>/linux/scripts/06-packaging/python-app-bundle.sh --repo-root <repo> --wheel-dir dist --out-dir dist/linux-x86_64/bundle
```

Windows app staging shares literal directory setup through
`Initialize-PythonAppDirectory`, backed by `WindowsScripts.Shared`.
`New-PythonAppWorkDirectory` preserves caller paths, temporary defaults and output
creation order. `Get-PythonAppWheelFile` enumerates direct matching files only;
callers keep their ABI/name predicates and first-match or unique-wheel verdicts.
Keep the Shared companion when copying these modules; reset and allocation
failures terminate before packaging proceeds.

## The relocated image CPython

The image's GIL CPython (`/usr/local`, `--enable-shared`) is not movable as installed: its
interpreter finds `libpython` through `ld.so.conf`, and `_sysconfigdata` names `/usr/local`.
`python-relocate.py stage --python <python3> --dest <runtime>` copies it and fixes both:

- The interpreter gets the RUNPATH `$ORIGIN/../lib`. `bundle-loader.sh` keeps that entry
  pointing at the same directory when it moves the binary beside the loader.
- `_sysconfigdata` gets a block that replaces the build prefix with `sys.base_prefix` at
  import, as a whole path component (`-I/usr/local/include` moves, `/usr/localfoo` does not).
  Native trees keep the module beside the stdlib; the cross-built arm64 and riscv64 trees keep
  it in `lib-dynload`, so `stage` takes the path the interpreter imports. The stale `.pyc` and
  the `_sysconfig_vars_*.json` twin, which nothing reads at run time, are removed.
- `python-3.X.pc` gets `prefix=${pcfiledir}/../..`; `python3.X-config` relocates itself.
- Left out: the system `site-packages` (pip), `pip3.X`, the static `libpython3.X.a`, and the
  `readline` binding, which links GNU readline (GPL-3) and serves only an interactive REPL.

`stage` refuses a static build, a distribution interpreter (`/usr`) and an existing
destination. `python-relocate.py check --tree <runtime>` copies the tree to a fresh directory,
runs it there with `-I`, imports ssl, sqlite3, ctypes and zlib, and fails when:

- `sys.prefix`, `sys.base_prefix` or `os.__file__` lies outside the copy;
- `/proc/self/maps` shows `libpython` mapped from anywhere else (the image's `/usr/local/lib`
  would satisfy a missing RUNPATH silently);
- a string sysconfig variable still names the build prefix or the unmoved tree;
- an ELF file has an absolute RUNPATH, cannot be read, or links `libreadline`.

The bundle builder runs both, and the runtime smoke's `RELOCATABLE-PY` row runs both on every
arch's shipped image. Measured on 2026-10-26 against the published children of `:latest`:
the stage takes about 5 s and 305 MB on amd64. The row passed on amd64 (7 s), arm64
(20 s, QEMU) and riscv64 (54 s, QEMU). A test bundle built in `:latest` amd64 under
`--network none`, with a warm uv cache for its PyPI dependencies, downloaded no CPython, and
its self-test passed after the bundle was moved.

What `check` does not cover: build-directory strings in compiler flags (`-ffile-prefix-map`
and the like), and the compiler names a cross tree's sysconfig records. Neither matters for
installing wheels; an sdist built against the bundle runtime would read them
([`consumer-image-contract.md` § The free-threaded Python](consumer-image-contract.md#the-free-threaded-python)
fixes the same names for the twin). Tests: `linux/scripts/tests/test-python-relocate.sh`.

## Windows: the image's OpenCV, not PyPI's

PyPI's `cv2.pyd` imports `MFPlat.dll`, `MF.dll` and `MFReadWrite.dll` (Media Foundation).
Server Core, and so the image, has none of them, and neither do Windows N editions, so
`import cv2` fails there with `DLL load failed`. The image builds its own OpenCV 5 with Win32 UI,
FFmpeg and DirectShow, and no Media Foundation. `chain_opencv` puts that one into the bundle,
and `Sync-UvChainOpenCv` puts it into the consumer's Windows CI venvs.

**Copying the package is not enough.** The image's `cv2\config.py` names only OpenCV's own
`bin`, yet the build also imports the chain ORT (`opencv_dnn`, `opencv_gapi`) and five FFmpeg
DLLs (`opencv_videoio`), which live in `C:\runtime\ffmpeg\bin`. Inside the image, a
`sitecustomize.py` in the base site-packages registers all those directories with
`os.add_dll_directory`. Python ignores `PATH` for an extension's dependencies (≥ 3.8). A venv
does not run that `sitecustomize.py`, and neither does a bundle. Measured on 2026-10-01: the
copied package failed with `DLL load failed while importing cv2` in both. The PE walk then
showed `avcodec-63`, `avformat-63`, `avutil-61`, `swscale-10` and `avdevice-63` as the only gaps.

So `Copy-ChainOpenCvPackage` (`WindowsPythonApp.Common`) walks the `.pyd`'s import closure. It
searches, in order: the directories `config.py` names, `ONNX_ROOT\bin`, and every `C:\runtime`
directory on `PATH`. Then it rewrites the loader config:

| Where | `BINARIES_PATHS` | Why |
|---|---|---|
| bundle | `LOADER_DIR\bin`, with the closure copied there (54 DLLs), then `..\onnxruntime\capi` | the bundle must not name image paths, and must carry one chain ORT |
| CI venv (`-ReferenceImage`) | the image dirs the closure came from: OpenCV's `bin`, `onnxruntime-source\bin`, `ffmpeg\bin` | nothing to copy; the venv lives inside the image |

`config-3.15.py` points at the copied `.pyd` through `LOADER_DIR` in both cases. Linux keeps
PyPI's opencv-python, which works there.

In a bundle the walk searches the bundle's own `onnxruntime\capi` first (`-SharedDirectory`).
What it finds there is named in `config.py`, not copied. So `opencv_dnn` loads the chain ORT the
app already ships, rather than a second copy in `cv2\bin`. Measured in `:winamd64` on
2026-10-01: `import cv2` alone succeeds before `onnxruntime` is imported, and the bundle went
from 561 to 550 MB.

**G6 prints `UNRESOLVED` for `opencv_dnn`, `opencv_gapi` and `avfilter` on this tree. That
is expected.** They import `onnxruntime.dll`, which lives in `onnxruntime\capi`. G6 models
only the exe directories, not `os.add_dll_directory`, so `Assert-ChainOrtTree -WaiveUnresolved`
reports those findings without failing on them. Every byte verdict stays fatal. The import walk
covers the same edges by name, and the self-test covers them at load time.

## Linux: the closure, and the one library that must not be patched

`python-app-closure.sh` resolves every `DT_NEEDED` against the bundle and then the `--search`
directories (`/opt/gcc-*/lib64` first, for the source-built GCC's `libstdc++`). It skips the
glibc family and the desktop stack (`SYSTEM_SONAMES`), copies what is missing into
`runtime/lib`, and adds an `$ORIGIN`-relative RUNPATH to each user.

**The chain ORT is `--protect`ed: it is never patched.** G6 compares it byte for byte, and
patchelf changes its bytes; the first build proved that (`STALE`/`UNPROVEN`). Its needs go
into `runtime/lib/preload.list` instead. The bundle's `sitecustomize.py` loads that list with
ctypes `RTLD_GLOBAL` before any import, so the sonames are already resident when ORT asks for
them.

`libdnnl.so.3` is passed with `--allow-unresolved`. The image's ORT carries a DNNL provider,
but oneDNN is missing from the image itself, so that provider cannot load anywhere. Nothing
loads it unless DNNL is requested.

### The image's glibc travels

The chain ORT and its Python binding are built against the image's glibc 2.43, newer than
Debian 13's 2.41 and Ubuntu 24.04's 2.39, so a bundle that took the host's glibc loaded on
neither (`GLIBC_2.43 not found`, measured with OrchestrANT 0.0.31 and 0.0.32 on Debian 13).
Since 2026-10-17 `python-app-bundle.sh` runs the family's `bundle-loader.sh --beside` on
`runtime/bin/python3.X`: the interpreter stays there as `python3.X.bin` beside the image's
loader, glibc goes to `runtime/lib/glibc`, and `python3.X` becomes the launcher that
[`linux-build-basics.md`](linux-build-basics.md#linux-packages-that-run-outside-the-image)
describes. It takes the host's glibc when that is as new as the bundled one, so a newer host's
GL drivers keep theirs.

**It sits on the interpreter, not on the `bin/` scripts**, because children start from
`sys.executable`. The bundled loader runs the program with `--argv0` set to the launcher's path,
so `sys.executable` is the launcher and `sys.prefix` stays `runtime/`; a `subprocess` of
`sys.executable`, and `multiprocessing`'s `spawn` and `forkserver` children, all start through
it again. A launcher on the scripts alone would have let every child fall back to the host's
glibc. Measured on a Raspberry Pi 5 (Debian 13, glibc 2.41) with OrchestrANT 0.0.32's arm64 packages
built this way in `:latest` (2026-10-18): the tarball's and the AppImage's
`yolo-monitor --self-test` passed, ONNX Runtime 1.30, OpenCV 5.0 and numpy imported, `spawn` and
`forkserver` children imported ORT through the bundled loader, and `apt-get install --simulate`
took the `.deb`, whose `Depends` is `libc6, libgl1, libglib2.0-0t64, libice6, libsm6, libx11-6,
libxext6`. GLib, ICE, SM and X11 now travel in the bundle
([the default system list](linux-build-basics.md#the-default-system-list)), so they leave `Depends`.

## GStreamer

A package's GStreamer is the image's and loads from the package alone; the rule and the four
variables that enforce it are
[`linux-build-basics.md` § GStreamer loads from the package alone](linux-build-basics.md#gstreamer-loads-from-the-package-alone).
An app that starts GStreamer names what it needs in `app.json`:

```json
"gstreamer": {
  "tools": ["gst-launch-1.0"],
  "plugins": ["coreelements", "videoconvertscale", "videorate", "autodetect", "video4linux2"],
  "optional": ["libcamera"],
  "elements": ["autovideosrc", "v4l2src", "videoconvert", "videoscale", "videorate", "capsfilter", "fdsink"]
}
```

`python-app-bundle.sh` then:

- copies the plugins from the image's plugin directories into `runtime/lib/gstreamer-1.0`
  (`gstreamer-bundle.sh copy`; a missing `plugins` entry fails, a missing `optional` one is
  named) and the tools into `runtime/libexec/gstreamer/`;
- lets the closure find the GStreamer and libcamera libraries, which the image reaches only
  through `ld.so.conf`, and puts the bundled loader in front of each tool as in front of the
  interpreter;
- writes those variables into every launcher, unconditionally, with the registry under
  `$XDG_CACHE_HOME/<id>/`, and puts `runtime/libexec/gstreamer` first on `PATH`, so
  `shutil.which("gst-launch-1.0")` finds the bundled tool;
- runs `gstreamer-bundle.sh check` over every `elements` entry, and starts each tool on both
  glibc paths.

A subprocess that builds its own environment must pass the `GST_` variables on; OrchestrANT's
`get_gstreamer_env` does since 2026-10-18.

## Packages

The packagers wrap a finished bundle; they never rebuild it. Each package is then started once,
the way a user would start it, through the same self-test checker the builders use. The
checker also requires ONNX Runtime to load from inside the package.

The lanes run all of this when the consumer has `packaging/app.json`. The hub's
`ci_packaging.sh` and `Invoke-CiPackaging.ps1` build the bundle into `build/app-bundle` after
the wheels and write the packages to `dist/packages`, so the lanes' existing `dist/` artifact
carries them. The 0.5–0.7 GB of loose bundle files stay out of it.

| Package | Built by | Started as |
|---|---|---|
| `<id>-<version>-linux-<x86_64\|aarch64>.tar.gz` | `python-app-package.sh` | unpacked, then `bin/<script>` |
| `<id>_<version>_<amd64\|arm64>.deb` | `python-app-package.sh` | as root: installed with `dpkg -i`, started as `/usr/bin/<script>`, removed again, and `/opt/<id>` must then be gone. Without root (CI's uid 1001), the payload is unpacked with `dpkg-deb -x` instead |
| `<id>-<version>-<x86_64\|aarch64>.AppImage` | `python-app-package.sh` | `APPIMAGE_EXTRACT_AND_RUN=1` (no FUSE in a container), started under a script's name |
| `<id>-<version>-windows-<x64\|arm64>.zip` | `New-PythonAppPackage.ps1` | unpacked, then `<script>.exe`; an arm64 package on its device (below) |
| `<id>-<version>-windows-<x64\|arm64>.msi` | `New-PythonAppPackage.ps1` | inside an elevated Windows container only: installed, the installed `<script>.exe` started, the system `PATH` checked, removed again, and the install folder must then be gone. Anywhere else (a developer's machine), an administrative unpack (`msiexec /a`) proves the payload without touching the machine |
| `<id>-<version>-windows-<x64\|arm64>.msix` + `…-test-signing.cer` | `New-PythonAppPackage.ps1` | unpacked with `makeappx unpack`, then `<script>.exe`. Inside an elevated Windows container, the `.cer` is also trusted for a moment, `signtool verify /pa` must pass, and the root is removed again. Server Core cannot install an MSIX at all |

Besides glibc, a Linux package takes only the GL dispatch libraries (`libGL`, `libEGL`, `libGLX`,
`libOpenGL`) from the host, and a GPU package also the driver. The GL libraries stay with the host on purpose: the host's GPU driver plugs into
them. The `.deb` declares their packages (`libgl1`, `libegl1`, `libglx0`, `libopengl0`) in
`Depends`. A tarball or AppImage cannot declare anything, so its host must have them installed.

- **deb:** the bundle goes to `/opt/<id>`, with one `/usr/bin` symlink per script; the
  launchers resolve themselves with `readlink -f`. There is also a desktop file for
  `gui_script` and the icon at its real size.
  Control and payload archives use gzip so older Debian package managers can read them;
  payload entries are root-owned even when the builder runs unprivileged. Archive
  compatibility does not establish runtime compatibility with every host library.
  - `Depends` is computed, not written by hand: the packages (`dpkg -S`) owning every library
    the bundle leaves to the host, and `libc6`, unversioned since the bundle carries its glibc
    (`bundle.json`'s `glibc`; a bundle without it asks for the newest `GLIBC_` any ELF needs). A soname that no installed package provides fails the build. The builder's
    waived sonames (`unresolved_allowed` in `bundle.json`) are skipped.
    Without bundled glibc, a `GLIBC_ABI_DT_RELR` requirement or DT_RELR entries require
    `libc6 (>= 2.36)`; an unknown `GLIBC_ABI_` marker fails the build rather than guessing.
  - `readelf` and `ldconfig` must succeed before the dependency list is accepted; a soname
    whose file has multiple `dpkg -S` owners fails instead of selecting one arbitrarily.
    This check does not establish the target architecture or the loader's selected provider.
    Dynamic entries, their string
    table and version-needs records must also agree with bytes mapped by ELF load segments,
    including split-segment layouts;
    ambiguous mappings or a section-only mismatch fail the build.
  - A bundled dependency only counts as resolved when its ELF class, byte order and machine
    match its importer. An incompatible local file can be skipped by the loader in favor of
    a host library, whose package must then be recorded or cause the scan to fail. These
    identity checks do not prove all architecture-specific loader rules or process scopes.
    A matching-architecture executable or position-independent executable in place of a
    shared library aborts the loader; the scanner fails rather than counting it as bundled.
  - The scanner counts Python site-package preloads as bundled only when the generated
    isolated app and interpreter launchers and `sitecustomize.py` are intact, isolated Python
    confirms the bundled prefix, site and loaded preload paths on both loader paths, and no
    bundled `.pth` file executes an import before `sitecustomize`. A conflicting mapped SONAME
    or directory symlink in the runtime also disables
    the proof because they could hide startup files from the scan. Otherwise it conservatively
    discovers the host library's package, or fails if it has no owner. Passive `.pth` paths
    are accepted. For minimum package versions see below.
  - An app launcher passes only in the shape that `entry_launcher` in `python-app-bundle.sh`
    writes. After the data export come the GStreamer block and the Flet block. An absent block
    is one blank line. `exec` comes last. `test-python-app-launchers.sh` checks every variant the
    builder writes. A new launcher line then fails that test, not every bundle's proof.
  - GPU library-path assumptions also require generated external-path wrappers for all detected
    runnable ELF executables. An unwrapped standalone executable disables that assumption and
    the scanner retains host requirements or fails on unowned libraries. Wrapper coverage
    does not establish all process scopes or inherited legacy RPATH precedence; see CON188.
  - An external or otherwise unproven search directory before a bundled candidate fails discovery
    rather than assuming the candidate wins. A proven Python preload is already mapped; a proven
    GPU launcher path precedes RUNPATH, but an ELF's legacy RPATH precedes that environment path.
    This check does not resolve inherited RPATH or establish the owner of every external path.
  - A host soname the process maps at startup also satisfies a later importer's copy of it. That is because the
    loader matches a loaded SONAME whatever RUNPATH the importer searches (`test_loader_binds_a_plugin_to_the_copy_already_mapped`).
    The startup set is the host needs of the bundle's executables and preloaded libraries, then each host
    library's own needs. A non-executable bundled importer's copy of such a soname does not count, so its
    host package is declared. The owner `libc6` is excluded because a bundled glibc is mapped first.
    An unowned copy the bundle preloads is its own runtime, so no package is declared for it once the preload startup is proven.
    This ignores load order, which can only retain a package the bundle does not need. It does not model
    a host library that code loads by name with `dlopen`.
  - <a id="versioned-host-dependencies"></a>**Versioned host dependencies.** A host package gets
    `(>= N)` from the ELF version nodes that importers bound to the host need, such as
    `GLIBCXX_3.4.32` → `libstdc++6 (>= 13.1)`. `python_app_deb_symbols.py` reads N from the package's
    installed `DEBIAN/symbols`: a node's first listed version, then the newest across nodes by dpkg's
    order. A needed node the file lacks or a malformed line fails the scan. A package with no symbols
    file or no plain `<package> #MINVER#` template stays unversioned and says so on stderr, unless an
    unversioned symbol needs a line there (below).
    Each strong undefined symbol counts too (`python_app_deb_dynsym.py`). A versioned one goes to the
    library its version need names. An unversioned one goes to the first host library in the
    importer's `DT_NEEDED` order that exports it, under that export's default node. Its own line in
    the symbols file (`g_closefrom@Base 2.80.0`) then raises the bound. A regex pattern, or a C++
    pattern that names the demangled symbol, counts as its line, as in dpkg. An unversioned symbol
    with no line fails the scan, and so does one whose package has no symbols file or no entry for
    the soname. A versioned symbol with no line keeps its node's minimum. Weak references set no
    bound. A bundled library earlier in the loader's scope is not modelled, which can only raise a
    bound.
    A host library's exports are only those its own hash table reaches. The GNU or SysV table must
    cover exactly the dynamic symbols, and each defined export must be found by the loader's lookup
    (bloom filter, bucket, chain). A damaged table fails the scan rather than adding an unreachable
    export (`python_app_deb_dynsym.py`, `test-python-deb-symbols.py`).
  - `Maintainer` comes from `app.json`'s `maintainer`. Without one it is
    `<publisher> <noreply@invalid>`, which says plainly that no address was given.
- **AppImage:** `AppRun` starts `gui_script`. Started through a symlink named after another
  script, it runs that script instead (`$ARGV0`).
- **MSI** (WiX 7, built for 4.0.6, which had no `<Files>` harvesting): `New-PythonAppWxs`
  writes the whole tree out, so every file gets WiX's own component. The same source builds,
  installs and uninstalls under WiX 7 (measured in `:winamd64`, 2026-10-01). The install is per machine into
  `Program Files\<name>`. `msi_upgrade_code` keys a major upgrade, a Start menu shortcut
  points to `gui_script`, and the folder goes on the system `PATH` for the CLIs. The PNG icon
  is wrapped as an `.ico`. Paths that would pass MAX_PATH under `C:\Program Files` are
  refused at build time.
- **MSIX:** `New-PythonAppAppxManifest` writes the manifest. Each script becomes a full-trust
  console app with its own execution alias, which is how the CLIs reach `PATH`. Only
  `gui_script` is listed in Start. `makeappx` packs the bundle where it lies through a mapping
  file, with no staged copy.
  - **Signing:** a test certificate whose subject is the manifest's `CN=<publisher>`. It is
    made in memory (`New-TestSigningCertificate`, `WindowsMsix.Signing`), so no certificate store is touched.
    The unprotected `.pfx` is deleted once `signtool` has signed. The `.cer` ships next to the
    MSIX.
  - **Installing it:** import the `.cer` into *Local Machine → Trusted People* first. It is a
    test signature, not a trusted publisher.
  - Measured in `:winamd64` on 2026-10-01: 240 MB, identity `JonasHeinle.OrchestrANT`
    0.0.29.0, `signtool verify /pa` passes against the shipped `.cer`.
- **Nothing writes into an installed package.** The builders compile all bytecode
  (`uv pip install --compile-bytecode`; a python-build-standalone stdlib and the chain cv2
  separately; the image's stdlib ships compiled), and the launchers pass `-B`. Otherwise an admin's first start leaves
  `__pycache__` behind, which the removal does not delete, and the install folder survives.

**The Linux packages start on older distributions too** (2026-10-17): the image's glibc 2.43
travels with them (above), so the computed `Depends` no longer pins `libc6 (>= 2.43)`. Until then
they needed Ubuntu 26.04 or newer: only 2 of the bundle's 142 ELF files asked for `GLIBC_2.43`,
the chain ORT's `libonnxruntime.so` and its Python binding.

**aarch64 builds the same three packages.** The arm64 image's chain ORT wheel is
`onnxruntime_webgpu`, which the builder takes like the CPU one. Measured under QEMU on
2026-10-01 with the arm64 `:latest`: the closure, G6 and the self-test passed. The tar.gz
(232 MB) and the deb (190 MB, the same `Depends`) each started once. The AppImage cannot be
proven under `qemu-user`, which cannot load the static-PIE `appimagetool`. CI's arm64 lane
runs on a real `ubuntu-26.04-arm` runner, where it builds and starts it.

**Windows arm64 builds the same three packages, cross, in `:winarm64`.** `Invoke-CiPackaging.ps1
-TargetArch arm64` (empty takes the image's `WINDOWS_TARGET_ARCH`) writes the bundle and the
packages to `dist\windows-arm64`:

- **The wheel:** the pure one. The Cython step compiles for the host, so it is skipped, and no
  host venv is synced either, since the bundle never runs the host's dependencies.
- **The runtime:** the image's target CPython (`C:\runtime\python`), laid out by the host
  interpreter of the same source tree with `PC\layout --arch arm64`.
- **The packages:** `uv pip install --target` with `--python-platform aarch64-pc-windows-msvc`,
  from the host. A dependency with no wheel at all (`antlr4-python3-runtime`) is built by the
  host, so a compiled one would carry x64 binaries; the arch gate refuses those.
- A dependency with no wheel for the target but a pure-Python build goes in as that build
  (`-PureBuild`; since 2026-10-16 pyyaml, which has no `cp315` win_arm64 wheel). The host fetches
  its sdist from the URL in `uv.lock` and checks it against the lock's sha256, builds it with the
  package's switch (`PYYAML_FORCE_LIBYAML=0`), refuses anything but one `py3-none-any` wheel without
  a `.pyd`, `.dll`, `.so` or `.exe`, and adds that wheel's own hash to the requirement, so the
  hash-checked install takes it from `--find-links`, with `--only-binary` for that package: given the
  registry's sdist too, uv builds it rather than take the local wheel (OrchestrANT's first run of
  this, 2026-10-16, measured again in `:latest`). Building the sdist the usual way failed:
  uv resolves build requirements for the target platform too, so the x64 host got an arm64 Cython.
- **Excluded from the lock export:** the PyPI ONNX Runtime and OpenCV. PyPI has no win_arm64
  `opencv-python`, so the image's own cv2 (`C:\runtime\python\Lib\site-packages\cv2`) stands in.
- **The launchers:** compiled with `/clang:--target=aarch64-pc-windows-msvc`.
- **The self-test:** nothing on the amd64 host runs an arm64 binary, so the builder copies
  `Test-PythonAppSelfTest.ps1` next to the bundle. The lane's `windows-11-arm` job then starts
  the bundle and the unpacked zip with it (OrchestrANT's `windows-arm64-cross.yml`). The
  packagers build and sign without starting anything.

Measured in `:winarm64` on 2026-10-01 for OrchestrANT 0.0.29:

- The arch gate passed over 191 PE files, and G6 passed.
- That first `:winarm64` (2026-09-22) still carried the NVIDIA stack: its OpenCV was a CUDA
  build, so the packages were zip 902 MB, MSI 793 MB and MSIX 924 MB. The owner decided the
  same day that `:winarm64` has no NVIDIA, which `:winarm64-nvidia` carries instead.
- With the rebuilt `:winarm64` (2026-10-01, hub 19ab55ff), OrchestrANT's CI run 36876194988
  packed zip 204 MB, MSI 167 MB and MSIX 207 MB. The arch gate passed over 166 PE files, and
  `windows-11-arm` started the bundle and the unzipped package, both reporting `ok`.

## Not yet

- **An MSIX install test.** Server Core cannot install an MSIX, so the package is proven
  unpacked and by its signature; an install needs a client Windows host.
- **flatpak.** The bundle needed glibc 2.43 before it carried its own. org.freedesktop.Platform 24.08 shipped an
  older one; 26.08, the image's runtime since 2026-10-07, ships glibc 2.44 (`ldd --version` in
  it), so that blocker is gone. No flatpak of a bundle has been built yet.
- **Size.** OrchestrANT's core dependencies pull in Cython and matplotlib at runtime.

## Packaging and licence invariants

Rules for the app bundles, DEBs, AppImages and the licence texts they ship. Each item is one rule.

- Wheel unpack/pack transport keeps Python argument boundaries and raw status. Packaging execution keeps best-effort and sudo failure policies separate.
- Native and Python app DEBs use gzip compression and root-owned payloads. Retain both properties when changing their builders.
- Immutable Linux helpers use the shared byte-preserving launcher and AppImage patcher. Retain exact private-payload protection, final staged hashes, safe unique paths and raw worker statuses. Finished consumer packages still require their own binary proofs.
- Linux TAR selection uses the shared bundle resolver and propagates its failure. Keep explicit staged trees, default Flutter paths and the separate Android APK source policy.
- Python DEB discovery rejects a host library with multiple reported package owners. Retain that refusal without assuming it proves architecture or loader selection.
- Shared bundle DEBs must store payload entries as uid 0 and gid 0 even when built by an unprivileged container user.
- Python app bundle copies carry `lib/app-packaging-license.sh` and `lib/log-bootstrap.sh`. Validate the declared project license before resetting the bundle and stage its original text.
- Linux desktop packaging rejects missing or structurally invalid PNG icons. Preserve exact icon bytes and test the packaged result.
- Flutter apps with an Android manifest validate its mipmap launcher reference and every standard-density PNG. The source check does not prove image identity or inspect an APK.
- The native ONNX finalizer stages the checked-out LICENSE and ThirdPartyNotices before deleting its source. Consumers must carry those files with the corresponding native output.
- Cargo license collection retains original files and source provenance. Absent or unreviewed sources fail rather than fabricating notices, and the dependency graph is not proof of linkage.
- Its `--forbid-package` and `--max-runtime-packages` gates fail before staging. The budget counts the live normal-edge tree, never the metadata graph, and both stay off by default.
- Linux directory, TAR and DEB byte checks reject ambiguous or nonregular selected members and failed dpkg transport. Native AppImage file readers share extraction and select the exact text or binary verifier. Copied archive-check suites carry `package_binary_empty_tests.py`. Copies retain `appimage-verification.sh`, `01-core/platform.sh` and both Python verifiers.
- Linux ORT license staging compares every selected native ELF with one wheel, directly or after target-compatible stripping. Copied `stage-ort-wheel-licenses.py` carries `ort_census_probe.py`, and the shell companion carries both package verifiers.
- Explicit native original-byte staging validates every selected library and notice before writing. Replace only unchanged regular files inside the bundle and retain per-file failure/cleanup verdicts.
- GPU AppImages must retain the wheel's unstripped ORT bytes and verify the finished artifact, including both notices. A staged-tree match alone is insufficient.
- Their opt-in shared patchelf wrapper also preserves libmigraphx-ep.so exactly. Its image-byte proof must survive package generation.
- Finished-package ORT trees use `06-packaging/ort-package-proof.sh` for library and notice checks. Keep failures explicit under conditional callers.
- Optional AMD provenance paths stay outside the exact license tree and bind the original image text. Preserve old callers, refusal before overwrite and raw copy failures.
- Its AMD plugin staging/proof APIs also require `ort-runtime-bundle.sh`. Preserve image-identical module bytes, full original license trees and in-tree-provider refusal.
- Linux GPU app bundles require the image's provider in the self-test's available list and a relocatable ELF scan. Packaging retains that requirement, and a separate GPU-host test must require the active provider before distribution.
- Python DEB dependency discovery must prove isolated launcher and sitecustomize startup before omitting preloaded site-package libraries or an unowned preloaded runtime library. Executable `.pth` lines invalidate that proof.
- GPU DEB library-path and Python preload assumptions require generated wrappers for detected runnable ELFs. The BACKLOG item on versioned DEB host-library dependencies records the remaining limits of these assumptions.
- Python DEB ELF dynamic entries, strings and version-needs records must match the loader's file-backed segments, including split segments. Reject ambiguous mappings and section-only mutations.
- Python DEB discovery must not treat a bundled dependency as resolved when its ELF class, byte order or machine differs from its importer. Host scope and ABI-version limits remain open in the BACKLOG item on versioned DEB host-library dependencies.
- Python DEB discovery rejects an unproven earlier external search path before a bundled candidate. Legacy RPATH precedes GPU launcher library paths, while RUNPATH follows them.
- Python DEB version-node minimums come from the host package's symbols file. A missing node, a malformed line or an unversioned symbol without a line fails.
- The GL dispatch libraries stay with the host, never bundled. A DEB declares their packages; a tarball or AppImage needs them on the host.
- Python DEBs without bundled glibc require libc6 >= 2.36 for DT_RELR or its GLIBC_ABI_DT_RELR marker. Reject unrecognized GLIBC_ABI markers rather than understate the host requirement.
- Bundle packagers share scoped facts, bundle copying, desktop/icon staging and artifact verdicts. Invoke renderers unconditionally so Bash errexit remains active.
- Bundles with executable helpers set APP_PACKAGING_BINARY_NAME to their actual application. A declared missing, linked or nonexecutable entry refuses instead of selecting another file.
- Staging directories share literal-root setup. Failed reset or allocation aborts before payload copy and proof.
- Consumer staging suites use the shared stage-directory fixture for AST wiring, stale-byte cleanup and failed allocation. Pass their own reset command and callback.
