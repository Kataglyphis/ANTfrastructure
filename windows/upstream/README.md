<!-- Index of the prepared Windows-lane upstream submissions. Grades and the
     full inventory (including what must NOT be filed) live in
     docs/upstream-windows-patches.md. -->

# Prepared upstream submissions — Windows lane

**Do not post anything without the owner saying so.**

Each directory holds one submission: a `git format-patch` generated against a
named upstream commit, and a `PR.md` with the description to paste, what was and
was not verified, and the submit recipe. The graded inventory of *every*
Windows-lane third-party change — including what must stay local and what
upstream has already fixed — is
[`docs/upstream-windows-patches.md`](../../docs/upstream-windows-patches.md).

## Ready to send

| Directory | Upstream | Branch | Where it goes | Grade |
|---|---|---|---|---|
| [`gstreamer-base-sse-cpu-family`](gstreamer-base-sse-cpu-family/PR.md) | gstreamer/gstreamer | `main` | **GitLab MR** | A |
| [`gstreamer-mediafoundation-msvc-gate`](gstreamer-mediafoundation-msvc-gate/PR.md) | gstreamer/gstreamer | `main` | **GitLab MR** | A |
| [`distutils-pcbuild-base-exec-prefix`](distutils-pcbuild-base-exec-prefix/PR.md) | pypa/distutils | `main` | GitHub PR | A |
| [`iree-int128-division-clang-cl`](iree-int128-division-clang-cl/PR.md) | iree-org/iree | `main` | GitHub PR | A |

These four wait for the owner's own words, because meson and GStreamer take no AI-written text. The
directories hold the change, and its test or the facts:

| Patch | Upstream | Base | State |
|---|---|---|---|
| [`meson-clang-cl-compiler-cache`](meson-clang-cl-compiler-cache/0001-meson-clang-cl-compiler-cache.patch) | mesonbuild/meson | `bc776db` | proven on Windows |
| [`gst-plugins-rs-basedepay-push-error`](gst-plugins-rs-basedepay-push-error/0001-gst-plugins-rs-basedepay-push-error.patch) | gstreamer/gst-plugins-rs | `7269798` | its test has not run yet |
| [`gstreamer-flex-nounistd-clang-cl`](gstreamer-flex-nounistd-clang-cl/PR.md) | gstreamer/gstreamer | in its `PR.md` | cause proven, the diff not built |
| [`libnice-stund-io-h`](libnice-stund-io-h/PR.md) | libnice/libnice | in its `PR.md` | cause proven, the diff not built |

Grades match `docs/upstreamable-patches.md`: **A** = file as it stands, **B** =
genuine defect but a maintainer has a design call to make first (each `PR.md`
says what the call is).

