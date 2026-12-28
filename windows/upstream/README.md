<!-- Index of the prepared Windows-lane upstream submissions. Grades and the
     full inventory (including what must NOT be filed) live in
     docs/upstream-windows-patches.md. -->

# Prepared upstream submissions — Windows lane

**Do not post anything without the owner saying so.**

A ready directory holds one submission: a patch or plain diff against a named
upstream commit, and a `PR.md` with the submission requirements, what was and
was not verified, and the submit recipe. Patch-only directories are explicitly
not ready. GStreamer and Meson packets are factual owner-review checklists, never
paste-ready AI text; the owner writes the submission and contacts maintainers. The graded inventory of *every*
Windows-lane third-party change — including what must stay local and what
upstream has already fixed — is
[`docs/upstream-windows-patches.md`](../../docs/upstream-windows-patches.md).

## Ready to send

None at the current pins. Every prepared submission below needs current-source and pinned-toolchain
revalidation before the owner files it.

## Drafts needing revalidation — not grade A

| Directory | Why it is not ready to file as it stands |
|---|---|
| [`gstreamer-base-sse-cpu-family`](gstreamer-base-sse-cpu-family/PR.md) | WM4 proof used clang-cl 23.1.0; revalidate current `main` and pinned 23.1.8. |
| [`gstreamer-mediafoundation-msvc-gate`](gstreamer-mediafoundation-msvc-gate/PR.md) | WM3's compiler version is unidentified; revalidate current source, symbol and application with 23.1.8. |
| [`meson-clang-cl-compiler-cache`](meson-clang-cl-compiler-cache/PR.md) | Targeted tests pass. Related #10423/#5428/#9428 are not exact fixes. Pinned A/B and full CI remain. |
| [`gst-plugins-rs-vp8-incomplete-frame`](gst-plugins-rs-vp8-incomplete-frame/PR.md) | No equivalent found; GitLab comments unavailable. Pin suite passes; `main` has four PTS failures. Recovery policy needs review. |
| [`gst-plugins-rs-basedepay-push-error`](gst-plugins-rs-basedepay-push-error/PR.md) | No equivalent found; GitLab comments unavailable. Pin suite passes; `main` has four PTS failures. Flow contract needs review. |
| [`gstreamer-flex-nounistd-clang-cl`](gstreamer-flex-nounistd-clang-cl/PR.md) | WM13 proof used clang-cl 23.1.7; revalidate current source, symbols and application with 23.1.8. |
| [`libnice-stund-io-h`](libnice-stund-io-h/PR.md) | WM46 proof used 23.1.7 and `io.h` versus `closesocket` is unresolved; revalidate both with 23.1.8. |
| [`iree-int128-division-clang-cl`](iree-int128-division-clang-cl/PR.md) | Proven on `main` at object level and pushed to the fork. IREE wants the owner to approve the exact change and text before an agent opens the pull request. |

Grades match `docs/upstreamable-patches.md`: **A** = file as it stands, **B** =
genuine defect but a maintainer has a design call to make first (each `PR.md`
says what the call is). No row above is grade A at the current pins.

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
| [`distutils-pcbuild-base-exec-prefix`](distutils-pcbuild-base-exec-prefix/PR.md) | pypa/distutils | `main` | [distutils#452](https://github.com/pypa/distutils/pull/452), draft |

## Superseded — do NOT file

| Directory | Why |
|---|---|
| [`onnxruntime-dml-clangcl-tokens`](onnxruntime-dml-clangcl-tokens/PR.md) | [onnxruntime#29741](https://github.com/microsoft/onnxruntime/pull/29741) carries byte-identical hunks and is merged |
| [`onnxruntime-dml-abstractoperatordesc`](onnxruntime-dml-abstractoperatordesc/PR.md) | same PR, same out-of-line shape, same stated reason |
| [`gstreamer-vulkan-host-libdir`](gstreamer-vulkan-host-libdir/PR.md) | GStreamer `main` fixed this through !9568, but no tag is verified to contain it; keep the inline edit until a containing tag passes clean amd64/arm64 A/B |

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
4. **IREE enforces DCO.** The prepared IREE submissions are plain diffs; add
   `Signed-off-by` when committing and preserve it across any rebase (`git commit -s` or
   `git commit --amend -s`).
5. **onnxruntime blocks commits on `lintrunner`.** The DML tree is exempt
   (`onnxruntime/core/providers/dml/.clang-format` sets `DisableFormat: true`),
   but `softmax.cc` is not — run
   `lintrunner --paths-cmd 'git diff --name-only HEAD~1'` before pushing it.

Microsoft (onnxruntime, hcsshim) and Google (IREE) each require a CLA, accepted
once per organisation via the bot that comments on the PR.

## Before filing any of these

Historical bases named in each `PR.md` are evidence for that draft only, not
current-pin proof. Patch-only directories have no submission text yet.

Upstream moves. Re-run all three steps before sending — skipping step 2 is what
put two duplicates in this directory, and skipping step 1 is what produced
opencv#29788:

```sh
# 1. is the defect still there on the branch you are targeting?
curl -fsSL https://raw.githubusercontent.com/<org>/<repo>/<branch>/<path>

# 2. Search all-state PRs and issues; GitLab needs both MRs and issues.
gh api --method GET search/issues -f q='repo:<org>/<repo> is:pr <symbol>' -f per_page=100
gh api --method GET search/issues -f q='repo:<org>/<repo> is:issue <symbol>' -f per_page=100
curl -fsSL "https://gitlab.freedesktop.org/api/v4/projects/gstreamer%2Fgstreamer/merge_requests?state=all&per_page=100&search=<term>"
curl -fsSL "https://gitlab.freedesktop.org/api/v4/projects/gstreamer%2Fgstreamer/issues?state=all&per_page=100&search=<term>"
# 3. does the patch still apply?
git apply --check -p1 <the .patch>
```

Page through all results; inspect comments and diffs. Open-only searches are insufficient. Revalidate all three steps at current source and pins.
