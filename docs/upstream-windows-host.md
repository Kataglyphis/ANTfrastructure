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
| [microsoft/Windows-Containers](https://github.com/microsoft/Windows-Containers) | a container boot hangs in LSM's session wait | [issue draft](upstream/windows-containers-lsm-session-event-hang.md) | not filed; #547 is closed, hcsshim#2566 is open and unanswered | file the drafted issue as a new one |
| Windows TCP stack | `TcpTimedWaitDelay` = 30 s | `host/Install-NewHost.ps1:398-418` | local | keep local; teardown waiting on TIME_WAIT could be part of the Windows-Containers issue |
| hcsshim, Windows | stale `vmwp` handles cause `ActivateLayer 0x20` | `host/Reset-ContainerLocks.ps1` | not filed | file issue with a repro |
| [docker/for-win](https://github.com/docker/for-win) | builds refuse an active RDNA4 GPU | `modules/WindowsBuildDriver.Common.psm1:788`, `host/Set-Rdna4Gpu.ps1` | fixed by the vendor: [#14977](https://github.com/docker/for-win/issues/14977) closed, fixed in AMD driver 26.11.2 | update the host driver, prove a chain, then drop the gate |
| hcsshim | below about 25 GB free, `ExportLayer` fails instead of reporting a full disk | `modules/WindowsBuildDriver.Common.psm1:448-452` | not filed | file issue |
| Windows Update in Server Core | `wuauserv` and `UsoSvc` disabled in every build container | `modules/WindowsSourceBuild.Common.psm1:3105-3132` | local | keep local |
| Stevedore packaging | stale `daemon.json`, a default runtime it does not ship | [Fix 1 and 2](windows-stevedore-and-docker.md) | not filed | file issue on Stevedore |
| containerd CNI and BuildKit | the `nat` network installed as both `.conflist` and `.conf` | `host/Set-ContainerdConfig.ps1:46-70` | not filed | file issue on [moby/buildkit](https://github.com/moby/buildkit): its Windows loader reads only `.conf` |
| Windows Defender | exclusions for the container stores | `host/Sync-DefenderExclusions.ps1` | local | keep local |

## moby/buildkit on Windows

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| unlimited step logs; capped history; an explicit GC policy | `host/Install-NewHost.ps1:141-161`, `host/Set-BuildkitdGcpolicy.ps1`, `windows/buildkitd.toml` | local | file issue: the 2 MiB step-log clip deadlocked heavy steps |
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
