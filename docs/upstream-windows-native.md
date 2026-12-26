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
| [WN26](#wn26) | apache/tvm | ROCm runtime and `rocm.py` ported to Windows ROCm (rocm spike) | `windows/scripts/build/Build-TvmFromSource.ps1::Get-TvmRocmPatchSpec` | required | TVM sees no Windows ROCm device | filed; [apache/tvm#20545](https://github.com/apache/tvm/issues/20545) open | n/a: TVM's ROCm code moved to apache/tvm-tirx, where nothing is filed | re-derive both files at the next TVM bump |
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
| [WN32](#llvmllvm-project) | llvm/llvm-project | AArch64 size of the async-EH nop after `EH_LABEL` | `windows/scripts/patches/llvm/001-aarch64-ehlabel-size.patch` | required | AArch64 jump tables miscompute branch offsets | fixed-upstream; [llvm/llvm-project#219275](https://github.com/llvm/llvm-project/issues/219275) merged; not on release/23.x | LLVM_WINDOWS_VERSION at the first release with #219275, likely 24.x | drop at that bump |
| [WN33](#llvmllvm-project) | llvm/llvm-project | SEH pseudos report size zero | `windows/scripts/patches/llvm/002-aarch64-seh-pseudo-size.patch` | required | AArch64 branch offsets miscompute past SEH pseudos | filed; [llvm/llvm-project#219276](https://github.com/llvm/llvm-project/issues/219276) open | LLVM_WINDOWS_VERSION at the first release with #219276 | wait for review |
| [WN34](#llvmllvm-project) | llvm/llvm-project | aarch64 compiler-rt builtins grafted from the release archive | `windows/scripts/build/Build-LlvmFromSource.ps1::Install-TargetCompilerRt`, `windows/scripts/host/Install-ScoopTools.ps1::compiler-rt builtins for aarch64` | workaround | the arm64 cross lane has no `clang_rt.builtins-aarch64.lib` | wont-file | n/a: local policy, never retires | keep; test the arm64 chain without the base layer's copy, else give it a sha256 |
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
| [WN38](#wn38) | ROCm/TheRock | rocm-cmake from source; MLIR and CK off | `windows/scripts/build/Build-MigraphxFromSource.ps1::rocm_add_version_resource`, `windows/scripts/build/Build-MigraphxFromSource.ps1::-DMIGRAPHX_ENABLE_MLIR=OFF` | workaround | the dist lacks `rocm_add_version_resource` and rocMLIR | filed; [ROCm/TheRock#10270](https://github.com/ROCm/TheRock/issues/10270) merged, [ROCm/TheRock#1912](https://github.com/ROCm/TheRock/issues/1912) open; rocm-cmake fixed on main, not in 10.2 | ROCM_WINDOWS_RELEASE at the first release with #10270 and rocMLIR | drop rocm-cmake at the release with #10270 |
| [WN39](#rocm-migraphx-pytorch-llamacpp) | pytorch/pytorch | torchvision's HIP host compiler gets a launcher | `windows/scripts/patches/pytorch/001-torchvision-host-sccache.patch` | optimisation | nothing breaks; torchvision's host C++ misses the compiler cache | wont-file | n/a: local policy, never retires | keep local |
| [WN40](#rocm-migraphx-pytorch-llamacpp) | pytorch/pytorch | `torch/_rocm_init.py` added after hipify | `windows/scripts/build/Build-TorchRocmFromSource.ps1::Get-TorchRocmInitSource` | policy | torch does not preload ROCm from `rocm_sdk` | wont-file | n/a: local policy, never retires | keep local; mirrors AMD's wheels |
| [WN41](#wn41) | pytorch/pytorch | `Py_GIL_DISABLED=1` on `Python::Module` for the free-threaded twin | `windows/scripts/build/Build-TorchRocmFromSource.ps1::Py_GIL_DISABLED=1` | workaround | the twin links `python3XY.lib` from the reused GIL tree | wont-file | n/a: our need comes from reusing the GIL build tree | test one rocm twin build without the append |
| [WN42](#rocm-migraphx-pytorch-llamacpp) | pytorch/vision | lld-link and llvm-lib shims ahead of `link.exe` | `windows/scripts/build/Build-TorchvisionRocmFromSource.ps1::New-TorchvisionLinkerShim` | workaround | setuptools links with MSVC's link.exe | wont-file | n/a: local policy, never retires | keep local |
| [WN43](#wn43) | ggml-org/llama.cpp | `-Wno-ignored-attributes` and `-Wno-nested-anon-types` | `windows/scripts/build/Build-LlamaCppHipFromSource.ps1::-Wno-ignored-attributes` | optimisation | over 100k warning lines per HIP build | wont-file; log noise from MSVC headers | n/a: log noise, not a defect | keep |
| [WN44](#rocm-migraphx-pytorch-llamacpp) | ggml-org/llama.cpp | our `ggml-hip.dll` grafted into the prebuilt CPU zip | `windows/scripts/build/Install-LlamaCpp.ps1::Get-LlamaCppBackendSpec` | policy | upstream's Windows ROCm zip is built for ROCm 10.0; we ship 10.2 | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-rocm:end -->

## Shader, Vulkan and Python tools

cmake_format's Python 3.15 lexer fix is one file for both lanes; its record is entry 47 on
[upstream-patches-toolchain.md](upstream-patches-toolchain.md).

<!-- generated:patch-register.windows-tools:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN45](#shader-vulkan-and-python-tools) | shader-slang/slang | SPIR-V `Invariant` added on `Position` by a binary edit | `windows/scripts/modules/WindowsSlang.Common.psm1::Add-SpirvInvariantPosition` | workaround | vertex positions lose `Invariant`, so depth passes can z-fight | fixed-upstream; [shader-slang/slang#14772](https://github.com/shader-slang/slang/issues/14772) closed, [shader-slang/slang#15222](https://github.com/shader-slang/slang/issues/15222) merged | SLANG_VERSION 2026.24.2 or later | drop once the shaders use the attribute |
| [WN46](#wn46) | shader-slang/slang | WGSL depth-texture rewrites; a `@location` validator | `windows/scripts/modules/WindowsSlang.Common.psm1::Test-WgslVaryingsAreLocated`, `windows/scripts/modules/WindowsSlang.Common.psm1::depthTexturePatches` | workaround | the validator rejects `@location` gaps that naga accepts | not-filed; [shader-slang/slang#10802](https://github.com/shader-slang/slang/issues/10802) open; naga 31 accepts the 2026.23.1 output | n/a: no upstream fix yet | narrow the validator to entry-point structs; declare DepthTexture2D |
| [WN47](#shader-vulkan-and-python-tools) | KhronosGroup/Vulkan-ValidationLayers | `CL=/w`, `BUILD_WERROR=OFF`, no sccache | `windows/scripts/build/Build-VulkanValidationLayers.ps1::-DBUILD_WERROR=OFF` | workaround | warnings fail the build; the arm64 compile hung in sccache | wont-file | n/a: local policy, never retires | keep local; no source edit |
| [WN48](#shader-vulkan-and-python-tools) | python/cpython | `Directory.Build.props` forces ClangCL and the ISA floor | `windows/scripts/build/cpython-Directory.Build.props` | policy | CPython builds with MSVC below our ISA floor | wont-file | n/a: local policy, never retires | keep local |
| [WN49](#shader-vulkan-and-python-tools) | python/cpython | `sitecustomize.py` pins `EXT_SUFFIX` on cross | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::EXT_SUFFIX` | workaround | the target interpreter imports no cross-built extension | wont-file; the get_platform() patch is gone | n/a: local policy, never retires | keep the cross part; the smoke checks the native name |
| [WN50](#wn50) | python/cpython | import libs copied into `<src>\libs`; host CRT DLLs replaced on arm64 | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Install-CpythonInTreeImportLib`, `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Copy-CpythonTargetCrt` | workaround | extensions find no import lib; arm64 stages an ARM64EC CRT | wont-file; [python/cpython#109669](https://github.com/python/cpython/issues/109669) closed, [pypa/setuptools#3325](https://github.com/pypa/setuptools/issues/3325) open | n/a: the import-lib half once every sdist uses a fixed setuptools; the CRT half never | post the import-lib fix in `windows/upstream/distutils-pcbuild-base-exec-prefix` |
| [WN51](#wn51) | fluttercommunity/plus_plugins | battery_plus: the status event wraps its string in an explicit `EncodableValue` | `windows/scripts/patches/flet-plugins/battery_plus-7.1.1.patch` | required | clang-cl rejects the implicit conversion through `EncodableValue`'s explicit constructor, which MSVC accepts | filed; [fluttercommunity/plus_plugins#4056](https://github.com/fluttercommunity/plus_plugins/issues/4056) open; PR #4056 in review since 2026-12-18; its red checks fail on main too | n/a: flet-client.pubspec.lock pins the plugin, and a moved pin fails Invoke-FletPluginPatch | wait for a maintainer review |
| [WN52](#wn51) | fluttercommunity/plus_plugins | connectivity_plus: `Success` takes an explicit `EncodableValue`, and the sink `Error` drops its `nullptr` details | `windows/scripts/patches/flet-plugins/connectivity_plus-7.3.1.patch` | required | clang-cl finds no `Success` or `Error` overload for the implicit conversions MSVC accepts | filed; [fluttercommunity/plus_plugins#4057](https://github.com/fluttercommunity/plus_plugins/issues/4057) open; PR #4057 in review since 2026-12-18; its red checks fail on main too | n/a: flet-client.pubspec.lock pins the plugin, and a moved pin fails Invoke-FletPluginPatch | wait for a maintainer review |
| [WN53](#wn51) | fluttercommunity/plus_plugins | share_plus: `vector.h` qualifies its WinRT collection interfaces instead of reaching them through the dependent base | `windows/scripts/patches/flet-plugins/share_plus-13.3.1.patch` | required | clang-cl does not look up a dependent base's injected name unqualified | filed; [fluttercommunity/plus_plugins#4058](https://github.com/fluttercommunity/plus_plugins/issues/4058) open; PR #4058 in review since 2026-12-18; its red checks fail on main too | n/a: flet-client.pubspec.lock pins the plugin, and a moved pin fails Invoke-FletPluginPatch | wait for a maintainer review |

<!-- generated:patch-register.windows-tools:end -->

## Evidence

Each entry is what a check of upstream's current code found for one row.

- <a id="wn26"></a>WN26, TVM on Windows ROCm: open PR #20545 replaces `hsa_init` with `hipGetDeviceCount` for
  Windows ROCm. Our `rocm.py` parts, `shutil.which` and the `rocminfo` fallback, stay local. TVM's ROCm code has moved to
  apache/tvm-tirx, so the PR edits files that are gone there.
  [tvm#20545](https://github.com/apache/tvm/pull/20545)
- <a id="wn28"></a>WN28 to WN31, HailoRT: all four defects are still on `master`. Hailo merges no outside PRs and
  has GitHub issues off, so post one forum report with the patches.
  [`quantization.hpp:19`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/include/hailo/quantization.hpp#L19),
  [`CMakeLists.txt:26`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/CMakeLists.txt#L26),
  [`driver_os_specific.cpp:311`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/src/vdma/driver/os/windows/driver_os_specific.cpp#L311)
- <a id="wn37"></a>WN37, TheRock natvis: TheRock's nlohmann-json artifact takes only the dev component's default
  patterns, so the `.natvis` is still missing. AMD tests it only in scratch PRs; ours is filed.
  [TheRock `artifact-nlohmann-json.toml`](https://github.com/ROCm/TheRock/blob/2ba9a6ab86/third-party/nlohmann-json/artifact-nlohmann-json.toml),
  [TheRock#8608](https://github.com/ROCm/TheRock/pull/8608)
- <a id="wn38"></a>WN38, TheRock dist: the rocm-cmake part is fixed on `main` by PR #10270 but not in release 10.2.
  The missing rocMLIR and MIGraphX for Windows are the open feature issue #1912.
  [TheRock#10270](https://github.com/ROCm/TheRock/pull/10270), [TheRock#1912](https://github.com/ROCm/TheRock/issues/1912)
- <a id="wn41"></a>WN41, PyTorch free-threaded define: CMake's FindPython sets `Py_GIL_DISABLED=1` on Windows itself,
  and PyTorch ships official cp314t wheels. Our need comes from reusing the GIL build tree.
  [cmake `Support.cmake:4179`](https://gitlab.kitware.com/cmake/cmake/-/blob/1b90ca28/Modules/FindPython/Support.cmake#L4179-4182)
- <a id="wn43"></a>WN43, llama.cpp warning flags: the C `-Wno-error` flag is gone, since `ggml-base` builds at the pin
  without it under clang 23.1.7. The two C++ flags only cut log noise.
- <a id="wn46"></a>WN46, slang `@location`: on slangc 2026.23.1 a non-entry-point struct can mix members with and
  without `@location`, and naga 31 accepts that WGSL, so the validator is stricter than needed. The same release wants
  `DepthTexture2D` for `SampleCmp`, which would replace the depth rewrites.
  [`slang-emit-wgsl.cpp:325`](https://github.com/shader-slang/slang/blob/8cbd5c05c8fd/source/slang/emission/slang-emit-wgsl.cpp#L325),
  [slang#10802](https://github.com/shader-slang/slang/issues/10802)
- <a id="wn50"></a>WN50, CPython arm64 CRT: Microsoft ships the arm64 `vcruntime140_1.dll` as ARM64EC on purpose,
  and CPython closed the same report (#109669) as not planned. Our stricter arch gate is our own choice.
  [cpython#109669](https://github.com/python/cpython/issues/109669),
  [`pyproject.props:261`](https://github.com/python/cpython/blob/f4502dd525/PCbuild/pyproject.props#L261)
- <a id="wn51"></a>WN51 to WN53, Flet client plugins: MSVC accepts each construct and clang-cl rejects it. Each patch names its
  plugin's version, so a lock bump that moves the plugin fails the build until the patch is regenerated.
