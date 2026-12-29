# Linux upstream register: every local change to upstream code

Every place the Linux chain changes, works around or pins away from upstream code, with its upstream
status and the next step. Use it to pick what to send upstream, and to see what a version bump retires.

The Windows chain has its own [register](upstream-windows-patches.md), with its submissions under
`windows/upstream/`. A change both chains carry is graded once: the MIGraphX zero-pad fix on the
Windows page, the sccache build on [its own page](../shared/upstream/sccache/README.md), and the
rest here.

Records and evidence are on six pages:

- [Compilers, sccache and SDK tools](upstream-patches-toolchain.md): GCC, LLVM, sccache, Vulkan SDK,
  slang, TVM, Flutter engine and small host tools.
- [GStreamer and cerbero](upstream-patches-gstreamer.md): GStreamer, gst-plugins-rs, cerbero, meson.
- [Camera, codec and GPU stack](upstream-patches-media.md): libcamera, libyuv, FFmpeg, libvpl,
  vvdec, DeepStream, Mesa, Flet.
- [ML libraries](upstream-patches-ml.md): OpenCV, HailoRT, Arm NN, LiteRT, torch, IREE.
- [ML evidence](upstream-patches-ml-evidence.md): OpenCV, LiteRT, Hailo.
- [ONNX Runtime, GenAI and MIGraphX](upstream-patches-onnxruntime.md): ONNX Runtime and its plugin EPs,
  GenAI, llguidance, MIGraphX.

## How to read the register

The records and the tables follow [one schema](patch-register.md). It holds class and status. It
names the pin that retires a change and the next step. A record keeps its old inventory number.
Build scripts cite it. The pins are in `linux/scripts/01-core/versions.env`.

## What to send first

Each is small and open upstream:

1. cerbero 57: the [patch](../linux/upstream/cerbero-spandsp-mirror/0001-cerbero-spandsp-mirror.patch) is ready.
2. GStreamer 5, 22, 52, 146 and 147.
3. libcamera 4.
4. GCC 1: reply on its `gcc-patches@` thread.
5. LLVM 163: [llvm#257028](https://github.com/llvm/llvm-project/pull/257028) is a draft; the owner writes its description.
6. sccache 33: coordinate one lost-S3-write issue with Windows WH11.

Before filing, run [the checklist](patch-register.md#before-filing-anything). Upstream fixed
entries 2, 10, 11 and 12 before we looked.

## Entries cited from code

Build scripts cite these numbers; the detail is on the project pages.

### 13. LiteRT: the pip build script hardcodes what a cross build must override

[Detail](upstream-patches-ml-evidence.md#13).

### 22. gst-devtools: the SSIM validate plugin fails init outside gst-validate

[Detail](upstream-patches-gstreamer.md#22-gst-devtools-the-ssim-validate-plugin-fails-init-outside-gst-validate).

## Regenerating a patch against a newer upstream

Patches are not generated automatically. After a bump, rebuild the component: `apply-patch.sh`
prints `APPLIED`, `SKIP` or `ERROR` for every patch and fails loudly when one stops applying. Then
diff the patched tree against a fresh clone at the new pin.
