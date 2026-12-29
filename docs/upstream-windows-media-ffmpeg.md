<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: FFmpeg and its codecs

This page tracks Windows FFmpeg and codec work. Use the
[filing checklist](upstream-windows-patches.md) before submitting anything. The register schema is
[defined here](patch-register.md), and the source records live in `docs/patches/windows-media.json`.
Mechanism-level proof is in this page's [FFmpeg evidence](#ffmpeg-evidence).

## FFmpeg/FFmpeg and its codecs

Pin: `FFMPEG_VERSION`. Repo: <https://github.com/FFmpeg/FFmpeg>; patches go to the
`ffmpeg-devel` list or <https://code.ffmpeg.org>.

<!-- generated:patch-register.windows-ffmpeg:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WM34](#ffmpegffmpeg-and-its-codecs) | FFmpeg/FFmpeg | `configure`: the MSYS `die` becomes a notice | `windows/scripts/patches/ffmpeg/001-allow-msys-builds.patch` | workaround | configure refuses an MSYS build | wont-file | n/a: local choice | keep local: upstream means it |
| [WM35](#wm35) | FFmpeg/FFmpeg | `config.mak` gives `makedef` `llvm-ar` and `llvm-nm` | `windows/scripts/build/Build-FfmpegFromSource.ps1::AR=llvm-ar NM=llvm-nm` | policy | else MSVC's `lib.exe` and `dumpbin.exe` run | wont-file; local toolchain selection; the empty-list check is separate record WM47 | n/a: local toolchain choice | keep local |
| [WM47](#wm47) | FFmpeg/FFmpeg | `makedef` empty export lists fail the DLL build | `windows/scripts/build/Build-FfmpegFromSource.ps1::grep -Hc` | workaround | upstream makedef exits 0 with no exports, so an empty DLL can look successful | not-filed; actual n9.1 script exits 0 with only EXPORTS for a real object with no matching symbol; master is byte-identical; local grep exits 1 | FFMPEG_VERSION at the first release whose makedef fails on an empty export list | owner reports the empty-list exit status to FFmpeg; keep the grep gate until fixed |
| [WM36](#wm36) | FFmpeg/FFmpeg | `-showIncludes` stripped from generated makefiles as a local generated-makefile policy | `windows/scripts/build/Build-FfmpegFromSource.ps1::-showIncludes` | policy | nothing is proven to break without this strip; the host retain-showIncludes variant produces normal objects and cache hits | wont-file; The shared wiring fixture strips both flags, but the scoped host A/B keeps -showIncludes green. No clean pinned FFmpeg without-strip build+artifact+runtime A/B exists; WM53 is independent. | n/a: local generated-makefile policy pending scoped proof | keep local; test clean pinned FFmpeg+sccache with -showIncludes retained and WM53's -options:strict strip still applied, then remove only this strip after green build + object/cache-artifact + runtime A/B |
| [WM53](#wm53) | llvm/llvm-project | `-options:strict` stripped because clang-cl misreads it as an output option | `windows/scripts/build/Build-FfmpegFromSource.ps1::-options:strict` | workaround | clang-cl can create `ptions:strict.obj` instead of the expected object; sccache then fails to zip outputs and the colon can become an NTFS alternate stream | filed; [llvm/llvm-project#92911](https://github.com/llvm/llvm-project/issues/92911) open; The open issue exactly reports clang-cl treating -options:strict as -o and requests special-casing; no fix is proven. The host fixture reproduces the missing expected object and alternate-stream artifact but is not the pinned toolchain. | LLVM_WINDOWS_VERSION and its resolved immutable Windows compiler artifact at a release verified to contain the clang-cl -options:strict parsing fix | keep local; revalidate pinned FFmpeg flag emission and LLVM/sccache behavior, then remove only this strip after clean pinned build + expected-object/NTFS-stream/cache artifact + runtime A/B; WM36 remains independent |
| [WM38](#wm38) | FFmpeg/FFmpeg | `VERSION` and `lib*.version` written by hand | `windows/scripts/build/Build-FfmpegFromSource.ps1::Set-FfmpegVersionFiles` | workaround | Git Bash's awk writes them empty; an image build without it failed on `Version: ..` | wont-file | n/a: local choice | keep local |
| [WM39](#ffmpegffmpeg-and-its-codecs) | FFmpeg/FFmpeg | MSYS `.pc` prefixes rewritten; import libs regenerated | `windows/scripts/build/Build-FfmpegFromSource.ps1::Set-FfmpegPackageConfigPaths`, `windows/scripts/build/Build-FfmpegFromSource.ps1::Install-FfmpegImportLibs` | workaround | consumers read MSYS paths | wont-file | n/a: local choice | keep local |
| [WM40](#wm40) | FFmpeg/nv-codec-headers | cloned by tag, no hash | `windows/scripts/build/Build-FfmpegFromSource.ps1::nv-codec-headers clone` | policy | nothing breaks; the fetch is unhashed | wont-file | n/a: local supply-chain policy | the owner reviews/rebases fix/nv-codec-commit and verifies clone identity/tests before integration; keep the current hash policy local |
| [WM41](#ffmpegffmpeg-and-its-codecs) | gstreamer/meson-ports/x264 | x264 built from GStreamer's meson fork | `windows/scripts/build/Build-FfmpegCodecs.ps1::X264_MESON_COMMIT` | policy | nothing breaks; one x264 for both | wont-file | n/a: local choice | keep local |
| [WM42](#ffmpegffmpeg-and-its-codecs) | FFmpeg/FFmpeg | codecs on the static CRT; `.a` renamed `.lib` | `windows/scripts/build/Build-FfmpegCodecs.ps1::Copy-CodecStaticLib` | policy | FFmpeg's msvc link cannot find `lib*.a` | wont-file | n/a: local choice | keep local |
| [WM43](#wm43) | Multicorewareinc/x265 | `CL=/w` silences x265's `-Wall` | `windows/scripts/build/Build-FfmpegCodecs.ps1::$env:CL = '/w'` | optimisation | nothing breaks; tens of thousands of warnings | wont-file | n/a: local choice | keep local |
| [WM44](#wm44) | Multicorewareinc/x265 | `x265.pc` gains `-ladvapi32` | `windows/scripts/build/Build-FfmpegCodecs.ps1::Add-CodecPcSystemLib -Pc (Join-Path $libDir 'pkgconfig\x265.pc') -Name 'advapi32'` | workaround | FFmpeg's link test misses `RegOpenKeyExA` | filed; [Multicorewareinc/x265#1102](https://github.com/Multicorewareinc/x265/issues/1102) draft; x265 merges only after the author signs its contributor agreement | X265_VERSION at the first release with the fix | the owner signs the x265 contributor agreement and marks #1102 ready for review |
| [WM45](#wm45) | intel/libvpl | `CMAKE_POLICY_DEFAULT_CMP0091=NEW` | `windows/scripts/build/Build-FfmpegCodecs.ps1::CMAKE_POLICY_DEFAULT_CMP0091=NEW` | workaround | libvpl's `/MT` option never applies | filed; [intel/libvpl#201](https://github.com/intel/libvpl/issues/201) open; #201 covers CMP0091 only; .pc prefix/system libs are split to WM51 | n/a: no upstream fix yet | address #201 review; keep WM51 independent until pkg-config/link A/B |
| [WM51](#wm51) | intel/libvpl | `.pc` prefix and `advapi32`/`ole32` system libs rewritten | `windows/scripts/build/Build-FfmpegCodecs.ps1::Set-CodecPcPrefix`, `windows/scripts/build/Build-FfmpegCodecs.ps1::Add-CodecPcSystemLib -Pc $vplPc` | workaround | the packaging rewrite changes consumer flags; no clean without-it pkg-config/link A/B exists | wont-file; local packaging policy; intel/libvpl#201 does not cover these edits and no scoped current-pin A/B exists | n/a: local packaging policy pending scoped proof | keep local; capture clean pkg-config and static-link A/B before narrowing or filing a separate upstream fix |

<!-- generated:patch-register.windows-ffmpeg:end -->

## FFmpeg evidence

- <a id="wm35"></a>WM35, tool selection: with `--toolchain=msvc`, configure names no `AR` or `NM`, so upstream's `makedef` would run MSVC's `lib.exe` and `dumpbin.exe`. Naming `llvm-ar` and `llvm-nm` in generated `config.mak` is our local toolchain choice. [FFmpeg#23591](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/23591)

- <a id="wm47"></a>WM47, empty exports: the actual [n9.1 `compat/windows/makedef`](https://github.com/FFmpeg/FFmpeg/blob/n9.1/compat/windows/makedef) printed only `EXPORTS` and exited 0 for a real object with no matching symbol; our `grep -Hc '^ '` check exited 1. The script is byte-identical on `master`, so the empty-list defect is not filed and the gate stays.

- <a id="wm36"></a>WM36, `-showIncludes` generated-makefile policy: clang-cl is detected as msvc and understands `-showIncludes`; the local `Remove-MakefileShowIncludes` strip is therefore separate from WM53. The host clang-cl 22.1.3 and isolated sccache 0.23.0 A/B keeps `-showIncludes` with exit 0, normal objects and cache hits. The `keep-options-strict` and `keep-both` arms exit -2 when sccache cannot zip the expected output. The failing probe has an empty `ptions` default stream and a 772-byte `strict.obj` alternate stream. This host fixture is not the effective pinned FFmpeg toolchain and proves no runtime behavior. No clean effective-pin build, object/cache-artifact and runtime A/B supports removing this strip. Keep it local; WM53 owns `-options:strict` independently. [`configure:5405`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/configure#L5405)

- <a id="wm53"></a>WM53, clang-cl `-options:strict`: the local strip works around clang-cl treating the flag as an output option, potentially creating `ptions:strict.obj` instead of the expected object and making sccache fail to zip outputs. Open [llvm/llvm-project#92911](https://github.com/llvm/llvm-project/issues/92911), by MisterDA, reports that exact misparsing and requests special-casing. It has zero comments and no proven fix, merge or containing release; the autoconf-archive PR301 cross-reference is unrelated. The host probe reproduces the empty `ptions` default stream and 772-byte `strict.obj` alternate stream, but is not the effective toolchain. Windows receives `LLVM_WINDOWS_VERSION` through `windows/Build-Buildkit.ps1` and `windows/Dockerfile.base`; canonical `linux/scripts/01-core/versions.env` is 23.1.8, while `windows/generated/versions.env` is stale at 23.1.7. Do not retire from `LLVM_RELEASE` alone. Retirement requires the resolved immutable Windows compiler artifact and a verified containing fix. No clean effective-pin build, expected-object, NTFS-stream, cache and FFmpeg-runtime A/B was reviewed. Keep the strip local; WM36 remains independent.

- <a id="wm38"></a>WM38, the version files: needed. Without them an image build ends with `Version: ..` in every `.pc` file.

- <a id="wm37"></a>WM37, `EXTRALIBS`: retired. The block wrote `EXTRALIBS-lib*`, which FFmpeg never reads; it links its own libraries
  through `FFLIBS` ([`common.mak:214`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/ffbuild/common.mak#L214)).

- <a id="wm43"></a>WM43, x265: x265 4.2, our pin, declares `cmake_minimum_required(VERSION 2.8.8...3.10)`, which CMake 4 accepts, so the policy minimum went; `Assert-X265CmakeCompatible` guards it. [x265 4.2 `CMakeLists.txt:14`](https://bitbucket.org/multicoreware/x265_git/src/4.2/source/CMakeLists.txt#lines-14)

- <a id="wm44"></a>WM44, `x265.pc`: x265 drops `-ladvapi32` from `Libs.private` on purpose, although the thread pool calls `RegOpenKeyExA` since 4.2. A static MSVC build of `master` fails to link with what `x265.pc` names, and links with the [draft](../windows/upstream/x265-pc-advapi32/PR.md). Our one-liner stays until a release has it. [`CMakeLists.txt:1441`](https://github.com/Multicorewareinc/x265/blob/39debe9af/source/CMakeLists.txt#L1441), [`threadpool.cpp:967`](https://github.com/Multicorewareinc/x265/blob/39debe9af/source/common/threadpool.cpp#L967)

- <a id="wm45"></a>WM45 owns only `CMAKE_POLICY_DEFAULT_CMP0091=NEW`: libvpl sets CMP0091 inside `if(MSVC)` before `project()`, where `MSVC` is empty. [libvpl#201](https://github.com/intel/libvpl/pull/201) covers this policy fix, not the independent `.pc` edits in [WM51](#wm51). [`CMakeLists.txt:7`](https://github.com/intel/libvpl/blob/ec718e8ede85/CMakeLists.txt#L7).

- <a id="wm40"></a>WM40, nv-codec-headers fetch: the audited tree still clone by `NV_CODEC_HEADERS_REF=n13.1.15.0` without a commit hash. Existing branch `fix/nv-codec-commit` at `e0dcb54ed710492d49892d70b7e9fedf12f8bc80` proposes `NV_CODEC_HEADERS_COMMIT=0a6fba9a2820628b8103464f4c8753ee05838baa`, but is not integrated. The owner must review/rebase it and verify clone identity/tests before integration; the current local hash policy stays.

- <a id="wm51"></a>WM51, libvpl pkg-config repair: `Build-FfmpegCodecs.ps1` calls `Set-CodecPcPrefix` and `Add-CodecPcSystemLib -Pc $vplPc -Name 'advapi32', 'ole32'` after the CMP0091 configure. Intel/libvpl#201 does not cover these edits. Keep them as local packaging policy until clean pkg-config and static-link A/B proves which, if any, are unnecessary or suitable for a separate upstream report.

