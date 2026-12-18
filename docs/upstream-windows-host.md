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
| [microsoft/Windows-Containers](https://github.com/microsoft/Windows-Containers) | a container boot hangs in LSM's session wait | [issue draft](upstream/windows-containers-lsm-session-event-hang.md) | filed by us: [#647](https://github.com/microsoft/Windows-Containers/issues/647), open | add new evidence to #647 |
| Windows TCP stack | `TcpTimedWaitDelay` = 30 s | `host/Install-NewHost.ps1:398-418` | local | keep local; teardown waiting on TIME_WAIT could be part of the Windows-Containers issue |
| hcsshim, Windows | stale `vmwp` handles cause `ActivateLayer 0x20` | `host/Reset-ContainerLocks.ps1` | fixed by the vendor: [hcsshim#2553](https://github.com/microsoft/hcsshim/issues/2553) closed, fixed in AMD driver 26.11.2 | keep the script for a lock with another cause; file nothing |
| [docker/for-win](https://github.com/docker/for-win) | builds refused an active RDNA4 GPU; now they refuse only an AMD driver older than 26.11.2 | `modules/WindowsBuildDriver.Common.psm1:791` (`Assert-Rdna4DriverFloor`) | fixed by the vendor: [#14977](https://github.com/docker/for-win/issues/14977) closed, fixed in AMD driver 26.11.2; gate removed | keep the driver floor |
| hcsshim | below about 25 GB free, `ExportLayer` fails instead of reporting a full disk | `modules/WindowsBuildDriver.Common.psm1:448-452` | not filed | file issue |
| Windows Update in Server Core | `wuauserv` and `UsoSvc` disabled in every build container | `modules/WindowsSourceBuild.Common.psm1:3105-3132` | local | keep local |
| Stevedore packaging | stale `daemon.json`, a default runtime it does not ship | [Fix 1 and 2](windows-stevedore-and-docker.md) | Fix 2 removed in #922; Fix 1 stays, a Docker Desktop leftover | file issue on Stevedore |
| containerd CNI and BuildKit | the `nat` network installed as both `.conflist` and `.conf` | `host/Set-ContainerdConfig.ps1:46-70` | local; the cause is ours | set `cniConfigPath` in `buildkitd.toml` to the `.conflist`, which BuildKit reads, and drop the derived `.conf` |
| Windows Defender | exclusions for the container stores | `host/Sync-DefenderExclusions.ps1` | local | keep local |

## moby/buildkit on Windows

<!-- generated:patch-register.windows-buildkit:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WH1](#wh1) | moby/buildkit | unlimited step logs, capped history, an explicit GC policy | `windows/scripts/host/Install-NewHost.ps1::BUILDKIT_STEP_LOG_MAX_SIZE=-1`, `windows/scripts/host/Set-BuildkitdGcpolicy.ps1`, `windows/buildkitd.toml` | policy | heavy steps' logs clip at 2 MiB; the cache grows unbounded | wont-file | n/a: documented BuildKit settings, not a defect | keep local |
| [WH2](#wh2) | moby/buildkit | caches kept container-local: writes into a populated cache mount are lost | `windows/Dockerfile::os error 3`, `windows/Dockerfile.media-builder`, `windows/Dockerfile.cache-mount-clean` | workaround | cache writes vanish with `os error 3` on rename | not-filed; BuildKit, hcsshim or the bind filter | n/a: no upstream fix yet | reduce to plain file writes and renames, then file |
| [WH3](#wh3) | moby/moby | site-packages merged in one RUN from bind mounts | `windows/Dockerfile.media-merge-builder::Merge-SitePackageTree` | workaround | a `COPY` over a lower layer's file stores its name lowercase | filed; [moby/moby#42925](https://github.com/moby/moby/issues/42925) open | n/a: no upstream fix yet | add our BuildKit case and a repro to moby#42925 |
| [WH4](#wh4) | moby/buildkit | bind-mount shapes that avoid `CreateComputeSystem` failures | `windows/Dockerfile::No WORKDIR/VOLUME`, `windows/Dockerfile.toolchain-builder`, `windows/Dockerfile.media-merge-builder` | workaround | steps fail at `hcs::CreateComputeSystem` | not-filed | n/a: no upstream fix yet | one minimal Dockerfile per shape on a clean host, then file |
| [WH5](#mobybuildkit-on-windows) | moby/buildkit | retries on `failed to mount {windows-layer}` | `windows/scripts/modules/WindowsBuildDriver.Common.psm1::failed to mount \{windows-layer` | workaround | a transient layer-mount failure fails the chain | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-buildkit:end -->

## The compiler toolchain

The patched clang and lld are the [LLVM rows](upstream-windows-native.md#llvmllvm-project). The MSVC STL
`yvals_core.h` edit is WO31 on [upstream-windows-onnxruntime.md](upstream-windows-onnxruntime.md), which owns the
GenAI build that makes it.

<!-- generated:patch-register.windows-toolchain:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WH6](#the-compiler-toolchain) | VS Build Tools | ClangCL `LLVMInstallDir` forced; host CRT DLLs replaced on arm64 | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::LLVMInstallDir`, `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Copy-CpythonTargetCrt` | workaround | MSBuild picks VS's bundled clang; arm64 stages the wrong CRT | wont-file | n/a: local policy, never retires | keep local |
| [WH7](#the-compiler-toolchain) | pypa/setuptools | clang-cl, lld-link and llvm-lib staged as `cl.exe`, `link.exe`, `lib.exe` | `windows/scripts/modules/WindowsSdistCompiler.Common.psm1`, `windows/scripts/modules/WindowsSccacheShim.Build.psm1::New-LlvmLinkerShim` | workaround | sdists compile with VS's cl.exe | wont-file | n/a: local policy, never retires | keep local |
| [WH8](#wh8) | mesonbuild/meson | a forwarding `clang-cl.exe` that runs sccache | `windows/scripts/modules/WindowsSccacheShim.Build.psm1::New-SccacheCompilerShim` | optimisation | nothing breaks; meson's clang-cl compiles miss the cache | not-filed | n/a: no upstream fix yet | file issue: `ClangClCCompiler` gets no launcher list |
| [WH9](#wh9) | microsoft/vcpkg | a clang-cl triplet with `CMAKE_RC_FLAGS=/DWIN32` | `windows/scripts/host/Install-Vcpkg.ps1::-DCMAKE_RC_FLAGS=/DWIN32` | workaround | the rc code-page flag reaches clang-cl and fails | wont-file | n/a: an override in our own triplet is vcpkg's intended way | keep local |

<!-- generated:patch-register.windows-toolchain:end -->

## mozilla/sccache

Windows uses mozilla's release zip at `SCCACHE_WINDOWS_VERSION`. The source patches under
`shared/upstream/sccache/` are Linux-only and graded on
[upstream-patches-toolchain.md](upstream-patches-toolchain.md). The nvcc launcher and the C++20 module gate
left with sccache 0.18.0 and 0.19.0.

<!-- generated:patch-register.windows-sccache:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WH10](#wh10) | mozilla/sccache | wait for uploads to drain before `--stop-server` | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Wait-SccacheUploadDrain` | workaround | a stopping server drops pending uploads to the slower levels | filed; [mozilla/sccache#2819](https://github.com/mozilla/sccache/issues/2819) open, [mozilla/sccache#2898](https://github.com/mozilla/sccache/issues/2898) open | SCCACHE_WINDOWS_VERSION at the first release with #2898 | follow #2898 |
| [WH11](#mozillasccache) | mozilla/sccache | failed S3 writes re-uploaded from the log | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Invoke-SccacheS3Reupload` | workaround | failed writes are only counted, so the shared level misses objects | not-filed | n/a: no upstream fix yet | file issue: failed background writes are only counted |
| [WH12](#mozillasccache) | mozilla/sccache | a stall watchdog | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Start-SccacheStallGuard` | workaround | a hung server stalls a chain with no timeout | wont-file; [mozilla/sccache#2808](https://github.com/mozilla/sccache/issues/2808) closed | n/a: no sccache defect; #2808 was a broken cache mount | keep; drop after a chain survives a broken local tier |

<!-- generated:patch-register.windows-sccache:end -->

## Host tools

<!-- generated:patch-register.windows-host-tools:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WH13](#wh13) | rust-lang/rustup | a local `file://` dist mirror; `RUSTUP_IO_THREADS=1` | `windows/scripts/host/Install-RustToolchain.ps1::RUSTUP_IO_THREADS`, `windows/scripts/modules/WindowsRustToolchain.Common.psm1` | workaround | rustup's downloader hangs in small containers | wont-file; [rust-lang/rustup#3966](https://github.com/rust-lang/rustup/issues/3966) closed | n/a: `RUSTUP_IO_THREADS` is the intended lever | keep local |
| [WH14](#host-tools) | rust-lang/cargo | `cargo-retry.cmd` retries file-lock errors | `windows/scripts/cargo-retry.cmd` | workaround | a cargo file-lock error fails the step | wont-file | n/a: local policy, never retires | keep local |
| [WH15](#wh15) | NVIDIA CUDA | the network installer with a component list; stub `nv/target` headers | `windows/scripts/host/Install-Cuda.ps1::nv/target.h` | workaround | the full installer exits silently in a container | wont-file | n/a: closed source, no public tracker | keep; make the header stubs throw |
| [WH16](#host-tools) | dart-lang/dartdoc | a pub-activated `dartdoc` replaces the SDK's | `windows/scripts/modules/WindowsFlutter.Common.psm1::Invoke-FlutterApiDocs` | workaround | the SDK's dartdoc 9.0.4 crashes on Flutter apps | fixed-upstream; fixed in dartdoc 9.0.9 | n/a: drops when the Flutter SDK bundles dartdoc 9.0.9 or later | pin it to `DARTDOC_VERSION` |
| [WH17](#wh17) | github/codeql-action | SARIF rewritten to apply `paths-ignore` | `windows/scripts/modules/WindowsCodeQL.Common.psm1::Get-CodeScanningPathsIgnore` | workaround | traced C++ alerts land in ignored paths | wont-file; [github/codeql-action#3890](https://github.com/github/codeql-action/issues/3890) closed | n/a: CodeQL ignores `paths-ignore` for traced languages on purpose | keep local |
| [WH18](#host-tools) | NSIS, WebAssembly/binaryen | a non-browser user agent; explicit wasm features | `windows/scripts/host/Install-Nsis.ps1::-UserAgent`, `windows/scripts/modules/WindowsWasmOpt.Common.psm1::Get-WasmOptFeatureFlag` | policy | the NSIS mirror refuses the default agent; wasm-opt guesses features | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-host-tools:end -->

## Verification of the container host rows

These rows grade the hand-kept table above; the other sections' rows are records.

The verification pass checked each row below against upstream's current code. Verdicts: send (file it), filed, unclear, fixed (upstream has it) and skip (keep local).

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [hcsshim / HCS](#microsofthcsshim-and-the-windows-container-host): Shutdown notification lost after heavy I/O | send | No hcsshim issue covers the lost shutdown notification after heavy I/O, only the general #1056. The draft is ready and supports our PR #2855; odds unsure, since HCS is part of Windows. | [hcsshim#2855](https://github.com/microsoft/hcsshim/pull/2855), [hcsshim#1056](https://github.com/microsoft/hcsshim/issues/1056), [draft](upstream/hcsshim-lost-shutdown-notification-issue.md) |
| [Windows-Containers](#microsofthcsshim-and-the-windows-container-host): Container boot hangs in LSM's session wait | filed | Already filed by us as Windows-Containers #647, open; no new issue is needed. | [Windows-Containers#647](https://github.com/microsoft/Windows-Containers/issues/647) |
| [hcsshim](#microsofthcsshim-and-the-windows-container-host): Stale vmwp handles cause ActivateLayer 0x20 | fixed | The one matching issue, hcsshim #2553, was closed as fixed by AMD driver 26.11.2. On that driver, with the RDNA4 GPU enabled, process-isolated `docker run` and BuildKit RUN steps passed 3 of 3 each with no `0x20`. | [hcsshim#2553](https://github.com/microsoft/hcsshim/issues/2553), [docker/for-win#14977](https://github.com/docker/for-win/issues/14977) |
| [hcsshim](#microsofthcsshim-and-the-windows-container-host): ExportLayer fails below ~25 GB free instead of reporting a full disk | skip | hcsshim only passes HCS's Win32 error through; the misleading message comes from the Windows storage stack, and hcsshim merges almost only internal work. Our free-space check stays. | [`WindowsBuildDriver.Common.psm1:448`](../windows/scripts/modules/WindowsBuildDriver.Common.psm1); no hcsshim issue on `ExportLayer` and disk space |
| [Stevedore](#microsofthcsshim-and-the-windows-container-host): Stale daemon.json names a runtime it does not ship | fixed | The wrong default runtime is fixed since Stevedore 3.3.1 (#92). The stale `daemon.json` is a Docker Desktop leftover, not a Stevedore bug (#78). | [stevedore#92](https://github.com/slonopotamus/stevedore/issues/92), [stevedore#78](https://github.com/slonopotamus/stevedore/issues/78) |
| [BuildKit (CNI on Windows)](#microsofthcsshim-and-the-windows-container-host): Windows CNI loader reads only .conf, not .conflist | skip | The cause is ours: BuildKit reads a `.conflist` when the path names one; only the Windows default names the `.conf`. Set `cniConfigPath` in `buildkitd.toml` to the `.conflist` and drop the derived `.conf`. | [`cni.go:46`](https://github.com/moby/buildkit/blob/7c4d1d286f/util/network/cniprovider/cni.go#L46), [`appdefaults_windows.go:17`](https://github.com/moby/buildkit/blob/7c4d1d286f/util/appdefaults/appdefaults_windows.go#L17) |

## Evidence

Each entry is what a check of upstream's current code found for one row.

- <a id="wh1"></a>WH1, step logs: BuildKit's 2 MiB log clip only drops bytes and never blocks, so there is no
  deadlock. A RUN that printed about 10 MiB through `buildctl` on the Windows host finished in 178 s. The limit is
  documented and set by `BUILDKIT_STEP_LOG_MAX_SIZE` and `_SPEED`.
  [`logs.go:22`](https://github.com/moby/buildkit/blob/7c4d1d286f/util/progress/logs/logs.go#L22)
- <a id="wh2"></a>WH2, cache mounts: no BuildKit issue matches, and our symptom (`os error 3` on rename) is
  unreduced; hcsshim or the bind filter may own it. Reduce it to plain file writes and renames.
  [BuildKit issue search](https://github.com/moby/buildkit/issues?q=windows+cache+mount),
  [`Dockerfile.media-builder`](../windows/Dockerfile.media-builder)
- <a id="wh3"></a>WH3, lowercase names: `COPY` over an existing file storing the name in lowercase is moby#42925,
  open for years. Add our BuildKit case and a short repro there.
  [moby#42925](https://github.com/moby/moby/issues/42925)
- <a id="wh4"></a>WH4, bind-mount shapes: no issue matches, and no shape is reduced on its own. One minimal
  Dockerfile per shape on a clean host decides between BuildKit and hcsshim.
  [buildkit#5708](https://github.com/moby/buildkit/pull/5708), [`Dockerfile`](../windows/Dockerfile)
- <a id="wh8"></a>WH8, meson launcher: meson builds `ClangClCCompiler` with an empty launcher list, while MSVC `cl`
  gets the ccache or sccache prefix. A general bug with no issue, and the fix is small.
  [`c.py:471`](https://github.com/mesonbuild/meson/blob/acab4a4d4b/mesonbuild/compilers/c.py#L471),
  [`detect.py:513`](https://github.com/mesonbuild/meson/blob/acab4a4d4b/mesonbuild/compilers/detect.py#L513)
- <a id="wh9"></a>WH9, vcpkg: vcpkg hard-codes `CMAKE_RC_FLAGS` for `rc.exe`, and our clang-cl and llvm-rc triplet
  is unsupported. An override in our own triplet is the intended way.
  [vcpkg `windows.cmake:85`](https://github.com/microsoft/vcpkg/blob/e2ed80c4ec/scripts/toolchains/windows.cmake#L85),
  [vcpkg#51151](https://github.com/microsoft/vcpkg/pull/51151)
- <a id="wh10"></a>WH10, upload drain: background writes of the slower levels are lost on stop. That is issue
  #2819, with the open PR #2898 that bounds and drains them.
  [sccache#2819](https://github.com/mozilla/sccache/issues/2819), [sccache#2898](https://github.com/mozilla/sccache/pull/2898),
  [`multilevel.rs:567`](https://github.com/mozilla/sccache/blob/14f2903/src/cache/multilevel.rs#L567)
- <a id="wh13"></a>WH13, rustup: rustup hangs with few resources are known (#3966, closed as a duplicate of
  #3125). `RUSTUP_IO_THREADS` is the intended lever, and our `file://` mirror avoids it.
  [rustup#3966](https://github.com/rust-lang/rustup/issues/3966), [rustup#3125](https://github.com/rust-lang/rustup/issues/3125)
- <a id="wh15"></a>WH15, CUDA installer: the installer is closed source with no public tracker, Windows containers
  are unsupported, and our network-installer path is stable.
  [`Install-Cuda.ps1`](../windows/scripts/host/Install-Cuda.ps1)
- <a id="wh17"></a>WH17, CodeQL: `paths-ignore` not applying to compiled languages in manual or autobuild mode is
  intended, as a CodeQL maintainer confirmed in #3890. Filter the SARIF instead.
  [codeql-action#3890](https://github.com/github/codeql-action/issues/3890)
