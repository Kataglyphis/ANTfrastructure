# Linux upstream register: every local change to upstream code

Every place the Linux chain changes, works around or pins away from upstream code, with its upstream
status and the next step. Use it to pick what to send upstream, and to see what a version bump retires.

The Windows chain has its own [register](upstream-windows-patches.md), with its submissions under
`windows/upstream/`. A change both chains carry is graded once: the MIGraphX zero-pad fix on the
Windows page, the sccache build on [its own page](../shared/upstream/sccache/README.md), and the
rest here.

The records, the detail and any ready message are on five pages:

- [Compilers, sccache and SDK tools](upstream-patches-toolchain.md): GCC, LLVM, sccache, Vulkan SDK,
  slang, TVM, Flutter engine and small host tools.
- [GStreamer and cerbero](upstream-patches-gstreamer.md): GStreamer, gst-plugins-rs, cerbero, meson.
- [Camera, codec and GPU stack](upstream-patches-media.md): libcamera, libyuv, FFmpeg, libvpl,
  vvdec, DeepStream, Mesa, Flet.
- [ML libraries](upstream-patches-ml.md): OpenCV, HailoRT, Arm NN, LiteRT, torch, IREE.
- [ONNX Runtime, GenAI and MIGraphX](upstream-patches-onnxruntime.md): ONNX Runtime and its plugin EPs,
  GenAI, llguidance, MIGraphX.

## How to read the register

The records and the tables follow [one schema](patch-register.md). It holds class and status. It
names the pin that retires a change and the next step. A record keeps its old inventory number.
Build scripts cite it. The pins are in `linux/scripts/01-core/versions.env`.

## What to send first

Each is small and open upstream:

1. ONNX Runtime 27 and 100; the AMD GPU EP's 104 and 105 as issues with the patch.
2. GenAI 3 and llguidance 111.
3. GCC 1: reply on its `gcc-patches@` thread.
4. GStreamer 5, 22 and 52, and cerbero 17 and 57.
5. libcamera 4 and Arm NN 75.
6. sccache 32; upstream merged 30 and 31, which leave at the next sccache pin.
7. pthreadpool and XNNPACK 37, slang-rhi 40, LLVM 28 and DeepStream 90.

Before filing, run [the checklist](patch-register.md#before-filing-anything). Upstream fixed
entries 2, 10, 11 and 12 before we looked.

## Entries cited from code

Build scripts cite these numbers; the detail is on the project pages.

### 4. libcamera: apps_lib uses libtiff but does not depend on it

[Detail](upstream-patches-media.md#4-libcamera-apps_lib-uses-libtiff-but-does-not-depend-on-it).

### 13. LiteRT: the pip build script hardcodes what a cross build must override

[Detail](upstream-patches-ml.md#13-litert-the-pip-build-script-hardcodes-what-a-cross-build-must-override).

### 17. cerbero: glib does not declare its libiconv dependency on Android

[Detail](upstream-patches-gstreamer.md#17-cerbero-glib-does-not-declare-its-libiconv-dependency-on-android).

### 22. gst-devtools: the SSIM validate plugin fails init outside gst-validate

[Detail](upstream-patches-gstreamer.md#22-gst-devtools-the-ssim-validate-plugin-fails-init-outside-gst-validate).

## Regenerating a patch against a newer upstream

Patches are not generated automatically. After a bump, rebuild the component: `apply-patch.sh`
prints `APPLIED`, `SKIP` or `ERROR` for every patch and fails loudly when one stops applying. Then
diff the patched tree against a fresh clone at the new pin.
