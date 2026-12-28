# x265.pc: name advapi32 on Windows

| | |
|---|---|
| Target | `multicoreware/x265_git` `master`, a Bitbucket pull request |
| Base | `b81f650e21e8`, 2026-06-23 |
| Patch | [`0001-x265-pc-advapi32.patch`](0001-x265-pc-advapi32.patch), a plain diff |
| Gates | a Bitbucket account; the source tree names no contribution rules, and the wiki could not be read |

Proposed text:

> **CMake: name advapi32 in x265.pc for MSVC and clang-cl**
>
> Since c8bbc61b0, `common/threadpool.cpp` reads the CPU frequency from the registry. A program that links the static
> library with the flags from `x265.pc` fails with an unresolved `RegOpenKeyExA`, `RegQueryValueExA` and `RegCloseKey`,
> because `Libs.private` is empty. MinGW links advapi32 by default, so its `x265.pc` stays as it is.

## Checked

`master` with MSVC 14.52, static, without assembler; a small program linked with exactly what `x265.pc` names:

| | `Libs.private` | Link |
|---|---|---|
| `master` | empty | fails, three unresolved symbols |
| with the diff | `-ladvapi32` | links and runs |

- MinGW GCC: `Libs.private` is the same before and after.
- Open pull requests: none for advapi32. #37 and #45 change the same block and have waited since 2025-08 and 2026-01.
- Not checked: clang-cl on `master`, and the assembler build.

After the release that has it: drop the `advapi32` line for `x265.pc` in `Build-FfmpegCodecs.ps1` (WM44).
