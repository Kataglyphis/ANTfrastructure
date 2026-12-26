<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# GPL-family parts in the Windows installers

Facts for the BACKLOG item on GPL parts beside the MSVC runtime. This page lists what the sources ship and where each file list is defined. It makes no licence judgement. Every licence point is marked for the owner in section 4.

Sources read: the hub at `origin/develop` e929864d3, and the consumers at their develop refs, read with `git show` and `ls-tree`: OxidANT 211a658, AccelerANTgine ac983db, OmniAccelerANT 2518acd, OrchestrANT 69b6935, BeschleunigerBallett 2a29047e. ObservANT has no clone; its packaging is in `scripts/windows/observant/` of OmniAccelerANT. ANThology 6c7c442 has no Windows installer definition. The AG and BB rows of section 2 and AG's staging facts in section 3 were read again at the CON350 port merges, AG 0387eb3 and BB 4bf44a5 (2026-12-22).

Rows 1 to 3 and 7 to 16 give the GPL-family part of the [native license catalogue](native-license-catalogue.md)'s answer, read from the shipped versions' own files. The catalogue also names the parts under other licences.

No release payload is held locally, so no binary was scanned for this page. Binary evidence is cited from BACKLOG (earlier scan) and from the [hub inventory](third-party-licenses.md#gpl-parts-beside-the-msvc-runtime-inventory), and is marked as cited.

## 1. Where the installer file lists are defined

Abbreviations: AG AccelerANTgine, Omni OmniAccelerANT, Orch OrchestrANT, Oxid OxidANT, BB BeschleunigerBallett, ObsA ObservANT. Paths without a repo name are in the hub.

| Consumer | Installers | Files beside the MSVC runtime are set by |
|---|---|---|
| Orch | ZIP, WiX MSI, MSIX of the Python app | `windows/scripts/python/New-PythonAppBundle.ps1`: `cv2\bin` (l. 135-144, `chain_opencv` true in `packaging/app.json`) and the VC++ closure into `runtime\` (l. 152-160). `New-PythonAppPackage.ps1` builds the ZIP, MSI and MSIX. The MSI takes every bundle file (`Get-WixPayloadFile` in `windows/scripts/modules/WindowsMsix.Common.psm1`). |
| AG | ZIP and WiX MSI on GPU (`cmake/CPackOptions.cmake` l. 49); NSIS and ZIP on CPU (CPack default, `cmake/CPackCommon.cmake` l. 656); MSIX | Hooks in `scripts/windows/modules/Accelerant.BuildHooks.psm1` that the hub's `Invoke-CmakeProductBuild.ps1` calls: `Get-AccelerantReleaseConfigureArgs` (l. 233) passes `package-dlls` as `KATAGLYPHIS_PACKAGE_DLL_DIR`, installed to `bin` by `CPackCommon.cmake` l. 195-206, and the release row's `PostBuild` hook `Complete-AccelerantReleaseBuild` (l. 258) fills it; MSIX staging `New-AccelerantMsixStage` (l. 350) |
| Omni | WiX MSI and MSIX | `scripts/windows/Package-OmniAccelerANT.ps1`: the MSI payload is every file of the app folder (`WindowsAppInstallers.Common.psm1`). `scripts/windows/Build-Windows.ps1` l. 581-609 fills the folder. |
| ObsA (in Omni) | WiX MSI and MSIX | `scripts/windows/observant/Package-ObservANT.ps1` l. 88-127 |
| Oxid | WiX MSI (`wix/main.wxs`), NSIS, MSIX, portable bundle | `scripts/windows/Build-Windows.ps1` steps "Stage GStreamer Plugins" (l. 197) and "Stage DLL Closure" (l. 215); `scripts/windows/Build-Windows.config.psd1` l. 8-12 |
| BB | NSIS, portable bundle, MSIX | The bundle step of the hub's `Invoke-CmakeProductBuild.ps1` (`Invoke-CmakeProductBundle`, `WindowsCMakeProduct.Common.psm1` l. 669) calls `New-PortableBundle` (`windows/scripts/modules/WindowsCrossBundle.Common.psm1` l. 198-243): the PE import closure of the install tree. BB's CMake adds no DLL install rule, and its hooks (`scripts/windows/modules/Ballett.BuildHooks.psm1`) add none to a package. |

## 2. GPL-family and LGPL-family entries (16)

Six entries are GPL-family (rows 1-6) and ten are LGPL-family (rows 7-16). "Ships in" gives the paths the sources name. Texts written as `texts/native/...` are in Omni's `scripts/licenses/`. Every row is a licence question for the owner.

| # | Component, licence as stated | Version | Ships in | Set by | Licence text shipped (per source) |
|---|---|---|---|---|---|
| 1 | FFmpeg DLLs (`av*`, `sw*`, `postproc*`). GPL-3.0-or-later: configured with `--enable-gpl --enable-version3`, without `--enable-nonfree` | Pin n9.1 (`linux/scripts/01-core/versions.env` l. 364). Payloads carry n9.0.2 (BACKLOG). | AG GPU: `bin\`, through `gstlibav.dll`. Orch: `runtime\Lib\site-packages\cv2\bin\`. | `windows/scripts/build/Build-FfmpegFromSource.ps1` l. 484-500; AG `Build-Windows.ps1` l. 579-590; `WindowsPythonApp.Common.psm1` l. 427-516 | AG GPU: GPL-3.0 text only, no source archive (inventory). Orch: the notice row links the GPL-3.0 text. The image's offer is copied when the image has it; otherwise the gate warns and passes (`WindowsSourceOffer.Common.psm1` l. 41-50). |
| 2 | x264, linked into `avcodec`. GPL-2.0-or-later | Branch 164.3108-meson, commit ecc833a3 (`versions.env` l. 487-488) | Inside the FFmpeg DLLs | `Build-FfmpegCodecs.ps1` l. 162-172 and 209 | None in the packages read. AG's inventory and Orch's notice name no x264. The catalogue has the text and gives it to every package whose rows come from it. |
| 3 | x265, linked into `avcodec`. GPL-2.0-or-later | 4.2 (`versions.env` l. 490) | Inside the FFmpeg DLLs | `Build-FfmpegCodecs.ps1` l. 174-192 | None, as row 2. |
| 4 | GCC runtime (libstdc++, libgcc_s, libgomp). GPL-3.0-or-later WITH GCC-exception-3.1 | Not stated | Linux rows only in the Omni and Orch notices. AG lists it with no platform. Windows presence not shown. | AG `components.json`; Orch notice l. 325-328 | Exception text named in the notices. No Windows file found. |
| 5 | FreeType, bundled in Pillow. FTL or GPL-2.0-or-later; used under the FTL (section 4, point 5) | 2.14.3 | Orch Windows wheels (Pillow 13.0.0), linked into `PIL\_imagingft` | Not in `THIRD-PARTY-NOTICES.txt`; its Pillow row (l. 164) says MIT-CMU. | The wheel's `licenses\LICENSE` holds both texts. |
| 6 | NumPy GCC runtime exception text (BACKLOG) | numpy 2.5.4 | `runtime\Lib\site-packages\numpy-2.5.4.dist-info\licenses\` | Notice row l. 114-123 lists BSD-3-Clause AND 0BSD AND MIT AND Zlib AND CC0-1.0, with no GPL term. | BACKLOG only. Not seen in the notices. |
| 7 | GStreamer core and plugins, including `gstlibav.dll`. LGPL-2.0-or-later, LGPL-2.1-or-later, LGPL-2.1-only and LGPL-2.0-only files, beside ones under other licences | `GSTREAMER_VERSION` 1.29.2 (`versions.env` l. 362) | AG: `bin\` (every `*.dll` of `C:\runtime\bin`) and `lib\gstreamer-1.0\`. Omni: every `*.dll` of `C:\runtime\bin` except ORT, DirectML and gstopencv, and 10 plugins in `lib\gstreamer-1.0\`. ObsA: a plugin subset and `libexec\gstreamer-1.0\gst-plugin-scanner.exe`. Oxid: 7 plugins in `lib\gstreamer-1.0\` when the exe imports `gstreamer-1.0-0.dll`. | AG `Build-Windows.ps1` l. 222-237 and 553-600; Omni l. 581-609; ObsA l. 88-106; Oxid `Build-Windows.config.psd1` l. 8-12; `WindowsMediaRuntime.Common.psm1` l. 146-185 | Omni: `texts/native/gstreamer/COPYING` (GStreamer 1.29.2). AG: GPL and LGPL texts sit in its repo (`packaging/third-party/texts/`); the install rule was not read. Oxid: none copied (`Add-ThirdPartyLicenses`, l. 58-68). Orch: GStreamer rows are Linux only. |
| 8 | GLib family (glib, gobject, gio, gmodule, gthread). LGPL-2.1-or-later | Not pinned separately (a GStreamer subproject) | Omni: a Windows pattern in `scripts/licenses/native-components.json`. AG: `bin\` if present in `C:\runtime\bin`. | GStreamer build subprojects (hub docs) | Omni: `texts/native/glib/LGPL-2.1-or-later.txt`. AG: none found in the shipping code. |
| 9 | proxy-libintl (`intl-8.dll`), not GNU gettext. LGPL-2.0-or-later | 0.5 | Omni: `intl-8.dll` pattern | GStreamer subproject | Omni: `texts/native/proxy-libintl/COPYING` |
| 10 | libnice (`nice-10.dll`; gstnice plugin). MPL-1.1 OR LGPL-2.1-only; used under LGPL-2.1 (section 4, point 5) | 0.1.23 | Omni: `nice-10.dll`. AG and ObsA: `gstnice.dll` in their plugin lists. | GStreamer subproject | Omni: COPYING, COPYING.LGPL and COPYING.MPL |
| 11 | LAME (`mp3lame-0.dll`). LGPL-2.0-or-later, and LGPL-2.1-or-later for its ReplayGain analysis | 3.100 | Omni: pattern | GStreamer's wrap file `lame.wrap` | Omni: `lame/copyright`, a Debian copyright file |
| 12 | libsoup (`soup-3.0-0.dll`). LGPL-2.0-or-later, and LGPL-2.1-or-later for its WebSocket code | 3.6.5 | Omni: pattern | GStreamer's wrap file `libsoup.wrap` | Omni: `libsoup/COPYING` |
| 13 | libmicrodns (`microdns.dll`). LGPL-2.1-or-later | 0.2.0 | Omni: pattern | GStreamer's wrap file `microdns.wrap` | Omni: `libmicrodns/COPYING` |
| 14 | JSON-GLib (`json-glib-1.0-0.dll`). LGPL-2.1-or-later | 1.10.8 | Omni: pattern | GStreamer's wrap file `json-glib.wrap` | Omni: `json-glib/LGPL-2.1-or-later.txt` |
| 15 | GdkPixbuf (`gdk_pixbuf-2.0-0.dll`). LGPL-2.1-or-later | 2.44.6 | Omni: pattern | `Build-GstreamerFromSource.ps1` l. 122 (`gdk-pixbuf=enabled`) | Omni: `gdk-pixbuf/COPYING` |
| 16 | GNU libiconv (`iconv*.dll`). LGPL-2.0-or-later | None on Windows | Omni: pattern; no released Windows package holds the file | No hub script and no GStreamer wrap file brings it | Omni: `libiconv/COPYING.LIB` |

Not counted, because not GPL-family: MPL-2.0 for the rswebrtc and rsrtp plugins (AG and ObsA lists) and for tqdm (Orch, Windows rows). NSIS's LZMA stub is CPL-1.0; the hub sets `CPACK_NSIS_COMPRESSOR` to zlib (`CPackCommon.cmake` l. 791). DirectML, CUDA, cuDNN, ONNX Runtime and OpenCV are not GPL-family.

## 3. Facts about the staging

- AG `Copy-BuildMediaRuntime` (`Accelerant.BuildHooks.psm1` l. 113, called by `Complete-AccelerantReleaseBuild`) has no variant check. It copies every `*.dll` of the GStreamer bin and the chain ONNX Runtime directories, "by directory, not name list" (`WindowsMediaRuntime.Common.psm1` l. 146-185). Which DLLs those are depends on the image, and no repo holds the image.
- AG FFmpeg DLLs reach `package-dlls` only through `gstlibav.dll` (`$search += $ffmpegBin`, `Accelerant.BuildHooks.psm1` l. 282). No step found copies FFmpeg DLLs into `C:\runtime\bin`. FFmpeg installs to `C:\runtime\ffmpeg\bin` (`Build-FfmpegFromSource.ps1` l. 26-27).
- OpenCV is built with `WITH_FFMPEG=ON` and `WITH_GSTREAMER=ON` (`Build-OpencvFromSource.ps1` l. 153). The `cv2` closure search includes `C:\runtime\bin` (`WindowsPythonApp.Common.psm1` l. 449-456). Orch's notice names no Windows GStreamer or GLib file, so the sources do not settle whether `cv2\bin` holds GStreamer DLLs.
- `Assert-PackageSourceOffer` is called only by `New-PythonAppPackage.ps1` (l. 98, 124, 184). No consumer repo references the source-offer gate, and `New-PortableBundle` does not call it.
- FFmpeg version: `FFMPEG_VERSION` defaults to n9.1 in `Build-FfmpegFromSource.ps1` l. 24 and in `versions.env`. The script's own comments still say n9.0.2 (l. 156, 172). The earlier scan's payloads carry n9.0.2 (BACKLOG).
- Arm64: `Build-FfmpegCodecs.ps1` l. 19 says dav1d, x264, x265 and libvpl are amd64-only, and that GStreamer's own dav1d and x264 plugins still ship on arm64. No arm64 plugin list read names them.
- Record drift: BACKLOG gives BeschleunigerBallett 1.6.0 in one entry and 1.7.1 in another. The AG and BB checkouts are on `feat/hub-fuzztest-module`. AG's Windows paths there match develop. BB's Windows scripts differ, so develop was read.

## 4. What the owner must judge

1. **Owner:** whether GPL-family DLLs (rows 1-3) may sit beside the MSVC runtime in each installer type. BACKLOG keeps the legal question open.
2. **Owner:** the recorded owner decision says every package carrying the image's FFmpeg ships the FFmpeg, x264 and x265 texts and a source offer for the exact revisions. The sources show: AG GPU carries FFmpeg's GPL-3.0 text only (inventory); neither notice has an x264 or x265 row; the offer gate runs only on the Python path. The catalogue brings both texts to a package that takes its rows from it. The source offer stays open.
3. **Owner:** which FFmpeg revision the texts and the source offer must match. The pin is n9.1; the shipped payloads carry n9.0.2.
4. **Owner:** whether the CPack, NSIS, portable and MSIX paths should get the same source-offer check as the Python path.
5. Settled by the owner (date in BACKLOG): row 10 (libnice) is used under LGPL-2.1, row 5 (FreeType) under the FreeType License. Both texts of each keep shipping: libnice's from the catalogue, FreeType's in Pillow's own license file.
6. Settled: the LGPL versions of rows 7 and 9 are what the shipped files say. A package that takes its rows from the catalogue carries the texts too.
7. Settled: rows 11 to 14 come with GStreamer's build, through its wrap files, and Omni's Windows package holds them. Row 16 does not ship on Windows.
8. **Owner:** rows 4 and 6. Whether the GCC runtime and the NumPy text ship on Windows. No Windows file was found in the sources read.
9. **Owner:** which obligations the shipped LGPL DLLs (rows 7-16) carry beyond their texts.
10. **Owner:** arm64, and whether GStreamer's own x264 plugin ships there (section 3).
11. **Owner:** whether a carried MSVC runtime notice meets the terms. The hub docs say the "agree to terms" question is not settled (`third-party-licenses.md#the-msvc-runtime-notice`).
12. **Owner:** whether the MPL-2.0 items listed under section 2 need the same review. They are outside the request and are listed only.
13. **Owner:** Intel's IPP beside the GPL build of FFmpeg. OpenCV's x64 builds, for Windows and for Linux, link Intel's Integrated Performance Primitives 2026.1.0 (`Build-OpencvFromSource.ps1` l. 143-146, `build-opencv.sh` l. 35). They also use the FFmpeg of row 1. IPP comes as a binary under the Intel Simplified Software License of October 2022. That license allows redistribution of the unmodified binary with its notice and terms, and forbids reverse engineering. IPP stays in the build. Whether the two may be passed on together is open. The [catalogue](native-license-catalogue.md)'s OpenCV entry holds Intel's text and terms. The arm64 builds have no IPP.

## 5. Not checked

- No binary was inspected. Binary evidence is cited from BACKLOG and the hub inventory, not re-read.
- The contents of `C:\runtime` in the images are not in any repo.
- ObservANT's own repository (not cloned), Linux packages and Android packages.
