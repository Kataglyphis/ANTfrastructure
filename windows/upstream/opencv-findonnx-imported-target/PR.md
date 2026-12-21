# FindONNX: use add_library for the imported target

| | |
|---|---|
| Target | `opencv/opencv` `5.x` — filed as the draft [opencv#31834](https://github.com/opencv/opencv/pull/31834) |
| Patch | [`0001-FindONNX-use-add_library-for-the-imported-target.patch`](0001-FindONNX-use-add_library-for-the-imported-target.patch) |
| Gates | no CLA/DCO · **title needs 🤖🤖🤖** if filed as an automated agent |

The commit message is the description. Nothing to add.

## Checked

- **Branch:** `5.x`, the version we build. The patch file here was cut on `4.x`; the draft carries the `5.x` one.
- Hit configuring with `WITH_ONNX=ON` and CUDA as a first-class language.
- Non-CUDA builds only reach the failing call through
  `_ocv_append_target_includes()`, which is conditional on
  `OCV_TARGET_INCLUDE_DIRS_onnxruntime` — which is why default CI misses it.
- No open PR for it (`gh search prs`, `FindONNX` / `ocv_add_library IMPORTED`,
  2026-09-02).
