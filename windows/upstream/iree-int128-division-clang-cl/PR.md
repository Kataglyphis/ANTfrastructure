# [runtime] Avoid the 128-bit division under clang-cl

| | |
|---|---|
| Target | `iree-org/iree` `main` — GitHub PR |
| Base | `48232067cb37`, 2026-12-26 |
| Patch | [`0001-iree-int128-division-clang-cl.patch`](0001-iree-int128-division-clang-cl.patch), a plain diff |
| Gates | Google CLA · **DCO**: commit with `-s` |

Description:

> clang-cl defines `__SIZEOF_INT128__`, but nothing on the MSVC link line provides `__udivti3`, so
> `iree-profile.exe` fails to link:
>
>     lld-link: error: undefined symbol: __udivti3
>
> Use the existing 64-bit fallback when `_MSC_VER` is defined.

## Checked

- IREE v3.15.0, runtime only, clang-cl 23.1.7, amd64 and arm64: the link error before, none after.
- `main` at `28336c8`, clang-cl 22.1.3, x64 and arm64: `statistics_sink.c` and `model.c` compile to objects that
  need `__udivti3` before, and not after. No full link of `main`.
- No pull request found for it (`gh search prs`: `int128`, `__udivti3`).

After the release that has it: raise `IREE_VERSION` and drop `Get-IreeCompilerRtCmakeArgs` (WN25).
