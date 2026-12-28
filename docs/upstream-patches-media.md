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
| [16](#16-libyuv-the-rvv-rows-are-clang-gated-fixed-upstream) | libyuv/libyuv | libyuv's RVV rows build with GCC, not only clang | `linux/scripts/patches/libyuv/001-rvv-build-with-gcc.patch`, `linux/scripts/03-media/build/libcamera/build-libcamera.sh::patch_libyuv_rvv_sources` | required | a GCC riscv64 build references RVV rows that compiled to nothing | fixed-upstream; [https://chromium-review.googlesource.com/c/libyuv/libyuv/+/7241606](https://chromium-review.googlesource.com/c/libyuv/libyuv/+/7241606) merged; Gerrit 7241606 has the same RVV gate removal; libcamera's libyuv.wrap still pins an older revision | LIBCAMERA_VERSION once its libyuv.wrap contains Gerrit 7241606 or equivalent RVV gate removal | ask libcamera to bump the wrap past Gerrit 7241606; drop only after a clean riscv64 libcamera/libyuv build and RVV-row artifact A/B |
| [63](#61-to-63-ffmpeg) | FFmpeg/FFmpeg | ORT configure paths passed through --extra-* | `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::ffmpeg_probe_libonnxruntime` | workaround | configure's bare require misses the chain's ONNX Runtime | filed; [https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/26495](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/26495) open; someone else's PR covers the ORT configure path only; TensorFlow paths, link ordering and SDK caching are split to 156, 165 and 166 | FFMPEG_VERSION at the first release with PR 26495 | test or comment on PR 26495; keep 156, 165 and 166 independent of its retirement |
| [156](#156) | FFmpeg/FFmpeg | TensorFlow configure paths passed through --extra-* | `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::ffmpeg_probe_libtensorflow`, `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::FFmpeg's bare require never sees the .pc` | workaround | FFmpeg's bare require misses the TensorFlow .pc include and library paths | not-filed; FFMPEG_ENABLE_TF=0 and no TensorFlow-enabled current repro exists; PR 26495 covers ORT only | n/a: no current-pin failure captured | enable only with a verified SDK, capture configure with and without the paths, then file a focused FFmpeg issue if it fails |
| [165](#165) | FFmpeg/FFmpeg | chain ORT -L ordered first and link findings checked | `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::ffmpeg_ort_ldflags_first`, `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::ffmpeg_ort_link_findings` | policy | the checks prevent a host or static ORT from silently satisfying the link | wont-file; local one-ORT chain provenance policy; independent of PR 26495 | n/a: local chain provenance policy | keep local; A/B link ordering and findings before narrowing |
| [166](#166) | tensorflow/tensorflow | TensorFlow C SDK cached, stamped and laid out locally | `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::ensure_tensorflow_c_sdk`, `linux/scripts/03-media/build/ffmpeg/ffmpeg-dnn-backends.sh::_ffmpeg_install_tensorflow_archive` | policy | an interrupted or unverified SDK cache must not silently enable the optional backend | wont-file; FFMPEG_ENABLE_TF=0; a canonical hash exists, but the script retains an unverified download fallback when the variable is unset | n/a: local cache and supply-chain policy | keep local with FFMPEG_ENABLE_TF=0; fail closed on the unset-hash fallback before enablement, then verify the current pinned artifact/layout and interrupted-cache retry with clean effective-pin build + artifact + runtime A/B |
| [64](#64-libvpl-cxx_lib-is-never-set) | intel/libvpl | CXX_LIB set to -lstdc++ for vpl.pc | `linux/scripts/03-media/build/ffmpeg/build-libvpl.sh::-DCXX_LIB=-lstdc++` | workaround | a static link through vpl.pc misses -lstdc++ | filed; [intel/libvpl#200](https://github.com/intel/libvpl/issues/200) open, [intel/libvpl#197](https://github.com/intel/libvpl/issues/197) open | LIBVPL_VERSION at the release that sets CXX_LIB | address review feedback |
| [83](#83-vvdec) | fraunhoferhhi/vvdec | GCC maybe-uninitialized diagnostic waived for vvdec | `linux/scripts/03-media/build/gstreamer/common/install-vvdec.sh::-Wno-error=maybe-uninitialized` | workaround | the riscv64 GCC 16 RVV build stops on reported false maybe-uninitialized diagnostics in upstream SIMDe and IntraPredX86.h | filed; [fraunhoferhhi/vvdec#495](https://github.com/fraunhoferhhi/vvdec/issues/495) open; PR495 carries only -Wno-error=maybe-uninitialized; unused-but-set-variable is split to 170 and linker flags remain independent in 161 | VVDEC_VERSION at the first release verified to contain the merged #495 maybe-uninitialized fix; effective-pin A/B required | follow #495; keep this waiver until a containing effective VVDEC_VERSION, then drop only it after clean effective-pin riscv64 build + artifact + decode-runtime A/B; keep 170 and 161 independent |
| [170](#170) | fraunhoferhhi/vvdec | GCC unused-but-set-variable diagnostic waived for vvdec | `linux/scripts/03-media/build/gstreamer/common/install-vvdec.sh::-Wno-error=unused-but-set-variable` | policy | the waiver can hide genuine unused-value defects, while no effective-pin breakage without it is captured | wont-file; local precautionary warning policy, not an asserted upstream defect; PR495 does not carry this flag; independent of 83 and 161 | n/a: local precautionary warning policy; effective-pin A/B required before removal | keep local; run clean effective-pin build + artifact + decode-runtime A/B with only this waiver removed; drop it only if green, otherwise capture the diagnostic and reclassify/file only for a reproduced upstream false positive; keep 83 and 161 independent |
| [161](#161) | fraunhoferhhi/vvdec | undefined shared-library symbols allowed at link | `linux/scripts/03-media/build/gstreamer/common/install-vvdec.sh::CMAKE_EXE_LINKER_FLAGS`, `linux/scripts/03-media/build/gstreamer/common/install-vvdec.sh::CMAKE_SHARED_LINKER_FLAGS` | workaround | the reason is unproven and the flag can hide unresolved dependencies | not-filed; a local note claims upstream main linked on riscv64 without either flag, but no proving receipt or current-pin A/B exists; VVDEC_LIBRARY_ONLY is absent; PR64 is x86 SIMD-only | n/a: the cause is unproven | keep both flags until clean effective-pin riscv64 build + artifact + runtime A/B without them passes; otherwise capture the owning unresolved dependency and file; PR64 is not a carrying ref |
| [90](#90-to-94-deepstream) | NVIDIA/DeepStream | dsexample_lib's literal gcc becomes $(CC) | `linux/scripts/05-frameworks/deepstream.sh::ds_patch_literal_compiler` | required | a cross build archives an x86-64 object | filed; [NVIDIA/DeepStream#172](https://github.com/NVIDIA/DeepStream/issues/172) open; PRs are for collaborators only; the fix branch is on our fork | DEEPSTREAM_VERSION at a release using $(CC) there | wait for a maintainer |
| [91](#90-to-94-deepstream) | NVIDIA/DeepStream | GCC 16 compat header created and force-included | `linux/scripts/05-frameworks/deepstream.sh::gcc16-compat.h`, `linux/scripts/05-frameworks/deepstream.sh::NVCC_PREPEND_FLAGS` | workaround | sources missing <cstdint> and <algorithm> fail under GCC 16 | filed; [NVIDIA/DeepStream#174](https://github.com/NVIDIA/DeepStream/issues/174) open; #174 covers these missing headers and the typedef warning; the typedef waiver is split to 162 | DEEPSTREAM_VERSION at a release that includes its headers | wait for #174; drop the force-inclusion only after a clean GCC 16 build without it |
| [162](#162) | NVIDIA/DeepStream | GCC 16 non-C-typedef diagnostic waived | `linux/scripts/05-frameworks/deepstream.sh::-Wno-error=non-c-typedef-for-linkage` | workaround | unnamed typedef structs fail under -Werror=non-c-typedef-for-linkage | filed; [NVIDIA/DeepStream#174](https://github.com/NVIDIA/DeepStream/issues/174) open; #174 explicitly names both the missing headers and this typedef warning; compat headers remain in 91 | DEEPSTREAM_VERSION at the first release with the #174 fix; current-pin A/B required | wait for #174; drop the waiver only after a clean GCC 16 build without it |
| [92](#90-to-94-deepstream) | NVIDIA/DeepStream | libpostprocess_impl.so moved out of gst-plugins/ into lib/ | `linux/scripts/05-frameworks/deepstream.sh::ds_fix_layout` | workaround | registry-scan dlclose of libpostprocess_impl.so can leave its static quark dangling and crash the next plugin | fixed-upstream; [NVIDIA/DeepStream#117](https://github.com/NVIDIA/DeepStream/issues/117) merged; PR117 alone carries this narrow install-layout fix and README path updates; the full raw diff remains limited; residual descriptor-selected moves and config-path effects are split to 169 | DEEPSTREAM_VERSION at the first release whose effective source and runtime pins contain the #117 libpostprocess_impl.so fix; effective-pin A/B required | keep local; at containing effective source and runtime pins, drop only this helper's move after clean effective-pin build, artifact-layout and registry-scan/plugin-runtime A/B; keep 169 independent |
| [169](#169) | NVIDIA/DeepStream | other descriptor-selected helper libraries moved out of gst-plugins/ into lib/ | `linux/scripts/05-frameworks/deepstream.sh::ds_fix_layout`, `linux/scripts/05-frameworks/deepstream-verify.sh::dsv_non_plugins`, `linux/scripts/05-frameworks/deepstream-verify.sh::dsv_check_plugin_dir` | policy | the generic move may prevent other registry-unload failures, but each additional helper and its config-path consumers lack effective-pin proof | wont-file; local descriptor/layout policy shared with 92; no carrying upstream ref covers the residual moves or config-path effects; per-helper effective-pin A/B remains required | n/a: local descriptor-based layout and config-path policy | keep local; inventory selected helpers and config-path consumers; do not narrow or remove any move without clean effective-pin per-helper build, artifact and registry-scan/plugin-runtime A/B; never retire wholesale with 92 |
| [93](#90-to-94-deepstream) | NVIDIA/DeepStream | NVCC_CFLAGS gives nvvideotestsrc the GStreamer includes | `linux/scripts/05-frameworks/deepstream.sh::NVCC_CFLAGS` | workaround | gst-nvvideotestsrc misses GStreamer headers outside /usr/include | filed; [NVIDIA/DeepStream#173](https://github.com/NVIDIA/DeepStream/issues/173) open; PRs are for collaborators only; the fix branch is on our fork | DEEPSTREAM_VERSION at a release using pkg-config there | wait for NVIDIA's own PR; the fix is in their internal review |
| [94](#90-to-94-deepstream) | NVIDIA/DeepStream | the new nvstreammux is selected | `linux/Dockerfile.package::USE_NEW_NVSTREAMMUX` | workaround | the legacy mux reads unmapped buffer data, NULL from GStreamer 1.28 | filed; [NVIDIA/DeepStream#171](https://github.com/NVIDIA/DeepStream/issues/171) open; PRs are for collaborators only; the fix branch is on our fork | DEEPSTREAM_VERSION at a release fixing the legacy mux | wait for a maintainer |
| [95](#95-mesa-lavapipes-bvh-sort-needs-8-lane-subgroups) | mesa/mesa | llvmpipe vector width forced to 256 bits | `linux/Dockerfile.package::LP_NATIVE_VECTOR_WIDTH=256` | workaround | lavapipe's BVH sort breaks with 4-lane llvmpipe on arm64 and riscv64 | fixed-upstream; [https://gitlab.freedesktop.org/mesa/mesa/-/commit/ebcfbe60](https://gitlab.freedesktop.org/mesa/mesa/-/commit/ebcfbe60) merged; in Mesa 26.3 | n/a: the image takes Ubuntu's Mesa, not a pin of ours | when Ubuntu ships Mesa 26.3, drop only after clean arm64/riscv64 lavapipe BVH runtime A/B |
| [97](#97-and-98-flet-and-python-build-standalone) | flet-dev/flet | Flet's Flutter and SDK pins replaced; an offline pub get prefetches before the original command | `linux/scripts/06-packaging/flet-build-shim.py::offline_first_run` | policy | the prefetch warms Flet's package cache without guaranteeing that the original resolve stays offline | wont-file; offline prefetch only; the original command remains online-capable | n/a: local cache policy | keep local; the owner must enforce and test offline resolution before claiming an offline guarantee |
| [98](#97-and-98-flet-and-python-build-standalone) | astral-sh/python-build-standalone | build-host run paths scrubbed from every packaged ELF | `linux/scripts/06-packaging/python-app-bundle.sh::python-relocate.py" scrub`, `linux/scripts/06-packaging/python-relocate.py::def scrub` | policy | any non-$ORIGIN entry can leak the build host or select the wrong target library | wont-file; [astral-sh/python-build-standalone#805](https://github.com/astral-sh/python-build-standalone/issues/805) open; broad local relocation policy; #805 is related Tcl/Tk work, not retirement proof for every ELF | n/a: local relocation policy | keep local; inventory and test every packaged ELF; narrow entries only after clean effective-pin build + artifact + runtime A/B; follow #805 and linked work separately |

<!-- generated:patch-register.linux-media:end -->

## 16. libyuv: the RVV rows are clang-gated (fixed upstream)

`linux/scripts/patches/libyuv/001-rvv-build-with-gcc.patch`, applied by `build-libcamera.sh` to the
libyuv revision that libcamera's `subprojects/libyuv.wrap` pins. `row.h` enables all `HAS_*_RVV` entry
points for any RVV compiler, while `row_rvv.cc` and `scale_rvv.cc` also required `defined(__clang__)`.
A GCC build therefore referenced rows that compiled to nothing. Upstream dropped the clang gate; our
patch is that change, backported ([analysis](riscv64-rva23-baseline.md#libyuv-rvv)).

The action is a wrap bump in libcamera, not a new libyuv PR. The exact upstream change is
[Gerrit 7241606](https://chromium-review.googlesource.com/c/libyuv/libyuv/+/7241606), whose RVV edits
match our patch. Ask libcamera to move `subprojects/libyuv.wrap` to a revision containing that change;
the currently reviewed wrap still pins an older revision.

When libcamera moves it, remove our patch and the `patch_libyuv_rvv_sources` call only after a clean
riscv64 libcamera/libyuv build and RVV-row artifact A/B. Keep `verify_libyuv_rvv_rows`, which proves the
rows exist wherever they come from.

## 59 and 60. libcamera warning waivers

Retired with GCC 16.2.0. In 16.1.0 its libstdc++ let GCC report a false `-Warray-bounds` where a
`std::shared_ptr` releases its object ([GCC PR 122197](https://gcc.gnu.org/PR122197)). Both waivers hid
only that, so libcamera's own `werror=true` applies again on every lane. On arm64, `LITERT_OUTPUT_DIR`
must stay a system folder such as `/usr/local`: from any other, LiteRT's headers stop `awb_nn.cpp` with
15 errors.

## 61 to 63. FFmpeg

- 61. Retired: `-U__USE_TIME_BITS64` did nothing, because glibc's `features-time64.h` sets the macro again
  after the command line.
- 62. Retired: the shipped riscv64 FFmpeg libraries have no relocation in a read-only segment, so the
  link no longer passes `-Wl,-z,notext`.
- 63. `configure` requires `libonnxruntime` with a bare `require`, not `require_pkg_config`, so the
  script passes the chain paths through `--extra-*`. FFmpeg PR
  [#26495](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/26495) moves libonnxruntime to pkg-config and is
  open: test or comment there instead of filing a duplicate.
- <a id="156"></a>156. TensorFlow has the same bare-`require` path problem, but `FFMPEG_ENABLE_TF=0`
  and no TensorFlow-enabled current reproduction exists. PR 26495 covers ORT only. Enable the backend
  only with a verified SDK, capture the configure A/B, then file a focused issue if it fails.
- <a id="165"></a>165. `ffmpeg_ort_ldflags_first` puts the chain `-L` first and
  `ffmpeg_ort_link_findings` reports non-chain or static ORT resolution. This is local one-ORT provenance
  policy, independent of PR 26495; keep it pending link A/B.
- <a id="166"></a>166. The TensorFlow C SDK has a local cache, completion stamp and layout checks.
  The feature is off and a canonical hash exists, but the script still downloads unverified if the hash
  variable is unset. Fail closed before enablement, then verify the current pinned artifact/layout and
  interrupted-cache retry with clean effective-pin build + artifact + runtime A/B. PR61883 changes archive
  layout and PR131568 upload tooling; neither implements the local stamp/hash/retry policy.

## 64. libvpl: `CXX_LIB` is never set

`CMakeLists.txt` writes `CXX_LIB` into `vpl.pc` but never sets it, so a static link misses
`-lstdc++`. `build-libvpl.sh` passes `-DCXX_LIB=-lstdc++`. intel/libvpl#197 reports it with the same
workaround. [libvpl#200](https://github.com/intel/libvpl/pull/200) fixes it
([libvpl#197](https://github.com/intel/libvpl/issues/197)).

## 83. vvdec

Record 83 covers only `-Wno-error=maybe-uninitialized`. [vvdec#495](https://github.com/fraunhoferhhi/vvdec/issues/495)
is open and is its sole carrying ref; it has no merge or decode-runtime qualification. Keep the local waiver until
a fixing effective `VVDEC_VERSION`, then drop only this flag after clean effective-pin riscv64 build, artifact and
decode-runtime A/B.

<a id="170"></a>
Record 170 is `wont-file` local precautionary policy for `-Wno-error=unused-but-set-variable`, not `not-filed`:
no effective-pin failure without this waiver is captured, so an upstream false-positive defect is not asserted.
PR495 does not carry it, and record 161 remains independent. Before any narrowing or removal, run clean
effective-pin build, artifact and decode-runtime A/B with only this waiver removed. Drop it only if green;
otherwise retain it and capture the diagnostic. Reclassify and file only for a reproduced upstream false positive.

<a id="161"></a>
Record 161 separately covers `-Wl,--allow-shlib-undefined` in both executable and shared linker flags.
Its cause is unproven and it can hide unresolved dependencies. A local note claims upstream main linked on
riscv64 without either flag, but no proving receipt is saved; `VVDEC_LIBRARY_ONLY` is absent from our script.
PR64 changes x86 SIMD interpolation, not linker resolution, and is not a carrying ref. Keep both flags until
clean effective-pin riscv64 build + artifact + runtime A/B without them passes; otherwise capture the owning
unresolved dependency and file it.

## 90 to 94. DeepStream

`05-frameworks/deepstream.sh` builds the open sources of the pinned DeepStream. Their upstream is
[NVIDIA/DeepStream](https://github.com/NVIDIA/DeepStream), not deepstream_reference_apps:

- 90. It replaces the literal `gcc` in `dsexample_lib/Makefile` with `$(CC)`. `main` and `develop`
  still have it
  ([`Makefile:17`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-dsexample/dsexample_lib/Makefile#L17)).
- 91. A generated compat header is force-included for sources that miss `<cstdint>` and `<algorithm>`
  under GCC 16. [DeepStream#174](https://github.com/NVIDIA/DeepStream/issues/174) explicitly covers
  these missing headers. Drop the force-inclusion only after a clean build without it.
- <a id="162"></a>162. The separate `-Wno-error=non-c-typedef-for-linkage` waiver covers the unnamed
  typedef structs that the same #174 explicitly names. It is therefore `filed`, not unfiled. Keep it
  until a fixing `DEEPSTREAM_VERSION` and a clean GCC 16 A/B without the waiver.
- 92. `libpostprocess_impl.so` moves out of `gst-plugins/` into `lib/`, because registry-scan unload can
  leave its static quark dangling and crash the next plugin. [DeepStream#117](https://github.com/NVIDIA/DeepStream/pull/117)
  is the sole carrying merged ref for this narrow install-layout fix and README paths; the full raw diff remains
  limited and release 9.2.0 predates it. Drop only this helper's move after containing effective source/runtime
  pins and clean effective-pin build, artifact-layout and registry-scan/plugin-runtime A/B.
- <a id="169"></a>169. Remaining descriptor-selected helper moves are local layout policy, not part of PR117.
  `dsv_non_plugins` and `ds_fix_layout` share the implementation with record 92, so inventory every additional
  helper and config-path consumer and require clean effective-pin per-helper build, artifact and
  registry-scan/plugin-runtime A/B before narrowing or removal. Supporting history only:
  [DeepStream#175](https://github.com/NVIDIA/DeepStream/issues/175) records the author's explicit retraction of
  the `libcustom2d_preprocess.so` claim and author closure; it carries neither record's fix and is not a status ref.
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
it. The image's Mesa is Ubuntu's, so keep the line until Ubuntu ships 26.3 and clean arm64/riscv64
lavapipe BVH runtime A/B passes. Entry 29 is its side effect.

## 97 and 98. Flet and python-build-standalone

- 97. `flet-build-shim.py` replaces Flet's fixed Flutter and API pins and runs an offline `pub get`
  before the original command. This is an offline prefetch that warms the cache, not an offline-resolution
  guarantee; the original command remains online-capable. The owner must enforce and test offline
  resolution before claiming that stronger policy.
- 98. `python-app-bundle.sh` calls `python-relocate.py scrub` across the runtime, and `scrub` removes
  every non-`$ORIGIN` run-path entry from every ELF it processes, not only Tcl/Tk's `/tools/deps/lib`.
  It preserves the original tag and never rewrites `DT_NEEDED`. This is broad local relocation policy.
  [python-build-standalone#805](https://github.com/astral-sh/python-build-standalone/issues/805) and the other
  reviewed PRs/issues are narrower work, not proof that the broader scrub can retire. Keep it local; narrow
  entries only after clean effective-pin every-ELF build + artifact + runtime A/B.
