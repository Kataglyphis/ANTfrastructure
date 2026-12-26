# Licence staging: FFmpeg n9.1, x264, x265, dav1d, libvpl

Local staging for the FFmpeg source offer and its codec sources ([consumer-image-contract.md, The FFmpeg source offer](consumer-image-contract.md#the-ffmpeg-source-offer)). Nothing was uploaded, published or pushed, and the files sit outside the repo. The legal judgement stays with the owner. Facts as found on 2026-12-08.

## Pins and what they resolve to

Pins come from `linux/scripts/01-core/versions.env`. Upstream URLs come from `windows/scripts/build/`.

- FFmpeg n9.1. Pins: `FFMPEG_TAG_COMMIT=74e4393595cf2b5857f0da925c4e0dd74ea306e5` and `FFMPEG_SHA256=323e137b4e43ea88e7dd545105b7d48cdf76ff268633417a496aa297e1549cee`. The build fetches `github.com/FFmpeg/FFmpeg`, tag `n9.1`. The tag object `9d106a4c5a139fac2a62c349817017191217a9d8` peels to the pinned commit, and the tag tarball's decompressed stream hashes to `FFMPEG_SHA256`. `git.ffmpeg.org` resolves the same tag to the same commit. Matches.
- x264. Pins: `X264_MESON_BRANCH=164.3108-meson` and `X264_MESON_COMMIT=ecc833a37945073a779b42b1a9f20c4454a62fbb`. The build clones `gitlab.freedesktop.org/gstreamer/meson-ports/x264.git`, GStreamer's meson port, and checks HEAD against the pin. The branch tip is the pinned commit. Matches.
- x265 4.2. Pins: `X265_VERSION=4.2` and `X265_SHA256=40b1ea0453e0309f0eba934e0ddf533f8f6295966679e8894e8f1c1c8d5e1210`. The build downloads the release tarball `bitbucket.org/multicoreware/x265_git/downloads/x265_4.2.tar.gz` and checks its SHA-256. Tag `4.2` (object `e7a37608685a1ea61c59342cb19208d688928287`) peels to commit `e444744c03978c1fb4e037168967020cf2648427`. The tarball matches its pin. The tag tree differs in one generated file (see below).
- dav1d 1.4.1. Pins: `DAV1D_VERSION=1.4.1` and `DAV1D_SHA256=8d407dd5fe7986413c937b14e67f36aebd06e1fa5cfec679d10e548476f2d5f8`. The build downloads `download.videolan.org/pub/videolan/dav1d/1.4.1/dav1d-1.4.1.tar.xz` and checks its SHA-256. Tag `1.4.1` on `code.videolan.org/videolan/dav1d.git` (object `8e91f05f91f5bae0512ba57715ca343344cbfda8`) peels to commit `872e470ebf3e65b0b956f3a70329e885a2df1c2a`. Matches; the git archive has the same tree as the tarball.
- libvpl 2.17.0. Pins: `LIBVPL_VERSION=2.17.0` and `LIBVPL_SHA256=4de3e2faf1e8307fb282e4a43f443191810f6a6b0a484fffa7995ba1c814c6ec`. The build downloads `github.com/intel/libvpl/archive/refs/tags/v2.17.0.tar.gz` and checks the file's SHA-256. Tag `v2.17.0` (lightweight) on `github.com/intel/libvpl` is commit `d77f9195cf495b937631607333288fd917ae8939`. Matches; the git archive has the same tree as the tarball.

## Staged files

Path: `~/.claude/jobs/5e9b65a0/tmp/licence-staging/`, with one folder per component: `ffmpeg-n9.1/`, `x264-ecc833a3/`, `x265-4.2/`, `dav1d-1.4.1/` and `libvpl-2.17.0/`. Each folder has a `SHA256SUMS`; run `sha256sum -c SHA256SUMS` inside it.

- FFmpeg. `ffmpeg-n9.1.tar.gz` is the GitHub tag tarball that the build uses. `ffmpeg-n9.1-git-archive.tar.gz` is `git archive` of commit `74e43935`. Extracted, its tree matches the tarball file for file.
- x264. `x264-ecc833a37945073a779b42b1a9f20c4454a62fbb.tar.gz` is `git archive --prefix=x264-<commit>/` of the pinned commit, the same command the build runs. Extracted, its tree matches the clone file for file, without `.git`.
- x265. `x265_4.2.tar.gz` is the release tarball that the build uses. `x265-4.2-git-archive.tar.gz` is `git archive` of tag `4.2`. The two trees differ only in `x265Version.txt`. The tag's copy says `releasetag: 4.0` and `repositorychangeset: 6318f22`. The tarball's copy says `releasetag: 4.2` and `repositorychangeset: e444744`.
- dav1d. `dav1d-1.4.1.tar.xz` is the release tarball that the build uses. `dav1d-1.4.1-git-archive.tar.gz` is `git archive` of tag `1.4.1`. The trees match file for file.
- libvpl. `v2.17.0.tar.gz` is the tag archive that the build uses, under its own file name. `libvpl-2.17.0-git-archive.tar.gz` is `git archive` of tag `v2.17.0`. The trees match file for file.

Licence texts are copied verbatim from the top of each tree. The build's rule picks top-level files whose names start with licence, license, copying, copyright, notice or patents.

- FFmpeg: `COPYING.GPLv2`, `COPYING.GPLv3`, `COPYING.LGPLv2.1`, `COPYING.LGPLv3`, `LICENSE.md`.
- x264 and x265: `COPYING` each, the GPL v2 text.
- dav1d: `COPYING`, the two-clause BSD text.
- libvpl: `LICENSE`, the MIT text, and `third-party-programs.txt`: two third-party programs, Googletest (BSD-3-Clause) and OpenVINO Open Model Zoo. Shipped by owner decision, on branch `feat/libvpl-third-party-notice`.

## Licence identifiers as the build uses them

- FFmpeg: `GPL-3.0-or-later`, as `docs/deps/deps.json`, the curated SBOM and `docs/third-party-licenses.md` record it. The build passes `--enable-gpl --enable-version3`, and FFmpeg's configure turns on `gplv3` for that pair.
- x264: enabled by `--enable-libx264`. FFmpeg's `LICENSE.md` lists libx264 as GPL v2 and requires `--enable-gpl` for it. Sampled source headers (`x264.c`) read "either version 2 of the License, or (at your option) any later version".
- x265: enabled by `--enable-libx265`, with the same pattern. Sampled headers (`source/common/common.cpp`) read the same way. Its `readme.rst` also offers a commercial licence.
- dav1d: `BSD-2-Clause`. The README says "BSD 2-clause license", and `COPYING` has the two conditions.
- libvpl: `MIT`, as `LICENSE`, the README and the CMake SPDX tag say, and the hub's libvpl rows record it.
- The [native license catalogue](native-license-catalogue.md) has an entry with the texts for each of the four codec libraries. `docs/deps/deps.json` has no dav1d row. Its Windows FFmpeg rows list no x264 or x265 of their own. The Linux codec row (Ubuntu apt) reads `GPL-2.0-or-later AND LGPL-2.1-or-later`, and the Windows GStreamer subproject row names x264 as GPL.

## SHA-256 values

```
ffmpeg-n9.1/
8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643  COPYING.GPLv2
8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903  COPYING.GPLv3
246041b6ecf9bc32d718a62c57877c78b5eb397b6467e74ed7ae2626ab189c30  COPYING.LGPLv2.1
da7eabb7bafdf7d3ae5e9f223aa5bdc1eece45ac569dc21b3b037520b4464768  COPYING.LGPLv3
e6dc72d5665a1ebd6dcc841de59278dad4ca77ecc47b03f1064a55c3e9ea8bb8  LICENSE.md
2facccff7784373e35818da71e08e0452c6d5bb89cc2084f475305a71f3d67b5  ffmpeg-n9.1-git-archive.tar.gz
0ac7c9b9806b58eda00a528dcba316a2f33d291d949438900efa811d04b051bd  ffmpeg-n9.1.tar.gz
x264-ecc833a3/
32b1062f7da84967e7019d01ab805935caa7ab7321a7ced0e30ebe75e5df1670  COPYING
d21aeea129f1b6f48b72cf8d66f9eaa92df393ab94c8adbc502fc8683adc838c  x264-ecc833a37945073a779b42b1a9f20c4454a62fbb.tar.gz
x265-4.2/
d8afb1bcc7a2cfc603683b168d6987ef0a48e59e0da3693bf55c5d33b67e2b49  COPYING
3c2e13e4448d8a0efd41d2cf16df2a643985cefda245f0d5a1f17b4701e28eb9  x265-4.2-git-archive.tar.gz
40b1ea0453e0309f0eba934e0ddf533f8f6295966679e8894e8f1c1c8d5e1210  x265_4.2.tar.gz
dav1d-1.4.1/
b327887de263238deaa80c34cdd2ff3e0ba1d35db585ce14a37ce3e74ee389e9  COPYING
8d407dd5fe7986413c937b14e67f36aebd06e1fa5cfec679d10e548476f2d5f8  dav1d-1.4.1.tar.xz
8bfa3fd2153a79c1db70593e0cfbfd7cb506ffde7eb75807dda557868af8dfdd  dav1d-1.4.1-git-archive.tar.gz
libvpl-2.17.0/
bf1cfac2e2792b6e1e995ce103d70796aecaf2ec7e4c5fe5474f7acec7b4a677  LICENSE
e3c92992b1df02b467ac086d7d3730f4c1fc2c2a1f2c520657c4c9f2085305a3  third-party-programs.txt
4de3e2faf1e8307fb282e4a43f443191810f6a6b0a484fffa7995ba1c814c6ec  v2.17.0.tar.gz
f7c3f4c59d5c728db79055456e3a9f2fd334a35bb14f6cdaa2bb33c603069180  libvpl-2.17.0-git-archive.tar.gz
```

## What the owner still must judge

1. The identifiers above, and what linking GPL v2 x264 and x265 into a GPLv3 FFmpeg means for the package. The legal call is the owner's.
2. Which archive the offer carries: the build's archives (staged as primary) or the git archives (both staged). Only the x265 tag tree differs, in `x265Version.txt`.
3. Whether GPL parts may sit beside the MSVC runtime. The contract still lists this as open.
4. Hub pages: the Windows FFmpeg rows reuse the Linux build flags, which omit `--enable-libdav1d` and `--enable-libvpl` (both set in `Build-FfmpegCodecs.ps1`). They cite `git.ffmpeg.org`, not the GitHub tarball the Windows build downloads. The FFmpeg rows do not name the Windows x264 source.
5. x265 is also offered under a commercial licence. The build takes the GPL route.
