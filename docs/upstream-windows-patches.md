<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows lane: what to send upstream, and in what shape

The Windows counterpart to
[`upstreamable-patches.md`](upstreamable-patches.md), which covers the Linux
chain. Same grading scale, same rule: a patch is written against one revision
and nothing else, so **re-diff against the branch you intend to target before
filing**.

Written 2026-09-02. Every entry marked *prepared* has a ready-to-send patch and
PR description under [`windows/upstream/`](../windows/upstream/README.md);
**none of them has been posted.**

| grade | meaning |
| --- | --- |
| **A** | Genuine upstream defect, our fix is already in the shape upstream wants. File it. |
| **B** | Genuine upstream defect, but a maintainer has a design call to make first. |
| **C** | Deliberate local deviation. Do **not** file — it would be wrong for upstream. |
| **✔** | Upstream already fixed it. We carry the workaround because our pin predates the fix; the action is a version bump, not a PR. |

Where a local change lives is one of three places, and the distinction matters
when you go to regenerate a patch — see
[`windows/scripts/patches/README.md`](../windows/scripts/patches/README.md) for
why each fix is in the form it is:

- a static `.patch` under `windows/scripts/patches/<component>/` or a shared upstream patch under `shared/upstream/<component>/patches/`
- an inline guarded edit in a `Build-*.ps1` script
- a whole-file asset staged over the upstream one

## MIGraphX: explicit zero padding before MaxPool

**Grade A, local source fix; upstream submission still needs a current-branch
search and re-diff.** The pin is
`MIGRAPHX_WINDOWS_COMMIT`, which both lanes build. The shared
[`0001-preserve-zero-pad-maxpool.patch`](../shared/upstream/migraphx/patches/0001-preserve-zero-pad-maxpool.patch)
keeps explicit zero pads before max pooling because zero wins over negative
input values; it retains average-pooling behavior and LP-norm folding. It also
updates the existing pooling expectation and adds upstream negative-max and
LP-norm regression cases. Original source provenance and its MIT text accompany
the compressed specimen under `windows/scripts/tests/fixtures/`.

