# Changelog

> **Older entries** are archived, newest archive first:
> [`2026-11-18 … 2026-12-06`](docs/changelog-archive-2026-12-06.md) ·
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

## 2026-12-10 — `:latest` keeps no `/opt/android` on arm64 or riscv64 (CON342)

Owner decision 2026-12-09: the directory goes on arm64 and riscv64 too. `prune-host-payload.sh` removes `/opt/android` there, where it used to keep the marker. The readers already take a missing directory as payload-off (`smoke-runtime-image.sh`, `runtime-consumer-contract.sh`). amd64 is unchanged. Proof: the next arm64 and riscv64 chain, with `:latest` checked for no `/opt/android`.

## 2026-12-09 — The host cleanup is the full set on every lane

- Owner decision ("immer voll"): `prepare-linux-ci-host` defaults `free-disk-space` to `'true'`, was `'fast'`.
  `'fast'` stays for a probe that measures the quick tier; `ci-host-speed-probe.yml` keeps it. The
  `fast-floor-gb` escalation still applies to a `'fast'` caller.
- `python-ci-linux.yml` passed `'fast'` on every row but riscv64 and GPU hosts. `container-ci-riscv64.yml` and
  `riscv64-sysroot-probe.yml` passed it outside export mode. All three now pass `'true'`.
- x64 runners already took the full set, since they start below the 100 GB floor. The change is for arm64: 99.1 GB
  free after the pull against 93.3 GB under the fast tier (run 41715667182).

## 2026-12-09 — `prepare-linux-ci-host` cleans up before its free-disk check and the pull

- Owner decision (option A): the disk cleanup runs first, then the `min-free-gb` check, then the background
  pull, which now overlaps only the checkout. The 110 GB default is unchanged.
- The refusal left `select-disk-cleanup.sh`, which only picks the mode now. `check-disk-floor.sh` refuses after
  the cleanup, in every `free-disk-space` mode, with the same `runner-disk-refusal` title and exit 3, so
  `retry-disk-refusal` reads it unchanged. Both share `disk-floor-lib.sh`. On the public runner the refusal
  fired at 87 GB free, before the cleanup that could lift it.
- The full cleanup takes `docker-images: true`, which runs `docker image prune --all` before the pull. The fast
  cleanup keeps its settings.
- Suites green in the family image: `test-select-disk-cleanup` (29), `test-check-disk-floor` (10, new),
  `test-retry-disk-refusal` (16), `test-prepare-linux-pull` (11). Not proven: the GitHub runner's behaviour, and
  how much later a job starts, until a CI run measures it. The mutation gate bites the 13 entries this change
  adds or moves. Gates green: doc prose, doc links, doc dupes, code dupes, readme length, gate registry. Not
  run here: workflow lint, because actionlint is not in the family image.
## 2026-12-09 — The DL3022 ignore for the engine store COPY (develop red, preflight)

- `linux/Dockerfile.package` puts `# hadolint ignore=DL3022` above the `FLUTTER_ENGINE_FROM` COPY: the stage is an ARG, which hadolint cannot resolve (its default, `flutter-engine-none`, is defined above). A comment only, so the build is unchanged; `dockerfile-lint` passes.
- The reviewed-bytes pin for `linux/Dockerfile.package` in `linux/scripts/local-proof/gpu_source_profile.py` follows the change; the owner approved the new value on 2026-12-09.

## 2026-12-09 — The reviewed hash of `Dockerfile.package` follows the Android add-on (CON342)

- `Dockerfile.package` lost its Android block when the stack moved to `:latest-android`. The reviewed-bytes table in
  `gpu_source_profile.py` takes the new hash, so `test-gpu-source-profile.sh` is green on develop again.

## 2026-12-09 — The preflight and mutation jobs run under the pinned Python (follow-up to #651)

- `linux-x64.yml` sets up the `versions.env` Python with `actions/setup-python` in its preflight and mutation jobs, as `mutation-gates.yml` does. `preflight.sh` accepts only that minor, and the runner image has none on `PATH`, so after #651 merged every mutation shard and the preflight step stopped with "no working Python found".

## 2026-12-09 — CON256 (k): the AMD module's empty RUNPATH entry is fixed in the plugin build

