# Linux upstream inventory: every local change to upstream code

Every place the Linux chain changes, works around or pins away from upstream code, with its upstream
status and the next step. Use it to pick what to send upstream, and to see what a version bump retires.

The Windows chain has its own [register](upstream-windows-patches.md), with its submissions under
`windows/upstream/`. A change both chains carry is graded once: the MIGraphX zero-pad fix on the
Windows page, the sccache build on [its own page](../shared/upstream/sccache/README.md), and the
rest here.

The detail and any ready message are on four pages:

- [Compilers, sccache and SDK tools](upstream-patches-toolchain.md): GCC, LLVM, sccache, Vulkan SDK,
  slang, TVM, Flutter engine and small host tools.
- [GStreamer and cerbero](upstream-patches-gstreamer.md): GStreamer, gst-plugins-rs, cerbero, meson.
- [Camera, vision and ML libraries](upstream-patches-media.md): libcamera, libyuv, FFmpeg, libvpl,
  OpenCV, HailoRT, Arm NN, LiteRT, vvdec, torch, IREE, DeepStream, Mesa, Flet.
- [ONNX Runtime, GenAI and MIGraphX](upstream-patches-onnxruntime.md): ONNX Runtime and its plugin EPs,
  GenAI, llguidance, MIGraphX.

## How to read the inventory

| Grade | Meaning |
| --- | --- |
| A | An upstream defect, and our fix is in upstream's shape. File it. |
| B | An upstream defect, but our change is narrowed to our build, or the cause is uncaptured. |
| C | A local choice: ISA floor, paths, cache or offline policy. Do not file. |
| ✔ | Fixed upstream. Drop our change at the bump that brings the fix. |
| W | Withdrawn: the premise was wrong. Delete our change. |

The Upstream column says `open` when the defect is still on upstream's main branch and nothing
is filed. A number means an issue or pull request exists, and `unchecked` that the sweep could not tell.
The pins are in `linux/scripts/01-core/versions.env`. Re-diff a patch against the branch you
target before filing.

### Verification verdicts

The project pages' Verification tables use these verdicts.

| Verdict | Meaning |
| --- | --- |
| send | Open upstream and not filed: file it. |
| filed | Already filed: add our evidence there. |
| unclear | Unproven: the row names the capture that decides. |
| fixed | Fixed upstream: drop ours at the bump. |
| skip | Intended, our own cause, or too narrow: the row names the local fix. |

## The inventory

