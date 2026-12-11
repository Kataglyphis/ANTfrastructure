# Changelog

> **Older entries** are archived, newest archive first:
> [`2026-12-06 … 2026-12-08`](docs/changelog-archive-2026-12-08.md) ·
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

## 2026-12-11 — GCC module compiles can import their big headers as header units

`linux/scripts/gcc_header_unit_launcher.py` runs as the compiler launcher of a GNU build. For each module compile it builds the headers of a JSON map once per flag set, and gives the compile a copy of its module mapper that names them, so the textual includes become imports. `cmake/GccHeaderUnits.cmake` (`kataglyphis_enable_gcc_header_units`) routes the compiles through it. Flags that differ only per target, googletest include directories and `-fPIE` are left out of the key. Calling the function before `enable_language(CXX)` now stops the configure instead of skipping the launcher. `docs/gcc-header-units.md` has the map format and the traps. The suite is `linux/scripts/tests/gcc_header_unit_launcher_tests.py`, run by `test-gcc-header-unit-launcher.sh`.

## 2026-12-10 — sccache bypasses are annotated and counted, and the cmake job ends with its cache stats

The launcher annotates the first bypass of a build and logs each one in `${TMPDIR:-/tmp}/sccache-fallbacks.log`. `dump_compiler_cache_stats` now prints `Cache size` beside `Max cache size` and the bypass count, then clears the count. `cmake_build_main` clears the bypass count before its build, calls the dump at the job end (also when the build fails), and still returns the build's status. Consumers get it with their next submodule pin. The cache cap is unchanged: the `Cache size` line is the measurement a cap change needs.

## 2026-12-10 — sccache is the standard on every host: both levels, a pinned installer, GCC included

- `cmake/Cache.cmake`: GNU compilers keep sccache, through the guarded launcher. The GNU-to-ccache rule is gone; an explicit `COMPILER_CACHE=ccache` still wins.
- `linux/scripts/01-core/sccache-s3-level.sh` reads the host's key file (`~/.config/kataglyphis/sccache-s3.env`) when no mount or `SCCACHE_S3_SECRET_FILE` is set. Host builds did not read that file before.
- `linux/host-config/install-sccache.sh` installs the pinned release per user (`~/.local/bin`, or `SCCACHE_INSTALL_DIR`) through `install_sccache_pinned`. That function now downloads into a private `mktemp -d` directory, not fixed `/tmp` names.
- `linux/host-config/init-sccache.sh` runs the host setup in one command: the pinned binary, `SCCACHE_DIR`, the key (asked for without echo), and the probe, which must report `S3 level: ok`.
- `linux/scripts/02-toolchain/probe-sccache.sh` logs its server to `${XDG_STATE_HOME:-$HOME/.local/state}/kataglyphis/sccache-probe.log`, not the fixed `/tmp/sccache-probe.log`. With no such directory it names no log.
- The probe's summary line says `compiled through sccache` and `not seen by sccache`, not `cached` and `compiled-but-uncached`. sccache's stats count a miss as a compile, so `cached` claimed a stored entry the probe never checked. The S3 verdict stays the storage proof.
- `sccache_start_server` checks its socket by connecting, not with `sccache --show-stats`. A stopped server leaves its socket file behind, and the old check took that for a running server, so the start skipped the S3 level. The check predates this PR; the probe's restart made it visible.
- `docs/sccache-standard.md` is the per-host checklist. Not covered: Windows on Arm, and a live bucket check from every host but the build host. The GCC build ran in the BB image, since the build host has no GCC.

## 2026-12-10 — The riscv64 Flutter debug build names the web SDK; a warm checkout skips the engine hooks

- The debug gn step passes `--full-dart-sdk`. Without it, `flutter/web_sdk:flutter_web_sdk_archive` is not in the ninja graph and the stage fails on the first build. Profile and release do not take it.
- `re_checkout` runs `git checkout` with `core.hooksPath=/dev/null`. The first gclient sync leaves that path in the cached checkout, and its `post-checkout` needs `vpython3` before depot_tools is on `PATH`, so every rebuild on a warm cache failed at checkout.
- Proven on the warm engine cache with the final library: checkout, gclient sync, debug gn with the full SDK, and every debug ninja target known. Not proven: the compile and the chain.

## 2026-12-10 — The static lane resolves Sphinx in a caller's `conf.py`

The quality env pins Sphinx at the docs lock's version, so ty resolves `import sphinx.builders.linkcheck` in a consumer's `conf.py`, and a consumer can import Sphinx at the top level again. Before the change the strict lane failed that import with `import-not-found` (exit 2); after it, the same check passes (exit 0). A pin test keeps the quality and docs versions equal.

## 2026-12-10 — The GL dispatch libraries install retries a partial apt index

`linux/scripts/install-gl-dispatch-libs.sh` installs `libegl1 libgl1 libglx0 libopengl0` and runs `apt-get update` and the install up to three times, 15 s apart. The mutation shard of PR #694 failed the bare pair on a runner with a partial index: `E: Unable to locate package libegl1`. `linux-x64.yml` (two steps) and `python-refactor.yml` call the script; `test-install-gl-dispatch-libs.sh` stubs `sudo` and `apt-get`.

## 2026-12-10 — CON78 closes on its proofs; the entry moves here from BACKLOG

Owner decision 2026-12-10. The TheRock 10.1 images are proved on both lanes:

- **Windows, steps 4–6:** `:winamd64-rocm` published on 2026-10-09 from hub `c0969e22` (`07a67a43e`).
- **Linux, steps 0–3:** read in the published `:latest-rocm` on 2026-10-12 (`56b37bc99`).
- **The HIP/MSVC `<cmath>` overlay is retired** (`c5466f587`): TheRock's clang ships as AMD builds it.

The full entry text, steps 0–6, stays in git: `BACKLOG.md` at `67f0c0f34`.

## 2026-12-10 — The self-test fetches a PR's merge ref only while the PR is open

- Runs 48400165498 and 48408456946 (PR #621) failed in `clone-into-short-path (exclusion logic)`: `refs/pull/621/merge` is removed once a PR closes or merges, so the by-name fetch exited 128. A `pull request state` step now reads the PR. The by-name clone and its shape check run only while the PR is `open`; otherwise a notice says they were skipped.
- `linux-clone` takes `pull-requests: read`; the top-level block stays `contents: read`. `.github/actions/README.md` says when the by-name fetch runs. `docs/scripts/doc-prose.census` is lowered to match (`verify_doc_prose.py --write`).

## 2026-12-10 — renovate-npm pins css-what 8.1.0 (Dependabot #24–#26)

- The three moderate `css-what` alerts sit in `renovate-npm`'s lock: `node-html-parser` 9.0.7 → `css-select` 5.2.2 → `css-what` 6.2.2. An override takes `css-what` to 8.1.0.
- Remove the override when `node-html-parser` moves to `css-select` 7.

## 2026-12-10 — CON264 closes on the x86-64-v3 state, without its before and after numbers

Owner decision 2026-12-10: the item closes on the state it has. The chain built the baseline on 2026-11-27, and the runtime smoke of `:latest` passes its x86-64-v3 facts. The before and after numbers are not taken. Not covered: clang's default and Rust; Windows is CON265.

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
