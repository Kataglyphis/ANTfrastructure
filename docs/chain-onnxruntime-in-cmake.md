<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The chain's ONNX Runtime in a CMake build

`cmake/ChainOnnxRuntime.cmake` stops a configure that found an ONNX Runtime or a GenAI the family did not build.
It also finds AMD's plugin module. The rule behind it is
[ONNX Runtime has one source](onnxruntime-single-source.md).

## Use it

Put the hub's `cmake/` on `CMAKE_MODULE_PATH` and find the library as before. Then ask:

```cmake
include(ChainOnnxRuntime)
kataglyphis_assert_chain_onnxruntime("${ort_library}")   # the .so or .dll itself, not the import library
kataglyphis_assert_chain_genai("${genai_library}")
kataglyphis_amdgpu_ep_module(module)                     # only for AMD cards, in the rocm image
```

- A failed proof ends the configure and names the library.
- The module reads `CMAKE_SYSTEM_NAME`, so a cross build is checked for its target. It knows Linux and Windows.
- `kataglyphis_amdgpu_ep_module` returns the path of `libmigraphx-ep.so`. The name and the folder come from
  `linux/scripts/06-packaging/ort-runtime-bundle.sh`, which reads `ORT_AMDGPU_EP_ROOT`.

## What counts as proof

A compiler writes a source file's path into the binary wherever the code uses `__FILE__`. The chain builds in
folders of its own:

| Library | Linux | Windows |
| --- | --- | --- |
| ONNX Runtime | `/opt/onnxruntime/onnxruntime/core/` | `C:\temp\onnx-src\onnxruntime\core\` |
| GenAI | `/opt/onnxruntime-genai/` | `C:\temp\onnx-genai-src\` |

The library must hold the whole path of one source file below that folder, as the image's census asks. The folder
alone is no proof, because other code names it: OxidANT's loader holds the first one, and GenAI holds
`/opt/onnxruntime-genai/.pinned-deps/llguidance`.

`test-cmake-chain-onnxruntime.sh` reads the folders from the build scripts. It fails when one moves without this module.

## What it cannot see

- It cannot tell two chain builds apart. An older image's library passes.
- It checks the file it is given. A library that a program loads by name at run time is a matter for the
  [package checks](consumer-image-contract.md#prove-your-bundle-ships-the-images-onnx-runtime).
- GenAI on Linux holds one such path only. It is dlib's `matrix_trsm.h`, which onnxruntime-extensions brings in.
  When a GenAI bump drops it, every Linux configure stops with "no source path under /opt/onnxruntime-genai/".
  Look at the new library before you widen the rule:

```bash
strings -n 8 /usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so | grep /opt/onnxruntime-genai/
```
