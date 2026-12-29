# gst/parse: pass --nounistd to flex under clang-cl

| | |
|---|---|
| Target | `gstreamer/gstreamer` `main` — **GitLab MR** |
| Base | `29d877cf757c`, 2026-12-28 |
| Patch | [`0001-gstreamer-flex-nounistd-clang-cl.patch`](0001-gstreamer-flex-nounistd-clang-cl.patch), a plain diff |
| Gates | no AI-written text: the owner writes the commit message and the description |

Facts for the text:

- The error: `lex.priv_gst_parse_yy.c: fatal error: 'unistd.h' file not found`, the same for `parse_lex.h`.
- The cause: meson's compiler id is `clang-cl`, not `msvc`. `get_argument_syntax()` is `msvc` for both.

## Checked

- GStreamer 1.29.2, clang-cl 23.1.7: both files fail without `unistd.h`, and compile with the diff alone.
- Meson 1.12.1 reports the id `clang-cl` and the syntax `msvc` for clang-cl 23.1.7.
- The diff applies to `main`; `main` was not built.
- No MR found for it (GitLab API, `nounistd`).

After the release that has it: drop `-DYY_NO_UNISTD_H` (WM13).
