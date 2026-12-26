# SUPERSEDED — do not file

[onnxruntime#29741](https://github.com/microsoft/onnxruntime/pull/29741)
("Support building ONNX runtime with clang on Windows for Windows ML", merged
after v1.32.0) carries these hunks, byte-identical to ours — down to
the two spaces realigning the `CASE_PROTO` backslash. Verified 2026-09-02.

Kept as the record of what `windows/scripts/patches/onnxruntime/003-dml-clangcl-compat.patch`
carries and when it can be dropped. The patch here applies clean at
`cc3da295e336`, but **do not send it**.

The two defects, for reference: `initializer.##Z()` pastes onto nothing (MSVC
drops the `##`, conforming preprocessors reject it), and `Dispatch` declares the
`std::array` bound as `uint32_t` where it is `size_t`.

**Instead:** drop the matching hunks from our local patch at the first ORT
release with #29741.