The actual upstream C++ unit target passed seven cases with the fix; reverting
the max guard and blocking all pooling each failed their intended assertion.
The [Windows source-build contract](windows-rocm.md#explicit-zero-padding-before-maxpool)
and fixture suite bind the exact patch and build wiring. Windows native
compilation and AMD GPU inference remain open. Linux currently consumes a
packaged MIGraphX, so placing a patch here alone does not correct that image.
No upstream issue or pull request has been filed for this patch.

## PyTorch: the torchvision host compiler adapter

**Grade C, opt-in local build policy.** The
[`001-torchvision-host-sccache.patch`](../windows/scripts/patches/pytorch/001-torchvision-host-sccache.patch)
changes PyTorch's `torch/utils/cpp_extension.py` in the build environment used by
torchvision. The patch-drift gate therefore checks `pytorch/pytorch` at the existing
`PYTORCH_VERSION` pin. `TORCHVISION_VERSION` selects the consumer source and does
not select this patched file. The adapter changes the Windows HIP extension's
host C++ launcher; this does not establish a device compiler cache hit.

## Prepared and ready to send (9)

Full descriptions in [`windows/upstream/`](../windows/upstream/README.md).

| # | Upstream | Branch | What | Local form | Grade |
| --- | --- | --- | --- | --- | --- |
| 1 | onnxruntime | `main` | `softmax.cc` uses the alternative token `or` | `onnxruntime/001-softmax-clangcl-keywords.patch` | **A** |
| 2 | onnxruntime | `main` | `tunable.h` vs the `ERROR` macro from `wingdi.h` | `onnxruntime/004-tunable-severity-macro-collision.patch` | **B** |
| 3 | opencv | **`4.x`** | `FindONNX` builds an IMPORTED target with `ocv_add_library` | part of `opencv/001-cmake-clang-cl-compat.patch` | **A** |
| 4 | opencv | **`4.x`** | NEON dotprod/fp16 probes reject clang-cl | inline, `Build-OpencvFromSource.ps1` (#129) | **B** |
| 5 | gstreamer | `main` | `have_sse`/`have_sse2` not gated on `cpu_family` | inline, `Build-GstreamerFromSource.ps1` | **A** |
| 6 | gstreamer | `main` | Vulkan lib dir chosen from `build_machine` | inline, `Build-GstreamerFromSource.ps1` | **A** |
| 7 | gstreamer | `main` | mediafoundation lacks the `msvc` guard GstWinRt has | inline, `Build-GstreamerFromSource.ps1` | **A** |
| 8 | iree | `main` | `MATCHES 64` also matches `ARM64` | inline, `Build-IreeFromSource.ps1` | **A** |
| 9 | iree | `main` | s8s4s32 i8mm tile defined `inline`, referenced across TUs | inline, `Build-IreeFromSource.ps1` | **A** |

**Branch is not a detail for OpenCV.** A defect that exists on `4.x` is fixed
there and merged forward; `5.x` is right only when the code does not exist on
`4.x`. Entries 3 and 4 are on `4.x` because both files carry the identical
defect there. All checked 2026-09-02. OpenCV's PR template also asks automated agents
to end the title with 🤖🤖🤖 — `opencv_contrib`'s does not.

## Superseded before filing — someone else got there first

Both were prepared, then found to duplicate an open upstream PR. The artefacts
are kept because they date the local patch and say when it can be retired.

| Upstream | Ours | Theirs |
| --- | --- | --- |
| onnxruntime | DML: `##` pasting onto nothing, and `uint32_t` as a `std::array` bound | [#29741](https://github.com/microsoft/onnxruntime/pull/29741) carries **byte-identical** hunks, down to the two spaces realigning the `CASE_PROTO` backslash |
| onnxruntime | DML: `AbstractOperatorDesc` instantiated against an incomplete `OperatorField` | [#29741](https://github.com/microsoft/onnxruntime/pull/29741), same seven special members declared and defined out of line, for the same stated reason |

[#29741](https://github.com/microsoft/onnxruntime/pull/29741) — *"Support
building ONNX runtime with clang on Windows for Windows ML"* — was opened
2026-07-16 from `microsoft:adrastogi/clang-windows` and is still open, last
touched 2026-07-23. It does **not** touch `softmax.cc` or
`core/framework/tunable.h`, so entries 1 and 2 above are unaffected. If it goes
stale, the useful move is a comment confirming an independent reproduction, not
a competing PR. When it merges, drop the matching hunks from
`onnxruntime/003-dml-clangcl-compat.patch`.

## Already filed

| Upstream | Item | Status (checked 2026-09-18) |
| --- | --- | --- |
| llvm/llvm-project | [#219275](https://github.com/llvm/llvm-project/pull/219275) count the async-EH nop after an `EH_LABEL` | PR **merged 2026-09-16** (`4c9a33aa`), but **not in `llvmorg-23.1.1`** (cut 2026-09-07) nor in `llvmorg-23.1.3` (checked 2026-10-07) — `llvm/001-aarch64-ehlabel-size.patch` stays until a release carries it |
| llvm/llvm-project | [#219276](https://github.com/llvm/llvm-project/pull/219276) report SEH pseudos as zero-size | PR **open** — `llvm/002-aarch64-seh-pseudo-size.patch` |
| llvm/llvm-project | [#219200](https://github.com/llvm/llvm-project/pull/219200) missing `:lo12:` on the catchret address pair | PR **merged 2026-09-04**; the `NINJA_KEEP_GOING` workaround it motivated is already gone (#135) |
| microsoft/hcsshim | [#2855](https://github.com/microsoft/hcsshim/pull/2855) configurable teardown timeouts | PR **open** — package in `windows/upstream/hcsshim-teardown-timeout/` |
| google-ai-edge/LiteRT-LM | [#3245](https://github.com/google-ai-edge/LiteRT-LM/issues/3245) the CMake lane is stale vs bazel | issue **open** — covers the ~30 inline LiteRT-LM edits |
| mozilla/sccache | [#2808](https://github.com/mozilla/sccache/issues/2808) nvcc deadlock and miscompile | issue **closed**; fixed by #2722/#2811/#2816 — all three ship in the **0.18.0** release (2026-09-14). The Windows lane moved to that released zip on 2026-09-18, so the `SCCACHE_GIT_REV` source build and its patch series are retired |
| opencv/opencv | [#29788](https://github.com/opencv/opencv/issues/29788) dnn/ORT `char*` vs `ORTCHAR_T` | issue **closed** — see the next section |

## ✔ Upstream already fixed it — retire on a version bump

| Local change | Upstream fix |
| --- | --- |
| OpenCV 5.1.0 retired five local fixes | The MLAS `/FIcstring` force-include, the WIN32 MLAS skip and the `mlasi.h` NEON-alias guard (upstream builds bundled MLAS on Windows only for MSVC on arm64: #29343, #30332), the ORT profiling `wchar_t` path (#29309, the case that produced [the pre-filing checklist](#before-filing-anything)), the cudev LLP64 vector traits (opencv_contrib#4144) and the FFmpeg 9 videoio port (#30513). Their patches went with the bump. |
| gst-libav `V308`/`V408`/`V410` codec-ID exclusions | Fixed upstream; see `upstreamable-patches.md` entry 12. Kept inline here because `FFMPEG_VERSION` floats. |

## B — genuine, but not ready to send

| Upstream | What | Why not yet |
| --- | --- | --- |
| opencv | CUDA with a clang-cl host compiler is refused outright, and `ocv_cuda_filter_options` leaks clang-cl-only flags into nvcc's `cl.exe` host pass | The rest of `opencv/001-cmake-clang-cl-compat.patch`. This is a feature — "support clang-cl as the CUDA host compiler" — not a bug fix, and wants agreement before code. |
| iree | `add_custom_command` invokes a literal `ml64`, unoverridable and absent from a clang-only toolchain | Needs a decision on which variable should name the assembler (`CMAKE_ASM_MASM_COMPILER`). Raised as a reviewer note in entry 8 (`iree-elf-arch-x64-match`). |
| iree | `IREE_HOST_BIN_DIR` composes host tool paths without `.exe` | Draft: `out/upstream-issue-iree-host-bin-dir-exe.md`. |
| gstreamer | `ges-validate.c`'s `_commit` collides with the CRT `_commit` under `-FIio.h` | `gstreamer/001-ges-commit-rename.patch`. **Dormant** — there is no collision at 1.29.2 and it is kept as insurance. Filing a fix for something that does not currently reproduce would be noise, and upstream would want a real rename rather than our `#define`. |
| gst-plugins-rs | `rtpvp8depay2` passes inter frames before the first keyframe and does not request one at stream start, so a consumer that joins mid-GOP decodes nothing | `gst-plugins-rs/001-vp8depay-keyframe-first.patch`. The stream-start part is proven by one unit probe. The smoke failure was a separate defect (the next row); the loss path is still untested, so do not file yet. |
| gst-plugins-rs | `RtpBaseDepay2::finish_pending_buffers` logs a failed push and returns `Ok`, so `rtpjitterbuffer` never sees a downstream EOS and a live consumer never ends | `gst-plugins-rs/002-basedepay-return-push-error.patch`, with a unit test. Upstream `main` still has the bug. File it once a `:winamd64` chain passes the smoke gate with it. |
| gst-plugins-rs | The signaller sends from a spawned task, and webrtcsrc's `unprepare()` calls `stop()` right after `end_session()`. When `stop()` closes the channel first, the end-session message is lost and `send failed because receiver is gone` becomes an element error | `gst-plugins-rs/003-signaller-queue-before-stop.patch`: every message goes into the queue with `try_send` before the call returns, and `stop()` drains it. Its unit test holds the runtime's one worker, so it reproduces the race every time. Upstream `main` still has the bug. File it with 002. |
| graphene | `meson.build` appends `-Werror=undef` after the caller's `c_args`, so its bare `#if __GNUC__` tests fail under clang-cl | Different project (`ebassi/graphene`), not the GStreamer monorepo. Not written up. |
| moby/buildkit | WCOW cache mounts lose writes into an inherited directory | Draft: `out/upstream-buildkit-wcow-cache-mount-draft.md`. Strengthen first — reproduce with plain file writes, no sccache. |
| meson | `summary()` in a `build`-machine subproject | Draft: `out/upstream-issue-meson-summary-build-subproject.md`, verified against meson 1.12.0. |
| opencv | softfloat/NEON on Windows ARM64 | Draft: `out/upstream-issue-opencv-softfloat-neon.md`. Our fix (typedef to macro) is a hack; upstream would want a rename. |

## Not graded yet — local changes added after 2026-09-02

Found missing from this register on 2026-09-25. The Hailo four are applied `.patch`-first with an
inline fallback. The grades are the owner's call.

| Local change | What it fixes | Applied by |
| --- | --- | --- |
| `hailo/001-quantization-msvc-guard.patch` | `quantization.hpp` takes the x86 rounding intrinsics on any `_MSC_VER`, which clang-cl defines on every arch; now only MSVC on x86/x64 | `Build-HailortFromSource.ps1` |
| `hailo/002-ioctl-nullptr-template-specialization.patch` | The two `nullptr_t` member specialisations in `driver_os_specific.cpp` lack `template<>`, which clang-cl enforces | `Build-HailortFromSource.ps1` |
| `hailo/003-windows-lockedfile-dtor.patch` | The Windows `filesystem.cpp` stub declares `LockedFile::~LockedFile` and never defines it (undefined symbol at link) | `Build-HailortFromSource.ps1` |
| `hailo/004-cmake-target-arch-macro.patch` | `CMakeLists.txt` defines `_AMD64_=1` for any 64-bit build, ARM64 included; now `_ARM64_=1` there | `Build-HailortFromSource.ps1` |
| `onnxruntime/008-cuda-plugin-clangcl-force-include.patch` | `onnxruntime_providers_cuda_plugin.cmake` keys its force-includes on `CXX_COMPILER_ID:MSVC`, so clang-cl gets GCC's `-include`; the frontend variant is the right test | `Build-OnnxFromSource.ps1` (regex fallback) |
| `opencv_contrib/002-arm64-cudafilters-popcount.patch` | `wavelet_matrix_2d.cuh` uses the x86-only `_mm_popcnt_u64` under `_MSC_VER`; a software popcount on `_M_ARM64` (#176) | `Build-OpencvFromSource.ps1` (applied without a fallback) |
| `linux/scripts/patches/onnxruntime-genai/002-ort-1.31-model-package-api.patch`, shared with the Linux lane and graded there (`upstreamable-patches.md` entry 23) | GenAI v0.17.0 names experimental typedefs ORT v1.31.0 removed; it takes the model-package entries from the stable `OrtModelPackageApi` table instead | `Build-OnnxGenaiFromSource.ps1` (applied without a fallback) |
| `windows/scripts/build/Build-LitertLmBazel.ps1` (`Set-LitertLmHighwayPin`) | LiteRT-LM v0.20.1's WORKSPACE pins Highway 1.3.0, which clang 22+ cannot compile (google/highway#2705). This moves the pin to Highway 1.4.0, whose release notes list the EVEX512 workaround. Drop it once `LITERT_LM_VERSION` pins Highway 1.4.0 or later. Not applied on purpose: upstream main's `third_party/highway/highway.patch`, which drops `HWY_SHARED_DEFINE`. On the host, linking with that define succeeded with LNK4217 warnings; revisit if the container link warns or fails. | `Build-LitertLmBazel.ps1` (applied without a fallback; refuses a WORKSPACE of another shape) |

## C — never file these

They are correct **for this build** and wrong for everyone else.

| Local change | Why it is local-only |
| --- | --- |
| `ffmpeg/001-allow-msys-builds.patch` | Turns FFmpeg's `die "Native MSYS builds are discouraged"` into a notice. Upstream means the `die`. |
| `ffmpeg/makedef` | Whole-file replacement of FFmpeg's `makedef`, not a diff. |
| `onnxruntime/005-xqa-host-stub-sccache.patch` | Emits the XQA host stub unconditionally. Correct only because this build pins `CUDA_ARCHITECTURES` to sm80+; a pre-sm80 build would regress. The patch header says so itself. |
| ORT `onnxruntime.rc` non-ASCII strip, CUTLASS `_udiv128` | A byte-filter and a floating ExternalProject SHA. Neither is expressible as an upstream diff. |
| MSVC STL `yvals_core.h` `_EMIT_STL_ERROR` no-op | Patches an **installed MSVC toolset header**, not any upstream repo. |
| onnxruntime-genai `src/config.cpp` zero-argument `optional<SnapshotCache>::emplace()` | A value-equivalent rewrite for clang-cl 22.1.3 and 23.1.7. No upstream issue is filed. Inline in `Install-GenaiSnapshotCachePatch`. |
| opencv CMP0146/CMP0148 `OLD` to `NEW` | A local policy choice. Upstream has its own migration to make. |
| opencv `softfloat.cpp` typedef to macro | A hack that dodges a NEON `__builtin_bit_cast` collision. The real fix is the B entry above. |
| gstreamer `cpp_std=c++11` to `c++17` sweep | A tree-wide replace across every `meson.build`. Upstream needs per-plugin judgement. |
| LiteRT-LM's ~30 CMake/source edits | They target ExternalProject-fetched trees whose tags float. Reported as issue #3245 instead. |

## Before filing anything

The 2026-08-24 lesson, in three commands. opencv#29788 reported a defect
upstream had fixed **69 days earlier**; it cost a maintainer a triage cycle, and
it is why this section exists.

```sh
# 1. Is the defect still on the branch you are targeting? Not the tag we pin -
#    the DEVELOPMENT branch, and EVERY active release branch. For OpenCV a
#    defect present on 4.x must be fixed on 4.x, not 5.x.
curl -fsSL https://raw.githubusercontent.com/<org>/<repo>/<branch>/<path>

# 2. Has somebody already sent it?
gh search prs --repo <org>/<repo> --state open '<symbol>'
gh api "repos/<org>/<repo>/commits?path=<file>&sha=<branch>"
#    GStreamer lives on GitLab and `gh` cannot see it:
curl -fsSL "https://gitlab.freedesktop.org/api/v4/projects/gstreamer%2Fgstreamer/merge_requests?state=opened&search=<term>"

# 3. Does the patch still apply?
git apply --check -p1 --ignore-whitespace <the .patch>
```

**Step 2 is not optional, and a file-name search is not enough.** Two of the
fourteen submissions prepared on 2026-09-02 turned out to duplicate
onnxruntime#29741 — an open PR from a Microsoft contributor whose hunks are
byte-identical to ours. It was found by searching for a *symbol*
(`AbstractOperatorDesc`), not for the file path. Search for the identifier the
fix touches.

If it turns out to be fixed already, the finding is *"our pin predates the
fix"* — a row in the ✔ table above and a version bump, not an issue.

`windows/scripts/tests/Test-PatchesApplyClean.ps1` runs step 3 for the whole
static-patch catalogue without a container rebuild.
