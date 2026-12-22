<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows lane: what to send upstream, and in what shape

This page is the register of every local change the Windows chain makes to upstream code. It
says how to read the inventory, which items to send first and how to check one before filing.
The rows themselves are on one page per upstream group, linked below. The Linux chain has its own
register, [upstreamable-patches.md](upstreamable-patches.md); a patch both chains apply is graded
there and linked from here.

The owner files every submission. Nothing under [`windows/upstream/`](../windows/upstream/README.md)
or [`upstream/`](upstream/README.md) goes out without the owner's word.

## How to read the inventory

Every row is a record in `docs/patches/`. Both chains share [one schema](patch-register.md). It
holds the class and the status with its upstream refs. It names the pin that retires a change and
the next step. The drafts keep the Linux page's A and B grades. A is a defect fixed in upstream's
shape. B is a defect where a maintainer must decide first.

A local change takes one of four forms. [The patch catalogue](../windows/scripts/patches/README.md)
says why each fix has the form it has:

- a static `.patch` under `windows/scripts/patches/<component>/` or `shared/upstream/<component>/patches/`
- an inline guarded edit in a `Build-*.ps1` script or a module
- a whole file, shim or stub staged over or beside the upstream one
- a build option, define or host setting that exists only to avoid an upstream defect

## The inventory, by upstream

| Page | Upstreams |
| --- | --- |
| [upstream-windows-onnxruntime.md](upstream-windows-onnxruntime.md) | ONNX Runtime, the trees it fetches (onnx, CUTLASS, KleidiAI, Dawn), its plugin EPs, onnxruntime-genai, llguidance |
| [upstream-windows-media.md](upstream-windows-media.md) | GStreamer and its meson subprojects, gst-plugins-rs, meson, FFmpeg and its codecs |
| [upstream-windows-litert.md](upstream-windows-litert.md) | LiteRT, LiteRT-LM, the trees their Bazel builds fetch, the generic shims |
| [upstream-windows-opencv-iree.md](upstream-windows-opencv-iree.md) | OpenCV, opencv_contrib, IREE |
| [upstream-windows-native.md](upstream-windows-native.md) | TVM, HailoRT, LLVM, MIGraphX and TheRock, PyTorch, llama.cpp, Slang, CPython |
| [upstream-windows-host.md](upstream-windows-host.md) | hcsshim and the Windows container host, BuildKit, the MSVC STL, sccache, the host tools |

## Send these first

A wrong result with no error comes first, then a fix that is already in upstream's shape.

1. ONNX Runtime: the DirectML MatMul with a 1-D right input reads one row for all rows
   ([ORT](upstream-windows-onnxruntime.md#microsoftonnxruntime)).
2. onnxruntime-ep-amdgpu: the two lifetime patches, as issues with the patches attached ([ORT](upstream-windows-onnxruntime.md#plugin-execution-providers)).
3. The ready drafts: ORT `softmax.cc` and `tunable.h`, OpenCV `FindONNX` and the NEON probes,
   and the GStreamer SSE and mediafoundation gates ([drafts](../windows/upstream/README.md)).
   The two IREE fixes are filed as drafts (iree-org/iree#25531, #25532), build-verified on current main.
4. ONNX Runtime: the pybind free-threaded define and the CUDA plugin force-include test.
5. HailoRT: the four clang-cl and ARM64 patches, as one post on Hailo's forum.
6. The issue draft for the Windows container host's lost shutdown notification
   ([host](upstream-windows-host.md)).

## Drop on the next bump

Upstream already has these fixes: the records in state `fixed-upstream`. Each goes when its pin
moves past the fix. Its `retired_by` names the pin.

## Already filed

| Upstream | Item | Status |
| --- | --- | --- |
| llvm/llvm-project | [#219275](https://github.com/llvm/llvm-project/pull/219275) the async-EH nop after `EH_LABEL` | merged to `main`; not on `release/23.x`, so `llvm/001` stays |
| llvm/llvm-project | [#219276](https://github.com/llvm/llvm-project/pull/219276) SEH pseudos as zero-size | open |
| microsoft/hcsshim | [#2855](https://github.com/microsoft/hcsshim/pull/2855) configurable teardown timeouts | closed by us 2026-12-18: not needed since Windows build 26300.10253 |
| microsoft/Windows-Containers | [#647](https://github.com/microsoft/Windows-Containers/issues/647) the LSM boot hang | closed; fixed by the host update to build 26300.10253, nothing local to drop |
| google-ai-edge/LiteRT-LM | [#3245](https://github.com/google-ai-edge/LiteRT-LM/issues/3245) the CMake lane is stale against Bazel | open |
| microsoft/onnxruntime | [#29741](https://github.com/microsoft/onnxruntime/pull/29741) clang on Windows, someone else's PR that carries our DML hunks | open |
| mozilla/sccache | [#2808](https://github.com/mozilla/sccache/issues/2808) nvcc deadlock and miscompile | closed. The deadlock was a broken cache mount. The watchdog stays. |
| opencv/opencv | [#29788](https://github.com/opencv/opencv/issues/29788) dnn ORT `char*` against `ORTCHAR_T` | closed; it was already fixed upstream |

## Before filing anything

Run [the checklist](patch-register.md#before-filing-anything) before every submission.
