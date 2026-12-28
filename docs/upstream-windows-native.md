<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: TVM, HailoRT, LLVM, ROCm and the rest

TVM, HailoRT, LLVM, the ROCm projects and a few tools, each with the edits the Windows build applies
to it. The rows are generated from `docs/patches/windows-native.json`; [the register](patch-register.md)
defines the columns. OpenCV and IREE are on [upstream-windows-opencv-iree.md](upstream-windows-opencv-iree.md).

## apache/tvm

Pin: `TVM_COMMIT` (the tag name also names a branch). Repo: <https://github.com/apache/tvm>.

<!-- generated:patch-register.windows-tvm:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN26](#wn26) | apache/tvm | ROCm runtime and `rocm.py` ported to Windows ROCm (rocm spike) | `windows/scripts/build/Build-TvmFromSource.ps1::Get-TvmRocmPatchSpec` | required | TVM sees no Windows ROCm device | not-filed; [apache/tvm#20545](https://github.com/apache/tvm/issues/20545) open; Seven-edit scope remains unfiled: apache/tvm#20545 is an open partial C++ candidate and omits all five legacy rocm.py edits. TileLang#3549 is merged downstream only; it overlaps the rocminfo OSError fallback but adds timeout/prefix/torch probes before gfx900, leaving the other four rocm.py edits and both C++ edits untouched. Other tile-ai/oraluben refs are downstream too; none proves apache acceptance or TVM_COMMIT containment. Executed clone is apache/tvm, not tirx; clean A/B is unproven | TVM_COMMIT at a verified apache/tvm pin containing the complete seven-edit Windows ROCm mechanism, after a clean configure/build/artifact/device-enumeration/runtime A/B with the local patches disabled | keep all seven edits and not-filed; revalidate/file missing mechanisms at the effective apache/tvm pin; treat #20545/#3549 as partial/downstream only; no removal without clean effective-pin configure/build/artifact/device-enumeration/runtime A/B; create tirx only after migration/re-derivation |
| [WN27](#apachetvm) | apache/tvm | wheel versions pretended; arm64 wheels assembled by hand | `windows/scripts/build/Build-TvmFromSource.ps1::SETUPTOOLS_SCM_PRETEND_VERSION`, `windows/scripts/modules/WindowsTvm.Common.psm1` | policy | a shallow clone gives the wheel a dev version; the arm64 wheels are assembled by hand | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-tvm:end -->

## hailo-ai/hailort

Pin: `HAILORT_VERSION` with `HAILORT_COMMIT`. Repo: <https://github.com/hailo-ai/hailort>. It
publishes code drops, merges no outside pull requests and has GitHub issues off, so its forum is the
only channel. Each patch has an inline fallback in `Build-HailortFromSource.ps1`
(`Invoke-HailortSourcePatch`).

<!-- generated:patch-register.windows-hailort:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN28](#wn28) | hailo-ai/hailort | x86 rounding intrinsics only for MSVC on x86 and x64 | `windows/scripts/patches/hailo/001-quantization-msvc-guard.patch` | required | clang-cl and ARM64 fail on the MSVC intrinsics | not-filed; master still has it | HAILORT_VERSION at the first code drop with the fix | one forum post with the four patches |
| [WN29](#wn28) | hailo-ai/hailort | `template<>` on two `nullptr_t` specialisations | `windows/scripts/patches/hailo/002-ioctl-nullptr-template-specialization.patch` | required | clang-cl rejects the specialisations | not-filed; master still has it | HAILORT_VERSION at the first code drop with the fix | one forum post with the four patches |
| [WN30](#wn28) | hailo-ai/hailort | `LockedFile` destructor defined | `windows/scripts/patches/hailo/003-windows-lockedfile-dtor.patch` | required | the link fails on an undefined destructor | not-filed; master still has it | HAILORT_VERSION at the first code drop with the fix | one forum post with the four patches |
| [WN31](#wn28) | hailo-ai/hailort | `_ARM64_=1` for an ARM64 target | `windows/scripts/patches/hailo/004-cmake-target-arch-macro.patch` | required | ARM64 builds with `_AMD64_` and fails | not-filed; master still has it | HAILORT_VERSION at the first code drop with the fix | one forum post with the four patches |

<!-- generated:patch-register.windows-hailort:end -->

## llvm/llvm-project

Pin: `LLVM_WINDOWS_VERSION`. `Build-LlvmFromSource.ps1` builds the patched toolchain that every
clang-cl build of the chain uses.

<!-- generated:patch-register.windows-llvm:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN32](#llvmllvm-project) | llvm/llvm-project | AArch64 size of the async-EH nop after `EH_LABEL` | `windows/scripts/patches/llvm/001-aarch64-ehlabel-size.patch` | required | AArch64 jump tables miscompute branch offsets | fixed-upstream; [llvm/llvm-project#219275](https://github.com/llvm/llvm-project/issues/219275) merged; not on release/23.x | LLVM_WINDOWS_VERSION at the first release with #219275, likely 24.x | at an LLVM release with the fix, drop the patch only after a clean AArch64 build and jump-table/runtime A/B |
| [WN33](#llvmllvm-project) | llvm/llvm-project | SEH pseudos report size zero | `windows/scripts/patches/llvm/002-aarch64-seh-pseudo-size.patch` | required | AArch64 branch offsets miscompute past SEH pseudos | filed; [llvm/llvm-project#219276](https://github.com/llvm/llvm-project/issues/219276) open | LLVM_WINDOWS_VERSION at the first release with #219276 | wait for review |
| [WN34](#wn34) | llvm/llvm-project | aarch64 compiler-rt builtins grafted from the release archive | `windows/scripts/build/Build-LlvmFromSource.ps1::Install-TargetCompilerRt`, `windows/scripts/host/Install-ScoopTools.ps1::compiler-rt builtins for aarch64` | workaround | the arm64 cross lane has no `clang_rt.builtins-aarch64.lib` | wont-file; LLVM_WINDOWS_AARCH64_RT_SHA256 already exists, but the base Dockerfile/driver does not forward it to Install-ScoopTools; patched-stage and base copies differ | n/a: local toolchain policy with incomplete base hash plumbing | keep both copies; owner plumbs the existing LLVM_WINDOWS_AARCH64_RT_SHA256 through the base ARG/driver, then runs a clean ARM64 chain A/B without the base copy |
| [WN35](#llvmllvm-project) | llvm/llvm-project | lld as the default linker; DIA SDK off | `windows/scripts/build/Build-LlvmFromSource.ps1::-DCLANG_DEFAULT_LINKER=lld`, `windows/scripts/build/Build-LlvmFromSource.ps1::-DLLVM_ENABLE_DIA_SDK=OFF` | policy | clang-cl links with link.exe; DIA dies on ATL | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-llvm:end -->

## ROCm: MIGraphX, PyTorch, llama.cpp

The MIGraphX zero-pad patch is applied by both lanes, so it has one shared record, entry 112 on
[upstream-patches-onnxruntime.md](upstream-patches-onnxruntime.md).

<!-- generated:patch-register.windows-rocm:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN36](#rocm-migraphx-pytorch-llamacpp) | ROCm/AMDMIGraphX | a `CMakeLists.txt` for the sqlite amalgamation | `windows/scripts/build/Build-MigraphxFromSource.ps1::Write-SqliteCmakeProject` | workaround | MIGraphX takes sqlite3 through rocm-recipes; we bypass that and need a build file | wont-file | n/a: local policy, never retires | keep local |
| [WN37](#wn37) | ROCm/TheRock | `nlohmann_jsonConfig.cmake` shim drops a missing `.natvis` | `windows/scripts/modules/WindowsMigraphx.Common.psm1::natvis` | workaround | MIGraphX's configure fails on a file the dist lacks | filed; [ROCm/TheRock#10906](https://github.com/ROCm/TheRock/issues/10906) open, [ROCm/TheRock#10907](https://github.com/ROCm/TheRock/issues/10907) open, [ROCm/TheRock#8608](https://github.com/ROCm/TheRock/issues/8608) draft; #8608 is AMD's scratch PR | ROCM_WINDOWS_RELEASE at the first release shipping the natvis | address review feedback |
| [WN38](#wn38) | ROCm/TheRock | rocm-cmake from source | `windows/scripts/build/Build-MigraphxFromSource.ps1::rocm_add_version_resource` | workaround | the dist lacks `rocm_add_version_resource` | fixed-upstream; [ROCm/TheRock#10270](https://github.com/ROCm/TheRock/issues/10270) merged; rocm-cmake is fixed on main, not in 10.2; MLIR/CK is split to WN59 | ROCM_WINDOWS_RELEASE at the first release with #10270 | drop only the rocm-cmake source build at that release after a clean configure/build A/B; keep WN59's MLIR/CK disables |
| [WN59](#wn59) | ROCm/TheRock | MLIR and composable kernel off | `windows/scripts/build/Build-MigraphxFromSource.ps1::-DMIGRAPHX_ENABLE_MLIR=OFF`, `windows/scripts/build/Build-MigraphxFromSource.ps1::-DMIGRAPHX_USE_COMPOSABLEKERNEL=OFF` | workaround | the Windows dist lacks rocMLIR and composable kernel | filed; [ROCm/TheRock#1912](https://github.com/ROCm/TheRock/issues/1912) open; Windows rocMLIR/MIGraphX support remains a feature issue; independent of WN38's rocm-cmake fix | ROCM_WINDOWS_RELEASE at the first release with #1912; re-enable only after build and runtime tests | keep both off until #1912, then re-enable them only with clean build and runtime A/B |
| [WN39](#wn39) | pytorch/pytorch | torchvision's HIP host compiler gets a launcher | `windows/scripts/patches/pytorch/001-torchvision-host-sccache.patch` | optimisation | nothing breaks; torchvision's host C++ misses the compiler cache | wont-file; commit 31a77fc has version.txt 2.15.0a0 but PYTORCH_VERSION is v2.16.0; Assert-TorchRocmTreeVersion rejects that pair before the patch build | n/a: local cache policy; the current version/commit pair is inconsistent | owner resolves PYTORCH_VERSION and TORCH_ROCM_WINDOWS_PYTORCH_COMMIT, then rebase the patch and run a clean ROCm build/cache A/B; keep it local meanwhile |
| [WN40](#rocm-migraphx-pytorch-llamacpp) | pytorch/pytorch | `torch/_rocm_init.py` added after hipify | `windows/scripts/build/Build-TorchRocmFromSource.ps1::Get-TorchRocmInitSource` | policy | torch does not preload ROCm from `rocm_sdk` | wont-file | n/a: local policy, never retires | keep local; mirrors AMD's wheels |
| [WN41](#wn41) | pytorch/pytorch | `Py_GIL_DISABLED=1` on `Python::Module` for the free-threaded twin | `windows/scripts/build/Build-TorchRocmFromSource.ps1::Py_GIL_DISABLED=1` | workaround | the twin links `python3XY.lib` from the reused GIL tree | wont-file; CMake A/B: the append supplies the define only when the reused target lacks it; a clean ROCm twin build not run | n/a: our need comes from reusing the GIL build tree | keep local; test a clean free-threaded ROCm twin without the append and verify compile definitions, wheel ABI, import and GIL-off gates |
| [WN42](#rocm-migraphx-pytorch-llamacpp) | pytorch/vision | lld-link and llvm-lib shims ahead of `link.exe` | `windows/scripts/build/Build-TorchvisionRocmFromSource.ps1::New-TorchvisionLinkerShim` | workaround | setuptools links with MSVC's link.exe | wont-file | n/a: local policy, never retires | keep local |
| [WN43](#wn43) | ggml-org/llama.cpp | `-Wno-ignored-attributes` and `-Wno-nested-anon-types` | `windows/scripts/build/Build-LlamaCppHipFromSource.ps1::-Wno-ignored-attributes` | optimisation | over 100k warning lines per HIP build | wont-file; log noise from MSVC headers | n/a: log noise, not a defect | keep |
| [WN44](#rocm-migraphx-pytorch-llamacpp) | ggml-org/llama.cpp | our `ggml-hip.dll` grafted into the prebuilt CPU zip | `windows/scripts/build/Install-LlamaCpp.ps1::Get-LlamaCppBackendSpec` | policy | upstream's Windows ROCm zip is built for ROCm 10.0; we ship 10.2 | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-rocm:end -->

## Shader, Vulkan and Python tools

<!-- generated:patch-register.windows-tools:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN45](#shader-vulkan-and-python-tools) | shader-slang/slang | SPIR-V `Invariant` added on `Position` by a binary edit | `windows/scripts/modules/WindowsSlang.Common.psm1::Add-SpirvInvariantPosition` | workaround | vertex positions lose `Invariant`, so depth passes can z-fight | fixed-upstream; [shader-slang/slang#14772](https://github.com/shader-slang/slang/issues/14772) closed, [shader-slang/slang#15222](https://github.com/shader-slang/slang/issues/15222) merged | SLANG_VERSION 2026.24.2 or later | once shaders use the attribute, drop the binary edit only after clean shader compile and depth-pass runtime A/B |
| [WN46](#wn46) | shader-slang/slang | WGSL depth-texture rewrites; a `@location` validator | `windows/scripts/modules/WindowsSlang.Common.psm1::Test-WgslVaryingsAreLocated`, `windows/scripts/modules/WindowsSlang.Common.psm1::depthTexturePatches` | workaround | the validator rejects `@location` gaps that naga accepts | not-filed; [shader-slang/slang#10802](https://github.com/shader-slang/slang/issues/10802) open; the validator is broader than naga 31 accepts for non-entry-point structs; DepthTexture2D replacement and clean shader A/B are not run | n/a: no upstream fix yet | keep local; capture entry-point-only and DepthTexture2D shader A/B before narrowing the validator or replacing depth rewrites; related #10802 remains open |
| [WN47](#wn47) | KhronosGroup/Vulkan-ValidationLayers | `CL=/w`, `BUILD_WERROR=OFF`, no sccache | `windows/scripts/build/Build-VulkanValidationLayers.ps1::-DBUILD_WERROR=OFF` | workaround | warnings fail the build; the arm64 compile hung in sccache | wont-file; PR4736 makes BUILD_WERROR=OFF effective; PR4801 defaults it OFF. CL=/w, empty launchers and the ARM64 hang remain independent; current-tag containment and clean A/B are unproven | n/a: local policy, never retires | keep local; no source edit |
| [WN48](#shader-vulkan-and-python-tools) | python/cpython | `Directory.Build.props` forces ClangCL and the ISA floor | `windows/scripts/build/cpython-Directory.Build.props` | policy | CPython builds with MSVC below our ISA floor | wont-file | n/a: local policy, never retires | keep local |
| [WN49](#shader-vulkan-and-python-tools) | python/cpython | `sitecustomize.py` pins `EXT_SUFFIX` on cross | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::EXT_SUFFIX` | workaround | the target interpreter imports no cross-built extension | wont-file; the get_platform() patch is gone | n/a: local policy, never retires | keep the cross part; the smoke checks the native name |
| [WN50](#wn50) | pypa/distutils | import libs copied into `<src>\libs` for source-build virtual environments | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Install-CpythonInTreeImportLib` | workaround | extensions built in a source-build venv cannot find python3XY.lib | filed; [pypa/distutils#452](https://github.com/pypa/distutils/issues/452) draft, [pypa/setuptools#3325](https://github.com/pypa/setuptools/issues/3325) open; the new test fails without the fix on main; an extension build in a source-build venv is not proven | n/a: goes once every sdist uses a fixed setuptools | owner reviews the draft and marks it ready; keep the copy until fixed sdists are universal and a clean source-build venv A/B passes without it |
| [WN55](#wn55) | python/cpython | target-arch CRT DLLs staged beside cross Python; ARM64EC vcruntime140_1 dropped and other mismatches refused | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Copy-CpythonTargetCrt`, `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Repair-CpythonTargetPeFiles` | policy | without the target-arch CRT stage, cross Python can ship an ARM64EC runtime or no loader-visible CRT | wont-file; [python/cpython#109669](https://github.com/python/cpython/issues/109669) closed; CPython closed #109669 as not planned; synthetic 0xA641 fixtures prove the drop/refusal paths, not device loader behavior | n/a: local policy, never retires | keep local; run an ARM64 device loader smoke and a clean without-gate A/B before any removal |
| [WN51](#wn51) | fluttercommunity/plus_plugins | battery_plus: the status event wraps its string in an explicit `EncodableValue` | `windows/scripts/patches/flet-plugins/battery_plus-7.1.1.patch` | required | clang-cl rejects the implicit conversion through `EncodableValue`'s explicit constructor, which MSVC accepts | filed; [fluttercommunity/plus_plugins#4056](https://github.com/fluttercommunity/plus_plugins/issues/4056) open; PR #4056 in review since 2026-12-18; its red checks fail on main too | n/a: flet-client.pubspec.lock pins the plugin, and a moved pin fails Invoke-FletPluginPatch | wait for a maintainer review |
| [WN52](#wn51) | fluttercommunity/plus_plugins | connectivity_plus: `Success` takes an explicit `EncodableValue`, and the sink `Error` drops its `nullptr` details | `windows/scripts/patches/flet-plugins/connectivity_plus-7.3.1.patch` | required | clang-cl finds no `Success` or `Error` overload for the implicit conversions MSVC accepts | filed; [fluttercommunity/plus_plugins#4057](https://github.com/fluttercommunity/plus_plugins/issues/4057) open; PR #4057 in review since 2026-12-18; its red checks fail on main too | n/a: flet-client.pubspec.lock pins the plugin, and a moved pin fails Invoke-FletPluginPatch | wait for a maintainer review |
| [WN53](#wn51) | fluttercommunity/plus_plugins | share_plus: `vector.h` qualifies its WinRT collection interfaces instead of reaching them through the dependent base | `windows/scripts/patches/flet-plugins/share_plus-13.3.1.patch` | required | clang-cl does not look up a dependent base's injected name unqualified | filed; [fluttercommunity/plus_plugins#4058](https://github.com/fluttercommunity/plus_plugins/issues/4058) open; PR #4058 in review since 2026-12-18; its red checks fail on main too | n/a: flet-client.pubspec.lock pins the plugin, and a moved pin fails Invoke-FletPluginPatch | wait for a maintainer review |

<!-- generated:patch-register.windows-tools:end -->

## Evidence

Each entry is what a check of upstream's current code found for one row.

- <a id="wn26"></a>WN26: `apache/tvm` at `TVM_COMMIT`/`TVM_REF` receives seven edits to `rocm_device_api.cc` and legacy `python/tvm/support/rocm.py`, not tirx. [apache/tvm#20545](https://github.com/apache/tvm/pull/20545) is an open partial C++ candidate and omits all five `rocm.py` edits. [TileLang#3549](https://github.com/tile-ai/tilelang/pull/3549) is merged downstream only: it overlaps the rocminfo `OSError` fallback but adds a 10-second timeout/`TimeoutExpired`, second-prefix and torch probes before `gfx900`, leaving the other four `rocm.py` edits and both C++ edits untouched. Other tile-ai/oraluben refs are downstream too; none proves apache acceptance or pin containment. Keep all seven edits and not-filed pending effective-pin evidence and clean configure/build/artifact/device-enumeration/runtime A/B; create tirx only after migration/re-derivation.
- <a id="wn28"></a>WN28 to WN31, HailoRT: all four defects are still on `master`. Hailo merges no outside PRs and
  has GitHub issues off, so post one forum report with the patches.
  [`quantization.hpp:19`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/include/hailo/quantization.hpp#L19),
  [`CMakeLists.txt:26`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/CMakeLists.txt#L26),
  [`driver_os_specific.cpp:311`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/src/vdma/driver/os/windows/driver_os_specific.cpp#L311)
- <a id="wn34"></a>WN34, LLVM compiler-rt copies: `LLVM_WINDOWS_AARCH64_RT_SHA256` already exists, but
  the base Dockerfile/driver does not declare and forward it to `Install-ScoopTools.ps1`. The patched-stage
  and base copies are not equivalent. Keep both while the owner plumbs that existing hash through the base
  ARG/driver and runs a clean ARM64 chain A/B without the base copy; another hash is not the missing piece.
- <a id="wn37"></a>WN37, TheRock natvis: TheRock's nlohmann-json artifact takes only the dev component's default
  patterns, so the `.natvis` is still missing. AMD tests it only in scratch PRs; ours is filed.
  [TheRock `artifact-nlohmann-json.toml`](https://github.com/ROCm/TheRock/blob/2ba9a6ab86/third-party/nlohmann-json/artifact-nlohmann-json.toml),
  [TheRock#8608](https://github.com/ROCm/TheRock/pull/8608)
- <a id="wn38"></a>WN38, rocm-cmake: [TheRock#10270](https://github.com/ROCm/TheRock/pull/10270) fixed the
  missing function on `main`, not in release 10.2. Drop only the source build at the carrying release after
  a clean configure/build A/B.
- <a id="wn59"></a>WN59, MLIR/CK: [TheRock#1912](https://github.com/ROCm/TheRock/issues/1912) remains the
  open Windows rocMLIR/MIGraphX feature issue. Keep both disables independent of WN38; re-enable only at a
  carrying release with clean build and runtime tests.
- <a id="wn39"></a>WN39, torchvision's host launcher: the pinned commit
  [`31a77fc`](https://github.com/pytorch/pytorch/blob/31a77fc9c0a7c6fff15a1ff58c743f53b1a9d457/version.txt)
  contains `2.15.0a0`, while `PYTORCH_VERSION=v2.16.0`. `Assert-TorchRocmTreeVersion` therefore rejects
  the current pair before the patch build. The patch header's 2.15 label matches the commit, but the
  canonical version/commit pair is inconsistent; the owner must resolve it before a clean ROCm build or
  cache A/B. No current image supplies that proof.
- <a id="wn41"></a>WN41, PyTorch free-threaded define: CMake's FindPython sets `Py_GIL_DISABLED=1` on Windows itself,
  and PyTorch ships official cp314t wheels. Our need comes from reusing the GIL build tree. The CMake A/B shows the append is needed only when the reused target lacks the define; a predefined target needs no append. A clean ROCm twin build with wheel ABI, import and GIL-off gates remains required.
  [cmake `Support.cmake:4179`](https://gitlab.kitware.com/cmake/cmake/-/blob/1b90ca28/Modules/FindPython/Support.cmake#L4179-4182)
- <a id="wn43"></a>WN43, llama.cpp warning flags: the C `-Wno-error` flag is gone, since `ggml-base` builds at the pin
  without it under clang 23.1.7. The two C++ flags only cut log noise.
- <a id="wn46"></a>WN46, slang `@location`: on slangc 2026.23.1 a non-entry-point struct can mix members with and
  without `@location`, and naga 31 accepts that WGSL, so the validator is stricter than needed. The same release wants
  `DepthTexture2D` for `SampleCmp`, which would replace the depth rewrites. Keep both local mechanisms
  until entry-point-only and DepthTexture2D shader A/B passes; the current validator is broader than needed.
  [`slang-emit-wgsl.cpp:325`](https://github.com/shader-slang/slang/blob/8cbd5c05c8fd/source/slang/emission/slang-emit-wgsl.cpp#L325),
  [slang#10802](https://github.com/shader-slang/slang/issues/10802)
- <a id="wn47"></a>WN47: PR4736 makes `BUILD_WERROR=OFF` effective and PR4801 defaults it off. They do not cover `CL=/w`, disabled launchers or the ARM64 hang; current-tag containment and clean A/B remain unproven.
- <a id="wn50"></a>WN50: PR137 changes `sysconfig` detection, not `build_ext` library dirs or link behavior. CPython#92897 is partial; setuptools#3325 remains open. [distutils#452](https://github.com/pypa/distutils/pull/452) sends the `sys.base_exec_prefix` fix. Keep the copied libs until fixed sdists are universal and a clean source-build venv build, artifact and import A/B passes.
  [Draft](../windows/upstream/distutils-pcbuild-base-exec-prefix/PR.md)
- <a id="wn55"></a>WN55, CPython arm64 CRT: Microsoft ships the arm64 redist `vcruntime140_1.dll` as
  ARM64EC (`0xA641`), not native ARM64 (`0xAA64`), and CPython closed #109669 as not planned. Our repair
  drops that DLL when native `vcruntime140.dll` is present and refuses other non-target binaries;
  `Copy-CpythonTargetCrt` keeps the loader-visible native CRT beside cross Python. Synthetic ARM64EC
  fixtures pass both paths in `SourceBuild.TargetCpythonTree.Tests.ps1` (17/17); no ARM64 device loader
  run or without-gate A/B has proven removal. This stricter gate is local policy.
  [cpython#109669](https://github.com/python/cpython/issues/109669),
  [`pyproject.props:261`](https://github.com/python/cpython/blob/f4502dd525/PCbuild/pyproject.props#L261)
- <a id="wn51"></a>WN51 to WN53, Flet client plugins: MSVC accepts each construct and clang-cl rejects it. Each patch names its
  plugin's version, so a lock bump that moves the plugin fails the build until the patch is regenerated.
