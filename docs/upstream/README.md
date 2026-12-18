# Prepared upstream submissions

**Nothing here has been posted. Do not post anything without the owner saying so.**

`../upstreamable-patches.md` is the register: every local third-party change,
graded, with the message to send where one is ready. This directory holds the
artefacts that are too big to inline there. The Windows lane's register is
[`../upstream-windows-patches.md`](../upstream-windows-patches.md); its two
issue drafts below live here too.

## Contents

| file | what it is |
| --- | --- |
| `hcsshim-lost-shutdown-notification-issue.md` | Windows lane, unrelated to the Linux register |
| `windows-containers-lsm-session-event-hang.md` | Windows lane, the container boot hang (filed as microsoft/Windows-Containers#647, closed: fixed by the host update) |

The two staged OpenCV FFmpeg 8 commits are gone: OpenCV 5.1.0 carries them upstream
(opencv#30513), so the port they were staged for is moot
([`../upstreamable-patches.md`](../upstreamable-patches.md) entry 2).
