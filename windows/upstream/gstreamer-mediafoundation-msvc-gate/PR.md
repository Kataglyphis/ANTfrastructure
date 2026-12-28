# mediafoundation: only detect winapi_app with msvc

| | |
|---|---|
| Target | `gstreamer/gstreamer` `main` — **GitLab MR** |
| Base | `29d877cf757c`, 2026-12-28 |
| Patch | [`0001-mediafoundation-only-detect-winapi_app-with-msvc.patch`](0001-mediafoundation-only-detect-winapi_app-with-msvc.patch), a plain diff |
| Gates | no AI-written text: the owner writes the commit message and the description |

Facts for the text:

- `gst-libs/gst/winrt/meson.build:21` leaves for every compiler but `msvc`, so `gstwinrt_dep` is never found with clang-cl.
- `mediafoundation` has no such check. A desktop toolchain reports the APP partition too, so `winapi_app` is true.
- The error: `The mediafoundation plugin was enabled explicitly, but GstWinRt library is unavailable`. With `auto` the
  plugin leaves the build without a message.

## Checked

- Both conditions stand on `main` as described, and the diff applies.
- With clang-cl on 1.29.2, `-Dgst-plugins-bad:mediafoundation=enabled` fails at configure without the change and builds the
  desktop plugin with it. `main` was not built.
- No open MR for it (GitLab API, `winapi_app`).
- MinGW has the same difference by reading; it was not tested.

After the release that has it: drop `Invoke-GstMediaFoundationPatch` (WM3).