| # | Project | Change | Local | Upstream | Grade | Next |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | GCC | `-nostdinc++` for libstdc++ `src/c++23` | `build-gcc.sh` sed | same patch on `gcc-patches@`, no replies | A | reply there with our numbers |
| 28 | LLVM | lldb `SymbolFileCTF` uses zlib without linking it | `llvm-cross.sh` | open | A | draft PR |
| 29 | LLVM | AArch64 isel abort at 256-bit llvmpipe vectors | none, seen in consumers | unchecked | B | capture IR, file |
| 35 | sccache | `-B` compiler resolution | `probe-sccache.sh` avoids it | #1102 open | — | keep the probe |
| 30 | sccache | `-iwithsysroot` as a preprocessor path | hub build, `0001` | PR #3119 open | A | follow #3119 |
| 31 | sccache | no colour flag on plain `.s` | hub build, `0002` | PR #3124 open | A | follow #3124 |
| 32 | sccache | emcc and em++ launcher detection | hub build, `0003` | drafted, not filed | A | file as two PRs |
| 33 | sccache | S3 write failures, stale socket exit 0 | `sccache-s3-level.sh` | open | B | file issues |
| 34 | sccache | emcc nested wrapper deadlocks the jobserver | `sccache-launcher.sh` | open | B | reproduce, file |
| 36 | sccache | module-interface cache buster | `sccache-module-buster.sh` | cause unproven | C | keep |
| 37 | pthreadpool, XNNPACK | `FORCE`d ccache launcher overrides ours | `cmake-cache-linker.sh` | open | A | PR to each |
| 38 | Vulkan SDK | blanket `-Wno-error` compiler shims | `vulkan.sh` | unchecked | B | capture diagnostics |
| 39 | SPIRV-Tools | `-Warray-bounds` false positive in `timer.h` | `vulkan.sh` `SPIRV_WERROR=OFF` | open | B | reduce; GCC or SPIRV-Tools |
| 40 | slang-rhi | Dawn URL block fatal on riscv64 with WGPU off | `vulkan.sh` | open | A | draft PR |
| 41 | VulkanCapsViewer | links a raw `libvulkan.so` path | `vulkan.sh` | open | A | issue or PR |
| 42 | slang | `.slang` modules need an extra target | `vulkan.sh` | #15161 related | B | re-check after the bump |
| 43 | Vulkan SDK | `./vulkansdk` runs apt without `-y` | `vulkan.sh` | intended | C | pass `--skip-deps` |
| 44 | slang | `Invariant` on `Position` post-pass | `slang-compile.sh` | fixed by #15222, unreleased | ✔ | drop after the release |
| 21 | slang | riscv64 pointer size and byte order | retired | fixed by #12305 | ✔ | none |
| 45 | TVM | FindLLVM cross fallback, static pick, `llvm::` locals | `tvm.sh` | open in apache/tvm-tirx | B | PR to tvm-tirx |
| 46 | TVM | `cxxabi.h` shim | `tvm-llvm-compat.sh` | — | C | confirm it fires, or delete |
| 47 | cmakelang | Python 3.15 `re.Scanner` | `cmakelang-py315.py` | open, unmaintained | B | low-value issue |
| 48 | dartdoc | theme ignores `prefers-color-scheme` | `dartdoc-build.sh` | #4069 open | A | draft PR on #4069 |
| 49 | Flutter | hard-coded `ccache ` engine compile prefix | `riscv64-engine-lib.sh` | open | A | issue or PR |
| 50 | Flutter | libunwind symbols exported | `bundle-loader.sh` | #196451 merged, not in stable | ✔ | drop after the stable bump |
| 51 | sudo-rs | `--preserve-env` mishandled | `Dockerfile.toolchain` wrapper | #1299 open | B | re-test, then file |
| 5 | GStreamer | lame probe ignores the library | `002` | open | A | draft MR |
| 8, 9 | gst-plugins-rs | cargo wrapper `RUSTFLAGS` and target | `003`, `004` | upstream works | W | fix `cross-meson.sh`, delete |
| 10 | GStreamer | OpenCV 5 header moves | `005a`, `005b` | !12338, not in 1.29.2 | ✔ | drop after 1.29.3 |
| 11 | GStreamer | OpenCV 5 cascade elements removed | `005c` | !12338 keeps them | ✔ | drop after 1.29.3 |
| 12 | gst-libav | codec IDs FFmpeg 8 removed | `006` | !12217, not in 1.29.2 | ✔ | drop after 1.29.3 |
| 22 | gst-devtools | SSIM plugin fails init outside validate | `007` | open | A | draft MR |
| 52 | GStreamer | TFLite probe skips pkg-config | `build-gstreamer-monorepo.sh` | open | A | draft MR |
| 53 | GStreamer | riscv64 GIR targets built first | `build-gstreamer-monorepo.sh` | unchecked | B | diagnose |
| 54 | meson | 1.12 cannot resolve GI's `subproject('glib')` | meson pinned on riscv64 | #16297 in 1.13.0rc3 | B | re-test without the pin |
| 55 | gst-plugins-rs | csound-sys `i8` arrays on unsigned char | crate sed | fixed in csound-sys 0.2.0 | B | ask for the csound bump |
| 56 | rust-skia | clang-only `--target` on riscv64 | skia off | unchecked | C | optional issue |
| 15 | cerbero | `m4` build-tool dependency | `001` | — | C | keep |
| 17 | cerbero | glib's libiconv dep on Android | sed `CERB-ICONV` | open | A | draft MR |
| 18 | cerbero | stale soundtouch checksum | re-pin | #587 closed, not in 1.29.2 | ✔ | drop after the bump |
| 19 | cerbero | pkg-config fallback mirror 404 | URL redirect | our wrong path | W | drop the draft |
| 57 | cerbero | spandsp host answers 403 | URL redirect | open | A | MR to the fdo mirror |
| 58 | cerbero | zbar host behind a bot check | URL redirect | open | B | ask for an fdo mirror copy |
| 4 | libcamera | `apps_lib` misses libtiff | `001` | open | A | send the patch |
| 59 | libcamera | native `-Wno-error=array-bounds` | `build-libcamera.sh` | unchecked | B | capture, maybe GCC |
| 60 | libcamera | cross `-Dwerror=false` | `build-libcamera.sh` | unchecked | B | capture |
| 16 | libyuv | RVV rows clang-gated | `001` | fixed in libyuv, wrap still old | ✔ | ask libcamera to bump the wrap |
| 61 | FFmpeg | `-U__USE_TIME_BITS64` | `build-ffmpeg.sh` | likely dead code | C | verify, drop |
| 62 | FFmpeg | riscv64 RVV needs `-z notext` | `build-ffmpeg.sh` | unchecked | B | capture, report |
| 63 | FFmpeg | bare `require` for ORT and TensorFlow | `ffmpeg-dnn-backends.sh` | open | B | optional patch |
| 64 | libvpl | `CXX_LIB` never set | `build-libvpl.sh` | #197 open | A | add a repro or PR |
| 20 | OpenCV | `<complex.h>` in `hal_internal.cpp` | shim | fixed in 5.1.0 | ✔ | keep the shim for C code |
| 65 | OpenCV | dnn downloads ORT despite `OFF` | `opencv-ort.sh` | #31339 merged, not in 5.1.0 | ✔ | drop after 5.2.0 |
| 66 | OpenCV | DML header enables DML on Linux | `opencv-ort.sh` | open | A | PR gating on WIN32 |
| 67 | OpenCV | vendored libpng RVV probe fails | external libpng | unchecked | B | capture, file |
| 68 | OpenCV | duplicate symbols | `--allow-multiple-definition` | unchecked | B | capture |
| 69 | OpenCV | harfbuzz `.pc` private requires | sed | — | C | keep |
| 70 | OpenCV | Android `samples/` needs a stub | `android/build-android.sh` | open | B | `-DBUILD_ANDROID_EXAMPLES=OFF`; issue |
| 71 | OpenCV | NDK clang rejects RVV lambda captures | RVV HAL off | unchecked | B | issue with a repro |
| 72 | HailoRT | pyhailort forced LTO | sed | open | B | keep; suggest `check_ipo_supported` |
| 73 | HailoRT | `requires-python <3.14` | sed | open | B | ask for 3.14 and 3.15 |
| 74 | HailoRT, TAPPAS | externals, launcher, pybind11, libdir | build scripts | unchecked | C | optional forum posts |
| 75 | Arm NN | unquoted `source_group` name | `001` | open | A | send on Gerrit |
| 76 | Arm NN, ACL | `-Wno-array-bounds`, `Werror=0` | build scripts | unchecked | B | capture |
| 13 | LiteRT | pip script assumes in-tree TensorFlow | `001` | open | B | file the issue |
| 77 | LiteRT | C API expects `tensorflow/lite` | symlink | open | B | fold into 13 |
| 78 | LiteRT | Samsung vendor code | stubbed | gated in v2.5.0 | ✔ | use the switch after v2.5.0 |
| 79 | LiteRT | vendor SDK downloads have no hash | branched off | open | B | issue; re-derive at v2.5.0 |
| 80 | LiteRT | sentencepiece v0.2.0 lacks `<cstdint>` | examples pruned | open | A | PR bumping sentencepiece |
| 81 | LiteRT | pywrap module named after TensorFlow | wheel rename | open | B | low-odds issue |
| 82 | LiteRT | C API copy, policy minimum, clang waiver | build scripts | unchecked | B | capture |
| 83 | vvdec | `-Wno-error`s, `--allow-shlib-undefined` | `install-vvdec.sh` | unchecked | B | capture |
| 14 | torchvision | build against a staged torch | `001` | — | B | feature issue, not the diff |
| 84 | PyTorch | cross wheel drops `torch/_C` | `torch-build-lib.sh` | unchecked | B | reproduce, file |
| 85 | PyTorch | `setup.py` drops `CMAKE_ARGS` | toolchain file | unchecked | B | low issue |
| 86 | IREE | abi3 forced on 3.12 and up | sed | open | A | PR honouring the option |
| 87 | IREE | libbacktrace target order | configure twice | unchecked | B | reproduce |
| 88 | IREE | bare `python3` genrules | none on Linux | open | A | post the draft |
| 89 | CMake | cross FindPython empties `Python_SOABI` | `SKBUILD_SOABI` | intended | C | pass `-DPython_SOABI` |
| 90 | DeepStream | literal `gcc` in a sample Makefile | sed | open in 9.2.0 | A | draft PR |
| 91 | DeepStream | GCC 16 missing includes | force-include, waiver | unchecked | B | issue listing files |
| 92 | DeepStream | helper `.so`s in the plugin dir | moved | unchecked | B | issue |
| 93 | DeepStream | hard-coded GStreamer include | `NVCC_CFLAGS` | unchecked | B | low issue |
| 94 | DeepStream | legacy mux fails on GStreamer 1.28 | new mux env | unchecked | B | issue |
| 95 | Mesa | lavapipe BVH sort needs 8 lanes | `LP_NATIVE_VECTOR_WIDTH` | fixed in 26.3 | ✔ | drop when Ubuntu ships 26.3 |
| 96 | Flet | serious_python revalidates its archive | template patch | open | B | issue |
| 97 | Flet | fixed tool pins, no offline flag | build shim | — | C | optional request |
| 98 | python-build-standalone | Tcl/Tk build RPATH | scrub | #805 open | ✔ | drop when fixed |
| 99 | ONNX Runtime | empty RUNPATH entries | `normalize-ort-run-paths.sh` | ours | C | find it in our flags |
| 7 | ONNX Runtime | Android Gradle Plugin 8 | `001` | open | B | PR, AGP version theirs |
| 100 | ONNX Runtime | CUDA header misses `<cstdint>` | `002` | open in v1.32.0 | A | draft PR |
| 26 | ONNX Runtime | separated `--std c++20` | `003` | open | B | sccache's nvcc table |
| 27 | ONNX Runtime | MatMulNBits shared prepack guard | `004` | open in v1.32.0 | A | draft PR |
| 101 | ONNX Runtime | vendored sqlite fails GCC 16 `-Werror` | telemetry off | unchecked | B | capture; telemetry stays off |
| 102 | Dawn | `-Wno-error=invalid-constexpr` | `common.sh` | unchecked | B | capture, Dawn bug |
| 103 | ONNX Runtime | no installed CMake package | written by hand | ours | C | fix our staging |
| 104 | ORT AMD GPU EP | `OrtNodeComputeInfo` cleanup slices | build `001` | open | A | issue, patch attached |
| 105 | ORT AMD GPU EP | kernel registry leak and race | build `002` | open | A | issue, patch attached |
| 106 | ORT AMD GPU EP | HIP platform define not passed | `CXXFLAGS` | unchecked | B | verify |
| 107 | ORT AMD GPU EP | FetchContent without hashes | seeded deps | open | B | issue or PR |
| 108 | ORT QNN EP | `build.py` imports a missing helper | `python -S` | open | A | issue or PR |
| 109 | ORT QNN EP | `ort_core` pinned by SHA1 | sed to SHA256 | open | B | issue |
| 3 | GenAI | riscv64 target platform | `001` | open | A | draft PR |
| 110 | GenAI | `PYBIND11_MODULE` and free threading | none, `gil` twin | open | B | post the issue draft |
| 111 | llguidance | `Cargo.lock` security bumps | `0001` | open | A | lock PR, then GenAI re-pin |
| 112 | MIGraphX | explicit zero pad before MaxPool | `001` | #5537 merged, not in rocm-10.2 | ✔ | drop after the ROCm bump |
| 113 | MIGraphX | discovery ignores the pinned Python | `002` | — | C | keep |

