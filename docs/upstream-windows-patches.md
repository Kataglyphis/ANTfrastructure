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

Each row names the upstream, the local change, the file that makes it, its status and the next
step. The status column uses these words:

| Status | Meaning |
| --- | --- |
| filed | an upstream issue or pull request exists; its number is in the row |
| draft ready | a patch and a description wait under `windows/upstream/` or `docs/upstream/` |
| not filed | a genuine upstream defect with no submission yet |
| superseded | someone else's open pull request carries the same fix |
| fixed upstream | upstream `main` or a release has the fix; the pin predates it |
| local | right for this build and wrong for everyone else; never file it |

The next step is one of: draft PR, file issue, drop after bump or keep local (with the reason).
A row marked "fixed upstream" is a version bump, not a submission.

The drafts keep the A and B grades of the Linux page. A is a defect whose fix is in the shape
upstream wants. B is a defect where a maintainer has a design call to make first.

A local change takes one of four forms; [the patch catalogue](../windows/scripts/patches/README.md)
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
| [upstream-windows-native.md](upstream-windows-native.md) | OpenCV, IREE, TVM, HailoRT, LLVM, MIGraphX and TheRock, PyTorch, llama.cpp, Slang, CPython |
| [upstream-windows-host.md](upstream-windows-host.md) | hcsshim and the Windows container host, BuildKit, the MSVC STL, sccache, the host tools |

## Send these first

A wrong result with no error comes first, then a fix that is already in upstream's shape.

1. ONNX Runtime: the DirectML MatMul with a 1-D right input reads one row for all rows
   ([ORT](upstream-windows-onnxruntime.md#microsoftonnxruntime)).
2. onnxruntime-ep-amdgpu: the two lifetime patches, as issues with the patches attached ([ORT](upstream-windows-onnxruntime.md#plugin-execution-providers)).
3. The ready drafts: ORT `softmax.cc` and `tunable.h`, OpenCV `FindONNX` and the NEON probes,
   the GStreamer SSE and mediafoundation gates, and the two IREE fixes
   ([drafts](../windows/upstream/README.md)).
4. ONNX Runtime: the pybind free-threaded define and the CUDA plugin force-include test.
5. HailoRT: the four clang-cl and ARM64 patches, as one post on Hailo's forum.
6. The issue draft for the Windows container host's lost shutdown notification
   ([host](upstream-windows-host.md)).

## Drop on the next bump

Upstream already has these fixes. Each goes when its pin moves past the fix:

- GStreamer: the onnxinference wide path, the DTLS retry and the Vulkan library directory.
  The prepared Vulkan draft is moot.
- meson 1.13.0: both interpreter rewrites. The rewrite throws on the new layout.
- onnx 1.23, through the next ORT bump: the `ScopedHandle` rewrite.
- Slang: the binary `Invariant` edit, once a release carries `[vk::invariant]`.
- CPython: the `get_platform()` half of the `sitecustomize.py` shim.
- sccache: the C++20 module gate, the nvcc opt-in and the stall watchdog.
- LiteRT-LM: the Highway pin rewrite, once its WORKSPACE names Highway 1.4.0.
- The RDNA4 GPU gate, after the host's AMD driver update.
- MIGraphX: the zero-pad patch, with the ROCm bump ([#5537](upstream-windows-native.md#rocm-migraphx-pytorch-llamacpp)).

## Already filed

| Upstream | Item | Status |
| --- | --- | --- |
| llvm/llvm-project | [#219275](https://github.com/llvm/llvm-project/pull/219275) the async-EH nop after `EH_LABEL` | merged to `main`; not on `release/23.x`, so `llvm/001` stays |
| llvm/llvm-project | [#219276](https://github.com/llvm/llvm-project/pull/219276) SEH pseudos as zero-size | open |
| microsoft/hcsshim | [#2855](https://github.com/microsoft/hcsshim/pull/2855) configurable teardown timeouts | open, unreviewed |
| microsoft/Windows-Containers | [#647](https://github.com/microsoft/Windows-Containers/issues/647) the LSM boot hang | closed; fixed by the host update to build 26300.10253, nothing local to drop |
| google-ai-edge/LiteRT-LM | [#3245](https://github.com/google-ai-edge/LiteRT-LM/issues/3245) the CMake lane is stale against Bazel | open |
| microsoft/onnxruntime | [#29741](https://github.com/microsoft/onnxruntime/pull/29741) clang on Windows, someone else's PR that carries our DML hunks | open |
| mozilla/sccache | [#2808](https://github.com/mozilla/sccache/issues/2808) nvcc deadlock and miscompile | closed, fixed in 0.18.0 |
| opencv/opencv | [#29788](https://github.com/opencv/opencv/issues/29788) dnn ORT `char*` against `ORTCHAR_T` | closed; it was already fixed upstream |

## Before filing anything

opencv#29788 reported a defect upstream had fixed weeks earlier, and it cost a maintainer a
triage cycle. Run these three checks before every submission:

```sh
# 1. Is the defect still on the branch you are targeting? Check the development branch and every
#    active release branch, not only the pinned tag. OpenCV fixes a 4.x defect on 4.x.
curl -fsSL https://raw.githubusercontent.com/<org>/<repo>/<branch>/<path>

# 2. Has somebody already sent it? Search for the symbol the fix touches, not only the file.
gh search prs --repo <org>/<repo> --state open '<symbol>'
gh api "repos/<org>/<repo>/commits?path=<file>&sha=<branch>"
#    GStreamer lives on GitLab, which gh cannot see:
curl -fsSL "https://gitlab.freedesktop.org/api/v4/projects/gstreamer%2Fgstreamer/merge_requests?state=opened&search=<term>"

# 3. Does the patch still apply?
git apply --check -p1 --ignore-whitespace <the .patch>
```

Step 2 found that two prepared ORT submissions duplicated onnxruntime#29741. That search used
the symbol `AbstractOperatorDesc`; a file-name search had missed it. If the defect is already
fixed, the row becomes "fixed upstream" and the action is a version bump.

`windows/scripts/tests/Test-PatchesApplyClean.ps1` runs step 3 for every static patch without a
container rebuild.
