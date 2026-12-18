<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: container host, BuildKit and the build tools

Patches, shims and workarounds for the Windows container host, BuildKit, the compiler toolchain
and the host tools. Many rows are vendor defects with no code to send, so the next step is an
issue; [the register](upstream-windows-patches.md) explains the columns.
Paths are under `windows/scripts/`.

## microsoft/hcsshim and the Windows container host

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [microsoft/hcsshim](https://github.com/microsoft/hcsshim) | configurable teardown timeouts in `containerd-shim-runhcs-v1`, built from our fork and swapped over Stevedore's shim | `host/Publish-ShimPatch.ps1`, `host/Install-NewHost.ps1:249-278`; `windows/upstream/hcsshim-teardown-timeout/` | filed: [#2855](https://github.com/microsoft/hcsshim/pull/2855), open and unreviewed | wait for review. The fork commit is pinned in the script, not in `tool-pins.env` |
| hcsshim | `CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT=5m` on the containerd service | `host/Set-ContainerdConfig.ps1:129-143` | local; needs #2855 | keep local |
| hcsshim, HCS | the shutdown notification is lost after heavy I/O | [issue draft](upstream/hcsshim-lost-shutdown-notification-issue.md); gate `Assert-ShimPatch` in `modules/WindowsBuildDriver.Common.psm1:615` | not filed | file the drafted issue |
| [microsoft/Windows-Containers](https://github.com/microsoft/Windows-Containers) | a container boot hangs in LSM's session wait | [issue draft](upstream/windows-containers-lsm-session-event-hang.md) | filed by us: [#647](https://github.com/microsoft/Windows-Containers/issues/647), closed: does not reproduce on host build 26300.10253, with the original image digest | none; nothing local to drop, the LSM diagnostics stay for a regression |
| Windows TCP stack | `TcpTimedWaitDelay` = 30 s | `host/Install-NewHost.ps1:398-418` | local | keep local; teardown waiting on TIME_WAIT could be part of the Windows-Containers issue |
| hcsshim, Windows | stale `vmwp` handles cause `ActivateLayer 0x20` | `host/Reset-ContainerLocks.ps1` | fixed by the vendor: [hcsshim#2553](https://github.com/microsoft/hcsshim/issues/2553) closed, fixed in AMD driver 26.11.2 | keep the script for a lock with another cause; file nothing |
| [docker/for-win](https://github.com/docker/for-win) | builds refused an active RDNA4 GPU; now they refuse only an AMD driver older than 26.11.2 | `modules/WindowsBuildDriver.Common.psm1:791` (`Assert-Rdna4DriverFloor`) | fixed by the vendor: [#14977](https://github.com/docker/for-win/issues/14977) closed, fixed in AMD driver 26.11.2; gate removed | keep the driver floor |
| hcsshim | below about 25 GB free, `ExportLayer` fails instead of reporting a full disk | `modules/WindowsBuildDriver.Common.psm1:448-452` | not filed | file issue |
| Windows Update in Server Core | `wuauserv` and `UsoSvc` disabled in every build container | `modules/WindowsSourceBuild.Common.psm1:3105-3132` | local | keep local |
| Stevedore packaging | stale `daemon.json`, a default runtime it does not ship | [Fix 1 and 2](windows-stevedore-and-docker.md) | Fix 2 removed in #922; Fix 1 stays, a Docker Desktop leftover | file issue on Stevedore |
| containerd CNI and BuildKit | the `nat` network installed as both `.conflist` and `.conf` | `host/Set-ContainerdConfig.ps1:46-70` | local; the cause is ours | set `cniConfigPath` in `buildkitd.toml` to the `.conflist`, which BuildKit reads, and drop the derived `.conf` |
| Windows Defender | exclusions for the container stores | `host/Sync-DefenderExclusions.ps1` | local | keep local |

## moby/buildkit on Windows

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| unlimited step logs; capped history; an explicit GC policy | `host/Install-NewHost.ps1:141-161`, `host/Set-BuildkitdGcpolicy.ps1`, `windows/buildkitd.toml` | local | keep local: the 2 MiB clip only drops bytes and never blocks, so there is no deadlock to report |
| writes into a populated cache mount are lost, so caches stay container-local | `windows/Dockerfile:45`, `windows/Dockerfile.media-builder:410, 452`, `windows/Dockerfile.cache-mount-clean` | not filed; draft in `out/` | reproduce with plain file writes, then file |
| a replaced file's name is stored lowercase, so site-packages merge from bind mounts | `windows/Dockerfile.media-merge-builder:138` | not filed | file issue with a repro |
| bind-mount shapes that avoid `CreateComputeSystem` failures | `windows/Dockerfile:77`, `windows/Dockerfile.toolchain-builder:71`, `windows/Dockerfile.media-merge-builder:15` | not filed | file one issue per defect once each is reduced |
| retries on `failed to mount {windows-layer}` | `modules/WindowsBuildDriver.Common.psm1:12-52` | local | keep local |

## The compiler toolchain

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [llvm/llvm-project](https://github.com/llvm/llvm-project) | the patched clang and lld | see [the LLVM rows](upstream-windows-native.md#llvmllvm-project) | filed | as listed there |
| [microsoft/STL](https://github.com/microsoft/STL) | installed `yvals_core.h`: `_EMIT_STL_ERROR` empty under clang | `build/Build-OnnxGenaiFromSource.ps1:212-239` | local | file issue: the STL version gates reject the pinned clang |
| VS Build Tools, MSBuild | ClangCL `LLVMInstallDir` forced; host CRT DLLs replaced on arm64 | `modules/WindowsSourceBuild.Common.psm1:703-720, 853-871` | local | keep local |
| setuptools `_msvccompiler` | clang-cl, lld-link and llvm-lib copied as `cl.exe`, `link.exe`, `lib.exe` | `modules/WindowsSdistCompiler.Common.psm1:35-47`, `modules/WindowsSccacheShim.Build.psm1:72` | local | keep local |
| meson | a forwarding `clang-cl.exe` that runs sccache | `modules/WindowsSccacheShim.Build.psm1:9-69` | not filed | ask meson whether dropping the launcher prefix is intended |
| [microsoft/vcpkg](https://github.com/microsoft/vcpkg), `VCPKG_REF` | a clang-cl triplet with `CMAKE_RC_FLAGS=/DWIN32` | `host/Install-Vcpkg.ps1:29-46` | not filed | file issue: the rc code-page flag reaches clang-cl |

## mozilla/sccache

Windows uses mozilla's release zip at `SCCACHE_WINDOWS_VERSION`. The source patches under
`shared/upstream/sccache/` are Linux-only and graded on
[upstreamable-patches.md](upstreamable-patches.md).

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| wait for uploads to drain before `--stop-server` | `modules/WindowsSourceBuild.Common.psm1:2670-2720` | not filed | file issue: a stopping server drops pending uploads |
| failed S3 writes re-uploaded from the log | same module, :2780-2890 | not filed | file issue: failed writes are only counted |
| the nvcc launcher stays opt-in | `Get-SourceCmakeLauncherArgs`, same module | removed: #2811 ships in 0.18.0, so every CMake configure wraps nvcc | none; `Build.CiCompilerCache.Tests.ps1` holds the pin at 0.19.0 or later |
| a version gate for C++20 modules | `Restore-CiCompilerCache` in `modules/WindowsBuild.Common.psm1` | removed: [#2876](https://github.com/mozilla/sccache/pull/2876) ships in 0.19.0; `-RequireModuleSafeSccache` is obsolete and ignored | consumers drop the switch |
| a stall watchdog | `modules/WindowsSourceBuild.Common.psm1:2066-2122` | kept: #2808 was closed as a broken cache mount, not fixed in sccache; 0.21.0's stall fix (#3047) is rustc's jobserver tokens | keep; drop only after a chain survives a deliberately broken local tier |

## Host tools

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [rust-lang/rustup](https://github.com/rust-lang/rustup) | a local `file://` dist mirror; `RUSTUP_IO_THREADS=1` | `host/Install-RustToolchain.ps1:39-135`, `modules/WindowsRustToolchain.Common.psm1` | not filed | file issue: the downloader deadlocks in small containers |
| cargo | `cargo-retry.cmd` retries file-lock errors | `cargo-retry.cmd` | local | keep local |
| NVIDIA CUDA | the network installer with a component list; stub `nv/target` headers | `host/Install-Cuda.ps1:102-207` | not filed | file issue with NVIDIA: the full installer exits silently in a container. Make the header stubs throw |
| [dart-lang/dartdoc](https://github.com/dart-lang/dartdoc) | an unpinned global `dartdoc` replaces the SDK's | `modules/WindowsFlutter.Common.psm1:216-232` | fixed upstream | pin it to `DARTDOC_VERSION`, then drop it when the SDK bundles a fixed one |
| [github/codeql](https://github.com/github/codeql) | SARIF rewritten to apply `paths-ignore` | `modules/WindowsCodeQL.Common.psm1:124-147` | not filed | file issue: traced C++ ignores `paths-ignore` |
| NSIS, binaryen | a non-browser user agent; explicit wasm features | `host/Install-Nsis.ps1:77`, `modules/WindowsWasmOpt.Common.psm1` | local | keep local |

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [hcsshim / HCS](#microsofthcsshim-and-the-windows-container-host): Shutdown notification lost after heavy I/O | send | No hcsshim issue covers the lost shutdown notification after heavy I/O, only the general #1056. The draft is ready and supports our PR #2855; odds unsure, since HCS is part of Windows. | [hcsshim#2855](https://github.com/microsoft/hcsshim/pull/2855), [hcsshim#1056](https://github.com/microsoft/hcsshim/issues/1056), [draft](upstream/hcsshim-lost-shutdown-notification-issue.md) |
| [Windows-Containers](#microsofthcsshim-and-the-windows-container-host): Container boot hangs in LSM's session wait | fixed | Fixed by the host update, not the image: the original `servercore@sha256:eeaa17ae…` starts in about 2 s on host build 26300.10253, LSM reaches `RUNNING` and no event 7022 is logged. #647 is closed. | [Windows-Containers#647](https://github.com/microsoft/Windows-Containers/issues/647) |
| [hcsshim](#microsofthcsshim-and-the-windows-container-host): Stale vmwp handles cause ActivateLayer 0x20 | fixed | The one matching issue, hcsshim #2553, was closed as fixed by AMD driver 26.11.2. On that driver, with the RDNA4 GPU enabled, process-isolated `docker run` and BuildKit RUN steps passed 3 of 3 each with no `0x20`. | [hcsshim#2553](https://github.com/microsoft/hcsshim/issues/2553), [docker/for-win#14977](https://github.com/docker/for-win/issues/14977) |
| [hcsshim](#microsofthcsshim-and-the-windows-container-host): ExportLayer fails below ~25 GB free instead of reporting a full disk | skip | hcsshim only passes HCS's Win32 error through; the misleading message comes from the Windows storage stack, and hcsshim merges almost only internal work. Our free-space check stays. | [`WindowsBuildDriver.Common.psm1:448`](../windows/scripts/modules/WindowsBuildDriver.Common.psm1); no hcsshim issue on `ExportLayer` and disk space |
| [Stevedore](#microsofthcsshim-and-the-windows-container-host): Stale daemon.json names a runtime it does not ship | fixed | The wrong default runtime is fixed since Stevedore 3.3.1 (#92). The stale `daemon.json` is a Docker Desktop leftover, not a Stevedore bug (#78). | [stevedore#92](https://github.com/slonopotamus/stevedore/issues/92), [stevedore#78](https://github.com/slonopotamus/stevedore/issues/78) |
| [BuildKit (CNI on Windows)](#microsofthcsshim-and-the-windows-container-host): Windows CNI loader reads only .conf, not .conflist | skip | The cause is ours: BuildKit reads a `.conflist` when the path names one; only the Windows default names the `.conf`. Set `cniConfigPath` in `buildkitd.toml` to the `.conflist` and drop the derived `.conf`. | [`cni.go:46`](https://github.com/moby/buildkit/blob/7c4d1d286f/util/network/cniprovider/cni.go#L46), [`appdefaults_windows.go:17`](https://github.com/moby/buildkit/blob/7c4d1d286f/util/appdefaults/appdefaults_windows.go#L17) |
| [BuildKit](#mobybuildkit-on-windows): 2 MiB step-log clip, once blamed for hanging heavy steps | skip | BuildKit's 2 MiB log clip only drops bytes and never blocks, so there is no deadlock: a RUN that printed about 10 MiB through `buildctl` on the Windows host finished in 178 s. The limit is documented and set by `BUILDKIT_STEP_LOG_MAX_SIZE` and `_SPEED`. | [`logs.go:22`](https://github.com/moby/buildkit/blob/7c4d1d286f/util/progress/logs/logs.go#L22) |
| [BuildKit](#mobybuildkit-on-windows): Writes into a populated cache mount are lost | unclear | No BuildKit issue matches, and our symptom (`os error 3` on rename) is unreduced; hcsshim or the bind filter may own it. Reduce it to plain file writes and renames. | [BuildKit issue search](https://github.com/moby/buildkit/issues?q=windows+cache+mount), [`Dockerfile.media-builder:410`](../windows/Dockerfile.media-builder) |
| [BuildKit](#mobybuildkit-on-windows): Replaced file's name stored lowercase | filed | The same behaviour, `COPY` over an existing file storing the name in lowercase, is moby#42925, open for years. Add our BuildKit case and a short repro there. | [moby#42925](https://github.com/moby/moby/issues/42925) |
| [BuildKit](#mobybuildkit-on-windows): Bind-mount shapes trigger CreateComputeSystem failures | unclear | No issue matches, and no bind-mount shape is reduced on its own. One minimal Dockerfile per shape on a clean host decides between BuildKit and hcsshim. | [buildkit#5708](https://github.com/moby/buildkit/pull/5708), [`Dockerfile:77`](../windows/Dockerfile) |
| [MSVC STL](#the-compiler-toolchain): yvals_core.h version gates reject the pinned clang | skip | STL1009 to STL1011 in `<experimental/coroutine>` under Clang are intended, and STL1000 does not fire for clang 23. The fix belongs with the header user that includes the experimental header. | [STL `coroutine:29`](https://github.com/microsoft/STL/blob/7581ffdf33/stl/inc/experimental/coroutine#L29-L37), [`yvals_core.h:906`](https://github.com/microsoft/STL/blob/7581ffdf33/stl/inc/yvals_core.h#L906) |
| [meson](#the-compiler-toolchain): Ask whether dropping the compiler launcher prefix is intended | send | meson builds `ClangClCCompiler` with an empty launcher list, while MSVC `cl` gets the ccache or sccache prefix. A general bug with no issue, and the fix is small. | [`c.py:471`](https://github.com/mesonbuild/meson/blob/acab4a4d4b/mesonbuild/compilers/c.py#L471), [`detect.py:513`](https://github.com/mesonbuild/meson/blob/acab4a4d4b/mesonbuild/compilers/detect.py#L513) |
| [vcpkg](#the-compiler-toolchain): clang-cl triplet: rc code-page flag reaches clang-cl | skip | vcpkg hard-codes `CMAKE_RC_FLAGS` for `rc.exe`, and our clang-cl and llvm-rc triplet is unsupported. An override in our own triplet is the intended way. | [vcpkg `windows.cmake:85`](https://github.com/microsoft/vcpkg/blob/e2ed80c4ec/scripts/toolchains/windows.cmake#L85), [vcpkg#51151](https://github.com/microsoft/vcpkg/pull/51151) |
| [sccache](#mozillasccache): Drain pending uploads before --stop-server | filed | Background writes of the slower levels are lost on stop: issue #2819, with the open PR #2898 that bounds and drains them. | [sccache#2819](https://github.com/mozilla/sccache/issues/2819), [sccache#2898](https://github.com/mozilla/sccache/pull/2898), [`multilevel.rs:567`](https://github.com/mozilla/sccache/blob/14f2903/src/cache/multilevel.rs#L567) |
| [rustup](#host-tools): Downloader deadlocks in small containers | skip | rustup hangs with few resources are known (#3966, closed as a duplicate of #3125); `RUSTUP_IO_THREADS` is the intended lever, and our `file://` mirror avoids it. | [rustup#3966](https://github.com/rust-lang/rustup/issues/3966), [rustup#3125](https://github.com/rust-lang/rustup/issues/3125) |
| [NVIDIA CUDA installer](#host-tools): Full installer exits silently in a container | skip | The installer is closed source with no public tracker, Windows containers are unsupported, and our network-installer path is stable. | [`Install-Cuda.ps1:102`](../windows/scripts/host/Install-Cuda.ps1) |
| [CodeQL](#host-tools): Traced C++ ignores paths-ignore | skip | `paths-ignore` not applying to compiled languages with manual or autobuild mode is intended, as a CodeQL maintainer confirmed (#3890). Filter the SARIF instead. | [codeql-action#3890](https://github.com/github/codeql-action/issues/3890) |
