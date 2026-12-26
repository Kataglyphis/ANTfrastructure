# stund: include io.h on Windows

| | |
|---|---|
| Target | `libnice/libnice` `master` — **GitLab MR** |
| Base | `340219ebae14`, 2026-12-26 |
| Patch | [`0001-libnice-stund-io-h.patch`](0001-libnice-stund-io-h.patch), a plain diff |
| Gates | the owner writes the text, as for GStreamer |

Facts for the text:

- The error: `stund.c(178,3): error: call to undeclared function '_close'`, with clang-cl.
- The cause: without `unistd.h` the file maps `close` to `_close`, which `io.h` declares.
- The argument is a socket, so `closesocket` may be the better fix. Offer both.

## Checked

- libnice 0.1.23 in GStreamer 1.29.2, clang-cl 23.1.7: fails without `io.h`, and `stund.exe` links with the diff alone.
- Not rebuilt against `master`.
- No MR found for it (GitLab API, `stund`).

After GStreamer's wrap has it: drop `-FIio.h` and the shim (WM46).
