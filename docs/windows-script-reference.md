# Windows script reference

Part of [Windows builds](windows-builds.md): the script reference, the pin suite and the test helpers.

## Windows Script Reference

The **authoritative per-script reference** for the Windows lane (update this table,
never a copy). Rows marked **HOST maintenance** run on the build
host, need the stated elevation, and must never run while a build solves.

Scan the list, then read the entry. Grouped by where the script lives; every entry is individually
linkable, and a refusal condition or a trap gets its own paragraph, not a table cell.

- **Chain components — `windows/scripts/build/`**: [`Build-OnnxFromSource.ps1`](#build-onnxfromsourceps1) · [`Build-OnnxGenaiFromSource.ps1`](#build-onnxgenaifromsourceps1) · [`Build-OpencvFromSource.ps1`](#build-opencvfromsourceps1) · [`Build-OpencvGstreamerPlugin.ps1`](#build-opencvgstreamerpluginps1) · [`Build-LitertFromSource.ps1`](#build-litertfromsourceps1) · [`Build-LitertLmBazel.ps1`](#build-litertlmbazelps1) · [`Build-LitertLmFromSource.ps1`](#build-litertlmfromsourceps1) · [`Copy-CudaRuntime.ps1`](#copy-cudaruntimeps1) · [`Build-TvmFromSource.ps1`](#build-tvmfromsourceps1) · [`Build-FfmpegFromSource.ps1`](#build-ffmpegfromsourceps1) · [`Build-GstreamerFromSource.ps1`](#build-gstreamerfromsourceps1) · [`Import-Versions.ps1`](#import-versionsps1) · [`Complete-Container.ps1`](#complete-containerps1) · [`Test-Toolchain.ps1`](#test-toolchainps1) · [`Test-Health.ps1`](#test-healthps1) · [`Test-Container.ps1`](#test-containerps1) · [`Set-TensorrtTree.ps1`](#set-tensorrttreeps1) · [`Copy-TensorrtRuntime.ps1`](#copy-tensorrtruntimeps1)
- **Host setup and maintenance — `windows/scripts/host/`**: [`Install-Vs.ps1`](#install-vsps1) · [`Install-ScoopTools.ps1`](#install-scooptoolsps1) · [`Install-Vcpkg.ps1`](#install-vcpkgps1) · [`Install-RustToolchain.ps1`](#install-rusttoolchainps1) · [`Install-Cuda.ps1`](#install-cudaps1) · [`Install-Tensorrt.ps1`](#install-tensorrtps1) · [`Publish-ShimPatch.ps1`](#publish-shimpatchps1) · [`Install-NewHost.ps1`](#install-newhostps1) · [`Set-Rdna4Gpu.ps1`](#set-rdna4gpups1) · [`Get-HostDockerState.ps1`](#get-hostdockerstateps1) · [`Reset-ContainerStores.ps1`](#reset-containerstoresps1) · [`Sync-DefenderExclusions.ps1`](#sync-defenderexclusionsps1) · [`Repair-WindowsComponentstore.ps1`](#repair-windowscomponentstoreps1) · [`Test-HostSetup.ps1`](#test-hostsetupps1) · [`Set-ContainerdConfig.ps1`](#set-containerdconfigps1) · [`Optimize-HostVhdx.ps1`](#optimize-hostvhdxps1) · [`Initialize-Pwsh.ps1`](#initialize-pwshps1) · [`Update-HostVhdx.ps1`](#update-hostvhdxps1) · [`Clear-DiskSpace.ps1`](#clear-diskspaceps1) · [`Free-BuildDiskSpace.ps1`](#free-builddiskspaceps1)
- **Diagnostics and probes — `windows/scripts/diagnostics/`**: [`Get-DiskUsageReport.ps1`](#get-diskusagereportps1) · [`Measure-BuildWarnings.ps1`](#measure-buildwarningsps1) · [`Test-BuildCopy.ps1`](#test-buildcopyps1) · [`Find-LsmEventHolder.ps1`](#find-lsmeventholderps1) · [`Test-Rdna4LayerLock.ps1`](#test-rdna4layerlockps1) · [`Test-CudaCache.ps1`](#test-cudacacheps1) · [`Invoke-SccacheCudaLlmDeadlock.ps1`](#invoke-sccachecudallmdeadlockps1) · [`Test-GeniexNpuDriver.ps1`](#test-geniexnpudriverps1) · [`Test-ImplibMountWrite.ps1`](#test-implibmountwriteps1) · [`Test-PyavClangToolchain.ps1`](#test-pyavclangtoolchainps1) · [`Test-RustLldLinker.ps1`](#test-rustlldlinkerps1) · [`Get-RichHeaderCensus.ps1`](#get-richheadercensusps1) · [`Test-VsGeneratorClangCl.ps1`](#test-vsgeneratorclangclps1) · [`Test-GstRsPatchUnit.ps1`](#test-gstrspatchunitps1)
- **Reusable modules — `windows/scripts/modules/`**: [`WindowsSourceBuild.Common.psm1`](#windowssourcebuildcommonpsm1) · [`WindowsSmokeTest.Common.psm1`](#windowssmoketestcommonpsm1) · [`WindowsGstPlugins.Common.psm1`](#windowsgstpluginscommonpsm1)
- **Drivers and entry points**: [`Dockerfile.smoke-gate`](#dockerfilesmoke-gate) · [`Dockerfile.publish-gate`](#dockerfilepublish-gate) · [`patches/litert-lm/patch-assert.cmake`](#patcheslitert-lmpatch-assertcmake) · [`Test-SccacheWrite.ps1` + `Invoke-SccacheWriteProbe.ps1` + `Dockerfile.sccache-write-probe`](#test-sccachewriteps1--invoke-sccachewriteprobeps1--dockerfilesccache-write-probe) · [`Test-OpencvVideoBackends.ps1` + `Invoke-OpencvVideoProbe.ps1` + `Dockerfile.opencv-video-probe`](#test-opencvvideobackendsps1--invoke-opencvvideoprobeps1--dockerfileopencv-video-probe)
- **No entry here yet** (counted 2026-09-25; the script's header comment is its reference until one is written): `build/` — `Build-HailortFromSource.ps1`, `Build-IreeFromSource.ps1`, `Build-LitertAll.ps1`, `Build-LlvmFromSource.ps1`, `Build-MediaCoreAll.ps1`, `Build-MediaTvmAll.ps1`, `Build-MigraphxFromSource.ps1`, `Build-OrtAmdgpuEpFromSource.ps1`, `Build-ResourceSampler.ps1`, `Build-TargetCpython.ps1`, `Build-ToolchainAll.ps1`, `Build-TorchApp.ps1`, `Copy-TargetPythonDeps.ps1`, `Debug-LitertlmLink.ps1`, `Export-LitertLmBridge.ps1`, `Install-LlamaCpp.ps1`, `Install-TorchRocm.ps1`, `Test-RocmImage.ps1`, `Test-TargetArch.ps1`, `Write-BundleManifest.ps1`. `host/` — `Clear-SccacheMount.ps1`, `Disable-Sleep.ps1`, `Install-DufsService.ps1`, `Install-Rocm.ps1`, `Install-RustDesk.ps1`, `Install-VulkanLoader.ps1`, `Invoke-BkMaterialize.ps1`, `Invoke-BkWarm.ps1`, `Reset-ContainerLocks.ps1`, `Set-BuildkitdGcpolicy.ps1`, `Set-ElevatedWindow.ps1`, `Set-RustDeskDirectAccess.ps1`, `Set-RustDeskPassword.ps1`, `Start-GeniexServers.ps1`; `diagnostics/` — `Get-HostLsm.ps1`, `Get-LsmWaitObject.ps1`, `Get-LsmWaitstack.ps1`, `Get-SiloProcesses.ps1`, `Invoke-DiagnosticProbe.ps1`, `Invoke-LlvmAarch64Layout.ps1`, `Test-Arm64Prereqs.ps1`, `Test-GpuPassthrough.ps1`, `Test-LayerRename.ps1`, `Test-OnnxTuReplay.ps1`, `Test-OpencvCudaCmdshape.ps1`, `Test-ProcessIsolationCommit.ps1`. Several are described on the page that owns their topic ([`windows-cross-builds.md`](windows-cross-builds.md), [`windows-rocm.md`](windows-rocm.md), [`windows-build-lanes.md`](windows-build-lanes.md), the RustDesk three in [`windows-host-setup.md` § Phase F](windows-host-setup.md#phase-f--remote-access-rustdesk-admin)).

### Chain components — `windows/scripts/build/`

Run inside the build container as chain stages, each invoked by a `*-all` wrapper or directly by
the driver.

#### `Build-OnnxFromSource.ps1`

Ninja+clang-cl build with build.ninja patching and VsDevCmd wrapper (§ ONNX Runtime). On the rocm
spike it also builds the WebGPU static plugin into the chain ORT
([`windows-rocm.md` § ONNX Runtime WebGPU EP](windows-rocm.md#onnx-runtime-webgpu-ep-rocm-lane-spike)).

#### `Build-OnnxGenaiFromSource.ps1`

CMake+clang-cl, bypassing `build.py`: loads VsDevCmd via `vswhere`, clones the git tag, runs
`cmake`/`ninja` directly. The CUDA and DML DLLs, the `ORT_HOME` shim and the configure, tree and ORT
build gates that fail the stage on any ORT not from the chain: § ONNX GenAI above.

llguidance builds on both lanes through GenAI's pinned Corrosion and llguidance commits. Crates live in
`cargo-home` under the source tree, so they leave with it. The cross lane adds its Rust target first. The
stage fails unless `CMakeCache.txt` has guidance on and the lane's Rust target, and the DLL carries
llguidance's C++ guard and a Rust source path. The amd64 smoke runs `genai-guidance-smoke.py`: over
`tiny-genai-model.py`, whose rule never predicts the schema's one answer, only a live mask can pass. It does
not cover a real model or a GPU. On arm64, `Test-Arm64Bundle.ps1` runs the same script on the device, and
`Export-Arm64Bundle.ps1` packs both scripts beside it.

#### `Build-OpencvFromSource.ps1`

Ninja+clang-cl with global SIMD flags. Builds dnn and G-API against the
chain ORT through a header shim, and ends in the ORT build gate (§ OpenCV 5.x above).

#### `Build-OpencvGstreamerPlugin.ps1`

**Standalone GStreamer videoio plugin (backlog #93).** It breaks the circularity without a second
OpenCV pass:

- **The circularity.** OpenCV configures in media-core BEFORE GStreamer exists, so its videoio
  ships with `GStreamer: NO` compiled in, and `cv::VideoCapture(..., CAP_GSTREAMER)` has no backend.
  GStreamer builds in the MERGE stage and needs OpenCV for its own gst-plugins-bad opencv elements
  (the other direction, which works).
- **The plugin.** OpenCV 5 ships `modules/videoio/misc/plugin_gstreamer`, a self-contained CMake
  project that builds `opencv_videoio_gstreamer` as a RUNTIME-LOADED DLL against an INSTALLED
  OpenCV, out of tree, from one source file (`cap_gstreamer.cpp`). videoio's plugin loader
  (`VIDEOIO_ENABLE_PLUGINS` ON by default) picks it up from the directory of `opencv_videoio*.dll`.
- **CONSEQUENCE FOR VERIFICATION, do not "fix" this back:** with the plugin route
  `cv2.getBuildInformation()` KEEPS saying `GStreamer: NO`; that string reflects videoio's
  COMPILE-TIME configuration, and this plugin is loaded at runtime. The authoritative runtime check
  is `cv2.videoio_registry.hasBackend(cv2.CAP_GSTREAMER)` (it attempts the plugin load); the #95
  smoke assertions were updated accordingly.
- **GStreamer detection on WIN32** uses find_path/find_library against `GSTREAMER_DIR`: OpenCV's
  `detect_gstreamer.cmake` does NOT use pkg-config on Windows, so the merge prefix (`C:\runtime`:
  `include\gstreamer-1.0`, `include\glib-2.0`, `lib\*.lib`) is handed over directly. No pkgconfig
  shim needed here, unlike the #94 FFmpeg route.

#### `Build-LitertFromSource.ps1`

Ninja+clang-cl; GPU delegate (Vulkan+OpenCL), XNNPACK, external CUDA delegate. Injects + builds the
TFLite C-API `tensorflowlite_c` shared lib (`WINDOWS_EXPORT_ALL_SYMBOLS` +
`/EXPORT:TfLiteXNNPackDelegate*`) for gst's tflite plugin.

#### `Build-LitertLmBazel.ps1`

**PRIMARY LiteRT-LM builder**: self-installs the pinned bazel + Temurin JDK, builds on Bazel's own
clang-cl toolchain behind an aquery gate, smoke-runs `litert_lm_main.exe` (§ LiteRT-LM).
Neutralizes the base image's Android env/WORKSPACE pollution; patches the WORKSPACE zlib URL to the
GitHub release mirror (zlib.net is flaky). `output_base` stays container-local (wcifs rename
hazard).

#### `Build-LitertWheelBazel.ps1`

The `ai-edge-litert` wheel for the pinned Python with Bazel's clang-cl toolchain, gated and
smoke-tested, then stored in `C:\runtime\wheels`; see § The ai-edge-litert wheel.

#### `Build-LitertLmFromSource.ps1`

**FROZEN FALLBACK** (superseded by the Bazel builder above). Ninja+clang-cl with the v0.14.0
export-bridge patch stack, gated on the breakage so it self-retires when upstream's CMake catches up
(§ Source Patch Policy #7).

#### `Copy-CudaRuntime.ps1`

Runs in the merge's `cuda-runtime-stage`, derived from the toolchain image since #134,
so it re-runs only when the toolchain does. Recursively FLATTENS the CUDA_ROOT/CUDNN_ROOT DLLs into
one dir COPY'd to `C:\runtime\cuda-runtime\bin` on PATH (cuDNN 9 buries DLLs in a CUDA-major
subdir; `bin\arm64` on the cross GPU lane, #176). Hard-gates on `cudnn64_9.dll`; stages an empty dir
and exits 0 when neither root is set (the CPU lanes). Fixes opencv's plugin load in the non-nvidia
merge image.

#### `Build-TvmFromSource.ps1`

Ninja+clang-cl; auto-detects CUDA/Vulkan/LLVM; builds Python wheel; VsDevCmd for MSVC STL headers
(§ TVM).

#### `Build-FfmpegFromSource.ps1`

MSYS2 `make` with `--toolchain=msvc`; loads `versions.env` via `Import-Versions.ps1` for the
centralized `FFMPEG_VERSION` tag pin. `--enable-libonnxruntime`, fail-closed builds and the BtbN
opt-in: § FFmpeg.

#### `Build-GstreamerFromSource.ps1`

Meson+clang-cl with wrap pre-extraction; loads `versions.env` via `Import-Versions.ps1`. Pins meson
to `PY_MESON_VERSION`, carries the DTLS fix for OpenSSL 4, stages the OpenSSL runtime into
`<prefix>\bin` on both lanes, builds `rswebrtc`/`rsrtp` from gst-plugins-rs in phase `8b`, and
checks the shipped `ffi-7.dll` with `Assert-LibffiTypeExport` before the plugin gate
(§ libffi's type exports, § DTLS with OpenSSL 4, § gst-plugins-rs on Windows).

#### `Import-Versions.ps1`

Reads `C:\temp\versions.env` and sets matching process env vars, so Windows build scripts consume
the same canonical versions as Linux.

- **The file** is `windows/generated/versions.env`, which `Build-Buildkit.ps1` writes from
  `linux/scripts/01-core/versions.env` on every run (`Write-WindowsVersionsEnv`): the same
  keys in the same order, minus comments and the Linux-only keys nothing under `windows/` names, so
  a riscv64 or Android pin bump no longer re-keys the base and every stage above it. A Linux-only
  key is one `$script:LinuxOnlyVersionKeyPattern` matches; a key that also says `WINDOWS`, or that a
  Windows script, Dockerfile or mounted Linux file names, always stays, so a gap in the pattern
  costs a rebuild and never a missing pin.
- **Overrides.** A key counts as an explicit override only when its process value differs from its
  Machine value: the base bakes every key into the Machine environment and every container process
  inherits it, so presence alone proves nothing. An override wins the RUN and is also written back
  to Machine, so the image records what it was built with, including the base's own ARG-mirrored
  keys; every other key is refreshed from the file. That is why media stages take pins as
  build-args instead of re-COPYing `versions.env`.

#### `Complete-Container.ps1`

Enables git long paths and sets `core.longpaths` in the final image. Writes the **toolchain
provenance manifest** `C:\toolchain-manifest.json` (why:
§ Toolchain pins and the provenance manifest): pinned inputs with pin-vs-resolved pairs (LLVM,
ninja, nasm, sccache, CMake, Vulkan, Git, Flutter, VS→MSVC toolset, SDK build) plus the floating
ones (lld-link, rustc/cargo, uv, pwsh, openssl, pkg-config) and the OS base digest. Every probe is
best-effort (missing tool → `null`, never a failed layer).

#### `Test-Toolchain.ps1`

Verifies clang-cl, lld-link, WiX, Flutter are present after base setup, and ASSERTS the pinned
versions (clang-cl/ninja/nasm/CMake vs `versions.env`); a silent scoop fallback otherwise surfaces
~2 h into media-core as a patch that no longer applies.

#### `Test-Health.ps1`

Docker `HEALTHCHECK` script: verifies ONNX Runtime DLL, FFmpeg, GStreamer, CMake, clang-cl.

#### `Test-Container.ps1`

Comprehensive container validation, **26** test categories (23 until section 24, Hailo, and section
25, the ORT single-source census, landed in 2026-09; section 26 is the Rich-header gate). Runs INSIDE the final
image, which `windows/Dockerfile` COPYs it into along with the whole `modules` dir. The 26 sections
live here; the assertion harness is in `WindowsSmokeTest.Common.psm1`. The smoke imports
`WindowsContainerImage.Common` for version precedence and VS root discovery. A missing
module fails before section reporting; the final image's modules COPY and the live
smoke mount both provide it. There are no private fallback implementations.

#### `Set-TensorrtTree.ps1`

Bind-mounted into `Dockerfile.nvidia`'s `trt-extract` stage. Renames the extracted tree to
**`current`** so the runtime PATH never spells the pin, WARNS (never fails) on pin-vs-zip drift,
and **fails closed** when neither `bin\` nor `lib\` carries runtime DLLs. Why (backlog #38):
§ TensorRT setup (GPU lane).

#### `Copy-TensorrtRuntime.ps1`

Bind-mounted into `trt-extract` after `Set-TensorrtTree.ps1`. Copies the DLLs the TensorRT plugin EP
loads, and the licence texts, into `C:\tensorrt-runtime`, which the sdk image COPYs as `C:\tensorrt`;
throws when one of the four kinds is missing. With `-TargetArch arm64` the DLLs and the notice go to
`C:\tensorrt-bundle`, which the ORT RUN mounts for the plugin, and the image keeps the notice alone.
§ TensorRT setup (GPU lane).

### Host setup and maintenance — `windows/scripts/host/`

Run on the HOST, most of them elevated. Several refuse while a build is solving, on purpose.

#### `Install-Vs.ps1`

Installs VS Build Tools 18 with ClangCL toolset.

#### `Install-ScoopTools.ps1`

Installs Git (installer) + WiX 7 (dotnet tool, with the wix7 OSMF EULA accepted for the image user),
then via Scoop: 7zip, Vulkan SDK (plus its optional ARM64 component), Flutter, LLVM (plus the
aarch64 compiler-rt builtins from the matching release archive), ninja, nasm, cppcheck, nano, nsis,
uv, nuget, zlib, openssl (plus the arm64 build beside it), pkg-config, CMake, make, gawk.

- Installs **no** Rust (rustup via `Install-RustToolchain.ps1` is the sole provider) and **no** sccache (`Install-RustToolchain.ps1` installs the pinned released zip).
- **PINNED from versions.env: LLVM/ninja/nasm** (`LLVM_WINDOWS_VERSION`/
  `NINJA_WINDOWS_VERSION`/`NASM_WINDOWS_VERSION`, forwarded as Dockerfile ARGs), on top of the
  existing CMake/Vulkan/Flutter/Git pins: an unpinned clang-cl made the base image unreproducible in
  its most load-bearing component. `Test-Toolchain.ps1` asserts all three at base-build time. Why
  pinned, and why the rest float: § Toolchain pins and the provenance manifest.
- **The caveat that the floating rule stops holding for `sccache` once multi-tier caching
  is wired is settled:** sccache is pinned (`SCCACHE_WINDOWS_VERSION`, recorded pin-vs-resolved in
  the toolchain manifest) and no longer comes from scoop.

#### `Install-Vcpkg.ps1`

Bootstraps vcpkg for Windows and installs zlib for both triplets. Its overlay triplets keep the stock
names and name clang-cl, lld-link, llvm-lib and llvm-rc by path, since vcpkg rebuilds `PATH` from vcvars.
The install fails when vcpkg found another compiler, and `Test-Toolchain.ps1` fails a vcpkg DLL with a
Rich header. Run on a host with `-VcpkgDir <scratch> -LlvmBin <LLVM bin> -Triplets x64-windows`.

#### `Install-RustToolchain.ps1`

Installs Rust via rustup WITH the pinned `RUST_VERSION` default toolchain (sole provider;
§ Rust toolchain). A local `file://` dist mirror dodges rustup's downloader deadlock in 2-CPU
containers. Runs Cargokit-shaped asserts, bakes `flutter_rust_bridge_codegen`.

#### `Install-Cuda.ps1`

Installs CUDA + cuDNN at the `versions.env` pins, with post-install verification
(headers/libs/DLLs). `-TargetArch arm64` also stages the Windows-arm64 redist components and cuDNN
into the same root (`lib\arm64`, `bin\arm64`; #176).
The cuDNN verification is a separate step: all three payload classes must be present, even
when each discovery finds only one file. A fixture removes each class in turn to verify failure.

#### `Install-Tensorrt.ps1`

Auto-detects a TensorRT zip in `windows/downloads/` and installs it.
Acquisition checks an explicit path, the staged repo and public download directories, then
tries the NVIDIA URL for the image's CUDA line and target arch. Downloads require the PK ZIP
signature. The archive is checked against the arch's pin, `TENSORRT_ZIP_SHA256` or its arm64
twin. Without a staged archive, a failed
download is fatal; another CUDA line is not tried.

#### `Publish-ShimPatch.ps1`

HOST maintenance (admin, never while a build solves): installs a locally built
`containerd-shim-runhcs-v1.exe` over Stevedore's, keeping `.orig` (stock, written once) plus a
timestamped backup per deployment, and optionally merges env vars into the containerd service
(`-ServiceEnvironment`), since the shim inherits them.

- `-ReportOnly` lists installed binary, backups and env without touching anything;
  `-Restore .orig` / `-Restore .45min` puts a backup back.
- Refuses while `buildctl` or a shim process is alive (the binary is locked).
- Needed because every Stevedore/containerd update silently reverts the patched shim
  (§ The Windows lane as AGENTS.md carried it, [`windows-build-lanes.md`](windows-build-lanes.md)
  § BuildKit/containerd lane and `windows/upstream/`).
- NB: a quiet log is NOT proof it took effect (the shim logs its effective timeout at Debug, which
  does not reach containerd's log). Verify behaviourally with the OpenCV canary.

#### `Install-NewHost.ps1`

HOST bring-up (admin, run `-ReportOnly` first, never while a build solves): the ONE elevated run that
turns a freshly-rebooted Stevedore host into a green `Test-HostSetup.ps1`, its companion below. It
orchestrates the canonical per-concern scripts rather than duplicating them, in this order:

1. Authors the CNI `.conflist` from the LIVE `vEthernet (nat)` subnet (network/prefix+GW derived at
   runtime; no magic subnet literals anywhere).
2. `Set-ContainerdConfig.ps1` (derives the `.conf`, debug flags, teardown env, Defender).
3. `Set-BuildkitdGcpolicy.ps1` + the `BUILDKIT_STEP_LOG_*` step-log env.
4. The patched runhcs shim (§ The Windows lane as AGENTS.md carried it). Without `-ShimPath` it
   BUILDS the env-configurable shim from the owner's fork at a pinned commit (installing Go via
   scoop), then runs `Publish-ShimPatch.ps1` with the teardown env on the containerd service; the
   45min/100min fixed-constant builds are history.
5. dufs: scoops it if missing, starts it, registers the ONLOGON task, sets machine
   `SCCACHE_WEBDAV_ENDPOINT` to the host's LAN IP.
6. The host's `TcpTimedWaitDelay` at 30 s (#179, live after a reboot; `-SkipTcpTimeWait` leaves it).
7. The delegated build-storage maintenance, through `Install-StevedoreMaintenance.ps1 -Apply -Replace`
   for the current user (`-ReportOnly` previews it, `-SkipMaintenance` leaves it). It runs after the
   buildkitd restart, in a child `pwsh`, and a refused setup fails the run.

Idempotent. Every sub-script is called with a HASHTABLE splat: array splatting would bind
`-ReportOnly`/`-ShimPath` by position (the array-splat rule in AGENTS.md).
The dufs step separates executable discovery, server launch, scheduled task registration,
machine endpoint configuration and its HTTP check. Task and endpoint changes share one
report-only/apply decision. A host-free fixture verifies that report mode applies neither
change, never creates the cache directory or launches dufs, and a live launch hides the
process window and retains its arguments.

#### `Set-Rdna4Gpu.ps1`

HOST maintenance (admin): enable/disable the RDNA4 dGPU in Device Manager. `-GpuName` overrides the
RX 9070 XT default; the gate fires for ALL RX 9xxx/R9700 SKUs, so the remedy must reach them too
(added W1). **RE-INSTATED as the RDNA4 build-window workaround** (the "obsolete" verdict is superseded): an enabled RDNA4 dGPU kills every process-isolated
RUN-layer finalize (`ActivateLayer 0x20`, docker/for-win#14977; A/B-proven). Workflow: `-Disable` →
build (display falls back to the iGPU) → default action re-enables. `Build-Buildkit.ps1`'s
`Assert-NoActiveRdna4Gpu` preflight refuses while the dGPU is enabled.
The toggle handles each matching device independently: one failed change does
not skip the others, and the command returns a failed verdict if any failed.

#### `Get-HostDockerState.ps1`

Cross-machine forensics for "works there, fails here": dumps OS build, optional features (DISM API
health; reports "Klasse nicht registriert" when broken), filter drivers, services, engine versions,
docker info, HNS. Writes `out\host-docker-forensics.txt`. Elevation needed for feature/fltmc reads.

#### `Reset-ContainerStores.ps1`

HOST maintenance (admin, never while a build solves): full container-store reset. Stops the
services, RENAMES `C:\ProgramData\containerd`/`buildkitd`/`Docker` to `.bak-<stamp>` (rollback),
restarts clean, re-deploys the GC-policy toml. The docs' last resort for persistent, non-release
hcsshim weirdness; safe on a fresh host (stores re-pull).

#### `Sync-DefenderExclusions.ps1`

HOST maintenance (admin): prints, then applies if missing, the FULL Defender exclusion set for
Windows-container builds: paths (`C:\ProgramData\containerd`/`buildkitd`/`Docker`/`nerdctl`,
`C:\ProgramData\Microsoft\Windows\Containers`, `C:\temp`, `C:\WINDOWS\SystemTemp`) and processes
(dockerd/containerd/buildkitd/nerdctl/CExecSvc/vmcompute). READ the BEFORE output: non-admin cannot
see `Get-MpPreference`, so this is the only proof exclusions were ever applied.

#### `Repair-WindowsComponentstore.ps1`

HOST maintenance (admin, long-running 10-40 min): `DISM /Online /Cleanup-Image /RestoreHealth` +
`sfc /scannow`, re-tests the DISM API (was `Klasse nicht registriert` on the reference-discovered
box), then re-runs the 3-layer probe. The OS-level repair step for hosts where container-layer ops
fail and everything else is clean.

#### `Test-HostSetup.ps1`

The machine-checkable form of `docs/windows-host-setup.md`: run it FIRST on any new machine, and
after any host change. Non-admin. Checks:

- services, `buildctl` reaching buildkitd unelevated, nerdctl presence;
- **BOTH CNI forms** (`.conf` for buildkitd: missing is a FAIL; `.conflist` for nerdctl: missing is
  a WARN), content agreement between them, and subnet-vs-adapter drift;
- the patched runhcs shim **by SHA256** against the hash `Publish-ShimPatch.ps1` recorded at
  install (size only as a fallback, reported as a WARN so "still guessing" is visible);
- containerd teardown env var + debug flags, worker snapshotter + gcpolicy;
- disk headroom **on C: AND the repo/build-context drive**, sccache reachability.

Exit 1 on any FAIL; each failure prints its fix. Defender exclusions are reported UNKNOWN (not
skipped) when unelevated, so their absence cannot masquerade as success. Registry values that do not
EXIST (e.g. the containerd `Environment` value before the first apply) degrade to WARNs, not a
mid-run crash (fixed 2026-08-09: the old `(Get-ItemProperty ...).Environment` threw
PropertyNotFound at line 212 and silently skipped the teardown-env + debug-flag checks,
under-counting the verdict). **Keep it in step with the guide; they are two views of one
contract.** The guide had shipped a broken CNI template for days precisely because prose cannot be
executed.

#### `Set-ContainerdConfig.ps1`

HOST config (admin; never while a build solves: applying restarts containerd and kills in-flight
solves). The containerd counterpart to `Set-BuildkitdGcpolicy.ps1`. It owns the debug-log flags and
the runhcs shim teardown timeout, which live only in the service's registry values because
containerd runs with no `config.toml` here, plus containerd's Defender exclusions, and it derives
the CNI `.conf` from the authored `.conflist`. What each setting is for, and why a script is the
only reproducible way to hold them:
[`windows-host-setup.md`](windows-host-setup.md#c1-permanent-debug-flags-on-containerd--buildkitd-owner-policy).

#### `Optimize-HostVhdx.ps1`

HOST maintenance (admin, never while a build solves): reclaims disk when the checkout/store sits on
a dynamically-expanding VHDX. Kills stale `buildctl`, stops the build services, detaches → compacts
(`Optimize-VHD`) → reattaches read-write in a `finally`, restarts. `-ReportOnly` reports
sizes/guest-fs/reclaim potential without touching anything. Machine-specific values are all
parameters (`-VhdxPath` mandatory, `-Service`, `-BlockingProcess`, `-VerifyPath`, `-LogPath`,
`-Mode`). Warns on ReFS guests, where compaction reclaims ~nothing (measured: 0.2 GB of a possible
254 GB; [`windows-build-lanes.md`](windows-build-lanes.md) § Store GC). When it reports a near-zero
reclaim, `Update-HostVhdx.ps1` is the answer.
The guest report is a separate helper; tests cover both the ReFS warning and an unattached guest
without mounting or compacting a host disk.

The lock-reset and component-store repair scripts share `Test-Elevated`; lock reset still throws
when unelevated, while component-store repair keeps its prompt and exit.

#### `Initialize-Pwsh.ps1`

Installs PowerShell 7 as the FIRST RUN of `Dockerfile.base`, BIND-MOUNTED (no layer). Runs under
Windows PowerShell **5.1** (the SHELL switches to pwsh only after it), so keep it 5.1-safe and do
not use `Invoke-DownloadWithRetry` (no module is mounted that early). Carries its own 3-attempt
retry with an in-loop SHA256 check. Extracted from a 1214-char inline RUN (backlog #27).

#### `Update-HostVhdx.ps1`

HOST maintenance (admin, never while a build solves): reclaims a dynamically-expanding VHDX by
REBUILDING it around its live data, the only reliable reclaim on ReFS guests, where
`Optimize-HostVhdx.ps1` returns ~nothing.

- Creates a fresh dynamic disk, reproduces the source's filesystem/label/cluster size (and Dev
  Drive flag where `Format-Volume -DevDrive` exists), mirrors with `robocopy /MIR /COPYALL`, then
  verifies file count AND byte totals before anything is swapped.
- TWO PHASES on purpose: `-CopyOnly` touches nothing live and is safe with editors/agents still on
  the volume. The swap DETACHES the volume and so requires that no process holds a handle on it (a
  stray detach pulled D: out from under a running session and killed it). It REFUSES
  rather than forces, keeping the verified copy for a later `-SwapOnly`.
- Old disk kept as `.old` unless `-RetireOld`; **no space is reclaimed until it is deleted.** Failed
  swaps roll back to the original disk automatically.
- Parameters: `-VhdxPath` mandatory, `-NewSizeGB`, `-NewVhdxPath`, `-Service`, `-BlockingProcess`,
  `-VerifyPath`, `-ExcludeDir`, `-LogPath`, `-ReportOnly`, `-CopyOnly`, `-SwapOnly`, `-RetireOld`,
  `-Force`. Put `-LogPath` off the volume for swap runs.
- Tree inventory uses `Get-HostMaintenanceTreeStats` for both copy verification and reclaim sizing.
  It returns bytes, file count and access-error count; the VHDX caller compares the copy while the
  reclaim caller keeps its report-only zero-size fallback.

#### `Free-BuildDiskSpace.ps1`

Frees C: through `Clear-DiskSpace.ps1` and checks the chain's 40 GB preflight floor. Report by default; `-Apply` needs an elevated shell. It deletes nothing itself.

```powershell
.\windows\scripts\host\Free-BuildDiskSpace.ps1          # report, exit 2 if C: is below the floor
.\windows\scripts\host\Free-BuildDiskSpace.ps1 -Apply   # elevated shell: delete what the allowlist lists
```

Not covered: a husk the reclaim script keeps (younger than 7 days, foreign owner, named volumes); its report says why. See [windows-host-setup.md § Make space for a chain](windows-host-setup.md#make-space-for-a-chain).

#### `Clear-DiskSpace.ps1`

HOST disk reclaim: **the only sanctioned one; never compose an ad-hoc cleanup command** (2026-08-21
incident: an improvised one went past the container stores into the installed programs and the user
profile, and the host had to be rebuilt by hand).

- **Cleans exactly the regenerable classes**: **unused container layers**
  (`buildctl prune --free-storage`, `docker image prune -f`; the daemon knows what is still
  referenced), **dead `*.bak-<stamp>` store husks** left by `Reset-ContainerStores.ps1`, **user +
  Windows TEMP**, rotated host logs and repo `out/` scratch.
- Works from an ALLOWLIST, never a denylist; **reports by default, `-Apply` is required to delete**;
  every live-directory rule is **age-gated** (`-TempOlderThanDays`, default 7), so nothing in flight
  is touched.
- Plan reporting and daemon advice/prune use separate helpers; the file delete
  loop remains below the `-Apply` and live-build refusals, with protected-root
  and reparse-point checks immediately before each delete.
- `-StoreHusksOnly` selects only `C:\ProgramData\{containerd,buildkitd,Docker}.bak-*`
  directories and disables every daemon report/prune call, even with `-Apply`. It excludes TEMP,
  logs and checkout scratch. Report with this selector first; apply only after checking the list.
  Each husk gets a verdict: delete only when the name stamp is at least 7 days old, SYSTEM or
  Administrators owns it, it is a real directory, its contents are readable and a Docker husk
  holds no named volumes. The report shows `KEEP` and the reason for every other husk.
  `-HuskPath` limits the run to reviewed husks, each still eligible. `-PlanJson` writes the plan as
  JSON for the delegated tasks.
- A husk is deleted node by node by `WindowsHostMaintenance.TreeDelete.psm1`: each junction or
  symbolic link is unlinked, never entered, and the verdict is retaken just before. A failed husk
  delete makes the run exit 1.
- `-KeepGB` uses GiB, matching the build driver's free-space probes. BuildKit's
  `--free-storage` uses decimal MB: the shared boundary conversion rounds up
  `GiB * 1073741824 / 1000000`; 100 GiB becomes 107375 MB, not 102400 MB.
  A successful prune does not prove the target was met: remeasure actual free bytes.
- `-StevedoreOnly` selects a separate daemon-only path: provide matching `-ImageTag` and
  `-ExpectedImageId` arrays for explicit local tags and their full `sha256:` image IDs, and/or
  select `-RegularCache` to prune unused regular BuildKit cache. Matching `-ContainerId` and
  `-ExpectedContainerImageId` arrays select full IDs of stopped containers carrying exactly
  `org.kataglyphis.antfrastructure.disposable=true`; removal uses neither force nor volume deletion.
  Run without `-Apply` to preview;
  after review, repeat with `-Apply` from an elevated shell. For example:

  ```pwsh
  .\windows\scripts\host\Clear-DiskSpace.ps1 -StevedoreOnly -ImageTag 'local/example:old' -ExpectedImageId $reviewedImageId
  .\windows\scripts\host\Clear-DiskSpace.ps1 -StevedoreOnly -RegularCache -KeepGB 100
  ```

  The first command requires `$reviewedImageId` to be the full ID inspected for that tag.
  The second previews a global unused **regular** cache prune; it excludes cache mounts and
  does not remove images. `-KeepGB` is a free-space target, not a deletion limit. The namespace
  and daemon addresses can be selected with `-StevedoreNamespace`, `-ContainerdAddress` and
  `-BuildkitAddress`. The targeted path does not invoke the legacy file or Docker prune.
  It refuses running local clients, running containers in the selected namespace, and BuildKit
  records marked in use. Stop other users and builds before running it: these checks are
  point-in-time observations, not an exclusive lock. Tag IDs are rechecked before removal.
  Operations are not transactional; after a failure, inspect the store and prepare a new plan.
  Removed local tags and cached layers can make subsequent builds require a download or rebuild.
- Fails the WHOLE run if any resolved candidate lands on a protected root (Program Files, Windows,
  ProgramData outside the container stores, user profiles, AppData, drive roots): that means the
  resolution logic is wrong, not that one target should be skipped.
- Skips any other candidate containing a junction/symlink or an unreadable descendant: an
  incomplete traversal cannot prove containment. Rechecks the tree immediately before deletion.
  A skipped or locked candidate remains in place; do not bypass its ACLs or use a different
  deletion tool.
- The **file allowlist excludes sccache/ccache/cargo/uv compile caches** and installed software.
  Daemon GC is separate: its existing unfiltered BuildKit prune can select unused cache mounts;
  use `-StoreHusksOnly` to disable it for husk cleanup. Refuses the destructive half while a build
  looks live unless `-AllowDuringBuild`.
- Parameters: `-Apply`, `-KeepGB` (buildkit free-space target, default 100), `-TempOlderThanDays`,
  `-AllowDuringBuild`, `-NoDaemonPrune`, `-StoreHusksOnly`, `-HuskPath`, `-PlanJson`,
  `-StevedoreOnly`, `-ImageTag`, `-ExpectedImageId`, `-ContainerId`, `-ExpectedContainerImageId`,
  `-RegularCache`, `-StevedoreNamespace`, `-ContainerdAddress`, `-BuildkitAddress`.
- For agent operation, use the delegated entrypoints: `Invoke-StevedoreMaintenance.ps1` reads
  and reclaims without elevation, `Install-StevedoreMaintenance.ps1 -Apply -Replace` installs or
  upgrades in one elevated step, and `Remove-StevedoreMaintenance.ps1` revokes. The installed
  tasks run this script as SYSTEM. The [delegated maintenance runbook](windows-stevedore-and-docker.md#delegated-maintenance-and-new-hosts)
  defines the reclaim ladder, the husk rules, setup, acceptance, logs and revocation.
- Enforced from outside the script too, by the `PreToolUse` guard in
  `.claude/hooks/guard-destructive-deletes.ps1`; behaviour pinned by
  `windows/scripts/tests/Guard.DestructiveDeletes.Tests.ps1`.

#### `Invoke-BuildCachePrune.ps1`

Regular BuildKit cache prune to a free-space target, through `Clear-DiskSpace.ps1`. Report-only unless `-Apply`.

- `-TargetGiB` is required, with no default: a target is a decision, and the 100 GiB default of `Clear-DiskSpace.ps1` must not be taken by accident.
- The report lists unused, non-shared regular records, least recently used first, until their total covers the gap to the target. It is an estimate; buildctl makes the final choice.
- `-Apply` needs an elevated shell. The log goes to `logs\windows-host\build-cache-prune-preview.txt` or `...-apply.txt`; the matching `.done` file is written last, with `ok`, `ABORTED: <reason>` or `interrupted`.

```pwsh
.\windows\scripts\host\Invoke-BuildCachePrune.ps1 -TargetGiB 56          # report only
.\windows\scripts\host\Invoke-BuildCachePrune.ps1 -TargetGiB 56 -Apply   # elevated shell
```

#### `Get-StevedoreImageInventory.ps1`

Lists the Stevedore images of the `buildkit` namespace, read-only, so you can choose what `Clear-DiskSpace.ps1 -ImageTag` may remove. It deletes nothing.

- It needs an elevated shell: the containerd pipe is closed to non-admins.
- Newest first. Each row shows the full image ID, which `-ExpectedImageId` binds to. Untagged images show as `<none>:<none>` and are counted in the header, because `-ImageTag` cannot name them.
- The log goes to `logs\windows-host\stevedore-images-<stamp>.txt`; the matching `.done` file is written last.

```pwsh
.\windows\scripts\host\Get-StevedoreImageInventory.ps1   # elevated shell
```

### Diagnostics and probes — `windows/scripts/diagnostics/`

Read [`windows-build-invariants.md`](windows-build-invariants.md#when-a-probe-says-the-product-is-broken-suspect-the-probe-first)
before trusting any verdict here: three probes lied before one told the truth.

#### `Test-ImplibMountWrite.ps1`

Replays the failing nanobind import-library link on the IREE cache mount: the real object files, the attribute variants and the junction variant. It runs in `windows/Dockerfile.implib-probe`, the only probe Dockerfile besides `Dockerfile.probe` that can share the media-tvm RUN's cache id. Run it with `Invoke-DiagnosticProbe.ps1 -Dockerfile Dockerfile.implib-probe -BaseImage local/kataglyphis:bk-windows-toolchain`, and never while a chain runs. It has no unit test: its `[ OK ]` and `[FAIL]` lines are the verdict. It reproduces the mount write; the chain run proves the fix ([its failure](windows-compile-failures.md#lld-link-error-no-such-file-or-directory-on-a-binding-dlls-import-library)).

#### `Test-PyavClangToolchain.ps1`

Runs the FFmpeg script's `Get-PyavCompilerEnvironment` and `Assert-LldLinkedModule` on the host, with the clang-cl that Visual Studio's Build Tools ship. A setuptools extension builds with clang-cl and lld-link, imports, and passes the gate; an arm64 object comes out as `0xAA64`. It links arm64 only where the ARM64 MSVC libraries exist, and says so when it skips that. It does not cover sccache, Cython output or FFmpeg's headers; the chain's PyAV step does. Run it with `pwsh -File windows/scripts/diagnostics/Test-PyavClangToolchain.ps1`; its `VERDICT` line is the result.

#### `Test-RustLldLinker.ps1`

Builds a Rust bin, a cdylib and a build script with `lld-link` as cargo's linker, as `Dockerfile.base` sets it, outside a VS dev shell. It passes when every output runs and none carries MSVC's Rich header. `-Linker link.exe` is the control run, and it must fail. It does not cover arm64, sccache or C code that cc-rs compiles. Run it with `pwsh -File windows/scripts/diagnostics/Test-RustLldLinker.ps1`; its `VERDICT` line is the result.

#### `Get-RichHeaderCensus.ps1`

Counts every `.exe`, `.dll` and `.pyd` of an image outside `C:\Windows` by tree, split by whether MSVC's `link.exe` wrote a Rich header, and lists each file that has one. It says which binaries the chain still links with MSVC and which come prebuilt. It reads no static libraries or object files. Run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Get-RichHeaderCensus.ps1 -BaseImage docker.io/local/kataglyphis:bk-winamd64 -VerdictPattern '^CENSUS done' -LogName rich-census.log`; the `CENSUS` and `RICH` lines are in that log.

#### `Test-VsGeneratorClangCl.ps1`

Builds an exe and a DLL with CMake's Visual Studio generator and no toolset, as Flutter runs it, once plain and once under a `Directory.Build.rsp` with `/p:PlatformToolset=ClangCL`. The plain outputs must carry MSVC's Rich header; the rsp outputs must come from the image's clang-cl and lld-link and carry none. It does not build Flutter's own project files. Run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Test-VsGeneratorClangCl.ps1 -BaseImage docker.io/local/kataglyphis:bk-winamd64 -VerdictPattern 'VSGEN' -LogName vsgen-clangcl.log`.

#### `Test-GstRsPatchUnit.ps1`

Proves the gst-plugins-rs patches in the media-merge image. It applies every patch in `windows/scripts/patches/gst-plugins-rs`, then runs the lib tests of each fix's crate (`gst-plugin-rtp` or `gst-plugin-webrtc`) once per fix with only that fix's file reverted: exactly that fix's tests must fail, on assertions. When a fix's test module sits in the fixed file, the reverted file keeps that module. A last run of each crate with every fix must pass every test, with no warnings in the changed files. On a cargo error it prints the first error with its `Caused by` chain. It runs in `windows/Dockerfile.probe`; run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Test-GstRsPatchUnit.ps1 -BaseImage docker.io/local/kataglyphis:bk-windows-media -VerdictPattern '\[unit\]' -LogName gst-rs-patch-unit.log`. It does not cover the sender's answer to a keyframe request, the signaller's websocket send loop, nor the pipeline. The failures it proves: [the keyframe wait](windows-media-failures.md#vp8-loopback-decodes-nothing-rtpvp8depay2-starts-without-a-keyframe), [the swallowed EOS](windows-media-failures.md#the-vp8-smoke-consumer-never-ends-rtpbasedepay2-swallows-the-downstream-eos) and [the signaller's teardown race](windows-media-failures.md#signalling-error-error-send-failed-because-receiver-is-gone-after-the-loopbacks-eos).

#### `Get-DiskUsageReport.ps1`

Read-only report of where the space on C: goes: drive totals, top folders, container stores,
VHDX sizes, shadow copies and the WinSxS analysis. Run it elevated; `-OutFile` writes the report
to a file, `-SkipDism` skips the slow WinSxS step. It deletes nothing. The procedure and the
protected roots are in [windows-disk-usage.md](windows-disk-usage.md).

#### `Measure-BuildWarnings.ps1`

Counts compiler warnings in a build log grouped by diagnostic family; `-Baseline` prints the four
known upstream floods against their pre-suppression counts with a verdict per family. Run it after a
chain to PROVE the targeted `-Wno-` flags (OpenCV/ONNX/TVM) and IREE's
`_SILENCE_NONFLOATING_COMPLEX_DEPRECATION_WARNING` still earn their place: 16 % of one chain log was
upstream warnings, and buildkitd clips a RUN step at 2 MiB, then deadlocks it.
The baseline renderer is separate from the streaming count; it still folds
`-Wdeprecated-copy-with-user-provided-copy` into the deprecated-copy flood.

#### `Measure-WarningStream.ps1`

Streams a build log in bounded batches, counts clang and MSVC warning classes,
and keeps the first signal lines after removing BuildKit's progress prefix.
The parser and summary are separate so the diagnostic can be checked with
strict complexity limits; its fixture covers both the counts and CLI output.

#### `Test-BuildCopy.ps1`

The committed build probe (assets `windows/scripts/diagnostics/probe-build-copy/`):
`FROM servercore` + `RUN` + `COPY`, BK lane exporting `type=image,...,unpack=true` (the real lane's
output path), per-lane exit codes. `-Heavy` adds the heavyweight-RUN finalize lane (the shape the
RDNA4 interaction kills), `-Docker` the classic-builder lane. **Run `-Heavy` before trusting a new
Windows host**: only a `-Heavy`-green verdict counts (light lanes stayed green while the chain died,
2026-08-10). No admin.
The module-free versions.env reader only passes a digest-pinned base when both the LTSC and
base digest fields exist. BuildKit and classic docker obtain their different base-argument
forms from the same resolver; a fixture checks both forms and incomplete pins.

#### `Find-LsmEventHolder.ps1`

The elevated silo diagnostic finds the LSM thread in a new container, reads the waited event
handle from R10, then reports every process holding the same kernel object. Discovery is a
separate step so a fake debugger fixture checks thread binding and the no-silo refusal without
starting a container. Its stack capture shares the debugger transport with the silo-process
diagnostic; the fixture checks the exact command and saved-log path. See [the LSM failure mode](failure-modes.md) for why the first service
process wait is misleading.

#### `Test-Rdna4LayerLock.ps1`

RDNA4 layer-lock A/B (ELEVATED): probes RUN-layer finalize with the dGPU enabled, then disabled
(auto re-enables in a finally). Verdicts: GONE / PRESENT / INCONCLUSIVE. **Re-run after every
Adrenalin or Windows update**: a GONE verdict is the signal to retire the toggle workflow +
`Assert-NoActiveRdna4Gpu` gate (docker/for-win#14977 tracked upstream).

#### `Test-CudaCache.ps1`

CUDA-cache probe (non-admin, ~2 min, safe beside a live build): a tiny buildctl solve FROM the local
toolchain image compiles one `.cu` TWICE through sccache against the live WebDAV endpoint. Exit 0
only when the first compile MISSED (a per-run nonce in code; a comment nonce is stripped by preprocessing)
and the recompile HIT (per-component: CUDA/Device/PTX/CUBIN), which only a store write can serve.
Verified 2026-08-10 (4/4 hits, 4 objects on disk) and 2026-11-06 on `bk-windows-toolchain-nvidia` (4 misses, 4 hits). **Run after every sccache bump**: the launcher's
value rests on this property.

#### `Invoke-SccacheCudaLlmDeadlock.ps1`

**Obsolete since 2026-08-18.** It reproduced the sccache nvcc server deadlock for
mozilla/sccache#2808 by setting `SCCACHE_REPRO_CUDA_LLM=1`, which made `Build-OnnxFromSource.ps1`
skip patch 006 so the sccache CUDA launcher stayed on for `onnxruntime_providers_cuda_llm`. Patch 006
and that knob were retired: the fused_moe family goes through the launcher on every
build, and the ARG stays declared in `Dockerfile.media-builder` only so old commands do not silently
no-op; nothing reads it. #2808 is closed, fixed in the sccache 0.18.0 release this lane pins
([`upstream-windows-patches.md`](upstream-windows-patches.md)). A run today is an ordinary `-Gpu`
media-core rebuild. It still refuses to start while another `buildctl` is running.

#### `Test-GeniexNpuDriver.ps1`

Diagnoses why GenieX's Hexagon NPU path fails on a Snapdragon X Windows host. Checks the **active**
CDSP `libcdsprpc.dll` (matched to the Hexagon NPU device's installed driver version; the DriverStore
keeps stale copies that would otherwise produce false verdicts) for the `dspqueue_*` symbols GenieX
v0.5.0's bundled llama.cpp `ggml-hexagon` backend dlsyms. A driver predating 2026 exports only the
legacy FastRPC API and fails with `ggml-hex: failed to dlsym dspqueue_create` /
`Device 'HTP0' not found`. Reporting only; never throws on a negative result. See
[`geniex-local-ai-setup.md`](geniex-local-ai-setup.md) § The NPU problem.
Active-copy discovery is isolated from the symbol report. A fake PnP and DriverStore fixture
checks version matching and preserves the advisory result when discovery fails.

### Reusable modules — `windows/scripts/modules/`

Consumer-facing PowerShell API. Never delete on a "zero references" audit: other Kataglyphis repos
import these.

#### `WindowsSourceBuild.Common.psm1`

Reusable build helpers: `Invoke-GitClone`, `Invoke-CmakeConfigure`, `Get-SourceBuildVersion`,
`Get-CudaRoot`, `Enter-VsDevCmdEnvironment`, `Invoke-SourcePatch` (idempotent, reverse-check,
patch.exe fallback), `Edit-CppKeywordAlternatives`, `Update-NinjaFile`,
`Initialize-SourceBuildEnvironment`, `Initialize-ToolchainPythonEnvironment`, `Get-GpuEnvironment`,
`Resolve-TensorRtRoot`, `Get-WindowsTargetSimdFlags`, `Get-WindowsTargetKernelSimdFlags` (the
arch-agnostic pair that replaced `Get-WindowsX86SimdFlags`/`Get-WindowsX86Avx512Flags`, deleted
2026-08-26). This facade is mounted into all 11 media RUNs, so single-consumer helpers live on the
leaf modules instead: `Write-AssembledWheelDistInfo` and `Get-PyprojectDependencies` moved to
`WindowsTvm.Common.psm1`, their only caller being `Build-TvmFromSource.ps1`.
`Invoke-CmakeConfigure` assembles base, optional CUDA and cross/ROCm arguments in
separate phases; caller definitions retain their final override position.

#### `WindowsSmokeTest.Common.psm1`

Smoke-test assertion harness, extracted 2026-08-08: counters plus `Initialize-SmokeTestRun`,
`Get-SmokeTestSummary`, `Assert-Test`,
`Assert-CommandExists/FileExists/DirectoryExists/ArtifactPresent/NativeLinkRun/DllLoads/EnvVarSet`,
`Skip-Test`, `Write-TestHeader`. **Call `Initialize-SmokeTestRun -ExitOnFirstFailure:$ExitOnFirstFailure`
before the first assertion, and read counts via `Get-SmokeTestSummary`.** The module has its own
session state, so `$script:passed` read from a caller resolves to a different, always-zero variable,
and a script parameter is invisible to the module. Both failure modes are silent, which is why they
are unit-tested.

`Get-MsixArchiveInfo -Path <msix>` returns the parsed `AppxManifest.xml` and archive entry names
for installer smoke assertions. It closes the ZIP and reader on every exit and throws for a
missing or malformed manifest; callers keep their own identity and payload checks.

#### `WindowsGstPlugins.Common.psm1`

The mandatory GStreamer plugin CONTRACT (§ Mandatory GStreamer plugins and
[windows-build-invariants.md](windows-build-invariants.md)):

- `Get-RequiredGstPlugin`: libav/opencv/onnx/webrtc/nice/tflite, WebRTC's
  dtls/srtp/sctp/rtpmanager/openh264 and the gst-plugins-rs rswebrtc/rsrtp, with per-plugin
  detection mechanism and rationale.
- `Get-GstRustCargoPlan`: the cargo build of the `cargo` entries.
- `Invoke-GstWebRtcLoopback`: the smoke test's webrtcsink to webrtcsrc run.
- `Write-PkgConfigFile`, `Get-LibraryLinkName`, `Assert-PkgConfigModule` (presence AND
  `-MinimumVersion` floors; `pkg-config --exists` alone passes on a `.pc` whose version field is
  empty).
- `Invoke-GstRustPatchFolder`: applies every `*.patch` in `windows/scripts/patches/gst-plugins-rs`
  in name order. The build and its unit probe call it, so both apply the same set.

Merge-stage only, deliberately NOT in `WindowsScripts.Shared.psm1` (why:
§ Mandatory GStreamer plugins).

#### `WindowsFolderList.Common.psm1`

`Get-FolderListFile` returns the files of a folder that match a filter, in name order.
It throws when none match, because Git keeps no empty folder: an empty list means the
list never shipped. The gst-plugins-rs patch folder and the rocm-checks folder use it.
The media-merge image and the arm64 bundle carry it beside `WindowsGstPlugins.Common.psm1`.

#### `WindowsRocmMarker.Common.psm1`

`Read-RocmFeatureMarker` reads the `KEY=value` lines of a rocm-lane `ROCM-FEATURES.txt` into
a hashtable, or returns `$null` without the file. It parses lines itself: `ConvertFrom-StringData`
reads a backslash in a path value as an escape. The TVM and ORT rocm-checks share it.

#### `WindowsHostMaintenance.Common.psm1` record helpers

`Get-HostOptionalValue` reads a member that may be absent. Under StrictMode a missing member
throws, and a BuildKit step container's `Config` has no `Labels` member at all. It returns an
array value whole. `Assert-HostDistinct` refuses a path list with a repeat in any letter case,
as Windows compares paths; the store-husk selection and the installed manifest use it.

### Drivers and entry points

The top-level scripts a human or CI actually invokes.

#### `Dockerfile.smoke-gate`

*`windows/`*

Not a script: the automatic verification stage (backlog #44), solved against the finished image as
the last step of every BK chain, on **both lanes** since 2026-08-24 (arm64: its own floors, 76/20).
Runs a buildctl solve rather than `nerdctl run`, because containerd's pipe is admin-only while the
driver is non-admin. Invokes the test **through `entrypoint.cmd`** and **bind-mounts** the current
script + modules; why both: § Smoke Testing. Knobs: `-SkipSmokeGate`, `-SmokeMinPassed`,
`-SmokeMaxSkipped`.

#### `Dockerfile.publish-gate`

*`windows/`*

Not a script: the publish gate. `Invoke-BkPublishGate` solves it `-NoOutput` at three
points of every lane, the last one before any export or push, and **`-SkipSmokeGate` skips none of
them**. Its one RUN bind-mounts `WindowsImageEnv.Common.psm1` and runs `Assert-ImageEnvPublishable`,
which fails when the image's environment (the config ENV plus the Machine and User registry scopes)
carries a build-host sccache variable or an RFC1918/link-local address. No ARG after FROM and no
entrypoint, so the environment it grades is the one that ships. The three points, why it exists and
what it cannot see:
[`windows-build-resources.md` § What the published image carries](windows-build-resources.md#what-the-published-image-carries).
Tests: `ImageEnv.PublishGate.Tests.ps1` (the matcher against
`linux/scripts/tests/image-env-cases.json`, one mutant per rule, and the driver's call order).

#### `patches/litert-lm/patch-assert.cmake`

*`windows/scripts/`*

`patch_replace_required` / `patch_regex_replace_required`: replace-with-verification for the CMake
source patchers (backlog #56). They `FATAL_ERROR` when a pattern matched NOTHING, instead of the old
bare `string(REPLACE)` + unconditional "Patched …" message that let an upstream reformat silently
restore a fixed defect. Lives INSIDE `litert-lm/` because the Dockerfile COPYs that directory
specifically. Enforced by `Patches.CmakeNoOpGuards.Tests.ps1`; a legitimate non-source replace opts
out with a `patch-assert-exempt` marker + reason.

#### `Test-SccacheWrite.ps1` + `Invoke-SccacheWriteProbe.ps1` + `Dockerfile.sccache-write-probe`

*`windows/scripts/`, `windows/`*

Reproduces the sccache **cache-write** environment in ~2 min instead of a 90-min media build
(backlog #99): same cache-mount ids, same sccache settings (the endpoint as a secret mount since
2026-10-20, like the real stages, passed through `Invoke-DiagnosticProbe.ps1 -Secret`; the chain an ARG;
[`windows-build-resources.md` § What the published image carries](windows-build-resources.md#what-the-published-image-carries)),
then a configuration matrix (`disk-only`, `disk-mounted-subdir`, `disk-plaindir`,
`multilevel-mounted`, `multilevel-plaindir`, `webdav-only`), raw filesystem tests, a process-spawn
matrix, a bisect of the cache root, serial-vs-parallel and path-length sections.

- **Run it against the REAL base image**
  (`-BaseImage local/kataglyphis:bk-windows-media-core-ffmpeg`), not the toolchain default.
- **Health warning:** it reproduces the ENVIRONMENT but not the FAILURE. Every configuration it
  blessed then failed in a real build, so treat its verdicts as hypotheses to test in a build, never
  as clearance.
- `PROBE_NONCE` + a `probe complete` marker check exist because an unchanged script gives
  `#6 CACHED` and silently replays an old verdict; `--no-cache` is not the alternative (it empties
  cache mounts, #96).

#### `Test-OpencvVideoBackends.ps1` + `Invoke-OpencvVideoProbe.ps1` + `Dockerfile.opencv-video-probe`

*`windows/scripts/`, `windows/`*

Asks a BUILT media image what video backends OpenCV actually has (backlog #93-#95): prints the
`Video I/O:` block, runs the three #95 assertions, and shows `videoio_registry.getBackends()` beside
them. ~4 s against a built media-core image, versus a full chain rebuild. Pass
`-BaseImage local/kataglyphis:bk-windows-media-core` (or `-opencv`): the script's default, the
`-ffmpeg` intermediate, has carried no OpenCV since #94 moved OpenCV after FFmpeg, which is what let
the #95 guards be watched FAILING on the real artifact before the fixes landed. Same two safeguards
as the sccache probe: `PROBE_NONCE` (a re-run with an unchanged script otherwise gives `CACHED` and
replays an old verdict) and a `probe complete` marker check. `--no-cache` is not the alternative, it
empties cache mounts (#96).

## Why the pin suite runs on a Windows runner, under Pester 3.4.0

Written here once because three consumers each carried a 40-line copy of it in their own
`submodule-pins.yml`, and they had begun to disagree.

- **Windows runner.** `.github/actions/run-pester-suite` installs **Pester 3.4.0** by default, the
  dialect BeschleunigerBallett's Windows lane pins, and 3.4.0 is a Windows PowerShell-era module.
  So the lane needs a **Windows** runner, not one of the cheaper `ubuntu-26.04` ones the rest of the
  Linux jobs use.
- **The suite is version-agnostic**: `shared/windows/tests/Submodule.Pins.Tests.ps1` asserts with
  `throw` rather than `Should`, verified under both 3.4.0 and 6.1.0. The action runs Pester 5.0.0 and
  later through a Pester configuration, so a caller may pass `pester-version: '6.2.0'`. The lane can
  then move to a cheaper runner; the workflow's `pester-version` and `runner` inputs are the switch,
  and nothing else has to change.
- **The label is `windows-2025`, pinned**, not `windows-latest`. The alias resolves to windows-2025
  today, so pinning is a no-op right now; a future repoint would swap the OS image, and with it the
  Windows PowerShell 5.1 that Pester 3.4.0 needs, under a green build with no commit to blame.

The hub's `submodule-pins.yml` is `workflow_call`-able, so a consumer calls it with `uses:` and
inherits all of the above instead of restating it:

```yaml
jobs:
  pins:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/submodule-pins.yml@develop
```

## Reusable module: WindowsContainerBuild.Reuse

`windows/scripts/modules/WindowsContainerBuild.Reuse.psm1` packages the container-reuse pattern so
consumers do not each reinvent it. Consumers resolve it ANTfrastructure-first with a vendored
fallback (see BeschleunigerBallett's `scripts/windows/Resolve-BuildModule.ps1`).

- `Invoke-ContainerBuild` - the entry point: runs a consumer's build command in the image over the
  tar pipe (default) or a bind mount (`-UseBindMount`) and returns a result object. `-InboundItems`
  (default `.`) remains the explicit top-level item list. `Invoke-RepoContainerBuild.ps1` accepts
  `-ExcludeRootEntries` and `-ExcludeRootPatterns`, calls `Get-ContainerInboundItems`, and fails
  before Docker when no root entry remains; root-only skips do not become recursive tar patterns
  (`windows-container-build-performance.md` § Transport A). `Resolve-ContainerBuildCommand`,
  `Get-ContainerEnvArgs` and `Get-SccacheContainerEnv` are its exported helpers.
- `Get-ReusableBuildContainer` - reuse/start/recreate a named build container, recreating it when
  the image ID changes. Returns whether an existing container was reused.
- `Copy-IntoBuildContainer` / `Copy-FromBuildContainer` - tar-pipe transfers with exclusion support
  (mandatory for deep paths; one over-long path aborts the whole transfer).
- `Remove-StaleContainerSources` - prune non-build directories from a reused workspace (tar
  extracts over the tree but never deletes).
- `Initialize-ContainerPwsh` - ensure PS 7 exists in a running container (scoop install fallback).
- `Test-BuildArtifactsDelivered` - throw when a green build produced no executables or the outbound
  transfer silently delivered nothing.
- `Resolve-DockerExe`, `Get-ContainerIsolationArgs`, `Test-ContainerBindMount`,
  `Remove-BuildContainerSafe` - docker discovery, isolation args, bind-mount probing,
  wcifs-tolerant removal.
- `Wait-ContainerExit` - wait on the CONTAINER's state and return the exit code it really had,
  instead of trusting the docker client. The CLI intermittently drops its pipe mid-run while the
  container keeps building, and the client then reports a failure that did not happen: the same
  lost-exit-notification family as the 2026-09-01 `tearDownTimeout` finding, one layer up.
  Upstreamed from OxidANT's Stevedore lane, which had hand-rolled it.

**`Wait-ContainerExit` applies only to a container whose MAIN process is the workload**:
`docker run --name`, and never `--rm`, because `--rm` has the daemon delete the container (and its
exit code) the instant it exits.

- So `Invoke-ContainerBuild`'s **bind-mount** transport names its run and removes it itself, on
  success only: a failed or timed-out run keeps the container so the `docker logs` advice in its
  error stays runnable, and a leftover name that cannot be freed gets a unique fallback instead of a
  false green (`windows-container-build-performance.md` § Reusable implementation).
- The **tar-pipe** transport cannot use it: its reusable container's main process is a 7-day
  `ping`, so `State.Status` reads `running` whatever an exec'd build did. There a non-zero
  `docker exec` is classified against the container's state instead, so "the container died under
  the build" is no longer reported as a build error to hunt in the log.

**Docker's output goes to the host, never into a function's result.** Consumers call
`$null = Invoke-ContainerBuild ...`, and the build's `docker exec` (tar pipe) and `docker run` (bind
mount) wrote their stdout into the function's output, so that one `$null =` swallowed every line of
a failing CI build, including the sccache failure that made CMake call clang-cl broken. Every docker
call whose output nothing consumes now ends in `| Out-Host`; `$LASTEXITCODE` still reads the docker
client's exit code after the pipe, and the function returns its result object alone.
`ContainerBuild.Output.Tests.ps1` holds the class guard (an AST scan for any unconsumed
`& $DockerExe` pipeline in the module) and a child-session check that a discarded result still
prints the build.

**The host's sccache remote tier is forwarded at run time.** The image no longer
carries `SCCACHE_WEBDAV_ENDPOINT`, so `Invoke-ContainerBuild` adds this host's endpoint and chain to
`-CacheEnv` as `-e` entries unless the caller set them (`''` opts out):
[`windows-build-resources.md` § The build host's remote tier, at run time](windows-build-resources.md#the-build-hosts-remote-tier-at-run-time).

### Shared executable lookup

`WindowsScripts.Shared` exports `Resolve-BuildExecutable`, used internally by both
`WindowsAppRunner.Common` and `WindowsTesting.Common`. Each caller supplies its own
ordered directories. The app runner searches the root and `bin` first, then
`bin/<configuration>` and `<configuration>` for each requested configuration; direct
hits return a resolved path. The test runner searches the root, Debug, Release,
RelWithDebInfo and additional directories; direct hits retain the caller's path.
Both then search recursively and return null on a miss. Vendoring the app runner
also requires `WindowsScripts.Shared.psm1` beside it; both callers import the shared
module without `-Force`.

`Executable.Lookup.Tests.ps1` checks those orders, path forms, recursive fallback
and absence using empty files. Its `-Standalone` mode runs these four cases with
an explicit count and exit status. It starts no application and proves no Windows
binary can run. Mutation checks reverse the candidates, remove app normalization
and remove recursion; each must fail the suite.

## Structural test AST helpers

Directory fixtures forward optional callback arguments after their root without
flattening nested objects. Git fixture commits remain silent by default;
`Add-TestGitCommit -PassThru` returns the full committed identity for source tests.

Source-wiring suites share `Get-TestScriptCommandMap` for required command
cardinality, optional text selection, and caller-selected order and unconditional
checks. It preserves the original AST nodes for argument binding and delegates
scope/order assertions to `Assert-TestAstCommand` and `Assert-TestAstOrder`.
The ONNX, Torchvision, Python bundle and shared call-assertion callers retain their distinct policies.

`Uv.CensusPath.Tests.ps1` runs the same three checkout, copied-image and missing-census
cases under Linux and Windows. Its Dockerfile destination mapping recognises either
trailing separator after host path conversion. It shares the wheel-store tree with
the native sync suite through `WindowsUv.ChainFixtures.psm1`; all native sync cases
remain discovered. The inherited-twin mutation and directory-mapping mutation run
the complete portable suite through `Invoke-HarnessSuite.ps1`. These tests inspect
paths and stub interpreter replies; they do not prove real uv, Python or inference.

`WindowsTorchRocm.RefusalFixture.psm1` shares the original refusal assertion with
native installer cases and the portable `Torch.Rocm.Refusal.Tests.ps1` control.
The control requires the failing status, complete normalized reason and absent
download cache, and proves each guard separately. Its mutation runs this complete
portable suite; all installer and batch execution cases remain in the native suite.
Copied fixtures carry `TestHarness.psm1` and its companions with the assertion module.

`WindowsHarness.CallAssertions.psm1` shares sequence comparisons, recorded argument
projection and source call-order checks. It imports `TestHarness.psm1` unforced;
copied suites carry both modules and the harness's existing companions.
`Assert-TestSequence` compares the complete count and every ordered value.
`Assert-TestRecordedArguments` preserves the selected argument boundaries and
caller projection. `Assert-TestScriptCallOrder` requires one call per selected
name, checks their source order and retains the selected call's exact wiring
and optional unconditional verdict. These assertions inspect records and source;
they do not execute the inspected script or prove a native build. Negative controls
and mutation recipes cover lost counts, values, selected arguments, order and uniqueness.

`TestHarness.psm1` owns file/snippet parsing, exact command-name queries and static
parameter binding. `Get-TestAstCommands` includes nested scopes; callers retain
their lane/ancestor checks. `Get-TestAstFunction -Name` and `Get-TestAstAssignment -Left`
select definitions by name and assignments by their left-hand text, such as `'$script:x'`,
nested scopes included. `Get-ScriptFunctionDefinition` lifts the first such definition.
`Get-TestScriptCommands` combines file loading and a
command query. `Get-TestCommandArguments` returns the original argument source,
including quotes, rather than evaluating it. `ConvertTo-TestScriptParseResult`
returns the validated AST and lexer tokens from one parse, so comment-aware scans
cannot inspect declarations after a parse error. The parser helpers never execute
the inspected script.
`Assert-TestAstCommand -Unconditional` also requires the parsed call to have no
enclosing function, conditional or loop. `Assert-TestAstOrder -Before ... -After ...`
compares parsed source offsets; it proves source order, not runtime execution.

`Get-TestSourceCopyLoopText` selects exactly one parsed `foreach` loop by its
variable, optional condition marker and required copy command.
`Invoke-TestSourceCopyLoop` parses the selected text before creating source and
stage trees, then executes it with caller-named path variables and caller-supplied
fixture files. Ballett and OxidANT keep their distinct source lists and assertions;
`Harness.SourceCopy.Tests.ps1` covers missing, duplicate and malformed loops plus
a removed-copy mutant. It does not compile or run the staged binaries.

`WindowsStageDirectory.Fixture.psm1` applies those AST helpers to consumer staging
scripts. A caller passes its stage script, reset command, literal `-Path` argument
and reset callback. It uses `Assert-TestAstCommand` to require the literal
`<reset> -Path <argument> -Empty` call before the first copy,
removes stale files, and requires a failed directory allocation to propagate.
`WindowsStageDirectory.Fixture.Tests.ps1` breaks each of those guarantees to prove
the checks fail. It does not build or run the staged application payload.

Four test fixtures share what source-build and host suites used to copy:

- `WindowsSourceBuild.OrderFixture.psm1`: `Select-TestScriptCall` picks the calls to one
  command, optionally only top-level ones, filtered and counted. `Assert-TestCallOrder`
  checks that they start in the listed order. The IREE, LiteRT-LM and TVM suites use it. It
  proves source order, not runtime execution.
- `WindowsSourceBuild.MesonArgsFixture.psm1`: one `It` per argument `Get-GstMesonSetupArgs`
  must carry or must refuse.
- `WindowsSourceBuild.TextPatchFixture.psm1`: writes a file, runs a text patch on it a
  number of times and returns the result, so a suite can check that the patch is idempotent.
- `HostMaintenance.Fixture.psm1`: store-husk trees, husk and build-cache records for the
  host storage suites. `Stevedore.Delegation.Fixture.psm1` builds containers in each
  `Labels` shape the store reports, the live step container's absent member included.

OpenCV wiring tests use these queries and the shared binder. Structural driver,
Python, ROCm and smoke suites use the parser helpers; the Torch app census uses the
parse result's tokens for comment-aware scans, and GenAI's unconditional-site check
uses shared ancestor traversal with its own guard types. `Harness.Ast.Tests.ps1`
checks nested queries, exact names, unparameterized commands and non-execution, and
mutation-tests the parse-error check.
`Get-TestDockerfileStages` indexes named, unnamed and global instructions; strict
header matching stays available for structural stage-boundary checks while each
suite keeps its policy assertions.
Target-architecture tests retain independent literal SIMD expectations and check
that modifying a cloned record cannot change flags or MLAS floors. These fixtures
provide no native Windows build or runtime proof; suites using Windows drives or
command files also need a Windows run.

`Invoke-WithFunctionModule` also accepts an optional prelude, import prefix,
constructor argument array and body argument array. Defaults retain existing
mutant imports. The helper owns module and temporary-directory cleanup even when
the body throws; callers keep their fixture state and command policy.
