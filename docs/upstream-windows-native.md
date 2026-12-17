<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: OpenCV, IREE, TVM, HailoRT, LLVM, ROCm and the rest

OpenCV, IREE, TVM, HailoRT, LLVM, the ROCm projects and a few tools, each with the edits the
Windows build applies to it. [The index page](upstream-windows-patches.md) explains the columns.
Paths are under `windows/scripts/`
unless they start with `shared/`; `P/` is `patches/` and `build/` holds the `Build-*.ps1` scripts.

## opencv/opencv and opencv_contrib

Pin: `OPENCV_VERSION`. Repos: <https://github.com/opencv/opencv>,
<https://github.com/opencv/opencv_contrib>. A defect present on `4.x` is fixed on `4.x`.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| `FindONNX`: `ocv_add_library` becomes `add_library` for an IMPORTED target | `P/opencv/001-cmake-clang-cl-compat.patch` | draft ready (`windows/upstream/opencv-findonnx-imported-target`); `4.x` and `5.x` still have it | file the draft PR on `4.x` |
| NEON dotprod and fp16 probes accept clang-cl | `build/Build-OpencvFromSource.ps1:49-64` | draft ready (`opencv-neon-probes-clang-cl`), grade B | file the draft PR on `4.x` |
| CUDA refused under clang-cl; clang-only flags leak into nvcc's host pass | `P/opencv/001`, hunks 3 to 5 | not filed, grade B | file a feature issue first |
| CMP0146 and CMP0148 `OLD` to `NEW` | `P/opencv/001`, hunk 1 | local | keep local |
| a stub `FindPythonInterp.cmake` | `build/Build-OpencvFromSource.ps1:72-90` | not filed | file issue: CMake 4 removed the module OpenCV still loads |
| `softfloat.cpp` typedefs become macros, arm64 | same script, :37-47 | local hack; the issue draft is in `out/` | file the issue; upstream wants a rename |
| NEON probe flags given as cache overrides | same script, :279-287 | local | keep local until the probe PR lands |
| `/FIcstring`, `/D_USE_MATH_DEFINES` on arm64 | same script, :110, 132 | local | keep local |
| gapi `/DELAYLOAD` for dxcore and DirectML | `P/opencv/cmake-hooks/POST_CREATE_MODULE_LIBRARY_opencv_gapi.cmake` | local | keep local (Server Core) |
| pkg-config on Windows for the chain FFmpeg | `P/opencv/pkgconfig-shim.cmake` | local, opt-in | file issue: OpenCV runs pkg-config only on UNIX |
| ORT header tree staged; dnn's ORT download blocked | same script, :478-510 | local | keep local (one ORT) |
| `BUILD_opencv_dnn_superres=OFF` | same script, :145 | not filed | file issue on opencv_contrib: it still uses `ENGINE_CLASSIC` |
| contrib: software popcount on `_M_ARM64` | `P/opencv_contrib/002-arm64-cudafilters-popcount.patch` | not filed; `5.x` still calls `_mm_popcnt_u64` | draft PR |
| contrib: `_mm_setr_epi64x` only for real MSVC | `P/opencv_contrib/003-gapi-fluid-clangcl-setr-epi64x.patch` | not filed | draft PR |

## iree-org/iree