- `35-build-migraphx-plugin-ep.sh` configures the MIGraphX plugin with `CMAKE_BUILD_WITH_INSTALL_RPATH=ON` and `CMAKE_INSTALL_RPATH_USE_LINK_PATH=ON`. CMake no longer pads the build-tree RUNPATH with an empty entry, which glibc reads as the current directory; the same directories stay.
- Proved on a fixture through the script's real `mgxep_compile` in the family image, with CMake 4.4.5 (the image) and 4.5.1 (the pin): the unmodified step ends its RUNPATH with `:`, the fixed step does not. `test-migraphx-plugin-ep.sh` asserts the flags and the RUNPATH and goes red on the old script.
- Not proved: a ROCm build and the chain. The next `:latest-rocm` module's RUNPATH is the proof, and CON256 stays open for it.

## 2026-12-09 — libsecret-1.so.0 ships with the Flet client (CON104)

- `python-app-bundle.sh` copies the image's `libsecret-1.so.0` into `runtime/lib` before the ELF closure, beside the GTK libraries. No bundled ELF NEEDs it, so the closure would never copy it. The closure adds what it needs: `libgcrypt.so.20` and `libgpg-error.so.0`. Its copies row joins `closure-copies.tsv` after the closure, so `gtk-runtime.py` stages its LGPL-2.1 text, as for GTK. The launchers set no library path for it.
- `test-python-app-flet-client.sh` (71 assertions, was 61): the staging runs before the closure and its row after it, before the GTK runtime stage. The function copies a fixture byte for byte and refuses a directory without the library. `test-gtk-runtime.sh` (54, was 48): a libsecret row gets its LGPL-2.1 text, and a bundle without the row gets none.
- Checked on this host with the real `elf-closure.sh --copies`, `gtk-runtime.py` stage and verify: 13 libraries beside libsecret, notice rows for libsecret-1-0, libgcrypt20 and libgpg-error0, verify passes. `readelf` and `ldd` resolve libsecret's non-base libraries from the bundle.
- Not proven: the closure inside a built image, the deb's `Depends`, and a launch of the Flet client with libsecret present.

## 2026-12-09 — A RUN with an unreachable S3 level fails

- A RUN whose secret configures the S3 level now fails at its drain when the endpoint takes no TCP connection. It used to build on disk alone. The owner chose the failure, the same rule the host already follows.
- The `off` state is gone; the server start records `degraded <reason>`. `KATAGLYPHIS_SCCACHE_S3=off` on the host stays the only opt-out.
- The readiness case that expected a disk-only start now runs against a listening endpoint. The S3-level suite proves the failed drain, and the mutant `lib.sccache-s3-unreachable-fails-the-run` replaces the old decision mutant.

## 2026-12-09 — CON198: the Linux GStreamer tensor-inference assessment

- `docs/gstreamer-tensor-inference.md` records which inference elements the Linux images carry, what the CPU smoke proves, the GPU route, what is missing and the options. Nothing is installed and no image changed.
- Upstream NNStreamer's ONNX Runtime `tensor_filter` backend is CPU-only. The pinned GStreamer 1.29.2 has no GPU provider on `onnxinference`: the `hip`, `migraphx` and `dml` values exist only on GStreamer main.
- Choosing an integration stays open with the consumer and the owner.

## 2026-12-09 — The ACL commit pin, the beeware digests, the Python-pin mutants, and the closure rule

- The Arm Compute Library checkout is pinned to the commit behind its tag. `ACL_COMMIT` sits beside `ACL_VERSION`, the build refuses any other commit, and the `acl-pin` gate checks the wiring.
- The fifteen beeware source-dep assets for our Android CPython are pinned by digest (`CPYTHON_ANDROID_DEP_*`). Five licences join the table, and 0BSD gets an empty obligation set, as `blessing` has.
- Three mutants guard the Python pins: the WebDAV type gate, the static Python gate and the report's uv count. Each one turns its suite red.
- The consumer contract calls Flet's 3.14.10 a transition, not an exception: it moves to the `versions.env` Python with our own build.
- Every whole-directory bind mount is named per entry in `build-cache-tiers.md` § 1, and a new one needs a row there.
- The S3 check has one opt-out on both lanes, `KATAGLYPHIS_SCCACHE_S3=off` on the host. `KATAGLYPHIS_SCCACHE_S3_ENFORCE` is retired: a failed S3 level fails the RUN on Linux and Windows alike, and Windows gains the off switch it lacked.
- The retired name leaves the Windows RUN secrets and its mount from 16 Dockerfile RUNs, so the next Windows build re-keys those RUNs once.
- The opt-out guards are retargeted to the code that replaces it, and the guards of the removed code are retired. `lib.sccache-s3-check-no-former-opt-out` and `sccache.s3-no-enforce-secret` are new.
- The sha256 rule in `AGENTS.md` names a second exception: a git source pinned by its full commit, as `ACL_COMMIT` is. The riscv64 Flutter engine stays the other.

