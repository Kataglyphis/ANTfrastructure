<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: camera, codecs, DeepStream, Mesa and Flet

Why each camera, codec, DeepStream, Mesa and Flet row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready. OpenCV,
HailoRT, Arm NN, LiteRT, PyTorch and IREE are on [the ML libraries page](upstream-patches-ml.md).

## Register

<!-- generated:patch-register.linux-media:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [4](#4-libcamera-apps_lib-uses-libtiff-but-does-not-depend-on-it) | libcamera/libcamera | apps_lib declares its libtiff dependency | `linux/scripts/patches/libcamera/001-apps-add-libtiff-dependency.patch`, `linux/scripts/03-media/build/libcamera/build-libcamera.sh::001-apps-add-libtiff-dependency.patch` | required | a static apps_lib consumer fails to link on TIFF symbols | not-filed; master still lacks it | LIBCAMERA_VERSION at the first release listing libtiff in apps_lib | send the patch to the libcamera list |
| [16](#16-libyuv-the-rvv-rows-are-clang-gated-fixed-upstream) | libyuv/libyuv | libyuv's RVV rows build with GCC, not only clang | `linux/scripts/patches/libyuv/001-rvv-build-with-gcc.patch`, `linux/scripts/03-media/build/libcamera/build-libcamera.sh::patch_libyuv_rvv_sources` | required | a GCC riscv64 build references RVV rows that compiled to nothing | fixed-upstream; libcamera's libyuv.wrap still pins the old revision | LIBCAMERA_VERSION once its libyuv.wrap passes the fix | ask libcamera to bump the wrap |
| [59](#59-and-60-libcamera-warning-waivers) | libcamera/libcamera | native GCC 16 build waives array-bounds errors | `linux/scripts/03-media/build/libcamera/build-libcamera.sh::-Wno-error=array-bounds` | workaround | the native build fails on a likely false array-bounds warning | not-filed; owner unproven: libcamera or GCC | n/a: no owner until the diagnostic is captured | capture the diagnostic; report to GCC if it reproduces |
| [60](#59-and-60-libcamera-warning-waivers) | libcamera/libcamera | cross build turns werror off | `linux/scripts/03-media/build/libcamera/build-libcamera.sh::-Dwerror=false` | workaround | the cross build fails on warnings nobody has captured | not-filed; warnings not captured | n/a: no owner until the warnings are captured | log the cross build without the waiver |
| [61](#61-to-63-ffmpeg) | FFmpeg/FFmpeg | configure gets -U__USE_TIME_BITS64 | `linux/scripts/03-media/build/ffmpeg/build-ffmpeg.sh::-U__USE_TIME_BITS64` | workaround | likely nothing: glibc sets the macro again | wont-file; likely dead code | n/a: our own dead flag; delete once proven | prove it dead, then delete it |
| [62](#61-to-63-ffmpeg) | FFmpeg/FFmpeg | riscv64 links with -z notext | `linux/scripts/03-media/build/ffmpeg/build-ffmpeg.sh::-Wl,-z,notext` | workaround | riscv64 shared libraries fail to link on text relocations | not-filed; no text relocation visible upstream | n/a: the cause is unproven | capture the link error without -z,notext |
| [63](#61-to-63-ffmpeg) | FFmpeg/FFmpeg | ORT and TensorFlow paths passed through --extra-* | `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::ffmpeg_probe_libonnxruntime` | workaround | configure's bare require misses the chain's ONNX Runtime and TensorFlow | filed; [https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/26495](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/26495) open; someone else's PR, ORT part only | FFMPEG_VERSION at the first release with PR 26495 | test or comment on PR 26495 |
| [64](#64-libvpl-cxx_lib-is-never-set) | intel/libvpl | CXX_LIB set to -lstdc++ for vpl.pc | `linux/scripts/03-media/build/ffmpeg/build-libvpl.sh::-DCXX_LIB=-lstdc++` | workaround | a static link through vpl.pc misses -lstdc++ | filed; [intel/libvpl#200](https://github.com/intel/libvpl/issues/200) draft, [intel/libvpl#197](https://github.com/intel/libvpl/issues/197) open | LIBVPL_VERSION at the release that sets CXX_LIB | mark it ready |
| [83](#83-vvdec) | fraunhoferhhi/vvdec | warning waivers and --allow-shlib-undefined | `linux/scripts/03-media/build/gstreamer/common/install-vvdec.sh::-Wno-error=maybe-uninitialized`, `linux/scripts/03-media/build/gstreamer/common/install-vvdec.sh::--allow-shlib-undefined` | workaround | the riscv64 GCC 16 build stops on warnings and an undefined shared symbol | not-filed; unexplained | n/a: the cause is unproven | capture a riscv64 GCC 16 log; try -DVVDEC_ENABLE_WERROR=OFF |
| [90](#90-to-94-deepstream) | NVIDIA/DeepStream | dsexample_lib's literal gcc becomes $(CC) | `linux/scripts/05-frameworks/deepstream.sh::ds_patch_literal_compiler` | required | a cross build archives an x86-64 object | not-filed; main and develop still have it | DEEPSTREAM_VERSION at a release using $(CC) there | draft PR |
| [91](#90-to-94-deepstream) | NVIDIA/DeepStream | GCC 16 compat header force-included; typedef waiver | `linux/scripts/05-frameworks/deepstream.sh::gcc16-compat.h`, `linux/scripts/05-frameworks/deepstream.sh::-Wno-error=non-c-typedef-for-linkage` | workaround | sources missing <cstdint> and <algorithm> fail under GCC 16 | not-filed; affected files unknown | DEEPSTREAM_VERSION at a release that includes its headers | build without the force-include to list the files |
| [92](#90-to-94-deepstream) | NVIDIA/DeepStream | helper libraries moved out of gst-plugins/ | `linux/scripts/05-frameworks/deepstream.sh::ds_fix_layout` | workaround | the registry scan unloads a helper and crashes the next plugin | not-filed | DEEPSTREAM_VERSION at a release installing helpers outside gst-plugins | file a bug issue |
| [93](#90-to-94-deepstream) | NVIDIA/DeepStream | NVCC_CFLAGS gives nvvideotestsrc the GStreamer includes | `linux/scripts/05-frameworks/deepstream.sh::NVCC_CFLAGS` | workaround | gst-nvvideotestsrc misses GStreamer headers outside /usr/include | not-filed | DEEPSTREAM_VERSION at a release using pkg-config there | PR with a pkg-config call |
| [94](#90-to-94-deepstream) | NVIDIA/DeepStream | the new nvstreammux is selected | `linux/Dockerfile.package::USE_NEW_NVSTREAMMUX` | workaround | the legacy mux reads unmapped buffer data, NULL from GStreamer 1.28 | not-filed | DEEPSTREAM_VERSION at a release fixing the legacy mux | issue with the two-line swap |
| [95](#95-mesa-lavapipes-bvh-sort-needs-8-lane-subgroups) | mesa/mesa | llvmpipe vector width forced to 256 bits | `linux/Dockerfile.package::LP_NATIVE_VECTOR_WIDTH=256` | workaround | lavapipe's BVH sort breaks with 4-lane llvmpipe on arm64 and riscv64 | fixed-upstream; [https://gitlab.freedesktop.org/mesa/mesa/-/commit/ebcfbe60](https://gitlab.freedesktop.org/mesa/mesa/-/commit/ebcfbe60) merged; in Mesa 26.3 | n/a: the image takes Ubuntu's Mesa, not a pin of ours | drop when Ubuntu ships Mesa 26.3 |
| [96](#96-to-98-flet-and-python-build-standalone) | flet-dev/serious-python | Flet download tasks run only when outputs are missing | `linux/scripts/06-packaging/flet-build-toolchain.py::downloadDistArchive_` | policy | an offline build tries to revalidate its archives online | wont-file; the ETag check is intended | n/a: offline policy, never retires | keep local |
| [97](#96-to-98-flet-and-python-build-standalone) | flet-dev/flet | Flet's tool pins replaced; pub get runs offline | `linux/scripts/06-packaging/flet-build-shim.py::offline_first_run` | policy | Flet fetches its own Flutter and JDK and resolves packages online | wont-file | n/a: offline policy, never retires | keep local; an offline flag is an optional request |
| [98](#96-to-98-flet-and-python-build-standalone) | astral-sh/python-build-standalone | Tcl and Tk build-host run paths scrubbed | `linux/scripts/06-packaging/python-app-bundle.sh::python-relocate.py" scrub`, `linux/scripts/06-packaging/python-relocate.py::def scrub` | workaround | Tcl and Tk search the build host's /tools/deps/lib first | filed; [astral-sh/python-build-standalone#805](https://github.com/astral-sh/python-build-standalone/issues/805) open | n/a: uv picks the standalone build; drop when #805 ships | watch #805 |

<!-- generated:patch-register.linux-media:end -->

## 4. libcamera: `apps_lib` uses libtiff but does not depend on it

`linux/scripts/patches/libcamera/001-apps-add-libtiff-dependency.patch`, applied by
`03-media/build/libcamera/build-libcamera.sh`.

One line in `src/apps/common/meson.build` adds `libtiff` to the `dependencies` of the `apps_lib`
static library. Upstream compiles `dng_writer.cpp` into `apps_lib` whenever libtiff is found, but
never declares the dependency, so a consumer of the static library fails to link. The defect does not
depend on the architecture. It is masked wherever the linker pulls libtiff in for another reason.

```
apps: add libtiff to apps_lib dependencies

apps_lib compiles dng_writer.cpp whenever libtiff is found, but does not list
libtiff in its dependencies. Linking against the static library then fails on
the TIFF* symbols. It only builds where the linker happens to pull libtiff in
for some other reason.
```

libcamera reviews on its mailing list. Checked upstream: `apps_lib` still lists neither libtiff nor
libevent in `dependencies`, and nothing competes on patchwork
([`meson.build:18`](https://git.libcamera.org/libcamera/libcamera.git/tree/src/apps/common/meson.build?id=8b48f90#n18)).

## 16. libyuv: the RVV rows are clang-gated (fixed upstream)

`linux/scripts/patches/libyuv/001-rvv-build-with-gcc.patch`, applied by `build-libcamera.sh` to the
libyuv revision that libcamera's `subprojects/libyuv.wrap` pins. `row.h` enables all `HAS_*_RVV` entry
points for any RVV compiler, while `row_rvv.cc` and `scale_rvv.cc` also required `defined(__clang__)`.
A GCC build therefore referenced rows that compiled to nothing. Upstream dropped the clang gate; our
patch is that change, backported ([analysis](riscv64-rva23-baseline.md#libyuv-rvv)).

The action is a wrap bump in libcamera, not a libyuv PR. Find the commit that removed the gate, and ask
libcamera to move `subprojects/libyuv.wrap` past it:

```sh
git clone https://chromium.googlesource.com/libyuv/libyuv
git -C libyuv log --oneline 500f4565..HEAD -- source/row_rvv.cc
```

When libcamera moves it, delete our patch and the `patch_libyuv_rvv_sources` call. Keep
`verify_libyuv_rvv_rows`, which proves the rows exist wherever they come from.

## 59 and 60. libcamera warning waivers

`build-libcamera.sh` sets `-Wno-error=array-bounds` on the native GCC 16 build (59), a likely false
positive on the shared `std::mutex` teardown and logger path, and `-Dwerror=false` on the cross build
(60), which is wider. Capture both diagnostics. If 59 reproduces standalone, it is a GCC report.

Checked upstream: without a captured diagnostic and a minimal repro, neither libcamera nor GCC is the
proven owner of 59. The cross warnings behind 60 are not captured; log the cross build without the
waiver first ([`build-libcamera.sh`](../linux/scripts/03-media/build/libcamera/build-libcamera.sh)).

## 61 to 63. FFmpeg

- 61. `build-ffmpeg.sh` passes `-U__USE_TIME_BITS64`, with a comment about Clang. FFmpeg now builds
  with GCC, and glibc's `features-time64.h` sets the macro again after the command line. Prove it is
  dead, then delete it.
- 62. riscv64 links with `-Wl,-z,notext`: FFmpeg's RVV assembly uses absolute relocations, which need
  text relocations in a shared library. Checked upstream: the RVV assembly addresses with `lla` and puts
  absolute tables in `.data.rel.ro`, so no text relocation shows. Capture the real link error without
  `-z,notext` ([`asm.S:73`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/libavutil/riscv/asm.S#L73),
  [`h264dsp_rvv.S:165`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/libavcodec/riscv/h264dsp_rvv.S#L165)).
- 63. `configure` requires `libonnxruntime` and `libtensorflow` with a bare `require`, not
  `require_pkg_config`. `ffmpeg-dnn-backends.sh` passes the paths through `--extra-*`. FFmpeg PR
  [#26495](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/26495) moves libonnxruntime to pkg-config and is
  open: test or comment there instead of a PR of our own.

## 64. libvpl: `CXX_LIB` is never set

`CMakeLists.txt` writes `CXX_LIB` into `vpl.pc` but never sets it, so a static link misses
`-lstdc++`. `build-libvpl.sh` passes `-DCXX_LIB=-lstdc++`. intel/libvpl#197 reports it with the same
workaround. The draft [libvpl#200](https://github.com/intel/libvpl/pull/200) fixes it
([libvpl#197](https://github.com/intel/libvpl/issues/197)).

## 83. vvdec

`install-vvdec.sh` sets `-Wno-error=unused-but-set-variable` and `-Wno-error=maybe-uninitialized`,
seen under GCC 16 with RVV on, and `-Wl,--allow-shlib-undefined`, which is unexplained. Capture both.
Checked upstream: vvdec defaults to `-Werror` and no issue covers GCC 16 or RVV. Locally
`-DVVDEC_ENABLE_WERROR=OFF` would suffice
([vvdec `CMakeLists.txt:251`](https://github.com/fraunhoferhhi/vvdec/blob/2122006afa/CMakeLists.txt#L251)).

## 90 to 94. DeepStream

`05-frameworks/deepstream.sh` builds the open sources of the pinned DeepStream. Their upstream is
[NVIDIA/DeepStream](https://github.com/NVIDIA/DeepStream), not deepstream_reference_apps:

- 90. It replaces the literal `gcc` in `dsexample_lib/Makefile` with `$(CC)`. `main` and `develop`
  still have it, and no issue is open
  ([`Makefile:17`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-dsexample/dsexample_lib/Makefile#L17)).
- 91. A force-included header and `-Wno-error=non-c-typedef-for-linkage` cover sources that miss
  `<cstdint>` and `<algorithm>` under GCC 16. The force-include is global, so the affected sources are
  unknown: a build without it lists them for an issue.
- 92. Helper libraries move out of `gst-plugins/`, because the registry scan loads and unloads them
  and crashes. Upstream still installs them into `lib/gst-plugins`
  ([`Makefile:48`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-nvdspreprocess/nvdspreprocess_lib/Makefile#L48)).
- 93. `NVCC_CFLAGS` replaces gst-nvvideotestsrc's hard-coded `/usr/include/gstreamer-1.0`. A
  `pkg-config` call is the general fix
  ([`Makefile:52`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-nvvideotestsrc/Makefile#L52)).
- 94. `linux/Dockerfile.package` sets `USE_NEW_NVSTREAMMUX=yes`, because the legacy mux fails on
  GStreamer 1.28 and later. It reads `in_info.data` after `gst_buffer_unmap`, which is NULL from 1.28;
  swapping two lines fixes it
  ([`gstnvstreammux.cpp:804`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-nvmultistream/gstnvstreammux.cpp#L804-L806)).

## 95. Mesa: lavapipe's BVH sort needs 8-lane subgroups

`linux/Dockerfile.package` sets `LP_NATIVE_VECTOR_WIDTH=256`, because lavapipe's BVH radix sort
assumes 8 lanes and llvmpipe has 4 on arm64 and riscv64. Mesa ebcfbe60 deletes that sort; 26.3 carries
it. The image's Mesa is Ubuntu's, so the line goes when Ubuntu ships 26.3. Entry 29 is its side effect.

## 96 to 98. Flet and python-build-standalone

- 96. The Flet template patch adds `onlyIf` to `downloadDistArchive_` and `downloadDartBridge_`,
  because serious_python revalidates its download on every build. Checked upstream: the ETag check is
  on purpose, so republished tarballs arrive, and the download plugin skips it under `--offline`. Ours
  is an offline special case
  ([serious-python#208](https://github.com/flet-dev/serious-python/pull/208),
  [gradle-download-task#33](https://github.com/michel-kraemer/gradle-download-task/issues/33)).
- 97. `flet-build-shim.py` replaces Flet's fixed Flutter, JDK and API pins and forces an offline
  `pub get`: our offline policy.
- 98. `python-app-bundle.sh` scrubs the `/tools/deps/lib` run path from Tcl and Tk.
  astral-sh/python-build-standalone#805 tracks it and is open.