Pin: `IREE_VERSION`. Repo: <https://github.com/iree-org/iree>. IREE enforces DCO.
`B-Iree` is `build/Build-IreeFromSource.ps1`.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| ELF trampoline: `MATCHES 64` becomes x64 only | B-Iree:304-312 | draft ready (`iree-elf-arch-x64-match`); `main` still has it | file the draft PR |
| i8mm tile loses `ALWAYS_INLINE inline` | B-Iree:331-337 | draft ready (`iree-ukernel-i8mm-linkage`); `main` still has it | file the draft PR |
| literal `ml64` becomes `${IREE_MASM_COMPILER}` | B-Iree:314-324 | not filed, grade B | raise as the reviewer note in the ELF PR |
| genrule `python3` becomes `${Python3_EXECUTABLE}` | B-Iree:289-300 | not filed | draft PR |
| AVX-512 ukernel flags for clang-cl | B-Iree:99-117 | local | keep local (our ISA floor overrides `/arch`) |
| HIP loader tries `amdhip64_7.dll` and `_6`, and resets the path builder per name | B-Iree:127-145 | not filed | file issue: Windows ROCm DLL names |
| empty `IREE_ROCM_TEST_TARGET_CHIP`; a local device bitcode path | B-Iree:124, 147-156 | not filed | file issue: the default bitcode URL is dead |
| `CleanEggInfo` no longer deletes the egg-info | B-Iree:170-178 | not filed | file issue |
| abi3 off for the free-threaded twin | B-Iree:180-195 | not filed | file issue: the SOABI test never matches `cpXYt-win_amd64` |
| host tools copied to names without `.exe` | B-Iree:405-410 | not filed; draft in `out/` | file the drafted issue |
| `enable-ehsc.cmake` project include | `P/iree/enable-ehsc.cmake` | local | keep local; report nanobind's missing `/EH` to MLIR if it recurs |
| compiler-rt builtins on the link line; DIA SDK off | B-Iree:158-168, 395 | local | keep local |

## apache/tvm

Pin: `TVM_COMMIT` (the tag name also names a branch). Repo: <https://github.com/apache/tvm>.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| ROCm runtime and `rocm.py` ported to Windows ROCm, seven regex edits | `build/Build-TvmFromSource.ps1:63-99`, the ROCm spike only | not filed | draft PR for the generic three: `hipGetDeviceCount`, `shutil.which`, the `rocminfo` fallback |
| wheel versions through `SETUPTOOLS_SCM_PRETEND_VERSION`; arm64 wheels assembled by hand | same script, :145-350; `modules/WindowsTvm.Common.psm1` | local | keep local |

## hailo-ai/hailort

Pin: `HAILORT_VERSION` with `HAILORT_COMMIT`. Repo: <https://github.com/hailo-ai/hailort>; it
publishes code drops, so an issue is the likelier channel. Each patch has an inline fallback in
`build/Build-HailortFromSource.ps1:129-172`.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| x86 rounding intrinsics only for MSVC on x86 and x64 | `P/hailo/001-quantization-msvc-guard.patch` | not filed | file issue with the patch |
| `template<>` on two `nullptr_t` specialisations | `P/hailo/002-ioctl-nullptr-template-specialization.patch` | not filed; `master` still lacks it | file issue with the patch |
| `LockedFile` destructor defined | `P/hailo/003-windows-lockedfile-dtor.patch` | not filed | file issue with the patch |
| `_ARM64_=1` for an ARM64 target | `P/hailo/004-cmake-target-arch-macro.patch` | not filed; `master` sets `_AMD64_` for any 64-bit build | file issue with the patch |

## llvm/llvm-project

