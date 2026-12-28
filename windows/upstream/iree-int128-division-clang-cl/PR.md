# [runtime] Avoid the 128-bit division under clang-cl

Filed as a draft: [iree#25575](https://github.com/iree-org/iree/pull/25575), branch `main`, base `28336c8`.

## Checked

- IREE v3.15.0, runtime only, clang-cl 23.1.7, amd64 and arm64: the link error before, none after.
- `main` at `28336c8`, clang-cl 22.1.3, x64 and arm64: `statistics_sink.c` and `model.c` compile to objects that
  need `__udivti3` before, and not after. No full link of `main`.
- No pull request found for it (`gh search prs`: `int128`, `__udivti3`).

After the release that has it: raise `IREE_VERSION` and drop `Get-IreeCompilerRtCmakeArgs` (WN25).