## 2026-12-09 — The GPU pins, the header-discovery locale, the CON263 load limit, and a lint fix

- CON307: `normalize-ort-run-paths.sh` is the packaging pass that drops the empty run path entries of ORT's libraries once, as the last RUN of `Dockerfile.torch`'s final stage (owner decision of 2026-12-09). Local proof on copies of the amd64 `:latest`: the run-path gate fails 2 (the GenAI copies) instead of 6. The chain proof and the G1 stamp decision stay open (BACKLOG CON307).

- The gate scripts take the Python minor from `versions.env` (`PYTHON_VERSION`) and name no other: `preflight.sh` refuses an older interpreter instead of falling back to it, and the quality environment syncs to the pin.
- The pin change had left two preflight suites red: `test-python-ci-defaults.sh` extracted the old block, and `cross-build-verification.md` cited its old lines. Both follow the new block now (`preflight.sh:30-51`).
- The repair pins for `Dockerfile.amd` and `Dockerfile.package` follow the CON256 change, as the owner approved. The gpu-source-profile suites and their 17 mutants pass.
- The type-check gates take their Python minor from versions.env: the quality report, the WebDAV gate and the python-static fixtures. The WebDAV suite proves the flag comes from the file.
- The type-check gate is clean on the 3.15 target: the flet mirror's handler and entry point are annotated, the engine-pin resolver narrows before it calls `_var`, and the WebGPU runtime test casts its loaders, since the 3.15 stubs drop `load_module`. The gate had been red since CON70's commits.
- The cap of the shared S3 level (`CAP_GB`) goes from 100 to 300 GiB, with the bucket quota at 310 GiB and the layout capacity above it. The VPS has about 130 GB free, so the free-space floor (`MIN_FREE_GB` 25) bounds the bucket before the cap does. Owner step on the VPS: [README § 4](linux/sccache-s3/README.md#4-the-size-cap).
- The ORT Web probe asks `requestAdapter()` a second time when the first call finds no adapter. A fresh page's first call answers `null`, which sent the host to the CPU. `test-ort-web-loader-chrome.sh` went from 6 of 29 assertions failing to 29 of 29 on the host.
- `test-header-discovery.sh` pins `LC_ALL=C` (C collation), so its golden receipts hold under any locale (`1d6fd7ebb`).
- The secret scan without network, per image arch: [`docs/gitleaks-offline-evaluation.md`](docs/gitleaks-offline-evaluation.md) (CON222). riscv64 has no gitleaks and no pinned asset, so `lint-secrets.sh` refuses to run there; the contract line that said it bootstraps online is corrected.
- The five backend repair pins in `gpu_source_profile.py` match the live bytes, and their production-hash test binds each pin to its file (`c137bb9c6`).
- `bench-torch-cpu.py` refuses a 1-minute load above 1.0; it was 0.5. Its guard test asserts the ceiling (`2b7c04a41`).
- `gpu_source_profile_tests.py` drops the `json` import that ruff F401 flagged on develop (`f7df03ece`).
- The runtime smoke refuses a shared `libllguidance*` in the GenAI install: `check_genai_llguidance_absent` (`check-ort-runtime.sh`) runs after the run-path check, and `test-genai-llguidance-absent.sh` covers it. A chain build proves the shipped install (CON328).

- CON265: GenAI's llguidance crates take the Windows x64 Rust floor (`-C target-cpu=x86-64-v3` through the target-scoped `CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS`), as gst-plugins-rs does. Not built.
- CON265: LiteRT-LM's Rust crates take the amd64 floor through rules_rust's `--@rules_rust//rust/settings:extra_rustc_flag=-Ctarget-cpu=x86-64-v3` in the target configuration (owner decision 2026-12-09). Not built.
- CON229: the gst-plugins-rs cargo build takes the cache wrapper (`RUSTC_WRAPPER`, `CARGO_INCREMENTAL=0`) with the real clang-cl in CC and CXX, as the other Rust builds do (owner decision 2026-12-09). The cdylibs stay uncached. Not built.
- `test-python-types.sh` keeps its own persistent `UV_CACHE_DIR`. The mutation runner gives each run an empty `XDG_CACHE_HOME`, so every run re-downloaded the locked quality environment from PyPI (a port wait), and the shared `~/.cache/uv` lock held by other uv users stalled runs on a loaded host (CON347).
- The validation rule: checks run in the family image or on this host before a GitHub runner is
  awaited. AGENTS.md § Validation states it; docs/consumer-image-contract.md § Run it locally first gives the mechanism.
- TVM's cross sysconfig export uses the wheelhouse's copy-and-synthesise helper, `cross_target_sysconfig_export`, in its own dir under `tvm_dir`; the staged stdlib no longer shadows the pinned interpreter's on `PYTHONPATH` (CON146).

- CON194, local proof in the family images, no source change: the two CON194 suites pass in `:latest`, and
  `python-relocate.py scrub` on a copy of a real uv-managed python-build-standalone 3.15.2 tree drops
  `/tools/deps/lib` from both TCL libraries. The fresh-bundle proof waits for the next image rebuild.

- CON187: the shared resolver starts no sccache server under `SCCACHE_DISABLE=1`: `compiler_cache_sccache_ready` and
  `setup_sccache` return before `--start-server`. `test-compiler-cache-launcher.sh` pins both, and two of its cases fail
  with the guards removed. The launcher, resolver, drain and capture suites pass as root and uid 1001 in the family
  image. The GPU-digest proof stays open for the next chain.
- A host with the shared S3 file builds only with its S3 level. The build polls the endpoint every 5 s for `KATAGLYPHIS_SCCACHE_S3_HOST_WAIT` (120 s by default), then stops and names the host:port and the opt-out `KATAGLYPHIS_SCCACHE_S3=off`; a file with a bad mode or a missing name stops it too. A probe in a RUN starts its server through the S3-aware start, and `PROBE_STRICT=1` fails unless its S3 verdict is ok.
- The `LD_LIBRARY_PATH` lines in `Dockerfile.amd`, `Dockerfile.nvidia` and `Dockerfile.package` add their separating colon only when the inherited value is set. An empty entry means the working directory to `ld.so`, so it must never appear (CON256).
- `build_python.sh` restores the compiler in the CPython sysconfig after `make altinstall`, and fails the native build when a cache launcher name survives there (`sysconfig-scrub.sh`). A host build with `CC='sccache gcc'` had named the launcher in the sysconfig module, its JSON twin and the config Makefile.

## 2026-12-08 — Four closed backlog items: LAI-H2, CON281, CON308, SSH access for the live checkout

- LAI-H2, GenAI builds with llguidance on Windows. Evidence: the `:winamd64` of 2026-11-25 (revision `58d00ec70`) was
  published through a smoke whose Base group expects `genai-guidance-schema-ok 7`. Arm64 evidence of 2026-12-07: the
  `:winarm64` bundle of 2026-11-24 links llguidance into `onnxruntime-genai.dll`, and its `onnxruntime_genai_directml`
  cp315 wheel printed `genai-guidance-schema-ok 7` on the owner's Snapdragon. Consumer evidence of 2026-11-12: the
  published `:winamd64` answers a schema run, and OxidANT 254b7ea and AccelerANTgine 2fb3ab7 turned their Windows
  schema tests from a refusal into an answer. The item has no done line; the evidence above is all it records.
- CON308, tool calls in the family text contract (TP-W6.1). The cases are in `shared/contracts/openai-tool-calls.json`
  and the tiny model's `tool_cases` (2026-12-01); `test-openai-stream-lines.sh` fails readers that drop, merge or
  reorder a call. OrchestrANT replays it (`e6e1e38`, `test_tool_calls_contract.py`, `test_geniex_toolcall_shim.py`).
  Done 2026-12-08: OmniAccelerANT's endpoint reader replays the file (`test-endpoint-tool-calls.sh`, its #83), and
  OxidANT replays it in `crates/text/tests/tool_calls.rs`.
- SSH access for the live checkout. `origin` on the Pi is `git@github.com`, and no key is set up there; fetches run
  from the local hub clone instead. Done when the live checkout fetches from GitHub itself, or the owner keeps the
  local path. Owner decision 2026-12-08: the owner keeps the local path, so it is done.
- CON281, GCC 16.2 segfaults on a module unit's `std::span<const unsigned int>` members [S, ★★]. Found
  2026-11-19 by BeschleunigerBallett's x64 and arm64 GCC jobs (runs 44628923878, 44634321158): an internal
  compiler error at the end of `GltfLoader.cpp`'s first mem-initializer list; clang builds the tree. Bisected
  in the image under a 4 GB cgroup (one object, `-j1`): only the two `std::span<const unsigned int>` data
  members bring it back, and smaller module graphs of the same shape compile. BB f7e9c7fc holds them as a
  pointer and a count; `docs/failure-modes.md` has the entry. Closed 2026-12-08 by the owner: not reproducible, so no GCC report is filed. The pointer-and-count
  workaround and its note in `docs/failure-modes.md` stay.

## 2026-12-08 — CON233: the WebGPU EP is the static plugin on every page

- The WebGPU EP is ORT's static plugin (`onnxruntime_WEBGPU_STATIC_PLUGIN=ON`) in the
  Linux switch `ORT_ENABLE_WEBGPU`, the WASM Asyncify and JSPI flavors, and the Windows rocm spike, which links it into
  the chain `onnxruntime.dll`. Five texts still called it in-tree: `onnxruntime-single-source.md`, `windows-builds.md`,
  `windows-build-invariants.md`, `windows-rocm.md` and the `OrtWebGpu.ps1` synopsis. They now say static plugin.
- CON233's other EPs (CUDA, TensorRT, MIGraphX, QNN, OpenVINO) were already plugins in source; their image and GPU
  proofs stay open. Text only: no build, gate or image changes. The one exception is the WASM JSEP web build: it has no
  plugin, stays in-tree, is built on request and never ships.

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

## 2026-12-08 — The Windows `-Gpu` lane needs no staged zip (CON136)

- `Install-Tensorrt.ps1` already fetches the pinned TensorRT zip when `windows/downloads/` holds none. The owner decided no zip is staged by hand (2026-12-08). The stale "fails without it" line in `versions.env` and the "no zip staged" and "Re-stage the zip" messages in `Set-TensorrtTree.ps1` and `Copy-TensorrtRuntime.ps1` now say the lane downloads it.
- `Host.TensorRtAcquisition.Tests.ps1` pins that wording; each stale phrase was re-added once to see the gate go red.
- Still open: a real Windows `-Gpu` run without a staged zip, on the owner's host.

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

## 2026-12-08 — flet-build.requirements.txt re-locked with uv 0.13.7 (owner exception, CON305)

- The owner allowed one re-lock of `linux/scripts/06-packaging/flet-build.requirements.txt` outside the rule in
  `docs/dependency-updates.md`. `uv pip compile --generate-hashes --universal --python-version 3.14
  --no-header --no-annotate` on `flet-cli==1.1.4` gives 39 entries; the file had 37.
- Changed: `idna` 3.20 to 3.21, `python-slugify` 9.2.0 to 9.2.1, `colorama` 0.4.6 and `typing-extensions` 4.16.0 added.
- The sweep's lock step (`docs/scripts/flet_lock.py`, run by `renovate-local.sh` after the versions.env sweep) re-locks
  this file when FLET_BUILD_VERSION names another flet-cli. It uses the uv that `FLET_LOCK_UV_VERSION` pins (0.13.7);
  any other uv is refused, and a lock with comment lines or unhashed entries is not written.
- Gates: `test-flet-build.sh` (75 assertions), `test-flet-lock.sh` (20), the bump suites and the doc gates.

## 2026-12-08 — `prepare-linux-ci-host` refuses a runner below 110 GB free

- `min-free-gb` defaults to 110, was 45 (owner decision). A runner that starts below it stops before the pull with the
  `runner-disk-refusal` title, and `retry-disk-refusal` draws another runner. Every caller that does not pass its own
  value takes the new floor.
- The decision is a new row in `docs/decisions.md`; the 2026-11-03 row stays. The Windows performance page names the
  new default. `test-select-disk-cleanup.sh` pins it, as it already does for `fast-floor-gb`.
- Suites green: `test-select-disk-cleanup`, `test-prepare-linux-pull`, `test-retry-disk-refusal`. The mutation gate
  bites `actions.disk-refusal-stops-before-pull`. Gates green: doc prose, doc links, doc dupes, workflow lint.
- Not proven: a runner still below 110 GB free after the cleanup is refused and redrawn. The check runs after the cleanup, so the 145 GB runner that the Windows performance page measured at 88 GB free passes if the cleanup frees more than 22 GB.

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

## 2026-12-08 — `check_flutter` probes the riscv64 SDK (CON70)

- The riscv64 arm of `check_flutter` no longer returns early. It requires `/opt/flutter/bin/flutter`, runs it offline as the image user, and matches the `frameworkRevision` it reports to `FLUTTER_RISCV64_MAIN_COMMIT`. The Dart SDK must be RISC-V, and `bin/cache` and `.dart_tool` must be writable and not foreign-owned.
- `FLUTTER_VERSION` does not apply on riscv64: it pins the 3.50.2 release for amd64 and arm64, while riscv64 builds the main commit (`versions.env`). There is no version exception.
- The probe calls the SDK by path, because riscv64 gets no `/etc/profile.d/flutter.sh`.
- Regression: `runtime-boot-cases.sh` stubs the riscv64 probe. Mutation rows `smoke.check-flutter-riscv64-early-return` and `smoke.check-flutter-riscv64-pin-any-commit` bite.
- **Unproven:** no riscv64 image exists here. Only a chain run proves that `flutter --version --machine` reports the commit on that SDK, and that the probe passes.

## 2026-12-08 — The riscv64 flutter stage hands over the SDK; the engine DEPS gate (CON70, step 3)

- `flutter-owner`: the riscv64 flutter stage runs `chown -R` on `/opt/flutter` in the RUN that builds it. The image was wrong, not the row.
- `dart-tool`: the riscv64 exemption is gone. The chain edge ships an SDK, so the STALE rule would fail the arm. The stage creates `packages/flutter_tools/.dart_tool`, owned by the runtime uid, so the probe passes.
- `linux/scripts/verify_engine_deps_pins.py` reads the one exception row in `linux/scripts/engine-deps.allow` and checks a byte-exact snapshot of the engine DEPS: 82 git dependencies pinned by commit, 28 of 37 CIPD packages pinned by tag. It is not in preflight. Nine CIPD entries are not tags (four bare `0.19.5` esbuild versions, five digest-shaped IDs), so wiring it would turn preflight red.
- The mutation test ran on scratch copies. An empty row, `@main` and `latest` each go red, and each restores green.
- The network-fetch gate that the decision names is not in this repo, so the row's reader is this gate.
- The full Python ruleset was red on develop from this lane: an unused name and a heredoc import order. Both are fixed.
- Open: `check_flutter`'s riscv64 arm asserts that flutter is absent. `/etc/profile.d/flutter.sh` puts it on PATH, so by reading, the next chain run fails it. `docs/decisions.md` says DEPS names commits and CIPD tags, which is false for the nine entries.
- Not run: the engine build, a chain build, a QEMU run.

## 2026-12-08 — riscv64 Flet is no longer exempt; the engine fetch exception is decided (CON70, step 2)

- The installer builds riscv64's client on the pinned engine. The package stage copies the engine store from the flutter stage. `flet-engine-mirror.py` serves that store on loopback as the flutter tool's storage mirror, for that one build. The SDK comes from `artifact-source`, which riscv64's media stage builds on. It records `.flet-client-off` only when the image has no Flutter tool or no pinned engine in the store.
- The consumer contract no longer exempts `riscv64:flet-client`, so a riscv64 image with no client fails that row. The frontend exemption stays; its reason is now the app's pyproject.
- **Unproven:** that riscv64 Flet works. No riscv64 client has been built. The first chain run decides it.
- **Unproven:** `flutter-owner` on riscv64. The engine stage leaves `/opt/flutter` root-owned. The `dart-tool` exemption assumes no riscv64 SDK, so a chain run may read it STALE.
- Decision `CON70` in `docs/decisions.md`: the engine's fetch is the one exception to the sha256 rule. Git dependencies stay pinned by commit hash and CIPD packages by tag. The exception row is not in a gate yet, because the network-fetch gate that decision names is not in this repo. No row was added.
- Full script-test run at `df4288148`: 9 suites red, 6 known and 3 new. The new three are fixed here. The graph validator is split into three helpers under the complexity limit. The riscv64 launch test expects the refusal. Two figures on the code-quality page follow the census: 1214 definitions and 484 masked.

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

## 2026-12-08 — The Android gates leave `:latest` (CON342)

- `smoke-runtime-image.sh` no longer runs the Android ABI gate, and `_RT_TREE_ARCH_EXEMPT` is empty. The ABI gate, its table and its probe are `android_abi_gate` in `smoke-android-image.sh`, which runs in `:latest-android`.
- `runtime-consumer-contract.sh` skips the Android rows on `:latest`: `android-payload-off` reads `yes` where `/opt/android` is absent. Its flet probe no longer reads `/opt/android`; the flet prerequisites are checked in `smoke-android-image.sh`.
- The consumer contract, `linux-cross-builds.md` and `artifact-copy-completeness.md` name the add-on for the Android SDK, emulator and flet rows.
- `runtime-artifacts.manifest` lists no Android tree, since the package stage copies none. The tests pinning the old gates now pin the add-on's.

## 2026-12-08 — The Android stack moves to the add-on `:latest-android` (CON342)

- `Dockerfile.package` no longer copies `/opt/android-sdk` or `/opt/android`, and no longer runs the Android emulator or flet's Android build. `Dockerfile.android-addon` installs them FROM the published `:latest`, amd64 only.
- `build-addon-image.sh --addon android` pins the chain's `cross-android-amd64` artifact and gates it with `smoke-android-image.sh` as uid 1001. `CROSS_ANDROID_IMAGE=1` builds it in the chain, opt-in. `test-addon-image.sh` passes 12 assertions.
- The lanes that read the Android stack from `:latest`, and the switch to `:latest-android`, are listed in [docs/addon-images.md](docs/addon-images.md#migration-the-lanes-that-read-the-android-stack-from-latest).
- Not proved in an image yet: the chain run that publishes `:latest-android`, and the chain's smoke gates that still read `/opt/android` from `:latest`.
- `prune-host-payload.sh` writes no payload-off marker on arm64 or riscv64 (owner decision, CON342). amd64 still writes it.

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

## 2026-12-06 — One FuzzTest setup for the C++ consumers

- `cmake/KataglyphisFuzzTest.cmake`: AccelerANTgine and BeschleunigerBallett build FuzzTest, its
  options (`KATAGLYPHIS_FUZZING_MODE`, `KATAGLYPHIS_RELEASE_TESTS`) and one ctest-registered fuzz
  suite the same way. Neither abseil workaround (A's header overlay, BB's force-include) is needed at
  FuzzTest `main` + abseil `20260817.0`; the tree's ASan now goes onto abseil and FuzzTest. Consumers
  track FuzzTest `main`: `release_2026-06-29` reads an empty `std::vector<uint8_t>` corpus entry past its
  buffer in fuzzing mode (fixed upstream in `39e5d58`).
- `linux/scripts/fuzztest-run.sh` and the reusable `.github/workflows/fuzz.yml` run the
  coverage-guided tree from a kept, minimised corpus (from AccelerANTgine's `ci-fuzz.sh`).
- `cmake/GTestDiscovery.cmake`: the clang-cl `add_test` fallback set `ENVIRONMENT "PATH=a;b"`, which
  CMake split at its semicolons, so only the first directory reached the test; it uses
  `ENVIRONMENT_MODIFICATION` now.