Pin: `LLVM_WINDOWS_VERSION`. `build/Build-LlvmFromSource.ps1` builds the patched toolchain that
every clang-cl build of the chain uses.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| AArch64 size of the async-EH nop after `EH_LABEL` | `P/llvm/001-aarch64-ehlabel-size.patch` | filed: [#219275](https://github.com/llvm/llvm-project/pull/219275), merged to `main`. Not on `release/23.x`, so not in 23.1.8 | drop when the pin reaches a release with it, likely 24.x |
| SEH pseudos report size zero | `P/llvm/002-aarch64-seh-pseudo-size.patch` | filed: [#219276](https://github.com/llvm/llvm-project/pull/219276), open | wait for review |
| aarch64 compiler-rt builtins grafted from the release archive | `build/Build-LlvmFromSource.ps1:41-63`; `host/Install-ScoopTools.ps1:335-350` | local | keep local. The base layer's graft has no sha256 yet |
| lld as the default linker; DIA SDK off | `build/Build-LlvmFromSource.ps1:149-185` | local | keep local |

## ROCm: MIGraphX, PyTorch, llama.cpp

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [ROCm/AMDMIGraphX](https://github.com/ROCm/AMDMIGraphX), `MIGRAPHX_WINDOWS_COMMIT` | explicit zero pads kept before max pooling | `shared/upstream/migraphx/patches/0001-preserve-zero-pad-maxpool.patch` (fatal) | fixed upstream: merged as [#5537](https://github.com/ROCm/AMDMIGraphX/pull/5537) after the `rocm-10.2` tag. The Linux copy matches #5537; this copy has older test hunks | drop after the ROCm bump that carries #5537; until then, take the Linux copy's test hunks |
| MIGraphX | a `CMakeLists.txt` for the sqlite amalgamation | `build/Build-MigraphxFromSource.ps1:66-76` | local | keep local |
| [ROCm/TheRock](https://github.com/ROCm/TheRock), `ROCM_WINDOWS_RELEASE` | `nlohmann_jsonConfig.cmake` shim drops a missing `.natvis` | `modules/WindowsMigraphx.Common.psm1:338-360` | not filed | file issue: packaging bug |
| TheRock | rocm-cmake from source; MLIR and CK off | `build/Build-MigraphxFromSource.ps1:85-152` | not filed | file issue: the dist lacks `rocm_add_version_resource` and rocMLIR |
| [pytorch/pytorch](https://github.com/pytorch/pytorch), `PYTORCH_VERSION` | torchvision's HIP host compiler gets a launcher | `P/pytorch/001-torchvision-host-sccache.patch` | local, grade C | keep local |
| PyTorch | `torch/_rocm_init.py` added after hipify | `build/Build-TorchRocmFromSource.ps1:51-65` | local | keep local; mirrors AMD's wheels |
| PyTorch | `Py_GIL_DISABLED=1` on `Python::Module` for the free-threaded twin | same script, :324-405 | not filed | file issue: on Windows the define selects `python3XYt.lib` |
| [pytorch/vision](https://github.com/pytorch/vision) | lld-link and llvm-lib shims ahead of `link.exe` | `build/Build-TorchvisionRocmFromSource.ps1:44-80` | local | keep local |
| [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp), `LLAMA_CPP_HIP_COMMIT` | `-Wno-error=incompatible-pointer-types` and two warning flags | `build/Build-LlamaCppHipFromSource.ps1:61-63` | local | file issue once the AMD clang error is reduced to one site |
| llama.cpp | our `ggml-hip.dll` grafted into the prebuilt CPU zip | `build/Install-LlamaCpp.ps1:46-50` | local | keep local |

## Shader, Vulkan and Python tools

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [shader-slang/slang](https://github.com/shader-slang/slang), `SLANG_VERSION` | SPIR-V `Invariant` added on `Position` by a binary edit | `modules/WindowsSlang.Common.psm1:308-344` | fixed upstream: [#14772](https://github.com/shader-slang/slang/issues/14772) closed by slang#15222 (`[vk::invariant]`), after v2026.24.1 | drop after the bump to the first release with it |
| slang | WGSL depth-texture rewrites from the consumer manifest; a `@location` validator | `modules/WindowsSlang.Common.psm1:14, 458-478` | not filed | file issue for the dropped `@location` |
| [KhronosGroup/Vulkan-ValidationLayers](https://github.com/KhronosGroup/Vulkan-ValidationLayers), `VULKAN_VERSION` | `CL=/w`, `BUILD_WERROR=OFF`, no sccache for VVL | `build/Build-VulkanValidationLayers.ps1:48-118` | local | keep local; no source edit |
| [python/cpython](https://github.com/python/cpython), `PYTHON_VERSION` | `Directory.Build.props` forces ClangCL and the ISA floor | `build/cpython-Directory.Build.props` | local | keep local |
| CPython | `sitecustomize.py` pins `EXT_SUFFIX` on cross | `modules/WindowsSourceBuild.Common.psm1:2393-2497` | the `get_platform()` patch is removed: at `PYTHON_VERSION`, `PC/pyconfig.h` gives clang the `64 bit (AMD64)` and `64 bit (ARM64)` markers, and `get_platform()` reads `_sysconfig`, compiled from `_M_X64` or `_M_ARM64` | keep the cross part; `Test-Container.ps1`'s smoke checks the native name |
| CPython | import libs copied into `<src>\libs`; host CRT DLLs replaced on arm64 | same module, :760-871 | not filed | file issue for the arm64 CRT staging |
| [cheshirekow/cmake_format](https://github.com/cheshirekow/cmake_format), `cmake-format==0.6.13` | lexer vendors 3.14's `re.Scanner` | `linux/scripts/lib/cmakelang-py315.py` | local | keep local; the project is unmaintained |