Entries 2, 6, 23, 24 and 25 are retired with their patches; the detail pages keep their history.

## What to send first

Each is small and open upstream:

1. ONNX Runtime 27 and 100; the AMD GPU EP's 104 and 105 as issues with the patch.
2. GenAI 3 and llguidance 111.
3. GCC 1: reply on its `gcc-patches@` thread.
4. GStreamer 5, 22 and 52, and cerbero 17 and 57.
5. libcamera 4 and Arm NN 75.
6. sccache 32, beside the open 30 and 31.
7. pthreadpool and XNNPACK 37, slang-rhi 40, LLVM 28 and DeepStream 90.

Before filing, search upstream for competing work: entries 2, 10, 11 and 12 were fixed before we
looked. Accounts: GCC bugzilla and `gcc-patches@`, GitHub, `gitlab.freedesktop.org` for GStreamer
and cerbero, the libcamera mailing list, and Arm's Gerrit.

## Entries cited from code

Build scripts cite these numbers; the detail is on the project pages.

### 4. libcamera: apps_lib uses libtiff but does not depend on it

[Detail](upstream-patches-media.md#4-libcamera-apps_lib-uses-libtiff-but-does-not-depend-on-it).

### 13. LiteRT: the pip build script hardcodes what a cross build must override

[Detail](upstream-patches-media.md#13-litert-the-pip-build-script-hardcodes-what-a-cross-build-must-override).

### 17. cerbero: glib does not declare its libiconv dependency on Android

[Detail](upstream-patches-gstreamer.md#17-cerbero-glib-does-not-declare-its-libiconv-dependency-on-android).

### 22. gst-devtools: the SSIM validate plugin fails init outside gst-validate

[Detail](upstream-patches-gstreamer.md#22-gst-devtools-the-ssim-validate-plugin-fails-init-outside-gst-validate).

## Regenerating a patch against a newer upstream

Patches are not generated automatically. After a bump, rebuild the component: `apply-patch.sh`
prints `APPLIED`, `SKIP` or `ERROR` for every patch and fails loudly when one stops applying. Then
diff the patched tree against a fresh clone at the new pin.
