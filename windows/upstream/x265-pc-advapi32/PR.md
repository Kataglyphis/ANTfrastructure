# x265.pc: name advapi32 on Windows

| | |
|---|---|
| Target | `Multicorewareinc/x265` `master` on GitHub; filed, see [the index](../README.md#filed) |
| Base | `39debe9af`, 2026-12-21 |
| Patch | [`0001-x265-pc-advapi32.patch`](0001-x265-pc-advapi32.patch), a plain diff |
| Gates | x265 merges only under its contributor agreement (`CONTRIBUTING.md`); the author accepted it by e-mail, the agreement's way without a signature |

x265 moved from Bitbucket to GitHub in 2026-04. Bitbucket's `master` is 347 commits behind, and its pull requests get no
answer.

## Checked

`master`, static, 8-bit, without assembler; a small program linked with exactly what `x265.pc` names:

| Compiler | `Libs.private` before | Link before | After the diff |
|---|---|---|---|
| MSVC 14.52 | empty | three registry functions missing | links and runs |
| clang-cl 23.1.7 | empty | three registry functions missing | links and runs |
| MinGW GCC 13.2 | GCC's libraries | not run | the same `Libs.private` |

- No other pull request or issue names it (GitHub search).
- Not checked: the assembler, 10-bit, 12-bit and multilib builds.

After the release that has it: drop the `advapi32` line for `x265.pc` in `Build-FfmpegCodecs.ps1` (WM44).
