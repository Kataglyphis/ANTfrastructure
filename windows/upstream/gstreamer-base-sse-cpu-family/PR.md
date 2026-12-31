# gst-plugins-base: gate have_sse/have_sse2 on cpu_family

| | |
|---|---|
| Target | `gstreamer/gstreamer` `main` — **GitLab MR** |
| Base | `29d877cf757c`, 2026-12-28 |
| Patch | [`0001-gst-plugins-base-gate-have_sse-have_sse2-on-cpu_fami.patch`](0001-gst-plugins-base-gate-have_sse-have_sse2-on-cpu_fami.patch), a plain diff |
| Gates | no AI-written text: the owner writes the commit message and the description |

Facts for the text:

- `have_sse41` checks `host_machine.cpu_family()`; `have_sse` and `have_sse2` do not.
- clang-cl accepts `/arch:SSE` and `/arch:SSE2` for aarch64, so both are true there and the x86 resampler is compiled.
- The error: `immintrin.h: error: "This header is only meant to be used on x86 and x64 architecture"`. On 1.29.2 it names
  `xmmintrin.h`.

## Checked

`main`'s own block in a small Meson 1.12.1 project, clang-cl 23.1.7, Windows targets:

| Target | `have_sse`, `have_sse2` on `main` | with the diff |
|---|---|---|
| aarch64 | true, true | false, false |
| x86_64 | false, false | false, false |

- Hit and fixed on our aarch64 cross lane (GStreamer 1.29.2, clang-cl 23.1.0). All of `main` was not built.
- No open MR for it (GitLab API, `have_sse`).
- The GNU branch changes nothing in practice: `-msse` already fails on aarch64. It follows `have_sse41`, which has the
  check in both branches.

After the release that has it: drop the `have_sse` patch (WM4).
