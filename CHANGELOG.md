# Changelog

> **Older entries** are archived, newest archive first:
> [`2026-11-15 … 2026-11-17`](docs/changelog-archive-2026-11-17.md) ·
> [`2026-11-13 … 2026-11-14`](docs/changelog-archive-2026-11-14.md) ·
> [`2026-11-07 … 2026-11-12`](docs/changelog-archive-2026-11-12.md) ·
> [`2026-11-05 … 2026-11-06`](docs/changelog-archive-2026-11-06.md) ·
> [`2026-11-05`](docs/changelog-archive-2026-11-05.md) ·
> [`2026-10-23 … 2026-11-04`](docs/changelog-archive-2026-11-04.md) ·
> [`2026-10-20 … 2026-10-22`](docs/changelog-archive-2026-10-22.md) ·
> [`2026-10-19`](docs/changelog-archive-2026-10-19.md) ·
> [`2026-10-13 … 2026-10-18`](docs/changelog-archive-2026-10-18.md) ·
> [`2026-10-08 … 2026-10-12`](docs/changelog-archive-2026-10-12.md) ·
> [`2026-10-01 … 2026-10-07`](docs/changelog-archive-2026-10-07.md) ·
> [`2026-09-22 … 2026-09-30`](docs/changelog-archive-2026-09-30.md) ·
> [`2026-09-08 … 2026-09-21`](docs/changelog-archive-2026-09-21.md) ·
> [`2026-08-29 … 2026-09-07`](docs/changelog-archive-2026-09-07.md) ·
> [`2026-08-14 … 2026-08-28`](docs/changelog-archive-2026-08-28.md) ·
> [`through 2026-08-13`](docs/changelog-archive-2026-08-13.md).
> Archive when this file passes ~700 lines; never delete. Cut on a DATE boundary.

## 2026-12-08 — The media and package images ship the DEB scanner's dynsym module

- `python_app_deb_dynsym.py` is in the media and package images beside the DEB scanner. The scanner imported it
  from 2026-12-07 and no image copied it, so both stages failed on import. `test-image-script-imports.sh` now
  checks that every top-level sibling import of a copied or mounted script ships beside it.
- The import test has no shebang: its wrapper runs it with python3, and ruff's EXE001 rejects a shebang on a file that is not executable.
- The runtime repair profile pins the reviewed bytes of `linux/Dockerfile.package`. The dynsym COPY changed them, so the pin
  is rebound to the reviewed bytes and `gpu-source-profile` passes on develop again.

## 2026-12-08 — Flet's desktop and web client builds in the Windows x64 image

- CON102: `windows/scripts/build/Install-FletClient.ps1` builds Flet's `client/` on the image's Flutter, the Windows twin of `install-flet-client.sh`: the pinned source, the shared core-only trim and lock, `flutter build windows` and `web`, and a PE check of `flet.exe`. The final RUN of `windows/Dockerfile` runs it for amd64 and sets `FLET_VIEW_PATH` and `FLET_WEB_PATH`; it shares the NSIS RUN, so the image gains no layer.
- `FletClient.Install.Tests.ps1` covers the builder's helpers offline: the target and host check, the pins, the pinned source, the build over fakes with its PE check, the publish step and the RUN's wiring. Removing the PE guard fails it. The Windows build itself is unproven here: the dev host has no Visual Studio and no image was built.
- `Save-PinnedTarball.ps1` is the one download, pin check and tar unpack of `Build-TargetSdistWheel.ps1` and `Install-FletClient.ps1`. The sdist keeps its tar extraction.
- Open: the windows-11-arm client, and its path into `:winarm64`; the riscv64 client waits on the riscv64 engine (CON70).

## 2026-12-08 — Stager runtime receipts, the onnxinference smoke, GenieX, and two closures

- CON306: `stage-ort-web.py` refuses an asyncify or jspi build without its runtime receipt, and a cpu or jsep build whose receipt names one. Two mutants hold both rules.
- CON198 (CPU leg): `06-packaging/smoke-onnxinference.sh` runs real frames through the enabled `onnxinference` element on the local amd64 image, 3 of 3 frames out. It is not in a build gate yet.
- CON301 (Linux part): GenieX CLI 0.12.2, CPU build, sha256-pinned in the arm64 wrapper image, with its licence record and a static install test.
- CON280: the three ONNX Runtime mirror repositories exist and are public, and each holds its pinned commit. `onnxruntime-genai` also has tag `v0.19.0`. `onnxruntime` has `v1.31.1` at the pin, created by hand; its first push was rejected by the server, and a batched retry filled it.
- CON263, harness in source (open): `linux/scripts/local-proof/bench-torch-cpu.py` times numpy and torch matmul and torch conv2d on pinned, idle cores, and refuses any torch but the `versions.env` pin. The reference run and the chain-torch run are open.
- CON104, Linux part (open): `packaging/app.json`'s `flet_client` key bundles the image's Flet desktop client with its licence texts. The GTK 3 closure ships with its LGPL-2, LGPL-2.1 and LGPL-3 texts and the four GSettings schemas. The licence notes in the footers and `docs/third-party-licenses.md` now say so. Open: gdk-pixbuf loaders, a display start, an image build, the Windows side.
- CON104, GCC libraries: the GTK closure's notices name the GPL-2 and GPL-3 texts and the GCC Runtime Library
  Exception 3.1, cut from the copyright file. `verify` refuses a copyright that names the exception without its
  text, and a bare GPL mention with no version.
- CON345: the pre-commit mutation sample is chosen by the staged changed lines, not by target file. A mutant is sampled when its `find` lies on a changed line; the cap (16) and the newest-first order are unchanged. Six hook mutants added.
- CON344, closed by owner decision: the `esp`/`package` row in `code-dupes.allow` stays. It is the test-runtimes cache mount, repeated in six RUN units. `esp`/`slim` has no row and measures 9 shingles, under the threshold of 10.
- The Saturday 2026-12-05 drift check and NAS backup: the owner checked both on 2026-12-08, and both are green and complete.

## 2026-12-08 — Live-site mutants run only the section that kills them

- `test-check-live-site.sh` is 34 `_section_<name>` functions, picked with `-k <name>`. The unfiltered run is
  unchanged: 73 assertions, and the same 44 distinct node invocations as before (repeated identical runs now happen once).
- `mutations.json`: each of the 27 `live-site.*` mutants names the section that catches it (19 picks). A pick that
  misses survives, so a wrong name turns the gate red.
- On one shared host with `--jobs 1`, the 27 took 2187 s before and 172 to 173 s after (three runs), with the same
  verdicts: all 27 bite. Shard 0 of 9, predicted serial load: 4136.5 s before, 3975.9 s after. The old table costed
  the 27 as one 1635 s command on that shard; now they spread over six shards.
- `mutation-costs.json` drops the whole-suite row and adds 19 measured rows (median of three runs). Refresh them from
  a green CI log ([the shard plan](docs/code-quality-tooling.md#the-shard-plan)).

## 2026-12-08 — The riscv64 default refusal is withdrawn; media keeps sdk (CON70, owner decision)

- `default_handoff_profile.py`, `default_media_launch.py`: no riscv64 refusal. riscv64 default Media selects on the
  SDK parent, as amd64 and arm64 do; `webgpu_media_lanes.py` expects `sdk` for every default lane.
- `stage-defs.sh`: `CROSS_STAGE_PARENT_ARCH_MAP` is empty again. riscv64 media's parent is `sdk`; `flutter` stands
  beside media on riscv64.
- `test-default-handoff.sh` asserts the default Media export parent on amd64, arm64 and riscv64, which is what the
  `default-handoff-sdk-parent` mutant changes.
- Not proven: no engine build and no chain run. The riscv64 default Media no longer waits for a flutter parent proof.

## 2026-12-08 — The riscv64 chain edge: media builds FROM flutter (CON70, step 1)

- `stage-defs.sh`: `flutter` joins the default chain after `sdk` and runs on riscv64 only (`CROSS_STAGE_ARCHES`).
  riscv64 media's parent is `flutter` through `CROSS_STAGE_PARENT_ARCH_MAP`; `cross_stage_parent` takes an arch.
  The nvidia and rocm variant graphs have no flutter stage and keep their parents.
- The per-arch pipeline, verify, describe and ancestry walks take the arch, so the amd64 and arm64 lanes never
  run a flutter stage. `cross_stage_run` refuses a stage on an arch it does not run on.
- The local default handoff (`default_handoff_profile.py`, `default_media_launch.py`) refuses riscv64 Media until
  a flutter parent proof exists. Its riscv64 export test is now that refusal, so the `passed-native-default-riscv64`
  status is gone.
- Proof: plan dumps at HEAD and in the tree agree byte for byte for amd64, arm64, nvidia and rocm. On amd64 and
  arm64 the only difference is the raw `CROSS_STAGE_ORDER` array, which now lists `flutter`; the stages that run
  are unchanged. riscv64 gains the flutter stage, and its media parent changes to it.
- Suites green: `test-stage-defs`, `test-gpu-variant`, `test-ancestry`, `test-arch-pipeline`, `test-chain-lifecycle`,
  `test-disk-guard`, `test-riscv64-flutter-engine`, `webgpu_media_lane_tests.py`, `default_handoff_tests.py`,
  `script_context_tests.py`. Gates green: shellcheck ratchet, comment size, copy coverage, code dupes.
- Not proven: no chain run has built the flutter stage, and no riscv64 media image built on it exists. The engine
  build has not run.

## 2026-12-08 — The riscv64 engine builder, its static smoke and a unit suite (CON70, step 2)

- `05-frameworks/flutter/build-riscv64-engine.sh` builds the engine from `FLUTTER_RISCV64_MAIN_COMMIT`:
  a checkout at that commit, depot_tools at the DEPS pin, gn with upstream's riscv64 arguments minus
  `--rbe`, and ninja on the targets that produce the archives. It publishes them in the layout the flutter tool reads.
- `linux/Dockerfile.flutter`: the riscv64 branch runs the builder and the smoke check. amd64 and arm64
  take a no-op branch; the scripts are bind-mounted, not copied, so no image gains a file.
- `test-riscv64-flutter-engine.sh`: the pin parser, the gn arguments, the target lists, the archive
  layout, the install guard and the smoke check. Six broken guards each turn it red.
- Held: the chain edge `sdk → flutter → media`. The default media proofs name `sdk` as media's parent,
  and that edge needs a proof design first. Not verified: the engine build, the smoke on a real build,
  image size.

## 2026-12-08 — Copied blocks shared (code-dupes, 6 → 1)

- The Googletest archive check and tar extraction, the recorded-shim check and the ROCm extraction share `Test-FileSha256` and `Invoke-SystemTarExtract` in `WindowsScripts.Shared.psm1`. Off Windows the extraction calls the PATH `tar`, as before.
- The badge test's refusal checks go through one `_refused` helper; the Googletest case table is one `-ForEach` test.
- The ESP add-on's smoke step copies its scripts into the gate stage and drops a mirror secret that the smoke never reads. Its install step drops variables the script already defaults.
- One copied block stays as an owner-authorized exception (budget 17 in `code-dupes.allow`): the ESP install step and the package's flet-build step share their Dockerfile mount line. Docker cannot share a RUN across stages.

## 2026-12-08 — WebKit out of Playwright again (CON312)

- The owner's answer in the prompts governs: WebKit is out, Firefox stays. This reverses the WebKit part of PR #608.
- The installer, its test, `PLAYWRIGHT_WEBKIT_*` in `tool-pins.env`, the `playwright` contract probe and `flutter_capture_console_errors.py --engine webkit` drop WebKit. A caller that passes `--engine webkit` now fails at argument parsing.
- Not proved in an image yet: the next chain's `OK playwright` on amd64 and arm64.

## 2026-12-08 — The ESP toolchains move to the add-on `:latest-esp` (CON309)

- `Dockerfile.package` no longer installs espup, Xtensa Rust, espflash or ESP-IDF. `Dockerfile.esp` installs them, FROM the published `:latest`.
- `build-addon-image.sh --addon esp` builds amd64 and arm64, and `smoke-esp-image.sh` runs as uid 1001. `build-slim-image.sh` is the same builder under the slim name.
- `CROSS_ESP_IMAGE=1` builds it in the chain, opt-in. `test-addon-image.sh` passes 7 assertions.
- Not proved in an image yet: the next chain's `OK esp32` on amd64 and arm64.

## 2026-12-08 — googletest's source in the Windows images (CON335)

- `windows/Dockerfile` installs the pinned googletest source at `C:\opt\googletest` and sets `GOOGLETEST_SOURCE_DIR`,
  in the NSIS step's RUN. `Install-PinnedGoogletest.ps1` downloads it and checks its SHA-256 against `tool-pins.env`.
- `WindowsGoogletest.Common.Tests.ps1`: 4 Pester tests, offline, passing on the image's pwsh.

## 2026-12-08 — WebKit for Playwright in the image (CON312)

- `install-playwright-browsers.sh` installs Playwright's WebKit build for Ubuntu 26.04 (revision 2388, pinned with
  its SHA-256s in `tool-pins.env`) beside Firefox; `playwright install-deps webkit` puts the distro GStreamer beside
  the image's own GStreamer. The contract row `playwright` launches WebKit too.
- Proof: the installer ran unmodified in a container from `:latest` on amd64 with live downloads; WebKit and Firefox
  each rendered a page. `test-install-playwright-browsers.sh` covers the WebKit asset names, the unpacking and a
  wheel that wants another revision (20 assertions).

## 2026-12-07 — The Linux images build Flet's desktop and web client on FLUTTER_VERSION (CON102)

- `06-packaging/install-flet-client.sh` builds Flet's `client/` at `FLET_BUILD_VERSION` in the package stage,
  on amd64 and arm64: `flutter build linux` into `$FLET_VIEW_PATH`, `flutter build web --wasm` into `$FLET_WEB_PATH`.
  riscv64 records `.flet-client-off` (CON70).
- `flet-client-trim.py` drops every extension from `pubspec.yaml` and `main.dart` and refuses a client whose two
  files disagree. The source archive is pinned by `FLET_CLIENT_SOURCE_SHA256`, and its packages by
  `flet-client.pubspec.lock`, which `pub get --enforce-lockfile` holds.
- Contract row `flet-client` checks the stamp against `FLET_BUILD_VERSION` and `FLUTTER_VERSION`, that the client's
  libraries resolve, and that the web client is there. `deps.json` lists the client and its MPL-2.0 packages.
- Run by hand on `:latest` amd64: the installer built both clients, and a Flet 1.1.4 app connected under xvfb.
- `test-flet-client.sh` also ties the Windows arm64 store's flet wheels to `FLET_VERSION` (CON108).
- CON70 is unblocked (owner): riscv64 takes Flutter main until a stable release holds the riscv64 engine
  (flutter/flutter#178712). `FLUTTER_RISCV64_MAIN_COMMIT` pins main, `FLUTTER_RISCV64_SUPPORT_COMMIT` the merge,
  and `bump_versions.py`'s report row flags the switch-back. The engine build itself is still open.

## 2026-12-07 — The Intel probe is tracked and tested (CON257)

- `linux/scripts/intel_accel_probe.py` replaces the lost scratch probe. It reports device nodes,
  Vulkan devices, a VA-API encode per render node, GStreamer's `va` and `qsv` elements, OpenCV's
  OpenCL and the provider an explicit ORT session really ran on, the OpenVINO plugin's devices and
  the NPU included. `--expect intel` grades the baseline; `--facts` grades a recorded run.
- New suite `test-intel-accel-probe.sh` with three fact fixtures and five mutation recipes.
- Run in `:latest` `abb3030d…` on the build host's RTX 2080: no VA-API (a `0660` render node under
  a rootless engine), Vulkan llvmpipe only, DNNL and WebGPU fall back to the CPU provider. The Intel
  baseline still needs the owner's device.

## 2026-12-07 — `doc-dupes` compares passages within one page

- CON303: the 19 same-page paragraph pairs over the threshold now have one owner each; the other copy is a
  link or is gone. The biggest cuts: the cache rules restated in `build-cache-tiers.md`, the ML pin bullet in
  `cross-build-verification.md`, and the QNN and DirectML retellings in `windows-cross-builds.md`.
- The licence page names a source, revision and build flags once; a second image with the same three links to
  the first entry (FFmpeg on Windows). `tests/test-licence-source-offer.sh` pins it, distro packages excluded.
- `verify_doc_dupes.py` pairs paragraphs of one page too, with no allowlist row. A budget row for such a pair
  names the page twice. Mutations `doc-dupes.same-page-pairs` and `doc-dupes.self-pair-allow-key` replace
  `doc-dupes.cross-file-only`.

## 2026-12-07 — The Android GenAI and arm64 gate copies shared; code-dupes and comment-size green again

- `lib/llguidance-lock.sh` holds the llguidance lock patch, lock check and crate-licence staging that
  `60-build-genai.sh` and `build-genai-android.sh` (LAI-H6) both run. `Dockerfile.android`'s new
  `android-genai-inputs` stage carries it with the upstream directory and the stager, so each library stage
  mounts one input instead of three. `build-android.sh` resolves `source-fetch.sh` once and passes it on.
- `Invoke-NativeMarkerCheck` and `Assert-RequiredPath` (`WindowsScripts.Shared`) replace the exit-and-marker
  checks of the arm64 GenAI device step and the LiteRT wheel smoke, and the existence checks of
  `Export-Arm64Bundle.ps1` and `New-PythonAppCrossRuntime`. New recipes mutate the marker check and the Android
  lock check after the build.
- `build-genai-android.sh` no longer pipes into `grep -q` under pipefail (SC2337); `test-python-deb-depends.py`
  spells `re.MULTILINE` (FURB167); an `image-decisions.md` sentence is split back under its doc-prose row.

## 2026-12-07 — One copy of the arm64 TensorRT runtime, and both TensorRT zip hashes refreshed by bump_versions

- `spec_tensorrt` moves `TENSORRT_VERSION` from MANUAL to the report tier. It takes PyPI's newest `tensorrt`
  once NVIDIA serves both Windows zips for `CUDA_VERSION`, and a bump hashes each arch's zip, since NVIDIA
  publishes no checksum. `TENSORRT_ZIP_SHA256` and `TENSORRT_WINDOWS_ARM64_ZIP_SHA256` leave `SHA_PAIR_EXEMPT`.
- The arm64 nvidia image carried the ~900 MB TensorRT runtime twice. `Copy-TensorrtRuntime.ps1 -TargetArch arm64`
  now writes the DLLs to `C:\tensorrt-bundle`, which the ORT RUN mounts, and the image's `C:\tensorrt` keeps
  the notice alone. The copy beside the plugin stays: it is the one a device loads. The smoke gate grades the
  plugin's imports there on the cross lane (`Get-TensorRtEpBinDir`). amd64 is unchanged.
- Nine new mutation recipes; eleven ORT-RUN recipes follow the new mount.

## 2026-12-07 — TensorRT in the Windows arm64 bundle, and the GPU GenAI sidecars staged beside a consumer's ORT

- CON230 (owner decision 2026-12-07): `Install-Tensorrt.ps1` takes `WINDOWS_TARGET_ARCH`, downloads NVIDIA's
  `Windows-arm64` zip and grades it with the new `TENSORRT_WINDOWS_ARM64_ZIP_SHA256`, measured from the full
  download. A staged zip counts only for the arch its name carries. `trt-extract` declares both ARGs and the
  driver forwards the pin.
- `Build-OrtTensorRtEpFromSource.ps1` builds on the cross lane against `lib\arm64\cudart.lib` and throws when
  that payload is missing. It copies the runtime DLLs and their notice beside the plugin, under
  `provenance\tensorrt-runtime.json`, because the bundle ships `C:\runtime` alone. A chain and a device run
  must still prove the link and a session.
- CON332: `Copy-ChainGenAiBeside -Provider cuda|dml` stages `onnxruntime-genai-cuda.dll` or `D3D12Core.dll`
  and refuses a GenAI without it. `ort-package-proof.sh` skips `libonnxruntime-genai-*.so` like GenAI's own
  library.
- Seven new mutation recipes; two `Install-Tensorrt.ps1` recipes follow the arch parameter.

## 2026-12-07 — Linux packages carry GLib, the closure and DEB gates tighten, GPU images record their .deb hashes

- CON175: the ELF closure's default system list is glibc and the GL dispatch libraries only. GLib,
  GObject, gthread, X11, Xext, Xrender, ICE and SM now travel in the bundle, because a clean Ubuntu
  26.04 has none of them. `test-elf-closure.sh` starts a GLib program with the host's GLib masked
  under `bwrap`, and checks with `LD_DEBUG` that the bundled copy loads.
- CON175, owner decision: the GL dispatch libraries stay with the host as the driver boundary. Tests
  prove the closure leaves them out and the `.deb` scanner declares `libegl1`, `libgl1`, `libglx0`
  and `libopengl0`; a tarball or AppImage needs them on the host (`python-app-bundles.md` § Packages).
- A dead DT_RUNPATH in a protected file now fails the walk, as a dead DT_RPATH already did.
- CON188: an unversioned host symbol with no line in the exporter's symbols file fails the DEB scan.
  A package with no symbols file, or no entry for the soname, fails it too. `regex` and `c++` patterns
  now match as `dpkg-gensymbols` matches them, and set their version as the bound.
- CON203/CON204: `gpu_vendor_debs.py`, bound alone into `Dockerfile.nvidia`'s repo-cleanup RUN and
  `Dockerfile.amd`'s ROCm RUN, records each vendor package's `.deb` SHA256 from the signed index, or
  from the staged TensorRT local-repo file. The package stage copies it into the provenance record
  as `debs.tsv`, and the smoke gate fails a package without one.
- CON227: [the inventory](docs/third-party-licenses.md#gpl-parts-beside-the-msvc-runtime-inventory)
  of GPL parts beside the MSVC runtime. AccelerANTgine v0.0.4's x64 GPU ZIPs now ship FFmpeg's GPLv3
  DLLs, with x264 and x265 linked, and carry FFmpeg's text but no x264 or x265 text or source archive.

## 2026-12-07 — Windows pins OpenSSL through the asset mirror, ships the rocm torch twin, and WINDOWS_LTSC gets a spec

Owner decisions of 2026-12-07.

- OpenSSL was the last scoop tool on a floating manifest. `OPENSSL_WINDOWS_VERSION` 4.1.1 and both installers'
  SHA256 (slproweb's published hashes, re-measured from full downloads) live in `versions.env`.
  `Install-ScoopTools.ps1` installs from a pinned local manifest, with the installer preseeded into scoop's
  cache from the asset mirror, then the LAN preseed, then slproweb; the SHA256 gates every source.
  `Build-Buildkit.ps1` reads `~/.config/kataglyphis/asset-mirror.env` and passes it as BuildKit secrets
  (`Get-BkAssetMirrorConfig`); the key reaches curl on stdin. The mirror is not filled yet.
- `spec_openssl_windows` follows slproweb's hash list (safe tier). `spec_windows_ltsc` reports MCR's newest
  `ltsc<year>` tag and moves it, with `WINDOWS_BASE_DIGEST`, only under `--approve WINDOWS_LTSC`.
  `spec_tensorflow_c` moves into `bump_images.py`, keeping `bump_versions.py` under its size limit.
- The Windows rocm image ships its free-threaded torch twin: `rocm-1` mounts it and `Install-TorchRocm.ps1`
  stores it in `PYTHON_WHEELS_FREE_THREADED`. Smoke section 20 expects a `twin:<KNOB>` row's twin while the
  knob is `1` and the app venv installed that distribution from a chain wheel.
- A `-PushRef` run checks at launch that Git Bash has `python3` and a logged-in `gh` for the consumer
  dispatch (CON236), and warns. Every verify of the Windows app venv fails without flet and flet-desktop
  and prints their versions (CON106).
- Tests: `Scoop.OpenSslPin`, `Torch.RocmFreeThreadedShip`, `TorchApp.FrontendExtra`, new cases in
  `BuildKit.ConsumerDispatch` and `test-bump-versions.sh`; 20 mutation recipes.

## 2026-12-07 — Chrome skips the desktop keyring and runs before a push; GCC's module alignment bug reduced

- CON144 solved: on a host with a locked GNOME keyring, headless Chrome waits forever for its cookie key, so every
  HTTP page stalls after `COMPUTED_PRIVACY_MODE`. `launch()` in `check-docs-sidebars.js` passes
  `--password-store=basic`; `test-chrome-close.js` asserts it, mutation `docs-site.chrome-skips-the-keyring`.
  `test-docs-sidebars.sh` passes 60 of 60 on the host where it hung.
- CON275 reduced: GCC 15.2 and 16.2 check an inlined `aligned(1)` vector load at 8 bytes only in a module importer;
  the headers are right. A failure-mode entry carries the reduction.
- Owner decision: the commit and push hooks prove Chrome suites here. `--delegate-chrome` becomes `--delegate-webgpu`,
  which sends to CI only a suite marked `# mutation-gate: needs a WebGPU adapter` (`test-ort-web-loader-chrome.sh`),
  or a pwsh suite on a host without pwsh. `test-mutation-push.sh` asserts both sides; three recipes are new.
- CON275's GCC Bugzilla report text, with the testcase, versions and commands, is in `failure-modes.md`.
- CON336: sccache 0.19.0+965c019 misses correctly on a changed BMI under clang and clang-cl with CMake 4.4, so the
  stale object stays unexplained. CON27 and CON112 record what was checked.

## 2026-12-07 — `:latest-slim` in source, the x86-64-v3 go, and backlog housekeeping

- CON223: `linux/Dockerfile.slim` and `build-slim-image.sh` build `:latest-slim`, the toolchain-free subset
  of `:latest`: the relocated CPython, `uv` and `git`, from each arch's child of the published index by
  digest. `slim-closure.py` turns `ldd` into the package list; the `slim-smoke` target checks ten rows.
  `CROSS_SLIM_IMAGE=1` runs it after the manifest lane. Not built yet ([`slim-image.md`](docs/slim-image.md)).
- CON264, CON265: the owner gave the go for x86-64-v3 on both lanes. The baseline page and
  `image-decisions.md` now say the Linux images carry it; the Windows image and the numbers wait for the chain.
- Backlog: the backup-folder and #537 entries are gone (folder absent, issue closed). #364 stays open after
  the 2026-12-07 run; the merge question has its read-only findings.

## 2026-12-07 — VP8 gates in the Windows smoke, and libcamera installs under lib on every Linux lane

- CON241: the Windows smoke runs `vp8enc` with `webrtcsink`'s own settings through RTP into `vp8dec` and
  counts the decoded frames, then a VP8 WebRTC loopback (`-VideoCaps`). A failed round trip reruns once per
  setting without it. `Gst.Vp8Realtime.Tests.ps1` and four recipes hold them. Expected red on today's image.
- CON179: native meson put amd64's libcamera under `lib/x86_64-linux-gnu`, outside `GST_PLUGIN_PATH`,
  `ld.so.conf` and the app bundle's plugin dirs. `build-libcamera.sh` passes `--libdir=lib`, and
  `smoke-media.sh` fails an image without the plugin in `lib/gstreamer-1.0` (`test-libcamera-libdir.sh`,
  three recipes).
- CON198: BACKLOG records what the Linux source already gates for GStreamer inference.

## 2026-12-08 — readme badges can read a JSON the repository publishes

- `readme-badges.json` takes `endpoints`: a shields.io endpoint badge for a JSON file the repository publishes
  (its own results, not a workflow's). OmniAccelerANT's on-request lanes use it (TP-W10.7).
- `test-readme-badge-table.sh` covers the new key: the image, its link and group, and the refusals.

## 2026-12-08 — the ESP32-S3 firmware toolchains in the package stage (CON309)

- `install-esp32-toolchain.sh` installs the pinned espup with Xtensa Rust 1.97.0.0 (`/opt/esp32/rustup`), espflash,
  ESP-IDF v5.5.6 at its commit with the esp32s3 tools, and ESP-WHO. `ESP32_ENV=/opt/esp32/env.sh` puts them on `PATH`.
- The install, and the new `esp32` contract row, build ESP-IDF's `hello_world` for esp32s3 offline. riscv64 and cross
  builds write `/opt/esp32/.esp32-off`.
- `test-install-esp32-toolchain.sh` checks the arch and cross refusals, the clone at its pinned commit and the
  `VERSION` line offline. The installer ran to its end in a container from `:latest` (amd64, about 5.9 GB).
  ESP-IDF's `install.sh` runs on a `PATH` without the image's venvs.
- CON308 is closed: OmniAccelerANT and OxidANT both replay `openai-tool-calls.json`.

## 2026-12-07 — One MSVC runtime per build: `cmake/MsvcRuntime.cmake`

- `cmake/MsvcRuntime.cmake` (new) pins every compiled target under a directory to the project's
  `CMAKE_MSVC_RUNTIME_LIBRARY` (`kataglyphis_force_msvc_runtime`) and fails the configure, naming each target, that would
  still link another runtime (`kataglyphis_check_msvc_runtime`). It is AccelerANTgine's `cmake/MsvcRuntime.cmake` with the
  names changed to the hub's `kataglyphis_` prefix. Each consumer still decides its runtime in its own `ProjectOptions`.
- `linux/scripts/tests/test-cmake-msvc-runtime.sh` pins the resolver, the pinning, the MSVC guard and the check's pass and
  refusal; the five new mutation recipes in `docs/scripts/mutations.json` each break it.
- `docs/refactoring-backlog.md`: SH2 is done, so its entry leaves the open list.

## 2026-12-07 — riscv64 builds slangc from source, and a vulkan-dev contract row

- Owner decision: riscv64 builds `slangc` at `SLANG_VERSION` from source. `slang-source.sh` runs in a new
  `slang-source` stage of `Dockerfile.android`. It clones tag `v${SLANG_VERSION}`, refuses any commit but the new
  `SLANG_SOURCE_COMMIT`, builds the generators with the host compiler and cross-builds through the compiler cache.
  The package stage installs it only if its stamp matches the pins. amd64 and arm64 keep Slang's release.
- The Slang pins move from `tool-pins.env` to `versions.env`, since the android stage reads them.
  `bump_versions.py` moves `SLANG_SOURCE_COMMIT` with the version.
- The `riscv64:slangc` contract exemption is gone. The `slangc` row now holds on every arch.
- New contract row `vulkan-dev` (CON176): `pkg-config vulkan` resolves the SDK under `/opt/vulkan` at
  `VULKAN_VERSION`, not Ubuntu's, and a `vulkan.h` program links with its flags.
- Tests: `test-slang-source.sh` (new), the riscv64 cases of `test-install-pinned-dev-tools.sh`, and the
  `vulkan-dev` and riscv64 `slangc` cases of the runtime gates. Nine new mutation recipes; the stale
  `riscv64-slangc-exempt` one is replaced.

## 2026-12-07 — ORT, GenAI and extensions sources fall back to our mirrors before the forks (CON280)

- `tool-pins.env` names `ONNXRUNTIME_MIRROR_REPO`, `ONNXRUNTIME_GENAI_MIRROR_REPO` and
  `ONNXRUNTIME_EXTENSIONS_MIRROR_REPO`. The mirrors are public (owner, refining the private decision of
  2026-11-18). `sync_versions.py` puts each first among its `source-pins.txt` row's fallbacks, and `--check`
  fails a row without it.
- Windows: `Invoke-PinnedSourceClone` tries a list of fallbacks in order. `Get-OrtSourceFallbackRepoUrl` gives
  our mirror, then ROCm's or CodeLinaro's fork, and fails a stage solved without the key. GenAI's extensions
  clone takes the same list. The driver passes each key to the stage that clones it; the QNN EP's ORT core
  takes the same list.
- `Test-PatchesApplyClean.ps1` tries our mirror, then ROCm's fork, by the pinned commit.
- Linux commit fetches run with `GIT_TERMINAL_PROMPT=0`, so a mirror that does not exist yet fails instead of
  asking for a login.
- This re-keys the Linux media ORT and GenAI build, every Android library stage (the pins sit in
  `android-sdk`) and the Windows ORT and GenAI stages. The mirrors do not exist yet: the owner creates them
  ([§ Our mirrors](docs/onnxruntime-single-source.md#our-mirrors)).
- Also in BACKLOG: CON54 re-checked upstream, still blocked; CON95's finished item removed.

## 2026-12-07 — OpenVINO, its ONNX Runtime plugin and the NPU driver on Linux amd64; FFmpeg links a source-built libvpl

- A new `openvino` media stage builds OpenVINO `OPENVINO_VERSION` at the new `OPENVINO_COMMIT` into `/opt/openvino`,
  amd64 only, with system TBB and every CMake download off. `000-openvino.conf` puts it first for `ld.so`.
- `38-build-openvino-plugin-ep.sh` builds Intel's plugin EP 1.8.1 over the chain CPU prefix in its own stage, with
  GSL, nlohmann_json and googletest seeded from pinned archives. It ships under `ORT_OPENVINO_EP_ROOT`, graded by
  G2, the census contract, the verify stage and a new runtime verdict. A provider named `*_plugin` is a consumer to
  both ORT guards.
- The git-seed helpers of the TensorRT plugin move into the shared plugin library, which all git-tag plugins use.
  So do the shared configure (`plugin_ep_cmake_args`) and the link check (`plugin_ep_closure_links`). Pin formats
  go through `pin_format_ok` in `downloads.sh`, and the runtime probe reads each plugin through one `ep_probe`.
- `Dockerfile.media` pairs its cache, secret and tmpfs mounts per line, so the two stages fit and its budget
  falls from 928 to 925 lines.
- FFmpeg's `--enable-libopenvino` reads `/opt/openvino` only and is fatal on amd64. Its `--enable-libvpl` links
  Intel's dispatcher at `LIBVPL_VERSION`, built from source, static and PIC, instead of Ubuntu's 2.16.
- The package stage installs Intel's NPU user-mode driver and compiler debs from `linux-npu-driver` 1.39.1,
  sha256-pinned, never the firmware.
- A host build of OpenVINO 2026.5.0 with the stage's arguments installs and passes the verify, and a C program
  links through its `openvino.pc`. It showed the JAX frontend named in `openvino.pc` but installed only with
  Python, so the frontend is off and the verify fails any `-lopenvino*` the prefix does not hold.
- OpenVINO's fetch goes through `clone_or_update_repo`, whose commit-pin path now returns each git step's
  failure, so `retry` retries a missed fetch. libvpl builds through `run_cmake_build_with_fallback`.
  `code-dupes` had paired both with code in the ESP32 and Slang installers.
- Two suites, `test-openvino-stack.sh` and `test-openvino-plugin-ep.sh`, and mutation recipes for every new gate (CON258, CON260).

## 2026-12-07 — the arm64 bundle gate decodes a JSON schema on the device (LAI-H2)

- `Test-Arm64Bundle.ps1` gains the step "GenAI llguidance: schema-constrained generate() on the device". The bundle
  Python runs `genai-guidance-smoke.py` over the shared tiny model and must print exactly `genai-guidance-schema-ok 7`.
  The floor rises from 22 to 23 steps. `Export-Arm64Bundle.ps1` puts the smoke script and `tiny-genai-model.py` beside
  the gate, and the workflow's paths list both.
- Device evidence: the published bundle (gate run 47818504825, image of 2026-11-24) passed the step on the owner's
  Snapdragon (Windows 11 ARM64, Python 3.15.2, GenAI 0.19.0). LAI-H2 is done; `docs/language-ai.md` no longer says
  arm64 has only a byte check.
- Tests: `Smoke.Arm64Bundle.Tests.ps1` checks the step, the scripts beside the gate and the exact line.
  `Build.ExportArm64Bundle.Tests.ps1` checks the copied bytes.

## 2026-12-07 — GenAI for Android, built against the stage's ORT (LAI-H6)

- The android-onnx stage builds GenAI with llguidance against the Android ORT it just built
  (`03-media/build/onnxruntime/android/build-genai-android.sh`). It uses the desktop GenAI's pins, verified, and
  llguidance's lock gets the hub's security bumps, checked again after the build. The library, its two headers and
  its licence texts, with the llguidance crates' own (CON327), land in `ONNXRUNTIME_ROOT_ANDROID`, so the Android payload carries them. The stage fails when
  the library exports no `OgaCreateModel`.
- Every Android library stage mounts `shared/upstream/llguidance`, so the five stages stay identical.
- No chain has built it yet; the next one proves it.

## 2026-12-07 — `loaded-module-rust` finds its module on Android too

- `shared/rust/loaded_module.rs` reads `/proc/self/maps` on Android as on Linux, so a library loaded from an
  extracted APK finds what ships beside it. OxidANT's local GenAI on Android needs this (LAI-H6, OxidANT TP-W2.4).
  Before, the module reported "unsupported on this target". It compiles for `aarch64-linux-android` with
  `-D warnings`.

## 2026-12-07 — a bundle's ORT census matches ORT Web at its root

- `check-ort-provenance.sh`: in bundle mode (G6), the default references were each `_ORT_CENSUS_REFS` entry's `lib/`.
  `/usr/local/lib/onnxruntime-web` has no `lib/`; its wasm builds sit at its root. So a bundle that staged them
  with `stage-ort-web.py` got STALE for byte-identical files: OmniAccelerANT's ObservANT package, which now serves
  `/app/`'s ORT Web on the board (TP-W8.10). A reference without `lib/` is now taken at its root, and an absent one is
  still no reference. `test-ort-census.sh` covers all three (180 passed). With this script, that package passes its
  census.

## 2026-12-07 — Windows media compiles through sccache at the CON229 sites, and FFmpeg gets Intel QSV

- `New-SccacheCompilerShim` moves into the leaf module `WindowsSccacheShim.Build.psm1`, bound per file into
  the GStreamer and FFmpeg RUNs. It takes `-ExeName` and `-Builder`, so it can stand in for `cl.exe` too.
- dav1d and x264 hand meson the `clang-cl.exe` shim instead of `'sccache clang-cl'`, which meson dropped.
  PyAV and its free-threaded twin build with a `cl.exe` shim first on `PATH` and `DISTUTILS_USE_SDK=1`.
- apache-tvm-ffi and its twin configure with Ninja and the sccache launchers; scikit-build-core's Visual
  Studio default ignored a launcher. llguidance's cargo runs with `RUSTC_WRAPPER=sccache`, restored after.
- The GenAI RUN maps a new `GENAI_CUDA_LAUNCHER` ARG (on) to `SCCACHE_CUDA_LAUNCHER`, as OpenCV does.
  The arm64 Vulkan validation layers start, report and drain their own sccache server.
- Each site sets sccache only with a remote backend. New suite `SourceBuild.CompileCacheRouting.Tests.ps1`
  and 14 mutation recipes prove the wiring; a chain's counters must still show the hits (CON229).
- CON262, FFmpeg only: every native amd64 FFmpeg links Intel's libvpl 2.17.0, built static from the pinned
  tag archive (`LIBVPL_VERSION`, `LIBVPL_SHA256`), and configures `--enable-libvpl`. The build requires the
  QSV symbols in `config.mak`, and the smoke gate lists the QSV encoders and decoders. libvpl is MIT and
  joins the source offer's licence texts. New suite `SourceBuild.FfmpegLibvpl.Tests.ps1`; an encode still
  needs an Intel GPU.

## 2026-12-07 — The live check runs inference, the runtime lane sizes its builds, docs build in parallel, owners approve pins in one call

- CON311: `check-live-site.js --inference FILE --fixtures DIR` calls the app's `self.kataglyphisLiveCheck` hook: two
  cats at 0.4 or more in `two_cats.jpg`, and `abc` decoded to `defg` by the tiny GenAI model, each in the app's own
  worker. A missing hook, a rejection and a timeout fail. `docs-site.sh live` runs it for every app that publishes
  `live-check.json`, with the photo from `ort-web-parity.lock` and the model from `tiny-genai-model.py`
  ([the hook](docs/ftp-deploys.md#the-inference-hook)). No consumer publishes the hook yet. New
  `lib/data-lock-member.sh` takes one file out of one locked archive, for the live check and the generation run.
- CON126 (9): `RUNTIME_BUILD_JOBS` asks for concurrent wrapper builds; the runtime disk gate runs as many as fit,
  each past the first needing another `CROSS_DISK_GUARD_GB`, and hands the helper `--parallel-archs
  --max-parallel-archs`. Wrapper builds get `BUILD_MEM_DIVISOR`; `Dockerfile.torch` declares it before hailort, so
  that step and the ones after it re-key once. Default `1`, so nothing changes until a chain asks. The gate
  moves out of `build-cross-chain.sh` into `lib-chain-runtime-disk.sh`, outside every image.
- CON126 (11): Sphinx runs with `-j auto` in `build-docs.sh` and `lib/docs-build.sh` (67.6 → 58.3 s on the hub's
  docs, same HTML). `dartdoc-guides.py` rewrites the pages in forked processes (`DARTDOC_GUIDES_JOBS`; 6002 pages
  2.20 → 1.12 s, same bytes).
- CON305 (4): `bump_versions.py --approve KEY[,KEY]` and `renovate-local.sh --approve` lift an owner-decided lock
  (Node, CPython minor, JDK, WiX majors) or write one report-tier key in the same call
  ([owner-decided pins](docs/dependency-updates.md#owner-decided-pins)), from new `bump_approve.py`.

## 2026-12-07 — The amd64 CPU image builds its torch on OpenMP OpenBLAS (CON263, source only)

- `build-torch-rocm-wheels.sh` now has two flavors. `rocm` is unchanged. `openblas` runs on amd64
  without a GPU stack and builds `torch` and `torchvision` `+openblas` with `BLAS=OpenBLAS`, oneDNN and
  OpenMP, plus a free-threaded torch twin. Same stage, same per-file binds; `Dockerfile.media` stays 928 lines.
- `openblas_select_openmp` (`platform.sh`) moves Debian's alternative off the pthread OpenBLAS and
  fails if the link does not follow. The build stage and `setup-torch-venv.sh` both run it.
- Gates: the configure cache must show OpenBLAS on libgomp and oneDNN. `verify-media-artifacts.sh
  torch-chain-wheels` (was `torch-rocm-wheels`) also refuses MKL. `repair-wheels.sh` skips `+openblas`.
  `smoke-torch-venv.sh assert_openblas_torch` checks the venv. The wrapper keeps the `pytorch-cpu`
  extra with torch held out. New `test-openblas-torch.sh`; 13 new mutation recipes, 7 updated.
- Not yet proven: a chain build, its cold time, the benchmark and the convolution check.

## 2026-12-07 — The amd64 image's cross GCCs get their binutils and target libc (CON329)

- Root cause, read in the local `:latest` `abb3030d`: the package stage starts from the base, so the
  shipped `riscv64-linux-gnu-gcc` and `aarch64-linux-gnu-gcc` found no `/usr/bin/<triplet>-as` and ran
  the x86 `as`. Distro binutils 2.46 accepts GCC 16's riscv64 `-march`; the ISA floor stays.
- `select_dev_packages` installs `binutils-<triplet>`, `libc6-dev-<arch>-cross` and
  `linux-libc-dev-<arch>-cross` by name for each foreign cross GCC under `GCC_PREFIX`.
- `smoke-cross-all-arches.sh` adds the shipped cross GCCs to the wrapper-smoke's single arch and links a
  C++ program with each `<triplet>-g++`. Six mutation recipes.

## 2026-12-07 — Pinned consumer tools in the Linux `:latest`, each with its own contract row

In source, unproved in an image; the next Linux chain's runtime smoke proves it.

- Package stage: Slang `SLANG_VERSION` 2026.23.1 in `/opt/slang` (amd64, arm64; `SLANGC`), resolved
  first by `slang-compile.sh` (CON287); googletest 1.18.0 source in `GOOGLETEST_SOURCE_DIR` (CON335,
  Linux part); `squashfs-tools` and `libsecret-1-0` on every arch (CON214, CON105); `cargo-expand`
  1.0.129 and `cxxbridge` (crate `cxxbridge-cmd`) built natively through the gated web-lane path on
  every arch (CON197, CON145). New `install-pinned-dev-tools.sh`; the release sha256s were checked
  against GitHub's asset digests.
- Torch stage: `auditwheel` and `patchelf` in `/opt/venv` on every arch (CON190); Playwright 1.65.3
  on amd64 and arm64 (CON137) and its Firefox 1572 in `/opt/ms-playwright`, sha-pinned, refused when
  the wheel's `browsers.json` names another revision (CON312). WebKit is left out: its Ubuntu 26.04
  dependencies pull the distro GStreamer runtime the image purges. Firefox rendered a page from
  this installer on the host; WebKit failed there on missing system libraries.
- Final stage: `appimage-inspect` lists and extracts an AppImage without running it. It refuses
  device nodes, absolute or escaping symlinks and dot components, and caps the bytes written
  (CON214). Its test crafts AppImages with `mksquashfs`.
- Nine contract rows (`auditwheel rust-codegen slangc googletest playwright appimage-inspect
  libsecret mingw flet-build`) run each tool on a real input as uid 1001. `mingw` covers CON239,
  `flet-build` checks CON321's Android build prerequisites. Six reviewed exemption arms re-checked by
  their own `*-present` fact. The exemption table moved from `smoke-runtime-image.sh` to
  `runtime-consumer-contract.sh`; the smoke's frozen size falls 2361 → 2332.
- 12 mutation recipes, each proven with `verify_mutations.py --only`.

## 2026-12-07 — The Cargo licence stager's command comes from `cmake/CargoLicenseStager.cmake`

- `cmake/CargoLicenseStager.cmake` (new) names the hub's `stage-cargo-licenses.py` (`kataglyphis_cargo_license_stager`)
  and builds its command line from a consumer's workspace, root package, target, policy, output directory, forbidden
  globs and runtime budget (`kataglyphis_cargo_license_command`). The lists stay in each consumer: BeschleunigerBallett's
  `cmake/CargoLicenses.cmake`, and AccelerANTgine's `ThirdPartyNotices.cmake`, which takes the path only, because its
  Python wrapper passes its own flags to the stager.
- The stager's flags come in the order the consumers used before.
- `linux/scripts/tests/test-cmake-cargo-license-stager.sh` pins the command's elements and the two refusals, and the
  three new mutation recipes in `docs/scripts/mutations.json` each break it.
- `docs/refactoring-backlog.md`: SH3 is done, so its entry leaves the open list.

## 2026-12-07 — The log levels gain trace, and a debug build keeps every message

- `log_level.hpp` has a `trace` level below `debug`. A debug build's default is now trace, which is what
  BeschleunigerBallett's logger keeps today; a release build still defaults to warning.
- The environment value takes `trace` too. `test-log-level.sh` checks it with two more mutations
  (`lib.log-level-trace-name`, `lib.log-level-debug-keeps-trace`).

## 2026-12-07 — A log's threshold policy, without a backend

- `shared/native/log_level.hpp` (asset `log-level-native`) holds the level names, the case-insensitive
  parse, the release default (warning) and the environment override. The backend stays with each consumer.
  AccelerANTgine's `kataglyphis::log` takes these from it and writes through spdlog, with its line format
  `[accelerantgine:<level>] <text>` unchanged.
- `test-log-level.sh` checks it as C++17 with fatal warnings, with four mutations.

## 2026-12-07 — Each GPU image records its vendor packages, and the smoke gate re-hashes the record

- `gpu-runtime-provenance.py` reads the artifact's dpkg database in the package stage and writes
  `/usr/share/doc/kataglyphis-gpu-runtime/<nvidia|amd>/`: each vendor package's version and source, the hash
  of every shared object it owns that the image ships, and a copy of every notice text it owns. It fails without
  a package, a shipped library or a notice. `copy-media-payloads.sh` runs it after the last copy.
- `check-gpu-runtime.sh`'s `gpu_provenance_verdict` re-hashes the notices and every library recorded as shipped,
  and needs at least one to match (CON204, CON203; both stay open for a chain run).
- `_gpur_bad_each` gives the in-tree provider listing and the two new listings one owner.

## 2026-12-07 — The CPU and JSEP web builds get receipts, and the stager takes every hash from one

- `40-build-wasm.sh` records the CPU and JSEP passes in `ort-webgpu-wasm.json`, now schema 3: their six
  configured flags, the CMake cache hash, the wasm and the loader. They run no factory probe, and a runtime
  claim on one is refused. One `record_wasm_receipt` serves all four passes; `ORT_WEB_REQUIRED=1` stops on a
  pass without a receipt, otherwise the shared cache stays unaccepted.
- The proof, the cache seal and `--verify-delivery` require both core builds, plus both WebGPU flavors when
  they are enabled. With them disabled the receipt names exactly CPU and JSEP.
- `stage-ort-web.py` takes schema 3 only and refuses any build without its receipt (CON306). The media stage
  re-keys; the next amd64 media build is the proof.

## 2026-12-07 — ORT's 4-bit MatMulNBits gets a null scale pointer on riscv64 RVV: patched

- Root cause of CON219, read from the pinned v1.31.1 `matmul_nbits.cc`: `UseSharedPrePackedBuffers`
  guards its 4-bit scale fold with `MLAS_TARGET_ARM64`, `PrePack` with `!MLAS_TARGET_AMD64_IX86`. The
  session prepack pass calls the first after every B prepack, so riscv64 marks unfolded scales packed and
  the RVV kernel loads from `0 + n * BlockCountK * 4` (the `s10=0x1f80` of the fault).
- `patches/onnxruntime/004-mlas-shared-prepack-scales-guard.patch` gives the shared path PrePack's guard.
  `apply_ort_cpu_source_patches` applies it in the CPU build of every arch; x86 and ARM64 compile the same
  code. The CPU RUN mounts the one patch file, so `Dockerfile.media` keeps its line count.
- `test-onnx-mlas-scale-guard.sh` applies it to the pinned file through both backends, checks that all three
  scale folds share one guard, and refuses drift; four mutations prove it. A riscv64 run is still owed.

## 2026-12-07 — the Windows MIGraphX plugin EP gets a contract, the ROCm torch builds its free-threaded twin, DXGI names Intel

- CON314, settling CON256 (e): the contract's AMD plugin section gains a Windows column. `:winamd64-rocm` names
  `ORT_AMDGPU_EP_ROOT` = `C:\runtime\lib\onnxruntime-ep-amdgpu`, the module `<root>\migraphx-ep.dll` registered as
  `MIGraphX`, and the notices `LICENSE`, `licenses\` and `provenance.txt`. `Build-OrtAmdgpuEpFromSource.ps1` now copies
  the MIGraphX prefix's texts to `licenses\AMDMIGraphX\` and writes Linux's two LF provenance lines; its verify phase
  fails without them. `Test-Container.ps1` holds the contract on every lane (`Get-OrtAmdgpuPluginFinding`): the
  module, its exports and the notices where the lane args expect the plugin, an unset root elsewhere, and no in-tree
  MIGraphX EP anywhere. Unproved until a rocm chain runs, and no Windows parity receipt yet.
- CON79 item 3: `Build-TorchRocmFromSource.ps1` builds the `cp315t` twin after the GIL wheel in the warm tree,
  while `Dockerfile.torch`'s new `ARG FT_TORCH_TWIN=1` is on. A deferred `CMAKE_PROJECT_INCLUDE` adds
  `Py_GIL_DISABLED=1` to `Python::Module`, so only the Python targets recompile. The twin passes `BUILD_PYTHON`, the
  `build.ninja` define, the cp3XYt tag and import gates, and `import torch` with the GIL off, then waits in
  `C:\torch-rocm-wheels-free-threaded`; no stage ships it yet. The twin table is mounted per file in the torch RUN only.
- CON262 item 1: the DXGI selector's README and C test, and `verify-dxgi-adapter.py --vendor intel`, name Intel
  `0x8086`.

## 2026-12-07 — Packaging scanners read what they missed: multiarch sonames, per-user sccache logs, plugin notices, build-host run paths, per-symbol Debian minimums

- CON129: SHIPPED-TRUTH D also reads `/opt/gstreamer/lib/multiarch`, where amd64's GTK 4 sits, and
  reads a tree reached twice only once. `test-soname-precedence.sh` runs the in-image probe on a
  fixture tree with a fake `ldconfig`.
- CON187: `capture-compiler-cache-log.py` finds the log by the drain's rule.
  `capture-live-sccache-log.py` reads `/tmp/sccache-<uid>.log` when the process's uid fell back
  to it, and maps that uid through the process's `uid_map`.
- CON256 (c): `verify-python-gpu-package.py` proves `licenses/onnxruntime-ep-amdgpu/` against the
  image's plugin root, file for file, and requires the finished package to carry each file unchanged.
- CON194: `python-relocate.py scrub` drops python-build-standalone's non-`$ORIGIN` run path entries
  (TCL/Tk's `/tools/deps/lib`) and keeps the DT_RPATH tag. The bundle builder runs it on a standalone
  runtime. `elf-closure.sh --relocatable` drops dead entries from files it may patch and fails on a
  dead DT_RPATH in a protected or `--no-runpath` file. `--check` refuses a dead entry.
- CON188: the DEB scanner reads each strong undefined dynamic symbol (`python_app_deb_dynsym.py`). It
  ties an unversioned reference to the first host library that exports it, and takes that symbol's own
  line in the Debian symbols file as a minimum. GLib-style libraries get a bound, and so does a symbol
  added inside a version node. Fixtures in `test-python-deb-symbols.py`, including the host's real GLib.

## 2026-12-07 — Windows base pins its scoop tools, and CPack's NSIS setup gets its defaults

- CON305 item 5: the base's floating scoop tools are pinned. `scoop-pins.json` names 7-Zip,
  innounp, nano, cppcheck, uv, NuGet, zlib, pkg-config, ripgrep, make and gawk, each with its
  `versions.env` version and one SHA256 per download (14 keys, measured from the official files,
  all equal to scoop's manifest hashes; make and gawk's manifests publish only SHA1).
  `Install-ScoopTools.ps1` hashes what scoop cached and fails on any other set. The driver
  forwards every key from the same file. OpenSSL stays on scoop's manifest, and base installs no
  NSIS. `custom.scoop` and `spec_scoop` move the pins; `spec_uv` moves `UV_WINDOWS_ZIP_SHA256`.
  Re-keys the base from the scoop layer down.
- CON302 step 2: `Invoke-DownloadWithRetry -UserAgent` (default unchanged), and `Install-Nsis.ps1`
  downloads through it with `kataglyphis-build`, the zip signature and its pin. Re-keys the base
  from the Visual Studio layer down.
- CON302 step 6: `kataglyphis_cpack_common` uses an uninstall key without a version, takes
  `NSIS_DEFAULT` (ON) and `NSIS_SIGN_PFX`, shows LICENSE plus the MSVC notice on the NSIS and
  WiX licence page, and runs `CPackNsisPathCheck.cmake` before makensis.
  `test-cmake-cpack-nsis.sh`, `Scoop.PinnedTools.Tests.ps1`, `Shared.DownloadUserAgent.Tests.ps1`
  and 28 mutation recipes.

## 2026-12-07 — The lint-tool fetch caches in the user cache, not TMPDIR

- On a runner without ShellCheck 0.12, `lint-tool-release.sh` fetched it into `${TMPDIR}/shellcheck-v0.12.0`,
  and the test harness counted that as a leftover in three suites (lint-shell-scope, shellcheck-warnings,
  workflow-lint), turning preflight red. The default cache is now `${XDG_CACHE_HOME:-~/.cache}/kataglyphis/lint-tools`.
- `test-torch-rocm-build.sh` runs the rocm `main()` with the ROCm pin and asserts it ends in the wheel gate;
  it had aborted silently on the unset pin after its last checked line.

## 2026-12-07 — BACKLOG: two source fetches done, one blocker gone

- CON300 and CON317 are done: `github.com/microsoft/onnxruntime` and `-genai` still answer 404, and both lanes
  fetch the pinned commits from forks that hold them (`ROCm/onnxruntime` 6af1a932, `Liquid4All/onnxruntime-genai`
  d01b2441, fetched by commit today). CON280 keeps the outage itself.
- CON136 is actionable again: the owner's actions are done; the Windows `-Gpu` read is left. CON319 is in source.

## 2026-12-07 — Windows ROCm takes the multiarch tarball, and the Linux ROCm torch layer binds its closure per file

- Owner decision: `ROCM_WINDOWS_GFX_FAMILY` moves gfx120X-all → `multiarch` at 10.2.0
  (`therock-dist-windows-multiarch-10.2.0.tar.gz`, 5,617,984,006 bytes, sha256 `cac6dc4b…518a`,
  self-measured). Its rocBLAS has `TensileLibrary_lazy_gfx1036.dat` and 142 gfx1036 files beside
  gfx1200 and gfx1201, so the RDNA2 iGPU gets rocBLAS on Windows. hipBLASLt has no gfx103X kernels
  in any family. The tree unpacks to 16.33 GB; `Dockerfile.rocm`'s disk floor goes 45 → 60 GB.
- `Install-Rocm.ps1` takes `ROCM_GFX_TARGETS` (a new `Dockerfile.rocm` ARG, forwarded by the
  driver) and refuses a family that misses a target before the download, then a tree without a
  `TensileLibrary_lazy_<gfx>.dat` per target. The torch install, the torch image check and the
  ggml-hip check now require rocBLAS kernels for every GPU they target, so a 22-GPU rocBLAS passes.
  New suite `Rocm.GfxCoverage.Tests.ps1`; the parity test covers `Dockerfile.rocm` too.
- `Dockerfile.media`'s `torch-rocm-wheelhouse` RUN no longer binds all of `01-core` and the torch
  directory: three torch scripts bind per file, and the 24 `01-core` files come from a
  `torch-rocm-core` scratch stage, `versions.env` and the sccache drain library also bound for
  their gates. An unrelated `01-core` edit no longer re-runs the ROCm torch build; the file stays
  at 928 lines. `test-torch-rocm-mounts.sh` derives the closure from the scripts and fails on a
  directory bind, a missing or an extra file.
- Windows CI on develop: the torch install's coverage refusal ran the old direction, so with the
  gfx1036 device pin it passed and reached a download; it now refuses before any download. The
  requirement-line test counts one device wheel per pinned GPU instead of a literal 7.
- 12 new mutation recipes, all biting.

## 2026-12-07 — Text compiled into a C++ program, from one module

- `cmake/EmbedTextFile.cmake` moves here from AccelerANTgine: `kataglyphis_embed_text_file` writes a file as a
  char array, since MSVC refuses a string literal over 16380 bytes, and embeds CRLF as LF.
  `test-cmake-embed-text-file.sh` reads the include back byte for byte, with four mutations.

## 2026-12-07 — One file reader that neither throws nor hangs

- `shared/native/file_read.hpp` (asset `file-read-native`) holds BeschleunigerBallett's fuzz-found guards: a
  Windows device name such as `con` or `com1` is refused before any open, only a regular file is read, and
  `file_exists` cannot throw. `read_text` and `read_bytes` return the exact bytes or nothing.
- `test-file-read.sh` checks it as C++17 with fatal warnings, with six mutations.

## 2026-12-07 — A clang-cl suite keeps its whole PATH

- `kataglyphis_register_gtest_target`'s clang-cl fallback set `ENVIRONMENT "PATH=a;b;..."`. CTest splits
  that list at its semicolons, so a suite ran with `PATH=<its folder>` and lost `bin\`, the ASan runtime
  and the host PATH. It now prepends each folder through `ENVIRONMENT_MODIFICATION`, as AccelerANTgine
  did on its own. `test-cmake-gtest-discovery.sh` checks it, with two mutations.

## 2026-12-07 — Renovate 45.19.0, and its npm lock past six Dependabot alerts

- `RENOVATE_VERSION`, `renovate-npm/package.json` and its lock move together to 45.19.0, regenerated under
  the pinned Node 24.23.0 and proven by `npm ci`.
- Overrides: cross-spawn 7.1.1, minimatch 11.0.10 under renovate, glob 14.0.7 under cacache, rimraf 6.1.4
  under gaxios, tar 8.0.3. `npm audit` keeps only bunyan's unreachable `mv` chain
  ([dependency-updates.md](docs/dependency-updates.md)).

## 2026-12-07 — One C++ binding of the usable-CPUs contract

- `shared/native/usable_cpus.hpp` (asset `usable-cpus-native`) holds AccelerANTgine's binding of
  `shared/contracts/usable-cpus.json` (CON304). It adds `affinity_count()` and `process_usable()`, so a
  consumer no longer counts the affinity mask itself. `(std::min)` keeps it safe beside `windows.h`.
- `test-usable-cpus-native.sh` compiles it as C++17 with fatal warnings and replays every contract
  case and four fake cgroup trees. It holds six mutations.
- `native-driver-fixture.sh` compiles and runs the `shared/native` drivers for all three tests.

## 2026-12-07 — develop green again: the round's fixtures follow their pins, and a held pin stays held

- The MIGraphX pad-pooling specimen is bound to the Windows pin `92f34981`; its three files are
  byte-identical to `95672916`'s, so the archive stands and only the manifest and name move.
- `Rocm.OrtWebGpu` asserts the pinned DXC asset `dxc_2026_11_26.zip`; `Build-ToolchainAll.ps1`'s
  NuGet fallback is the pin 8.0.0; the binaryen pin test accepts a lettered tag (`version_134.a`).
- The dependency round moved `quality/dartdoc` to markdown-it-py 4.3.0 past its Renovate hold.
  The published image carries 4.2.0 and docs render offline against it, so it is back at 4.2.0
  and moves with the next image publish.

## 2026-12-07 — Scripts build the versions.env pin, never a literal of their own

- `verify-arg-consistency.sh`'s script scan is fatal now (`01-core/verify_pin_fallbacks.py`):
  any `:-`/`:=` literal on a pin key fails, even one that matches; nested expansions and Python
  `os.environ.get`/`os.getenv` defaults are seen; `SCRIPT_DEFAULT_DRIFT_ALLOW` lost `TVM_REF`
  and `PYTHON_VERSION`. A new check fails a RUN whose script reads a pin with `:?` when the
  stage has no ARG/ENV for it and mounts or copies no `versions.env`. Its ARG name pattern also
  sees names with digits (`PY_PYBIND11_VERSION`).
- Stale versions that really built: the litert-deps RUN mounted no `versions.env`, so it
  installed setuptools 83.0.0, wheel 0.47.0 and Cython 3.2.9 (pins 84.2.1, 0.48.0, 3.3.2).
  The package image's runtime venv took cmake 4.4.4, packaging 26.3 and numpy 2.5.4 from
  `setup-package-image.sh`'s literals (pins 4.5.1, 26.4, 2.5.5). ArmNN and ACL had no stage
  ARG, so they built the sdk image's baked `versions.env` snapshot (stale on a media-only
  rebuild) or, without one, the literals v26.07 and v53.2.0. Latent literals removed: ONNX
  Runtime v1.28.0, TensorFlow C 2.18.0, LLVM 23.1.5, Abseil 20260526.0, CMake 4.4.2 and more.
- Fix: about 40 sites read `${KEY:?<script>: KEY unset}`. Dockerfile.media gains the litert PY
  ARGs and `ARMNN_VERSION`/`ACL_VERSION`, Dockerfile.torch `PY_SETUPTOOLS_VERSION`; those four PY
  keys lose `# noforward`. `media_install_deps_init` and `setup-package-image.sh` load
  `versions.env`. Tests export the pins with the harness's `t_export_pins`.
- Its first catch, before any chain: the torch-rocm stage verified its wheels with a separate
  `verify-media-artifacts.sh` call that needed `ROCM_VERSION`, which that stage never declared.
  The driver now calls the gate itself with its loaded pin, as an argument.
- The advertised-keys gate excuses the six new build-only ARGs (owner-approved), like `CARGO_C_VERSION`.

## 2026-12-07 — Torch 2.15.0, one CUDA index pin, and the rocm image's own torch on its one ROCm

- `PYTORCH_VERSION` v2.15.0 and `TORCHVISION_VERSION` v0.29.2 with their source sha256s, on
  every lane the pins reach. torchvision 0.29.2's `setup.py` tags its wheel `py3-none`; the
  Windows wheel name and the free-threaded table follow. The Windows arm64 bundle stays at
  torch 2.14.1 / torchvision 0.29.1: upstream ships no win_arm64 wheel of the new pair, and its
  `WHEEL_URL_GROUPS` are held apart from `PYTORCH_VERSION`.
- `PYTORCH_CUDA_INDEX=cu134` replaces every hard-coded `cu130`: the wrapper's GPU pair, the
  venv probe, the launch profile and the Windows driver read it, and an unset pin fails.
  `bump_versions.py` reports it as the newest line serving the torch pin on x86_64, aarch64 and
  win_amd64. `consumer_pins.py` checks a consumer's CUDA extra name and every uv.lock torch row, on its release part, so riscv64's `2.15.0a0+git<sha>` source row counts as the tag.
- The Linux rocm image builds torch and torchvision from the pinned sources against `/opt/rocm`
  (ROCm 10.2) in a new `torch-rocm-wheelhouse` media stage (`build-torch-rocm-wheels.sh`), lean
  first: flash and memory-efficient attention, kineto, MAGMA and triton off. `PYTORCH_ROCM_INDEX`
  and the pytorch.org `rocm7.14` wheels, with their venv `rocm-sdk`, are gone. The stage gate
  (`verify-media-artifacts.sh torch-rocm-wheels`), `repair-wheels.sh`'s `+rocm` skip and the
  wrapper's `assert_rocm_torch` hold the image to one ROCm. `setup-rocm-repo.sh` adds the rand,
  ccl, hipfile and amd-smi packages torch's `LoadHIP` needs. `Dockerfile.media` stays inside its
  frozen budget: the app-wheelhouse RUN's mounts share lines.
- `torch-build-lib.sh` is the riscv64 and ROCm builds' shared half: bootstrap, verified source
  fetch (a release tag is the sha256-checked tarball, any other ref a clone) and the
  free-threaded twin, now usable natively. `compiler_cache_gpu_launcher` (`01-core/common.sh`) is
  the one CUDA/HIP launcher decision; ORT and the ROCm torch call it.
- `ROCM_GFX_TARGETS="gfx1200;gfx1201;gfx1036"` is one lane-neutral pin: RDNA4 plus the RDNA2 iGPU,
  on Linux (torch) and Windows (torch, MIGraphX, ggml-hip). Windows pins the gfx1036 device
  wheel. `test-rocm-gfx-targets-parity.sh` holds the bash and PowerShell checks to one verdict.
  The pinned gfx120X-all tarball's rocBLAS has no gfx1036 kernels, so on Windows the iGPU still
  takes the Vulkan llama.cpp build.
- AGENTS.md gains the one-ROCm rule; 23 new mutation recipes are proven, and the recipes the move
  touched are retargeted and re-proven.

## 2026-12-07 — LiteRT-LM 0.20.1: the WebGPU accelerator and sampler are built from source

- `LITERT_LM_VERSION` moves 0.18.0 → 0.20.1. 0.20 drops the prebuilt
  `libLiteRtWebGpuAccelerator.dll` and `libLiteRtTopKWebGpuSampler.dll`. Both now come from ML
  Drift (`google-ai-edge/ml-drift` @1b18771f, public and Apache-2.0) and LiteRT v2.4.1
  (`LITERT_REF` 28e1e805). `litert_lm_main.exe` links them statically on every amd64 variant.
  The rocm lane also builds `//runtime/components:libLiteRtTopKWebGpuSampler` and
  `@litert//litert/runtime/accelerators/gpu:libLiteRtWebGpuAccelerator`, and stages them with
  the `libLiteRt.dll` the sampler imports. No closed binary is left in this backend.
- LiteRT's `third_party/dawn/workspace.bzl` fetches the Dawn source without a sha256.
  `Set-LitertLmDawnSourcePin` adds a `patch_cmds` entry to `@litert` that writes
  `LITERT_LM_DAWN_SOURCE_SHA256` (new, the measured sha256 of `dawn v20260720.160313`) into that
  rule. A `grep` then fails the fetch when the line it anchors on moves.
- `webgpu_dawn.dll` is pinned on every lane now, not only rocm: the static accelerator delay-loads
  it. `LITERT_LM_WEBGPU_DAWN_SHA256` is 0.20.1's git-LFS oid. `LITERT_LM_WEBGPU_ACCELERATOR_SHA256`
  and `LITERT_LM_WEBGPU_SAMPLER_SHA256` are deleted everywhere.
- 0.20 declares the Android repositories as `maybe(android_sdk_repository, path = ...)`, so the
  old `.Replace` had silently become a no-op. `Edit-LitertLmAndroidRepository` accepts that shape,
  still comments out the pre-0.20 one, and throws on anything else. `ANDROID_*` is removed from
  bazel's env, so `@androidsdk` is rules_android's empty repository.
- The clang-cl aquery gate covers every built target, not only the exe. `rocm-checks\LiteRtLm.ps1`
  also loads `libLiteRt.dll` (`LiteRtCreateEnvironment`).
- `bump_versions.py spec_litert_lm` derives the Dawn source pin: WORKSPACE's `LITERT_REF` →
  LiteRT's `_DAWN_VERSION` → the archive's sha256. It fails loudly when the Dawn rule fetches
  anything else. New `Build.LitertLmWorkspace.Tests.ps1` and ten mutation recipes, all biting.
- The licence rows now name ML Drift and LiteRT as built from source, Apache-2.0. The "closed
  source" claim about the ai-edge-litert wheel's accelerator now reads "prebuilt".

## 2026-12-07 — OpenCV 5.1.0, and the fixes upstream absorbed are gone

- `OPENCV_VERSION` moves to 5.1.0 (opencv `e4f78fbcf1a7`, contrib `b67a855188a3`).
- Deleted, each checked against the 5.1.0 sources: the Linux MLAS `MlasHGemmSupported` stub
  (opencv#29362) and the two FFmpeg 8/9 backports `002a`/`002b` (opencv#30513), so
  `linux/scripts/patches/opencv/` and both of its `Dockerfile.media` mounts are gone. The Android
  build drops the same stub.
- Windows drops `002-mlas-clangcl-force-include`, `003-mlas-windows-skip`, the inline MLAS skip
  guard, the `<cstring>` prepend loop and the `mlasi.h` NEON guard: upstream builds bundled MLAS on
  Windows only for MSVC on arm64 (opencv#29343, opencv#30332). Also gone: `004-dnn-ort-profiling-wchar`
  (opencv#29309), contrib `001-cudev-windows-llp64` (opencv_contrib#4144),
  `Get-Ffmpeg9AvcodecConfig.ps1` (opencv#30513), three `windows/upstream/` submissions and the
  staged `docs/upstream/patches/opencv-*.patch`. `001-cmake-clang-cl-compat.patch` is rebased.
- No literal OpenCV version is left. `build-opencv.sh` and the Android script require the pin;
  `Dockerfile.android` now forwards `OPENCV_VERSION`, so the Android OpenCV stops building a fixed
  5.0.0. The GStreamer `opencv4.pc` version and the patch-drift fallback read the pin too.
  `test-opencv-version-pin.sh` guards it, with three mutation recipes.
- `upstreamable-patches.md` entries 2, 6 and 20 are marked fixed upstream (20 by opencv#29455;
  the `complex.h` shim stays).
- Watch on the next chains. The Linux MLAS source list matches 5.0.0's (the RVV, LoongArch and
  `flashattn.cpp` sources were already there); what changed is arch detection, the Windows gate
  and MLAS threading (`cv::getNumThreads() * 4`). riscv64's RVV kernels are still where a
  regression would show first. On Windows arm64, `WITH_KLEIDICV` is now offered for clang-cl and
  defaults ON, so that lane may configure KleidiCV for the first time.

## 2026-12-07 — The Windows S3 opt-out reaches every RUN

- `KATAGLYPHIS_SCCACHE_S3_ENFORCE` joins the sccache secrets: `Get-BkSccacheConfig -S3Enforce` passes
  it with the S3 level, and all 16 sccache RUNs mount it. `Build-Buildkit.ps1` no longer drops the
  S3 level on an opt-out host; the RUNs warn instead of failing, as on Linux. Adding the mount
  re-keys the 16 RUNs once (owner-approved).
- Three new mutations; 65 recipes that quote the secret block moved with it.

## 2026-12-07 — install_paths.hpp's doc comments are clean for Doxygen

- Three `///` lines named `lib/<name>/` and `%LOCALAPPDATA%\<app>`, which Doxygen read as HTML tags and a
  command: four warnings that grew AccelerANTgine's warning census. They are code spans now.

## 2026-12-07 — ShellCheck 0.12.0, and the tree is clean under it

- `tool-pins.env` moves `SHELLCHECK_VERSION` to `v0.12.0` with all four checksums.
- 0.12.0's SC2337 found 99 `grep -q`/`-m` calls fed by a pipe under `pipefail`, where an early
  match can SIGPIPE the producer and turn a match into a failure. Each now reads a here-string or
  `< <(cmd)`; where the producer's status counted, it is captured first
  (`out="$(cmd)" && grep -q … <<<"${out}"`). Three workflow `run:` blocks got the same fix.
  `free-threaded-store.sh` had a live case: a non-library `ERROR:` line could read as deferred.
- SC2336 (`cp -r` to `cp -R`, 23 sites) and SC2115 (`${var:?}` before `/*`, 5 test sites) fixed.
- New one-owner helpers keep the gates flat: `_ffmpeg_lists_filter`,
  `_gst_prefix_has_libgstreamer`. The stale `media-env.sh` SC2034 freeze row is deleted (0.12.0
  models `set -a`); no row was added.

## 2026-12-07 — The heavy pins move: CUDA 13.5, TensorRT 11.5, LLVM 23.1.7, ROCm 10.2

- CUDA 13.5.0 with cuDNN 9.29, TensorRT 11.5.0.63 and `TENSORRT_LINUX_CUDA=13.5`. Both apt
  repos (x86_64, sbsa) serve `11.5.0.63-1+cuda13.5`; `TENSORRT_ZIP_SHA256` is measured from the
  full 1,988,739,155-byte Windows zip. The stale "stage the zip by hand" comments now describe the
  download that `Install-Tensorrt.ps1` already does.
- LLVM 23.1.7 on both lanes; `LLVM_COMMIT` is the peeled tag, the Windows source and aarch64
  archive digests come from the release assets, and both AArch64 patches still apply.
- ROCm 10.2 with MIGraphX 2.19.0 (tag `rocm-10.2`) and the rocMLIR commit its requirements name;
  the Windows `TORCH_ROCM_WINDOWS_*` wheels move to 10.2.0, self-measured.
- FFmpeg n9.1, OpenVINO 2026.5.0, ArmNN v26.12 with ACL v53.3.3, IREE v3.14.0, vvdec v3.3.0,
  ml-dtypes 0.7.0, cloudpickle 3.1.3, binaryen `version_134.a`, Vulkan 1.4.363.1, Temurin
  21.0.13.1+2, Android cmdline-tools 17093898, DXC, llama.cpp b13043, sqlite3-wasm, WebDAV client.
- Tools: ty 0.0.115 (one new finding fixed in code), Renovate CLI 44.264.1, nerdctl 2.4.3, the
  Dockerfile frontend 1.29.0, blackbox-exporter v0.30.0, markdown-it-py 4.3.0, Python 3.15 in the
  Ansible lane.
- Held, with the reason: PyTorch 2.15 ships no `cu130` wheel and torchvision 0.29.2 no win_arm64
  wheel; OpenCV 5.1.0 breaks seven of our patches on both lanes; DeepStream 9.2 has no SBSA
  container on NGC yet; LiteRT-LM 0.20 dropped the WebGPU DLLs we ship; ORT and GenAI still have no
  upstream source.
- `bump_versions.py --write-all --only` may name report keys. `sync_versions.py` now holds
  `Resolve-ContainerImageValue` fallbacks to the pins, aliases included, and leaves empty ones
  empty; it found `GIT_VERSION` and the TensorRT CUDA line stale. The MIGraphX build checks the
  rocMLIR commit against MIGraphX's requirements, and a suite fails any fetched dependency that
  skips that check.

## 2026-12-07 — One C++ header turns a path into UTF-8 in every consumer

- `shared/native/utf8_path.hpp` (asset `utf8-path-native`) holds BeschleunigerBallett's
  `utf8PathText`, `utf8PathBytes` and `narrowPath`, which AccelerANTgine needs for GLib and its log.
  `test-utf8-path.sh` compiles it as C++17 and C++23 and holds four mutations.

## 2026-12-07 — One C++ header finds a program's files in every consumer

- `shared/native/install_paths.hpp` (asset `install-paths-native`) merges BeschleunigerBallett's
  `InstallPaths.hpp` with AccelerANTgine's four own lookups of the executable and the XDG cache. The
  consumer passes its app name and its marker folder. A relative `XDG_CACHE_HOME` now counts as unset
  in AccelerANTgine too, as the XDG spec says.
- `test-install-paths.sh` moves here from BeschleunigerBallett with its six mutations, plus three
  for the marker folder, the refused `..` and an empty app name.

## 2026-12-07 — A RUN given the shared S3 level fails when it does not use it

- The Linux drain (`sccache-s3-level.sh drain`) ends with `sccache_s3_check` and exits 1 for a
  compiling RUN whose secret configured the S3 level when the server started without it, its stats
  do not parse or show no per-level counters, level 1 saw nothing after level-0 misses, or failed
  S3 writes survived the re-upload. Before, each only warned and the drain always exited 0.
  `sccache_start_server` records its outcome for the drain in `$TMPDIR/sccache-s3-<uid>.state`.
- Windows: `Complete-SccacheServerSession` reads the same verdict before the stop
  (`Get-SccacheS3Check`) and throws after the log dump; any failed S3 write fails, since this lane
  re-uploads none. `Start-SccacheServerSession` records a dropped level in
  `KATAGLYPHIS_SCCACHE_S3_DROPPED`.
- No secret, or an endpoint the driver or the RUN cannot reach, still builds on disk or WebDAV,
  with a `sccache-s3-check|` note.
- Opt-out: `KATAGLYPHIS_SCCACHE_S3_ENFORCE=0` turns the failure into a warning; a Linux RUN reads
  it from its environment or its secret, and `Build-Buildkit.ps1` builds that run without the S3
  level, since a Windows RUN has no channel for it that keeps the cache keys.
- Tests: `test-sccache-s3-level.sh`, `SourceBuild.SccacheS3Check.Tests.ps1`; 24 new mutation
  recipes and two re-anchored drain recipes. Docs:
  [`build-cache-tiers.md` § The S3 level check](docs/build-cache-tiers.md#the-s3-level-check),
  [`windows-build-resources.md` § Two cache levels](docs/windows-build-resources.md#two-cache-levels),
  [`failure-modes.md`](docs/failure-modes.md#a-compiling-run-fails-with-sccache-s3-check-fail).
- The sccache RUNs that mount `sccache-s3-level.sh` (Linux) and the Windows stages that copy
  `WindowsSourceBuild.Common.psm1` re-key once.

## 2026-12-07 — The version sweep follows upstream layouts that moved

- New pin `VULKAN_RT_WINDOWS_VERSION=1.4.363.0`. LunarG publishes no Runtime Components zip
  for SDK 1.4.363.1, so the Windows loader and lavapipe layers stopped reading `VULKAN_VERSION`.
  `spec_vulkan` picks the newest `windows.json` release at or below `VULKAN_VERSION` whose x64
  and ARM64 zips both exist, and moves both `VULKAN_RT_WINDOWS_*_ZIP_SHA256` with it. The
  module edit sits in `Dockerfile.base`'s pre-VS COPY, so the next Windows chain re-pays the
  VS layer.
- binaryen takes the newest tag whose release serves all three tarballs (`version_134` is a
  bare tag; its release is `version_134.a`).
- `ANDROID_SDK_VERSION` and `TEMURIN_JDK_WINDOWS_VERSION` move from MANUAL to the safe tier.
  The cmdline-tools download must match Google's sha1 before its sha256 is pinned. The Temurin
  zip's `.sha256.txt` must match Adoptium's API.
- LiteRT-LM GPU pins try each known location in order. When every location is missing, the
  error lists each URL with its status. `--write` no longer fetches report-tier extras.
- A failed fetch names its URL and HTTP status (`FetchError`). `test-bump-upstream-feeds.sh`
  and seven mutations guard these changes.

## 2026-12-07 — Renovate round: ORT looks up on PyPI, FROM contexts count as checked

- `github.com/microsoft/onnxruntime` and `onnxruntime-genai` return 404, and the CodeLinaro
  mirrors stop at v1.10.0 and v0.9.1. Owner-authorized exception: both `versions.env` annotations
  look up `datasource=pypi` until GitHub serves them again. The keys keep the `v`-prefixed source
  tag, and PyPI proposes unprefixed values, so a bump stays a hand edit (packageRule #780).
- `renovate_planner.py` counts a `FROM <context> AS <stage>` that has an adjacent
  `# hadolint ignore=DL3006` proof as `named-build-context`. `Dockerfile.sdk`'s `hub-scripts`
  stage carries that proof. Without one, a bare FROM stays NOT CHECKED (`test-renovate-skipped.sh`;
  mutation `renovate.from-context-needs-its-dl3006-proof`).
- Applied the tool-level pins that `bump_versions.py` moves with their checksums (CMake 4.5.1,
  Node, uv, sccache 0.21.0, PowerShell 7.7.0, Pester, Flutter 3.50.2, Chrome for Testing 158, QNN
  2.52.1, the Ubuntu and Server Core digests, …), plus the lock files and the DocumANTation
  gitlink. Renovate's config leaves the heavy `versions.env` pins to a human: CUDA, LLVM, OpenCV,
  FFmpeg, Torch, ORT, LiteRT and others are reported, not moved. ShellCheck stays at v0.11.0:
  v0.12.0 adds SC2336/SC2337 findings across the build scripts, so it moves only together with
  their fixes.
- `linux/scripts/run-user-unit.sh` starts a bounded user unit that keeps the caller's `PATH`.
  `chain-latest.sh` uses it, and the documented preflight recipe now does too. A bare
  `systemd-run` unit lost `~/.local/bin`, so preflight lacked `uv` and failed 31 suites and three
  gates. `preflight.sh` now refuses once with `uv is not on PATH` when a uv-backed gate is
  selected (`test-run-user-unit.sh`, `test-preflight-host-tools.sh`).
- `ruff` and `ty` in `quality/pyproject.toml` wait for approval like their `tool-pins.env`
  twins. The apply had moved only the pyproject copy of `ty`, and `python-static` refused the
  split pair. `test-renovate-annotations.sh` fails any quality dependency that is gated on one
  side only.

## 2026-12-06 — Run it locally first names the image to pick

- `docs/consumer-image-contract.md#run-it-locally-first` says which image a local run takes: the
  one the lane uses, from the same registry (`:latest`, `:latest-nvidia`/`:latest-rocm`, the
  arm64/riscv64 platform of the manifest, `:winamd64` on Windows). GitHub comes first only for what
  this host lacks.

## 2026-12-06 — Every docs site opens in the visitor's colour scheme

- The owner chose the browser's setting for all sites (docs/decisions.md). Sphinx and rustdoc
  already follow it; `dartdoc_build_follow_browser_theme` replaces `dartdoc_build_default_dark`. It
  puts a script after `<body>` that applies `prefers-color-scheme` unless the theme button saved a
  choice. `tests/test-dartdoc-theme.sh` and three mutations guard it.
- The five `dartdoc-build.sh` steps that need the generated tree now return when it is missing,
  even without `errexit`; before, they ran on with an empty path.
- The Dart sites take it up when their hub pin moves past this commit.

## 2026-12-06 — The Flet install finds libpython in a full listing, not in a pipe that pipefail breaks

- Fix: `install-flet-build.sh` looked for `libpython3.14.so` with `tar -tzf | grep -m1` under `set -o pipefail`.
  grep stopped at the first match. tar, still listing the stdlib after it, died of SIGPIPE, and pipefail turned that
  into "carries no libpython3.14.so". The amd64 runtime lane failed there on 2026-12-06, though the pinned
  archive carries the library. The listing is now read whole, then searched. `test-flet-build.sh`'s fixture puts
  3000 stdlib entries after libpython, so the staging case fails on the old pipe.

## 2026-12-06 — Every family README holds the README shape; the census is empty

- The hub README's two extra sections move out. The published-images table already has its home
  in `docs/overview.md#published-images-and-tag-hints`. The generated version snapshot moves to
  `docs/overview.md`: `sync_versions.py` writes it there, and `test-version-snapshot.sh` follows.
- ModelANT#17 and AssetANT#9 moved their catalogs into their docs, so `readme-structure.census` loses
  its last rows: no family README needs an exception.

## 2026-12-06 — Every family repository runs its checks locally first

- Owner rule: checks run in the family image on a local host before GitHub runners, and pulling
  `:latest` is always worth it. `consumer-image-contract.md` § Run it locally first says how; the
  AGENTS template's § 5 and the hub's AGENTS.md link it.

## 2026-12-06 — The fleet's Ansible has one pin, which Renovate bumps, CI lints with and pi-1 installs

- Fix: `ansible.yml` pinned the community package at 14.4.0 while pi-1's `~/venvs/ansible` runs 15.1.0 (core 2.22.1),
  though the pin is meant to follow that venv's major release. ansible-core 2.21 patches CPython's private
  `dataclasses._is_type`, which Python 3.15 removed, so Renovate's Python 3.15 bump (#543) failed at import.
  2.22 lists 3.15. The workflow and `linux/ansible/README.md` name 15.1.0.
- New: `linux/ansible/requirements.txt` (`ansible==15.1.0`) and `requirements-lint.txt` (`ansible-lint==26.11.1`).
  `ansible.yml` installs from both. *Update the fleet* (`manage_ansible_venv`) installs `requirements.txt` into pi-1's
  `~/venvs/ansible` instead of `pip install -U ansible`, so the host takes only a version CI linted. Renovate reads both
  files and bumps them in one PR (`fleet ansible`) once a release is three days old.

## 2026-12-05 — Docs sites on GitHub Pages from a repository's Markdown

- `build-docs.yml` gains `builder: markdown`: `build-markdown-site.sh` stages the README and every tracked
  Markdown page with `stage_markdown_site.py`, then `build-docs.sh` builds them with `-W` in the hub's docs
  stack and DocumANTation's theme. `build-docs.sh` takes `DOCS_SOURCE_DIR` and `DOCS_HTML_DIR` for that.
- `docs-pages.yml` deploys `build-docs.yml`'s checked site to GitHub Pages, for AssetANT and ModelANT
  (owner decision 2026-12-05). [docs-sites.md § GitHub Pages](docs/docs-sites.md#github-pages).

## 2026-12-06 — sccache on Garage: a 100 GiB cap again, and objects unused for 60 days go

- `sccache-s3-evict`: once a day it deletes every object no build read or wrote for `MAX_AGE_DAYS` (60). It starts only once the read records reach back that far, so an unrecorded read never looks like no use.
- `CAP_GB` 100 (was 60), the bucket quota 110 GiB and the layout capacity 150 GB, now that the Nextcloud backups left the disk of srv-1.

## 2026-12-05 — README shape: highlights, intro paragraphs and extra sections may only fall

- `verify_readme_length.py` also grades a README's shape: at most six `## Highlights` bullets, one
  paragraph before the first section, and no section beyond the template's four. Owner decision
  2026-12-05: only improve. `docs/scripts/readme-structure.census` holds each repository's
  `develop` figures over a limit, so no consumer turns red; a figure may not grow past its row.
  [code-quality-tooling.md § README length](docs/code-quality-tooling.md#readme-length-readme-length).

## 2026-12-05 — one layout in every repository: BACKLOG.md, quality-report.toml, agents-drift

- New: `shared/templates/BACKLOG.md.template` and `shared/templates/quality-report.toml.template`. Seven repositories had no `BACKLOG.md`; four had no `quality-report.toml`, so `agents-drift` could not run there.
- Changed: [repository-family.md](docs/repository-family.md) § How a repository is laid out. Every repository but the profile page keeps all six files, runs `agents-drift`, and links `AGENTS.md`, `BACKLOG.md` and `CHANGELOG.md` from its README. The Contributing line names both Renovate routes, the App and the local CLI.
- Consumer PRs that apply it: BeschleunigerBallett#54, WebDavClient#44, ANThology#10, AssetANT#6, ModelANT#14, jotrockenmitlocken#82, DocumANTation#44. In ANThology the gate found `docs/chat-widgets.md`, a guide on no page of the site.

## 2026-12-05 — The dartdoc guide parser is back at markdown-it-py 4.2.0, the image's

- #527 moved `quality/dartdoc` and `dartdoc-guides.requirements.txt` to markdown-it-py 4.3.0 while the
  published family image (built 2026-11-26) carries 4.2.0. Docs builds render guides offline against the
  image, so every guide-rendering site failed: OxidANT's `docs / Build and check the site` since 2026-12-04.
  Both files are back at 4.2.0; `quality/pyproject.toml` keeps 4.3.0, which the image does not hold.
- A Renovate rule puts markdown-it-py and mdurl in `quality/dartdoc` behind dashboard approval, so they move
  with an image rebuild, as `check-python-runtime.sh` already requires.

## 2026-12-05 — Nextcloud AIO backs up straight to the NAS; srv-1 keeps no copy

- srv-1 mounts the share's `nextcloud/srv-1` and AIO writes its Borg repo there, keeping the newest 3 archives. The local repo (64 GB) is gone.
- `backup_nextcloud_on_nas` (host_vars): the weekly run copies nothing for that host but still reads its repo back, so `BackupCopyStale` and the verified metric keep watching it.

## 2026-12-05 — The develop-red watch reads an open issue behind a newer closed one

- Fix: `develop_red.latest_issues` kept only the newest issue per workflow. #508 (Linux x64 · preflight + mutation
  gate) was opened first, #547 for the same workflow later. Once #547 closed, the watch never read #508 again, so it
  stayed open while every job it lists was green. An open issue now wins over a newer closed one.
  `test-develop-red.sh` replays the case. Fleet health's open-issue count reads the same list and now counts it.

## 2026-12-05 — DocumANTation at 36f12c8: prose keeps normal white-space

- `third_party/DocumANTation` moves from `b7047b4` to `36f12c8` (DocumANTation#43). Its `custom.css` set
  `white-space: pre-wrap` on every article section, so each source line break inside raw HTML showed as a
  blank line (the gaps in landing cards and README headers), and `overflow-wrap: anywhere` broke words in
  table cells. Every site built with the vendored theme picks the fix up on its next build.

## 2026-12-05 — Every non-archived GitHub repository on the NAS every 3 days, the newest 3 sets kept

- New: `linux/ansible/playbooks/backup-github.yml` copies a mirror of each non-archived GitHub repository of the gh login on pi-1 to the NAS as `github/<stamp>/<repository>.git`. Semaphore starts it daily (*Back up the GitHub repositories*, 01:15); it writes a set once the newest is 71 hours old and keeps the newest 3. [The Ansible README](linux/ansible/README.md#github-repositories-on-the-nas) says how to restore.
- A set is renamed from `<stamp>.partial` only once every copy's branches and tags match the mirror's and each commit is in it.
- `linux/ansible/tasks/backup-nas-mount.yml`: the NAS mount moved out of `backup.yml` unchanged, so both playbooks share it.
- New alert `GitHubBackupStale` (newest set older than 4 days); `BackupCopyStale` leaves the GitHub source to it. Both have a case in `rules_test.yml`.

## 2026-12-05 — windows_exporter 0.32.2: the nightly exporters run no longer tries a downgrade on win-1

- Fixed: *Deploy the exporters* and *Check for drift* failed on 2026-12-05. win-1 has had windows_exporter 0.32.2 since 2026-12-04, and the MSI of the pinned 0.32.1 exits with 1603 (*A later version of windows_exporter is already installed*). `WINDOWS_EXPORTER_VERSION` in `linux/scripts/01-core/tool-pins.env` is now 0.32.2, the current release (2026-12-01).

## 2026-12-05 — The Raspberry Pi himbeergsaelzweckle joins the fleet

- New: `himbeergsaelzweckle`, a Raspberry Pi 4 (8 GB) on Debian 13 with its root on a USB SSD, is in `linux/ansible/inventory/hosts.yml` (group `pis`) and the fleet table of [the Ansible README](linux/ansible/README.md#the-fleet). Its address and user are in the gitignored `host_vars/himbeergsaelzweckle/private.yml`.
- Its tracked `host_vars/himbeergsaelzweckle/main.yml` keeps the journal on disk (`journal_persistent_max_use: 500M`) and reads the SSD's health through its USB-SATA bridge (`smart_device: "/dev/sda;sat"`), as on pi-1.
- `monitoring-agents.yml` gave it ufw, nerdctl-full, node_exporter, Alloy and the SMART exporter. Prometheus scrapes it in the `node` and `smart` jobs, Loki has its journal, and the blackbox exporter checks its cat cam (`catcam-himbeergsaelzweckle`, in pi-1's gitignored `monitoring_probes`).
- [The monitoring README](linux/monitoring/README.md) names it where it lists the hosts that got ufw and nerdctl-full and those with SMART over a USB bridge.

## 2026-12-05 — Renovate runs every 3 days: the App's PRs and the Snapdragon's report

- New: `linux/scripts/renovate-scheduled-report.sh` runs the fleet in report mode and keeps the log under `logs/`. Its test is `linux/scripts/tests/test-renovate-scheduled-report.sh`.
- New: `windows/scripts/host/Install-RenovateReportTask.ps1` registers the task that starts it through WSL every third day at 06:00. The doc is [renovate-scheduled-report.md](docs/renovate-scheduled-report.md).
- Fix: the page is in the `docs/index.rst` toctree, and the test checks the log path the wrapper prints. The missing toctree entry and the test's unused `OUT` had turned develop red at `fd92b99d`.
- Not yet run on the Snapdragon: the first real run and the task registration.

## 2026-12-05 — Renovate: the App rule matches the 2026-12-02 decision

- AGENTS.md, dependency-updates.md, default.json and tool-pins.env now say the Renovate GitHub App runs on the family repos. The preset sets no schedule, so the App's PRs open at any time. The docs had said "before 4am on monday", which is not Renovate's default.
- docs/decisions.md has the 2026-12-02 row, superseding 2026-09-09.
- Open: a weekly window needs `schedule` in default.json.

## 2026-12-03 — the Forgejo mirror has a setup script and a test

- New `linux/scripts/forgejo-local-mirror.sh`: `up`, `admin`, `mirror`, `sync`, `status`, `down`, `firewall`, with `--dry-run`.
  Its defaults rebuild the running proof of concept; a throwaway instance runs with `FBM_*` overrides.
- New `linux/scripts/tests/test-forgejo-local-mirror.sh`: the plans, the masked admin password, the shim and the firewall text.
- `docs/forgejo-local-mirror.md`: a section to set the instance up again.

## 2026-12-03 — a local Forgejo mirror of BeschleunigerBallett (proof of concept)

- New page `docs/forgejo-local-mirror.md`: a pinned Forgejo container on the local network, a pull mirror with an hourly sync,
  no CI yet, and the git shim with its risk.
- `docs/linux-host-setup.md` section B3d: rootless containers (uid mapping, the image home, submodule paths).
- `docs/failure-modes.md`: the refused old submodule URL and a rootless `Permission denied`.
- `docs/decisions.md`, `docs/INDEX.md` and the `docs/index.rst` toctree: the owner's decision and the links.

## 2026-12-03 — the backup's monitoring argv lists fit the 180-column lint

- `linux/ansible/tasks/backup-monitoring.yml` had two flow lists of 196 and 197 characters. ansible-lint failed on them,
  so the Ansible and monitoring lane was red on develop. Each list is now one item per line; the parsed tasks are
  unchanged.

## 2026-12-02 — the Windows self-test takes the NTFS data-root that a ReFS D: is staged to

- `actions-selftest.yml` expected `D:\docker` on every runner. Where D: is ReFS, `set-docker-data-root` stages NTFS
  under R: to Y:, so the self-test went red. It now takes the root the action reports, requires NTFS, and compares
  it with the daemon's `Docker Root Dir:` from plain `docker info`.
- The probe check compares with that root, and the deep prepare lane applies the same rule. `docker info --format`
  prints nothing on these images, so the old live check failed on NTFS too.
- `test-selftest-docker-root.sh` runs the three gate steps under mocked volumes and a mocked daemon. A D:-only
  expectation and a `--format` read both fail it.

## 2026-12-02 — the IREE stage suite sandboxes its host cache; ty keeps flet's import ignore

- `test-iree-wheelhouse-stages.sh` gives each run an empty host-stage cache under its sandbox. A stale entry under
  `/var/cache/iree-host` made it red, and the fake Python counted the cache key's `--version` call as packaging.
- `flet-build-shim.py` keeps `ty: ignore[import-not-found]` on `flet.version`. The python types gate runs in the
  quality environment, which has no flet, so ty failed on that import once the ignore was gone.

## 2026-12-02 — Renovate applies Gradle build scripts and setup-dotnet's version; CON341 skips loudly on Git Bash

- `renovate_locator.py` has a `gradle` finder: a plugin `id("x") version "v"` and a `"g:a:v"` coordinate, Groovy and
  Kotlin DSL; a variable or template refuses. `github-actions` also places `dotnet-sdk` in an `actions/setup-dotnet`
  step's `dotnet-version`. The audit reads both independently (`renovate_gradle.py` tokenizes the script). Before
  this, OmniAccelerANT's 7 Gradle declarations and 3 `dotnet-version` inputs were refused as having no locator.
- CON341: `test-ort-package-proof.sh` skips (exit 77) without real symlinks, and its mode-bit case is waived where
  `chmod` sets no bits (Git Bash decides `-x` from content), so a Git Bash pre-push no longer fails it unmutated.

## 2026-12-02 — sqlite3.wasm is the 3.9.2 build

- `SQLITE3_WASM_VERSION=3.9.2` and its `SQLITE3_WASM_SHA256` (the release asset's, `e7451780…`), with the consumers'
  `sqlite3` Dart package moving to 3.9.2 in the same round; `check-web-artefacts.py` fails a consumer whose lock stays at 3.8.0.
- Tests: `test-check-web-artefacts.sh`; `setup-sqlite3-wasm.sh` fetched and verified the asset in the image.

## 2026-12-02 — Garage's version and digest are pinned; an installer moves the host binary

- `tool-pins.env` pins `GARAGE_VERSION=2.6.0` and the binary's SHA256. The keys are `# noforward`: host only, no image
  reads them. The host already ran v2.6.0 with that digest; the sccache README still said v2.5.0, now corrected.
- `spec_garage` (`docs/scripts/bump_tools.py`) reads the newest stable Forgejo release. `bump_versions.py --write
  --only GARAGE_VERSION` moves the version and its digest. The digest is hashed from the release's own binary, and
  only on a write.
- `linux/host-config/install-garage.sh` is a dry run unless `GARAGE_INSTALL_CONFIRM=1`. It refuses a digest mismatch,
  keeps the previous binary, restarts `garage.service` only when no connection is open on :3900 and
  `sccache-evict.service` is idle, and `--rollback` restores the kept binary.
- Tests: `test-bump-garage.sh`, `test-install-garage.sh` (a fake release, stubbed `systemctl`, `ss` and `install`).
  Mutations: `sccache.garage-install-digest-gate`, `sccache.garage-restart-idle-gate`, `sccache.garage-stage-failure-loud`
  (the declared `sccache` family; no gate owns the installer file).
- The sccache suites share one line counter, `t_count_lines` in `test-harness.sh`. That clears the duplicate the code
  duplication gate reported.
- Not run here: a restart of the live `garage.service`, and an install on the live host.

## 2026-12-02 — sccache is mozilla's v0.20.1; Renovate reports it, one command applies it

- Both lanes install mozilla's release: `SCCACHE_LINUX_VERSION` and `SCCACHE_WINDOWS_VERSION` are 0.20.1, riscv64
  included. Before this, the hub's build was the only one with both fixes; 0.20.x now carries them (#2809 in 0.20.0,
  #2876 an ancestor of v0.20.1). 0.20.1 also fixes 0.20.0's GHA startup regression.
- riscv64: the release asset is built `+crt-static` (upstream's CI matrix sets it), the flag the hub build needed after
  its musl loader failure. Not run on riscv64 here.
- Renovate: a `# renovate:` hint on `SCCACHE_LINUX_VERSION` (`github-releases`, `mozilla/sccache`). It reports on the
  dashboard and never applies.
- Apply: `python3 docs/scripts/bump_versions.py --write --only SCCACHE_LINUX_VERSION` moves the version, the four
  SHA256s (GitHub's release digests) and `SCCACHE_WINDOWS_VERSION`. Then `sync_versions.py --write` (the Windows
  Dockerfile ARG mirror and the dependency table), `generate_sbom.py --write` and `generate-website-licenses.py --write`.
- `spec_sccache` (`docs/scripts/bump_tools.py`) and its SAFE row. The hub's sccache build and `sccache-release.yml` are
  no longer installed and are not deleted yet.
- Tests: `test-bump-versions.sh` covers the spec offline; `test-sccache-pinned-install.sh` asserts the shipped pins name
  mozilla's host (a hub base fails 3 assertions); `SourceBuild.OrtCudaLauncher.Tests.ps1` asserts 0.20 or later.
- Cold cache: 0.20.0 hashes the input file name for C/C++ (#2974), so every C/C++ cache entry misses once after the bump.
- Not run here: a Linux or Windows image build, the CUDA canary on 0.20.1, the riscv64 binary, and the Pester suite
  (pwsh is absent). The release tarball's layout is assumed to match the installer's `strip-components=1`.

## 2026-12-02 — a module-interface buster for sccache's cache key (CON336)

- `linux/scripts/01-core/sccache-module-buster.sh` (`sccache_module_buster`) and
  `windows/scripts/modules/WindowsModuleCacheKey.Common.psm1` (`Get-ModuleInterfaceBuster`) hash the `*.ixx` files
  under a source root, skipping `.git` and `build*`. A build driver exports the result as
  `SCCACHE_C_CUSTOM_CACHE_BUSTER`, so an interface edit makes the next compile a miss instead of a stale hit.
- Proven: `test-sccache-module-buster.sh` (9 assertions, sccache hit and miss in the CI image) and
  `ModuleCacheKey.Tests.ps1` (6 cases); three recipes bite. Not proven: the BeschleunigerBallett v1 to v2 rebuild with
  the buster set, and no consumer sets it yet. `docs/build-cache-tiers.md` has the adoption lines.

## 2026-12-02 — `backup_verify.py` passes ty again

- `tarfile.extractfile` returns `None` for a member that is no regular file, and ty refused `json.load` on that
  optional. The Home Assistant check now returns not-whole for it explicitly; before, the `TypeError` handler did.
  `test-ansible-backup.sh` passes, and the preflight's ty gate is clean.

## 2026-12-02 — a failed llguidance crate-licence stage leaves no scratch `CARGO_HOME` behind (CON327)

- `genai_install_llguidance_crate_licenses` refused through `err` before it removed its `genai-crate-licenses.*`
  scratch `CARGO_HOME`, so `test-llguidance-cargo-lock.sh`'s two refusal cases left both in `TMPDIR` and the
  preflight's leftover check failed the suite. The scratch directory now goes first; `lib.genai-llguidance-crates-fatal`
  follows the line.

## 2026-12-02 — `SourceBuild.GenaiOrt.Tests.ps1` loads the modules it calls; CON327's three red gates

- Run on its own (`Invoke-HarnessSuite.ps1 -Only`), 11 of its 27 cases failed with `Copy-BuildArtifact` and
  `Initialize-BuildDirectory` not found, before and after CON327; a full run had them from an earlier suite. It now
  imports `WindowsScripts.Shared` and `WindowsSourceBuild.Common` itself, and its foreign-file case matches either path
  separator: 27/27 on the Windows dev host and in `:latest`.
- CON327 left three preflight gates red: `SourceBuild.GenaiLicense.Tests.ps1`'s two refusal cases share one case,
  `third-party-licenses.md`'s GenAI section is split into shorter sentences, and `file-size.allow` records
  `Dockerfile.media`'s one-line growth.

## 2026-12-02 — the GenAI install carries llguidance's crate texts (CON327)

- Both lanes' GenAI install now stages `licenses/onnxruntime-genai/llguidance-crates/`, the original texts of the
  47 crates (48 on Windows) llguidance links in. `stage-cargo-licenses.py` reads llguidance's pinned lock after
  `cargo fetch --locked`, with the new `shared/upstream/llguidance/crate-license-policy.json`, which reviews
  unicode-ident's `AND` expression. The Linux artifact gate requires its `manifest.json` beside `llguidance-LICENSE`.
  Proved in the CI image against llguidance 94fa3912 for x86_64, aarch64 and riscv64 Linux and both Windows targets.
- Tests: `test-llguidance-cargo-lock.sh`, `test-genai-artifact-gate.sh` and `SourceBuild.GenaiLicense.Tests.ps1`;
  5 `lib.genai-*` mutations.
  [third-party-licenses.md § GenAI's own texts](docs/third-party-licenses.md#genais-own-texts).

## 2026-12-02 — the Windows dev host proves its host-red samples in the image (CON338)

- Three suites fail unmutated on the Windows dev host only: `test-lint-scope-init.sh`, `test-python-relocate.sh` and
  `test-doc-prose.sh`. The hooks already rerun such ids through `kataglyphis.imageRunner`; the clone lacked the
  setting. `docs/code-quality-tooling.md` names the runner for that host. Checked there: a staged
  `python-app-bundle.sh` reports `python.bundle.image-runtime-default` as host-red, proves it in `:latest` and
  commits without `--no-verify`.

## 2026-12-02 — the doc generators write LF on Windows too (CON337)

- `verify_doc_prose.py --write`, `test-doc-numbers.sh --update`, `verify_gate_registry.py --write` and
  `sync_versions.py --write` open their files with an LF `newline`, so a Git Bash run no longer rewrites
  `doc-prose.census`, the docs or the gate registry with CRLF. Checked on the Windows dev host: a census and a
  registry set to CRLF come back `i/lf w/lf`.

## 2026-12-02 — `endpoint-generate.mjs`: the browser's generate over an OpenAI-compatible endpoint (CON339)

- `shared/web/javascript/endpoint-generate.mjs` (shared asset `web-endpoint-generate-mjs`) posts messages and tools to
  `<url>/v1/chat/completions` and reads the streamed or whole answer under the text contract: calls, finish reasons,
  `json_schema` as `response_format`, `max_millis`, cancel and the endpoint errors. `endpointGen(endpoint)` is the gen
  backend for a loop such as OxidANT's `agentRun` (TP-W6.11, owner decision 2026-12-02).
- `test-endpoint-generate.sh` replays `openai-tool-calls.json`, `openai-stream-lines.json` and
  `openai-chat-answers.json` in node against a fake fetch; 18 `docs-site.endpoint-generate-*` mutations.
  [docs-sites.md § Generating text over an endpoint](docs/docs-sites.md#generating-text-over-an-endpoint).
- `test-harness.sh`'s `t_node_cases` runs a node suite built on `tests/node-cases.mjs` and passes a case only on its own
  `ok NAME` line: a substring match let a failed `stream` pass on `ok streamed`. `test-ort-web-generate.sh` uses it too.

## 2026-12-02 — `python-app-bundle.sh` waits for an image whose DNNL wheel carries `libdnnl.so.3` (CON191)

- Dropping the `libdnnl.so.3` allowance outright failed OrchestrANT's linux/x64 bundle on today's `:latest`, which was
  built before CON191. The allowance now applies only when the venv's `capi/` has the DNNL EP but no `libdnnl.so.3`;
  an image built with `lib/dnnl-runtime.sh` bundles it and leaves nothing unresolved.

## 2026-12-02 — the preflight is green again after CON191, CON319 and CON321

- `flet-build-shim.py`'s four `flet`/`flet_cli` imports exist only in the image, so ty skips them
  (`ty: ignore[import-not-found]`).
- The thirteen `FLET_*` pins that follow `FLET_BUILD_VERSION` carry `bump:hold`, and the four version keys among
  them are `FOLLOWS` rows in `bump_coverage.py`, so both bump audits pass on the real pin files.
- `gpu_source_profile.py` reviews the CON321 `Dockerfile.package` in its runtime profile; the earlier backend profile
  keeps its bytes.
- The DNNL staging case moves to `OrtPayload.Dnnl.Tests.ps1` with portable paths, and the module joins
  `licenses`/`onednn` as two segments, so the Linux mutation shards grade the four `lib.ort-payload-dnnl-*`
  recipes. `OrtPayload.Common.Tests.ps1` stays a Windows suite no recipe runs.

## 2026-12-02 — `Resolve-VulkanSdkBin` names the SDK it took

- Every pick now prints `Vulkan SDK: <Bin> (<why>)`: from `-VulkanSdkBin`, from `$env:VULKAN_SDK`, or the newest under
  `C:\VulkanSDK`. A GPU-host run could not tell which install it used. A Pester case checks the line and that the
  output stays the path alone.

## 2026-12-02 — Flet 1.1.4: the hub's `FLET_VERSION` and `:winarm64`'s Flet wheels follow `flet build` (CON321)

- `FLET_VERSION` and the `PYTEST_WINDOWS_ARM64_FLET*` wheels move from 1.0.5 to 1.1.4, the release `flet-build` builds
  APKs with, so an app's Python side and its Flutter client are one release. `flet-desktop` 1.1.4 adds `rich`, which
  the store already pins. OrchestrANT moves its three `flet` pins in the same step.

## 2026-12-02 — `:latest` builds a Flet APK offline on its own Flutter and JDK 21 (CON321, awaiting the image build)

- A probe in the local `:latest` (2026-11-26) built a stub app with flet-cli 1.1.4 on Flutter 3.50.1, JDK 21
  and NDK 30 for arm64-v8a and x86_64. A second build in a `--network none` container, from the warm caches,
  built the same APK. A PyO3 0.30 cdylib linked against Flet's `libpython3.14.so` for both Android targets.
- It took five changes. The shim names the image's Flutter, JDK major and SDK packages. The template takes
  AGP 9.3.1, KGP 2.4.20 and Gradle 9.5.0 from Flutter's `gradle_utils.dart`, since Flutter 3.50 needs AGP
  9.1.1 or newer. Every subproject is pinned to the image's NDK, build-tools, compileSdk and CMake. Seeded
  serious_python downloads are skipped. `flutter pub get --offline` runs before serious_python, and pip
  gets a wheelhouse.
- `06-packaging/install-flet-build.sh` does this in the package stage, before the emulator. It seeds
  `FLET_CACHE_DIR` with hash-pinned downloads (`FLET_*` in `versions.env`) and installs flet-cli from a
  hash-locked file. It stages `libpython` and a `pyo3-config.txt` per ABI under `/opt/android/python`,
  adds `x86_64-linux-android` and warms Gradle and pub with one stub `flet build apk`. The image ENV
  names `FLET_CACHE_DIR`, `GRADLE_USER_HOME=/opt/gradle` and `PUB_CACHE=/opt/pub-cache`.
- `test-flet-build.sh` covers it over fixtures and a fake curl, and 14 new `flet-build.*` recipes bite.

## 2026-12-02 — the Windows DNNL EP's oneDNN is pinned, and `Copy-ChainOrtBeside` stages it without `-All` (CON319)

- ORT clones oneDNN by tag with no checksum. `versions.env` now pins the tag ORT v1.31.1's `cmake/external/dnnl.cmake`
  names, `ORT_DNNL_WINDOWS_VERSION=v3.0.1`, and its commit, `ORT_DNNL_WINDOWS_COMMIT=51f9bd79…`. Both were read at
  `ONNXRUNTIME_WINDOWS_SOURCE_COMMIT` via the ROCm and Intel mirrors, as microsoft/onnxruntime answered "Not Found".
  The driver forwards both to the ORT stage.
- `Build-OnnxFromSource.ps1` refuses an empty or malformed pin and a `DNNL_TAG` other than the pin before the build.
  `Install-OrtDnnlRuntime` refuses a clone at another commit or tag before it stages `dnnl.dll`. `deps.json`'s
  Windows oneDNN row now reads the pin.
- `Copy-ChainOrtBeside` adds the DNNL provider, `dnnl.dll` and `licenses\onednn` whenever the chain has the provider,
  `-All` or not, and refuses a chain missing `dnnl.dll` or either text before copying anything.
- `SourceBuild.OrtCpuEp.Tests.ps1` and `OrtPayload.Common.Tests.ps1` cover it; 12 new mutation recipes bite.
  The SBOM regeneration also picks up CON191's Linux oneDNN row, which was missing. No image is built yet.

## 2026-12-01 — the DNNL EP ships the `libdnnl.so.3` it links (CON191, awaiting the image build)

- The provider's only RUNPATH beside `$ORIGIN` was ORT's build tree, so `:latest` had no `libdnnl.so.3` and an
  explicit DNNL session fell back to the CPU. `lib/dnnl-runtime.sh` copies it from `dnnl/install` into
  `onnxruntime-cpu/lib/` and repacks each DNNL wheel, GIL and free-threaded, with it in `capi/`. oneDNN's
  `LICENSE` and `THIRD-PARTY-PROGRAMS` go to `licenses/oneDNN` in both, and a missing text refuses the build.
- `python-app-bundle.sh` no longer allows `libdnnl.so.3` to stay unresolved, and `deps.json` lists oneDNN.
- `test-onnx-dnnl-runtime.sh` covers it over a fake build tree; six new `ort-chain.dnnl-*` recipes bite.

## 2026-12-01 — the Windows chain ORT builds the XNNPACK and DNNL EPs on amd64 (CON319)

- `Build-OnnxFromSource.ps1` configured neither, so `:winamd64`'s ORT 1.31 answered "XnnpackExecutionProvider is absent"
  (DNNL alike) to OxidANT's `kataglyphis_py_bridge`. amd64 now adds `onnxruntime_USE_XNNPACK=ON` and
  `onnxruntime_USE_DNNL=ON`, as the Linux chain does; arm64 is unchanged. A configure gate fails on either switch
  left OFF in CMakeCache.
- `dnnl.dll` is staged beside `onnxruntime_providers_dnnl.dll` with oneDNN's `LICENSE` and `THIRD-PARTY-PROGRAMS`,
  a `provenance\onednn.json` manifest and a notice in the wheel's `ThirdPartyNotices.txt`. A wheel gate requires
  the provider, those `dnnl.dll` bytes and the notice in `capi`. `deps.json` gains XNNPACK and oneDNN rows.
- `Test-Container.ps1` opens a session on each EP and requires it in `get_providers()`.
  `SourceBuild.OrtCpuEp.Tests.ps1` covers the args, both gates and the staging, and 14 new mutation recipes bite.
  Nothing is image-built yet: the next `:winamd64` chain is the proof, and CON319 stays open until it passes.

## 2026-12-02 — `set-docker-data-root` stages an NTFS VHDX on a ReFS drive

- Some `windows-2025-vs2026` runners now format D: as ReFS, and Docker's `windowsfilter` refuses it ("ReFS volumes
  are not supported"), so the daemon never started after the data-root move (OmniAccelerANT runs 46746568284,
  46804851025). On ReFS the action creates an expandable NTFS VHDX on that drive, mounts it under a free letter
  and points the data-root there. A failed start prints the service's Application events; the retry of 549d0cb00
  is gone, since it could not help.

## 2026-12-01 — the browser's generation loop applies a grammar's token mask (CON316)

- `ort-web-generate.mjs`: `generate({ guide })` compiles `json_schema` to a constraint and masks each draw. A schema
  without a guide stays `json_schema_unsupported`; one the guide refuses, or a mask with no token, is
  `generation_failed`.
- `ort-web-loader-check.js --chat FILE` replays the fixture and its tool cases through a consumer's chat layer.
  `lib/ort-web-fixture-verdict.js` grades the report, and the Chrome check decodes the schema case through a stand-in guide.

## 2026-12-01 — `lint-python.sh` gives Ruff its files 64 at a time (CON334)

- One Ruff call with every tracked Python file passed Git Bash's argument limit on Windows, and the push hook
  stopped with `uvx: Argument list too long` (reproduced with 700 files under a `--root`). `_ruff_check` now
  runs each pass in batches of 64 into one output file, and any failing batch fails the pass.
- `test-python-lint-gate.sh` checks the bound and a finding in the first and the last batch over 130 files
  with a logging `ruff` on PATH. Three new mutation recipes bite, and `python-lint.gate-tier-neutered` follows
  the script.

## 2026-12-02 — srv-1 watches pi-1, and tells the owner through Nextcloud

- An always-firing `Watchdog` alert goes to no receiver; `fleet-watchdog.sh` on srv-1 asks Alertmanager for it and
  Home Assistant for an answer every 5 minutes. Three misses send one Nextcloud notification, the recovery another; no
  account outside the house is needed. See `linux/monitoring/README.md#watchdog`.

## 2026-12-01 — the fleet's monitoring: fewer, truer alerts, disks, internet, backups read back, drift, HTTPS

- One outage, one alert: targets carry a `host` label, a host that is down holds back its other alerts, and warnings
  wait until 07:00. A host's behaviour is tracked in `host_vars/<host>/main.yml`, its secrets in a gitignored
  `private.yml`.
- pi-1's SSD reports SMART; the FRITZ!Box's WAN and two outside probes watch the internet; each backup reads its
  copies on the NAS back; *Check for drift* fails when a dry run would change a host.
- A fleet overview dashboard lives in the repository; Home Assistant's energy sensors are ready for Prometheus once a
  token is there. Semaphore, Grafana, Prometheus and Alertmanager are HTTPS through Caddy on 3443, 3444, 9443, 9444.

## 2026-12-01 — the fleet's alerts fit the fleet; the services are checked; Ansible has CI

- Alerts for a throttled or under-powered Pi, heat (a sensor over 150 °C is ignored), pi-1 under 1.5 GB available,
  swap thrashing, OOM kills, a reboot outside the Sunday update, a disk that fills in under three days, a read-only
  filesystem, a reboot pending for over 8 days, and the monitoring itself. `fleet-textfile.sh` writes the Pi's
  throttling, the reboot marker and pending upgrades for node_exporter's textfile collector.
- A blackbox exporter on pi-1 checks Home Assistant, Semaphore, Grafana, the webserver, the cat cams, the Tasmota plugs,
  the bitShake reader, Nextcloud, the NAS share, Garage and MQTT, and the certificates' expiry.
- `.github/workflows/ansible.yml`: `--syntax-check`, ansible-lint and the alert rules' unit tests on each change.
  `find-reachable.yml` replaces the two copies of the reachability play.
- pi-1 keeps its journal on disk; old windows_exporter installers are deleted; Semaphore's metrics are scraped.

## 2026-12-01 — `Resolve-VulkanSdkBin`: sync validation finds the newest Vulkan SDK

- `WindowsVulkanValidation.Common` gains `Resolve-VulkanSdkBin`: an explicit `-VulkanSdkBin`, else
  `$env:VULKAN_SDK\Bin` holding `VkLayer_khronos_validation.json`, else the highest `[version]` under
  `-SdkRoot` (`C:\VulkanSDK`) holding it, else an error naming both places. BeschleunigerBallett's
  `Invoke-SyncValidation.ps1` pinned `1.4.350.0`, and a host with 1.4.357.0 had to pass the path by hand.
- Seven Pester cases over a fake SDK tree, which also holds `1.4.99.0` beside `1.4.100.0`, a newer
  version without the layer and a non-version name. Coverage 182/208 (87.5 %, floor 80 %). A string
  sort fails two, skipping `VULKAN_SDK` one, dropping the layer check three.

## 2026-12-01 — the fleet is monitored: Prometheus, Alertmanager and Grafana on pi-1

- Every Linux host serves node_exporter from a container and win-1 serves windows_exporter, each open to pi-1 only;
  pi-2 and catcam-2 got ufw, catcam-2 also nerdctl-full. Prometheus, Alertmanager and Grafana run beside Home Assistant,
  the targets are written from the Ansible inventory, and an alert and its end reach the phone through Home Assistant.
  Semaphore deploys both sides every night. See `linux/monitoring/README.md`.

## 2026-12-01 — the browser's generation takes an agent's time budget

- `ort-web-generate.mjs` reads `max_millis`: past it the answer ends after the current token with `length`, as
  GenAI and OxidANT's endpoint end it, so OxidANT's agent loop ends a browser generation on time (OmniAccelerANT
  TP-W6.3 follow-up). A negative or non-finite value is `invalid_options`; `test-ort-web-generate.sh` covers both.

## 2026-12-01 — tool calls in the text contract (CON308)

- `shared/contracts/openai-tool-calls.json`: request, whole-answer, stream and chat-template cases for tool calls,
  taken from OrchestrANT's `bench_tools.py` and `geniex_toolcall_shim.py`. `test-openai-stream-lines.sh` replays them
  through a reference reader and fails when a reader that drops, merges or reorders a call passes.
- `tiny-genai-model.py` writes `tool_cases` into `fixture.json`: a required and a named call only a mask produces,
  `auto` that keeps the model's text, and a choice naming a missing function.

## 2026-12-01 — the ORT census's RUNPATH core is the full-version one

- `ort_census_probe.py` takes only `libonnxruntime.so.X.Y.Z` as a dlopen user's RUNPATH core. The amd bundle's
  `capi` holds the plugin MIGraphX EP's core `libonnxruntime.so.1` beside the wheel's, so OrchestrANT's
  `gpu-amd-linux-x64` package failed G6 as UNRESOLVED on `b2f7a2e`. One mutation recipe holds the rule.

## 2026-12-01 — consumer lanes: a repository without a quality lane it needs fails

- `verify_consumer_lanes.py` fails a family repository whose tree needs one of `lint-gates`, `submodule-pins`,
  `code-quality-report`, `security-audit`, `python-static`, `powershell-quality` or `mutation-gates` and has no
  workflow that calls it on both push and pull request, and prints the caller to add. It is on without any file;
  `consumer-lanes.allow` holds `<lane> | <reason>` rows, two-way. It runs in `run-lint-gates.sh` after README
  badges and as the `consumer-lanes` preflight slug
  ([`code-quality-tooling.md` § Consumer lanes](docs/code-quality-tooling.md#consumer-lanes-consumer-lanes)).
- At the develop tips: DocumANTation, ModelANT and WebDavClient lack `security-audit` (`uv.lock`),
  jotrockenmitlocken lacks it (`pubspec.lock`) and calls `lint-gates` on push only. BeschleunigerBallett passes.

## 2026-12-01 — doc-dupes reads the README badge block as markup

- `verify_doc_dupes.py` skips everything between the `readme-badges` markers, as it skips badge lines: the
  generated table is the same markup in every family README, so `--against-hub` failed each consumer that
  adopted it (BeschleunigerBallett: 333 shared shingles with the hub README).

## 2026-12-01 — build-docs.yml can withhold a publish until named jobs passed

- `await-green` saw only the runs a push started, so OmniAccelerANT's `/app/` went live on commits whose on-request
  web lane, the only one with the browser inference suites, never ran (TP-W0.3). The new input `await-green-jobs`
  names jobs (`web / Flutter web build`) that must have succeeded in one of the commit's successful push runs.
  `await-green-runs.sh` reads their jobs (`REQUIRE_JOBS`); without one it passes with `withheld=true`, `publish`
  skips and the site stays as it was. Three failed job reads in a row fail it. The tip and job reads share one
  retry helper. Default empty, so no caller changes. `test-await-green-runs.sh` (71 assertions) and
  `test-docs-site.sh` hold it; five new mutation recipes bite, and three older ones follow the script.

## 2026-12-01 — the badge block is one README line; Build labels keep their platform

- `verify_readme_length.py` counts the generated block between the `readme-badges` markers as one line and
  exempts it from words and width; an unterminated start marker exempts nothing. The block replaces what was
  one badge row, and the README rule counts badges toward the lines only.
- `readme_badge_table.py`: a Build workflow named `<platform> · …` is labelled by the platform
  (`Windows arm64 · test + wheels` is `Windows arm64`). A workflow moved by a group override ranks by the
  first rule its label or name matches instead of last. A name says Release only at its head, so
  `Fuzz · before a release` is no release; a file name still says it anywhere. Eight new mutation recipes
  bite ([`code-quality-tooling.md` § README badge table](docs/code-quality-tooling.md#readme-badge-table-readme_badge_tablepy)).

## 2026-12-01 — `readme_badge_table.py` writes a README's badge block as a grouped table

- `linux/scripts/readme_badge_table.py --root DIR [--write | --check]` writes the badge table between
  `<!-- readme-badges:start -->` and `<!-- readme-badges:end -->`: one row per group (Build, Release, Quality,
  Security, Tools, Community), a shields.io status badge per workflow. One rule table places a workflow by its
  name, then its file name, and orders each group; the label is the name without its build-and-test suffix.
  A release pushed only on `main` reports `main`. `--check` exits 1 on drift, and no markers exit 2.
- `.github/readme-badges.json` may override a workflow's label, group and branch, and list `extra` badges for
  GitHub's dynamic workflows. The Community row (top language, YouTube, X, PayPal) is family-wide, in
  `shared/config/readme-community.json`.
- The `readme-badges` gate holds a marked block to `--check` once `readme-badges.allow` exists. The README
  template carries the markers. `test-readme-badge-table.sh` covers it, and 24
  `lint-gates.readme-badges-table-*` recipes bite
  ([`code-quality-tooling.md` § README badge table](docs/code-quality-tooling.md#readme-badge-table-readme_badge_tablepy)).

## 2026-12-01 — `readme-badges`: a README badges every workflow, and names no other

- `verify_readme_badges.py` fails a `.github/workflows/*.yml|yaml` file without a badge in the root `README.md`, and
  a badge naming a workflow file that does not exist. GitHub's `actions/workflows/<file>/badge.svg` and shields.io's
  `github/actions/workflow/status/<owner>/<repo>/<file>` both count; a dynamic workflow's path
  (`github-code-scanning/codeql`) names no file. A `workflow_call`-only workflow is exempt; `on:`
  is read as a mapping, a flow list or a scalar with `verify_workflow_conventions.py`'s stdlib parser.
- Opt-in through `<root>/readme-badges.allow`, one exempt file name a line; without it the gate prints one line and
  passes. The file is two-way: a row whose workflow is badged, gone, call-only or repeated fails.
- `run-lint-gates.sh` runs it beside README length, 12 always-on gates now. `test-readme-badges.sh` covers both
  directions and every exemption, 17 `lint-gates.readme-badges-*` recipes prove it, and `test-consumer-hooks.sh`
  counts the new gate ([`code-quality-tooling.md` § README badges](docs/code-quality-tooling.md#readme-badges-readme-badges)).

## 2026-12-01 — the ORT census follows a dlopen user's RUNPATH, and #451's gates are green again

- `ort_census_probe.py` resolves an ORT user with no `DT_NEEDED` to the one versioned core in its own RUNPATH
  (`libonnxruntime.so.1.31.1`), whose bytes must still be the chain's. OrchestrANT's `orchestrant._oxidant` loads
  ORT by path (ort's `load-dynamic`) from the chain wheel's `capi`, which ships no plain `libonnxruntime.so`. Its
  bundle failed the census on `1ad76e9` as UNRESOLVED. Two cores in one RUNPATH, no RUNPATH and a foreign core still
  fail; two mutation recipes hold the rule.
- #451 at `e6d0d349`: `test-run-in-ci-image-wsl.sh` shares one host setup instead of copying the limits suite's
  argument loop. `FAKE_UNAME` is written as the sibling suites write their fakes, and `WSL_DISTRO_NAME`, which WSL
  sets, has an allow row. The new prose in `shared-script-libraries.md`, `fleet-health.md` and `docs-sites.md` is
  rewritten in shorter sentences, and their census rows are lowered.

## 2026-12-01 — GenAI builds llguidance with its two advisories fixed (CON333)

- Both lanes clone llguidance at GenAI's `cmake/deps.txt` commit (pinned in `source-pins.txt`), apply
  `shared/upstream/llguidance/patches/0001-cargo-lock-security-bumps.patch` (anyhow 1.0.103 for RUSTSEC-2026-0190,
  crossbeam-epoch 0.9.20 for RUSTSEC-2026-0204, `cargo update --precise`, checksums in the lock) and hand it to GenAI
  as `FETCHCONTENT_SOURCE_DIR_LLGUIDANCE`. `check-cargo-lock.py` reads `security-pins.txt` and fails the build before
  configure and after the install if the lock holds another version. Tests: `test-llguidance-cargo-lock.sh` and the
  GenAI guidance and licence Pester suites; five mutation recipes.

## 2026-11-30 — four container fixes from OrchestrANT's Windows-host runs (CON320, CON322, CON330, CON331)

- `run-in-ci-image.sh` trusts every directory as a git `safe.directory` (CON330): on the Windows dev host the checkout
  is root-owned to uid 1001, and OrchestrANT's ratchets called its hub submodule "not a git checkout". With it all 13
  of OrchestrANT's lint gates pass there.
- `run-in-ci-image.sh` refuses a linked `git worktree` by name before any engine call (CON331): its `.git` names the
  gitdir by a host path the container cannot open. A submodule's relative gitdir still runs.
- `Invoke-RepoContainerBuild.ps1` warns when the local image's `PYTHON_VERSION`, `ONNX_VERSION` or `ONNX_GENAI_VERSION`
  differs from `versions.env`, naming both values and `docker pull` (CON320, `Get-CiImageVersionGap`). The dev host's
  `:winamd64` of 2026-10-17 now says Python 3.15.0, ORT v1.31.0 and GenAI v0.17.0 against 3.15.2, v1.31.1 and v0.19.0.
- A reused Windows build container no longer prints "A subdirectory or file C:\ws already exists." (CON322).
- Checked in the images: the three run-in-ci-image suites (41 assertions) and six mutation recipes in `:latest`; the
  CiRef, Reuse and Output Pester suites (46 tests) in `:winamd64`.

## 2026-11-30 — the GenAI install carries its licence texts and no unused llguidance library (CON327, CON328)

- Linux `60-build-genai.sh` and Windows `Build-OnnxGenaiFromSource.ps1` install GenAI's LICENSE and
  ThirdPartyNotices.txt and llguidance's LICENSE under `licenses/onnxruntime-genai`; a source without its LICENSE
  stops the build. The Linux install drops `libllguidance.so`, which GenAI links statically.
- The GenAI artifact gate requires both texts and fails on an llguidance shared library, so the image published
  2026-11-26 fails it until the next chain rebuilds GenAI.

## 2026-11-30 — `run-in-ci-image.sh` finds Rancher's WSL distro on a Windows host (CON324)

- From Git Bash or another WSL distro, without `--engine`, the helper runs Linux images through
  `wsl.exe -d rancher-desktop -e nerdctl` and mounts the checkout as `/mnt/<drive>/...`. Until now it took the
  first `nerdctl` on PATH, Stevedore's, whose store holds no Linux images, and from Ubuntu WSL a `/mnt/c` path bound
  an empty `/workspace` without an error. `RUN_IN_CI_IMAGE_WSL_DISTRO` names the distro, `--engine` skips the
  detection, and a checkout off the Windows drives is refused by name.
- The container now stops with exit 2 on an empty `/workspace`. On the Windows dev host OrchestrANT's checkout
  mounts, and `tests/test-run-in-ci-image-wsl.sh` holds the detection over fakes (12 assertions); the limits test's
  real runs mount a checkout with one file.

## 2026-11-30 — `stage-ort-web.py --js-dir` takes the `ort.*.mjs` bundles from another directory

- `--js-dir DIR` stages every build's bundles from `DIR`, such as the npm package's JS on arm64, so a consumer no
  longer copies the image's ORT Web output beside it. `ort-web-generate-chrome-check.sh` passes `ORT_WEB_JS_DIR`
  that way; OmniAccelerANT's `test-web-text-generation.sh` follows once its hub pin moves.

## 2026-11-30 — the C++ function reader no longer takes `::` for a member initialiser

- `lang_units.py` reads a member initialiser list only from a single `:` after the parameter list. A `::` in a
  trailing return type (`-> std::optional<std::filesystem::path>`) or an access label's colon used to open one,
  so the body counted as an inner block and the next functions were swallowed: AccelerANTgine's
  `plugin_library_path` read 228 lines, not 36. Its `functions_over_80_lines_extra_languages` drops from 11 to 4
  once its hub pin moves; the first fleet-health run after that is the new baseline
  ([fleet-health.md § Baselines](docs/fleet-health.md#baselines)). Newly visible functions: CON326, CON325.

## 2026-11-30 — GenAI beside a bundled ORT is no ORT wheel library

- `stage_ort_wheel_licenses` and `ort_package_collect_libraries` skip `libonnxruntime-genai.so*` and the extensions
  library: both share the `libonnxruntime*` prefix but ship in no ORT wheel, so a bundle with GenAI failed with
  `not a native ONNX Runtime library` (OmniAccelerANT run 46472790534).

## 2026-11-30 — Copy-ChainGenAiBeside stages the chain GenAI beside a staged ORT

- `WindowsOrtPayload.Common` exports `Copy-ChainGenAiBeside`, which copies the chain's
  `onnxruntime-genai.dll` after `Copy-ChainOrtBeside` and refuses a destination without the chain ORT
  or a GenAI root that carries its own ORT (CON310, Windows half).

## 2026-11-30 — build-docs.yml can publish only after the commit's other runs are green

- `build-docs.yml`'s publish ran beside the lanes, so OmniAccelerANT's docs run 46205011951 published 3c15b291
  while Linux x64 run 46205011758 failed on it. Opt-in `await-green: true` adds a job before the publish:
  `await-green-runs.sh` polls every other push-started run of the commit, this run excluded, and passes only when
  each completed `success`, `skipped` or `neutral`; any other conclusion, `await-green-timeout-minutes` (default 180)
  or three failed reads fail it with the runs named. It reads with `contents: read`, so public repositories only.
  A green commit whose branch has moved on passes as `superseded=true` and skips the publish, so a slow older
  commit never puts its site back over a newer one. The timeout must be a whole number from 1 to 350.
  Default off, so no caller changes. `test-await-green-runs.sh` (53 assertions) holds it over a stubbed `gh`;
  12 `docs-site.await-green-*` mutation recipes prove it bites.

## 2026-11-30 — run-in-ci-image.sh pulls a local copy older than a week

- `run-in-ci-image.sh` printed the local copy's age on every run but never refreshed it, so a three-week-old
  `:latest` built and tested BeschleunigerBallett's branches with another toolchain and Mesa than CI's. A copy older
  than `RUN_IN_CI_IMAGE_MAX_AGE_DAYS` (default 7) is now pulled for the run's platform first; `0` keeps any copy, and
  a failed pull warns and runs the old one. `test-run-in-ci-image-age.sh` holds it over a fake engine (13 assertions);
  recipes `host.run-image-stale-copy-pulled` and `host.run-image-failed-pull-runs-old-copy` turn it red.

## 2026-11-29 — Semaphore updates itself, its history is backed up, and a failure is told until it is seen

- `update.yml` has the host recreate the services that run it (`managed_compose_deferred_services`, Semaphore) through
  a `systemd-run --user` timer, 90 s later: the pinned image Renovate bumped is live after the next weekly update.
- `backup-secrets.yml` snapshots the hub's `backup_sqlite_snapshots` with SQLite's own backup before the bundle, so
  Semaphore's run history reaches the NAS whole. `test-backup-playbook.sh` restores one from a bundle.
- `packages/semaphore_alert.yaml` sends a failure's push again every 30 minutes for a day, until it is swiped away on
  the phone or the task is green: the minimal companion app gets a push only while connected.

## 2026-11-29 — Semaphore UI runs the fleet's playbooks; Home Assistant no longer shows their status

- `linux/homeassistant/compose.yaml` gains the `semaphore` service (`semaphoreui/semaphore:v2.20.24`, SQLite, host
  network, port 3000). It mounts `linux/ansible` at its host path and runs as the rootless container's root, the
  host's own user, so a run reads `ansible.cfg`, `ssh_config` and the deploy key like a run by hand. Its login and
  Key Store key are in the gitignored `semaphore.env` (`semaphore.env.example`).
- `linux/ansible/scripts/semaphore-setup.sh` creates the project **Fleet** over the API, and updates it in place when
  run again: the repository, the inventory, one template per playbook, the update on Sunday 04:30 and the backup on
  Saturday 07:00, one task at a time. `test-semaphore-setup.sh` and eight `mutations.json` entries cover it.
- pi-1 is reached over SSH at `127.0.0.1` instead of `ansible_connection: local`, which would be the container.
  `update.yml` tells the control node by its `control` group, names the host's venv without a controller-side
  `lookup`, and recreates only `managed_compose_services`, so it does not end its own run. `backup.yml` asks the hub
  for the mount's uid and gid, and the hub's own sources stay local copies.
- The Tasmota, bitShake and Windows lanes are Semaphore tasks of their own, Sundays 03:30, 03:40 and 03:50, no longer
  steps inside `update.yml`; `update_tasmota`, `update_bitshake` and `manage_windows_updates` are gone.
- Every failed task reaches the phone: Semaphore posts each finished task to a Home Assistant webhook, and
  `packages/semaphore_alert.yaml` pushes a failed one and clears it on that template's next green run. It also
  tells the phone, every morning, when the backup to the NAS or the fleet's update had no green run for 8 days: a
  run that never starts sends no failure.
- `pi-3` left the fleet: the owner retired the host.
- `update.yml` gives its container step a `PATH` with the sbin directories. The first run through Semaphore failed
  there: an SSH session without a login shell has none, and `nerdctl` found no `iptables`.
- Removed: Home Assistant's **Ansible** page, `packages/ansible_update.yaml` and `packages/ansible_backup.yaml`,
  `run-update.sh`, `ansible_run_status.py`, its suite and its two
  `mutations.json` entries, the four systemd units and `playbooks/schedule.yml`.

## 2026-11-28 — the app model mirror unpacks a GenAI model directory file by file (browser port step 11)

- `mirror-app-models.py --genai LOCK ARCHIVE NAME` checks a GenAI directory archive by its SHA-256, unpacks it with
  the fetcher's extraction and places each file at `models/<archive sha256>/<directory>/<file>`, with
  `NAME.LICENSE` and `NAME.NOTICE` from the lock. It refuses a subdirectory, a link or a missing
  `genai_config.json`. The manifest stays at schema 1: each entry gains `kind` (`file` or `genai`), a `genai` entry
  lists its `files` and has no `path`.
- `check-live-site.js --models` hashes each file of a GenAI entry below its archive's path. 10 new recipes.

## 2026-11-29 — a one-off Windows image and cache reclaim outside the delegated maintenance (owner exception)

- C: had 44 GB free and the delegated maintenance could free nothing: the 458 GB of BuildKit records were shared by
  17 protected local images. With the owner's approval, 15 tags were removed by hand (the ROCm chain, the pulled
  `:winamd64`, `:winamd64-nvidia` and `:winamd64-rocm` copies, the two osversion probes and both arm64 acceptance
  images); `bk-windows-base` and `bk-windows-sdk` stayed. `buildctl prune --keep-storage 307200` with cache mounts
  and local sources filtered out then freed 92.6 GB of records; C: went from 43.8 to 196.5 GB free.
- The next ROCm chain and the `:winarm64` device test rebuild or pull their images again. The rule stands: reclaim
  Windows storage through the delegated maintenance; this was a single owner-approved exception.

## 2026-11-28 — the Windows BuildKit store is capped at 300 GB (owner decision)

- `windows/buildkitd.toml`: tier 2 `maxUsedSpace` 700→300 GB, tier 1 650→250 GB; the reserve stays 150 GB.
  Tier 2 is the only tier that prunes regardless of age (tier 1 takes only what is unused for 30 days), so a first
  step to 450/500 GB freed nothing: GC weighs BuildKit's 497 GB, not the 644 GB of snapshots on disk.
  C: had 30–40 GB free with the store at 698 GB (497 GB of BuildKit cache, all shared layers), so the delegated
  maintenance could free nothing. The next full Windows chain evicts old spine layers and runs longer.
  `docs/windows-host-setup.md` § C3 names the new buildctl readings; deploy with `Set-BuildkitdGcpolicy.ps1`.

## 2026-11-28 — the riscv64 GCC links without LIBRARY_PATH

- `swap-native-gcc.sh` links the relocated GCC's `<prefix>/lib` runtime into `lib/gcc/<triplet>/<version>`. riscv's
  `STARTFILE_PREFIX_SPEC` keeps `<prefix>/lib` off the driver's search, so with `LIBRARY_PATH` unset every C link
  failed on GCC 16's `-lgcc_s_asneeded` and `-latomic_asneeded` (OrchestrANT run 46169799489).
- The runtime image's compiler battery links C (`-latomic`) and C++ with `LIBRARY_PATH` unset, on every arch.
  `test-swap-native-gcc-libsubdir.sh` is new; 7 `native-gcc-san.libsubdir-*` and `native-gcc-san.battery-bare-*`
  recipes. See `docs/cross-build-verification.md#the-riscv64-gcc-links-without-library_path`.

## 2026-11-28 — the ORT Web generation CI decodes ModelANT's int8 web export of SmolLM2

- `lib/ort-web-generate.lock` pins ModelANT's `smollm2_135m_instruct_web-v1` (`MatMulInteger`, tied embedding,
  89 MB) and that release's contract; the checksums are the release's `SHA256SUMS`. `ort-web-generate-ci.sh` reads
  `text-generation-v1` from it, since an older contract has no case for the web model.
- Measured on a Pi 5: the int8 export decodes 12.2 tokens/s on the CPU build at 2 threads, against 2.2 for int4.

## 2026-11-28 — sampling, stops and SmolLM2 in amd64 CI for the ORT Web generation loop (browser port step 11)

- `ort-web-generate.mjs` exports `generate`: temperature, `top_k` and `top_p` with a seeded mulberry32 draw (one
  seed, the same ids), `stop_token_ids`, and stop strings once a `decode` is given; `sampling_unsupported` is gone.
  On WebGPU `sessionOptions` keeps the cache on the GPU and each replaced past is disposed; `run_ms` reports the
  time in `session.run`.
- `ort-web-loader-check.js --generate` passes `model.onnx.data` as external data and takes `--threads`.
- SmolLM2's `text-generation-v1` decodes in Chrome in amd64 CI only (`ort-web-generate-ci.sh` in
  `ort-web-parity.yml`), gated by `lib/ort-web-llm-gate.sh`; `lib/genai-contract-fixture.py` writes its fixture
  and judges the answer (exact ids, or `must_contain`). Suite `test-genai-contract-fixture.sh`; 18 new recipes.
- Measured on a Pi 5: SmolLM2 on the CPU build decodes the contract's exact ids at about 2 tokens/s; 95 % of the
  time is `MatMulNBits`, which the wasm build runs without a 4-bit kernel. More threads do not help there.

## 2026-11-28 — greedy text generation on ORT Web (OmniAccelerANT browser port, step 11, first slice)

- `shared/web/javascript/ort-web-generate.mjs` (shared asset `web-ort-generate-mjs`) runs a GenAI model directory's
  decoder on ORT Web: the prompt in one run, then one token per run with the `present.*` cache fed back, greedy,
  ending at an end token, the budget or a cancel. It refuses by the text contract's error names; a JSON schema
  object answers `json_schema_unsupported`, since no guidance runs in the browser.
- `ort-web-loader-check.js --generate DIR` replays the tiny model's fixture in Chrome through the loader.
  `test-ort-web-generate.sh` (node, fake decoder) and `ort-web-generate-chrome-check.sh` (the CPU build, in a
  worker and in the page, beside the native GenAI check); 12 `docs-site.ort-web-generate-*` recipes. On a Pi 5
  with the npm package's JS of ORT 1.31.1, the CPU build decodes `abc` to ids 100 to 103, as GenAI does.
- `docs/language-ai.md`: the local-engine and web rows name the browser's own loop.

## 2026-11-28 — the ORT Web loader check detects in a camera frame

- `ort-web-loader-check.js --camera FILE` plays FILE as Chrome's fake camera. The page grabs one frame of the
  video as an `ImageBitmap` and transfers it to the app's worker as a `detectFrame` step, as a webcam page does.
  The Chrome suite proves it with a one-frame `.y4m`; 5 `docs-site.ort-web-loader-camera-*` recipes.

## 2026-11-28 — the image pins the dartdoc guide renderer's parser (CON101 step 1)

- `/opt/venv` had markdown-it-py only as myst-parser's dependency from OrchestrANT's `docs` extra,
  so no pin held it at the renderer's version. `setup-torch-venv.sh install_dartdoc_guide_parser`
  now installs `dartdoc-guides.requirements.txt` with `uv pip install --require-hashes`. It runs
  after the app's extras are installed and before the venv is byte-compiled. `Dockerfile.torch`
  copies the file in before the torch venv `RUN`.
- `uv pip install` only warns when it replaces the markdown-it-py that myst-parser 5.1.0
  (`~=4.2`) or mdit-py-plugins 0.6.1 (`<5.0.0`) require. A renovate refresh of
  `quality/dartdoc/uv.lock` to 5.x would therefore ship a broken myst-parser, which the hub's
  Sphinx build loads from `/opt/venv`. `dartdoc_guide_parser_requirers_met` now fails the `RUN`
  when `uv pip check` names markdown-it-py or mdurl, or cannot run.
- The runtime smoke's new `DARTDOC-PARSER` row (`check-python-runtime.sh`) reads the pin with
  `_dartdoc_build_parser_pin` from the hub's file. It fails unless `/opt/venv/bin/python3` imports
  exactly that `markdown_it` version.
  The smoke's `main` now runs it beside the bytecode and relocation checks through
  `check_python_runtime`, so the frozen `smoke-runtime-image.sh` shrinks by a line.
- `test-dartdoc-python.sh` covers the install command, the requirer check against recorded and
  real `uv pip check` reports, its order, the `COPY` and the smoke's verdicts. 19 new
  `lib.dartdoc-python-image-*` and `lib.dartdoc-python-smoke-*` recipes prove it bites.
  Against the local `:latest` `abb3030d…` on arm64 the row passes for 4.2.0 and fails for a 9.9.9
  pin. The proof in an image built with the install is the next chain's smoke.

## 2026-11-28 — The fallback fonts lose their Flutter 3.47.9 transition rows (CON150)

- The published `:latest` (`abb3030d…`) runs Flutter 3.50.1, so the image switch is over.
  `fallback-fonts.lock` loses its `# transition:` line and `fallback-fonts-flutter-3.47.9.lock` is deleted.
  `fetch-fallback-fonts.py` grades and places the lock's own rows only, so a 3.47.9 engine fails the check again.
- `--print-generations` prints the lock's set alone. `flutter_integration_smoke_test.sh` needs all of it on the
  site and names each font the site lacks.
- `Dockerfile.sdk` copies both changed files, so the next chain re-keys the SDK stage's `fallback-fonts` step.
- `linux/webserver/README.md` § Fallback fonts from the site drops the transition bullet and says that a web build
  on an image older than the lock fails the check until the new image is published.
- `test-fetch-fallback-fonts.sh` loses its two transition cases. `test-flutter-smoke-test.sh` trades its three for
  three on one fixture lock. Seven recipes went with their code, and `web-smoke.fallback-fonts-one-whole-set` became
  `web-smoke.fallback-fonts-whole-set`. `web-smoke.fallback-fonts-served` is re-pointed;
  `web-smoke.fallback-fonts-names-each` and `fallback-fonts.generations-paths` are new. All 14 recipes on the two
  files are proven.

## 2026-11-28 — the sccache launcher honours SCCACHE_DISABLE=1 and opens a log it can write (CON187)

- `sccache-launcher.sh` runs the compiler itself when `SCCACHE_DISABLE=1`: no sccache server, no retry, no
  launcher line. The compile keeps its governor slot. On 2026-10-30 an AccelerANTgine build with that setting
  still retried a dead server twice before it compiled directly.
- Before its first sccache call the launcher opens `SCCACHE_ERROR_LOG` the way sccache's server does. A log
  it cannot open becomes `${TMPDIR:-/tmp}/sccache-<uid>.log`, and with no writable file the variable is unset.
  The cached `:latest-rocm` shipped a root-owned `/tmp/sccache.log` (0644), so uid 1001's server never
  started and every compile lost the cache.
- `Dockerfile.torch` removes `/tmp/sccache.log` in its runtime-user step, the last root step before
  `USER kataglyphis`; `test-compiler-cache.sh` checks that no later line runs sccache.
- The drain in `sccache-s3-level.sh` reads the per-user log when this uid cannot write the named one, so it
  still names why S3 writes failed and re-uploads them after the launcher fell back.
- `test-sccache-launcher.sh` gains cases for both modes and every log case, run as root and as uid 1001,
  with nine mutation recipes. The GPU image digests and the other arches are checked on the next chain
  (BACKLOG CON187).

## 2026-11-28 — `run-in-ci-image.sh`: a real run over its memory cap exits 137

- `test-run-in-ci-image-limits.sh` runs the CI image for real where the engine reports the memory and swap limits and holds
  a local copy: python3 writes 256 MB under `--memory 64m`, the engine kills the container and the runner returns
  137 inside a 300 s timeout; the same write under `--memory 1g` exits 0, so the kill is the cap's. Without an
  engine (inside the CI image) or a local copy (a fresh CI runner) the case prints SKIP. Run on the rootless arm64
  dev host, where it kills and passes; in the CI image it skips.
- A fake-engine case holds that the runner exits with the engine's status. The recipe `host.run-image-exit-status`
  flattens it to 1 and turns the suite red: a caller could not tell a kill at the cap from a failed build.
- CON285 leaves the backlog; `--memory` with an equal `--memory-swap` came on 2026-11-25.

## 2026-11-28 — GenAI's shipped libraries carry an absolute run path (CON307)

- `:latest` `abb3030d` (arm64) ships `libonnxruntime-genai.so` with `RUNPATH usr/local/lib/onnxruntime-cpu/lib:`,
  so ld.so searches the working directory for its dependencies. The cross toolchain passes `CMAKE_SYSROOT=/`, and
  the pinned CMake 4.4.5 strips that prefix off each build-tree run path entry (fixed upstream in 4.5.0 by
  CMake commit `b6d3e9ba18`). Every CMake also pads a build-tree run path with `:` for `cmake --install` to rewrite.
  `60-build-genai.sh` copies the build-tree file, and the GenAI wheel embeds the same file, so both reach the image
  twice: in `/usr/local/lib/onnxruntime-genai/lib` and in the venv.
- `60-build-genai.sh` `genai_fix_run_paths` restores the slash and drops the empty entries of each
  `libonnxruntime-genai*.so*`, sets the result with `patchelf` and reads it back with `readelf`. A clean run path, or
  none, stays untouched. `genai_fix_wheel_run_paths` does the same inside every GenAI wheel and repacks a wheel it
  patched through `wheel_archive_run`, since a cross wheel gets no auditwheel repair; a clean wheel keeps its bytes.
  This re-keys the media image.
- The runtime smoke's `check_ort_run_paths` (`check-ort-runtime.sh`) fails on a relative or empty `RUNPATH` or `RPATH`
  entry of any library under `/usr/local/lib/onnxruntime-*` and the venv's `onnxruntime*` packages. One `readelf`
  reads every library, so the qemu smokes do not start a process per file. On the local
  `:latest` it fails four entries, two in each GenAI copy; every other ORT, QNN and GenAI library there names only
  `$ORIGIN` or nothing. Run from a directory holding copies of `libm.so.6` and `libc.so.6`, `ldd` loads those copies
  for the shipped library and the system ones for the fixed copy.
- Suite: `test-ort-run-path.sh` (compiled fixtures, real `readelf`, a `patchelf` stub that relinks the fixture);
  twenty-seven `probe.*` and `ort-chain.*` recipes. `test-onnx-cross-staging.sh` records that the stage calls the fix.

## 2026-11-28 — the gitleaks gate reads only the files a commit could take

- `run-lint-gates.sh` on a hub worktree failed `gitleaks` on two `generic-api-key` hits in an ignored
  `quality/.venv` (CON286): it scanned each top-level directory whole, ignored files included, so a dev host was
  red where CI's fresh checkout was green. The full gate now copies `git ls-files -co --exclude-standard`, minus
  the vendored subtrees, to a temporary tree and scans that, as the staged checks already did with the index.
  Both share `_lint_gates_secret_export` and one driver; deleted files, gitlinks and nested repositories are not
  copied, and a tree with nothing left to scan still fails.
- `test-lint-gates.sh` plants a token in an ignored file (not reported), in an untracked file that is not ignored
  and in an unstaged edit (both reported), and in a nested repository beside a deleted tracked file (not reported,
  the scan still runs). The stub scanner moved to `gate-tree.sh` for both suites. Five new recipes
  (`lint-gates.tree-secrets-*`); the two vendored-subtree recipes point at the shared entry helper.

## 2026-11-28 — an app loads the ORT Web build its browser can run, and says why

- `shared/web/javascript/ort-web-loader.mjs` reads `ort/manifest.json` and picks JSPI when `WebAssembly.Suspending`
  and `promising` exist and a WebGPU adapter answers, Asyncify when only the adapter answers, and the CPU build
  otherwise, naming the reason (`no-secure-context`, `no-webgpu`, `no-adapter`, `adapter-error`, `adapter-timeout`).
  `loadOrtWeb` checks the bundle, loader and wasm of that build against the manifest's SHA-256, imports the bundle and
  points `env.wasm.wasmPaths` at that build's loader and wasm, with the checked bytes as `wasmBinary`, so no two builds
  mix. It refuses a hash, status or ORT version that differs, and a page without `crypto.subtle`. `createSession`
  counts ORT's placement lines into the provenance, since ORT moves nodes to the CPU without a word. Consumers copy it
  as shared asset `web-ort-loader-mjs`.
- `linux/scripts/ort-web-loader-check.js` runs it in the image's Chrome under six conditions, in the page, in a worker
  or through an app's own worker, with `--fake-ort` where no bundle exists. No Chrome 157 flag turns JSPI off or
  removes `navigator.gpu` (`--js-flags=--no-experimental-wasm-jspi`, `--disable-features=WebGPU` and four more
  tried), so those two cases delete them where the loader runs. With ORT 1.31.1's arm64 wasm and the npm bundles
  every case chose as planned: WebGPU builds 727 of 737 nodes on WebGPU, CPU 717 of 717, DEIM in a worker 0.9 s then
  0.5 s on CPU and 209 s then 21 s on SwiftShader's WebGPU; the non-isolated page ran JSPI on one thread, and the
  insecure page refused `unverifiable`.
- An app's worker also gets `--build`, and `--image` sends it a `detect` step with the file's bytes beside the JSON;
  OmniAccelerANT's still-image check uses it.
- Suites `test-ort-web-loader.sh` (node) and `test-ort-web-loader-chrome.sh` (13 cases in Chrome); 32
  `docs-site.ort-web-loader-*` recipes. `ort-web-detector-parity.js` exports its server pieces for the check.
  `docs-sites.md` § Loading ORT Web in an app.

## 2026-11-28 — an app's models are mirrored from the locks, and the live check reads them back by their bytes

- `linux/scripts/lib/mirror-app-models.py --out <app> --model <lock> <file>` mirrors the models an app loads into
  `<app>/models/<sha256>/<file>`, each with its `<name>.LICENSE` and `<name>.NOTICE` under their own hashes, and
  writes `models/manifest.json`: file, SHA-256, size, license texts, the lock row (path in the repository, line,
  URL) and the GitHub release. It fetches through `fetch-data-lock.py`, so the hub keeps one downloader and one
  cache. It refuses bytes that differ from the lock, a lock without the model's LICENSE or NOTICE, an archive, a
  file the lock does not name, an existing `models/`, a model named twice and a lock outside the repository, and a
  refusal leaves the app as the build wrote it. A site's build command runs it, before anything that lists the
  app's files: OmniAccelerANT's `build-docs-site.sh` mirrors DEIM-D-FINE-N ahead of its web license inventory.
  Suite `test-mirror-app-models.sh`, 42 assertions over `file://` locks and a seeded cache; on OxidANT's
  `models.lock` and the real release files it wrote the 15,540,167-byte model and both texts.
- After each publish, `docs-site.sh live` passes `--models` for an app whose published tree holds
  `models/manifest.json`, and `check-live-site.js --models` downloads every file the manifest names and fails on
  another status, size or SHA-256. The file sweep's 200 was also what a host's catch-all page answers in a
  missing model's place; that page now fails by its bytes. `test-check-live-site.sh` serves a mirrored tree, a
  tampered model, a catch-all host and a missing file (12 new assertions, 51 in all); `test-docs-site.sh` pins
  the flag.
- Recipes `docs-site.app-models-*` (10), `docs-site.live-models` and `live-site.models-*` (3) bite;
  `docs-site.live-app-path-safety` follows its moved line. Docs: `docs-sites.md` § *Mirroring an app's models*
  with the web manifest's format for the browser side, `ftp-deploys.md` § *The live-site check*,
  `shared-script-libraries.md`.

## 2026-11-28 — the ORT Web parity job is decided by the shipping builds

- `ort_web_parity.py` exits on JSPI, Asyncify and CPU; a requested JSEP report informs, because JSEP cannot
  run DEIM, which turned develop red (#419). A run of JSEP alone still fails on its refusal. Two recipes.
- `docs-sites.md` records the deciding amd64 reports: JSPI, Asyncify and CPU ship.

## 2026-11-28 — the perf-baseline and repo-hygiene recipes run in harness suites (#425)

- b1ccc563b pointed `lib.perf-baseline-not-run-refused`, `lib.perf-baseline-skipped-is-not-run`,
  `lib.repo-hygiene-git-failure-throws` and `lib.repo-hygiene-reachability-probe-may-fail` at
  `WindowsPerfBaseline.Common.Tests.ps1` and `WindowsRepoHygiene.Common.Tests.ps1`, which are Pester-style. The
  Linux mutation shards carry no Pester, so each baseline skipped and failed (run 46127883704), and
  `test-mutation-pester-targets.sh` failed preflight. The cases the four recipes need moved into the harness
  suites `WindowsPerfBaseline.NotRun.Tests.ps1` and `WindowsRepoHygiene.GitFailure.Tests.ps1`, run through
  `Invoke-HarnessSuite.ps1`; their Pester copies are gone. All four recipes bite, and both suites pass under
  Linux and Windows pwsh.

## 2026-11-28 — the package licence gate names a failed tool's own reason

- `verify_package_license.py` runs `flatpak`, `ostree` and the archive tools with `capture_output`, and its FAIL
  line printed only the command and its status. OxidANT's Linux lane 46120791959 failed so at
  `flatpak build-import-bundle` with no cause shown. The FAIL line now carries the tool's stderr.
  `test-package-license-verifier.sh`'s fake flatpak states a refusal on stderr and the case requires it in
  the output; printing the bare exception again fails it (recipe `package.license-gate-names-tool-stderr`).

## 2026-11-28 — without a GPU device node the hub's test runners take lavapipe only (CON284)

- `vulkan_env_default_cpu_driver` (`01-core/vulkan-env.sh`) exports `VK_LOADER_DRIVERS_SELECT='*lvp*'` when no
  render node, NVIDIA device or WSL `dxg` exists and a lavapipe ICD manifest is installed; a caller's
  `VK_LOADER_DRIVERS_SELECT`, `VK_DRIVER_FILES` or `VK_ICD_FILENAMES` wins. `ctest-run.sh` calls it after the
  caller's Vulkan env and `cargo_test.sh` before cargo, so every consumer's llvmpipe run gets what
  BeschleunigerBallett 712ed01d set in its own `run-ctest.sh`: Mesa's PowerVR ICD no longer prints
  `Failed to enumerate drm devices` twice per instance into each golden log, and the ASan leak under
  `setup_loader_term_phys_devs` cannot come back through another ICD.
- `test-vulkan-cpu-driver.sh` (10 assertions) covers the four outcomes on a fixture `/dev` and ICD tree;
  `test-lib-ctest-run.sh` and `test-cargo-test-junit.sh` pin the call order. Recipes
  `vulkan.cpu-driver-caller-wins`, `vulkan.cpu-driver-gpu-node-keeps-loader`, `vulkan.cpu-driver-needs-lavapipe`,
  `lib.ctest-run-cpu-driver-default` and `rust.cargo-test-cpu-driver-default` all bite. Not covered: whether the
  loader then enumerates lavapipe, which the image smoke's `vulkaninfo` check owns.

## 2026-11-28 — the mutation gate refuses a mutant that does not build

- `verify_mutations.py` reads a recipe test's exit 3 (`UNBUILT_RC`) as "the mutant does not build" and fails the
  recipe with `FAIL: <id> -- the mutant does not build (test exit 3)`, as it refuses a mutant that does not parse.
  It graded that exit as a bite: AccelerANTgine's `cxx-mutation-test.sh` exits 3 when the mutated tree does not
  compile, and a recipe whose edit broke the build passed as caught, proving only the build break.
- `test-mutation-parse.sh` gains the case, a C++ fixture whose test exits 3: against the old runner it printed
  `bites` and `OK: every recorded mutation is caught`, exit 0, and failed 3 of 31 assertions; all 31 pass now.
  `mutations.unbuilt-mutant-refused` bites, and all 58 recipes on `verify_mutations.py` still bite.

## 2026-11-28 — gates that read an input they could not grade as clean now fail or say so

- `verify-shipped-wrapper.sh` check 5 printed `OK AP4 strip verified` for a libavcodec cut short in its second
  export. The section table sits at the end of an ELF file, so a truncated copy has none, and readelf exits 0
  without listing a `.symtab`. The check now grades only a table that lists `.shstrtab`; a truncated copy is a
  skipped check (a note), like an extraction that produced no file. `test-verify-shipped-wrapper.sh` serves a real
  `cc -shared` libavcodec through a stub nerdctl, cut at four offsets; before the fix all four read as verified.
  Recipe `runtime-gates.ap4-strip-needs-a-section-table`.
- `WindowsRepoHygiene.Common`'s `Invoke-GitIn` dropped git's exit code. A failed git prints nothing on stdout, so
  `Get-TrackedGeneratedArtifact`, `Get-TrackedIgnoredFile` and `Get-SubmodulePinDrift` returned "clean". One line
  git refuses in a consumer's `generated-artifacts.txt` (`../x`, a mistyped `:(magic)`) stopped every other line
  from being checked, and `Repo.GeneratedArtifacts.Tests.ps1` stayed green. A non-zero exit now throws with git's
  stderr; only `Test-SubmoduleCommitReachable`'s probes pass `-AllowFailure`, since a failed probe already reads as
  unreachable. Three new cases in `WindowsRepoHygiene.Common.Tests.ps1` (two failed before the fix), and
  `Shared.GeneratedArtifacts.Tests.ps1` runs the consumer suite on a refused line under Pester 3.4.0 and 6.2.0
  (2/0 green before the fix). Recipes
  `lib.repo-hygiene-git-failure-throws` and `lib.repo-hygiene-reachability-probe-may-fail`.
- `WindowsPerfBaseline.Common`'s comparison read a benchmark that errored or was skipped as a 100% speed-up and
  passed. Google Benchmark writes such a run with `real_time` 0 beside `error_occurred` or `skipped`, and
  `SkipWithMessage` exits 0, so nothing upstream catches the skipped case. `Get-BenchmarkTimeMap` now refuses a
  document holding one, naming each benchmark and its message. Before the fix an errored candidate printed
  `=== PERF BASELINE COMPARISON PASSED ===` and returned 0; the two new cases in `WindowsPerfBaseline.Common.Tests.ps1`
  failed (18/20) and pass after. Recipes `lib.perf-baseline-not-run-refused` and
  `lib.perf-baseline-skipped-is-not-run`.
- `Sync-FastLocalArtifactsToHost` (OmniAccelerANT's Flutter sync-back) turned every robocopy failure into a warning,
  exit 16 (nothing copied) included, and its step stayed green. The Delivery Check only tests that the runner exe
  exists, so a reused tree delivered the previous build's binaries. A copy that ends at exit 8 or more now fails the
  step once both the build and the Rust tree were tried, since this copy is the delivery, not a live mirror like
  `Sync-BuildArtifacts`. The case in `WindowsFlutter.Common.Tests.ps1` and the one in `Consumer.Operations.Tests.ps1`
  that pinned the warning now assert the failure; both failed on the old code. docs/windows-build-invariants.md
  § The host gets artifacts, never CMake state. Recipes `flutter.sync-back-failure-throws` and
  `flutter.sync-back-rust-failure-kept`. The `code-dupes.allow` pair of `WindowsBuild.Common.psm1` and
  `WindowsFlutter.Common.psm1` is removed: without the warning call they no longer share a block.

## 2026-11-28 — `Invoke-VulkanValidationRun -GpuAssisted`: GPU-assisted validation for a consumer's suite

- `WindowsVulkanValidation.Common` gains `Get-VulkanGpuAvLayerSetting` (`gpuav_enable` and
  `gpuav_safe_mode`, with which the layer tries to prevent a crash at the cost of a slower run), and
  `Copy-VulkanLayerSettings -AppendSetting` adds lines to the staged `vk_layer_settings.txt` only,
  starting a line of their own when the source lacks a final newline.
  `Invoke-VulkanValidationRun -GpuAssisted` stages both, so GPU-AV checks every shader's
  buffer-device-address and descriptor access for that run; a caller's own settings file stays as it is.
- Three Pester cases: the staged copy carries the settings and the source does not, a source
  without a final newline keeps its last line apart from the first appended one, and a child sees
  `gpuav_enable` with the switch and not without. Coverage 146/170 (85.9 %, floor 80 %). Dropping the
  append fails all three, appending without the newline the second, not forwarding the switch the
  third. BeschleunigerBallett's `Invoke-SyncValidation.ps1 -GpuAssisted` is the first caller.

## 2026-11-28 — GNU time in the Linux image, held by a contract row (CON282)

- `/usr/bin/time` was missing on every arch, so BeschleunigerBallett's peak-RSS measurement needed a Python
  `getrusage(RUSAGE_CHILDREN)` wrapper. `select_dev_packages` now asks for Ubuntu's `time` package by name on every
  arch, so apt fails the package stage if it is missing.
- Contract row `gnu-time`: the shipped-image smoke runs `/usr/bin/time -v true` as uid 1001. The probe answers `yes`
  only for a nonzero `Maximum resident set size (kbytes)`, and `FACT gnu-time-peak` carries that line or the shell's
  error, so a missing binary is a `BAD` row, never a `NOFACT`. The verdict reuses `_consumer_require_fact`.
  Run as `check_consumer_contract` in local `:latest` `abb3030d` (arm64), the row is red:
  `gave no peak RSS above zero: bash: line 138: /usr/bin/time: No such file or directory`. The same throwaway
  container after `apt-get install time` (1.9-0.4) reads
  `OK gnu-time /usr/bin/time -v reports Maximum resident set size (kbytes): 544`.
- 11 recipes (`packaging.gnu-time-*`, `probe.gnu-time-*`) bite. The five that find the row list and
  `probe.ort-crate-env-probe-spliced` follow the edited lines and still bite. Lands with the next chain; no image was
  built here. Docs:
  [`consumer-image-contract.md` § GNU time measures peak RSS](docs/consumer-image-contract.md#gnu-time-measures-peak-rss).

## 2026-11-28 — the warning census reads MSVC cl's warning C4xxx (CON295 done)

- `verify_warning_census.py` reads cl's `path(line): warning C4244: text`, and `path(line,col):` under
  `/diagnostics:column`. A cl warning counts under its code, `C4244`, where clang names a `-W` flag. Only the
  compiler's C4xxx and C5xxx codes count: `/analyze`'s C6xxx and C26xxx are checks like clang-tidy's, and a note or
  an error (`error C4996` under `/sdl`) never counts. A verbose ninja's `cl.exe ... -c` line is a compile line.
  A drive path may hold `(x86)`, so a Windows SDK header under `C:\Program Files (x86)\` is foreign for cl and
  clang-cl alike; before, its tail `Kits\10\...` read as the repository's own. File format and lane semantics
  are unchanged.
- One suite case over a cl fixture log; five new mutations, three refreshed. No lane builds with cl yet. CON295 is
  done and leaves the backlog.

## 2026-11-28 — OpenCV's CUDA configure keeps its libcuda stub

- The nvidia chain `20261127-154917-57ee53f3` failed amd64 Media at OpenCV: `CUDA_CUDA_LIBRARY` NOTFOUND for
  `opencv_cudacodec`. `opencv-cuda-cache.sh` passed `-DCUDA_TOOLKIT_ROOT_DIR` since c238a510, and CMake's FindCUDA
  clears its library cache entries when that root differs from its unset internal marker. It now exports
  `CUDA_TOOLKIT_ROOT` instead. `test-opencv-cuda-cache.sh` runs a real FindCUDA configure against a fake toolkit;
  the recipe `probe.opencv-cuda-cache-root-cli` puts the CLI root back and turns it red.

## 2026-11-28 — the image's venv answers `import setuptools, wheel`, and the venv smoke now holds it (CON276)

- CON276 asked for setuptools and wheel in `/opt/venv`, so `uv-lock-in-image.sh` never has to install them as
  root. The published `:latest` `abb3030d…` already answers its probe. setuptools 84.2.1 arrives through torch's
  `setuptools>=77.0.3` edge (the uv sync on amd64 and arm64, the backfill on riscv64). `wheel` 0.46.3 is the copy
  setuptools vendors in `setuptools/_vendor`, which `import setuptools` appends to `sys.path`; no arch installs a
  `wheel` distribution of its own, so `import wheel` alone still fails. The item is done and leaves the backlog.
- Evidence: local `:latest` on a Pi 5 (arm64) imports both from `/opt/venv/bin/python` as root and as `kataglyphis`,
  wheel from `setuptools/_vendor/wheel/__init__.py`. The registry layer of the torch-venv RUN holds
  `setuptools-84.2.1.dist-info` and `setuptools/_vendor/wheel-0.46.3.dist-info` for amd64, arm64 and riscv64 of
  `:latest` and for amd64 and arm64 of `:latest-nvidia` `d2df9e17…`; `:latest-rocm` `4de019ad…` holds the same
  setuptools 84.2.1 beside `torch-2.14.1+rocm7.14`.
- `smoke-torch-venv.sh` `assert_build_backends` runs that probe, setuptools first, in the full smoke and in the
  runtime gate's assert-only run, so an image that loses either fails before it is published.
  `test-smoke-arch-parity.sh` grades the vendored layout, a venv without setuptools, a setuptools without wheel, and
  both call sites; five new recipes go red. `uv-lock-in-image.sh` no longer claims the image ships neither.
  docs/dependency-updates.md § A consumer's uv lock in the image.
- `test-uv-lock-in-image.sh` names its venv override `LOCK_VENV`. The image exports `VENV=/opt/venv`, which pointed
  every case at the real venv, so 6 of its 11 assertions failed inside the image. Its read-only case still needs a
  non-root user: root may write a `chmod a-w` directory.

## 2026-11-28 — run-pester-suite runs Pester 5 and 6, so a consumer can leave 3.4.0

- AccelerANTgine's BACKLOG asks its 14 suites to move from Pester 3.4's `Should Be` to the dialect of the image's
  Pester 6.2.0 (CON283). Its workflows could not follow: the action called `Invoke-Pester -PassThru -Quiet` and read
  `TestResult`, which Pester 6 rejects and 5 no longer has. The logic moved into
  `.github/actions/run-pester-suite/Invoke-PesterSuite.ps1`. Below 5.0.0 it makes the same call as before. From
  5.0.0 on it runs a Pester configuration with `Run.Exit` off, prints each failed test's path, message and stack,
  and fails a file that breaks in discovery or its top-level `BeforeAll`, which Pester reports as a failed
  container with no failed test. The default stays `3.4.0`. `path` and `version` reach the script through the
  environment instead of the script text.
- `Ci.PesterActionExit.Tests.ps1` grades both dialects against stubbed Pester (9 cases). `Ci.PesterAction.Tests.ps1`
  now runs genuine Pester: eight cases at versions.env's `PESTER_VERSION`, and the six 3.4.0 cases on Windows.
  `actions-selftest.yml` runs a modern suite at that pin and asserts that a broken file fails the action. Two recipes
  are retargeted to the script and six added; all eight go red.

## 2026-11-28 — the rustdoc site links its dependencies to docs.rs, and the link gate sees Rust paths

- `cargo_build_doc.sh` runs `cargo +${RUST_NIGHTLY_TOOLCHAIN} doc -Zrustdoc-map` with crates.io mapped to docs.rs
  (owner decision). Stable `--no-deps` gave rustdoc no page for a dependency, so every link into one stayed raw
  text. tracing's blanket impls put `dispatcher#…` on every OxidANT type page, which OxidANT froze as 60
  `missing <module>/dispatcher` rows. tracing 0.1.44 is correct: built with its dependencies, the same link
  resolves, so no upstream fix is due. The pin comes from `versions.env`, and a host without that toolchain
  fails with the install line.
- `verify_site_links.py` reports a link that is a Rust path (`super::Subscriber`, `crate::Span`) as
  `unresolved<TAB><link>`. `urljoin` read `super:` as a URL scheme and skipped those as external, four per
  type page on rust.jonasheinle.de.
- Measured in WSL on OxidANT's develop, 18 of 20 crates: 69 findings with stable (63 `missing`, 6
  `unresolved`), none of them with the nightly. Six new recipes; nine builder and gate mutants go red. OxidANT
  drops its frozen rows once this lands. docs/docs-sites.md § Links into dependencies.

## 2026-11-28 — an AMD bundle's self-test proves its own plugin module on a host without the GPU (develop-red #276)

- OrchestrANT's `gpu-lin / inventory (amd, x64, latest-rocm)` got past the closure with 5f8bc07ae and stopped at
  the self-test (run 46072754506): `the self-test did not register the plugin EP MIGraphX: []`. AMD's module
  asks HIP for its devices while it registers, so the hosted runner answered `HIP failure 100: no ROCm-capable
  device is detected`. The docs' "permits a build without GPU hardware" was never true. The report also named
  the image's module, because `ORT_AMDGPU_EP_ROOT` pointed there.
- `python_app_selftest` in `python-app-cli.sh` now runs the self-test for both drivers, with
  `ORT_AMDGPU_EP_ROOT` unset, so the app registers the bundle's copy (owner decision). Where `/dev/kfd` is
  missing, `python_app_deviceless_args` adds `--deviceless-plugin-error`. `python-app-selftest.py` then accepts
  the registration's failure in place of the registration, and only when it carries HIP error 100 and names a
  module under `--root`. Any other reason, an image path or a missing `--root` still fails, and a host with
  the device still has to register.
- Suites: 6 new self-test assertions, 7 for the CLI helpers. Six new recipes, two retargeted to the moved
  lines; eleven mutants go red. docs/python-app-bundles.md § Linux GPU bundles.

## 2026-11-28 — detector parity of the ORT Web builds in headless Chrome (OmniAccelerANT browser port step 2)

- `shared/python/ort_web_parity.py` runs DEIM on the two-cats photo in each staged ORT Web build, through
  `linux/scripts/ort-web-detector-parity.js` in headless Chrome: WebGPU on SwiftShader, the CPU build with
  `--disable-gpu`. A build ships when it matches the native ORT CPU run within `compare_detector_parity.py`'s
  tolerances, its repeat matches, each run finds two cats at 0.4 or more, and ORT placed nodes on its provider.
  It writes one report per build. Owner section: `docs-sites.md` § Detector parity of the ORT Web builds.
- `verify_ort_profile.py` knows `webgpu` and `jsep`, prints each provider's share of the nodes, and reads ORT's
  verbose placement lines with `--placements`.
- `ort-web-parity.yml` runs `ort-web-parity-ci.sh` in the amd64 image, whose bundles make its reports the
  deciding ones; a dispatch can add JSEP. `linux/scripts/lib/ort-web-parity.lock` fetches DEIM v2 and its contract archive.
- On a Pi 5 with the npm package's JS layer, Asyncify and CPU matched the native run, with a worst IoU of
  0.999999 and a score difference of 0.00003. JSPI failed once in four runs. JSEP cannot run DEIM: its MaxPool
  lacks `ceil_mode`.
- Suite `test-ort-web-parity.sh`; the `docs-site.ort-web-parity-*`, `docs-site.ort-web-harness-*` and new
  `packaging.ort-profile-*` mutations.

## 2026-11-28 — a plugin EP's licence texts and provenance travel through one hub step; the module's load order is written (CON256 b, c)

- `ort-runtime-bundle.sh` gains `stage_plugin_ep_notices PLUGIN_ROOT DIR` and `verify_plugin_ep_notices`, generalised
  from OxidANT's AMD stand-in to any plugin root. The stage copies the root's `licenses/` and `provenance.txt` to
  `DIR/licenses` and `DIR/provenance.txt` and proves them. It refuses a root without a text, with a link under
  `licenses/` or with a missing, empty or linked provenance, and never reuses `DIR`. The verify wants exactly those
  two entries, no link and every byte the root's. `ort_amdgpu_ep_root` names the AMD root.
- The layout is the one `ort_package_verify_amdgpu ROOT LIB_DIR DIR/licenses DIR/provenance.txt` reads;
  `test-ort-package-proof.sh` stages with the new helper and proves with that one.
- `python-app-bundle.sh` stages the AMD texts of a ROCm bundle to `licenses/onnxruntime-ep-amdgpu/`.
- `python-app-selftest.py` starts every bundle and package self-test with `ORT_AMDGPU_EP_ROOT=`, so in the rocm
  image the check registers the packaged module, not the image's.
- A native AMD package stages its plugin texts with `ort_package_stage_amdgpu_licenses`, which adds the module and
  containment checks; `stage_plugin_ep_notices` serves the Python bundle and the other plugin roots.
- `docs/third-party-licenses.md` lists the Linux plugin MIGraphX EP and owns the helper's page section; the contract
  writes the order in which a package resolves `libmigraphx-ep.so` and the `ORT_AMDGPU_EP_ROOT=` package check.
- `ort_stage_plugin_core` and the new stage share one refusal of an existing target (`_ort_refuse_existing`), so
  `packaging.plugin-core-never-replaces-wheel` now cuts that call.
- Twenty-nine new `packaging.*` recipes. Proved on the real `/usr/local/lib/onnxruntime-ep-qnn` of the local `:latest`.
  Not run in a rocm image; `verify-python-gpu-package.py` does not read the Python bundle's texts yet.

## 2026-11-27 — a ROCm Python bundle carries the chain core its plugin MIGraphX EP links (develop-red #276)

- OrchestrANT's `gpu-lin / inventory (amd, x64, latest-rocm)` (runs 43409294907, 45983749575) stopped in the
  closure: `capi/libmigraphx-ep.so: libonnxruntime.so.1` resolved nowhere. Gate first: the modules of both
  `:latest-rocm` builds (sha256 `c69589860128…` and `d54388c35c95…`, read from OxidANT's and AccelerANTgine's AMD
  artifacts) import none of the core's three exports, `OrtGetApiBase` included, so the core they load stays apart
  from the binding's.
- `python-app-bundle.sh` (owner decision): `ort_stage_plugin_core` copies the CPU prefix's `libonnxruntime.so.1`
  to `capi/libonnxruntime.so.1`, checks its sha256 against the chain's, and refuses to replace a wheel file. Every
  launcher, the closure and G6 take `capi` as the library path.
- `bundle-loader.sh --library-path DIR[:DIR...]` writes bundle directories into both glibc paths and refuses a
  rerun with another path. `elf-closure.sh --library-path` resolves a library there ahead of any RUNPATH. Both
  read the path through the census's rules (`ort_bundle_library_dirs`).
- `python-app-deb-depends.py` parses such a launcher and counts its directories as bundled.
  `verify-python-gpu-package.py` proves the copy against the chain core, keeps it out of the wheel proof, and
  requires it in every finished format. `_ort_validate_python_provider_wheel` skips it as well.
- Suites: `test-ort-runtime-bundle.sh`, `test-ort-host-runtime.sh`, `test-elf-closure.sh`,
  `test-linux-closure-install.sh`, `test-python-deb-depends.py`, `test-python-gpu-package.py`, `test-ort-census.sh`
  and `test-python-app-bundle-license.sh`. Twenty-two `packaging.*` recipes, each seen to bite under WSL.
  `docs/failure-modes.md` records the symptom. BACKLOG CON256 (i)/(j) is fixed in source, and (k) records the
  module's empty RUNPATH entry. Not yet run in a rocm image.

## 2026-11-27 — the backlog reads the published images: CON283 done, CON238, CON264, CON79 and CON99 advanced

- `:latest` `abb3030d…` and `:latest-rocm` `4de019ad…` replace the backlog's digest baseline; both passed all six
  consumers and carry only `tar+zstd` layers.
- CON283 is done: the image carries Pester 6.2.0, and the owner keeps 6.2 rather than 5.7 (`docs/decisions.md`).
- CON238's Linux half, CON264's fresh chain, CON79's riscv64 torch twin and CON99's first zstd re-push are recorded
  with what each still lacks.

## 2026-11-27 — `prepare-linux-ci-host` takes the full cleanup below 100 GB free

- `fast-floor-gb` defaults to 100, was 90. The larger x86-64-v3 `:latest` with Flutter 3.50 left
  OxidANT's and OmniAccelerANT's Linux build jobs out of disk under the fast cleanup. OxidANT 93a2bad
  passed `free-disk-space: 'true'` meanwhile; the hub default now covers it.
- Its amd64 manifest (index `abb3030d`) holds 12.5 GB of zstd layers, summed from the registry
  manifest, and 38.4 GB unpacked, counted from each layer's decompressed tar stream. The
  2026-11-03 index `7d4d4129` measured 13.0 GB (gzip) and 36.6 GB the same way, so the action's
  "about 72 GB unpacked" was never the unpacked size; that text goes.
- A new last step prints `df -BG /` after the pull, so the next floor is sized from a measurement. It
  cannot fail the job.
- `test-select-disk-cleanup.sh` follows the new floor and pins the default and the report step.
  `actions.disk-cleanup-floor-default` and `actions.free-disk-after-pull-reported` prove it bites.

## 2026-11-27 — shared helpers for three checks the consumers hand-roll (fleet-health #364)

- `Assert-PackageOrtProviderSet` in `WindowsPackageBinary.Common` compares one package directory's
  ORT providers with a proven list, in any order. A difference fails and names both sets. It
  replaces the `-join` and `-cne` comparison four consumers write after `Get-PackageOrtProviderNames`.
  `PackageBinary.ProviderSet.Tests.ps1` covers it, and `Msi.InstalledPath.Tests.ps1` adds a real MSI.
- `linux/scripts/lib/app-packaging-artifacts.sh` is new. `app_packaging_single_artifact` selects
  exactly one artifact of a suffix, and `app_packaging_linux_artifacts` the `.deb`, `.tar.gz` and
  `.AppImage` together. Neither changes the caller's glob options. `test-app-packaging-artifacts.sh`
  covers none, one and two of each format.
- `TestHarness.psm1` gains `Get-TestAstFunction` and `Get-TestAstAssignment` beside
  `Get-TestAstCommands`. `Get-ScriptFunctionDefinition` now uses the function query and still lifts
  the first definition.
- 20 mutation recipes guard the three. The consumers switch after their hub pin moves.

## 2026-11-27 — the duplicate-code gate reads PowerShell param blocks as idiom (owner decision)

- Owner decision of 2026-11-27: `verify_code_dupes.py` no longer counts a shingle that reaches into a
  PowerShell `param(...)` block, at script, function or script-block level, toward a pair. The block stays
  in the `MAX_OWNERS` idiom census, so a pair's count can only fall; the body after the block is compared
  as before. `--explain` reports the dropped shingles as idiom. Inline parameter lists and the
  `[CmdletBinding()]` attribute still count.
- The PowerShell literal masking and the new block marks moved to `docs/scripts/code_dupes_ps.py`, which
  keeps the gate under the 800-line file limit. The module joins the gate in the parameter and return
  tier of `lint-python-types.sh`.
- `code-dupes.allow`: 22 stale rows removed and 20 budgets lowered to the measurement. No row was added or
  raised.
- `test-code-dupes.sh` gains nine cases and `mutations.json` eight `code-dupes.ps-param-*` recipes, each
  proven to bite. `code-quality-tooling.md` § PowerShell param blocks are idiom, the gate registry, the
  derived mutation counts and the page's prose row follow.
- In AccelerANTgine, the three `Build-Windows.ps1` `Copy-*` pairs that shared only their parameter list
  (11 shingles each) now share nothing counted, and seven cross-file pairs fall under the threshold.

## 2026-11-27 — a Flutter 3.50 runner loads libgcc_s ahead of the engine's unwinder

- Flutter 3.50.1's `libflutter_linux_gtk.so` exports 31 of LLVM libunwind's symbols (ten `_Unwind_*`, four
  `__unw_*`, seventeen `unw_*`) but not `_Unwind_GetIPInfo`; 3.47.9 exports none. A runner lists the engine
  first among its libraries, so the first C++ exception aborts the app, even one the throwing library catches.
  OmniAccelerANT's integration test hit it (develop-red #408 x64, #411 arm64; fixed there in 0393907c and
  d53bf654). Ten lines of C++ against the real 3.50.1 engine abort with rc 134 when the engine leads NEEDED
  and catch when libgcc_s does.
- `cmake/KataglyphisFlutterUnwinder.cmake`: `kataglyphis_flutter_unwinder_first(<runner>)` links `gcc_s` inside
  `--push-state,--no-as-needed` ahead of `flutter`, and fails the configure when the runner already links
  `flutter` or the engine's path. Windows and macOS runners are left alone. With it, the same ten lines catch
  against the real engine.
- `05-frameworks/flutter/check-flutter-unwinder-order.sh <executable>...` fails unless libgcc_s is the first
  object in `ldd`'s load order that defines `_Unwind_RaiseException`. An unresolved library, a `readelf`
  error and a launcher without its ELF fail too; a `bundle-loader.sh --beside` launcher is graded by its
  `<name>.bin`.
- Suites: `test-cmake-flutter-unwinder.sh` (the link line, the refusals, and a runner and a control built
  against a stand-in engine, run and gated) and `test-check-flutter-unwinder-order.sh`. Nine
  `flutter.unwinder-*` mutations, all proven under Linux bash.
- `docs/failure-modes.md` § A Flutter 3.50 Linux app aborts at its first C++ exception, linked from the
  `libunwind.so.8` and ROCm entries; `code-quality-tooling.md` § The Flutter Linux unwinder order.
- Upstream fixed it on master (flutter/flutter#196451), not on 3.50 stable or 3.51 beta.
  `linux/upstream/flutter-unwinder-cherry-pick/ISSUE.md` is the prepared cherry-pick request, not posted.
  jotrockenmitlocken still has to adopt the module (BACKLOG CON150).

## 2026-11-27 — Renovate's Node moves to 24.22.3

- `RENOVATE_NODE_VERSION` 24.22.3 with both `.tar.xz` SHA-256s from nodejs.org's `SHASUMS256.txt`: renovate 45.1.2
  and later declare `node ^24.22.3`, so `renovate-local.sh` stopped at `npm ci` (EBADENGINE) on 24.22.2.

## 2026-11-27 — FFmpeg's tag archive is pinned on both lanes (CON227)

- `versions.env` pins `FFMPEG_SHA256`, the tag archive's decompressed-stream hash, and `FFMPEG_TAG_COMMIT`. Linux's
  new `fetch-ffmpeg.sh` checks the archive and refuses a git fallback off that commit; Windows'
  `Assert-FfmpegTarballStream` checks the archive before it is extracted.
- `spec_ffmpeg_tag_commit` moves both after Renovate moves the tag. The Windows driver forwards `FFMPEG_SHA256` to
  the FFmpeg stage only.
- It re-keys the Linux compiler image and the Windows FFmpeg stage, so it lands with a rebuild. Twelve new recipes.

## 2026-11-27 — a failure mode for a download right after its upload; CON302 pilot and FFmpeg pin status

- `failure-modes.md` names `None of the provided artifact IDs were found` after a fresh upload: the run's listing
  lags, so a job waits before the download or downloads in a later job (AccelerANTgine 71cbf1d).
- `BACKLOG.md` records CON302 step 7 in OxidANT (4890c0a) and what it leaves, and the FFmpeg pin that waits for
  the next rebuild.

## 2026-11-27 — the ORT Web stager for an app's site (OmniAccelerANT browser port step 1, CON233)

- `linux/scripts/lib/stage-ort-web.py` stages the image's ORT Web builds, JSPI, Asyncify and CPU, and JSEP with
  `--jsep`, under `ort/<version>-<build hash>/` with ORT's license texts and `ort/manifest.json`. It refuses a
  missing build, bytes that differ from `ort-webgpu-wasm.json`, and a wheel license text of another ORT
  version. Owner section: `docs-sites.md` § Staging ORT Web for an app. Suite `test-stage-ort-web.sh` and the
  `docs-site.ort-web-*` mutations.
- `40-build-wasm.sh` no longer collects a loader's `*.mjs.bak` and puts ORT's `LICENSE` and
  `ThirdPartyNotices.txt` beside the wasm. It lands with the next media build, which re-keys the web stage.
- `BACKLOG.md`: a CON233 note, and CON306 for receipts of the CPU and JSEP builds.

## 2026-11-27 — the hub AGENTS.md is under its 6000-word target (CON303 phase 3)

- `AGENTS.md` falls from 7,321 to 5,194 words. Six sections keep a short rule and a link; their full
  text moved to the owner pages: Repo Map to `overview.md` § Repo map, Shell safety to
  `shared-script-libraries.md` § Shell safety conventions, Background jobs to `linux-host-setup.md` § B11,
  Caching discipline to `build-cache-tiers.md` § Caching discipline, Push and Publish to
  `linux-cross-builds.md` § Push and publish rules, and Documentation Maintenance to `INDEX.md`. Every
  heading stays; `docs/INDEX.md`, `adopting-in-a-new-project.md` and the `test-ifs-safety.sh` comment
  point at the new owners. No rule changed; the doc-prose rows fall.
- `BACKLOG.md` CON303 marks the word budget done.

## 2026-11-27 — the last four invariant tables read as rule lists (CON303 phase 2)

- Script, test and packaging (Windows), shell helper, ONNX Runtime build and plugin, and test harness and lint
  invariants: each table row is a bullet, one clause per sentence. No rule changed; the doc-prose rows fall.
- `BACKLOG.md` CON303 records the second pass and what is left.

## 2026-11-27 — eight more invariant tables read as rule lists (CON303 phase 2)

- AMD source-stack, acceptance, compiler and SDK proof, GPU workflow, cleanup and relocation, local launch and
  handoff, packaging and licence, and Renovate driver invariants: each table row is a bullet, and each clause
  it chained with a semicolon is its own sentence. No rule changed; the doc-prose rows of the pages fall.

## 2026-11-27 — six invariant tables read as rule lists (CON303 phase 2)

- The one-column rule tables phase 1 moved out of `AGENTS.md` become bullet lists of short sentences, each
  former clause its own sentence, on six pages: release, uv and free-threaded, source-original notice, cache
  probe, reuse and delegated-maintenance invariants. No rule changed; the doc-prose rows of the six pages fall.
- `AGENTS.md` § Delegated Windows storage maintenance keeps one rule and the link; its other two sentences
  are items on the owner list.

## 2026-11-27 — AGENTS.md's Container Architecture, Quick Reference and Build Workflow keep only the rules (CON303 phase 2)

- `AGENTS.md` falls from 9,526 to 7,342 words. Each section keeps its heading, so consumer links still land,
  and states the rule with a link to the page that now holds the detail.
- New owner sections: `overview.md` § Tag naming (the tag table and every naming rule),
  `windows-build-lanes.md` § Local intermediate tags, `repository-family.md` § Contributing reusable work,
  `local-proof-workflows.md` § Run artifacts and operational scripts. The variant-chain mechanics join
  `linux-cross-builds.md` § A variant chain; the Windows lane, prerequisites, resume boundary and host fixes
  join their `windows-builds.md`, `windows-build-lanes.md` and `windows-host-setup.md` sections.
- Superseded history leaves the instructions: the `:latest-cross` tags are gone (decisions.md keeps both rows).
  No test asserted a moved line; none changed.

## 2026-11-27 — AGENTS.md's Linux Build Rules and Validation keep only the rules (CON303 phase 2)

- `AGENTS.md` falls from 12,299 to 9,526 words. Each Linux Build Rules and Validation bullet is now the one
  rule an agent must not break, with a link; the detail it carried moved to the page that owns it.
- New owner sections: `linux-cross-builds.md` § Rules for the Linux lane, `onnxruntime-single-source.md`
  § The rules on Linux, `code-quality-tooling.md` § Where the gates run (the four places table) and
  `cross-build-verification.md` § Runtime verification. Short rule paragraphs join the DeepStream, TensorRT,
  Intel, SBSA, Hailo, web-lane, wheelhouse, Chrome, uv-seed, free-threaded, ISA-floor, libsanitizer,
  host-config and PowerShell sections; the companion table gains the runtime smoke's two modules.
- Pointers that sent readers to `AGENTS.md` for that detail now name the owner sections. One `doc-dupes`
  allow row is gone, because its overlap is gone. `test-doc-numbers.sh` now wants the hook's fast-slug count
  on `code-quality-tooling.md` instead of `AGENTS.md`, because the gate table moved there.

## 2026-11-26 — a release carries FFmpeg's exact sources (CON227 step 3)

- `Export-NativeSourceArchive` copies the archives, build scripts, patches and `ffmpeg-sources.json` the bundle owes
  to the package folder's `source-offer/`, each checked against its SHA-256; `New-PythonAppPackage.ps1` calls it.
- `collect-release-assets.sh` collects a byte-identical copy from several lanes once, still fails on two different
  files of one name, and has `check-source-offer.py` prove every collected index complete before publishing.
- `Publish-NativeSourceOffer` refuses an offer that names one file twice. Ten new recipes, one re-anchored.

## 2026-11-26 — the develop-red watch retries a dropped connection

- One watch run failed and opened develop-red #402 on itself because GitHub closed a connection before any answer
  (`http.client.RemoteDisconnected`). urlopen leaves that unwrapped, so neither the 5xx retry nor the per-repository
  catch saw it. A GET now retries any transport failure (`TRANSIENT`) on the same delays, a write still never, and a
  repository that keeps dropping is named and the others settle.
- Two replay scenarios simulate the drop; three recipes, and `develop-red.repos-isolated` re-anchored.

## 2026-11-26 — an AMD AppImage's ORT core matches its wheel after the image's strip

- `verify-ort-appimage-payload.sh` asked every variant for exact, unstripped wheel bytes, but the image strips its CPU
  core (`30-build-native.sh`), which AMD packages carry; no wheel could match, so AccelerANTgine's AMD candidate
  failed with `expected one wheel matching every native library; found 0` (BACKLOG CON item (i) foresaw it). AMD now
  compares after GNU `strip --strip-all`; NVIDIA keeps the exact check. `test-ort-appimage-payload.sh` holds both.

## 2026-11-26 — Python app packages carry FFmpeg's GPL texts and source offer (CON227 step 2)

- `WindowsSourceOffer.Common.psm1`: `Copy-NativeSourceOffer` copies the texts and the offer of every image FFmpeg DLL
  a bundle holds; `Assert-PackageSourceOffer` compares them in the finished package with the image's bytes.
- `New-PythonAppBundle.ps1` copies them after cv2's closure, and `New-PythonAppPackage.ps1` checks the ZIP, MSI and
  MSIX. An image that predates the offer warns and passes, so a consumer stays green until the Windows rebuild.
- `SourceOffer.Common.Tests.ps1`, a shared offer fixture, the packager's structure test and ten recipes.

## 2026-11-26 — the ORT profile suite imports its fixture under python -I

- `test_verify_ort_profile.py` puts its own directory on `sys.path` before importing `ort_profile_fixture`:
  AccelerANTgine's GPU candidates run it with `python3 -I`, which leaves that directory off, so its 0.0.4 release run
  failed with `ModuleNotFoundError` before any GPU package was built. `test-verify-ort-profile.sh` now also runs it
  with `-I`; one mutation holds it.

## 2026-11-26 — the Windows FFmpeg ships its GPL texts and exact sources (CON227 step 1)

- `Publish-NativeSourceOffer` (`WindowsSourceOffer.Build.psm1`) writes, beside FFmpeg's binaries, the licence texts of
  FFmpeg, x264, x265 and dav1d from their exact trees, the archives they were built from with the build scripts and
  patches, `sources.json`, `SOURCE-OFFER.txt` and `provenance\ffmpeg.json`. x264 is a clone, so its archive is
  `git archive` of the pinned commit. The smoke gate checks the offer; the BtbN fallback writes none and fails it.
- The new leaf module is mounted only in the FFmpeg RUN; `WindowsNativeProvenance.Common` is unchanged, so the ONNX
  stage keeps its cache key. Not in an image yet: the owner holds the Windows rebuild.
- `SourceOffer.Build.Tests.ps1` and six recipes; nine FFmpeg-RUN mount recipes re-anchored on the two new mounts.

## 2026-11-27 — the acceptance retries a failed consumer once and cleans up as it goes

- The `:latest` acceptance failed once on jotrockenmitlocken: `sqlite3`'s build hook saved GitHub's
  500 page as `libsqlite3.so` and refused its hash. A consumer whose command exits nonzero now runs
  once more without its build outputs, and the receipt keeps the first attempt and its log.
- The rocm acceptance failed `No space left on device` in OxidANT's tests: three runs that day had
  kept 133 GB of consumer checkouts. Each passed consumer now loses its untracked build outputs at
  once (`git clean -ffdx`, submodules included); its versioned sources and Git stores stay, as the
  acceptance invariants require. `--keep-build-outputs` keeps them.
- A GPU variant's runtime lane budgets 280 GB per arch instead of 180: a rocm lane that rebuilt its
  package filled 225 GB free, its wrapper and the smoke beside it about 100 GB each.
- `image-acceptance.retries-a-failed-command`, `.retry-only-on-nonzero-exit`,
  `.retry-records-first-attempt`, `.passed-checkout-removed`, `.cleanup-reaches-submodules` and
  `disk-guard.gpu-variant-lane-budget`.

## 2026-11-27 — rustup downloads through curl on the emulated package stages

- The arm64 package stage failed twice in four runs: rustup 1.29.3 aborted under qemu-aarch64 while downloading,
  once in `rustup-init` and once in all three tries of `rustup component add rustfmt`.
- In the arm64 wrapper under qemu, the rustls backend aborted 3 of 6 installs and the default 1 of 6, while
  `RUSTUP_USE_CURL=1` passed 18 of 18. `RUSTUP_IO_THREADS=1` and `RUSTUP_CONCURRENT_DOWNLOADS=1` did not help.
- `ensure_native_rust_toolchain` runs `install-rust.sh` with `RUSTUP_USE_CURL=1`. `install-rust.sh` stays untouched,
  so the toolchain stage keeps its key; only the package stage re-keys. `rust.package-rustup-downloads-with-curl`
  holds it.

## 2026-11-27 — the free-threaded WebGPU proof reads stdout only

- The first riscv64 runtime smoke since the WebGPU factory checks failed `no unique successful free-threaded WebGPU
  factory proof`. ORT's `Unknown CPU vendor` warning under qemu-riscv64 went to stderr, which the probe had merged
  into the proof row.
- `check-free-threaded-wheels.sh` keeps the factory's stderr apart and adds it to the row only when the proof fails.
  The transport test's stub warns on stderr, and `probe.ft-webgpu-proof-reads-stdout` holds it. The smoke runs on the
  host, so no image re-keys.

## 2026-11-26 — the riscv64 NumPy probe wheel builds outside its pool

- The riscv64 wrapper failed `FT-PROBE-DEPS FAIL: probe dependency pool has unexpected entries` after `uv build`
  succeeded: uv 0.13.7 leaves its sdist extraction (`.tmp*/numpy-2.5.4`) under `--out-dir`, which was the pool.
- `populate` builds into `<pool>-dist`, moves the wheel in and removes the rest. The test's uv stub leaves the same
  tree behind; `probe.ft-deps-build-outside-pool` holds it. Only the wrapper's probe-deps RUN re-keys.

## 2026-11-26 — the runtime lane's zstd conversion no longer breaks the wrapper it pushes

- The first runtime lane since CON99 built and smoked the amd64 wrapper, then its push failed with
  `content digest sha256:0883bfe0…: not found`. `nerdctl image convert` with the source tag as its target loses the
  source manifest when no other image holds it; a wrapper built from an OCI layout is such an image. A small image built
  the same way reproduced it, and converting to a second tag did not.
- `_runtime_zstd_convert` converts to `<tag>-zstd`, retags and removes the staging tag. `test-runtime-push.sh`'s stub
  fails an in-place convert, and `runtime-push.zstd-converts-to-a-second-tag` and `runtime-push.failed-retag-stops`
  hold it.

## 2026-11-26 — Intel's GPU user space is asked for on amd64 only

- The first runtime lane since CON258 stopped in its input preflight on arm64 and riscv64:
  `Package 'intel-media-va-driver' has no installation candidate`. The existence check uses
  `apt-cache show`, which finds the name on the ports mirror, so `append_available_packages` kept it.
- `select_dev_packages` now asks for the three Intel packages only on amd64, like mingw.
  `intel-gpu.amd64-only` holds the guard; `intel-gpu.packages` follows the new indentation.

## 2026-11-26 — the package gates read an NSIS setup (CON302 step 4)

- `verify_package_license.py` and `verify_package_binary.py` read a `-setup.exe` with `7z -tNsis`, by `$INSTDIR`-relative
  path. `$PLUGINSDIR` and other `$` entries never match, a path held twice in any case fails, and only the selected files
  are extracted, which must come back exactly. On a Windows host both read the hub's real test setups.
- `Get-NsisSetupFileNames` and `Test-NsisSetup` (`WindowsMsiLicense.Common`) give the MSVC notice gate and both ORT
  censuses an NSIS branch. `New-PortableBundle` finds a setup by its first header, checks it and ships it once, whatever
  its name; before, a setup shipped unchecked and only beside a same-stem MSI or ZIP.
- The arm64 device job fails when the uninstaller leaves any file but `Uninstall.exe`, and names each one.
- `test_package_nsis_setup.py`, `Nsis.PackageGates.Tests.ps1` and fifteen new recipes.

## 2026-11-26 — the riscv64 torch twin builds torch_python again

- The riscv64 media stage failed its final store check: the `cp315t` torch wheel had no `_C`. scikit-build-core 1.1.2
  sets `Python_FIND_ABI=ANY;ANY;ANY;ON` for a free-threaded interpreter, and CMake 4.4.5's cross FindPython then found
  no `Development.Module`, so torch turned `BUILD_PYTHON` off with a warning. A probe build of the app-wheelhouse step
  showed the cache; a toy project in the sdk image showed that any explicit `FIND_ABI` fails and an unset one works.
- `_torch_build_free_threaded_wheel` drops both `FIND_ABI` cache values after the init cache and fails the twin unless
  `BUILD_PYTHON:BOOL=ON`. `wheels.torch-ft-drops-find-abi` and `wheels.torch-ft-requires-build-python` hold it.
  Only the riscv64 app-wheelhouse RUN re-keys.

## 2026-11-26 — NSIS setups and their uninstallers are test-signed (CON302 step 5)

- `WindowsMsix.Signing` gains `Invoke-AuthenticodeSign`, the format-neutral signtool step that `Invoke-MsixSign` now
  calls, and `Assert-AuthenticodeSigner`, which accepts a test certificate's untrusted root but not a foreign signer or a
  broken hash. `-Require` turns a missing signtool or `.pfx` into an error. signtool's `/p` password is redacted in the
  build log; it was printed in plain text before.
- `Invoke-NsisPackage`'s `SignPfx` key signs through `windows/scripts/nsis/Invoke-NsisSign.ps1` behind `!finalize` and
  `!uninstfinalize` with `= 0`, and checks the signer of the written setup. The password stays in the environment.
  On a Windows host a makensis 3.13 build test-signed and timestamped both files, and a wrong password stopped makensis
  with no setup written. Seven new `windows-lane.*` recipes; the CON227 owner decision is recorded in BACKLOG.

## 2026-11-26 — riscv64 OpenCV names libtiff6 beside libtiff-dev

- Chain `linux-publish-default-20261126b` failed media-riscv64 in OpenCV's bundled libtiff (`jconfig.h` not found):
  after today's libtiff `4.7.0-3ubuntu5.1` security update, apt 3.2.1's solver refused `libtiff-dev:riscv64` alone,
  so the best-effort deps install skipped it and OpenCV fell back. Reproduced in the riscv64 SDK image: named with
  `libtiff6`, or under `--solver internal`, it resolves. `opencv/install-deps.sh` names `libtiff6` for riscv64 only,
  so only the OpenCV branch re-keys; `lib.opencv-riscv64-names-libtiff6` holds it.

## 2026-11-26 — the hub AGENTS.md drops from 26,270 to 12,299 words (CON303)

- The one-line invariants appended under the seven priorities, in Quick Reference and in the rule
  sections move unchanged in substance to the page that owns each topic, one table row per rule, in
  sections named "… invariants"; `docs/INDEX.md` § Invariants by topic lists them. The "Copied X
  carries Y" rows sit together in `shared-script-libraries.md` § Companion files a copied helper needs.
- GPU architecture coverage moves to `linux-accelerator-images.md`, the Code Organization list to
  `shared-script-libraries.md` § Key shared utilities, the Windows disk-reclaim rules to
  `windows-host-setup.md` § Host disk reclaim and the delegated-maintenance policy to
  `windows-stevedore-and-docker.md`; `AGENTS.md` keeps a one-to-three-sentence rule and a link for each.
- `AGENTS.md` loses its decision dates and ids (each has its `decisions.md` row), keeps one bold
  phrase per section and splits long sentences at their clause breaks. Its `doc-prose` rows and the
  receiving pages' rows fall.

## 2026-11-26 — the hub builds NSIS setups with the pinned makensis (CON302 step 3)

- `WindowsNsis.Common.psm1`'s `Invoke-NsisPackage` builds a per-machine, zlib-compressed setup from
  `windows/scripts/nsis/setup.nsi` and `kataglyphis-common.nsh`: a stable uninstall key that an upgrade finds, the
  architecture check that names the other setup, the MSI guard and refusals that exit 2 when silent.
  `Resolve-MakensisExe` refuses any makensis but `NSIS_VERSION`, `Assert-NsisPayloadPath` fails a path at MAX_PATH,
  and `New-NsisFileList` lets the uninstaller delete only what the setup installed. `WindowsMsix.Common` exports
  `Invoke-PackagerTool` and shares `Assert-PackagerInput` and `New-PackagerParentDirectory` with the MSI path; two
  code-dupes budgets fell by one. Both architectures' setups compile with makensis 3.13; none was run.
  `Nsis.Common.Tests.ps1` (9 cases) and eleven `windows-lane.nsis-*` recipes hold it.
- `BuildKit.ModuleClosure.Tests.ps1` reads only tracked Windows Dockerfiles: its scan of the whole checkout failed on
  an unreadable folder under the ignored `logs/`.

## 2026-11-26 — Windows binaries carry the CFG bit (CON290 done)

- BeschleunigerBallett's hub pin `5514538c` contains `d3661575`, which links `/NXCOMPAT /DYNAMICBASE /guard:cf` and
  `/CETCOMPAT` off ARM64. `llvm-readobj` on `GraphicsEngine.exe` (sha256 `340b1bfd…`) from its Windows x64 build
  run 45749219579 (head `7f2a3413`) reads `GUARD_CF`, `DYNAMIC_BASE`, `NX_COMPAT`, `HIGH_ENTROPY_VA`, the
  `CF_INSTRUMENTED` guard flag with 6102 guarded functions and `EX_CET_COMPAT`. CET enforcement at launch on
  CET-capable hardware stays unmeasured.

## 2026-11-26 — the Linux QNN plugin's ort_core comes from the verified commit

- Chain `linux-publish-default-20261126` failed media-arm64: the QNN plugin's configure downloads
  `microsoft/onnxruntime/archive/refs/tags/v1.29.0.zip`, which GitHub has served as 404 since 2026-11-17. A
  previous run had it cached. `36-build-qnn-plugin-ep.sh` now fetches `ORT_QNN_EP_CORE_COMMIT` from Microsoft or
  the `onnxruntime` pin's fallbacks, checks `VERSION_NUMBER`, archives it as a local `refs/tags/v1.29.0.zip` and
  substitutes the fork's `ort_core` row and `URL_HASH` (SHA256), as the Windows lane does. The fork's six `ort_core`
  patches still apply; a live run fetched `2e2543fb` from `ROCm/onnxruntime` and dry-ran all six. Seven
  `onnx-ep-qnn.ort-core-*` mutations hold it.

## 2026-11-26 — source-pins.txt's ORT and GenAI rows follow versions.env in the same Renovate call (CON305 step 2)

- `sync_versions.py --write` copies the tag and commit of the `onnxruntime` and `onnxruntime-genai` rows in
  `source-pins.txt` from `versions.env` (`docs/scripts/source_pins.py`), keeping their fallbacks; `--check` fails a
  row that differs, is missing or repeats. `renovate-local.sh` already runs `--write` after its sweep, so the rows move
  in the same call and a held commit holds them too. `bump_coverage.py` no longer lists versions outside the pin files.
  The licence subprocess is one `website_licenses(mode)` that keeps the generator's raw status. Four new mutations.

## 2026-11-26 — the native ORT plugin header reads the environment without `_wgetenv`

- `shared/native/ort_plugin_eps.hpp`'s `environment_path` reads a variable on Windows with `GetEnvironmentVariableW`:
  clang-cl marks `_wgetenv` deprecated, and AccelerANTgine's `-Werror` Windows lanes failed on it
  (`-Wdeprecated-declarations`), so no NSIS setup was built there. The Linux path is unchanged.

## 2026-11-26 — the Linux IREE cross twin configures nanobind free-threaded

- Default chain `linux-publish-default-20261125` failed media on arm64 and riscv64: the `iree-base-runtime` twin
  linked `_runtime.cpython-315t-*.so` with no inputs, because its rebuild had produced the GIL-named module. CMake
  4.4.5's cross FindPython empties `Python_SOABI`, so nanobind kept the GIL pass's cached `NB_SUFFIX`; the Windows lane
  hit the same on 2026-11-08. `_iree_free_threaded_rebuild` now drops `NB_SUFFIX*`, passes `SKBUILD_SOABI` and fails
  when `build.ninja` builds no `nanobind-static-*-ft` library. Three `wheels.iree-twin-*` mutations hold it.

## 2026-11-26 — the warning census reads clang-cl, and a Windows build writes its own log (CON295 (c))

- `verify_warning_census.py` reads clang-cl's `path(line,col): warning: ... [-Wflag]` and a verbose ninja's
  `clang-cl.exe ... -c` lines, strips the colour codes a clang on a terminal prints, and normalises `.` and `..`, so
  `Src/a/../b/x.h` and `Src/b/x.h` are one warning and `Src/../third_party/` is foreign. `C:/ws/`, `C:/ws-mnt/` and a
  Windows runner's checkout are workspace prefixes; any other drive-letter path is foreign. On BeschleunigerBallett's
  Windows x64 logs it reads the 11 own warnings Phase 20 counted by hand (job 139485513493) and 0 after its fixes
  (job 139672697599, 1415 compile lines). File format and lane semantics are unchanged; two suite cases, six new
  mutations, two refreshed.
- `Invoke-CmakeConfigureAndBuild -BuildOutputLog <file>` also writes the build step's output there, failed build or
  not, so a Windows lane can hand the census one build. One Pester check with its mutation.
- `cmake/README.md` § Warnings as errors: per target names `COMPILE_WARNING_AS_ERROR` on a project's own targets as
  the family's way, after SYSTEM includes and a census at zero.

## 2026-11-26 — a DevTools call takes its caller's bound

- `check-docs-sidebars.js`'s `send(method, params, timeoutMs)` keeps 30 s as the default and takes a longer bound from
  a caller whose page holds its main thread: OxidANT's browser lane failed a path-traced step on a slow runner with
  "Runtime.evaluate got no answer from Chrome in 30 s", at one of its unpolled calls, on develop and on a branch alike.
  The socket's call pairing is `cdpClient`, apart from `launch`, so `test-chrome-close.js` drives it with a fake
  socket; two cases, two mutations.

## 2026-11-26 — LIBVPX_MESON_COMMIT moves with GStreamer in the same Renovate call (CON305 step 1)

- `spec_libvpx_meson_commit` joins the safe tier. When `GSTREAMER_VERSION` moves, it reads that release's
  `vpx.wrap`, pins the head of the branch it names and hashes the archive into `LIBVPX_MESON_SHA256`. The new
  `LIBVPX_MESON_GSTREAMER_VERSION` in `tool-pins.env` records the release, so a moving branch alone changes
  nothing. A wrap that names another repository refuses. Live it reproduces both of today's pins.
- `gstreamer_git_wrap` reads a `[wrap-git]` for it and for `spec_x264_meson`. `LIBVPX_MESON_SHA256` leaves the
  SHA exemptions; drift is down to the three pins on Microsoft's ORT and GenAI repositories.
- A `test-bump-versions.sh` case and `test-bump-coverage.sh` assertions; three new mutations, all proven.
  `tool-pins.env` is a Windows build input, so the four lanes need a new proof at their next build.

## 2026-11-25 — LLVM_COMMIT and TVM_COMMIT move in the same Renovate call (CON305 step 1)

- `spec_llvm_commit` and `spec_tvm_commit` join the safe tier. The sweep runs after Renovate, so they read the
  `LLVM_RELEASE` and `TVM_REF` tags Renovate just wrote and pin those tags' peeled commits; both match today's
  pins. The coverage audit drops them from its drift list, which now says when a drift pin is held.
- A `test-bump-versions.sh` case and two `test-bump-coverage.sh` assertions; three new mutations, all proven.

## 2026-11-25 — The Renovate call names the pins it does not move (CON305)

- `bump_versions.py --audit-coverage` (`docs/scripts/bump_coverage.py`) places each of the 550 pin-file keys in
  one class: Renovate, the bump sweep, a spec extra, `--write-all`, by hand, checksum or not a version. It names
  the drift pins, whose owner one call moves while they stay, and versions outside the pin files
  (`source-pins.txt`). `--coverage-json` writes the table.
- Every `renovate-local.sh` run ends with the brief form. A key in no class or a stale `FOLLOWS`/`STANDALONE`
  row exits the run 2.
- `--audit-unclassified` uses the same classes: the non-version filter no longer hides `_COMMIT`, `_ASSET` and
  `ORT_*` pins, so each of the 43 it hid now names its owner pin. `derived_keys` adds DeepStream's three OSS commits.
- `test-bump-coverage.sh` (three cases) and one `test-renovate-pin-sweep.sh` case; five new mutations, all
  proven. Both bump suites share `bump-versions-fixture.sh`, which holds the workspace and the offline helpers
  `test-bump-versions.sh` carried; its three mutations moved with them.

## 2026-11-25 — The Windows final stage pins NSIS 3.13 (CON302 step 2)

- `NSIS_VERSION` 3.13 and `NSIS_WINDOWS_ZIP_SHA256` in `versions.env`. `windows/scripts/host/Install-Nsis.ps1`
  downloads SourceForge's zip with `Invoke-WebRequest` and a non-browser user agent: SourceForge answers the shared
  helper's browser one with an HTML page. It checks the SHA256, accepts only the `nsis-<version>` root with makensis,
  `COPYING` and the zlib stub, and requires makensis to report that release.
- `windows/Dockerfile` runs it in the final stage, puts `C:\nsis\Bin` first on PATH and sets `NSISDIR`; `Test-Container.ps1`
  fails when makensis resolves anywhere else or to another version. No image carries it yet: the next Windows build
  rebuilds only the final stage.
- Renovate's `custom.nsis` datasource and `bump_versions.py spec_nsis` read nsis-dev/nsis's `v313` tags. The spec
  pins the zip's SHA256 only after its SHA1 matches SourceForge's.
- `deps.json` lists NSIS as `Zlib AND bzip2-1.0.6 AND CPL-1.0` with a source pointer; both SPDX ids are new in
  `license_obligations.py`.
- `Nsis.Install.Tests.ps1` (six cases), a `test-bump-versions.sh` case, and six new mutations, all proven.

## 2026-11-25 — an nvidia chain on amd64 builds arm64 by default (owner directive)

- `cross_nvidia_sbsa_active` is on unless `CROSS_NVIDIA_SBSA=0`, and a variant chain without `--target-arches`
  takes `cross_variant_default_arches`: `amd64,arm64` for nvidia on amd64 (arm64 through the SBSA cross route),
  `amd64` for rocm, the full default set otherwise. Before, a bare nvidia chain fell back to `amd64,arm64,riscv64`
  and was refused. Four stage-graph mutations hold the default, both variant defaults and the chain's use of them.

## 2026-11-25 — the NVIDIA AppImage check accepts a bundle's bare ORT soname

- `verify-ort-appimage-payload.sh --nvidia-core libonnxruntime.so` lets a bundle that ships only the soname ort
  dlopens pass; OmniAccelerANT's NVIDIA AppImage failed on the missing `libonnxruntime.so.1` after its TAR and DEB
  passed. The versioned soname stays the default for every other caller, and only the two core names are accepted.
  A host-independent NVIDIA fixture and two packaging mutations hold it.

## 2026-11-25 — CPack's NSIS setups compress with zlib

- The released NSIS setups of AccelerANTgine v0.0.3 and BeschleunigerBallett v1.6.0 carry NSIS's CPL-1.0 LZMA
  stub without a source notice, because CPack defaults to `lzma`. Both were built with NSIS 3.13, so the two NSIS
  CVEs do not apply. `kataglyphis_cpack_common` now sets `CPACK_NSIS_COMPRESSOR` to `zlib`;
  `test-cmake-package-license.sh` and one mutation hold it ([compressor](docs/third-party-licenses.md#the-nsis-setups-compressor)).
  The two repos release again once their hub pin moves.

## 2026-11-25 — :winamd64, :winamd64-nvidia and :winamd64-rocm carry 58d00ec7

- With the owner's approval, the three Windows images built at `58d00ec7` are published after their smoke and
  publish gates passed again in the push run: `:winamd64` `sha256:74d35f135f74ecb065a793bcf9861f216f3c4b3cd218467e315351b614213b3d`
  (289 passed), `:winamd64-nvidia` `sha256:ae107fbffbb99205e317137bcb5cb79888d4324db5d7888f087ebe521588a9ca` (319 passed,
  CUDA and TensorRT plugin EPs) and `:winamd64-rocm` `sha256:0e1d2f858d83357d4359727c92ad06b8ebf1668ca2e68fad8fcbeba7c2db4ffb`
  (286 passed, MIGraphX plugin EP). No smoke check failed. GPU execution stays unproven: this host has no NVIDIA driver,
  DirectML adapter or AMD GPU. The consumers' Windows lanes were dispatched on each tag.

## 2026-11-25 — A CI probe measures the image's makensis (CON302 phase 0)

- `windows/scripts/diagnostics/Measure-NsisSetup.ps1` packs a release's x64 bundle ZIP with zlib and with
  `/SOLID lzma` in the published `:winamd64` image. It records the makensis version, time, peak RAM and setup
  size, the 7-Zip listing, whether makensis takes the one-frame PNG `.ico`, and whether a silent install creates
  and removes a Start-menu shortcut. It resolves Scoop's shim, so the RAM figure is the compiler's.
- `windows-nsis-probe.yml` runs it on dispatch and uploads `nsis-probe.json`; it proves no shipped installer.
- `Diagnostics.NsisSetupProbe.Tests.ps1`: seven cases for the script generator, the listing parser and the shim
  reader; three new mutations, all proven.

## 2026-11-25 — The web smoke test accepts the fallback fonts of the transition lock

- `flutter_integration_smoke_test.sh` with `CHECK_FALLBACK_FONTS=1` still required every row of
  `fallback-fonts.lock`, but a build on the 3.47.9 image places the transition lock's rows. OmniAccelerANT's
  `[ci web]` lane failed on `notocoloremoji/v39` with HTTP 404.
- `fetch-fallback-fonts.py --print-generations` prints the lock's font paths, then its transition lock's, and needs
  no engine. The smoke test reads them from there and passes when the site serves one lock's whole set. A mix or a
  partial set fails. `FALLBACK_FONTS_LOCK` names another lock for the suite's fixtures.
- `test-flutter-smoke-test.sh`: three new cases; `test-fetch-fallback-fonts.sh`: one. Four new mutations, and
  `web-smoke.fallback-fonts-served` re-pointed, all proven.

## 2026-11-25 — A Windows-on-Arm laptop as a development host

- `docs/windows-on-arm-dev-host.md`: what an aarch64 laptop with unified memory carries, the sizing on a 32 GB,
  8-core device, which jobs run locally and which stay in CI, lavapipe's vector width there, and what to read after
  a freeze. Indexed in `docs/INDEX.md`.

## 2026-11-25 — `run-in-ci-image.sh` caps a container's memory and CPUs; sizing WSL2 for builds

- `--memory SIZE` and `--cpus N`, or `RUN_IN_CI_IMAGE_MEMORY` and `RUN_IN_CI_IMAGE_CPUS`, limit the run; the swap
  limit equals the memory limit, so a container at its cap is killed instead of swapping the WSL VM until the
  Windows host freezes, which a consumer's local builds did twice. A malformed value exits 2 before any engine
  call. `test-run-in-ci-image-limits.sh` holds both, over a fake engine; checked against nerdctl's cgroup files.
- `rancher-desktop-linux-containers.md` § Sizing the VM for container builds: the shared VM cap, `.wslconfig`,
  earlyoom, a cap per container, one heavy job at a time and a lean editor.

## 2026-11-25 — local proofs take the preflight group count from their source

- `normal_stage_launch.full_source` requires as many distinct groups as the proved checkout's `KNOWN_SLUGS`
  (42 at the earlier reference, 43 today) instead of a literal 42; the GPU and Media reviews record that checked
  count. Five mutations hold the slug comparison, uniqueness, slug parsing and both reviews. The 2026-11-25
  Omni comparison at 647bccb showed its NVIDIA candidate's missing `libonnxruntime.so.1` predates the CON231 pins.

## 2026-11-25 — The fallback-font check accepts the 3.47.9 engine while the image switches Flutter

- The published image still runs Flutter 3.47.9, whose engine requests Noto Color Emoji v32 and Noto Sans Symbols 2
  v24. The 3.50.1 lock failed every web build on it, OmniAccelerANT's docs publish among them.
- `fallback-fonts.lock` names `fallback-fonts-flutter-3.47.9.lock` in a `# transition:` line; it holds the rows from
  before the 3.50.1 refresh. `fetch-fallback-fonts.py` uses them only when the engine fails the lock and requests
  exactly those rows. It then places only them and says so. A partial match still fails.
- `test-fetch-fallback-fonts.sh`: two new cases. Four `fallback-fonts.transition-*` mutations, all proven.
- Owner decision. The line and the 3.47.9 lock come out once the 3.50.1 image is published (BACKLOG).

## 2026-11-25 — build-docs.yml checks its isolated apps live after each publish

- New input `live-url`. With `isolated-apps`, a `live-check` job runs after the publish job. It runs
  `check-live-site.js --isolated` on each app at `<live-url>/<app>/` and sweeps the files it published. The upload
  cannot be undone, so a red job means the live app is broken now.
- `docs-site.sh live <site>` reads `DOCS_LIVE_URL` and `DOCS_ISOLATED_APPS`. It checks every app, also after a
  red one, and refuses a plain-http address, no apps and a path outside the site.
- `test-docs-site.sh`: four new cases with a stub node. Seven `docs-site.live-*` mutations, all proven.
- OmniAccelerANT's `docs.yml` opts in with `live-url: https://kataglyphisinferenceengine.jonasheinle.de`.

## 2026-11-25 — a bundle launcher can preload GCC's unwinder (CON231)

- `bundle-loader.sh --gcc-unwinder` preloads the bundle's `libgcc_s.so.1`. OmniAccelerANT's AMD bundle
  aborted on the RX 9070 XT because `libflutter_linux_gtk.so` exports its own `_Unwind_*`, which cannot
  catch the `filesystem_error` ROCm's `librocm_kpack` throws and handles inside `libhipblaslt`'s
  constructor. With the preload the same bundle ran MIGraphX operators and passed CPU detector parity.
  Four mutations hold both preload paths, the rerun policy and the missing-library refusal.

## 2026-11-25 — the usable CPUs honour the cgroup quota

- Owner decision: every cgroup v2 `cpu.max` from the process's own cgroup up to the root counts, and the
  smallest quota on that path wins. The usable CPUs are `max(1, floor(min(affinity, quota)))`.
- `shared/contracts/usable-cpus.json` holds 11 cases: `max`, 1.5 CPUs, under one CPU, above the affinity, a
  missing file, no cgroup path, a limited parent, a tighter child, a tighter parent, another period, and a
  smallest share that is not the smallest number. `test-usable-cpus.sh` replays them through a reference rule.
- `genai-model-threads.py` follows the rule: `auto` and `text` read the affinity mask and every `cpu.max` up to
  the root. Its tests replay the case file and walk a fixture cgroup tree. Nine mutations, all proven.
- `onnxruntime-single-source.md` § The ORT thread rule defines the usable CPUs and links the file. CON304 keeps
  the consumer bindings: OxidANT, AccelerANTgine and OrchestrANT.

## 2026-11-25 — the Python plugin helper can reuse another library's registration

- `shared/python/ort_plugin_eps.py` takes `reuse_existing=True` in `register_plugin_library` and
  `select_plugin_device`, as the native and Rust helpers do: a device another library of the process already listed
  is used without registering the module again and is never reported as this helper's registration. OrchestrANT
  needs it to keep its current behaviour. Four cases, three mutations.

## 2026-11-25 — the Rust plugin helper can reuse another library's registration

- `shared/rust/ort_plugin_eps.rs` gains `append_provider_reusing_external`, the Rust form of the native helper's
  `reuse_existing`: a device another library of the process already listed is attached without registering the
  module again, and is never recorded as this registry's own. OxidANT needs it to keep using AccelerANTgine's
  registration in one app. Four cases, four mutations.

## 2026-11-24 — nine mutation shards, and the four slowest suites in sections

- Owner decision: both. The hub's mutation lane runs nine shards, and `source_ci/linux.py` reads the shard count
  from the tested revision's workflow instead of assuming eight.
- `test-docs-sidebars.sh`, `test-dead-functions.sh`, `test-mutation-gate.sh` and `test-runtime-push-queue.sh`
  have `-k` sections; each of their 143 recipes runs the cheapest section that bites it, proven here (the sidebar
  ones in the CI image). The push-queue suite's held upload, start wait and background job are three times
  shorter, and both of its "under 60 s" checks are now "under 20 s", so a mutant that waits them out still fails.
- The cost table gets a row per section, scaled from local runs; the next green run's logs replace them. The plan
  predicts about 17 minutes per shard, against 27 to 28 for three of eight before.
- The cost table is rebuilt from the nine green shard logs of run 45526187655; all 996 test commands now have a
  measured cost. That run's shards took 13 to 20 minutes.

## 2026-11-24 — An isolated web app on a docs site

- `linux/webserver/templates/flutter-web-isolated.htaccess` serves a cross-origin-isolated web app: COOP
  `same-origin`, COEP `require-corp`, `Permissions-Policy: camera=(self)`, the `.wasm` and `.mjs` types,
  `no-cache`, and `immutable` only under `ort/<version>-<build hash>/` and `models/<sha256>/`. Every directive
  is in FileInfo. `flutter-web.htaccess` is unchanged. Suite `test-flutter-web-isolated-htaccess.sh`; the
  htaccess suites share `htaccess-lines.sh`, which also sorts in byte order on any host locale.
- `build-docs.yml` takes `isolated-apps`: `docs-site.sh stage --isolated-app DIR` puts the template into a
  web app's directory below the site's root. OmniAccelerANT's `/app/` is the first.
- The link gate reads a root-absolute `<base href>` (`/app/`) from the site's root; it reported every link of
  such a page dead.
- `check-live-site.js --isolated` fails a route whose `crossOriginIsolated` is false and a base URL without
  COOP `same-origin` and COEP `require-corp`.

## 2026-11-25 — the TVM smoke reaches the shipped image and reads the right fact

- The runtime gate calls `smoke-torch-venv.sh` only with `STV_ASSERT_ONLY=1`, so `assert_tvm_codegen` never ran on a
  shipped venv; it runs there now. Its shared-LLVM check read the process map and failed on Torch-ROCm's own
  `libLLVM`, which a ROCm image always maps; it now fails only a `libtvm_compiler.so` that needs a `libLLVM`.
  Two cases, two mutations.

## 2026-11-24 — TVM links a private static LLVM

- `import tvm` crashed in about two of three ROCm app smokes: Torch-ROCm's own LLVM, loaded process-wide,
  interposed 117 references inside the shared `libLLVM.so.23.1` that TVM linked. `tvm.sh` now links the LLVM
  archives, which TVM hides, fails a `libtvm_compiler.so` that needs a `libLLVM` or exports `llvm::` symbols, and
  the runtime codegen smoke fails a process that mapped any `libLLVM`. An installed LLVM package maps `all` to
  nothing, so the patch takes the static targets from `LLVM_AVAILABLE_LIBS`; a version script keeps the inline
  `llvm::` members TVM's own objects instantiate local. Two suites, eleven mutations.

## 2026-11-24 — README words and width; the owner's NSIS answers

- `readme-length` holds every root README to 700 words and 160 characters a line besides its 100 lines (owner
  decision). Badge lines and lines that are only a link count for neither. A README already over them keeps rows
  in `readme-length.census` that may only fall, in the `doc-prose` census format; a consumer only reports until
  it seeds its census. Suite `test-readme-length.sh` gains `-k` sections and the family 22 recipes.
- The hub README is an overview again: 98 lines, 563 words and no line over 160 characters, from 2,353 words and
  28 wider lines (the widest 3,456 characters). The pages it links already held the detail.
- CON302 records the owner's NSIS answers and a sub-step for the CPack setups that ship LZMA without its
  CPL-1.0 notice. New: CON304, a shared case file for the usable-CPU rule.
- The consumer `AGENTS.md` template links `docs/writing-docs.md`.
- `test-gstreamer-original-notices.sh` has `-k notice|transport|package`, and each of its 73 recipes runs the
  cheapest section that bites it (34, 21 and 18). Every recipe ran all three suites before, about 30 s on the Pi;
  the three sections take 3, 10 and 17 s. Run 45421650403 on the fresh cost table was green, but three mutation
  shards took 27 to 28 of their 30 minutes.

## 2026-11-24 — the runtime storage guardian refuses a placement FINAL cannot read

- `launch-runtime-storage-guard.py launch` now requires the runtime's host tools checkout and revision and a directory
  beside the runtime output named `<output>-storage-guard`. Local FINAL reads an unloaded runtime's guardian only
  there; a guardian started from another checkout ran a whole runtime and was then unusable. One case, three mutations.

## 2026-11-24 — a Python mutant never runs the previous mutant's bytecode

- `verify_mutations.py` deletes a `.py` target's cached bytecode after writing each mutant and after restoring it.
  Python trusts a `.pyc` whose source size and mtime second match, so a same-size second mutant of one module ran
  the first one's code and survived on a fast host. `test-mutation-gate.sh` covers it; two mutations.
- The CON50 probe fixture carries its own `cargo` dispatcher and a planted host `cargo`, since the probe now asks
  `cargo <tool> --version`.

## 2026-11-24 — two runtime smoke probes read the shipped image correctly

- The `cargo-qa-tools` probe now asks `cargo <tool> --version`: `cargo-mutants --version` rejects the flag, so every
  amd64 image reported `cargo-mutants=` empty although 27.1.0 was installed.
- `Dockerfile.torch` ships `03-media/free-threaded-wheels.sh` and its twin table to `/opt/scripts/03-media/`; the
  FT-STORE probe sources them, failed without them and reported "the in-image probe never finished".
- `test-runtime-probe-inputs.sh` checks both against fake tools and the Dockerfile COPY lines; three mutations.

## 2026-11-24 — the Linux torch stage checks out OrchestrANT's hub submodule

- Since OrchestrANT 3abd84e (CON289) its `setup.py` copies hub modules from `third_party/ANTfrastructure`, and a clone
  without that submodule fails `uv sync` ("verify_ort_profile.py is missing"). The Windows torch stage hit it first
  and checks the submodule out since this hub's windows-torch commit; `assemble-torch-app.sh`'s `fetch_app_tree` does
  the same now, `--depth 1` and not recursive, before its next app ref reaches the error. One case, one mutation.

## 2026-11-24 — the mutation shard plan has fresh costs

- `docs/scripts/mutation-costs.json` is rebuilt from the cost lines of run 45373701267 (all eight shards) and
  run 45404285986 (the seven green ones). 469 of 950 test commands had no cost and were planned at the median,
  1.2 s per entry. Shard 3 then drew `test-gstreamer-original-notices.sh` (73 entries at about 25 s) and was
  cancelled at its 30-minute timeout. Now 949 commands have a cost; only `test-doc-prose.sh -k hub` is missing.
  The new plan gives every shard the same predicted load, 17 % below the old plan's heaviest shard.

## 2026-11-24 — docs get a style page, a glossary, a decisions page and a prose ratchet

- Priority 4 in `AGENTS.md` is narrower (owner decision, docs audit): `AGENTS.md` changes only for a new or
  changed rule, the README only for a new entry point, a mechanism goes to the `docs/` page that owns it and
  history comes here. Dates, decision ids, run ids and hashes stay in this file, `BACKLOG.md` and the new
  `docs/decisions.md`.
- New pages: `docs/writing-docs.md` (twelve rules, each with a before and after from a real page, and
  templates for a topic page, a failure entry and an `AGENTS.md` "Common tasks" block), `docs/glossary.md`
  (twelve family terms as the docs use them) and `docs/decisions.md` (the owner decisions the docs cite, each
  with its date and reason).
- New gate `doc-prose` (`linux/scripts/verify_doc_prose.py`): per page the average sentence length, the share
  of sentences over 30 words, dates and ids per 1000 words and bold per 1000 words, frozen in
  `docs/scripts/doc-prose.census`. A value may only fall; a page without rows meets fixed limits (22 words, 15 %,
  2 per 1000); the `AGENTS.md` word count is a row too, against a target of 6000 here and 3000 in a consumer.
  It runs in preflight and the commit hook, and through `run-lint-gates.sh` in every consumer, report-only until
  the consumer seeds its census. Its splitter keeps list items apart and skips reST directives, so a generated
  page no longer reads as one 1393-word sentence. Suite `test-doc-prose.sh`, 39 recipes.
- BACKLOG: CON302 (an NSIS setup beside MSI and MSIX, with the owner's decisions and the steps) and CON303 (the
  remaining docs phases).
- Home Assistant's runtime `config/ip_bans.yaml` is ignored, so it is never committed.

## 2026-11-24 — :winarm64 carries the 946c1637 bundle

- The ARM64 bundle built at `946c1637` passed its smoke gate and all 22 device steps. `:winarm64` now points at
  `sha256:f0a860faba4629ff51897ffacef8de1905928902011c062459102991b6260a75`, promoted by
  `windows-arm64-acceptance.py`, and the six consumers' Windows lanes were dispatched on it
  ([acceptance](docs/windows-cross-builds.md#accept-an-arm64-image-before-moving-its-tag)).
- Test fixtures no longer name the build host's LAN addresses: the image-env and sccache-level suites use
  `10.255.255.16`/`.26`, which the leak gate still flags as private, and `Set-SccacheS3Level.ps1`'s example uses
  `192.0.2.26`.

## 2026-11-24 — the old public nvidia stage tags and two legacy packages are gone

- With the owner's approval, `ghcr-delete-tags.sh` deleted `cross-toolchain-nvidia-amd64`, `cross-media-nvidia-amd64`
  and `cross-android-nvidia-amd64` from the public package; they carried TensorRT SDK files from before the stage
  images moved to the private `-stages` package. The packages `kataglyphis_beschleuniger_windows2025` and
  `kataglyphis_beschleuniger_test`, untouched since 2025, were deleted whole. No repository named any of them. A dry
  run selected exactly these versions first; afterwards all five answer 404 and the public tags resolve unchanged.

## 2026-11-24 — old candidate tags go on a list for approval

- 15 versions of the public package (about 223 GB) carry only `candidate-*` tags, which never expire.
  `linux/host-config/ghcr-candidate-tags.py` lists those older than 30 days with the tracked files that name
  them, and prints the `ghcr-delete-tags.sh` command; it deletes nothing. None is old enough today; the first
  qualify from 2026-11-26. `ghcr_candidate_tags_tests.py` and one mutation
  ([B8](docs/linux-host-setup.md#b8-ghcr-registry-hygiene)).

## 2026-11-24 — the weekly GHCR prune covers the private stage package

- `ghcr-cleanup.yml` also prunes `kataglyphis_beschleuniger-stages`, which held about 167 GB in 30 untagged versions
  no tag references. Its `MIN_TAGS` guard is 3 for that package only, since it carries one tag per nvidia stage.
  A local dry run kept the 6 tagged versions and planned the other 30. `ghcr_cleanup_workflow_tests.py` and two
  mutations hold both steps ([B8](docs/linux-host-setup.md#b8-ghcr-registry-hygiene)).

## 2026-11-24 — CI artifacts keep days, not the 90-day maximum

- An audit of the 13 public repositories found 1.64 TB of Actions artifacts. Every package upload of the
  shared lanes kept the 90-day maximum. `python-ci-linux.yml`, `python-ci-windows.yml` and
  `container-ci-windows.yml` now keep package and report artifacts 30 days on `main`, 14 on `develop` and
  5 elsewhere; the new `artifact-retention-days` input overrides it. Same-run hand-offs keep 1 day, and
  `winarm64-bundle` 2 days on its daily run and 14 on a manual candidate run. `artifact_retention_tests.py`
  and three mutations hold it ([policy](docs/python-ci.md#how-long-the-artifacts-live)). Existing artifacts
  keep their old expiry.

## 2026-11-24 — the ARM64 acceptance tool is versioned

- `linux/scripts/local-proof/windows-arm64-acceptance.py` replaces five ignored handoff scripts. It uploads
  the graded `bk-winarm64` image by digest, checks a device run's receipt and log, and moves `:winarm64` only
  with `--apply`. A device run on a later `develop` commit counts only when no path between the image source
  and that commit lies in the Windows build closure. The tool derives that closure from the Windows
  Dockerfiles' context copies and bind mounts, plus `windows/`, the host-read pin files and `.dockerignore`;
  a coarse prefix list first blocked Linux-only commits. `windows_arm64_acceptance_tests.py` and four
  mutations cover the refusals ([procedure](docs/windows-cross-builds.md#accept-an-arm64-image-before-moving-its-tag)).

## 2026-11-24 — the docs match the tree again, and name no host

- The build host's name is gone from every tracked file; the Home Assistant notes write the MQTT broker as
  `<mqtt-host>:1883`.
- No home host name or LAN address is left in the tree (owner decision): the fleet's hosts are `catcam-2`,
  `sbc-1` and `win-1` in the inventory, the README tables and the LLM registry, the Windows host's setup
  script is `setup-win-1.sh`, and addresses are placeholders. On a control node, rename `host_vars/<old>.yml` to the new
  key and make `win-1` resolve for `backends.json`. Home Assistant ids that hold `mintberry` stay, since a new
  `unique_id` would start the cam's long-term statistics from zero.
- `code-quality-tooling.md` carried an older second copy of its mutation-gate sections behind a broken heading.
  The copy is gone, `## Doc numbers are derived` is whole again, and the pre-push section names the image-runner
  retry. The warning census section says how a consumer's CI runs it; it is not a preflight slug.
- Stale facts fixed against the tree: `jq` is in the Linux image, the action, reusable-workflow and consumer
  counts, the `#requires` exceptions, the hook suite paths, the doc gates, where host-tool checksums live, what
  `sync_versions.py` rewrites in the docs, the `01-core` count and two contradictions in `failure-modes.md`. The
  adoption checklist now lists `.github/consumers.json`, and two done backlog items are pruned.

## 2026-11-24 — the no-push runtime wrapper finds its wheelhouse again

- The local wheel context keeps the stage name `runtime_wheels` instead of a digest-pinned image
  reference, which BuildKit sent to the registry. The fix existed on an unmerged branch since
  2026-11-14 and is now on the main line.
- `launch-normal-runtime.py --runtime-source` accepts a later commit on a verified Android parent
  when only host-only runtime files differ among the base-to-Android inputs.

## 2026-11-24 — CON295 (c) is done in AccelerANTgine

- AccelerANTgine went through all three warning steps: its x64 lanes hold their own warnings with
  `verify_warning_census.py` (GCC 16, clang 48, matched exactly in CI), it fixed them down to a doxygen note on a fuzz
  test (b96099a4), and its library, CLI and demo build with `-Werror` (`/WX` under clang-cl) on every lane (4eac5a56).
  Two lessons for the next consumer, in CON295: CMake compiles an imported module's BMI with the importing target's
  flags, so a dependency module's own warnings (GCC's TU-local ones in nlohmann) need `-Wno-error`; and SYSTEM on
  Abseil breaks clang-cl's parse of its `function_ref.h`, so it is SYSTEM for GCC and clang only.

## 2026-11-24 — the Linux torch stage checks out OrchestrANT's hub submodule

- Since OrchestrANT 3abd84e (CON289) its `setup.py` copies hub modules from `third_party/ANTfrastructure`, and a clone
  without that submodule fails `uv sync` ("verify_ort_profile.py is missing"). The Windows torch stage hit it first
  and checks the submodule out since this hub's windows-torch commit; `assemble-torch-app.sh`'s `fetch_app_tree` does
  the same now, `--depth 1` and not recursive, before its next app ref reaches the error. One case, one mutation.

## 2026-11-24 — the Windows torch stage checks out the app's hub submodule

- `uv sync` of OrchestrANT failed in `Dockerfile.torch`: since OrchestrANT `3abd84e` its `setup.py` copies hub
  modules from `third_party/ANTfrastructure`, and `New-TorchAppCheckout` cloned without submodules. It now
  initializes that one submodule shallowly, without nested ones. `TorchApp.Checkout.Tests.ps1`, one mutation
  ([failure mode](docs/failure-modes.md#torch-stage-verify_ort_profilepy-is-missing--check-out-the-hub-submodule-before-building)).

## 2026-11-24 — every Windows wheel install pins packaging

- The arm64 media merge refused the same mixed `packaging` after the TVM fix below: `wheel` also pulls
  `packaging`, and the TVM cross path, IREE, FFmpeg and GenAI installed `wheel` without it.
  Each of those `Install-CpythonPipPin` calls now names `packaging`, and `Build.PipPins.Tests.ps1`
  treats `wheel` like the other build tools; one mutation
  ([failure mode](docs/failure-modes.md#windows-media-merge-a-merge-would-leave-a-mixed-install-pin-one-version)).

## 2026-11-24 — the TVM branch pins packaging with its build tools

- The Windows media merge refused `packaging` 26.3 from media-core beside 26.4 from TVM: TVM's branch
  installed `scikit-build-core` and `setuptools-scm` before it had `packaging`, so pip took the release that
  appeared between the two builds. `Build-TvmFromSource.ps1` now names `packaging` in that pinned install, and
  `Build.PipPins.Tests.ps1` fails a call that installs either tool without it; one mutation
  ([failure mode](docs/failure-modes.md#windows-media-merge-a-merge-would-leave-a-mixed-install-pin-one-version)).

## 2026-11-23 — build ROCm Media from a reviewed newer source on the same GPU parent

- `launch-normal-media.py --media-source/--media-source-proof` accepts a later commit when it
  descends from the GPU source, has its own complete preflight and leaves every compiler, SDK
  and GPU input byte-identical. The Media export recomputes that review.

## 2026-11-23 — fetch ONNX Runtime sources by verified commit with fork fallback

- Microsoft's ONNX Runtime, GenAI and onnxruntime-extensions repositories return 404.
  Linux Media and Android now fetch each source through `source-fetch.sh`: the upstream tag
  first, then the pinned commit from fork networks, and every checkout must match its pin.
- GenAI builds against the verified extensions checkout instead of cloning it in CMake.
  The Windows lane still clones the Microsoft URLs and remains blocked.

## 2026-11-23 — refresh SDK fallback fonts for Flutter 3.50.1

- Pin every Noto Color Emoji v39 and Noto Sans Symbols 2 v25 chunk requested by
  the built Flutter SDK, with SHA-256 verified against the original font downloads.

## 2026-11-23 — the MSVC runtime notice is final (CON228)

- `cmake/msvc-runtime-notice.txt` loses its DRAFT line and names the Visual Studio license terms as the governing
  text; it pointed at Redist.txt, which only lists the redistributable files. It now says the DLLs are unmodified,
  that installing or using the package means agreeing to those terms, and links the license terms beside the
  redistribution list. The owner approved the wording after a check against the Distributable Code conditions:
  MIT projects meet the Excluded License condition and an MSI shows the notice on the accepted licence page; for a
  ZIP or MSIX, which only carry it, Microsoft's text does not say whether that counts as agreeing
  ([`third-party-licenses.md`](docs/third-party-licenses.md#the-msvc-runtime-notice)).

## 2026-11-23 — an install tree refuses build-time files (CON299)

- `Assert-InstallTreeLayout` (WindowsCrossBundle.Common.psm1) and `New-PortableBundle -ForbidBuildTimeFiles` refuse an
  install tree with headers, CMake or pkg-config packages or import and static libraries in it, naming the count and
  the first files; `-Allow`/`-AllowBuildTimeFile` except what a product ships on purpose. BeschleunigerBallett's
  Windows bundle had shipped 52 gtest and gmock files (found by its CI track). `check-install-tree.sh` is the Linux
  twin with the same rule. Opt-in, so no consumer turns red before it chooses; one Pester case, one shell suite, three
  mutations.

## 2026-11-23 — the warning census (CON295 (c) step 2)

- `linux/scripts/verify_warning_census.py` is the per-repo warning ratchet the owner chose today: it counts a
  lane's GCC and clang warnings in the repository's own code, each `path:line:flag` once, and holds them at the
  `<lane> | <flag> | <count>` rows of a committed census file. Growth fails, and so does a drop until the row is
  lowered in the same commit; a log that compiled nothing fails rather than read as zero. BeschleunigerBallett's GCC
  job reads 37 own warnings over six flags. `test-warning-census.sh`, six mutations; clang-tidy findings, which name a check and no -W flag, do not count. The consumers wire it next.

## 2026-11-23 — IWYU's fatal errors are unread units

- `code_quality_run_iwyu` counted only `: error:`, but IWYU writes `: fatal error:` for a missing header, so a
  planted one stayed green in BeschleunigerBallett (found by its CI track). It counts both; one case, one mutation.
  `failure-modes.md` explains why GCC still warns in a SYSTEM header at an LTO link (spdlog's 8
  `-Wstringop-overflow` in BeschleunigerBallett's profiling job), and CON299 queues a shared check that refuses
  build-time files in an install tree.

## 2026-11-23 — RustDesk on a Windows host: Chocolatey updates, direct IP access, the permanent password

- `docs/windows-host-setup.md` gains Phase F, the Windows counterpart of the Linux page's RustDesk phase.
  winget has no RustDesk package and Scoop's is the portable exe without a service, so
  `Install-RustDesk.ps1` installs and updates Chocolatey's `rustdesk.install` (the official MSI) and
  registers the weekly SYSTEM task `RustDesk Update (choco)`. It backs up both config directories first,
  refuses while a session is open, and runs Chocolatey's installer only with a valid Chocolatey Software
  signature. `Set-RustDeskDirectAccess.ps1` turns on direct IP access and proves a RustDesk listener on
  the port; `Set-RustDeskPassword.ps1` sets the permanent password, which RustDesk never shows again.
- `WindowsRustDesk.Common.psm1` holds the CLI calls: `rustdesk.exe` is a GUI-subsystem binary that
  prints only into a pipe, `--option` reads every value back, and the missing-admin reply becomes an
  error. `Host.RustDesk.Tests.ps1` adds ten cases against a fake CLI; nine mutations all go red. Proven
  on one host: 1.4.6 → 1.5.3 kept its config, and 1.5.3 listened on `[::]:21118` without a restart.

## 2026-11-23 — an IWYU report is green only when every unit was read (CON295 (a))

- `code_quality_run_iwyu` read only the log's error lines, so a missing driver (status 127), a driver that stopped
  on a compile-DB failure, and a unit absent from the compile DB each reported green with every unit "read"
  (found by the Windows session in issue #249, confirmed with the official IWYU 0.23 `iwyu_tool.py`: 0 of 1 and
  1 of 2 units ran). Under `set -e` the same function aborted on the driver's suggestion status or on a log
  without errors. Each requested unit must now appear in the log with an include list or as correct, matched by
  path suffix; the driver status is captured and only reported. `CODE_QUALITY_IWYU_TOOL` and its `env-knobs`
  allowlist entry are gone: the driver comes from `PATH`, as the fixture already supplied it. Five new cases in
  `test-code-quality-iwyu.sh`, four mutations.

## 2026-11-23 — workflow_run filters are graded as GitHub patterns

- `verify_workflow_conventions.py` gains its sixth check, `run-filter`, armed from the start: each
  `on.workflow_run.workflows` entry is read with GitHub's filter grammar (`*`, `**`, `?` and `+` repeating the
  character before them, `[...]` with only a-z, A-Z and 0-9 ranges, `\` escapes) and must match a workflow's name
  in the tree. Every consumer's `retry-disk-refusal.yml` named its lanes as `"... build + test"`, where `+` repeats
  the space, so the filter never matched and a disk refusal on those lanes was never retried; BeschleunigerBallett's
  `[ci <lane>]` was no valid pattern and started a phantom run on every completed workflow (found by its CI track,
  fixed there in e6832053). The hub's own `'Docs · build \+ publish'` is escaped; the consumers escape theirs at
  their next pin (OxidANT 4, AccelerANTgine 3, OmniAccelerANT 4, OrchestrANT 3, WebDavClient 2 filters). The
  README says the names are patterns. `test-workflow-run-filters.sh`, three mutations.

## 2026-11-23 — hardening's PIE reaches a target from any scope (CON297)

- `myproject_enable_hardening` set `CMAKE_POSITION_INDEPENDENT_CODE` in the caller's scope: called from a function,
  such as BeschleunigerBallett's `myproject_enable_local_hardening`, it stayed in that function and reached no target,
  so BeschleunigerBallett's executables were PIE only through clang's default (found by its CI track). A real target
  now gets `POSITION_INDEPENDENT_CODE` itself, and an INTERFACE target hardened from a function warns that its PIE
  reaches nothing; at the project's scope the variable is set as before. Three cases in
  `test-cmake-hardening-linux.sh`, two mutations.

## 2026-11-23 — the quality report skips agents-drift without a docs table (CON298)

- `quality-report.sh` called a consumer without a `[docs]` table "incomplete": the `agents_drift` collector ran
  `verify_agents_drift.py`, which refuses such a repo, and turned the refusal into a failed metric, so
  `code-quality-report.yml` with `quality-report: true` failed though agents-drift is scoped to the AI consumers
  (found by BeschleunigerBallett's CI track, which declared a table to get past it). The collector now reports the
  metric as not collected, "no [docs] build_list and source", as it does for a repo without `AGENTS.md`; one test
  and one mutation. CON295 records AccelerANTgine's IWYU wiring (0126297) and BeschleunigerBallett's SYSTEM
  includes (a9333e7e); CON297 records that the hardening module's PIE reaches no target from a function.

## 2026-11-23 — IWYU reports on the units without modules (CON295 (a))

- IWYU never ran: `myproject_apply_iwyu` set the property on the INTERFACE target `myproject_options`, which reaches
  no compile, and the image's `include-what-you-use` 0.23 is built on clang 19, so it cannot load the clang 23
  build's module files ("PCH file uses a newer PCH format"). The owner chose a report on the plain units:
  `code_quality_find_iwyu_files` lists the units that neither declare nor import a module (5 of AccelerANTgine's 37,
  35 of BeschleunigerBallett's 121), and `code_quality_run_iwyu` runs `iwyu_tool` over them and counts the files
  with suggestions. Suggestions stay green; a unit IWYU could not read is red. `myproject_ENABLE_IWYU` is now OFF.
  `test-code-quality-iwyu.sh` covers the selection and the verdict, with three mutations.

## 2026-11-23 — CON288 done: every contract case replays in its bindings

- **CON288 is done.** Each shared case file the oxidation roadmap asked for exists and replays where it belongs: the
  D8 stream cases and whole answers (OxidANT c10095f, OrchestrANT 9c3882b, OmniAccelerANT 20c940a), the think split
  (OxidANT 5bf5639, OrchestrANT 3abd84e, OmniAccelerANT 2620136), the fixture's refusals (OxidANT 5bf5639, OrchestrANT
  3abd84e, AccelerANTgine 5207eb7), and ModelANT's full-size frames by tensor digest and raw-head cases (ModelANT
  b47ed40 and f845b60). All three detectors match the four frames bit for bit (OrchestrANT 2d82f87, OxidANT c881224,
  AccelerANTgine cedb886); OrchestrANT and AccelerANTgine replay the raw heads, and AccelerANTgine's suppression now
  sorts stably, so equal scores keep the lower candidate (D6). OxidANT decodes no raw head. AccelerANTgine's think
  split rides its text pilot, OxidANT's roadmap step 4.

## 2026-11-23 — CON289 done; CON288's cases replayed in every binding

- **CON289 is done:** no consumer keeps its own ORT-profile count. OxidANT dropped its copy earlier (56865c4), and
  OrchestrANT's `setup.py` now copies `shared/python/verify_ort_profile.py` into `orchestrant/_hub` at build time,
  where Cython compiles it into the wheel, while a checkout reads the hub's file itself (OrchestrANT 3abd84e; ce48210
  keeps the copy in a wheel built from the sdist, which carries no `third_party`). Its bundle's
  `ort_profile.operator_counts` calls the hub's rule.
- **CON288:** every binding replays the new cases of (a) to (c): the D8 stream cases in OxidANT, OrchestrANT and
  OmniAccelerANT, the think split in all three, and the fixture's refusals in OxidANT, OrchestrANT and
  AccelerANTgine, whose C ABI gains status 11 for `context_length_exceeded`. (e) is in ModelANT b47ed40:
  four full-size frames compared by tensor digest and seven raw-head decode cases under D6.

## 2026-11-23 — the think split, the fixture's refusals and an importable ORT count (CON288 (b), (c); CON289)

- `shared/contracts/think-split.json` maps a reply's text pieces to `shown`, `answer` (OxidANT's per-block rule),
  `final` (the lab's text after the last `</think>`), the thinking count and the late closes, owner decision D5.
  `final` stops at a `<think>` that opens after the last close and never closes (owner, 2026-11-23): the lab graded
  `X<think>b` for such a reply, against its own comment that an unclosed block holds no answer. A late close inside
  one piece hides the text before it, as the web shows it. `test-think-split.sh` replays the 11 cases through a
  reference splitter, and two recipes guard the cut and the hidden text.
- The tiny-model fixture gains five cases refused before GenAI runs: a role outside the four, a NaN temperature, the
  prompt and the budget over the context (`context_length_exceeded`, D7), and a NUL byte in a message and in a stop
  string. JSON holds no NaN, so the case writes `"temperature": "NaN"` and each binding's replay turns it into a
  float NaN (owner, 2026-11-23).
- `shared/python/verify_ort_profile.py` exports `model_nodes` and `operator_counts` (CON289), which its `main` uses
  and a test imports; `packaging.ort-profile-require-operator` points at the function's indentation.
- **Consumers:** the bindings fail the new fixture cases and the think-split file at their next pin until they map
  `context_length_exceeded`, pass `temperature` and `stop`, and follow the split; OrchestrANT copies the ORT count in
  at build time (owner, 2026-11-23).

## 2026-11-22 — continue the local NVIDIA Android export through runtime and FINAL

- Launch the amd64 and arm64/SBSA runtime from the verified same-target Android
  export. Use the NVIDIA GPU ORT and CUDA Torch packages, the amd64 Android
  wheelhouse export and the target runtime wrapper.
- Bind the original Android, Media and runtime receipts in local FINAL. Check
  the recorded runtime environment and worker closure before the complete
  consumer plan. Actual builds and consumer acceptance remain pending.

## 2026-11-22 — carry NVIDIA Linux Media through the Android stage

- Use the same-target NVIDIA Media receipt to launch Android on amd64 and
  arm64/SBSA. The OCI exporter checks inherited accelerator settings and all
  Media ancestor layers and requires a target-suffixed runtime context.

## 2026-11-22 — bind NVIDIA Linux GPU and WebGPU Media to the target SDK

- Add local amd64 and arm64/SBSA GPU and Media launch/export profiles. Bind
  the exact SDK source, target-specific image config, immutable native OCI
  ancestry, both required Media Wasm modes and the 300-GiB Media floor.
  Ordinary ROCm Media now uses the same launch floor.
- Synthetic OCI tests cover the launcher and export contracts. Fresh builds,
  downstream runtime/FINAL acceptance and physical GPU tests remain pending.

## 2026-11-22 — continue default Linux Android through runtime and local FINAL

- Launch the existing runtime chain for default amd64, arm64 and riscv64 from
  same-target stopped Android receipts. Local wheel exports use the artifact's
  build-host platform and the runtime build uses the target platform.
- Retain exact parent/source bindings through the six-consumer local FINAL
  entry and use the same 300-GiB runtime admission. Synthetic transport and
  receipt tests exercise these paths. Fresh builds and acceptance are pending.

## 2026-11-22 — continue default Linux Media through native Android handoffs

- Extend the existing OCI export and ordinary Android launch entries to the
  default amd64, arm64 and riscv64 chains. Bind target-specific receipts, baked
  cross environment, immutable SDK/Media parent, both Media Wasm modes and all
  ancestor layers. Keep the ROCm command defaults and current disk admission.
- Test all three command and receipt paths with synthetic OCI data. Actual
  foreign Media/Android builds, runtime and FINAL acceptance remain open.

## 2026-11-22 — qualify arm64 and riscv64 SDKs for default Media

- Bind the foreign SDK receipts to the matching producer, Linux amd64 image,
  target LLVM drivers and C/C++ QEMU smokes in both shell modes. Reuse the
  compiler OCI ancestry checks and the ordinary Media launcher's disk guard.
- Add fixture and mutation controls for target selection and receipt coverage.
  The actual foreign SDK builds, Media exports and factory replays remain open.

## 2026-11-22 — replay the delivered WebGPU Wasm factories

- After JS staging, strict Linux Media builds run the Asyncify and JSPI factory
  checks against the delivered modules. The replay also runs on shared output
  cache hits. Preserve ordinary receipt-only checks and the explicit
  disabled-flavor path.

## 2026-11-22 — retain live OpenCV cache diagnostics

- Add an OpenCV Media phase to the shared read-only cache log reader. Require the
  outer build command and its final cache drain before allocating evidence.
- Test both Dockerfile RUNs and reject the inner build command, dependency setup
  and a missing drain. The full OpenCV compiler-cache measurement remains open.

## 2026-11-22 — keep the shared Python registration protocol valid under dead-code grading

- Mark the unused positional-only library parameter in the runtime-binding protocol explicitly
  unused. Preserve its argument order, types and positional-only contract; registration behavior
  and owning-binding state remain unchanged.
- The ordinary consumer Vulture gate exposed the defect at its existing 100-confidence bound.
  Retain that bound and the shared-asset equality check; a real-analyser consumer regression
  checks the mirror rather than adding a private copy or quality exception. This proves no
  native loading, compiled consumer package or GPU inference.

## 2026-11-22 — assemble closed direct-wrapper source receipts

- Preserve complete direct-wrapper preflight receipt assembly with exact suite/mutation evidence, canonical runner library exclusions and regular-file discovery, original cleanup identity and fresh absence queries. Never reconstruct driver metadata, re-seal a stopped unit or repeat exclusive cleanup.

## 2026-11-22 — keep native file-status fallback compatible with consumer guards

- Compare the already queried file-status enum when distinguishing optional absence from a broken bundle link. This preserves resolution and native error behavior while exact C++ consumer mirrors retain their conservative no-throw source guard. Re-key the existing broken-link mutation to the new expression; no quality threshold or exclusion changes.

## 2026-11-22 — explicitly reuse externally registered native plugin devices

- Add an append opt-in for a device another library already registered in the owning ORT environment. Preserve module checks, registry-owned path bindings, exact device selection and raw failures; external factories do not enter the owned-registration report. Default append and explicit registration retain their existing behavior.
- Add compiled fake-API controls and mutation recipes for the opt-in, strict defaults, failed enumeration and external ownership. These checks do not authenticate an external factory or prove a native consumer, package or GPU.
- Validate that every new native variant compiles and links before it fails a policy assertion or independent count. Preserve compiler, linker and abnormal-exit refusals and mutation-test the validator itself; separate object compilation makes the fixture compiler cache usable.

## 2026-11-22 — verify packaged image source originals byte for byte

- Add a shared finished-file checker for staged original trees and their original manifest, preserving exact bytes, selected scope and raw verifier failures.
- Keep empty sources forbidden by default; allow explicitly selected empty members and forward that permission through native AppImage extraction only for recorded source patches.
- Share Flatpak's private import/checkout between text and binary checks; the fixture declares its actual defaults and omits unused controls. Share exact member-name validation and drive empty-source CLI cases through one Python fixture. Preserve default ZIP/TAR/DEB/MSI verdicts and native architecture/path checks.
- Add synthetic archive, real DEB, controlled native-extraction and conditional real Flatpak controls. Actual rebuilt images and application packages, complete binary/source licences and GPU inference remain separate requirements.

## 2026-11-22 — transport selected image source originals

- Add a reusable consumer stager for the reviewed GCC and GStreamer original trees, retaining exact notices, source records, working context and patches. Validate selected inputs before fresh output allocation.
- Share bounded file validation and fresh writes with the GStreamer producer; retain its narrow Dockerfile companion mount and required API checks. Copy the two media smoke siblings together without increasing the frozen Dockerfile size.
- Add synthetic transport/refusal and mutation controls. Actual rebuilt images, consumer integration, finished packages and complete native licences and corresponding sources remain open.

## 2026-11-22 — read equivalent systemd cleanup arguments

- Accept joined and separated systemd `ExecStopPost` arguments when assembling a complete-preflight receipt. Require exactly one across all forms; keep the executed argv unchanged and retain every source, mutation, owner, cleanup and engine-query check.
- Add end-to-end synthetic CLI regression controls and parse-valid mutations. Preserve the original successful 753e source run and failed receipt assembly separately; tooling replay does not qualify a new production commit.

## 2026-11-22 — retain complete isolated preflight transcripts

- Save the worker's own stdout and stderr through the existing evidence bind before container cleanup. Keep the attach stream separately; a missing or linked transcript fails even after engine exit zero. Preserve raw command/cleanup statuses and every existing full-source acceptance gate.
- Retain the original f715 command/cleanup zeros, outer extraction failure and incomplete attach log. Its 7,714 mutation cases are byte-verified; missing outer groups/footer and failed later cleanup still prevent full qualification. Add transport/status fixtures and semantic mutations; a new exact-source full run remains required.

## 2026-11-22 — integrate exact-source Windows evidence with develop

- Document the existing Ninja generator prerequisite for compiler-less CMake checks in Windows Git Bash when nmake is unavailable; preserve every assertion and mutation gate.
- Split free-threaded bootstrap and owned-container fixtures into shared companions while retaining every test and the original selected source/fixture lifetime; keep the unchanged file-size gate.
- Preserve both source histories, every mutation ID from both histories and the Windows harness's existing closure while adding upstream PE hardening fixtures. Keep strict exact-commit patch acceptance and both Git fixture environment protections. Add six actual refusal mutations for the incoming PE-hardening gate; synthetic PE tests do not prove real linker output.
- Record the complete local `79e41b6b` NVIDIA producer and separate CUDA repeat: 6,304 primary hits, including 605 NVCC hits, zero misses/cache/compiler errors at that point. Its two original smoke skips have separate exact-image CPU/CUDA/TensorRT/DirectML and negative Pad/MaxPool receipts; they do not qualify another source.
- Preserve CPU raw outcomes `[1,1]`: TVM/IREE exported successfully, but the unchanged 45-GiB guard stopped before Media-Merge at 29.5 GiB. The completed non-admin cleanup freed about 66 GiB, kept all 22 image identities and six compiler caches, and still missed the 100-GiB full-build target.
- Keep GStreamer's measured 102 cache errors and 32 failed compiler requests unclassified. Final-source quality, four whole lanes, physical AMD/ARM64 checks, hosted CI and digest-specific ARM64 acceptance remain open; CON228 stays OPEN/DRAFT. Git integration and unused worktree retirement are separate operations.

## 2026-11-22 — the OpenAI contract cases of owner decisions D7 and D8 (CON288 (a), (d))

- `shared/contracts/openai-stream-lines.json` gains 11 cases for D8: any non-null `error` fails the stream (`false`,
  `""`, `{}` and an object without a message among them, matched by the error's JSON text), and so does a chunk that
  is not an object; a `null` error is none; nothing after `[DONE]` is read; the finish reason keeps its raw value
  (`content_filter`); usage counts prompt and completion alone, beside `total_tokens` and `reasoning_tokens`; a
  whole-number float counts, and a negative count is missing, which leaves the usage null.
- The sibling `shared/contracts/openai-chat-answers.json` holds 10 whole, non-streamed answers under the same rules:
  content and reasoning under either name, a raw finish, usage, error objects, and bodies that are not an object or no
  JSON. `test-openai-stream-lines.sh` checks the shape of both files and now allows a raw finish reason;
  `lib.openai-stream-lines-shape` mutates a count negative instead, as its old `truncated` finish is legal now, and
  `lib.openai-chat-answers-shape` drops an outcome field.
- `docs/language-ai.md` states the D8 rules and lists `context_length_exceeded` among the text-contract failures
  (D7), which `orchestrant-serve` answers with HTTP 400.
- **Consumers:** OxidANT's `endpoint.rs`, OrchestrANT's `answers.py` and OmniAccelerANT's `endpoint_reply.dart`
  replay every stream case, so the new ones fail each at its next pin until its reader follows D8.

## 2026-11-22 — shared immutable native-helper packaging

- Add explicit byte-preserving Linux helper launchers with private library paths on both loader branches, unchanged arguments and raw worker exit statuses. Refuse legacy RPATH, linked or escaping inputs, existing payloads and mismatched launcher policies.
- CMake accepts installed-relative `IMMUTABLE_HELPERS`, protects their native payloads during ELF closure, checks their hashes after closure and composes helper and ORT protection in one AppImage patcher. Literal paths and unique basenames prevent ambiguous staging.
- Real ELF, relocation, TGZ and DEB fixtures exercise the shared transport. Finished consumer packages, actual AppRun, hardware inference and complete licence closure retain their separate proof requirements.

## 2026-11-21 — preserve selected GStreamer source notices before cleanup

- Retain distinct original monorepo and Rust-plugin notices, source commits, tracked patches and the GTK4 package's own version under the GStreamer prefix.
- Require reviewed release/commit/hash bindings and unchanged original Git bytes; missing, linked or reused paths and native/cross staging failures abort before cleanup.
- Add real-Git synthetic byte/refusal and conditional-call controls. Actual rebuilt images, finished packages and complete native/transitive licence and corresponding-source closure remain required.

## 2026-11-21 — preserve original GCC runtime notices before source cleanup

- Require the original GPL and runtime-exception texts to match the same build's source archive, then retain both under the installed GCC prefix with the archive SHA512 and canonical source URL.
- Preserve raw staging failures before cleanup, including conditional callers; reject missing, empty, rewritten or linked inputs and linked output paths.
- Add synthetic transport and refusal controls. Actual rebuilt images, consumer package staging and the complete native licence closure remain required.

## 2026-11-21 — retain repository origins in independent source copies

- Preserve locally configured origin URLs, their order and literal values when copying committed, recursive or staged sources from local objects. Workflow checks retain the original repository identity instead of the local source folder name.
- Add real local-Git controls for recursive/working copies, absent origins, multiple values and fatal configuration failures. This metadata does not authenticate sources or prove workflow/build acceptance.

## 2026-11-21 — admit default amd64 WebGPU Media from its SDK

- Add a dedicated owned launcher using the canonical default Media command and existing native SDK/OCI qualifier, exact source proof, compiler ancestry and shared bounded admission.
- Retain both required Wasm modes, explicit accelerator flags and a 300 GiB durable-storage minimum, including stricter caller reserves. Bind SDK/source/parent and launcher bytes; reject optimized Python before shared parent assertions.
- Add synthetic positive/refusal and mutation controls. Other foreign/NVIDIA profiles, actual Media builds, factory replay and FINAL acceptance remain open.

## 2026-11-21 — isolate cache diagnostic defaults and derive gate counts

- Keep the compiler-cache report fixture's automatic address independent of inherited socket/port settings, and prove an explicit caller socket still appears in the report. The production capture environment is unchanged; a new mutation must break the isolated default case.
- Refresh quoted manifest and dead-function figures with the existing measured updater; stale documentation cannot supply a green baseline for its mutation controls.

## 2026-11-21 — retire closed copied package staging

- Add a preview/apply worker restricted to a closed producer's three copied package trees. Bind fresh unit/container/mount observations, exact staging identity and snapshots, and all three retained archive hashes; preserve sources, targets, home caches and receipts. Temporary fixtures and require-removal mutations cover refusals without asserting host authenticity or archive validity.

## 2026-11-21 — exact binary checks for finished Linux packages

- Extend the shared streaming binary verifier to extracted directories, TAR and DEB payloads. Retain exact member names, duplicate/case/alias refusals, regular-file requirements and complete hashes; one conventional TAR root prefix is accepted without accepting duplicate aliases. Share the checked dpkg stream with the text verifier and preserve failed native transport status.
- Add a native AppImage binary entry point using the same architecture, selected-path, extraction and cleanup helper as licence checks. Synthetic fixtures cover large payloads, final-byte changes, symlinks, duplicates, malformed paths and raw extractor failures; byte equality alone does not establish provenance, executable mode, loader behavior or complete licence coverage.
- Keep extraction state initialization in the shared helper, removing redundant entry-point declarations reported by the complete ShellCheck warning gate; no warning budget is raised.

## 2026-11-21 — recognize quiet task-absent Stevedore containers

- Accept nerdctl's complete typed empty process state through the shared container parser; keep raw fields, stopped/disposable selection and all image/cache protection rules.
- Refuse native stderr in the canonical per-removal query as well as delegated inventory, since a failed task lookup can otherwise resemble task absence. Add regression and mutation controls; installation and real host acceptance remain separate.

## 2026-11-21 — the PE twin of the ELF hardening gate (CON294)

- `Assert-PeHardening` (`windows/scripts/modules/WindowsPeHardening.Common.psm1`) reads each PE's DllCharacteristics
  and throws naming every file without DYNAMIC_BASE, NX_COMPAT, HIGH_ENTROPY_VA (PE32+ only) or GUARD_CF, the bit
  BeschleunigerBallett's binaries lacked before CON290; `-NoCfg` waives CFG by leaf name for a third-party DLL. Its own
  module, as `WindowsTargetArch.Common.psm1` sits near the 800-line limit. `New-OrtTestPe` takes
  `-DllCharacteristics`, and `PeHardening.Tests.ps1` holds the check on synthetic PEs.

## 2026-11-21 — Linux release hardening for every C++ repo, and its ELF gate (CON294)

- `Hardening.cmake` turns on PIE and links with `-z relro -z now` for GCC and Clang on Linux; BeschleunigerBallett
  had linked with neither ("Hardening Linker Flags:" was empty), while AccelerANTgine set them itself. Its global mode
  joins each flag list with spaces: the semicolons of a list had gone into `CMAKE_CXX_FLAGS` and
  `CMAKE_EXE_LINKER_FLAGS`, where they end the command line.
- `06-packaging/verify-elf-hardening.sh` checks shipped ELFs for PIE, `GNU_RELRO`, BIND_NOW, the stack protector
  and `_FORTIFY_SOURCE`, from AccelerANTgine's package gate made generic. `test-cmake-hardening-linux.sh`,
  `test-verify-elf-hardening.sh` (compiled fixtures, one per missing property) and ten recipes hold both.

## 2026-11-21 — an exact skip list for staged gtest entries (CON292)

- A `tests.json` gtest entry of `Invoke-StagedTests.ps1` may carry `allowed_skips` (owner decision D2): a skip not on
  the list, and a listed test that passed, failed or did not run, each count as a failure and are named, so the list
  stays exact. An empty list refuses every skip; the field on a cargo, pytest or exitcode entry is refused before the
  binary runs. Two cases in `StagedTests.Tests.ps1`; AccelerANTgine (seven tests) and BeschleunigerBallett (none) opt
  in next.

## 2026-11-21 — the filesystem recipe leaves current_path(ec); a debugger probe for windows-11-arm

- The exception-free filesystem recipe in `code-quality-tooling.md` read `current_path(ec)`, the non-throwing getter,
  as a throwing one-argument call: BeschleunigerBallett's `Src/` showed five such false matches. It now catches the
  one-argument throwing overloads, the iterator declaration and a bare `current_path()`, and says that a
  two-argument throwing call is not caught. AccelerANTgine's and BeschleunigerBallett's rows follow it.
- `windows-arm-debugger-probe.yml` (by hand) reports which debugger windows-11-arm offers for a fail-fast's stack:
  `cdb` under the Windows Kits, winget's WinDbg, and the WER settings that keep `LocalDumps` empty there.
  OxidANT's arm64 abort (0xC0000409) needs one.

## 2026-11-21 — a failed gate names itself on GitHub (CON293); the filesystem pattern recipe (CON295)

- `gates.sh` writes `::error title=<batch>: <gate>::<gate> failed (exit N)` for each failed gate, with `:` and `,`
  escaped in the title, and a row into `$GITHUB_STEP_SUMMARY` where that is writable. A host step has
  `GITHUB_ACTIONS=true`; `run-in-linux-container` passes `GATES_GITHUB_ANNOTATIONS=1` into its container, since
  `GITHUB_ACTIONS` would also change the tools' own behaviour there. `test-gates-annotations.sh` and two recipes
  hold it; `shared-script-libraries.md` describes the named-parts lane pattern (owner decision D7).
- `code-quality-tooling.md` § Pattern limits gains the recipe for exception-free `std::filesystem` calls that
  AccelerANTgine binds (457b753): it matched exactly that tree's three throwing sites.

## 2026-11-21 — Windows images get the CFG bit (CON290); ctest fails on a logged critical (CON291)

- `cmake/Hardening.cmake` linked `/NXCOMPAT` alone and passed `/DYNAMICBASE` and `/guard:cf` only to the compiler,
  whose `/guard:cf` instruments but cannot set the image's CFG bit: BeschleunigerBallett's Windows binaries shipped
  without it (none of the 13 lld-link lines of job 136406090876). Every MSVC link now gets `/NXCOMPAT /DYNAMICBASE
  /guard:cf`, `/CETCOMPAT` still off ARM64; `test-cmake-windows-arch.sh` and a recipe hold it.
- `ctest-run.sh --fail-on-log-pattern REGEX` (env `CTEST_FAIL_ON_LOG_PATTERN`) fails a run in which a test's output
  has a matching line, naming each such test, and keeps ctest's own failure status. It reads this run's
  `Testing/Temporary/LastTest*.log`, not the JUnit report, which cuts a passed test's output to 1 KiB, and only the
  output section, as a test's `Command:` line holds its own echo text. A real ctest's log is the fixture; a real-ctest
  case and three recipes cover the gate.

## 2026-11-21 — CON99 measured; two corrections; the oxidation and C++ decisions recorded

- CON99: three probe runs pulled the published gzip image in 387, 515 and 235 s and the zstd copy in 290, 227 and
  294 s on fresh runners (median -25 %, a quarter of the spread). The probe's comment and CON99 claimed both legs
  print the same image id; Docker's containerd store names an image by its manifest digest, so they differ, and the
  copy's source digest ties them. The owner chose zstd from the next chain: `runtime_push_tag` now converts a
  runtime tag's gzip layers with `nerdctl image convert --zstd --oci` before the push (`CROSS_LAYER_COMPRESSION`,
  default `zstd`, the cross stages' knob), and a failed conversion pushes nothing; `test-runtime-push.sh` covers both
  with two mutation recipes.
- Correction to 2026-11-20's staged-runner entry: WER does not log OxidANT's arm64 fail-fast abort late, it logs none:
  run 44804439631 waited the full 15 s and found no event 1000, while an access violation is named at once. The wait
  stays for a record written late; `windows-cross-builds.md` and the script's comments now say what is known.
- The owner decided the oxidation review (D1 to D17) and the comparison with BeschleunigerBallett's C++ setup (D1 to
  D12), all as recommended. New: CON288 (the contract cases, ModelANT's among them) and CON289 (one ORT-profile
  counter) here, CON290 to CON296 for the shared C++ gates (the CFG bit, `--fail-on-log-pattern`, an exact Windows
  skip list, gate annotations, Linux release hardening, analyzers and warnings, a bridge import helper); the consumer
  steps went into OxidANT's, AccelerANTgine's, OmniAccelerANT's and OrchestrANT's BACKLOGs.

## 2026-11-21 — required native cache setup propagates failures explicitly

- Retain the required environment owner's raw status before resolving the native fixture compiler; validate its two exports explicitly. The hosted launcher-policy suite correctly rejected the new unguarded call after the original Rust/Dart suite passed again.
- Add an environment-failure control that requires no cache/compiler command to run. Keep the existing cache retry, raw compiler failure, clock and real Rust/Dart checks.
- Canonicalize the launcher-policy scan root before excluding tests. Guarded/bare fixtures through `tests/..` and a missing-root refusal prevent the production scan from passing with every path accidentally filtered out; keep the original exclusions and explicit caller failure policies. Isolate the fake subshell-loss control from inherited real socket/port values, with an explicit inherited-setting regression.

## 2026-11-21 — native fixture compiles use the guarded compiler cache

- Resolve the shared C/C++ fixture launcher through the canonical cache owner after publishing its parent-shell environment. Bare sccache bypassed infrastructure-error recovery and made the hosted Rust/Dart suite fail on temporary-file errors.
- Retain optimized/fatal-warning C compilation, ASAN C++ flags, raw import/resolver/compiler failures and command/cache statistics. Real compiler errors remain fatal; the canonical launcher owns cache retries and direct fallback.
- Add fake cache-infrastructure controls for both real compiler paths and mutation guards for imports, exports, parent environment, resolver and status propagation. Real clock, Rust/Dart, hosted CI and finished consumer checks retain their separate scope.

## 2026-11-20 — preserve Stevedore image names and hidden task identity

- Preserve raw nerdctl JSON names and inspect each distinct manifest to bind
  configuration identities, including digest-qualified aliases. Keep empty
  successful output logged; refuse native diagnostics and incomplete identities.
- Resolve the hidden SYSTEM worker by exact task path and GUID. Require Ready
  state for completion and share queued/running/unknown refusal for overlap and
  revocation. Keep original raw failures, regression controls and mutations;
  corrected protected setup and real normal-user acceptance remain required.

## 2026-11-20 — complete isolated preflight's free-threading prerequisites

- Install managed free-threaded CPython from the existing source pin, keep its
  path through the clean worker environment and refuse wrong versions, enabled
  GILs or missing headers before any gate. Preserve the real extension/GIL test;
  fixture controls and mutations cover provisioning, forwarding and raw refusals.

## 2026-11-20 — isolate consumer-hook fixture ancestry

- Bound Git discovery above empty-directory cases, using Git's native root
  spelling and an owned parent repository even when TMPDIR is inside a checkout.
  Retain all hook assertions and prove the isolation with a ceiling-removal mutation.
  Use the same native spelling for the image-runner configuration diagnostic.

## 2026-11-20 — stabilize QNN query receipt fixtures

- Order the fixture's captured `find` output under the C locale while retaining
  its original arguments, raw status and injected failures. Keep all 120 frozen
  receipts byte-identical. A reverse-enumeration control and valid sort-removal
  mutation cover the rootless overlay discrepancy; real SDK/EP acceptance is separate.

## 2026-11-20 — version bounded Stevedore delegation

- Add host-specific one-time SYSTEM task setup, ordinary-user preview/Apply/status,
  protected payload/runtime hashes, read/execute-only delegation and revocation
  with archived logs. No timer or automatic service restart is installed.
- Retire only allowed completed media branches with a merged image and no
  retained container reference, plus explicitly disposable stopped containers.
  Canonical cleanup rechecks exact IDs and idle state; no force or volume removal.
  Preserve all other tags and compiler mounts, keep the 100-GiB target, and report
  target attainment separately from worker/scheduler success. Document setup,
  updates, scope and required independent acceptance on another host.
- Keep the exclusive maintenance lock in the host module so the shared module
  copied into build images remains byte-identical to the preceding source.
- Split reclaim options, runtime readiness, manifest policy, task definitions and
  fresh completion reads to meet the strict PowerShell complexity gate. Retain
  every refusal and raw status; test stale/foreign receipts and scheduler mismatch.
- Document private public-registry client configuration for rootless preflight;
  credential-helper failures cannot be ignored just because an image is public.

## 2026-11-20 — the chain names an absent asset mirror; stale GPU texts fixed (CON153, CON256 h, CON260)

- `append_asset_mirror_secret` prints `[INFO] asset mirror: none (<file> is missing)` once per chain: a missing env file
  was silent and hid an absent mirror for two rounds (CON153 closed). `test-asset-mirror.sh` holds the once-only line.
- CON256 (h): the accelerator page names `/usr/local/lib/onnxruntime-gpu` instead of the undefined `${ORT_GPU_DIR}` and
  the runtime gate's real plugin-EP checks instead of a provider list; the consumer contract sends only NVIDIA consumers
  to `onnxruntime-gpu/lib`; `AGENTS.md` says which gate fails which in-tree provider.
- CON260: the FFmpeg OpenVINO probe drops its stale `2026.2.1` literal and takes the passed pin.
- `test-deepstream.sh` and `test-gpu-variant.sh` pin the amd64 target and build host their fixtures model; on an arm64
  host they failed unmutated (8 assertions), which turned the commit hook's mutation sample vacuous there.

## 2026-11-20 — CON237 closed: every binding replays the shared text cases

- `fixture.json`'s `cases` are replayed by AccelerANTgine 7f8cb17 (C++ and Python), OxidANT 9e0f589 and OrchestrANT
  585f40c, which now names a schema object llguidance cannot compile `generation_failed` as C++ and Rust do. The stream
  lines reach Dart too: OmniAccelerANT e6b1898's `endpoint_reply.dart` replays them and fails on an `error:` line.

## 2026-11-20 — the test model's `fixture.json` lists its cases (CON237 item 4)

- `tiny-genai-model.py` writes `cases`: seven requests with their answer or their error kind (`invalid_options`,
  `generation_failed`), measured on the image's GenAI: greedy to the budget (`defg`, `length`), the schema case
  (`7`, `stop`), a schema that is an array or a number, an object the grammar compiler refuses, no messages and no
  budget. Owner decision 2026-11-20: all three bindings replay it.

## 2026-11-20 — preserve separate Cargo release metadata for native helpers

- Add paired optional JSON outputs to the shared Rust release driver, retaining its full-workspace build and explicit CLI build. Each file records one complete unfiltered Cargo call, suitable for the existing strict native-helper selector; no extra release builds or combined-message exception are introduced.
- Validate distinct regular output paths and invalidate both before the shared wrapper runs. Stub controls cover argument boundaries, stale streams, path aliases, nonregular outputs and raw wrapper/build failures; actual module/helper staging and finished consumer packages remain separate evidence.
- Keep Cargo at its original source-level call sites: the added alias regression rejects the unpublished function-based prototype, and controls cover both wrapper-selected aliases and an alias changed between the two phases.

## 2026-11-20 — isolated worker clock failures remain errors under optimization

- Share the native supervisor's monotonic-clock error boundary before launch and during its wait loop. Preserve nonzero errno and report `EIO` when a failing clock leaves errno zero, avoiding an unset elapsed value that GCC 16.2 rejects under `-O3 -Werror`.
- Compile shared native fixture objects with optimization and fatal warnings. Add real child controls for initial/elapsed clock failures, exact error preservation and kill/reap behavior; retain the existing timeout, Rust and Dart ownership tests. These source controls do not establish finished consumer packages or GPU acceptance.
- Normal commit hooks also exposed a missing logging-bootstrap import in the recently added host-red helper. Add its canonical import and a removal mutation; keep the existing unmutated library controls fatal and retain the original rejected commit attempt.

## 2026-11-20 — shared hook diagnostics load the canonical logger

- Import `log-bootstrap.sh` from `hook-host-red.sh` so standalone library checks see the real logging API. The missing import made the hosted preflight fail three library assertions and invalidated twelve mutation baselines in run 44819008926.
- Add a removal mutation against the existing library suite; retain failed-positive-control refusals and normal hook scope. Local source checks remain separate from the subsequent hosted CI result.

## 2026-11-20 — a probe for zstd layers (CON99); CON283 names OxidANT's Pester suites

- `zstd-pull-probe.yml` (dispatch only, owner OK for a scratch package) recompresses `:latest`'s amd64 image to zstd
  in `ghcr.io/kataglyphis/antfrastructure-zstd-probe`, times a serial `docker pull` of the published gzip image and
  of the copy on two fresh runners through `prepare-linux-ci-host`'s `pull-seconds`, and deletes the package with
  `GHCR_TOKEN` whatever the legs did. The copy fails unless its layers are `tar+zstd`. Its first run (44812697921)
  read the tag's multi-arch index as the amd64 image and stopped before the pulls; the copy now takes the amd64
  manifest out of the index, and the cleanup's delete answered 204.
- CON283: OxidANT's Pester suites speak 3.4 too; AccelerANTgine, OmniAccelerANT and OxidANT each record the migration
  as blocked on the chain that brings Pester 6.2.0.

## 2026-11-20 — the staged test runner waits for WER's record of a fail-fast abort

- `Invoke-StagedTests.ps1` looked for Windows Error Reporting's event 1000 once, right after a binary died. That
  works for an access violation (run 44739816593 named `d3d10warp.dll`), but WER logs a fail-fast abort
  (`0xC0000409`) only after the process has exited, so OxidANT's two arm64 aborts in the traced renderer tests (runs
  44759227422 and 44782412041) named no module. A crash now looks again each second for up to
  `-CrashEventWaitSeconds` (default 15); a green run never waits. `StagedTests.Tests.ps1` covers a record that turns up
  on the second look and one that never does.

## 2026-11-20 — CON287 (slangc), CON283 notes CON273, a stale lint-tools recipe re-pointed

- New BACKLOG CON287: the image's slangc (Vulkan SDK, Slang 2026.17) cannot emit WGSL binding arrays; OxidANT's
  bindless textures need 2026.22 through a separate pin. CON283 records that CON273 put Pester 6.2.0 into the image
  source on 2026-11-15, so only the chain is left.
- `lint-tools.contract-wants-no-hadolint-on-riscv64` follows CON222's riscv64 line, which stopped the hub push as
  stale, and `lint-tools.contract-wants-no-gitleaks-on-riscv64` holds gitleaks off riscv64 the same way.

## 2026-11-20 — Flutter 3.50.1 in source; CON150's cause named

- `FLUTTER_VERSION` 3.47.9 to 3.50.1 (owner OK; `bump_versions.py --write --only FLUTTER_VERSION`, with
  `FLUTTER_SDK_SHA256` and `FLUTTER_COMMIT` from `releases_linux.json`; `sync_versions.py --write` and the curated
  SBOM follow). 3.50.1 fixes multi-threaded skwasm (flutter/flutter#196127), the source of CON150's worker
  `TypeError` on jonasheinle.de, which jotrockenmitlocken 80f5716 works around with `forceSingleThreadedSkwasm`
  until the image carries 3.50.1. Images change with the next chain.
- The pre-commit hook proves a sample in the image when every failing recipe's test is red before any mutation on
  this host (`baseline test already fails unmutated`), as it already does for a missing pwsh: three hub tests trip
  over Debian 13's bash 5.2.37 (`pop_var_context: head of shell_variables not a function context`) and pass under the
  image's bash 5.3.9, so they said nothing about a mutation here. A real survivor beside them still stops the commit.
  The pre-push hook does the same (it rejected the push of these commits for exactly those four tests); both read
  `linux/scripts/lib/hook-host-red.sh`, and `test-prepush-hook.sh` covers the push side.

## 2026-11-20 — gitleaks in the image for an offline secret scan (CON222, in source)

- `install-lint-tools.sh` installs gitleaks at `GITLEAKS_VERSION` on amd64 and arm64 beside shellcheck and hadolint,
  SHA-verified, and fails unless it reports the pin and finds a GitHub-shaped token planted at run time (owner decision:
  offline consumer linting belongs to the image contract). The smoke's `FACT lint-tools` and the `lint-tools` contract
  row carry it; riscv64, with no upstream binary, ships none. A real arm64 run reported 8.30.1 and found the token.

## 2026-11-20 — retain the mutation companion in consumer hook fixtures

- Copy the mutation workspace module with the real runner into isolated consumer-hook fixtures. Clean pushes and stale-recipe refusals continue through the actual hook pair; a missing module cannot replace the intended verdict.
- Clear inherited per-command Git configuration before creating fixture repositories, including runs started by the real hook. Regression mutations remove the companion or either configuration guard; local Git remotes and linter doubles do not qualify downloaded linters or public pushes.

## 2026-11-20 — deduplicate reviewed immutable OCI archives

- Add a default preview and digest-bound apply helper for explicitly selected immutable OCI blobs. Require matching content, ownership, modes and timestamps; exclude identity-bound receipts, parent directories and outside hardlinks.
- Recheck candidate inputs, authorization, receipt protections and idle engines before atomic per-path replacement. Retain partial-operation journals and verify original paths and receipt bytes before reporting success. This is neither receipt authentication nor a lock against concurrent writers.
- Scan complete quoted tokens once to bound large escaped source payloads. Detect identity-bearing JSON keys without mistaking unrelated strings in source manifests for identity records; retain their byte fingerprints and refusal of malformed identity receipts.
- Reuse the qualified native OCI hashing and identity helpers and the additive full-ID host-command query. Container fixture and mutation checks cover refusal paths without touching real archives.

## 2026-11-20 — restore digest-bound consumer source archives

- Restore a parent snapshot from a local base bundle, staged binary patch, index, file/mode manifest and exact original shallow metadata. Check caller-selected archive digests, restored bytes/index and independent Git objects before writing a receipt.
- Restore original shallow boundaries before checkout; never invent boundaries or claim complete history. Preserve recursive dependencies separately. The archive format and temporary materialization do not establish source authenticity, builds or hardware acceptance.
- Extend the existing source-preservation suite with real archive round trips, shallow history, changed inputs, exact index/working bytes, required object checks and refused outputs.

## 2026-11-20 — preserve private mutation worker paths

- Add opt-in `verify_mutations.py --workspace-root` for stable worker paths in fresh container-private roots. Keep source copies, baseline controls, isolated workers and existing parallelism/disk caps.
- Refuse existing paths, source overlap, symlinked parents and in-place combinations. Require root identity and successful cleanup; filesystem and child-process controls do not establish compiler hits, native Windows behavior or build acceptance.

## 2026-11-20 — consolidate the Linux proof work with current develop

- Preserve both explicit ORT census loader-path interfaces and their exemption arguments. Keep the platform grouping in the shared ISA module so the runtime smoke stays within its existing size limit.
- Preserve both histories and their mutation recipes; rebase archived changelog links and keep all original entries.

## 2026-11-20 — the contract follows `ort` 2.0.0-rc.15 (CON95 step 2)

- OxidANT f76b7f9 pins `ort` 2.0.0-rc.15. The consumer contract's Rust registration names the one `Environment` a
  consumer builds with `ort::init_from(dylib)?.build()?`, keeps alive (rc.15 holds only a weak reference) and passes
  to every `Session::builder`; the `ort-sys` build-script rules it quotes are re-read from rc.15 and unchanged.

## 2026-11-20 — CON148 closed: jotrockenmitlocken checks both dev domains live

- jotrockenmitlocken a80c562 runs `check-live-site.py` after each develop upload (the WASM domain before the CanvasKit
  build replaces `build/web`, then the dev domain), with the URLs from the owner's new `DEV_WASM_SITE_URL` and
  `DEV_SITE_URL` secrets; run 44716391170 passed both checks.

## 2026-11-19 — keep media module reads independent of cached directory views

- Extend the existing narrow per-file delivery to the five media-core RUNs and TVM, preserving the same seven shared modules plus TVM's private leaf. The current NVIDIA CUDA repeat reproduced an unreadable cached view before ONNX compilation; isolated direct mounts read, hash and import those seven bytes correctly.
- Share the structural closure assertion across all eight media RUNs and mutation-test missing modules, cached-directory regressions and scan coverage. Keep all copied source views, product parents, compiler caches and stage gates.
- Preserve the successful `2c40a98d` NVIDIA producer and physical CUDA/TensorRT/DirectML evidence as exact-source results; its failed diagnostic repeat proves no CUDA cache hits. The successor still requires full qualification and current-source acceptance. CON228 remains OPEN/DRAFT.

## 2026-11-19 — deliver LiteRT modules through direct file mounts

- Preserve the same seven-module closure in both LiteRT build RUNs while avoiding a cached module view that the actual NVIDIA toolchain could list but not read. Other source views and compiler caches remain intact.
- Add portable closure checks and mutation proofs for both RUNs and every module. Actual engine controls prove reads and imports, including an inherited RUN; full new-source quality and four-lane acceptance remain required.

## 2026-11-19 — preserve IREE dispatched AVX512 under the Windows ISA floor

- Give IREE's AVX512-base clang-cl branch explicit feature flags: a forwarded global `-march=x86-64-v3` overrides `/arch:AVX512`. GNU/MSVC options and the global baseline stay intact.
- Apply before native and cross-host configuration, reject unknown source layouts and test idempotence, scope and failure paths. Compiler controls reproduce the conflict; full new-source quality and all lane/device/CI acceptance remain required.

## 2026-11-19 — retain GenAI extensions when the primary source is unavailable

- Fetch GenAI's exact upstream extensions commit before CMake, retaining primary retries, recursive checkout and fatal commit checks through the shared clone implementation.
- Route FetchContent to that verified tree; metadata and disposable Git regressions cover refusal paths. Full final-source quality, producer and device acceptance remain required.

## 2026-11-19 — `ctest-run.sh --fail-on-skipped REGEX`: a skip is not a pass (BeschleunigerBallett X2)

- BeschleunigerBallett's llvmpipe lane counted its hardware ray-tracing `GTEST_SKIP`s as passes. After ctest,
  `ctest-run.sh` now reads ctest's JUnit report and fails the run on each test matching REGEX that was skipped,
  printing its name and ctest's reason; ctest's own failing status wins. Disabled tests never count. The report is
  the caller's `--output-junit` or a temporary one, and a missing one fails; `CTEST_FAIL_ON_SKIPPED` sets the pattern
  from the environment. The suite reads a report ctest 4.4.3 wrote and runs the host's ctest too. See
  [`ctest-run.sh`](docs/shared-script-libraries.md#ctest-runsh--run-a-cmake-projects-test-suite-in-a-container).

## 2026-11-19 — the Cargo license stager gates the crate graph it stages (BeschleunigerBallett X4)

- Only a comment in a manifest kept wgpu out of BeschleunigerBallett's C++ bridge. `stage-cargo-licenses.py` gains
  `--forbid-package PATTERN`, a repeatable case-sensitive glob over the selected graph's names that fails with each
  match's shortest dependency path, and `--max-runtime-packages N`, which counts live `cargo tree --edges normal` and
  fails above N with the count. Both run before staging and stay off by default. On 2026-11-19 OxidANT's
  `kataglyphis_cxx_bridge` staged 129 to 130 packages and held 55 in its normal tree on all three of its targets. See
  [`third-party-licenses.md`](docs/third-party-licenses.md#checking-delivered-package-licences).

## 2026-11-19 — one file of OpenAI stream lines for every binding (CON237 item 3)

- Rust and Python read stream lines differently: a chunk that is no JSON failed Rust's stream and was skipped by
  Python, and an `error:` line failed Python's and was ignored by Rust. `shared/contracts/openai-stream-lines.json`
  holds eleven cases with their events or error; owner decision 2026-11-19: both fail the stream.
  `test-openai-stream-lines.sh` holds its shape.
- OxidANT 2afd994 reads an `error:` line as the server's error and OrchestrANT 985c0d6 fails a chunk that is no JSON;
  both replay all eleven cases.

## 2026-11-19 — Home Assistant keeps the cat cams' model time (CON253, in source)

- `configuration.yaml` reads each cam's `/healthz` `stats` as Modellzeit, Bildrate and CPU sensors with
  `state_class: measurement`; `packages/catcam_performance.yaml` adds each cam's median model time over a day and a
  week and `catcam_model_time_rise`, which notifies when the day's median stays about 25 % above the week's for an
  hour; the 21:00 summary names each cam's day median. `check_config` of `home-assistant:stable` passes. The live
  instance takes it when its owner deploys it.

## 2026-11-19 — the three detectors' golden tests read the same pixels (CON234)

- ModelANT bd4094a carries `contracts/fixtures/two_cats.png`, the lossless decode of `two_cats.jpg`, its digest in
  `fixtures/NOTICE`. OxidANT (d518ad4), AccelerANTgine (30ba9a8) and OrchestrANT (d926992) read it at that pin.
  AccelerANTgine's `jpegdec` and `videoconvert` had given the second cat 0.721 where OpenCV gave 0.564; on the PNG
  both give 0.564, and its recording is redone. Fleet-health's contract rows read 0 on 2026-11-19. CON234 is done.

## 2026-11-19 — CON218 is done: the perf baselines record the shipped text default

- OxidANT, AccelerANTgine and OrchestrANT build their perf model with `genai-model-threads.py --threads text`, the
  owner's text rule of 2026-11-17, so a baseline quotes the default the apps ship. OxidANT's Raspberry Pi 5 baseline
  (e893433) measured 115 tok/s and a 171 ms first token with it. `fleet-health.md` now says that a lane run through
  `on-request.yml` counts its debt from its last direct run.

## 2026-11-19 — the text contract's schema case is typed once, and the page names each binding's backends (CON237 items 1, 2)

- `tiny-genai-model.py` writes `schema_case` into `fixture.json`: the schema `{"enum": [7]}` and its answer, which the
  successor rule never predicts, so only a live guidance mask yields it. `genai-guidance-smoke.py` reads it from
  there in place of its own copy; it printed `genai-guidance-schema-ok 7` in `:latest` on 2026-11-19.
- `language-ai.md`: `:winamd64` ships llguidance (its smoke gate runs the schema case), LAI-H2 is done, and a table
  names each binding's backends; AccelerANTgine's C++ and C have no endpoint client.
- `verify_mutations.py` without `--delegate-chrome` names a selected recipe whose test starts `pwsh` on a host
  without it (`FAIL: pwsh is not on PATH, so …`) instead of running it into exit 127, a vacuous bite. The commit hook
  reruns its sample in the image on that line (CON279), but now proves the rest on the host (`--delegate-chrome`)
  and sends only the named pwsh tests to the image: a host-only test, such as the process-tree kill of
  `test-mutation-gate.sh`, fails in the container for the container's reasons.

## 2026-11-19 — what CON269 left: the `--index` refusal's recipe and two commits through the hook pair

- `lint-gates.index-needs-staged` proves that `run-lint-gates.sh` refuses `--index` without `--staged`. Its mutant ran
  the downloaded linters inside `test-lint-gates.sh`; `test-consumer-hooks.sh` holds the case now, over its hub copy's
  stub linters, so the mutant ends in seconds. The same suite commits through the hook pair: a staged CRLF script
  stops the commit, and an unstaged deletion beside a clean commit does not. CON269 is done.

## 2026-11-19 — fleet-health shows lane debt, reruns and contract drift (CON247 items 1 to 3)

- `lane.<workflow>.commits_since_green`: develop commits after the head of each workflow's newest green develop run,
  so debt from a lane that runs on request shows. `ci.<workflow>.rerun_rate`: the share of the last 20 runs that
  needed a second attempt, without the reruns `retry-disk-refusal.yml` starts on purpose.
- `shared_facts.contract_inference_v1` and `shared_facts.contract_text_generation_v1`: ModelANT's two contracts as
  OxidANT, AccelerANTgine and OrchestrANT see them (lock row, tracked copy or gitlink blob), distinct digests minus
  one. All three agreed on 2026-11-19.
- Items 4 to 6: `sibling_pin.<repo>.lag_commits` for OmniAccelerANT's OxidANT and AccelerANTgine gitlinks;
  `bench_history.<artifact>.days_since_sample`, `stale` above 14 days; and `image_lag.lanes_without_run`, the lanes
  whose newest develop run is older than the image tag they pull, from the package versions (`fleet-health.yml`
  gains `packages: read`). CON247 is done.
- Found by the first record with these rows (run 44558849413): in OxidANT, AccelerANTgine and OrchestrANT the newest
  green run's head comes from before a history rewrite, so `compare` answered 404 and took every `ci.*` row of the
  repo with it. The refusal stays in that lane's debt row now, not collected, and the other rows stand.

## 2026-11-19 — what CON248 and CON249 had left: a real auto-commit suite and uv's floor

- My BACKLOG removals of CON248 and CON249 had left their last paragraphs behind, and those named two parts not yet
  built. `windows/scripts/tests/AgenticLoop.Commit.Tests.ps1` runs `Invoke-GitAutoCommit` against a real repository:
  a 1 MB binary, a small binary and a 501 KiB file stay out and are logged, and a commit a hook refuses returns
  `$false`, each with a fault control. `consumer_pins.py` reads `[tool.uv] required-version`: a lower bound at or
  below `UV_VERSION`; an exact pin or a higher floor fails. OrchestrANT and AccelerANTgine (`>=0.11.3`) pass.

## 2026-11-19 — a consumer documents its local test step through `run-in-ci-image.sh` (CON242)

- OrchestrANT's AGENTS.md names `run-in-ci-image.sh . --volume orchestrant-uv-cache:/root/.cache/uv -- bash
  scripts/linux/ci_tests.sh` (a0cff92) in place of a commented `nerdctl run`. It ran once on 2026-11-19 in the same
  image and volume, through the Raspberry Pi's capped runner: 3410 passed, 37 skipped, 579 s.

## 2026-11-19 — a read-only doctor names what is stale in a dev checkout (CON249)

- A month-old local image, a uv older than the lock format and a tree about 100 commits behind each cost an hour of
  wrong debugging, and nothing said so. `linux/scripts/dev-doctor.sh <repo-root>` prints one line each for origin's
  develop (by `git ls-remote`, nothing fetched), the submodules, `core.hooksPath`, the local CI image's age and uv
  against `versions.env`, and exits 1 on any. On the Raspberry Pi dev host on 2026-11-19 it named a 10-day-old
  image and uv 0.11.3 against the pin 0.13.7. See [`dev-doctor.sh`](docs/shared-script-libraries.md#dev-doctorsh--what-is-stale-in-a-dev-checkout).

## 2026-11-19 — `cargo_test.sh` records every test as JUnit (CON250 item 2)

- `cargo_test.sh` ran `cargo test` and wrote no result file, so only OxidANT, through its own converter, recorded test
  counts and failures. Its `cargo-test-junit.py` moved to `02-toolchain/rust/`, and `cargo_test.sh` writes
  `logs/test-results/cargo-test.txt` and `cargo-test.xml` for every Rust consumer (`CARGO_TEST_RESULTS_DIR`, empty
  writes neither). The status is cargo's; a log with no test binary in it fails. Stable libtest prints no per-test
  time, so each binary keeps only its total.
- OxidANT calls it since d1bcd2c and deleted its own converter, so CON250 is done.

## 2026-11-19 — a hung C++ test ends named (CON250 item 1)

- `ctest-run.sh` set no per-test limit, so a hung test ended at the lane's 60 to 150 minutes without a name. It passes
  `--timeout 1500` (CTest's own default) unless the caller sets one: `--timeout`, `CTEST_TIMEOUT`,
  `CTEST_RUN_DEFAULT_TIMEOUT` or a `--timeout` after `--`; `0` sets none.

## 2026-11-19 — the agentic loop reads git's exit code and stages by rule (CON248)

- `invoke_git_auto_commit` and `Invoke-GitAutoCommit` ran `git add -A` and `git commit` and read neither exit code,
  so a refused commit was silent and a core file or test output would have gone in. Both stage tracked changes
  (`git add -u`) and new text files of at most 500 KiB (the large-files limit), log each file they leave out, and
  return a refusal: the queue drain stops with exit 1 before the build. Nothing to commit is no failure. The
  executor prompt says to stage changed files by name, never `git add -A`.
- `git.commitGate` (CON248 item 3) is a command both twins run before each auto-commit, for example
  `bash scripts/linux/run-lint-gates.sh`. A failure keeps the task uncommitted, and
  `intervals.maxConsecutiveGateFailures` (3) failures in a row stop the queue with exit 1, like the build cap.
- `verify_stdout_returns.py` read a one-line function (`f() { …; }`) to the next column-0 brace, so a later function's
  log lines counted as its own; a one-line body now ends on its line, and the loggers' own definitions are exempt.

## 2026-11-19 — the consumer hooks path is absolute (CON269 item 5)

- A relative `core.hooksPath` resolves inside each working tree, so a linked worktree without the hub submodule ran
  no hook and git said nothing; a 1 MB binary went in that way. Owner decision: the adoption page's line is absolute
  (`"$PWD/third_party/ANTfrastructure/shared/linux/templates/git-hooks"`), and every local gate run warns a clone
  that still has the relative line, naming the absolute one.

## 2026-11-19 — a consumer's shell line endings are a gate (CON269 item 1)

- The hub's `crlf-guard` was a function of `preflight.sh` over the hub's own files, so no consumer hook checked line
  endings. `linux/scripts/verify-shell-eol.sh [<root>] [--staged]` holds it; preflight calls it, and
  `run-lint-gates.sh` runs it in the full gates (git's `w/` column) and in the staged checks (`i/`, the bytes the
  commit carries). Every consumer passed on 2026-11-19.

## 2026-11-19 — remove approved unused QA environments reproducibly

- Preserve a default-preview cleanup helper for explicitly reviewed ignored QA virtualenvs under the owner's standing authorization. Reuse canonical environment/inode validation, require fresh usage observations and exact source/input snapshots, and retain empty mountpoints and per-path receipts.
- Preserve sources, caches, images, packages, archives, logs and the current shared QA environment. Add disposable-tree and fake-host regressions and actual refusal mutations; supplied authorization is not authenticated and usage observations do not lock concurrent writers or establish build/runtime acceptance.

## 2026-11-19 — retain ORT loader identity with internal HIP probes

- Accept unrelated fork-child runtime records in a profiled process's loader trace. The current Rust CLI's internal HIP probe produces these records before the parent loads the MIGraphX plugin.
- Keep every selected ORT core and requested plugin bound to the profile PID and package origin, including duplicate records. Add regressions for foreign and malformed selected PIDs and missing required libraries; this does not authenticate traces or prove loaded bytes, a single session, clean hosts or licences.

## 2026-11-19 — select an explicit mirror for isolated source proofs

- Add an optional Ubuntu mirror URL to the isolated runner, record it and forward exactly one bootstrap value. Use the existing Ubuntu mirror rewriter before apt; the default retains the image's source configuration and signed metadata. Refuse malformed or credential-bearing URLs before output allocation.
- Retain closed, ignored quality environments on existing tmpfs through a repository-owned relocation helper. Preserve canonical GNU tar bytes, refuse shared cache inodes and retain an empty original mountpoint. This does not preserve volatile tools across reboots or qualify builds; sources, locks, persistent caches and original outputs remain separate.
- Add actual prefix/command fixtures for mirror ordering, defaults and raw failure, plus isolated environment-retention controls and mutations. The Media control driver includes these preserved suites; they do not replace a full preflight or image/hardware acceptance.

## 2026-11-19 — prepare the six WebGPU Media command profiles

- Share canonical stage argument construction while retaining the existing ordinary launcher's ROCm/amd64 refusals. Add explicit default amd64/arm64/riscv64, ROCm amd64 and NVIDIA amd64/SBSA arm64 Media profiles, immutable local parents and absolute paths.
- Require the correct SDK/GPU parent selection, both WASM modes and the amd64 build platform. Check every profile against independent expected argv and the actual shell stage graph. Prepared commands do not launch builds, verify parent ancestry or establish image/hardware acceptance; the remaining owned launch and handoff profiles still need qualification.
- Clear inherited accelerator flags during canonical tag lookup and select both accelerator toggles explicitly in prepared environments. This prevents a tool image's default AMD/NVIDIA setting from turning a default Media command into a different variant.
- Reuse the existing source-check protocol for Media controls. Its fake S3 startup children clear an inherited cache-chain setting; an explicit inherited-environment regression retains the original fallback assertions without changing the real compiler-cache setup.
- Preserve proof-driver input and source checks with isolated command fixtures and mutations. Refuse missing inputs before bootstrap, retain existing evidence, propagate raw child/Git failures and reject patch, index or worktree drift before success.

## 2026-11-19 — combine all WebGPU media factory proofs

- Add a shared media acceptance entry requiring delivered enabled native/GIL/FT products and both compiled Asyncify/JSPI factory replays at one explicit ORT ref and Git revision. Preserve the narrower existing media replay and its CLI failure policy through shared parsing and dispatch.
- Reject missing flavors, disabled products, mismatched source/configuration, failed or duplicate fresh replay verdicts and changed input receipts. Keep native partial evidence and raw child statuses without publishing an overall receipt on failure. Synthetic fixtures and mutations test these refusals; actual image builds, device inference and final consumer acceptance remain separate requirements.

## 2026-11-19 — preserve append-only operational memory updates

- Add one repository-owned memory appender with explicit expected bytes/SHA256, live-controller refusals, nonblocking file locking, append-only writes and exclusive original-prefix/append backups. Changed prefixes, file identities, unknown observations or failed I/O cannot produce a passed receipt.
- Add independent controller/file fixtures and mutations, including concurrent suffixes, symlinks, hardlinks, short writes and failed proof writes. Expand strict Python coverage by all four new Python files and retain positive and negative scope controls. The helper does not authenticate writers or provide a crash-atomic transaction; it grants no build, GPU or goal acceptance.
- Include shared Python test siblings in the type checker's search roots. Extend the independent import chain and prove removal fails, retaining every existing root and file scope.
- Reverify both saved snapshots after writing as well as before it. An independent red control showed the first version accepted either post-write corruption; two mutations remove the separate checks. The memory prefix remains preserved when a later snapshot check fails.

## 2026-11-18 — preserve CPython zlib-ng ISA dispatch under ClangCL

- Apply CPython instruction floors after MSBuild per-file metadata: ordinary x64 stays v3; existing AVX-512 files use v4 and retain VNNI/VPCLMUL options. ARM64 is unchanged.
- Add a portable XML-wiring regression and mutation recipes. A native MSBuild/ClangCL probe reproduces the old feature-loss failure and compiles all four corrected cases; complete lane acceptance remains separate.

## 2026-11-18 — prove CPack diagnostics without Pester

- Move the four CPack diagnostic cases to a portable harness; retain the remaining CMake Pester cases.
- Retarget their mutation recipes and prove the real exported entry, preserving the Linux no-Pester guard.

## 2026-11-18 — preserve strict patch evidence and shared package diagnostics during integration

- Merge both source-identity protections and upstream-availability diagnostics; required patch acceptance
  rejects unchecked sources after the original-commit fallback. Preserve all existing mutation recipes.
- Route CPack generator messages through the canonical batch logger and share parameterized file fixtures;
  no duplication allowances or gate thresholds are increased. Regression fixtures cover sorted tails,
  unrelated files, and missing versus empty directories; upstream application and real packaging remain separate.

## 2026-11-18 — retain ONNX source identity when the primary repository is unavailable

- Recover the unchanged GenAI 0.19.0 original commit from CodeLinaro only after primary clone failure; share commit checks with explicit VERSION_INFO and keep the pin in its own compile stage.

- Use the same original commit and release checks in sparse ONNX patch-drift CI, retaining Git and GNU patch dry runs and a tagless exact-commit fallback.

- Run the eight source-pin declaration and routing mutations through the portable source-archive harness, retaining exact ONNX stage checks without requiring Pester or Windows CIM on Linux workers.

- Windows QNN preserves its separate original ONNX header commit and all upstream CMake patches while recovering unavailable source downloads through a verified local archive.

- Pin the Windows ONNX core to its full original 1.31.1 commit. Keep the primary tag clone first; after its bounded retries, fetch that exact commit from the AMD-maintained fork with shallow recursive submodules.
- Reject commit or VERSION_NUMBER mismatches and any failed fetch, checkout or submodule command before source patches or compilation. Existing non-ONNX clone behavior is unchanged.
- Share required AST command selection, argument identity, scope and order checks across the affected wiring suites, preserving the existing call-assertion diagnostics and mutation cases.
- Producer, hardware and hosted-CI requalification remain required for this changed source closure; earlier 0b552573 results retain their original attribution.

## 2026-11-18 — the large-files gate grades the index, not the working tree (CON269 item 4)

- `verify_large_files.py --root` refused a tracked file missing from disk, so a deletion not staged yet stopped every
  commit until it was (AccelerANTgine's clone, 2026-11-12). The size already came from the blob; the NUL sniff now
  reads the blob too, so the gate grades the index alone and a missing working-tree file is no partial tree.

## 2026-11-18 — the consumer hook templates are linted (CON269 item 2)

- `lint-shell.sh` without arguments swept `linux/` only, so `shared/linux/templates/git-hooks/*` and the copied
  `antfrastructure.sh`, which every consumer runs, were linted by hand. The default sweep takes `shared/linux`;
  the files were clean and the warning ratchet holds at 35.

## 2026-11-18 — the Windows detector parity run is one hub copy (CON252)

- OxidANT's and OmniAccelerANT's `scripts/windows/check_gpu_detector_parity.py` shared about 110 lines, the
  photo's hash typed into each. `shared/python/check_detector_parity.py` holds the run: three clean child
  processes, their profiles and the pairwise comparisons, the photo digest, the confined runtime and the
  DirectML adapter. The launcher command is an argument. See
  [detector parity](docs/gpu-artifact-receipts.md#detector-parity).
- Both consumers call it: OxidANT `16890ff` and OmniAccelerANT `85eddd8` keep only their launcher and model check.

## 2026-11-18 — a new oversized Rust, Dart or C++ function reads `regressed` (CON246)

- `functions_over_80_lines_extra_languages` was class `report`, so `quality-report.sh --compare` never graded it and
  fleet-health showed a rise as `moved`. It is graded now (class `code`). A Dart `main()` in a `*_test.dart` file
  (`lang_units.is_test_body`) is counted apart as `oversized_test_bodies`: about 22 of the 76 oversized functions in
  OxidANT, AccelerANTgine and OmniAccelerANT were such bodies, whose length is the number of tests. The scanner's own
  exit status does not change. See
  [extra-language readers](docs/code-quality-tooling.md#extra-language-readers-report-only).

## 2026-11-18 — a `quality-report.toml` pattern row with `max` fails the lint gates (CON245)

- A `kind = "pattern"` row was counted and reported only, so an AGENTS.md rule that is one pattern held by habit.
  `verify_pattern_limits.py` fails when a row with `max` matches more often and prints `file:line` of each match;
  `run-lint-gates.sh` runs it as its ninth gate. A `max` that is no whole number of zero or more fails too.
  See [pattern limits](docs/code-quality-tooling.md#pattern-limits-pattern-limits).
- The two sampled consumer rules bind: OxidANT `ef2cad1` (no `[features]` table) and
  AccelerANTgine `bee101b` (no direct stdout diagnostic in `Src/`), each with a row, a planted-tree test and a recipe.

## 2026-11-18 — a workspace Cargo license is staged under its file name alone

- `stage-cargo-licenses.py` copied a `workspace` policy text to `<name@version>/workspace/<its repo path>`.
  OxidANT's `profiling` texts sit at `packaging/licenses/cargo/aclysma-profiling-8271551172eb/`, which put
  BeschleunigerBallett's NSIS source path at 268 characters and stopped makensis on Windows. The text now lands
  at `<name@version>/workspace/<file name>`; two workspace texts of one package with the same name fail.

## 2026-11-18 — pytest-timeout in the arm64 wheel store (CON238, step 2, in source)

- The `:winarm64` wheel store's pinned pytest stack gains pytest-timeout 2.4.0 (`PYTEST_WINDOWS_ARM64_PYTEST_TIMEOUT_*`,
  the version OrchestrANT's lock runs on x64, PyPI's SHA256). `Copy-Arm64TorchWheels.ps1` stores it and
  `Test-Arm64Bundle.ps1` installs and imports it offline, so a consumer's pytest timeout works on the device. A
  `:winarm64` publish carries it.

## 2026-11-18 — the patch-drift gate tells a vanished upstream from a drifted patch (CON280)

- `Test-PatchesApplyClean.ps1`: when a clone fails and the upstream page answers 404, the patch is `NOT CHECKED
  (upstream answers 404)`. The original warning-only change distinguished availability from drift; required
  acceptance now fails if exact-commit recovery still leaves any patch unchecked. A reachable upstream
  that refuses the clone, and every patch that does not apply, still fail. Since 2026-11-17 22:20Z
  `github.com/microsoft/onnxruntime` answers 404, which turned every hub commit's Windows lane red (owner decision
  2026-11-18). `Patches.ApplyClean.Tests.ps1` covers both cases.

## 2026-11-18 — the pre-commit mutation sample runs in the image on a host without pwsh (CON279)

- The hook's sampled `verify_mutations.py` run is teed; when it fails because the host lacks the `pwsh` or
  `bash` a mutant is parsed with, and `git config kataglyphis.imageRunner` names a runner, the same sample runs
  once more through it and that run decides, as pre-push does since CON277. `test-precommit-hook.sh` covers
  the runner's pass and fail, a clone without it and a real survivor.

## 2026-11-18 — resolve real package loader parent segments

- Accept a traced `$ORIGIN/../lib` path only with explicit live root resolution, a normalized expected package directory and actual file containment. Canonical CLI roots, missing-file and symlink-escape refusals remain strict; receipts preserve the original trace paths.
- Synthetic live-file controls and mutations cover valid parent segments, missing files, absent resolution and symlink traversal. This does not authenticate traces or library bytes, prove a session or GPU inference, or repair the original failed C++ hardware receipt.

## 2026-11-18 — preserve the exact staged consumer index

- Restore the optional working-source copier on the current tooling branch. Generate its overlay from the index, preserving staged gitlinks even when both the selected base and actual child checkout differ. Regular-file staging, complete index, copied bytes/modes/links, source-race and independent-object checks remain required; committed recursive acceptance stays strict.
- Real temporary Git fixtures cover three distinct base/index/child revisions and independently corrupted destination indices. Mutations restore working-tree selection or omit gitlinks; these controls do not authenticate pins, materialize child sources, build a consumer or prove inference.

## 2026-11-18 — preserve escaped mutation recipe data

- Serialize merged registries as ASCII-safe JSON while preserving every decoded value. Intentional corrupt strings in encoding mutations no longer contaminate the clean registry source.
- Add round-trip, existing-entry and repeated-write controls plus a mutation that restores literal Unicode output. These checks cover registry serialization, not consumer encoding coverage or complete mutation acceptance.

## 2026-11-18 — refresh derived quality documentation

- Run the canonical doc-number updater after the package and loader mutation additions. Preserve the computed totals, family counts and census values; repeat the previously invalid doc-number and registry baselines and their existing mutation recipes.

## 2026-11-18 — repair full-preflight documentation and recipe namespaces

- Keep the loader-origin pointer in the existing GPU bundle bullet, restoring the README's unchanged 100-line limit.
- Move the nine AMD provenance recipe IDs from the unregistered `ort` family to the existing `packaging` family. Keep every target, edit, test and reason unchanged and preserve a one-to-one ID map with the proof; the registry retains all 6,922 recipes.

## 2026-11-18 — share profiled ORT loader-origin checks

- Add a shared parser and CLI for bundle and AppImage loader paths. Profile mode validates the original profile bytes with the canonical provider/run verifier, then requires the matching PID trace and every requested plugin beside ORT.
- Refuse foreign origins, lexical escapes, missing evidence and mismatched PIDs. Optional live resolution rejects symlink escapes; trace-only callers retain an explicitly weaker origin check.
- Synthetic controls and mutations cover these refusals. Loader paths do not prove file hashes, one ORT session, clean-host inference or complete licence closure.

## 2026-11-18 — retain original AMD plugin package provenance

- Extend shared AMD package staging and verification with an optional provenance path outside the exact license tree. Original image bytes, regular files, package containment and fresh stage targets are required; existing three-argument callers retain their behavior.
- Synthetic refusal cases and mutations cover missing, changed, linked, escaping and overwritten files plus raw copy failures. These checks do not prove linkage, full licence closure or GPU inference.

## 2026-11-18 — package the selected Linux TAR bundle

- Make Linux TAR use the shared bundle resolver, including `APP_PACKAGING_BUNDLE_DIR`, instead of the raw Flutter tree. This retains the prepared runtime closure and ORT notices in Omni packages.
- Preserve default paths, empty overrides, Android APK selection and legacy output copies; fail on an invalid selected tree or resolver error. Real TAR fixtures and mutations cover selection and argument boundaries, not native inference or full licence closure.

## 2026-11-18 — preserve consumer command seals

- Add a reusable terminal command/cleanup sealer for cache-captured consumer jobs. It reuses the existing unit parser and terminal verdict, retains input hashes and raw statistics, and refuses an existing exclusive cleanup. Caller markers are not artifact, cache or GPU acceptance.
- Mocked positive/refusal controls and 15 mutations cover identity, status, markers, evidence, stopping, cleanup and preserved scope.

## 2026-11-18 — check ordinary Android commands before local FINAL

- Derive a missing Android stage label from the exact unpublished Android driver, lane, literal transport and hash-bound complete source proof; preserve original producer bytes and reject explicit incorrect labels.
- Share producer-unit matching across Runtime and Android, and extend independent command, duplicate-flag, launch and source-refusal fixtures across all six supported Linux lane schemas. These fixtures do not establish actual FINAL or GPU acceptance.

## 2026-11-18 — bind local FINAL acceptance to canonical runtime exports

- Accept the existing image and verified export wheelhouse modes without changing required runtime gates, original source/Android evidence or the complete six-consumer plan.
- Match explicit runtime unit lanes to their declared variant and bind the original host checkout through its complete selected worker mapping. Separately located owned wrappers must retain every selected companion byte, a clean source tree and exact invocation ownership flags.
- Extend synthetic producer, receipt and companion refusal controls across all six Linux lane schemas and both delivery modes. These controls do not establish actual FINAL consumer, GPU, clean-host or legal acceptance.