OpenCV 5.1.0 made three former submissions moot, so their directories are gone: the
cudev `ulong` fix merged as opencv_contrib#4144, and upstream stopped building
bundled MLAS under clang-cl on Windows (opencv#29343, opencv#30332), which retired the
MLAS force-include and NEON-alias fixes.

## Filed

| Directory | Upstream | Branch | Pull request |
|---|---|---|---|
| [`onnxruntime-cuda-softmax-alt-token`](onnxruntime-cuda-softmax-alt-token/PR.md) | microsoft/onnxruntime | `main` | [onnxruntime#34747](https://github.com/microsoft/onnxruntime/pull/34747), merged |
| [`opencv-findonnx-imported-target`](opencv-findonnx-imported-target/PR.md) | opencv/opencv | `5.x` | [opencv#31834](https://github.com/opencv/opencv/pull/31834), merged |
| [`opencv-neon-probes-clang-cl`](opencv-neon-probes-clang-cl/PR.md) | opencv/opencv | `5.x` | [opencv#31836](https://github.com/opencv/opencv/pull/31836) |
| [`iree-elf-arch-x64-match`](iree-elf-arch-x64-match/PR.md) | iree-org/iree | `main` | [iree#25531](https://github.com/iree-org/iree/pull/25531) |
| [`iree-ukernel-i8mm-linkage`](iree-ukernel-i8mm-linkage/PR.md) | iree-org/iree | `main` | [iree#25532](https://github.com/iree-org/iree/pull/25532) |
| [`battery-plus-clangcl-status-event`](battery-plus-clangcl-status-event/PR.md) | fluttercommunity/plus_plugins | `main` | [plus_plugins#4056](https://github.com/fluttercommunity/plus_plugins/pull/4056) |
| [`connectivity-plus-clangcl-encodable-value`](connectivity-plus-clangcl-encodable-value/PR.md) | fluttercommunity/plus_plugins | `main` | [plus_plugins#4057](https://github.com/fluttercommunity/plus_plugins/pull/4057) |
| [`share-plus-clangcl-winrt-names`](share-plus-clangcl-winrt-names/PR.md) | fluttercommunity/plus_plugins | `main` | [plus_plugins#4058](https://github.com/fluttercommunity/plus_plugins/pull/4058) |

## Superseded — do NOT file

| Directory | Why |
|---|---|
| [`onnxruntime-dml-clangcl-tokens`](onnxruntime-dml-clangcl-tokens/PR.md) | [onnxruntime#29741](https://github.com/microsoft/onnxruntime/pull/29741) carries byte-identical hunks and is merged |
| [`onnxruntime-dml-abstractoperatordesc`](onnxruntime-dml-abstractoperatordesc/PR.md) | same PR, same out-of-line shape, same stated reason |
| [`gstreamer-vulkan-host-libdir`](gstreamer-vulkan-host-libdir/PR.md) | GStreamer `main` dropped the Windows SDK branch for meson's own `vulkan` dependency; the inline edit goes with the next `GSTREAMER_VERSION` bump |

The two ORT entries are kept as the record of what `onnxruntime/003-dml-clangcl-compat.patch`
carries. #29741 is merged, so that patch goes at the first ORT release with it.

## Five things that are easy to get wrong

1. **GStreamer does not take GitHub pull requests.** `github.com/gstreamer/gstreamer`
   is a mirror; merge requests go to
   <https://gitlab.freedesktop.org/gstreamer/gstreamer>.
2. **OpenCV fixes go to `5.x`.** We build OpenCV 5 and test only that. The PR
   template has a "The PR is proposed to the proper branch" checkbox, and the
   wiki FAQ is mostly about people getting it wrong.
3. **OpenCV asks automated agents to mark the PR title with 🤖🤖🤖.** Its PR
   template says so explicitly; `opencv_contrib`'s does not. These commits carry
   `Assisted-by: Claude (Anthropic)`, so the marker is the consistent reading —
   owner's call.
4. **IREE enforces DCO.** Both IREE patches carry `Signed-off-by`. Keep it across
   any rebase (`git commit --amend -s`).
5. **onnxruntime blocks commits on `lintrunner`.** The DML tree is exempt
   (`onnxruntime/core/providers/dml/.clang-format` sets `DisableFormat: true`),
   but `softmax.cc` is not — run
   `lintrunner --paths-cmd 'git diff --name-only HEAD~1'` before pushing it.

Microsoft (onnxruntime, hcsshim) and Google (IREE) each require a CLA, accepted
once per organisation via the bot that comments on the PR.

## Before filing any of these

Generated against the upstream commits named in each `PR.md`, on 2026-09-02:
`onnxruntime@cc3da295e336`, `opencv 5.x@ed61538c9077`,
`opencv 4.x@2ce3cbc2606e`, `opencv_contrib 5.x@17af220dd982`,
`gstreamer@23616d5ccb36`, `iree@9d485fc23e8d`.

Upstream moves. Re-run all three steps before sending — skipping step 2 is what
put two duplicates in this directory, and skipping step 1 is what produced
opencv#29788:

```sh
# 1. is the defect still there on the branch you are targeting?
curl -fsSL https://raw.githubusercontent.com/<org>/<repo>/<branch>/<path>

# 2. has someone already sent it?  (GitHub)
gh search prs --repo <org>/<repo> --state open '<symbol or file>'
#    ... and for GStreamer, GitLab - gh cannot see it:
curl -fsSL "https://gitlab.freedesktop.org/api/v4/projects/gstreamer%2Fgstreamer/merge_requests?state=opened&search=<term>"

# 3. does the patch still apply?
git apply --check -p1 <the .patch>
```

The sendable submissions passed all three on 2026-09-02.
