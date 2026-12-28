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
| [microsoft/hcsshim](https://github.com/microsoft/hcsshim) | configurable teardown timeouts in `containerd-shim-runhcs-v1` | none since 2026-12-18: Windows build 26300.10253's stock shim tears heavy layers down cleanly | filed: [#2855](https://github.com/microsoft/hcsshim/pull/2855), closed by us 2026-12-18 as not needed | none |
| hcsshim, HCS | the shutdown notification is lost after heavy I/O | [issue draft](upstream/hcsshim-lost-shutdown-notification-issue.md); not seen on build 26300.10253 | not filed | file the drafted issue |
| [microsoft/Windows-Containers](https://github.com/microsoft/Windows-Containers) | a container boot hangs in LSM's session wait | [issue draft](upstream/windows-containers-lsm-session-event-hang.md) | filed by us: [#647](https://github.com/microsoft/Windows-Containers/issues/647), closed: does not reproduce on host build 26300.10253, with the original image digest | none; nothing local to drop, the LSM diagnostics stay for a regression |
| Windows TCP stack | `TcpTimedWaitDelay` = 30 s | `host/Install-NewHost.ps1:398-418` | local | keep local; teardown waiting on TIME_WAIT could be part of the Windows-Containers issue |
| hcsshim, Windows | stale `vmwp` handles cause `ActivateLayer 0x20` | `host/Reset-ContainerLocks.ps1` | fixed by the vendor: [hcsshim#2553](https://github.com/microsoft/hcsshim/issues/2553) closed, fixed in AMD driver 26.11.2 | keep the script for a lock with another cause; file nothing |
| [docker/for-win](https://github.com/docker/for-win) | builds refused an active RDNA4 GPU; now the default floor refuses an enabled matching GPU below Adrenalin 26.11.2 or without a valid `CNVersion` | `modules/WindowsBuildDriver.Common.psm1:613` (`Assert-Rdna4DriverFloor`), called at `Build-Buildkit.ps1:457` | existing citation: [#14977](https://github.com/docker/for-win/issues/14977) closed/fixed in AMD driver 26.11.2, not refetched in this audit; former `Assert-NoActiveRdna4Gpu` and its disable workflow were removed locally; `Assert-Rdna4DriverFloor` remains | keep the driver floor |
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
| [WH2](#wh2) | moby/buildkit | caches kept container-local: renames into a populated cache mount fail | `windows/Dockerfile::os error 3`, `windows/Dockerfile.media-builder`, `windows/Dockerfile.cache-mount-clean` | workaround | renames fail with `os error 3` | not-filed; BuildKit, hcsshim or the bind filter | n/a: no upstream fix yet | reduce to plain file writes and renames, then file |
| [WH3](#wh3) | moby/moby | site-packages merged in one RUN from bind mounts | `windows/Dockerfile.media-merge-builder::Merge-SitePackageTree` | workaround | a `COPY` over a lower layer's file stores its name lowercase | filed; [moby/moby#42925](https://github.com/moby/moby/issues/42925) open | n/a: no upstream fix yet | add our BuildKit case and a repro to moby#42925 |
| [WH4](#wh4) | moby/buildkit | bind-mount shapes that avoid `CreateComputeSystem` failures | `windows/Dockerfile::No WORKDIR/VOLUME`, `windows/Dockerfile.toolchain-builder`, `windows/Dockerfile.media-merge-builder` | workaround | a container bound over an image-held directory fails at `hcs::CreateComputeSystem` when host and image OS builds differ | not-filed | n/a: no upstream fix yet | one minimal Dockerfile per shape on a clean host, then file |
| [WH5](#mobybuildkit-on-windows) | moby/buildkit | retries on `failed to mount {windows-layer}` | `windows/scripts/modules/WindowsBuildDriver.Common.psm1::failed to mount \{windows-layer` | workaround | a transient layer-mount failure fails the chain | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-buildkit:end -->

## The compiler toolchain

The patched clang and lld are the [LLVM rows](upstream-windows-native.md#llvmllvm-project). The MSVC STL
stays as installed.

<!-- generated:patch-register.windows-toolchain:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WH6](#wh6) | VS Build Tools | ClangCL `LLVMInstallDir` forced; host CRT DLLs replaced on arm64 | `windows/scripts/modules/WindowsTargetArch.Common.psm1::Get-ClangClToolsetEnvironment`, `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Get-ClangClToolsetEnvironment -Label 'CPython'`, `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Copy-CpythonTargetCrt` | workaround | MSBuild picks VS's bundled clang; arm64 stages the wrong CRT | wont-file | n/a: local policy, never retires | keep local |
| [WH7](#wh7) | pypa/setuptools | clang-cl, lld-link and llvm-lib staged as `cl.exe`, `link.exe`, `lib.exe` | `windows/scripts/modules/WindowsSdistCompiler.Common.psm1`, `windows/scripts/modules/WindowsSccacheShim.Build.psm1::New-LlvmLinkerShim` | workaround | sdists compile with VS's cl.exe | wont-file | n/a: local policy, never retires | keep local |
| [WH8](#wh8) | mesonbuild/meson | a forwarding `clang-cl.exe` that runs sccache | `windows/scripts/modules/WindowsSccacheShim.Build.psm1::New-SccacheCompilerShim` | optimisation | nothing breaks; meson's clang-cl compiles miss the cache | not-filed; [mesonbuild/meson#5428](https://github.com/mesonbuild/meson/issues/5428) closed, [mesonbuild/meson#9428](https://github.com/mesonbuild/meson/issues/9428) merged, [mesonbuild/meson#10423](https://github.com/mesonbuild/meson/issues/10423) open; targeted red/green passes on master and 1.13.1 with host ccache and container sccache; all-state review covered 21/21 lexical matches plus linked prior art and found no exact equivalent; related refs do not carry the ClangCl launcher fix; pinned clang-cl 23.1.8/sccache 0.23.0 compile/cache A/B and full CI remain unproven | n/a: related refs do not carry the ClangCl launcher fix | owner decides whether related #10423 is scope-appropriate; prepare a new owner-written submission for the exact gap only after pinned clang-cl 23.1.8/sccache 0.23.0 compile/cache A/B and full Meson CI |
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
| [WH11](#wh11) | mozilla/sccache | failed S3 writes re-uploaded from the log | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Invoke-SccacheS3Reupload` | workaround | failed writes are only counted, so the shared level misses objects | not-filed; one failed-write defect is shared with Linux record 33; coordinate one report, not two independent filings | n/a: no upstream fix yet | file one shared Linux/Windows failed-S3-write report with Linux record 33 after a current-pin reproduction; keep the re-upload meanwhile |
| [WH12](#mozillasccache) | mozilla/sccache | a stall watchdog | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Start-SccacheStallGuard` | workaround | a hung server stalls a chain with no timeout | wont-file; [mozilla/sccache#2808](https://github.com/mozilla/sccache/issues/2808) closed | n/a: #2808 was a broken cache mount, but a later arm64 hang is unexplained | keep; reduce that hang first |

<!-- generated:patch-register.windows-sccache:end -->

## Host tools

WH16 is retired: since 3.50.0 Flutter bundles a dartdoc that reads CRLF sources. One kind of doc
comment still stops it ([the API generator](shared-script-libraries.md#the-api-generator)).

<!-- generated:patch-register.windows-host-tools:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WH13](#wh13) | rust-lang/rustup | a local `file://` dist mirror; `RUSTUP_IO_THREADS=1` | `windows/scripts/host/Install-RustToolchain.ps1::RUSTUP_IO_THREADS`, `windows/scripts/modules/WindowsRustToolchain.Common.psm1` | workaround | rustup's downloader and threaded unpack can hang in small containers | wont-file; [rust-lang/rustup#3966](https://github.com/rust-lang/rustup/issues/3966) closed | n/a: `RUSTUP_IO_THREADS` is the intended lever | keep local |
| [WH14](#wh14) | rust-lang/rust | `cargo-retry.cmd` retries file-lock errors | `windows/scripts/cargo-retry.cmd` | workaround | a cargo file-lock error fails the step | filed; [rust-lang/rust#148257](https://github.com/rust-lang/rust/issues/148257) open; #148257 is a rustc failure surfaced through a build, not proof of a cargo-owned defect; current-Rust A/B is still required | RUST_VERSION at a release with a verified cargo fix for the reproduced lock failure | track related #148257; keep the wrapper until a clean current-Rust A/B proves removal or a cargo-owned fix lands |
| [WH15](#wh15) | NVIDIA CUDA | CUDA 13.4+ uses the network installer with a pinned component list | `windows/scripts/host/Install-Cuda.ps1::$cudaPkgs` | workaround | the full installer exits silently in a container (0xE0E00064) | wont-file; NVIDIA installer is closed-source; the network fallback is still required at CUDA 13.5.1 | n/a: closed source, no public tracker | keep local; retest the full installer at each CUDA bump and simplify only after a clean container install |
| [WH19](#wh19) | NVIDIA CUDA | host-only `nv/target.h` stub when CUDA omits the header | `windows/scripts/host/Install-Cuda.ps1::Assert-CudaHeaders`, `windows/scripts/host/Install-Cuda.ps1::if (-not (Test-Path $targetFile))` | workaround | sources that include `nv/target.h` fail when the toolkit omits it | wont-file; Assert-CudaHeaders requires extensionless nv/target before the optional nv/target.h alias; no pinned CUDA 13.5.1 build without the stub has run | n/a: closed source, no public tracker | keep local; retain the fallback-order test, inspect pinned 13.5.1 headers and run an NVIDIA build without the stub before removal |
| [WH17](#wh17) | github/codeql | SARIF rewritten to apply `paths-ignore` | `windows/scripts/modules/WindowsCodeQL.Common.psm1::Get-CodeScanningPathsIgnore` | workaround | traced C++ alerts land in ignored paths | wont-file; [github/codeql#8689](https://github.com/github/codeql/issues/8689) open, [github/codeql#5618](https://github.com/github/codeql/issues/5618) open; Open related work only; neither ref proves an implemented paths-ignore fix or removal safety. codeql-action#3890 was reporter-closed and is not maintainer confirmation. | n/a: local SARIF filtering policy; no verified upstream replacement for compiled-language `paths-ignore`, and `build-mode:none` is not a proven substitute | keep local SARIF filtering; track github/codeql#8689 and github/codeql#5618 as open related work; require an effective CodeQL CLI/query-pack pin and clean build+artifact+SARIF/runtime A/B before any removal |
| [WH18](#host-tools) | NSIS, WebAssembly/binaryen | a non-browser user agent; explicit wasm features | `windows/scripts/host/Install-Nsis.ps1::-UserAgent`, `windows/scripts/modules/WindowsWasmOpt.Common.psm1::Get-WasmOptFeatureFlag` | policy | SourceForge answers our helper's browser agent with HTML; wasm-opt rejects features outside its default set | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-host-tools:end -->

## Verification of the container host rows

These rows grade the hand-kept table above; the other sections' rows are records.

The verification pass checked each row below against upstream's current code. Verdicts: send (file it), filed, unclear, fixed (upstream has it) and skip (keep local).

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [hcsshim / HCS](#microsofthcsshim-and-the-windows-container-host): Shutdown notification lost after heavy I/O | skip | Not seen on Windows build 26300.10253, where the stock shim exported every heavy layer; PR #2855 is closed. Send the draft only if the failure returns. | [hcsshim#2855](https://github.com/microsoft/hcsshim/pull/2855), [hcsshim#1056](https://github.com/microsoft/hcsshim/issues/1056), [draft](upstream/hcsshim-lost-shutdown-notification-issue.md) |
| [Windows-Containers](#microsofthcsshim-and-the-windows-container-host): Container boot hangs in LSM's session wait | fixed | Fixed by the host update, not the image: the original `servercore@sha256:eeaa17ae…` starts in about 2 s on host build 26300.10253, LSM reaches `RUNNING` and no event 7022 is logged. #647 is closed. | [Windows-Containers#647](https://github.com/microsoft/Windows-Containers/issues/647) |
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
- <a id="wh6"></a>WH6, ClangCL toolset and CRT: `Get-ClangClToolsetEnvironment` in `WindowsTargetArch.Common.psm1` supplies the pinned LLVM environment, called for CPython at `WindowsSourceBuild.Common.psm1:715`; `Copy-CpythonTargetCrt` separately stages target CRT files. These are local toolchain and packaging policies, not a VS Build Tools submission.
- <a id="wh7"></a>WH7: open [distutils#376](https://github.com/pypa/distutils/pull/376) remains the plausible compiler-selection candidate; it and [PR195](https://github.com/pypa/distutils/pull/195), [PR203](https://github.com/pypa/distutils/pull/203), and [setuptools#3809](https://github.com/pypa/setuptools/pull/3809) do not reproduce the copied/forward `cl.exe`/`link.exe`/`lib.exe` shims. PR195 is insufficient C99/`has_function` evidence; PR203 uses `executable_filename` for `a.out.exe` cleanup and removes the Windows xfail; PR3809 carries both in a mixed distutils merge. [CPython#18371](https://github.com/python/cpython/pull/18371) is closed unmerged; [CPython#101352](https://github.com/python/cpython/pull/101352) leaves distutils shims unchanged. PR1764's HTTP404 is neither a fetched PR nor zero-match evidence. Effective setuptools 84.2.1/LLVM 23.1.8 containment and clean build+artifact+runtime A/B remain unproven.
- <a id="wh8"></a>WH8, meson launcher: meson builds `ClangClCCompiler` with an empty launcher list, while MSVC `cl` gets the cache prefix. The [owner-review packet](../windows/upstream/meson-clang-cl-compiler-cache/PR.md) applies to current `master` and `PY_MESON_VERSION=1.13.1`. Test-only controls fail both C and C++ subtests. The full diff passes targeted tests with host clang-cl 22.1.3/ccache 4.9.1 and container clang-cl 23.1.7/sccache 0.21.0. All-state PR/issue review covered 21/21 lexical matches plus linked prior art. It found no exact equivalent. [#10423](https://github.com/mesonbuild/meson/issues/10423) is related open `cl.exe` work. [#5428](https://github.com/mesonbuild/meson/issues/5428) and [#9428](https://github.com/mesonbuild/meson/pull/9428) are historical sccache prior art. Neither carries this ClangCl launcher fix, so the record stays `not-filed`. Pinned 23.1.8/0.23.0, a real compile/cache-hit A/B and full Meson CI are still missing. The container receipt is `logs/upstream-packets-20261227/wh8-container-packet-probe.log`.
- <a id="wh9"></a>WH9, vcpkg: vcpkg hard-codes `CMAKE_RC_FLAGS` for `rc.exe`, and our clang-cl and llvm-rc triplet
  is unsupported. An override in our own triplet is the intended way.
  [vcpkg `windows.cmake:85`](https://github.com/microsoft/vcpkg/blob/e2ed80c4ec/scripts/toolchains/windows.cmake#L85),
  [vcpkg#51151](https://github.com/microsoft/vcpkg/pull/51151)
- <a id="wh10"></a>WH10, upload drain: background writes of the slower levels are lost on stop. That is issue
  #2819, with the open PR #2898 that bounds and drains them.
  [sccache#2819](https://github.com/mozilla/sccache/issues/2819), [sccache#2898](https://github.com/mozilla/sccache/pull/2898),
  [`multilevel.rs:567`](https://github.com/mozilla/sccache/blob/14f2903/src/cache/multilevel.rs#L567)
- <a id="wh11"></a>WH11, failed S3 writes: the Windows re-upload and Linux record 33 address one failed-write defect. Coordinate one upstream report after a current-pin reproduction rather than filing independent duplicates; sccache#3307 concerns the separate CUDA-option normalization record.
- <a id="wh13"></a>WH13: the `file://` mirror bypasses only the downloader; `RUSTUP_IO_THREADS=1` independently limits unpack workers. Merged [rustup#4717](https://github.com/rust-lang/rustup/pull/4717) adds a sub-512-MiB single-thread fallback, but later [rustup#5173](https://github.com/rust-lang/rustup/issues/5173) reports OOM on 1.29.2 and disputes effectiveness. Canonical 1.29.4 containment and clean Windows build+artifact+runtime A/B remain unproven; keep both local mechanisms. [#3966](https://github.com/rust-lang/rustup/issues/3966), [#3125](https://github.com/rust-lang/rustup/issues/3125).
- <a id="wh14"></a>WH14, cargo retry: [rust-lang/rust#148257](https://github.com/rust-lang/rust/issues/148257) is a rustc failure surfaced through a build, not proof of a cargo-owned defect. `cargo-retry.cmd` matches `failed to remove temporary directory` and `(os error 32)`, with four attempts and a two-second delay. The new recovery fixture proves a failed first attempt and successful second; a clean current-Rust with/without-wrapper A/B is still required before removal.
- <a id="wh15"></a>WH15, CUDA installer: the full installer fails silently in a container with 0xE0E00064 from CUDA 13.4 onward. The pinned network-installer component list stays local because NVIDIA's installer is closed source and containers are unsupported.
  [`Install-Cuda.ps1`](../windows/scripts/host/Install-Cuda.ps1)
- <a id="wh19"></a>WH19, `nv/target.h`: `Assert-CudaHeaders` intentionally requires extensionless `nv/target` before the separate guarded fallback creates `nv/target.h`. The order test protects that contract; do not blindly change the assertion to `nv/target.h` or remove the alias. No pinned CUDA 13.5.1 build without the fallback has run, so removal is unproven. [`Install-Cuda.ps1`](../windows/scripts/host/Install-Cuda.ps1)
- <a id="wh17"></a>WH17, CodeQL: keep local SARIF artifact-URI filtering. [codeql-action#3890](https://github.com/github/codeql-action/issues/3890) was closed by the reporter and its only comment is from an author with association NONE, so it is not maintainer confirmation. Open [codeql#8689](https://github.com/github/codeql/issues/8689) records maintainer mbg's statement that compiled-language paths-ignore needs language-by-language work. It names build-mode:none as current product direction, not a proven replacement; [codeql#5618](https://github.com/github/codeql/issues/5618) is also open related work. No effective CLI/query-pack pin or clean pinned build+artifact+SARIF/runtime A/B authorizes removal.
