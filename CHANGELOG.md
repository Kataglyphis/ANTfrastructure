# Changelog

> **Older entries** are archived, newest archive first:
> [`2026-12-09 … 2026-12-13`](docs/changelog-archive-2026-12-13.md) ·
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

## 2026-12-17 — AccelerANTgine and BeschleunigerBallett build FuzzTest from the hub's module (CON343)

- AccelerANTgine #56 and BeschleunigerBallett #105 adopt `cmake/KataglyphisFuzzTest.cmake`: one ctest-registered `fuzzTestSuite` each, the consumers' own FuzzTest blocks, header overlays and force-includes gone, and `fuzz.yml` one `uses:` of the hub's reusable lane. Both pin a hub `develop` commit with the Abseil floor and FuzzTest `main` `9a8a0332`, with `branch = main` in `.gitmodules`.
- BeschleunigerBallett's `release.yml` waits for its `fuzz.yml`, as AccelerANTgine's does, so a fuzz finding stops a release.
- BeschleunigerBallett's riscv64 Debug tree has no sanitizer, so it now builds the fuzz suite and runs its seeds under QEMU in unit mode; its row in [`riscv64-cross-test-lanes.md`](docs/riscv64-cross-test-lanes.md#status) says so.

## 2026-12-16 — A safe pull request runs only the suites it can break; the browser suites run nightly

- `preflight-ci.sh` runs a pull request `pr_risk.py` calls safe with `RUN_TESTS_RANGE=origin/<base>...HEAD` and the unit tier (T1); a risky or unreadable one keeps every suite (decision D4 of the test-tiering plan).
- The new `integration` job of `linux-x64.yml` runs the real-Chrome and container-engine suites off a pull request, so nightly and by dispatch. Its red opens the `develop-red` issue like any nightly job.
- The pre-push hook runs the unit suites its ranges can break before the mutation gate.
- `test-preflight-ci.sh`, new cases in `test-prepush-hook.sh` and `test-hub-nightly.sh`, and seven `script-tests.ci-*` and `script-tests.push-*` mutants prove it.

## 2026-12-17 — The compiler-cache suite ignores the host's S3 key

- On a host with `~/.config/kataglyphis/sccache-s3.env`, `test-compiler-cache.sh` let its fake sccache 0.17 find that key, so the S3 level recorded `degraded` in `sccache-s3-<uid>.state` inside the suite's TMPDIR. `run-tests.sh` counts such a leftover as a failed suite, so every local preflight and every push that runs the unit suites went red there; CI has no key. The suite now points both S3 key paths into its own scratch directory.

## 2026-12-16 — One selector picks the script suites a change can break

- `linux/scripts/test_impact.py` (decision D2 of the test-tiering plan) maps changed paths to the suites that reach them, through names, `source` chains, imports and the new `# test-deps:` / `# test-scope:` declarations. It runs every suite for a core file, an unknown path, an empty diff or any error of its own.
- `run-tests.sh` takes `RUN_TESTS_RANGE` and `RUN_TESTS_TIER`; neither is set yet, so every lane still runs every suite. The pre-push hook and CI wiring follow in a second pull request.
- The declarations come from an `strace` of every suite; the new `test-deps` preflight slug refuses an undeclared tree walk, a stale glob or a browser suite outside `# test-tier: integration`.
- Against the red pull request runs the plan measured, it selects 15 of the 17 failing suites; both misses were not caused by their diff. Over the last 40 merged pull requests the median selection is 37% of the suite CPU.
- `test-test-impact.sh` and 16 `test-deps.*` and `script-tests.*` mutants prove it.

## 2026-12-16 — A pull request's mutation scope fails open to the twelve shards

- `docs/scripts/mutation_scope.py` is the one selection behind the pre-push hook and `pr-mutations`. An entry is in scope when the diff changes its target, a file its test command names, or its recipe. A Windows suite passed to `-Only` now counts as named, which the old substring match missed. Selection is deterministic from the diff, so CI still never samples ([the pull request check](docs/mutation-gate.md#the-pull-request-check)).
- `pr-mutations` prints its scope first (`verify_mutations.py --push-range … --print-scope`). A core file, an unknown path or a failed selection sets `scope=full`; the `mutations` shards then run on the pull request, and `PR verdict` needs them green. On a `selected` scope it needs them skipped. The hook prints why CI goes full and still proves only the selection.
- Unread workflows, test fixtures, Pester suites and compose files select nothing instead of failing open. Unread is proved per path on every run: no test command, nor a suite one names (`-Only` included), spells the file name. A member a recipe reads is an unknown path again. Over the plan's 40 merged pull requests, full runs fall from 24 to 21; the remaining unknown paths are Dockerfiles, `quality/` locks, `.allow` lists, `Makefile`, the docs submodule and code no recipe names.
- A [proof receipt](docs/proof-receipts.md) sets `scope=receipt`, and `PR verdict` accepts its skipped shards. `prove-locally.sh` reads `--print-scope` and runs the whole manifest unless the scope is `selected`, so a receipt never stands in for the shards a full scope owes (`test-prove-locally.sh`).
- A changed fragment under `docs/scripts/mutations.d/` selects only its changed recipes; it no longer reads as an unknown path that sends every recipe change to the shards (`test-mutation-manifest.sh`).
- `test-mutation-scope.sh` drives each class over real git ranges; `test-pr-verdict.sh` and `test-hub-nightly.sh` hold the verdict and the wiring.

## 2026-12-16 — `:latest-gates`, the T0 and T1 gate image

- New profile `:latest-gates` (decision D11 of the test-tiering plan): `:latest-slim` plus shellcheck, actionlint, hadolint, gitleaks, the locked `quality` venv (ruff, ty, pytest, PyYAML, markdown-it-py) and cmake-format, all at the hub's pins, and no pwsh. `linux/Dockerfile.gates` builds it from the published `:latest-slim` with `build-addon-image.sh --addon gates`, for amd64 and arm64; `CROSS_GATES_IMAGE=1` builds it in the chain after slim.
- `install-gates-tools.sh` fills it through the gates' own bootstraps. `smoke-gates-image.sh` checks every tool against its pin; `check-gates-image.sh` then runs every T1 preflight slug inside the image with no network, so a tool the image lacks turns the build red.
- The slim and gates smokes share their row helpers in the new `smoke-rows.sh`.
- Fix: `slim-closure.py` read dpkg-query's diversion lines for the usrmerge loader as package names, so the first slim build failed its apt install.
- `test-gates-image.sh`, a new `test-slim-image.sh` case, eleven `packaging.gates-*` mutants and `slim.closure-diversion` prove it; five slim and esp mutants follow the moved lines. Page: [`docs/gates-image.md`](docs/gates-image.md).

## 2026-12-17 — The consumer inventory knows the portfolio repository

- The weekly inventory failed: its reuse scan found the owned repository `portfolio` without a declared checkout. `.github/consumers.json` lists it now.

## 2026-12-17 — The esp add-on installs on the target arch

- The first `:latest-esp` build past the closure fix recorded no toolchain, and `esp-smoke` failed with `asserted nothing`: `:latest` ships `ENV BUILD_MODE=cross`, which `install-esp32-toolchain.sh` reads as a cross artifact build. The install RUN now sets `BUILD_MODE=native`, as it runs on the target arch; `test-addon-image.sh` and the `lib.addon-esp-native-build-mode` mutant keep it ([ESP add-on](docs/addon-images.md#the-esp-add-on-latest-esp)).

## 2026-12-17 — The crash dump test runs on the build host only

- `CrashDump.Native.Tests.ps1` builds its fixture in the local `bk-windows-toolchain` image, which a GitHub runner does not have, so the nightly Windows lane failed. On a runner it now prints why it is skipped; on any other Windows host a missing image still fails.

## 2026-12-16 — The consumer inventory uses GHCR_TOKEN

- Both jobs of the consumer-inventory workflow read the existing `GHCR_TOKEN` secret instead of a dedicated one that was never created (owner decision). The pull request job no longer has a fallback to the workflow token.
- A classic token without the `repo` scope (inventory) or `repo`/`public_repo` (pull request job) fails before any clone or push, naming `GHCR_TOKEN` and the scope. With a fine-grained token, a refused clone, push or pull request call names `GHCR_TOKEN` and the permission it needs ([permissions](docs/consumer-inventory.md#hub-pages-consumers-link)).
- A failed clone no longer prints the token spliced into its URL, which reached the integrity issue's body.
- `test-consumer-doc-links.sh` and `test-consumer-inventory.sh -k token` prove it, with eight new mutants.

## 2026-12-17 — `test-family-run.sh` orders its cases by events, not sleeps

- Under heavy host load the suite's sleep-window cases failed unmutated, so the pre-push gate reported every `test-family-run.sh` recipe as a vacuous bite. Its stub builds and pushes now wait on the event they must follow, each build probes that it holds the heavy lock, and a wait that stalls 30 s logs `AWAIT-TIMEOUT`, which every case asserts absent. Every recipe of the suite still bites, and the suite passes five runs in a row at load 205 to 218 on 32 cores.

## 2026-12-16 — An add-on runs this checkout's libraries, not `:latest`'s

- `build-addon-image.sh --addon esp` died with `installer_pin_defaults: command not found`: `Dockerfile.esp` mounted the installer alone, so it sourced the libraries and `tool-pins.env` baked into `:latest`, three weeks older. The esp RUN and both `Dockerfile.android-addon` installer RUNs now mount the `esp-addon` and `android-addon` script-closure plans, which `build-addon-image.sh` stages as `hub-scripts` in the checkout's layout, so each installer finds this checkout's `01-core` beside it; the android add-on no longer copies `versions.env` over `:latest`'s. The first build past that then stopped with `mkdir: Permission denied`: `:latest` ends as uid 1001, so the esp install now runs as root and the image ships the runtime user ([failure](docs/addon-images.md#installer_pin_defaults-command-not-found)).
- The new `addon-closure` gate (`verify_addon_script_closure.py`) fails an add-on RUN whose script reads a library or pin not mounted from the same checkout. `test-addon-script-closure.sh` and 15 `addon-closure.*` mutants prove it ([gate](docs/addon-images.md#the-addon-closure-gate)).

## 2026-12-16 — The pre-push hook refuses a push onto a red develop

- Batch 2 was pushed to develop while #797, #815 and #831 were open: the WSL shell had no `gh` to ask with, so the AGENTS.md rule was skipped, not checked.
- `develop_red_guard.py` asks the hub before any other pre-push check. A push to develop or main of a repository with an open develop-red issue is refused unless `KATAGLYPHIS_DEVELOP_RED_ACK` names every one; no answer from GitHub refuses too. Other branches are told and go on.
- `develop_red.py` reads an issue's mark through one `issue_mark()`, which the guard shares.
- Six mutants: the repository filter, the full acknowledgement, numbers-only acknowledgement, main guarded, unreadable refuses, and the hook honouring the refusal.

## 2026-12-16 — The sdist compiler check accepts empty lines

- `Assert-ClangClSdistBuild` refused uv's output once it held an empty line, so WebDavClient's Windows x64 lane failed after its packages were installed. The suite and the mutant `sdist-compiler.empty-line-refused` cover it.
- Two suites no longer warn in PSScriptAnalyzer, which fails the Windows lint: the `New-Item` stub says why it exists, and `Driver.FreshRun` sets the variables its functions read with `Set-Variable`.

## 2026-12-16 — A repository's submodule digests move in one daily pull request

- The shared preset groups every `third_party/*` submodule digest except the hub pin into one `submodule digests` pull request per repository, opened before 6 am ([dependency-updates.md](docs/dependency-updates.md#submodule-digests-move-in-one-daily-pull-request)). The hub pin keeps its own self-merging pull request, and every repository still clones its submodules.
- `test-renovate-submodule-group.sh` applies the preset's rules to sample digests; four `renovate.submodule-group-*` mutants prove it.

## 2026-12-16 — a hub pin waits only for tier 1

- Owner decision 2026-12-16: a consumer pins a hub commit once tier 1 is green on it, and Renovate automerges the pin daily. `AGENTS.md` § Version Bumping says so and links the long form in `ci-build-triggers.md` § The tiers. AGENTS.md keeps its word count.

## 2026-12-16 — CI in three tiers: pull request, nightly, release

- Owner decision 2026-12-16: about 180 queued runs waited on the account's concurrent-job cap, and gates that compute in under a minute waited 80 to 155 minutes for a runner. Tier 1 (a pull request, a push to `develop` or `main`) runs the cheap gates and one fast build; tier 2 (nightly, when `develop` moved) runs every heavy lane; tier 3 (a push to `main`) runs every lane and releases. This replaces the rule that tier 1 has no build ([the rule](docs/branch-and-release-strategy.md#the-rule)).
- `verify_workflow_conventions.py` gains, through the new `workflow_trigger_checks.py`, `push-scope` (an `on: push` without a branch or tag filter) and `concurrency` (a push or pull request workflow without a group); both armed in every repository, with no census row. `test-workflow-tier-triggers.sh` and seven `workflow-lint.*` mutants prove them.
- `verify_gate_registry.py` credits a shell gate with the modules its Python helper imports, so `workflow-lint` owns `workflow_trigger_checks.py` (`gate-registry.helper-imports-owned`).
- `renovate-entrypoint.yml`, `security-audit.yml` and `submodule-pins.yml` get a `hub-` prefixed group: a called workflow sees its caller's `github.workflow`, and every consumer's caller has the same file name.
- New reusable `codeql.yml` (`languages` and an optional `config-file` input, `build-mode: none`, `codeql-action` v4.39.7 by SHA). The hub runs it Sundays at 03:07 UTC and on a push to `main`; each consumer calls it on its own minute and replaces GitHub's default setup.
- `default.json`: the ANTfrastructure gitlink PRs come daily before 6am and merge themselves on a green tier 1.
- `verify_consumer_lanes.py` counts `mutation-gates` and `code-quality-report` as called when a scheduled `nightly.yml` reaches them; three `consumer-lanes.nightly-*` mutants.
- `mutation-gates.yml` names its upload `mutation-gates-<run id>-<manifest>[-<shard>]`, so a nightly run can call it once per manifest; `test-mutation-workflow.sh` proves two calls get two names.

## 2026-12-15 — clang-cl everywhere: image defaults, oneDNN and a Rich-header census

- A census of the published `:winamd64` (`Get-RichHeaderCensus.ps1`) listed every PE that MSVC's `link.exe` linked. Besides the sites already moved, two are the chain's own: ORT's oneDNN (`dnnl.dll`) and the Flet client. Everything else is a prebuilt binary: PyPI wheels, the QNN SDK, DirectML, D3D12Core, vcruntime, rustup, scoop's tools, lavapipe, the LunarG loader and CPython's prebuilt externals. The owner chose an image-wide gate for the chain's own builds, with a reviewed list of prebuilt binaries by origin.
- ORT builds oneDNN as an ExternalProject, which never sees `-DCMAKE_C_COMPILER` and took VsDevCmd's `cl`. `Dockerfile.base` now sets `CC`/`CXX=clang-cl` and `CC_LD`/`CXX_LD=lld-link` for every build that names no compiler, and `Install-OrtDnnlRuntime` fails a `dnnl.dll` with a Rich header.
- The smoke gate configures a CMake project that names no compiler and fails unless it gets clang-cl, lld-link and a Rich-free binary.
- Smoke section 26 fails an image with a Rich-header PE that `linker-prebuilt.psd1` does not trace to a prebuilt origin, and always fails one inside a wheel the chain built. Its list explains every Rich PE of the three amd64 images except the chain's own. The amd64 validation layer turned out to be the LunarG SDK copy. The GPU lane's global smoke floor rose from 198 to 201 to stay within 90 % of its section sum.
- The gate lives in `WindowsLinkerGate.Common.psm1`. It reads distribution RECORDs through `Get-DistRecordRow`, which `Find-RecordCaseMismatch` now shares, and PE signatures through `Get-PeSignatureOffset`, which `Read-PeLayout` shares.
- MLAS's arm64 kernels assemble with clang too. ORT ran MSVC's `cl /P` and armasm64 on each `arm64/<k>.asm`; an edit of `onnxruntime_mlas.cmake` assembles the GNU twin `aarch64/<k>.S` through the same wrapper as KleidiAI, and configure fails on any armasm64 left. `Test-LlvmAssemblers.ps1` found all 21 identical, code and symbols. The wrapper now preprocesses with `clang -x assembler-with-cpp`, which passes MLAS's `#` comment lines through.
- KleidiAI's arm64 kernels assemble with clang, not armasm64. The rule preprocesses KleidiAI's GNU macro branch, strips the ELF-only `.type`/`.size` and runs `clang -c`. `Test-LlvmAssemblers.ps1` found all 146 kernels identical to the armasm64 route, code and symbols. The same probe found llvm-ml failing 36 of 37 MLAS amd64 files on MASM dialect gaps, so ml64 stays there for now.
- nvcc keeps MSVC's `cl` as host compiler. `Test-NvccClangCl.ps1` showed nvcc refusing clang-cl with "Host compiler targets unsupported OS" even with `-allow-unsupported-compiler`, and the image's LLVM has no NVPTX target for clang's own CUDA frontend.
- The owner accepted ml64 (MLAS amd64) and nvcc's host `cl` as the two MSVC tools left. `docs/windows-clang-cl.md § The two MSVC tools left` names the probe that reopens each.
- Flutter builds the Flet client through CMake's Visual Studio generator with no toolset, so `flet.exe` and its plugins were MSVC's. A CMake `CMAKE_GENERATOR_TOOLSET` is ignored when the caller passes `-G`, and a `Directory.Build.props` loses to the generated project's own `PlatformToolset`. `Install-FletClient.ps1` now writes a `Directory.Build.rsp` with `/p:PlatformToolset=ClangCL`, a global property, and hands MSBuild the image's LLVM. A probe (`Test-VsGeneratorClangCl.ps1`) showed the plain build Rich and the rsp build Rich-free, compiled by the image's clang-cl and linked by lld-link. `Get-ClangClToolsetEnvironment`, CPython's LLVM lookup, moved to `WindowsTargetArch.Common.psm1` for it.
- The media merge stage mounted `Build-TargetSdistWheel.ps1` without `WindowsSdistCompiler.Common.psm1`, which the cross-wheel change made it import. The module-closure suite caught it before a chain ran; `buildmods` now copies the module.
- `Build.GstreamerSccacheShim` and `SourceBuild.ClangToolchainRouting` failed five tests on Linux, where the Linux mutation shards run them: they built paths with `\`. They use `Join-Path` now, and `Get-ClangClToolsetEnvironment` joins `lib` and `clang` as two parts; their 13 mutants bite on Linux. `SourceBuild.FfmpegCodecs` (a `C:` work dir under `Join-Path`) and `Build.LlvmFromSource` (backslash paths) were red on Linux on develop too, so five new `linker-select.*` mutants could not bite; both are portable now and the five bite.
- The six Pester-style suites the new recipes name (`SourceBuild.ClangToolchainRouting`, `SourceBuild.FfmpegCodecs`, `Build.LlvmFromSource`, `Modules.ScriptCallClosure`, `Build.VcpkgClangTriplet`, `PythonWheel.CrossFreeThreaded`) carry the Windows-lane marker, so CI proves their recipes where Pester is installed; `test-mutation-pester-targets.sh` refused them unmarked.

## 2026-12-14 — clang-cl everywhere: cargo, meson and torchvision

- An audit of every Windows build found MSVC's `link.exe` or `lib.exe` still in use outside PyAV. This entry covers the first ten sites; the owner chose to close all of them.
- cargo linked every crate, build script and baked cargo tool with `link.exe`. `Dockerfile.base` now sets `CARGO_TARGET_<triple>_LINKER=lld-link` for both Windows targets, before the rust layer. `Test-RustLldLinker.ps1` proves it on the host: a bin, a cdylib and a build script link without a VS shell and carry no Rich header, and the `link.exe` control run fails.
- meson linked arm64's `gst-ptp-helper` with the `link.exe` of a bare `cl` it found itself (`Rust linker for the host machine: link 14.52`). Every Windows meson machine file now names `rust_ld = 'lld-link'`.
- meson tries `lib.exe` before `llvm-lib` for a clang-cl build, so amd64 GStreamer, dav1d and x264 archived with MSVC's `lib`. Both scripts now set `AR=llvm-lib`.
- torchvision linked `_C` and `image` with `link.exe` (rocm torch log). It now gets the same link and lib shims as PyAV, for the image's lld-link and llvm-lib, and the same Rich-header gate. They are `New-LlvmLinkerShim` and `Assert-LldLinkedModule`.
- clang-cl called `link.exe` whenever it linked on its own, as the app launcher and the smoke probes do. The patched LLVM now builds with `CLANG_DEFAULT_LINKER=lld`, and the build fails when its installed clang-cl links a test program with a Rich header.
- FFmpeg made a missing import library with `lib.exe /def`. It now uses `llvm-lib /def`. llvm-lib has no `/name` and takes the DLL only from a `LIBRARY` line, which `makedef` leaves out, so the script writes one and fails when the library names no DLL. On the host, the arm64 and x64 libraries named `avformat-63.dll`; without the line they named none.
- vcpkg built zlib with its stock triplets: `cl.exe`, `link.exe` and `lib.exe`. `Install-Vcpkg.ps1` now writes overlay triplets of the same names, so `installed\<triplet>` does not move. They pass clang-cl, lld-link, llvm-lib and llvm-rc by path, because vcpkg rebuilds `PATH` from vcvars. vcpkg's `/c65001` RC flag is dropped: CMake hands RC flags to clang-cl's preprocessor, which failed on it. On the host, x64 zlib built and its DLLs had no Rich header. arm64 is proven only by the next chain, since the host has no ARM64 MSVC libraries. `Test-Toolchain.ps1` fails a vcpkg DLL with a Rich header. Each install removes the port first: classic mode keeps an installed port whatever its triplet now says.
- scikit-build-core configured tvm-ffi, and a fresh TVM wheel tree, with Ninja and no compiler, so CMake took MSVC's `cl`. Both now get `CC`/`CXX=clang-cl`, and CMake picks lld-link and llvm-lib for clang-cl.
- The consumers' arm64 wheel stage and cross free-threaded twin built with VS's `cl` and `link.exe`; only the target sdists had a shim, a hand copy. All three now use `Enable-ClangClCrossShim`, which gives the shared shim the clang target, and `Invoke-CrossWheelBuild` fails a wheel member with a Rich header.
- CPython's ClangCL toolset compiled and linked with VS's bundled LLVM, not the image's. `Invoke-CpythonPcbuild` now hands MSBuild `LLVMInstallDir` and `LLVMToolsVersion` for the `clang-cl` on `PATH`. On the host, a ClangCL project then ran `clang-cl` and `lld-link` from the directory it was given.
- `Assert-LldLinkedModule` moved to `WindowsTargetArch.Common.psm1`, beside `Test-PeRichHeader`. The harness's `New-TestStubPeFile` gives its tests real PE bytes.
- The call-closure test now follows a dot-sourced sibling builder's imports; torchvision gets its build helpers from the torch script.
- Tests and forty new mutants, all caught; the PyAV mutants follow the code into the module.

## [1.0.0] - 2026-12-17

The first release of the hub itself. From here on a tag names a state of the hub that passed every gate; `develop` stays what the family's repositories pin.

- **CI images** for Linux (amd64, arm64, riscv64) and Windows, with the toolchains, SDKs and inference runtimes the family builds on.
- **Reusable workflows** for builds, tests, security audits, docs and releases ([how to adopt them](docs/adopting-in-a-new-project.md)).
- **Shared gates**: lint, types, licences, docs prose and a mutation gate that proves the tests can fail.
- **One docs structure and look** for every repository ([docs site structure](docs/docs-site-structure.md)).
- **One versioning rule** with a release badge in every README ([versioning](docs/versioning.md)).
- `release.yml` publishes this and every later version. The sections below are the changes by date.

## 2026-12-16 — A signed local proof receipt stands in for a pull request's preflight and pr-mutations jobs

- A passing `preflight.sh` run on a clean tree, and `prove-locally.sh`, sign a receipt for the exact git tree with the owner's SSH key and keep it at `refs/proofs/<tree>/<id>` ([proof-receipts.md](docs/proof-receipts.md)).
- `linux-x64.yml`'s `preflight` and `pr-mutations` run `ci-proof-receipt.sh` first, as the base commit has it. On the owner's own pull request into `develop`, with no `.github/` change, a receipt that verifies against the owner's GitHub signing keys, names the merge tree and covers the job's gates skips the remaining steps; the summary says "Proved locally by receipt". Everything else runs as before, and the nightly run and promotion to `main` never read a receipt.
- `preflight.sh --list-gates` prints the gate list before any host check. The pre-push hook skips `refs/proofs/*`.
- `test-proof-receipt.sh` proves each fallback red; 17 new mutants cover the checks, the workflow guard and the hook.

## 2026-12-16 — The reaping suite leaves no fixture runner behind

- 34 orphaned processes in 16 trees, up to 25 hours old, were `test-run-tests-reaping.sh`'s nested fixture. Its `setsid` runners sit outside every group a runner kills. A broken fixture runner (`ordered-jobs.reap-job-group`) or a failed `_require_*` check left them alive, and `t_summary` deleted the pid and group records before the EXIT trap read them ([failure](docs/linux-cross-failures.md#a-reaping-fixtures-runner-tree-lives-on-under-pid-1)).
- The suite now keeps each runner's session in memory and kills every group left in it through the new harness helper `t_kill_sessions`, which `test-ordered-jobs-lifecycle.sh` now shares. A new case breaks a fixture runner on purpose and asserts that its session is empty; `ordered-jobs.reaping-suite-kills-runner-sessions` and `lib.t-kill-sessions-kills` prove it.

## 2026-12-16 — `registry_pin_ref` pins an index, not its first child

- `registry-digest.py` took the first entry of `nerdctl manifest inspect --verbose`, which for an index is a child, so `build-addon-image.sh --addon esp --push` pinned `:latest`'s arm64 manifest and stopped with `has no linux/amd64 child`. An index's own digest now comes from the registry, checked against the bytes and the children nerdctl saw; a single manifest pins as before ([failure](docs/addon-images.md#has-no-linuxamd64-child)).
- The add-on dry run prints the pinned index and each arch's child. `test-registry-digest.sh` drives a loopback registry; six `lib.registry-*` mutants prove it.

## 2026-12-16 — A stale consumer doc-links list becomes a pull request

- The weekly consumer inventory no longer fails when a consumer links a hub page that `consumer-doc-links.txt` does not record. `verify_consumer_inventory.py --doc-links-refresh` writes the list regenerated from every clone, and `linux/scripts/consumer_doc_links_pr.py` opens or updates one pull request from `bot/consumer-doc-links`, or closes it once `develop` is current ([hub pages consumers link](docs/consumer-inventory.md#hub-pages-consumers-link)).
- A consumer link to a page or heading the hub does not have now fails the run and files the integrity issue; it was a warning.
- The pull request job needs the `CONSUMER_INVENTORY_TOKEN` secret: a pull request the workflow token opens starts no checks. Without it the job fails before it pushes.
- `test-consumer-doc-links.sh`, `test-consumer-inventory.sh` and eight new `consumer-inventory.doc-link*` mutants prove it.

## 2026-12-16 — A risky pull request is one that touches a gate, a hook, a workflow or a Dockerfile

- `pr_risk.py` follows the owner's list (decision D1 of the test-tiering plan): a suite or fixture under `linux/scripts/tests/`, `mutations.json`, a `*.census` or an `*.allow` no longer makes a pull request risky. The gate scripts (`linux/scripts/verify*`, `lint-*.sh`, `lib/code-quality.sh`, `docs/scripts/mutation_*.py`) and the harness (`run-tests.sh`, `test-harness.sh`) are named instead, since the old `tests/*` pattern had covered them only by accident. `test-pr-risk.sh` checks both sides, with three new mutants.

## 2026-12-16 — ORT Web's emsdk is pinned and its archives sha256-checked

- `versions.env` pins emsdk for the Media stage's ORT Web build: `ORT_EMSDK_VERSION=4.0.23`, the submodule commit `c0bb220c…`, release `aaa43392…`, node `22.16.0`, and SHA256s of the two linux-x64 archives emsdk installs (owner decision 2026-12-16). Both hashes match an upstream digest: node's `SHASUMS256.txt`, and Google Cloud Storage's MD5 for the release binaries.
- `lib/emsdk-pin.sh` checks the commit, version, release and node, fetches each archive through `download_verified_file`, and runs `emsdk install` with `EMSDK_KEEP_DOWNLOADS=1` behind a refused proxy. `20-fetch.sh` loses its unchecked `emsdk install latest || true` fallback; `40-build-wasm.sh` refuses to start without the pinned SDK and passes `--emsdk_version`.
- `bump_versions.py` gains `spec_ort_emsdk`, held with `ONNXRUNTIME_VERSION`. New suite `test-emsdk-pin.sh`; 16 mutants bite.

## 2026-12-16 — No pull request commits a derived doc number

- A page writes `{derived:<name>}` for a number a gate measures, and the docs build fills it in through `docs/scripts/doc_numbers.py` (decision D8 of the test-tiering plan). The mutation totals, the per-prefix family counts, the hook's fast-slug count and spans and the dead-function census figures are tokens now; `docs/code-quality-gates.md` is a stub whose table `verify_gate_registry.py --print` renders at build time.
- `doc_numbers.py check` fails a page that types one of those numbers instead, or a token that resolves to nothing. The commit hook checks the staged pages and the push hook the tree; `test-doc-numbers.sh --update` turns a typed number into its token.
- The `pre-merge-commit` hook, the merge driver's totals masking and `mutation-gate.md`'s `merge=append-only` line are gone: a merge has no committed number left to refuse.
- `test-doc-numbers.sh` is rewritten around the tool; 12 new mutants, 5 re-pointed, 14 dropped with the code they guarded.

## 2026-12-16 — The mutation manifest is one fragment per target

- `docs/scripts/mutations.json` is split into `docs/scripts/mutations.d/`, one JSON list per target (`linux/scripts/x.sh` → `linux__scripts__x.sh.json`), so two pull requests that guard different files no longer edit the same file (decision D9 of the test-tiering plan). The split is lossless: every id, entry and key order is kept, and each target keeps its recipes' order; only the order across targets is now the fragment names' order.
- `mutation_manifest.py` is the one loader and writer. It refuses a recipe in another target's fragment, an empty fragment, a stray file, and a tree that holds both forms. `--manifest` still takes one file, so consumers' manifests are unchanged, and a revision from before the split still loads (push selection, `source_ci`, the local proofs).
- Every reader moved to it: `verify_mutations.py`, `mutation_push.py`, `merge_mutation_recipes.py`, the gate registry, the pre-commit and pre-merge-commit hooks, `test-doc-numbers.sh`, `seal-mutation-unit.py`, `source_ci` and the `local-proof` tools. The append-only merge driver covers every fragment. The gate registry now credits a gate with the modules its imports import too, so `strict_json.py` stays the mutation gate's.
- New suite `test-mutation-manifest.sh`, with 12 new mutants; 7 recipes re-pointed at the moved text.

## 2026-12-16 — The doc-prose census is one file per page

- `docs/scripts/doc-prose.census` is split into `docs/scripts/doc-prose/`, one file per page (`docs/x.md` → `docs__x.md.census`, the `*` row in `_all-pages.census`), so two pull requests share a census file only when they edit the same page (decision D9 of the test-tiering plan). The split is lossless: the loaded rows are identical, 462 rows in 119 files.
- `verify_doc_prose.py` reads and writes either form: the hub's directory, or a consumer's single `doc-prose.census`, which is unchanged. It refuses a row in another page's file, a stray file and an empty file, and `--write` deletes the file of a page that is gone. `test-doc-prose.sh -k fragments` covers it, with five new mutants.

## 2026-12-16 — Android GenAI reads its ORT from the AAR layout

- The first chain to reach `build-genai-android.sh` (riscv64 autopilot at `d1408c6`) stopped in GenAI's configure: on Android GenAI's `ortlib.cmake` reads `ORT_HOME/headers` and `ORT_HOME/jni/<ABI>`, and the script staged `include/` and `lib/`. `genai_android_stage_ort` now stages the AAR layout for `ANDROID_ABI`; `test-genai-android-ort-layout.sh` checks it, with two mutation entries.

## 2026-12-16 — The Windows complexity gate is green again

- `Invoke-FreeDiskSpace` in `Clear-DiskSpace.ps1` (17) and `Add-SpirvInvariantPosition` in `WindowsSlang.Common.psm1` (26) had grown past the cyclomatic limit of 15, so the nightly's `windows-x64 / lint-and-test` failed. The argument refusals and the SPIR-V instruction split, fact scan and decoration choice are now functions of their own; no limit moved.
- `DiskCleanup.UserScope.Tests.ps1` no longer fails on a host with a live `buildctl` or a long `TEMP`: every run passes `-AllowDuringBuild`, and the report case reads full paths from `-PlanJson` instead of the cut table.

## 2026-12-16 — The consumer inventory files its issue again

- The weekly inventory's report had grown to 90138 characters, past the 65536 an issue body holds, so filing the integrity issue crashed. `linux/scripts/issue_body.py` now writes the body: the checker's `FAIL` lines first, the report cut at a line, and the run that holds it whole.
- The failure it tried to file: consumers had added links to six hub anchors that `consumer-doc-links.txt` did not record. The list is regenerated from every family consumer's `develop`.

## 2026-12-16 — The docs-links gate reads BACKLOG.md

- The site renders `BACKLOG.md`, but the source gate `verify_doc_links.py` did not read it. Its moved-section links therefore failed only in the site build, after the merge. The gate now reads it, and two cross-repository section names in it are written out in words.

## 2026-12-16 — `:latest-esp` installs Xtensa Rust 1.100.0.0

- `ESP_RUST_TOOLCHAIN_VERSION` goes from 1.97.0.0 to 1.100.0.0, by owner decision: the esp-hal crates a firmware
  lock now resolves (esp-sync 0.4, xtensa-lx-rt 0.24) need Rust 1.100. The SBOM and both licence pages follow.

## 2026-12-16 — the rocm image's ORT and MIGraphX plugin name no image path on their run path

- OrchestrANT's AMD bundle failed: the byte-graded chain ORT searched ORT's build tree for `libdnnl.so.3`, and the
  plugin searched `/opt/rocm`. The DNNL staging now points those entries at `$ORIGIN`; the plugin links no RUNPATH.

## 2026-12-16 — Renovate clones submodules for every repository

- The shared preset (`default.json`) sets `cloneSubmodules`, by owner decision: a consumer lock that reads a package by path from a submodule (OmniAccelerANT's `pubspec.lock` from ANThology, its firmware `Cargo.lock` files from OxidANT) failed Renovate's artifact update without it. The hub's own `.github/renovate.json` drops its copy and takes the preset's.
- `test-renovate-submodule-locks.sh` asserts the preset clones; the `renovate.hub-clones-the-docs-submodule` mutant now removes the preset's line.

## 2026-12-16 — A risky pull request merges only after its preflight ran

- Three pull requests merged red the night before: their base predated the commit that runs `preflight` on a pull request, so it showed as skipped. `linux/scripts/pr_risk.py` now holds the risky path set: Dockerfiles, hooks, gates, script tests, quality lists and workflows.
- `PR verdict` diffs the base. On a risky pull request it requires `preflight` and `pr-mutations` to succeed, and a diff it cannot take counts as risky ([risky pull requests](docs/ci-build-triggers.md#risky-pull-requests)).
- `test-pr-risk.sh` and nine `linux-lane.pr-risk-*`/`pr-verdict-*` mutants prove it.
- Develop's red gates on the way: `lib/clone-eol.sh` sources `log-bootstrap.sh`, two Python scripts get the executable bit their shebang needs, and the cmake-format uv export follows the PyYAML 6.0.5 lock.

## 2026-12-16 — The hub's sccache caches em++ behind the launcher

- `shared/upstream/sccache/patches/0003-emcc-launcher-detection.patch`: with the launcher in front of em++, sccache probed it with `em++ -E`, whose `EM_COMPILER_WRAPPER` sccache inherited the server's `SCCACHE_START_SERVER=1` and exited, so every ORT Web compile failed with `Compiler not supported: ""` and the bypass gate failed media. The detection probes now drop the server's two start-up variables. emcc and em++ key as clang with a version naming clang and Emscripten, `-s NAME=VALUE` is an argument rather than a second input, and `EMCC_CFLAGS` and `EMCC_STRICT` are hashed. No upstream change covered either part; the upstream text is drafted, not filed.
- The CMake launcher stays in front of em++; PR #837's unset is not taken. `sccache-launcher.sh` clears `EM_COMPILER_WRAPPER` for an emcc or em++ it wraps; emcc's link-time system-library builds keep the wrapper. With both layers on one server, ORT Web's `-j32` build deadlocked at 676 executed requests: the em++ compiles held all 32 server job tokens while their inner clang calls waited for one. On a small project the nested layer only stored each object twice. Measured on the small project below, with a fresh emscripten cache and a warm sccache: 21.8 s without the wrapper, 17.6 s with it (122 system-library hits), 32.2 s with `EMCC_BATCH_BUILD=0` (1347 hits), so batching stays on.
- `SCCACHE_BUILD_ID` and `SCCACHE_LINUX_VERSION` move to `0.21.0-3d067ce-iwithsysroot-plainasm-emcc`.
- `sccache-release.yml` (run 49811918270) published `sccache-v0.21.0-3d067ce-iwithsysroot-plainasm-emcc` with `--latest=false`, and the three Linux sha256 pins move to its archives, each checked against `SHA256SUMS` and fetched again by the installer's URL; the x86_64 binary prints `sccache 0.21.0+3d067ce.iwithsysroot.plainasm.emcc` and passes the small emcmake project (3 hits warm, no unsupported compiler).
- Tests: seven sccache library tests in the patch (757 pass), `test-sccache-hub-build.sh` checks the fix is in `0003`, `test-sccache-launcher.sh` the cleared wrapper, `test-onnx-wasm-passes.sh` that every pass keeps the CMake launcher. Four new mutants, four re-pointed.
- Proven here with emsdk 4.0.23: a CMake project of two library sources, one with `-s DISABLE_EXCEPTION_CATCHING=0`, and an executable failed every em++ compile behind the launcher on the two-patch build; with `0003` its 3 compiles miss, then hit. ORT Web 1.31.1's pass-1 configure plus `onnxruntime_common` and `onnxruntime_mlas`, each pass on a fresh build tree and emscripten cache, through the hub launcher: the two-patch build bypassed the cache on all 290 em++ compiles of each pass; with `0003`, 410 misses cold and 410 hits warm, no bypass, and the warm pass took 164 s instead of 268 s. 158 batched system-library calls stay not cacheable either way.

## 2026-12-16 — Batch 2: five branches merged onto develop

- Merged: `run-in-ci-image.sh` runs as the image user, `FRESH_RUN_ID` replaces `--no-cache` over cache mounts (`no-cache-guard`), the `crlf-blobs` commit gate, the pre-push range from develop's merge-base, and `family-run.sh`.
- `preflight.sh` quotes 52 slugs. `no-cache-guard` joins the commit hook's fast slugs; `crlf-blobs` stays the hook's staged-only block, as its branch built it.
- The pre-push hook keeps develop's deletion-only exit and log trap, and takes the merge-base range; its suite asserts both.
- `gpu_source_profile.py` re-pins `Dockerfile.amd` and `Dockerfile.package`: they differ from develop only by the `ARG FRESH_RUN_ID` lines and their one-line comment.
- `test-precommit-hook.sh` moves the stub exit choice into `_rc_if`, so `_abort_rig` is back under the complexity limit.
- Merge fallout: four `lib.windows-module-view-arch-*` mutants re-point past `ARG FRESH_RUN_ID`, the revived `lib.sccache-launcher-plain-asm-only-s` goes again, the Windows torch app golden gains `ARG FRESH_RUN_ID`, the `build-cross-chain.sh` help receipt gains `--disk-check`, `test-git-hooks-check.sh` copies `lib/clone-eol.sh` into its hub, and the staged-shell span reads `:179-196`.

## 2026-12-16 — The 2026-12-15 batch passes the gates develop's merge broke

- `lib/git-hooks-check.sh` and `lib/needs-verdict.sh` source `log-bootstrap.sh`, as every `lib/` module must; the verdict jobs' sparse checkouts carry it.
- `pester-lane` gets its row in the slug table of `cross-build-verification.md`.
- `merge_append_only.py` and `test-merge-append-only.sh` pass the full ruff ruleset and the type check.
- Two develop gaps: the nvidia `cuda-repo-cleanup` RUN and the slim package RUN mount `platform.sh` beside `ubuntu-mirror.sh`, and the slim RUN mounts the `asset_mirror` secret (`test-layer-order`, `test-asset-mirror`); the `Dockerfile.package` pin in `gpu_source_profile.py` follows the 48G cache cap.

## 2026-12-16 — The Linux family run: :latest, nvidia, rocm in a row

- Owner decision 2026-12-16: one command builds the Linux image family, and each variant uploads while the next builds, as `Invoke-BkVariantChain.ps1` does on Windows. No commit-watching loop.
- `family-run.sh` drives `chain-latest.sh --run` once per variant in one user unit. `CROSS_RUNTIME_DEFER_PUBLISH=1` keeps the gated wrappers local; the upload pins their digests, runs the image-env gate, pushes them and publishes the index. A build starts beside an upload only when the new `build-cross-chain.sh --disk-check` passes; the index step shares a lock with the builds. `--from-variant`, `--no-push`, `--dry-run`, `make family-run`.
- `chain-latest.sh` gains `CHAIN_PUSH` and `--prepare`; the autopilot's image-env gate moves to `runtime_image_env_gate`.
- `test-family-run.sh` (stub builds, pushes and index; the real `--disk-check`), new cases in `test-chain-latest.sh` and `test-gpu-variant.sh`, `lib.family-run-*` mutants; [`linux-cross-builds.md` § The family run](docs/linux-cross-builds.md#the-family-run).

## 2026-12-15 — The cross chain pushes only with `--push`

- A dev host started `build-cross-chain.sh --target-arches arm64 --to-stage runtime` without `--no-push`; it would have pushed stage tags to ghcr and was stopped in time. Pushing was the default.
- A build run now names `--push` or `--no-push` (or `CROSS_NO_PUSH=1`), or stops before it builds; both together stop too. `--describe-chain` and `--verify-chain` need neither. `--push` keeps the old default byte for byte. No CI workflow runs the chain, so CI is unchanged.
- Callers: `chain-latest.sh` passes `--push`, the autopilot already passes `--no-push`, `make cross-build`/`cross-stage` take `CHAIN_PUSH`. No consumer calls the chain.
- `test-chain-push-optin.sh` (real entry point, dry runs), seven mutants (`lib.chain-push-*`, `lib.chain-latest-opts-in-push`); [`linux-cross-builds.md` § Push and publish rules](docs/linux-cross-builds.md#push-and-publish-rules).

## 2026-12-16 — `run-in-ci-image.sh` gives CI's verdicts

- Under a rootless engine the command runs as the image's user, as CI does, on a copy of the checkout. Files the run writes go back by ctime ([how](docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image)). Running as root, the renovate refusal cases, `test-uv-lock-in-image` and `test-proof-workflows` passed CI and failed here, and the `lib.packaging-execution-*` mutants survived.
- The S3 level is off unless `KATAGLYPHIS_SCCACHE_S3=on` or `--secret-file` asks for it. CI has none, and the server the runner started failed `test-cache-readiness`.
- The runner pulls when the registry's manifest no longer names the local digest, and the start line names that digest.
- Still red in the image, green on CI's bare runner: suites that see the image's environment, tools or `/opt/scripts` (`test-gpu-variant` through `TARGET_ARCH`, `test-sudo-policy`, `test-download-loader`, `test-uv-cache-seed`, `test-uv-chain-ort`, `test-security-audit`, `test-fixture-tool-portability`), and `test-appimage-inspect`, which needs squashfs-tools.

## 2026-12-16 — The hub's docs site publishes again

- Five links in `BACKLOG.md` named sections that had moved to `linux-cross-failures.md` and `windows-build-matrix.md`. The built-site link gate refused the site, so nothing was published.

## 2026-12-16 — Two image steps mount what their apt retry needs

- `Dockerfile.slim` and `Dockerfile.nvidia` mounted `ubuntu-mirror.sh` without `platform.sh`, so `is_truthy` was undefined there and the fast-mirror switch did nothing. `test-layer-order.sh` is green again, and with it four mutation entries of the nightly.

## 2026-12-16 — The mutation gate runs in twelve shards

- Shards 4 and 5 of nine hit their 30-minute limit in nightly run 49778992787; shard 5 had proved 1,119 of its 1,124 entries. Five others took 27 to 29 minutes. `linux-x64.yml` now splits the same plan twelve ways, which brings a job back under the 24 minutes [the gate's page](docs/mutation-gate.md#the-shard-plan) asks for.

## 2026-12-16 — The launcher drops its plain-assembler waiver

- The hub's sccache no longer adds the colour flag to a plain `.s` compile (patch `0002`), so `sccache-launcher.sh` loses `_plain_asm_clang` and its `-Wno-unused-command-line-argument`. Its four launcher cases and three mutants go with it. ORT Web stays mandatory on amd64.

## 2026-12-16 — One docs structure, one versioning rule, a release badge

- **One versioning rule, and the newest release in every README** ([versioning](docs/versioning.md)): tag `v<version>`,
  title `<repository> <version>`, notes from the CHANGELOG. `readme_badge_table.py` writes the badge, so each consumer runs
  it with `--write` when it takes this hub. `release-publish.yml` takes `source-only: true` for a repository without packages.
- `stage_markdown_site.py --beside` writes the start page, the sidebar and the project pages next to the Sphinx
  sources a repository tracks. `docs-build.sh`, `ci_build_docs.sh` and the hub's `build-docs.sh` call it; a site
  that tracks an index page keeps it. The hub's hand-kept `docs/index.rst` is gone: `docs/INDEX.md` groups its sidebar.
- `lib/graphviz-page.py` writes the page of Doxygen's graphs, in place of a copy in each C++ repository.
- Four links in `BACKLOG.md` named sections that had moved to another page.
- The markdown builder now lays out the whole site from the README: cards from its documentation table, a sidebar
  in the table's order under Guides, Reference and Project, and no link from the start page to itself. A repository
  with an API needs no docs code of its own any more (`api: rustdoc` or `api: dartdoc`).
- A Markdown file nobody links to is no page. Images outside `images/` and HTML images are published. A `# comment`
  in a code block no longer counts as the README's title, which kept AssetANT's logo and header on the page.
- New page: [docs-site-structure.md](docs/docs-site-structure.md).
- `docs-site.sh build <site>` puts the docs theme's family menu on every dartdoc and rustdoc page (OxidANT,
  OmniAccelerANT, ANThology, jotrockenmitlocken). Until now only Sphinx sites had it. The new
  `lib/docs-family-menu.py` renders the theme's own template, so the list of sites stays in `family.json`.
- The menu's files sit once in `kataglyphis-family/`; a page gets one link and one script tag. Checked on real pages
  of both generators at 1300 and 400 px; `check-docs-sidebars.js` finds every toggle free.
- **`flutter-web-isolated.htaccess` sets `FileETag None`.** OmniAccelerANT's `/app/` sent its 1.7 MB `main.dart.wasm` again on every visit: Apache adds `-gzip` to the ETag and then never matches it. By date the answer is a 304.
- **`05-frameworks/flutter/version-web-build.py`**, from jotrockenmitlocken: each file a web build starts from gets its hash into its address, because `flutter-web.htaccess` lets a browser keep `.js` and `.wasm` for a year. [How to use it](linux/webserver/README.md#versioned-addresses-for-a-web-build).
- `shared/web/README.md` names the Kataglyphis greens. White on the old mint had a contrast of 1.4 on the cookie button.
- `test-version-web-build.sh` is new and `test-flutter-web-isolated-htaccess.sh` gains a case; four mutations.

## 2026-12-16 — The PythonCiBuild and PythonWheel.Suite suites pass on Linux too

- `PythonCiBuild` passed 1 of 5 cases on Linux and `PythonWheel.Suite` 2 of 6: the fake uv printed a `python.cmd`, `PATH` was joined with `;`, and expected paths were `\`-joined.
- `New-PythonCiFixtureTools` hands each uv body `$FakePython`, the python shim `New-FakeToolShim -PassThru` wrote. The suites join `PATH` with `[IO.Path]::PathSeparator` and build expected paths with `Join-Path`.
- Off Windows the wheel suite's fake `uv venv` links the `Scripts\python.exe` a Windows venv has to the venv's `bin/python`, so the driver's GIL refusal still runs end to end.
- `Sync-UvChainOpenCv` (`WindowsUv.Common`) probes its `C:\temp\cpython` default with `[IO.Path]::Join`: `Join-Path` threw on a missing `C:` drive off Windows. On Windows the probed path is the same.
- `code-dupes.allow` drops the `PythonWheel.Suite` / `Rocm.LlamaCpp` row: the pair now shares 7 shingles, under the threshold of 10.
- `cross-build-verification.md` quotes 48 preflight slugs, `doc-moves` included; the doc-moves merge had kept 47.

## 2026-12-16 — The mutation gate's mirrors move off the RAM-backed /tmp

- Three pushes failed with `No space left on device`: the pre-push gate copied about 32 mirrors of the tree into `/tmp`, tmpfs on the build host, and 116 abandoned `mutation-gate-*` dirs (4.6 GB) sat beside them. They came in whole runs: on SIGTERM the gate's thread pool joined shards that kept draining the queue, so the stop timeout's SIGKILL skipped the `finally` that removes the mirrors.
- `mutation_workspace.py` puts each run's dir under `KATAGLYPHIS_SCRATCH_DIR`, by default `~/.cache/kataglyphis/scratch`, holds a `.lock` in it for the run's lifetime, and first reaps this user's `mutation-gate-*` dirs older than 6 h that no live run holds, in the scratch and in the temp dir. `verify_mutations.py` empties the queue and kills running tests before the pool joins, and refuses before copying when one mirror does not fit a quarter of the scratch's free space.
- The pre-push hook runs no check for a push that only deletes refs, and removes its logs in an `EXIT` trap.
- `test-mutation-workspaces.sh` and `test-prepush-hook.sh` cover each part; ten new mutants (`mutations.scratch-*`, `mutations.push-delete-only-skips-gates`, `mutations.push-mixed-runs-gates`, `mutations.push-logs-removed-on-exit`), and `mutations.workspace-cleanup` and `mutations.push-stale-check-aborts` re-anchored. [`mutation-gate.md` § The mirrors live on disk](docs/mutation-gate.md#the-mirrors-live-on-disk).

## 2026-12-15 — A moved docs page that consumers link leaves a stub for 90 days

- A page that `consumer-doc-links.txt` names keeps a stub at its old path when it is renamed or deleted. The first line is `<!-- moved-to: <page>.md; until: <date> -->`, the body links the new page, and every anchor the list records stays as an `<a id>`. A page the list does not name may go without one.
- `doc-links` already fails when a listed page or anchor is gone; its finding now points at the stub rule. The new preflight and commit-hook gate `doc-moves` (`docs/scripts/verify_doc_moves.py`) checks each stub: its marker parses, its target is a live page that it links, and its date has not passed and lies at most 90 days ahead. An expired stub names the consumers the list still records.
- The 90 days are never extended. No stub ships now: no consumer links `rancher-desktop-linux-containers.md` any more.
- 12 `test-doc-moves.sh` cases, 13 mutants (`doc-moves.*`) and `doc-links.consumer-hint-names-stub-rule`; [`writing-docs.md` § Moving or deleting a page](docs/writing-docs.md#moving-or-deleting-a-page).

## 2026-12-16 — The hub's sccache carries the plain-assembler colour fix

- `shared/upstream/sccache/patches/0002-plainasm-no-diagnostics-color.patch` (mozilla/sccache#3124): sccache no longer appends `-fdiagnostics-color=always` to a plain assembler compile unless the user asked for colour. clang leaves the flag unused on a `.s`, and emcc's `-Werror` system-library builds failed on it.
- `SCCACHE_BUILD_ID` and `SCCACHE_LINUX_VERSION` move to `0.21.0-3d067ce-iwithsysroot-plainasm`, one label word per patch in `git am` order; `install-sccache.sh` takes an id with several label words.
- `test-sccache-hub-build.sh` holds the id's label words to the patch list and checks the fix is in `0002`; `test-install-sccache.sh` loads a two-word id. Four new mutants, two re-pointed.
- `sccache-release.yml` published `sccache-v0.21.0-3d067ce-iwithsysroot-plainasm`, and the three Linux sha256 pins move to its archives.
- Proven here: both patches apply with `git am` on `v0.21.0`, 750 library tests pass, and ORT Web's wasm configure through the patched binary, without the launcher's waiver, finds Threads and Iconv. The released x86_64 archive matches its `SHA256SUMS`, prints `0.21.0+3d067ce.iwithsysroot.plainasm`, and compiles a plain `.s` under `clang -Werror`, a hit the second time.

## 2026-12-15 — Build problems and what fixed them

Every problem of the 2026-12-15 build day, as symptom → cause → fix. This section is an index: where a fix PR wrote its own dated entry below, the line names that entry instead of repeating it, and the failure page that owns the technical story is linked.

1. arm64 media red with `/opt/armnn not found`. Arm NN's CMake stopped with `source_group missing source group name`, and an EXIT trap swallowed its exit code, so the RUN showed DONE. Fix: in progress in the Windows session, not yet a PR.
2. riscv64 libcamera link: `ld.lld: /usr/local/lib/libpython3.15.so is incompatible with elf64-littleriscv`. `PKG_CONFIG_PATH` names the build host's pkg-config dir and is searched before `PKG_CONFIG_LIBDIR`; the 2026-12-11 fix had reordered the wrong list. Fix: #800 (entry "The riscv64 libcamera binding takes the target python .pc from PKG_CONFIG_PATH"); [failure entry](docs/linux-cross-failures.md#ldlld--usrlocalliblibpython315so-is-incompatible-with-elf64-littleriscv).
3. amd64 android red: `File has unexpected size … Mirror sync in progress?`. An Ubuntu mirror mid-sync, and `Acquire::Retries` does not retry a size mismatch. Fix: #794 (`apt_update_retry`), then #803 routes every image-build `apt-get update` through it and adds the `apt-update-retry` gate; [failure entry](docs/linux-cross-failures.md#apt-get-update-fails-with-mirror-sync-in-progress).
4. Free disk fell to 3 GB during media, and `disk-guard.sh` logged `write error: Broken pipe`. The guard ran only after a stage, against a fixed floor; the pipe was `head -1` closing early inside a systemd unit, which ignores SIGPIPE. Fix: #802, a pre-stage gate that reclaims to the stage's measured peak ([§ 3.2.3](docs/build-cache-tiers.md#323-the-pre-stage-gate-aims-at-the-measured-need)) and a listing read whole ([failure entry](docs/linux-cross-failures.md#disk-guardsh-write-error-broken-pipe-in-a-chain-run-as-a-systemd-unit)).
5. sccache `Cache errors` and "ran without the cache" in green media steps. They were failed configure checks and meson queries, counted as bypasses; no cache entry was lost. Fix: #801, a bypass is an object built without the cache and fails the step (entry "An object built without sccache fails the step"; [what counts](docs/build-cache-tiers.md#what-counts-as-a-bypass)).
6. sccache `cache full (29450 of 30720 MiB)`, 13 hits in 763 requests. The amd64 working set outgrew the 30G cap, and LRU evicted the build's own first entries. Fix: #806, the cap is 48G on every Linux arch (entry "The compiler cache cap is 48G on every Linux arch"; [why a full cache misses](docs/build-cache-tiers.md#a-full-cache-that-misses-is-a-cap-below-the-working-set)).
7. ORT Web silently missing from the amd64 image. `build-onnxruntime.sh` treated it as optional and only warned; its configure failed because sccache 0.21 adds `-fdiagnostics-color=always`, which clang rejects as unused on a plain `.s` under emcc's `-Werror`. Fix: #810 makes it mandatory on amd64 and adds the launcher workaround (entry "ORT Web builds through sccache and is mandatory on amd64"; [failure entry](docs/linux-cross-failures.md#ort-web-missing-from-the-amd64-image-emccs-configure-says-could-not-find-iconv)). #808, the same fix, was closed as superseded. Upstream mozilla/sccache#3124 is a draft; a hub sccache patch and release are in progress.
8. Develop-red issue #592 (the ORT-WEB-STAGE schema receipt) keeps consumer PRs red. It clears when `:latest` is republished with ORT Web; still open.
9. Consumer lint red after hub page renames: #745 renamed `rancher-desktop-linux-containers.md`, and consumers linked the old name. Fix: OxidANT #111, BeschleunigerBallett #87 and a consumer sweep; the guard #799 keeps every hub page and heading a consumer links ([the list](docs/consumer-inventory.md#hub-pages-consumers-link)). Five consumers had their dead anchors fixed on 2026-12-16; stubs for moved pages are in review.
10. android LiteRT red: Samsung AI LiteCore v1.2.0 answers HTTP 403, even logged in, and the stage called it a checksum mismatch. Fix: #814, the `LITERT_SAMSUNG_DISPATCH` switch, off by owner exception, and a message that names the download or the checksum (entry "LiteRT's Samsung Exynos dispatch is off"; [failure entry](docs/linux-cross-failures.md#android-litert-headers-do-not-match-litecore_sha256-after-an-http-403)).
11. A red chain's stage logs were lost when the autopilot reaped its worktree. Fix: #777 archives them first ([the autopilot](docs/linux-cross-builds.md#the-chain-autopilot)); the runner was refreshed late, so one more red run lost its logs.
12. The hub pre-push hook ran the full gates on a branch deletion and blocked it. Workaround: delete through `gh api -X DELETE`. Fix: entry "The mutation gate's mirrors move off the RAM-backed /tmp".
13. The pre-push mutation gate filled the RAM-backed `/tmp` (`No space left on device`) and left 116 scratch dirs. Fix: in progress.
14. Develop's commit hooks red after #811: `comment-size` in `TestHarness.psm1` and a `code-dupes` pair. Fix: e3186f0e7 on develop (entry "The comment-size and code-dupes gates pass again after #811").
15. hadolint SC2283 in `windows/Dockerfile.toolchain-builder`. Fix: #796.
16. Stale derived mutant totals in `docs/mutation-gate.md` blocked pushes. Fix: 39c8412f9, #800's second commit.
17. The image pins `protobuf<7` in `assemble-torch-app.sh`, which blocks ModelANT's protobuf 7 update. Fix: a family move to protobuf 7 is in review.
18. WSL traps on the Windows arm64 runner: the buildkit unit was not enabled, the distro shut down when idle, and iptables was missing. Fix: in progress in the Windows session, not yet a PR.
19. Repeated merge conflicts on `CHANGELOG.md`, the census and derived files between parallel PRs. Fix: merge drivers for appended entries, in review.

Process lessons for the repo: a step that warns and stays green hid ORT Web's absence for two runs, so a component an arch must ship fails its step. An EXIT trap must keep the failing status, or a red RUN reads DONE. A red chain's logs must outlive its worktree, and a fixed runner must be refreshed before the next run. A pipeline that closes early behaves differently under systemd, where SIGPIPE is ignored.

## 2026-12-16 — No hub build passes `--no-cache` over a cache mount

- BuildKit 0.35 resets every cache mount a `--no-cache` build touches; the sccache seed emptied the
  chain's `sccache-amd64` and `sccache-arm64` that way. An audit found the same flag in `NO_CACHE=1`
  (`cross-stage-build.sh`), `RUNTIME_NO_CACHE=1` (the package, wrapper and wheels-export builds),
  `Build-Buildkit.ps1 -NoCache`/`-NoCacheStage` and `Test-CudaCache.ps1`.
- Each now re-runs on a per-run `FRESH_RUN_ID` build arg where the Dockerfile has a cache mount
  (`append_fresh_run_args`, `Get-BkFreshRunArguments`) and keeps the flag where it has none.
  Every cache-mount Dockerfile declares `ARG FRESH_RUN_ID` without a default, so a normal build keys
  nothing new. The CUDA cache probe takes a `PROBE_NONCE` instead.
- New preflight gate `no-cache-guard` (commit hook's fast set) fails the flag over a cache-mount
  Dockerfile or one it cannot name, and a cache-mount stage without the ARG. 29 new mutants.

## 2026-12-15 — The app venv's protobuf moves to 7.37.0, at a pin

- Owner decision: the family moves to protobuf 7. `assemble-torch-app.sh` installed `protobuf>=6,<7` beside a chain ORT wheel, which would pull OrchestrANT's locked 7.37.0 back to 6 and fail a consumer's exact image-lock check.
- It now installs `protobuf==${PY_PROTOBUF_VERSION}`; the pin lives in `tool-pins.env`, because only the torch stage reads it, and `setup-torch-venv.sh` exports it or stops. `t_export_pins` also reads `tool-pins.env`.
- `test-reconcile-local-wheels.sh` holds the install to the pin and the export; three new mutants (`wheels.protobuf-at-pin`, `wheels.protobuf-pin-*`), one re-anchored. The next runtime build proves the image; [`riscv64-venv-parity.md`](docs/riscv64-venv-parity.md#optuna).

## 2026-12-16 — The `:latest-android` add-on forwards `LITERT_SAMSUNG_DISPATCH`

- `Dockerfile.android-addon` copies the litert android scripts but declared no switch, so `build-android.sh` in the add-on failed with `LITERT_SAMSUNG_DISPATCH is not 0 or 1`. It now declares the ARG and forwards it as an ENV; `build-addon-image.sh` already passes it through `append_version_build_args` (owner decision).
- `test-litecore-pin.sh` derives every 0/1 `versions.env` switch the litert android scripts read and requires its ARG and ENV in both android Dockerfiles; mutant `android-env.addon-samsung-switch-dropped`. [`qnn-linux.md` § The Samsung Exynos dispatch is off](docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off).

## 2026-12-15 — LiteRT's Samsung Exynos dispatch is off (owner exception)

- The amd64 chain failed at `Dockerfile.android` `[android-litert 2/2]`: Samsung's portal answers HTTP 403 for AI LiteCore v1.2.0, even to the owner logged in, and neither this host nor the asset mirror holds a copy. The stage then reported the 403 as `headers do not match LITECORE_SHA256`.
- `LITERT_SAMSUNG_DISPATCH=0` in `versions.env`, forwarded by `Dockerfile.android`: the new `litert-samsung-dispatch.sh` skips the fetch, configures `LITERT_ENABLE_SAMSUNG=OFF` with a stub header dir, patches upstream's force-enable to `if(FALSE)` through `litert-vendors-patch.sh`, now the one owner of that patch for the QAIRT guard too, and logs an INFO line. At 1 the fetch is unchanged and fatal on failure, and the message now says whether the download or the checksum failed. After configure, the stage checks that the build graph holds `libLiteRtDispatch_Samsung.so` exactly when the switch is 1.
- `test-litecore-pin.sh` drives the helper with a stubbed fetch (switch 0, a 403, a checksum mismatch, a good archive, an unset switch, the configure check); six new mutants (`lib.litert-samsung-*`) and `lib.litecore-verified-download` re-anchored. [`qnn-linux.md` § The Samsung Exynos dispatch is off](docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off); the re-enable item is in `BACKLOG.md`.

## 2026-12-15 — The comment-size and code-dupes gates pass again after #811

- `TestHarness.psm1` loses the stale two-line comment above `New-TestToolShim`; its why, the colon split under `pwsh -File`, stays in the one line left.
- `WindowsWslc.Maintenance.Tests.ps1` writes its session disks with `Write-TestFileTree`, the shared fixture helper, instead of a copied directory loop.
- The `packaging.ort-loader-resolved-root` mutant finds the joined `if` that #812 left in `verify_ort_loader_trace.py`, so the pre-push staleness check passes again.

## 2026-12-16 — A commit cannot turn an LF file CRLF, and agent clones are LF

- On 2026-12-15 a commit from a `core.autocrlf=true` Windows clone stored `docs/scripts/mutations.json` and `linux/scripts/tests/binfmt-probe-receipts.json` as CRLF (89,000 lines). The same clones gave the hooks false mutant survivors and broke an extension-less fixture's shebang.
- New preflight slug `crlf-blobs` (`linux/scripts/verify_blob_eol.py`): a text blob that carries CR where its base blob is LF fails. It grades committed blobs, so Linux CI gives the Windows verdict. Preflight grades `HEAD` against its merge-base with `origin/develop`, or against `HEAD^1` on develop; no base at all exits 2. The pre-commit hook runs it with `--staged`, over the staged files only, through the commit's own index. `-text`, `eol=crlf`, binary and new files pass; a base that already had CR passes. `linux-x64.yml`'s preflight checkout fetches two commits for the parent.
- `linux/scripts/lib/clone-eol.sh` tells a CRLF checkout by its bytes as well as its config. `dev-doctor.sh` reports it as stale; `run-in-ci-image.sh` warns before it mounts such a clone from a Windows drive. Agent clones on Windows use `git -c core.autocrlf=false clone`, then `git config core.autocrlf false`; the global config stays as it is.
- `test-blob-eol.sh` (new), `test-precommit-hook.sh`, `test-dev-doctor.sh` and `test-run-in-ci-image-wsl.sh` cover it; 20 mutants (`crlf-blobs.*`, `host.clone-eol-*`, `host.run-image-eol-*`). [`line-endings.md`](docs/line-endings.md) is the new page.

## 2026-12-15 — The pre-push hook counts a branch from develop's merge-base

- A branch that merged `origin/develop` was graded from its old remote tip, so the range held every develop commit the merge brought in: 265 entries selected, 166 failures, all develop's. A clone made from a worktree had no `origin/develop` and fell back to `origin/main`, about 3,500 entries.
- Every ref but `develop` now counts from `origin/develop...<local>`, the PR check's range. A missing `origin/develop` is fetched; if the fetch fails the push stops. `origin/main` is never the base.
- `test-mutation-push.sh` pushes a branch that merged a red develop entry, and a clone without `origin/develop`, through the real hook; `test-prepush-hook.sh` pins the ranges. Five mutants (`mutations.push-branch-counts-from-develop`, `-missing-develop-*`, `-no-base-stops`, `-every-ref-from-develop`); `mutations.push-new-ref-counts-from-develop` re-pointed. [`mutation-gate.md` § The pre-push hook](docs/mutation-gate.md#the-pre-push-hook).

## 2026-12-15 — `python-static --strict` reports no ruff finding

- The nine findings the strict report listed are fixed: three import blocks sorted (I001), four `noqa: E402` that no gate enables removed (RUF100), `Pattern` from `re` (UP035) and one nested `if` joined (SIM102). No behaviour changes.
- Headings in this file that had lost their blank line get it back.

## 2026-12-15 — Three Windows-flavoured suites pass on Linux too

- `WindowsWslc.Maintenance`, `WindowsSlang.Common` and `CrossBundle.Common` failed 15 cases on Linux, all in their fixtures: `.cmd` fakes, `\`-joined paths and two Win32-only calls.
- `New-FakeToolShim` writes an executable sh shim off Windows (`-PassThru` returns its path); the new `New-TestPwshTool` makes a fake native command from a pwsh body. The slangc, cmake and wslc fakes use them.
- Expected paths come from `Join-Path`, which is what the modules build. `Enable-WslcSparseDisk` calls `fsutil` through the new private `Set-WslcSparseFlag`; the suite mocks it and `Get-FileAllocatedBytes`. A real fsutil and `GetCompressedFileSizeW` are no longer exercised by the suite.
- The Wslc suite drops its `runs on the Windows lane` marker, so its 14 mutants run on the Linux shards.

## 2026-12-15 — The compiler cache cap is 48G on every Linux arch

- `buildctl du` showed the `sccache-amd64` mount full at 32.4 GB; the amd64 media log at develop `5a479554e` warned `cache full (29450 of 30720 MiB)`, and opencv (1306) and the ROCm torch wheelhouse (467) missed on objects LRU had evicted, which the run at `4601580fe` hit again. riscv64 used 8.4 GB, arm64 5.4 GB.
- `CCACHE_MAXSIZE` and `SCCACHE_CACHE_SIZE` move from 30G to 48G in `Dockerfile.base` (ENV and `config.toml`), `Dockerfile.package` and the Hailo `RUN`; `compiler-cache.sh`'s defaults move from 10G to 48G and own the value, and `base-image.sh`'s fallback follows. The `Dockerfile.base` edit rebuilds the whole chain once.
- `test-compiler-cache.sh` pins base's ENV, its `config.toml` size and `base-image.sh`'s fallback to the library; three mutants (`sccache.cap-*`); [`build-cache-tiers.md` § The compiler cache cap](docs/build-cache-tiers.md#the-compiler-cache-cap).

## 2026-12-15 — ORT Web builds through sccache and is mandatory on amd64

- The amd64 media runs at develop `5a479554e` and `4601580fe` shipped without ORT Web: every emcc configure probe of the WASM build failed (`Could NOT find Iconv`), and the step only warned. Cause: on a cold emscripten cache emcc builds its system libraries with `-Werror`, and sccache 0.21 appends `-fdiagnostics-color=always`, which clang leaves unused on a plain `.s` input (`emscripten_tempret.s`).
- `sccache-launcher.sh` adds `-Wno-unused-command-line-argument` to a clang call with a `.s` input. `ort_web_require_on_amd64` makes ORT Web mandatory on amd64 and refuses `ORT_WEB_REQUIRED=0` there; the delivery check runs on every amd64 media build.
- Proven in a CPU-limited container from the sdk image with emsdk 4.0.23: the cold-cache configure failed before and found Threads and Iconv after, with no compilation failure in sccache. The next amd64 chain proves the full WASM build. Four launcher cases, three cache-driver cases; nine new mutants and two re-anchored ones.

## 2026-12-15 — Pins: ruff 0.17.6 → 0.17.7

- `RUFF_VERSION` in `tool-pins.env` and the quality project's `"ruff==0.17.7"`, re-locked with the pinned uv 0.13.7;
  the SBOM row and both licence footers are regenerated.
- 0.17.7 reports nothing 0.17.6 did not: the full-ruleset sweep of `lint-python.sh` stays clean on all tracked files,
  and `python-static.sh --strict` lists the same nine Ruff findings on both versions.
- The consumers' copies follow in their own repos, or the consumer-pins gate fails there: OrchestrANT's
  `pyproject.toml` and ruff-pre-commit `rev:`, DocumANTation's `pyproject.toml`.

## 2026-12-15 — A clone without git hooks is named before it commits

- Subagent clones had no `core.hooksPath`, so their commits and pushes ran no gate, and nothing said so. A clone does not inherit the setting `make hooks` writes.
- `lib/git-hooks-check.sh` finds the hooks git would run (`core.hooksPath`, else the common `.git/hooks`) and looks for an executable `pre-commit`. `run-in-ci-image.sh` and `preflight.sh` refuse a hub clone without one and print the `git config` line; `run-in-ci-image.sh` on a consumer root warns once, as `run-lint-gates.sh` does. CI (`CI` set), the CI image container and a root that is no clone skip the check.
- `test-git-hooks-check.sh` (a copied hub over a fake engine, a consumer clone, the helper), nine mutants (`host.hooks-*`, `host.run-image-hooks-*`); [`gate-operations.md` § Where the gates run](docs/gate-operations.md#where-the-gates-run).

## 2026-12-15 — The riscv64 libcamera binding takes the target python .pc from PKG_CONFIG_PATH

- The riscv64 media stage of the develop chain failed again in libcamera: `ld.lld: error: /usr/local/lib/libpython3.15.so is incompatible with elf64-littleriscv`. The red build log was gone; `buildctl debug logs` recovered the step from BuildKit's build history.
- The 2026-12-11 note had the mechanism wrong. pkg-config searches `PKG_CONFIG_PATH` before `PKG_CONFIG_LIBDIR`, and the media stage's `PKG_CONFIG_PATH` names `/usr/local/lib/pkgconfig`, so reordering the cross file's `pkg_config_libdir` changed nothing.
- `cross_prepend_target_python_pkg_config_path` (`01-core/cross-python.sh`) puts the target Python's pkg-config dir first in `PKG_CONFIG_PATH`. libcamera calls it; the GStreamer monorepo's inline copy now calls it too. `cross_meson_pkg_config_libdir_python_first` and the `_meson_cross_pkg_config_libdir` hook are gone.
- Proven here: a Meson 1.12.1 cross setup in the `:latest` image with a staged target tree. Before the fix the python dependency took `-I/usr/local/lib/pkgconfig/../../include/python3.15`; after it, the target tree's. `test-cross-python-library-arch.sh` (12 assertions) runs a real pkg-config against both orders; the call-removal and append-instead-of-prepend mutants went red. Not proven: the riscv64 `_libcamera.so` link, which the next riscv64 chain run reaches.

## 2026-12-15 — Parallel branches merge CHANGELOG.md and mutations.json without a conflict

- Every pair of parallel pull requests conflicted in `CHANGELOG.md`, `docs/scripts/mutations.json` and the totals line of `docs/mutation-gate.md`, and a hand resolution left the totals stale until CI failed the `doc-numbers.*` mutants as vacuous bites.
- `merge=append-only` (`docs/scripts/merge_append_only.py`, registered by `make hooks`) keeps both sides' lines, ours first, when both insert after the same base line, and merges the rest of the file as git would. The manifest must still parse strictly, each entry one side's version of its id, every id once. Anything else stays a normal conflict.
- The new `pre-merge-commit` hook runs `test-doc-numbers.sh` when a merge changes the manifest, and stops a merge whose totals went stale.
- `test-merge-append-only.sh`, 14 mutants (`doc-numbers.merge-*`); [`parallel-branch-merges.md`](docs/parallel-branch-merges.md).

## 2026-12-15 — Every shebang file is pinned LF

- On a Windows clone (`core.autocrlf=true`) at develop `4601580fe`, run in the CI image, `test-onnx-wasm-passes.sh` failed 5/58 and `test-onnx-web-cache.sh` 25/79 with `env: $'python3\r': No such file or directory`. The extension-less python3 fixture `tests/fixtures/webgpu-native/node` had no LF attribute, so it was checked out CRLF. The same image ran both suites green from a WSL clone. That blocked the pre-push mutants `lib.onnx-webgpu-wasm-*` and `lib.onnx-wasm-proof-docker-*` on that host.
- `.gitattributes` pins the 43 unpinned `#!` files LF (`shared/python/**/*.py`, `linux/**/*.js`, `linux/**/*.sh.tpl`, the fixture). Preflight's `crlf-guard` now runs `verify-shell-eol.sh --shebang-attrs`, which fails on any tracked `#!` file that resolves neither `eol=lf` nor `-text`. It fails on the Linux runner too; consumers' calls are unchanged.
- Five `test-crlf-guard.sh` cases, one of them a `core.autocrlf=true` clone; four mutants (`crlf-guard.shebang-*`); [`gate-reports.md` § Every shebang file is pinned LF](docs/gate-reports.md#every-shebang-file-is-pinned-lf).

## 2026-12-15 — A hub pull request runs preflight and its own mutants, judged by `PR verdict`

- PR #755 (437bf875e) left a pull request only the cheap jobs, and PR #745 then merged a hadolint SC2283 red and six `lib.iree-*` survivors unseen.
- `linux-x64.yml` runs `preflight` on a pull request again, adds `pr-mutations` (`verify_mutations.py --push-range "origin/<base>...HEAD"`, the pre-push hook's selection) and an always-run `PR verdict` job over both and `submodule-cycles`, through `linux/scripts/pr-verdict.sh`. The nine shards stay nightly and unsampled. Owner decision: the one sampled CI run, scoped to the changed files ([the pull request check](docs/mutation-gate.md#the-pull-request-check)).
- `pr-verdict.sh` and `nightly-verdict.sh` share `lib/needs-verdict.sh`. `test-pr-verdict.sh`, the PR cases of `test-hub-nightly.sh`, fifteen new mutants (`linux-lane.pr-*`, `linux-lane.needs-verdict-*`, `linux-lane.hub-preflight-on-pr`); `linux-lane.hub-preflight-not-on-pr` is gone with the behaviour it pinned. The sharded section of `mutation-gate.md` drops its incident history, which this file keeps.

## 2026-12-15 — An object built without sccache fails the step

- The amd64 media log at develop `5a479554e` printed `Cache errors` 33, 6 and 25 and 16 "ran without the cache" compiles in green steps. On the host, with the pinned sccache 0.21.0, CMake and meson configure probes reproduce both: a probe for a missing header or a flag GCC lacks counts a cache error, and meson's `find_library` query (`-c --print-search-dirs`, no object) or a failing input counted a bypass. None of them lost a cache entry.
- `sccache-launcher.sh` now counts a bypass only when the direct run wrote its `-o` object, and logs the object with sccache's reason. `dump_compiler_cache_stats` names each one and returns 1, also on a cache read error; the media EXIT trap and `cmake_build_main` turn that into a red step. No budget, no allowlist.
- Proven on the host only; the next chain run proves the media steps. Three launcher cases, four report cases, one `cmake-build` case; six mutants (`sccache.bypass-*`, `sccache.report-fails-*`, `sccache.media-exit-report-fails-green-step`, `sccache.cmake-build-report-propagates`); [`build-cache-tiers.md` § What counts as a bypass](docs/build-cache-tiers.md#what-counts-as-a-bypass).

## 2026-12-15 — A Windows-only Pester test needs the Windows-lane marker

- Six `lib.iree-*` mutants survived on Linux shards: their killing assertions sat in an `if ($IsWindows)` block of a suite without the marker, so Linux skipped them.
- New preflight slug `pester-lane` (`verify_pester_lane.py`) fails on an `It`, `Describe` or `Context` only Windows runs in an unmarked suite, with file, line and the fix. It runs in the pre-commit hook's fast tier.
- It found six more suites. `Build.CargoRetry`, `CrashDump.Native`, `PythonApp.Msi`, `Msi.InstalledPath` and `WindowsGoogletest.Common` test Windows-only behaviour and no recipe names them, so they carry the marker. `Msi.LicenseMapping`'s two real-MSI tests move to the marked `Msi.LicenseTable.Tests.ps1`, so its 12 recipes stay on the Linux shards. `SourceBuild.IreeScratch` is fixed in #804, which this change builds on.
- `test-pester-lane.sh`, 14 recipes `pester-lane.*`; [`mutation-gate-windows-lane.md` § The lane-marker gate](docs/mutation-gate-windows-lane.md#the-lane-marker-gate-pester-lane).

## 2026-12-15 — Six IREE scratch mutants bite on Linux again

- The linux-x64 mutation shard 2 failed six `lib.iree-scratch-*` and `lib.iree-bulk-*` entries as survivors. Their cases in `SourceBuild.IreeScratch.Tests.ps1` sat behind `if ($IsWindows)` since the bulk dirs became junctions, so on Linux the suite passed with each guarantee removed.
- A portable case now drives `Resolve-IreeBuildDir` and `Clear-IreeBuildTree` against a stale mount and root. A `New-Item` stub records each junction, since off Windows `New-Item -ItemType Junction` makes nothing and reports no error. Five entries bite there.
- The real-junction cases moved to `SourceBuild.IreeJunction.Tests.ps1`, marked for [the Windows lane](docs/mutation-gate.md#the-windows-lane): `LinkType` reads `Junction` only on Windows. `lib.iree-bulk-check-counts-junctions` names that suite. All six bite in the CI image and on the Windows host.

## 2026-12-15 — The sccache seed no longer empties the cache it reads

- The first dry run of `seed-sccache-s3.sh` on the build host found 0 objects and left the chain's
  `sccache-amd64` and `sccache-arm64` cachemounts empty. Its builds passed `--no-cache`, and BuildKit
  0.35 resets every cache mount such a build touches. A probe on the host showed it: each `--no-cache`
  build got a new, empty record for the same id, with or without `ro`.
- The seed now forces its RUN with a per-run `SEED_RUN_ID` ARG instead, the nonce the Windows probes
  use. It refuses an arch whose `sccache-<arch>` record is missing or under 1 MiB, and an empty mounted
  cache fails the RUN. Five new mutants.
- `linux/sccache-s3/README.md` states the 300 GiB cap and 310 GiB quota the eviction unit sets.

## 2026-12-15 — A Linux host can seed the shared sccache bucket

- `linux/host-config/seed-sccache-s3.sh` is the Linux counterpart of `Copy-SccacheCacheToS3.ps1`.
  It reads the `sccache-<arch>` cachemounts in a read-only build, maps the disk layout to the S3
  keys, skips what the bucket holds, and has `--dry-run`. It refuses beside a running chain, and
  past half the bucket cap without `--allow-large`.
- `test-seed-sccache-s3.sh` covers the key map, the excludes, the skip, dry run, the refusal and
  the size guard; six new mutants.

## 2026-12-15 — The rootless units start at boot, and the host check fails when they would not

- A WSL host's cross chain failed after a distro restart with `no buildkit host is available`: `buildkit.service` was installed but never enabled. `containerd-rootless-setuptool.sh` enables a unit only if it is still healthy 3 s after its first start, and nothing in the hub enabled it later.
- `install-nerdctl-full.sh` now runs `systemctl --user enable --now` on an installed unit that is not enabled (a dry run names it and the fix). `verify-host-config.sh` fails, without `--strict`, on an installed unit that is disabled or stopped, and on a rootless host without `iptables`, which `run-in-ci-image.sh` needs inside WSL. The standalone installer receipts in `binfmt-probe-receipts.json` gain the `is-enabled` probe and its dry-run warning.
- `test-host-buildkit-enable.sh` (stubbed `systemctl`, ten cases), eleven mutants (`host.buildkit-enable-*`, `host.verify-*`, `host.shadow-path-excludes`); the shadow-`PATH` builder moved into the harness as `t_shadow_path`; [`linux-host-setup.md` § B3c](docs/linux-host-setup.md#b3c-install-rootless-into-homelocal-no-sudo).
- Two entries in [`linux-cross-failures.md`](docs/linux-cross-failures.md): the unit that was never enabled, and a WSL chain stopped by `instanceIdleTimeout` (`[general] instanceIdleTimeout=-1` in `.wslconfig`). The Linux check does not read `.wslconfig`: finding the Windows profile from WSL needs interop, which a test cannot stub without a new knob. The entry for `Terminal freeze` now names `run-user-unit.sh`, not `setsid`.

## 2026-12-15 — The pre-commit hook lints a staged Dockerfile

- hadolint SC2283 in `windows/Dockerfile.toolchain-builder` reached `develop` (fixed in #796, which this change builds on): no hook tier ran `dockerfile-lint`, so only CI saw it.
- `lint-dockerfiles.sh --staged <list>` lints the staged Dockerfiles of its own set, or the whole set when a gate input (`.hadolint.yaml`, `tool-pins.env`, the lint scripts) is staged; nothing staged, nothing linted. The hook calls it with its staged list and stops the commit on a finding.
- Cost in the CI image: 0.7-1.2 s for a commit without a Dockerfile, 3.9-5.9 s for one Dockerfile, 33-36 s for a staged gate input. `test-lint-dockerfiles-staged.sh`, two `test-precommit-hook.sh` cases, 8 recipes; [`mutation-gate.md` § The pre-commit hook's cost budget](docs/mutation-gate.md#the-pre-commit-hooks-cost-budget).

## 2026-12-15 — Mutation shard 5 fits its budget again

- Shard 5 of run 49589293112 was canceled at its 30-minute timeout. The cost table was stale, and two suites had slowed: `test-python-deb-depends.sh` (1,297 s per round, 34 recipes) and `test-bump-coverage.sh` (705 s, up from 173 s).
- `bump_coverage.spec_extras` built one regex per key and spec, 678 keys deep, and thrashed `re`'s cache. One overlapping lookahead now finds every quoted literal: `classify()` takes 0.24 s, down from 3.28 s, with identical output. In the CI image the suite fell from 1,012 s to 389 s on the same loaded host. Mutant `lib.bump-coverage-quoted-literals-overlap`.
- `test-python-deb-depends.sh` has `-k elf|minimums|symbols` sections, and each of its 34 recipes names the cheapest section that bites it (16 symbols, 10 minimums, 8 elf). All 40 deb and bump recipes bite in the CI image; the deb command's round fell from 1,297 s to 763 s by the per-recipe costs measured there.
- `mutation-costs.json` was refreshed with `mutation_shards.py --from-log` from 45 job logs of five recent runs plus the CI-image proof of the new sections, and the tool now writes LF on Windows too. No timeout or entry changed; the plan estimates 5,155 s per shard. [`mutation-gate.md` § The shard plan](docs/mutation-gate.md#the-shard-plan).

## 2026-12-15 — A failed Arm NN build fails its RUN, and Arm NN configures under CMake 4.5

- The arm64 media armnn step ended `DONE` after a failed configure (chain at `5a479554e`). Its RUN chained the ACL, Arm NN and verify scripts with `&&` and ran the sccache drain after them. Bash ignores `set -e` for a non-final `&&` member, so the drain's 0 became the step's status. The scripts' EXIT traps were not involved.
- The armnn RUN and the LLVM RUN's `apt-get update && apt-get install` now use `;`. The new `run-and-lists` preflight gate fails any `set -e` RUN where a later command would hide a failed `&&` member. It found those two and nothing else in the Linux Dockerfiles.
- CMake 4.5 rejects Arm NN v26.12's unquoted, empty `source_group` name (`profiling/common/src`). `patches/armnn/001-quote-source-group-name.patch` quotes it; the real v26.12 source fails to configure under 4.5.1 without it and passes with it.
- `test-run-and-lists.sh` (35 assertions, the real armnn RUN with a failing stub build among them) and `test-armnn-source-group-patch.sh`; 11 mutants (`run-and-lists.*`, `lib.armnn-*`). [linux-cross-failures.md](docs/linux-cross-failures.md#a-run-logs-a-failure-ends-done-and-a-later-copy-reports-optarmnn-not-found).

## 2026-12-15 — The Slang drivers can decorate the SPIR-V Position output Invariant

- A C++ consumer's forward pass tests the depth its prepass wrote, with a second pipeline over the same vertex shader. lavapipe compiles each vertex stage with its fragment stage, so the two depths could differ by an ulp; `Invariant` on `Position` forbids that, and `slangc` cannot emit it (shader-slang/slang#14772).
- A manifest's `spirvInvariantPosition: true` makes `slang-compile.sh` and `WindowsSlang.Common` patch each SPIR-V module after `slangc`: every Output `BuiltIn Position` gains `Invariant`, then `spirv-val` checks the module. A rejected module fails the run and is deleted.
- Four `test-slang-compile.sh` cases, four Pester cases, two mutants (`lib.slang-invariant-*`); [`slang-shader-compilation.md` § Invariant Position](docs/slang-shader-compilation.md#invariant-position).

## 2026-12-15 — The rootless binfmt unit finds a `$HOME/.local` stack

- On a WSL host with nerdctl-full in `~/.local`, `rootless-binfmt.service` failed at every start with `containerd-rootless-setuptool.sh not found`: a user unit starts with systemd's PATH, which has no `~/.local/bin`.
- `setup-rootless-binfmt.sh --install-service` writes `Environment="PATH=…"` into the unit: the directories of the setup tool and nerdctl, then the system directories. It refuses to install when either tool is not on PATH.
- Tests in `test-binfmt-service-path.sh`; three mutants (`lib.binfmt-unit-path-*`).

## 2026-12-15 — An agent frees finished agent scratch on its own

- The owner wants periodic build output reclaimed without stepping in. Old clones, worktrees and build trees under `C:\GitHub\_agents` had grown to about 78 GB, and no rule covered them.
- `Clear-DiskSpace.ps1 -ScratchRoot DIR` (repeatable, `;`-joined) treats each child of DIR as agent scratch. A child goes once it is idle for `-ScratchOlderThanDays` (7), no running program starts from it, and every git tree in it is finished: no changes, no stash, no commit that no remote has, and no worktree outside it. A failing git call keeps it. The check runs again just before the delete. A scratch root that is a checkout or a protected root refuses the run.
- The delete loop now skips every entry the plan marked KEEP. Before, it relied on the link check alone.
- `reclaim-build-space.sh --windows-scratch-root=DIR` passes the root through from the WSL timer.
- `windows-disk-usage.md` § When the agent reclaims on its own names the two commands an agent runs without asking.
- Tests in `DiskCleanup.UserScope.Tests.ps1` and `test-reclaim-windows-space.sh`; seven mutants (`windows-lane.cleanup-scratch-*`, `windows-lane.cleanup-delete-honors-keep`).

## 2026-12-15 — The image pull outlasts an account rate limit

- Five attempts over four minutes were not enough: on the next Windows run, GHCR refused every attempt while several
  lanes pulled with the same account at once. `Invoke-ContainerImagePull` now defaults to 9 attempts with waits capped
  at 300 s, about 23 minutes in all, and adds up to a quarter of each wait at random, so lanes limited together do
  not retry in step.
- `ContainerImage.PullRetry.Tests.ps1` proves the jitter and the default budget; three new recipes.

## 2026-12-15 — The Windows prologue retries a rate-limited image pull

- Three Windows runs of the consumers died in `prepare-windows-container-host`'s pull on `toomanyrequests` from GHCR, 4 s into the layer downloads, before any build. The pull was logged in: the consumers pass `GHCR_PAT`, and the login step reported `Login Succeeded!`.
- The step now calls `Invoke-ContainerImagePull` (`WindowsContainerImage.Common`): up to 5 attempts, 15 s doubling to at most 120 s, a log line per attempt, and the last exit code passed on. Downloaded layers stay, so a retry resumes.
- `Test-TransientRegistryError` classifies the output's last 40 lines with the bash classifier's pattern (`cross-stage-build.sh`), plus Windows' `forcibly closed` and `no such host`. `manifest unknown`, `unauthorized` and `denied` fail at once.
- New Pester suite `ContainerImage.PullRetry.Tests.ps1`, nine mutants (`lib.image-pull-*`).

## 2026-12-15 — The VC++ runtime closure ships the OpenMP runtime oneDNN imports

- The images from PR #745 build the amd64 chain ORT with the DNNL execution provider, and its `dnnl.dll` and `onnxruntime_providers_dnnl.dll` import `VCOMP140.DLL`, the MSVC OpenMP runtime. OrchestrANT's x64 and rocm bundles (jobs 152070316994 and 152188597785) failed `New-PythonAppBundle`'s import walk with 2 unresolved imports: the runtime closure searched only the redist's `Microsoft.VC*.CRT` folder, and `vcomp140.dll` lives in `Microsoft.VC*.OpenMP` beside it.
- `Get-MsvcRedistRuntimeDirectory` (`WindowsCrossBundle.Common`) lists a redist arch folder's CRT and OpenMP folders. `Get-ProductDllSearchPath` uses it, so every consumer closure finds `vcomp140.dll`. `Get-MsvcRedistSearchPath` does the same without a VS developer shell: the CRT folder it finds in the VS install or is given, plus the OpenMP folder beside it. `New-PythonAppBundle.ps1` takes its search path from it.
- `vcomp140.dll` ships under the MSVC runtime notice: it is Distributable Code in the same redist tree. The notice pattern (`WindowsMsvcRuntimeNotice.Common`), the CPack filter (`kataglyphis_install_msvc_runtime_notice`) and the notice text name it; `vcomp140d.dll` stays out.
- Tests in `PythonApp.BundleStaging.Tests.ps1`, `Msvc.RuntimeNotice.Tests.ps1`, `CrossBundle.Common.Tests.ps1` and `test-cmake-windows-arch.sh`; nine mutants, all caught.

## 2026-12-15 — `run-in-ci-image.sh` in WSL prefers the distro's own engine

- PR #745 made the runner default to `wslc.exe` whenever the host was not plain Linux and wslc answered. In a WSL distro with wslc installed, every run from a checkout on the ext4 disk then stopped with `is not on a Windows drive, so wslc cannot mount it`, and the S3 level was off under wslc.
- Without `--engine`, a WSL distro now takes `nerdctl`, then `docker`, whichever answers `info`, and falls back to `wslc.exe` only when neither does. Git Bash keeps wslc; an explicit `--engine` always wins.
- WSL is detected from `uname -r` instead of `/proc/version`, so the suite fakes a WSL distro on any Linux runner; its two cases that skipped off WSL run everywhere now.
- Tests in `test-run-in-ci-image-wsl.sh`, five mutants (`host.run-image-wsl-*`, `host.run-image-engine-must-answer`), all caught.

## 2026-12-15 — The daily reclaim removes finished work clones and watches the Windows drive from WSL

- `reclaim-build-space.sh --work-clones` (new `linux/host-config/reclaim-work-clones.sh`) removes a clone in `~/.cache/*/` (or `--clone-root`) only when it is merged into origin's default branch or deleted on origin, clean, pushed, unwritten for 3 days, used by no process and mounted by no running container. Its own `<name>-sccache` and `<name>-build` volumes go with it. Origin is read with `ls-remote` and a quarantined fetch under a timeout; a failure keeps the clone. `~/GitHub` is never touched.
- `--windows` (new `linux/host-config/reclaim-windows-space.sh`) acts below 100 GB free on `/mnt/c`: `Clear-DiskSpace.ps1 -UserScopeOnly`, then unused Windows container cache and images through `docker.exe` when its engine runs Windows containers. A Windows build or a running Windows container skips it; it never compacts the WSL disk or stops WSL. It logs to the journal and to `claude-logs`.
- `Clear-DiskSpace.ps1` gains `-UserScopeOnly`, `-BuildTreeRoot`, `-BuildTreeLeaf` and `-BuildTreeOlderThanDays`; a build tree is aged by its newest file.
- The timer runs both steps (`--min-free-gb=300 --work-clones --windows`). New suites `test-reclaim-work-clones.sh`, `test-reclaim-windows-space.sh` and `DiskCleanup.UserScope.Tests.ps1`; new mutants. Docs: the new [`automatic-reclaim.md`](docs/automatic-reclaim.md), linked from [`linux-host-setup.md` § B7a](docs/linux-host-setup.md#b7a-automatic-reclaim).

## 2026-12-15 — A Rust staticlib on Windows links `synchronization`, and Corrosion sees rustc's native libs again

- Rust 1.100's std calls `WaitOnAddress` and `WakeByAddressSingle`, which live in `synchronization.lib`. The C++ consumers' clang-cl debug link failed on the new Windows image with `undefined symbol: __declspec(dllimport) WakeByAddressSingle`.
- `kataglyphis_configure_corrosion_target` (`cmake/CorrosionToolchain.cmake`) adds `synchronization` to the Windows link set. Test in `test-corrosion-toolchain.py`, mutant `cmake-corrosion.windows-links-synchronization`.
- The fixed list was all the link ever got. `windows/scripts/cargo-retry.cmd` merged cargo's stderr into stdout, so Corrosion never read rustc's `native-static-libs` note. Its stderr now stays stderr; new Pester suite `Build.CargoRetry.Tests.ps1`.

## 2026-12-15 — `windows-failures.md` splits into eight topic pages

- `docs/windows-failures.md` (20,087 words) splits by topic into itself and seven `windows-*-failures.md` pages, each under the 3000-word page cap. Entries move verbatim, except that some dashes and semicolons in the `DONE 2841.2s` and AArch64 entries become full stops, so those two pages meet the new-page prose limits. Every link to a moved anchor names its new page. `failure-modes.md` lists the pages.

## 2026-12-15 — The arm64 final stage trims Flet with the host CPython; PR #745's gates

- Arm64 run `20261215-003516` failed in `final`: `Invoke-FletTrim` could not find `C:\opt\OrchestrANT\.venv\Scripts\python.exe`. The cross lane drops the torch stage that makes that venv. The trim now runs with `$env:PYTHON_BUILD_BIN\python.exe`; test in `FletClient.Install.Tests.ps1`, mutant `flet-build.dockerfile-trim-python-venv-back`.
- `Test-PyavClangToolchain.ps1` is split into functions; its script body was at cyclomatic 19, over the limit of 15.
- 45 mutation ids move into declared families (`gst`, `variant-chain`, `rocm-stack`, `host`, `flet-build`), so the gate-registry check passes without new declarations.
- `OrtWebGpu.ps1` builds the ORT path with a backslash instead of `Join-Path`, which fails on Linux for a `C:` path.
- The mutation gate gets a Windows lane. PR #745's first mutation run failed 50 entries in one shard: 91 new recipes named suites that fail on Linux before any mutation (Pester absent, Win32 behaviour, `C:` paths). A suite marked `# mutation-gate: runs on the Windows lane` now goes from the Linux shards to the new `mutations-windows` job in `windows-x64.yml`, which runs `verify_mutations.py --windows-lane` with Pester 6.2. 18 suites carry the marker; GstreamerWebRtc and Stevedore.Delegation.Inventory were ported instead. Tests in `test-mutation-lane.sh`, six mutants, all caught. Six recipes ran a bash suite with `sh`; they use `bash` now.

## 2026-12-14 — Windows re-uploads failed S3 writes

- Arm64 run `20261214-220443` failed in `media-merge` (GStreamer): `sccache-s3-check| FAIL: 37 write(s) to the S3 level failed, and this lane re-uploads none`. The server log shows `write close failed Unexpected (temporary)` and os error 10054 from Garage, all between 22:25:38 and 22:26:23 UTC, while the rocm image upload ran. It is the second such stop after CPU run `20261211-120539`.
- The drain now does what the Linux lane has done since 2026-10-29: it reads the failed paths from the server log, fetches each object from the webdav level and PUTs it to S3 with a SigV4 request. The signer matches the Linux one on fixed inputs. The check passes only when every named object is back.
- Tests in `SourceBuild.SccacheS3Check.Tests.ps1` and seven mutants, all caught.

## 2026-12-14 — PyAV builds with clang-cl

- PyAV and its free-threaded twin were the one documented hole in the clang-cl rule: setuptools compiled them with MSVC's `cl.exe` and linked them with the first `link.exe` on `PATH`. They now get `cl`, `link` and `lib` shims for clang-cl, lld-link and llvm-lib, through sccache when a remote backend exists. On arm64 the target is a clang-cl argument, because sccache keys on the compiler's bytes and its arguments, and a target in the file name or in `CL` would let an arm64 compile hit an amd64 entry.
- `New-ForwardShim` is the shim module's general forwarder; `New-SccacheCompilerShim` is built on it, so the GStreamer RUN rebuilds once.
- `Assert-PyavClangLinked` fails the build when a PyAV module carries MSVC's Rich header, after the GIL wheel and after the twin. On the host it said no for an lld-linked module and yes for Python's own `_socket.pyd`.
- `Test-PyavClangToolchain.ps1` runs the same functions on the host: amd64 builds, imports and passes the gate; arm64 compiles to `0xAA64`. The arm64 link is proven only by the next chain, since the host has no ARM64 MSVC libraries. Tests and ten mutants, all caught.

## 2026-12-14 — The arm64 PyAV wheel links with MSVC

- Arm64 run `20261214-212137` failed in the FFmpeg branch at `6. pc gate + PyAV wheel`. setuptools ran `"C:\Program Files\Git\usr\bin\link.exe" /nologo ...`, and it answered `/usr/bin/link: extra operand '/LTCG'`. Under `DISTUTILS_USE_SDK` setuptools takes `link.exe` from the first PATH hit, and the FFmpeg script puts Git's `usr\bin` ahead of MSVC. Every amd64 PyAV link in the earlier chains took MSVC's `link.exe`; the arm64 lane is the first to meet Git's.
- The PyAV environment now puts the real `cl.exe`'s directory, which holds MSVC's `link.exe`, right after the shim. A test and a mutant, caught.

## 2026-12-14 — The rocm torch twin passes its import gate

- Rocm run `20261214-192100` fit the twin in its scratch (3.5 GB free at the start, 0.4 GB after the install), built it, and imported it with the GIL off. Then the gate failed: `no module of torch-2.15.0+rocm10.2.0-cp315-cp315t-win_amd64.whl imports python315t.dll`. The gate read only `.pyd` members, and torch's `_C.pyd` is a stub with no Python import. `torch_python.dll` carries it.
- For the torch twin, `torch/lib/torch_python.dll` importing `python3XYt.dll` now clears that finding, and no other. The rule lives in the torch script: the shared gate is mounted into toolchain and media, so changing it would rebuild both. The twin wheel moves to its store instead of being copied, since 0.4 GB would not hold a second copy. Tests and three mutants, all caught.

## 2026-12-14 — A chain run without -Stages finds its default stages

- `Invoke-BkVariantChain.ps1 -Variant rocm` stopped at once: `Get-BkDriverDefaultStage` is not recognized. The chain module never exported it, so every run without `-Stages` failed before a build. It is exported now. A test asserts that every chain-module function the entry script calls is exported. Mutant caught.
- The next start stopped at `-BuildArg '' is not in KEY=VALUE form`: an unbound `-BuildArg` reached the plan as `@($null)`. The plan drops empty entries now. Test and mutant, caught.
- `-Variant default -TargetArch arm64` stopped at `-Stages migraphx,llama needs -Variant rocm`: the chain named the driver's rocm-only stages on every variant. Each non-rocm variant now gets the list without them. Test and mutant, caught.
- The relaunch stopped at `-Stages torch is not available for -TargetArch arm64`: the same flaw, one stage further. The chain no longer fills in the driver's stage list. With no `-Stages`, the driver's own `-Stages` stays unbound, and it drops what a variant or arch cannot build. `Get-BkDriverDefaultStage` is gone. Tests and two mutants, caught.
- The rocm `rocm-1` stage hit `ActivateLayer 0x20` on the `torch-rocm-wheels` layer seconds after its commit; the driver's retry built it. Recorded as open on the rocm lane in `windows-failures.md`. The strict verdict re-graded rocm with `-NoCacheStage smoke-gate`: exit 0, no failure line, 296 passed, 2 skipped.

## 2026-12-14 — The rocm torch twin fits its scratch

- Rocm run `20261214-173456` built the GIL torch wheel with the cmake pin, then failed in `5. free-threaded twin` after 18 s: `failed to copy file ... MIOpen.dll to \\?\C:\b\venv-ft\...: There is not enough space on the disk. (os error 112)`. The host had about 225 GB free; the RUN's 20 GB scratch did not. uv had unpacked a second rocm trio and was copying it into the twin venv.
- Before the twin, the GIL wheel's build copy goes once the staged copy matches. The twin's uv hardlinks instead of copying, and only inside the twin. The trio downloads go once the twin venv has them. Each step logs `scratch free`. Tests and three mutants, all caught.

## 2026-12-14 — A graded variant uploads while the next one builds

- Owner standard: `Invoke-BkVariantChain.ps1` now pushes each graded variant through a `-PushOnly` child beside the next build by default; `-SerialPush` restores the in-build push. `-Repository` defaults to `IMAGE_REGISTRY_PREFIX`. A source test pins both, and two mutants are caught.

## 2026-12-14 — A graded build's stamp can be read back

- A `-PushOnly` child must repeat the graded run's `BUILD_DATE`, which no log records. `windows/scripts/host/Get-BkImageLabel.ps1` reads the `created` label of local `bk-*` images without admin, from the delegated inspect task's raw `image inspect` logs, and writes it to `logs/bk-image-labels.txt`. One test on a fixture case, and a mutant that hides a missing tag is caught.

## 2026-12-14 — The rocm torch build venv holds cmake below 4.5

- The rocm rerun passed `2. build venv`, then failed in `3. torch (HIPIFY + wheel)`: `CMake Error at .../cmake-4.5/Modules/Platform/Windows-Clang.cmake:194 ... mixed frontend variants`. The venv had taken cmake 4.5.1 unpinned. CMake 4.5 checks the frontend again on each `enable_language()`, and torch 2.15 deliberately puts GNU-frontend HIP beside clang-cl.
- New pin `TORCH_ROCM_CMAKE_VERSION=4.4.5` in `tool-pins.env`, installed with torch's build requirements. The driver sends it to the rocm torch stage alone; in `versions.env` it re-keyed the whole Windows chain from base up. A Renovate rule caps it below 4.5, and `bump_versions.py` skips it. Tests: the install line carries the pin, `tool-pins.env` holds it below 4.5, and only the rocm torch stage gets it. Mutants for each, all caught.

## 2026-12-14 — The rocm torch build venv keeps one path

- The rocm chain failed in `Dockerfile.torch`, phase `2. build venv`: `Cannot process argument transformation on parameter 'Python'`. `Invoke-TorchRocmLogged` tee'd the build stream into the pipeline, so `New-TorchRocmBuildVenv` returned uv's output lines along with the venv path.
- The logger now sends the stream to the console with `Out-Host`, so no caller's return value can carry it; `Install-TorchRocmBuiltWheel` drops its `Out-Null` workaround. A new test asserts the call returns nothing, and one mutant restores the leak and is caught.

## 2026-12-14 — wslc storage frees itself

- Owner request: wslc storage must shrink over time without the owner, like the Stevedore tasks. A wslc session disk is a dynamic VHDX that only grows. On this host, marking it sparse and running `fstrim` in the session gave freed blocks back to C:; without the flag nothing came back.
- New `Install-WslcMaintenance.ps1` (non-admin, idempotent, `-ReportOnly`, `-Unregister`) copies the payload under the user's local app data, marks the session disk sparse while no container runs, and registers `ANTfrastructure-WslcMaintenance` daily at 04:30 and 30 minutes after logon. `Install-Wslc.ps1` calls it, and `Test-HostSetup.ps1` warns when the task is missing.
- New `Invoke-WslcMaintenance.ps1` previews by default; `-Apply` plans from one snapshot and removes old stopped containers, dangling images, unmounted anonymous volumes, and unused images below 150 GiB (other registries) or 60 GiB (family images) free, then trims. Named volumes always stay. wslc's exit code decides failure; its stderr goes into the report. `WindowsContainerBuild.Reuse.psm1` now exports `Invoke-ContainerClientCommand`, which the module reuses.
- The Rancher Desktop uninstaller kept both WSL distros and the 392 GB data disk; the docs and both scripts now say so. The elevated session `wslc-cli-admin-<user>` (38 GB here) is out of a user task's reach, and each pass names it.

## 2026-12-14 — Linux containers on Windows run in wslc, not Rancher Desktop

- Owner decision: a Windows host runs Linux images with WSL containers (`wslc.exe`); a Linux host keeps rootless nerdctl from the nerdctl-full bundle. Rancher Desktop's 392 GB disk was the largest item in the disk report.
- `run-in-ci-image.sh` picks `wslc.exe` from Git Bash or a WSL distro, binds the checkout by its `C:/` path, reads the image's user and age from wslc's JSON, and sets no `--memory-swap`. It refuses `--platform`, `--privileged` and `--secret-file` by name, since wslc cannot pass them. The Rancher distro probe and `RUN_IN_CI_IMAGE_WSL_DISTRO` are gone, and so is the `WSL_DISTRO_NAME` env-knob allowlist entry.
- `Invoke-InLinuxContainerBuild -Engine wslc` runs without `--platform` on the host's arch and refuses `-Privileged`, `-Device` and a foreign platform before any engine call. `Resolve-NerdctlExe` no longer falls back to Rancher Desktop's copy.
- `docs/rancher-desktop-linux-containers.md` is now `docs/linux-containers-on-windows.md`. OxidANT, OrchestrANT, WebDavClient and OmniAccelerANT still link the old name.
- New hosts: `windows/scripts/host/Install-Wslc.ps1` (non-admin, `-ReportOnly`, `-PullImage`) updates WSL to `WSLC_MIN_VERSION` in `tool-pins.env`, proves a Linux container runs and names what Rancher Desktop left behind. `Test-HostSetup.ps1` reports the same as warnings, `Install-NewHost.ps1` points at it, and `docs/windows-host-setup.md` § B8 is its prose. The helpers live in the new `WindowsWslc.Common.psm1`, with 13 tests and 11 mutants, all caught. Linux hosts keep `linux/host-config/install-nerdctl-full.sh`, whose pin (2.4.3) is the newest release.
- Tests: the wsl suite is rewritten for wslc (29 cases from Git Bash, 28 in WSL), three new cases in `WindowsBuildSweep.Common.Tests.ps1`, and the Reuse suite asserts no Rancher fallback. Thirteen new mutants, all caught.

## 2026-12-14 — IREE builds in its own RUN, out of TVM's scratch

- The third rocm run failed in `media-tvm-built` after all 9,360 IREE steps: its install hit `No space left on device` while the host had 80 GB free. CPython, TVM and IREE shared one 20 GB RUN scratch, and on rocm IREE also builds the HIP driver and the rocm backend.
- The stage now has two RUNs. The first runs `Build-MediaTvmAll.ps1 -Until 'TVM'`, the second `-ResumeFrom 'IREE'` with a fresh scratch. Each mounts only what its scripts load: the IREE RUN has no CPython or TVM script and no `WindowsTvm.Common.psm1`, the TVM RUN no IREE script or patches. Target CPython installs under `C:\runtime\python`, so the IREE RUN still finds it.
- Tests: a split case in `SourceBuild.IreeScratch.Tests.ps1`, a per-RUN module set in `BuildKit.MountStub.Tests.ps1`, and the RUN counts in the free-threaded and sccache suites. Three new mutants; the IREE cache-mount mutant now targets the IREE RUN; the ten `lib.media-direct-tvm-*` mutants follow the TVM RUN, and nine `lib.media-direct-iree-*` cover the IREE RUN. All 23 are caught.
- Not proven: the split on a real chain. The rocm chain restarts with it.

## 2026-12-14 — The WebGPU gates prove the static plugin's registration, not a provider list

**Symptom.** The rocm chain `20261214-063653` passed the ROCm layer, then stopped in `media-core-built-onnx`, phase 6: `WebGPU EP: the wheel lists [DnnlExecutionProvider, DmlExecutionProvider, XnnpackExecutionProvider, CPUExecutionProvider], no WebGpuExecutionProvider`. `onnxruntime_providers_webgpu.lib` had compiled and linked.

**Cause.** The rocm lane builds the WebGPU EP as ORT's static plugin. ORT v1.31.1's `get_execution_providers.cc` reports `kWebGpuExecutionProvider` as available only under `USE_WEBGPU && !ORT_USE_EP_API_ADAPTERS`, and its `provider_registration.cc` refuses the legacy `WebGPU` append the same way. Both gates and `docs/windows-rocm.md` assumed the list shows a plugin. The rocm-check's `InferenceSession(providers=[...])` would also have fallen back to CPU. No Windows rocm run had reached this gate since the plugin switch.

**Fix.** `Get-OrtPluginRegistrationPython` (`WindowsNative.Common`) proves registration as the Linux lane does: one unregister succeeds, a second fails with ORT's exact text. The wheel gate and the rocm-check require it. The rocm-check binds its session through `get_ep_devices()` and `add_provider_for_devices()`. It accepts "no WebGPU device" and GenAI 0.19's legacy-append refusal only beside the proof and with zero WebGPU devices. Six `rocm-stack.windows-ort-*` mutations bite. Still open: `Rocm.OrtWebGpu.Tests.ps1` fails four Dawn-fetch tests under `Invoke-HarnessSuite.ps1` (`Reset-SourceBuildDirectory` not found), already at `17c90362d`. Its mutations run through `Invoke-Tests.ps1 -ResultFile`.

## 2026-12-14 — The ROCm tarball downloads onto a cache mount, out of the RUN scratch

**Symptom.** The rocm chain `20261214-054840` stopped in `Dockerfile.rocm`: `tar exited 1 extracting C:\temp\therock-dist-windows-multiarch-10.2.0.tar.gz`, after `Write failed: No space left on device` (`bk-20261214-054840-Dockerfile.rocm.log`). The host had 128 GB free. The nvidia chain `20261214-035610` before it passed: exit 0, clean stage logs, smoke 328 passed and 2 skipped.

**Cause.** The multiarch tarball that `531402cac` pinned is 5.2 GB, and its tree is 15.2 GB (measured from the pinned file). Together they overflow the 20 GB RUN scratch.

**Fix.** `Dockerfile.rocm` mounts a cache at `C:\rocm-tarball-cache`, and `Install-Rocm.ps1 -TarballCacheDir` downloads there and reuses a copy that matches the pin. `Rocm.TarballCache.Tests.ps1` and three `rocm-stack.windows-tarball-*` mutations hold it. The `Install-Rocm`/`Install-VulkanLoader` dupes budget fell from 22 to 12. `Rocm.GfxCoverage.Tests.ps1` lost a vacuous order check: it looked for an extraction line the script no longer had. Still open: `Rocm.Install.Tests.ps1` fails its six Vulkan-loader tests under `Invoke-HarnessSuite.ps1` (`Resolve-BuildValue` is not found), already at `17c90362d`, so the mutations that run that suite cannot bite.

## 2026-12-14 — OpenCV's clang warning flags no longer reach nvcc

**Symptom.** The nvidia chain `20261214-012412` stopped in `media-core-built-opencv`: `cl : Befehlszeile error D8021 : Ungültiges numerisches Argument /Wcast-function-type-strict` on `gpu_mat.cu` (`bk-20261214-012412-Dockerfile.media-builder-media-core-built-opencv.log` line 11470). The same run's onnx stage passed only on its retry after `ActivateLayer` `0x20` on snapshot 14254, the top layer of `bk-windows-tensorrt-sdk-nvidia`.

**Cause.** OpenCV 5.1 adds both warning flags for every language once the compiler is clang; nvcc forwards them to `cl.exe`. The `0x20` hit an image unpacked 11 minutes earlier, so the fresh-commit cause covers only part of it; still open.

**Fix.** The OpenCV patch keeps both flags off CUDA sources. `SourceBuild.OpencvCudaFlags.Tests.ps1` and the mutation `lib.opencv-warning-flags-not-cuda` hold it; `Test-PatchesApplyClean.ps1` passes, and the patch applies to the 5.1.0 sources.

## 2026-12-14 — CUDA 13.5's network installer takes `cccl`, not `thrust` or `occupancy_calculator`

**Symptom.** The nvidia chain `20261214-011932` stopped in `Dockerfile.nvidia`: `CUDA installation failed with exit code: -522190823` (`0xE0E00019`), 1.4 s after start (`bk-20261214-011932-Dockerfile.nvidia.log`).

**Cause.** The `176dd5c20` bump to 13.5 kept the 13.4 subpackage list. The unpacked 13.5 installer (`a03530c4…`, the pinned hash) has no `occupancy_calculator`, and its `thrust` copies no file; CCCL moved to `cccl`.

**Fix.** `Install-Cuda.ps1` asks for `cccl` and drops the other two. A test in `Host.CudnnInstallation.Tests.ps1` holds the list; the mutations `lib.cuda-network-pkgs-no-occupancy` and `lib.cuda-network-pkgs-cccl` bite. The CPU chain `20261213-233027` passed before it: smoke 298 passed, 2 skipped.

## 2026-12-14 — The chain autopilot

- New `linux/scripts/chain-autopilot.sh` (owner directive): builds develop's tip one arch at a time, and publishes each green wrapper while the next chain runs.
- Pushes only `:latest-<arch>`, after a digest pin and the image-env gate; the index moves only over one commit's arches, through every manifest gate.
- New suite `test-chain-autopilot.sh`; ten mutants. Docs: [`linux-cross-builds.md` § The chain autopilot](docs/linux-cross-builds.md#the-chain-autopilot).

## 2026-12-15 — Two mutation recipes hidden by duplicate keys are their own entries again

- Two objects in `docs/scripts/mutations.json` each held two recipes. JSON keeps the last value of a repeated key, so `lib.onnx-wasm-launcher-env-in-this-shell` and `lib.mgx-image-no-ccache-mount` never ran. Each is its own object again.
- `lib.onnx-wasm-launcher-env-in-this-shell` names today's `compiler_cache_launcher_env || exit $?` line. Proven: both bite.

## 2026-12-15 — CI containers and the consumer hooks carry `KATAGLYPHIS_IN_CONTAINER=1`

- The consumers' build, test, lint and package entry scripts now refuse a host run unless `KATAGLYPHIS_IN_CONTAINER=1`. `run-in-ci-image.sh` sets it locally; two hub paths still ran those scripts without it.
- **CI.** The `run-in-linux-container` action passes `-e KATAGLYPHIS_IN_CONTAINER=1` in both `docker run` lines, before `extra-args`, so a caller's own `-e` wins. That covers `python-ci-linux.yml`'s `ci_static_analysis.sh`, `ci_tests.sh`, `ci_build_docs.sh` and `ci_packaging.sh`, `build-docs.yml`, `container-ci-riscv64.yml`, and every consumer lane that calls the action. `mutation-gates.yml` passes it on its `in-image: true` path only. `lint-gates.yml` runs the hub's aggregator on the bare runner and gets no marker.
- **The consumer pre-push hook.** When the repo has `scripts/linux/run-in-container.sh`, the hook runs `bash scripts/linux/run-in-container.sh bash scripts/linux/run-lint-gates.sh`. Without a wrapper it passes the aggregator by its path inside the repository and `.` as the root; a hub outside the repository stops the push by name. A repo without the runner keeps the host run.
- **The consumer pre-commit hook** takes the same route: `bash scripts/linux/run-in-container.sh bash scripts/linux/run-lint-gates.sh --staged --index <index>`. The index, which `git commit -a` keeps in a lock file, goes by its path inside the repository. An index outside the repository, as in a linked worktree, stops the commit by name. New `linux/scripts/lib/consumer-hook-container.sh` holds the path check both hooks share. `lint-gates.hook-fixture-mutation-workspace` follows the fixture list it mutates.
- Tests: new suite `test-ci-container-marker.sh` (both `docker run` lines over a stub docker, the caller's override, the four entry steps of `python-ci-linux.yml`); new section `container` in `test-consumer-hooks.sh` (a guarded wrapper, a failing container run, the bare aggregator, a hub outside the repository) and `commit_container` (the index of a plain commit and of `git commit -a`, a failing container run, a linked worktree, the bare aggregator, a hub outside the repository), `paths` (the helper alone, through a symlinked root, a sibling that starts like the root); `test-mutation-workflow.sh` holds the marker to the image path; `actions-selftest.yml` checks it inside a real container on GitHub. 17 new mutants (`actions.container-marker-*`, `linux-lane.ci-tests-step-in-the-image`, `mutations.workflow-*-marker`, `lint-gates.hook-push-container-*`, `lint-gates.hook-commit-container-*`, `lint-gates.hook-container-*`).
- Not covered: `scripts/linux/pre-push-checks.sh` still runs on the host, and the Windows container action passes no marker.

## 2026-12-14 — The build guard counts real build processes, not text in a command line

- `reclaim-build-space.sh` skipped the amd64 chain's preflight reclaim because a shell whose `-c` string named `build-cross-chain.sh` matched `pgrep -f`. `apply-host-config.sh` refused on ShellCheck argument lists the same way.
- `_disk_guard_build_procs` in `01-core/disk-guard.sh` keeps `pgrep -f` as a prefilter, then reads each match's argv from `/proc`: the program must be a build script (run directly or by `bash`/`env`), or `buildctl`/`nerdctl` with a build verb. A live chain pidfile counts; a stale or garbage one does not; a missing `chain-lifecycle.sh` counts as busy. `apply-host-config.sh` now uses it. `install-nerdctl-full.sh` keeps its text match, because the binfmt suite runs it as a lone copied file.
- Proven: the new `test-build-guard-procs.sh` with real fixture processes, `test-reclaim-build-space.sh` against a real stub chain, and seven new `lib.build-guard-*` mutants that each turn the suite red. Not covered: processes of another user.

## 2026-12-14 — cerbero compiles through sccache

- cerbero 1.29.2 names `ccache` itself: `config/android.config` puts it in front of `CC` and `CXX`, and `build.py` sets `CMAKE_*_COMPILER_LAUNCHER=ccache`. `build-android-from-source.sh` now writes a shim named `ccache` that execs the resolver's launcher, and puts its dir first on `PATH` for the cerbero run only. The shim refuses ccache's own commands (`-s`, `-z`, `--version`) with exit 2. `use_ccache` follows the shim, not `/usr/bin/ccache`; under `USE_SCCACHE=0` there is no shim and `use_ccache` is off.
- cerbero's cargo inherits the environment, so the run calls `setup_sccache` after it unsets `RUSTC_WRAPPER`: gst-plugins-rs compiles through the same launcher.
- The five Android library RUNs drop the ccache mount together; nothing writes it, and the parity gate holds.
- Proven: the new `test-cerbero-compiler-cache.sh` (31 assertions) and eight mutants. On this host, the shim with sccache 0.21.0 and cerbero's Android flags gave a hit on the second compile, identical objects and 0 non-cacheable calls. Not proven: a real cerbero build, its hit rate, and gst-plugins-rs through the wrapper; the next Android chain run shows them.

## 2026-12-14 — sccache is mandatory; nothing falls back to ccache

- Owner decision: sccache is the only compiler cache on the Linux lane. `compiler_cache_launcher` prints the sccache launcher, or fails with an ERROR when sccache is absent or its server does not answer. `USE_SCCACHE=0` stays the deliberate opt-out: the resolver prints nothing and the stage builds uncached, with a warning. `ensure_ccache_env` is gone.
- Every call site takes the required policy (`|| return $?`, or `|| exit $?` in `build-gcc.sh` and `build-clang.sh`); the `|| true`, `|| x=""` and `|| printf ccache` forms are gone, and so are the callers' own `|| true` around `setup_ccache`, `setup_sccache` and `media_common_init`'s cache setup. `media_compiler_launcher`, the Vulkan SDK and `append_cmake_cache_linker_args` fail when the resolver is not loaded.
- `compiler-cache.sh`: `setup_ccache` keeps its name for its callers but wires only sccache, `setup_sccache` fails without sccache, and `_resolve_compiler_cache_launcher` has no ccache answer. IREE, ONNX Runtime, hailo, the riscv64 Flutter engine, opencv's CUDA wrap and the GPU helper lost their ccache branches; the app wheelhouse no longer installs ccache.
- The ccache cache mounts are gone from every RUN except two where ccache is the tool itself: emcc in the ONNX Runtime web build (sccache cannot cache emcc) and cerbero in the Android GStreamer build (cerbero supports only ccache). The four other Android library stages keep it too, since the parity gate holds all five identical. The images still ship ccache for their consumers.
- The last ccache users outside emcc and cerbero move too. `Dockerfile.amd`'s MIGraphX RUN loses its ccache mount, which no compile used. `compiler-cache-restore` and `container-ci-riscv64.yml` default to the sccache mount and cap alone. A consumer that passes its own `mounts` or `env` keeps them. The backend repair profile in `gpu_source_profile.py` re-binds `Dockerfile.amd`'s hash to the new bytes; that was a mount change, and no HIP build ran for it. Proven: the new `test-compiler-cache-action-defaults.sh`, the updated `migraphx_image_tests.py`, and five new mutants that each turn their suite red.
- ONNX Runtime's cache now turns on with `USE_CCACHE` alone; a missing ccache binary used to keep sccache off that build. The Meson files fail when the resolver is missing or fails; only the opt-out leaves Meson on plain `CC`/`CXX`.
- `test-compiler-cache-launcher.sh` now accepts only the required policy at every resolver and env call; new cases and mutants pin the failing resolver, the opt-out, the standalone resolver, the Meson files, the riscv64 engine and the compiling RUNs' mounts.

## 2026-12-14 — Linux installs the hub's sccache, and emcc compiles through it

- `sccache-release.yml` published `sccache-v0.21.0-3d067ce-iwithsysroot`; its `SHA256SUMS` matches all four archives here. Linux now installs it: new key `SCCACHE_LINUX_DOWNLOAD_BASE` (the hub's releases), `SCCACHE_LINUX_VERSION` = `SCCACHE_BUILD_ID`, and the three Linux sha256 pins. Windows keeps mozilla's 0.21.0 zip through `SCCACHE_DOWNLOAD_BASE`: its banner check would reject the hub id, and emcc does not run there.
- Renovate now watches only `SCCACHE_WINDOWS_VERSION`; `spec_sccache` moves the Windows zip alone, and the Linux pins are in `bump_versions.py`'s `MANUAL` list until mozilla ships the fix (BACKLOG).
- `install-sccache.sh` takes a hub build id and a `/sccache-v` base, and its read-back folds `0.21.0+3d067ce.iwithsysroot` to the pin.
- `40-build-wasm.sh` sets `EM_COMPILER_WRAPPER` to `compiler_cache_launcher`'s answer. The ccache dir, its S3 archive and `sccache_s3_fetch` / `sccache_s3_store` are gone; the archive `ccache/onnxruntime-web-<ORT_VERSION>.tar.gz` stays in the bucket, unread.
- Tests: new cases in `test-install-sccache.sh`, `test-sccache-hub-build.sh` and `test-onnx-wasm-passes.sh`; six mutants.
- Proven here: the released x86_64 binary prints `0.21.0+3d067ce.iwithsysroot`. emsdk 4.0.23's emcc through `sccache-launcher.sh` and that binary gave byte-identical objects and archives, a hit on the second compile, and no non-cacheable call. Not proven: a real ORT web build in the image. The next media RUN's `sccache-stats|` line proves it.

## 2026-12-14 — The hub's sccache build becomes v0.21.0 with -iwithsysroot

- mozilla's v0.21.0 marks every emcc compile non-cacheable: its clang parser does not know `-iwithsysroot`, which emcc passes behind `-Xclang`. `shared/upstream/sccache/patches/` now holds a one-line fix (a `take_arg!` preprocessor path argument plus a parser test), also proposed upstream.
- `SCCACHE_SOURCE_REV` moves to the `v0.21.0` tag's commit and `SCCACHE_BUILD_ID` to `0.21.0-3d067ce-iwithsysroot`. The #2809 ptxas patch left `patches/`; mozilla ships it since 0.20, and it no longer applies.
- New suite `test-sccache-hub-build.sh` and three mutants: the id names the rev, each patch is a `git am` patch, and the flag reaches the cache key.
- Proven: the patched build compiles with `build-sccache.sh` here, and emsdk 4.0.23's emcc through it gave a byte-identical object, a hit on the second compile and a CMake configure with no non-cacheable call. Not proven: the published release, and a real ORT web build through it. The images still install mozilla's release until `sccache-release.yml` has run and `versions.env` points at it.

## 2026-12-14 — `Compact-WslDisk.ps1` returns a WSL distro's freed space to Windows

- A host's C: fell to 4 GB free while its distro's `ext4.vhdx` held 766 GB. Removing about 400 GB of stale build trees freed the space inside WSL only: the file was not sparse, because `.wslconfig`'s `sparseVhd=true` applies only to new distros. Setting the flag and running `fstrim` returned about 6 GB, since blocks the guest had already discarded are never released again. A one-time compact took the file from 702 GB to 274 GB allocated.
- New `windows/scripts/host/Compact-WslDisk.ps1` does that compact. It resolves the distro's vhdx from the `Lxss` registry key (`-Distro`, default: the default distro), shuts WSL down and waits with a deadline, checks the free space, then clears the sparse flag, runs `diskpart compact vdisk` and sets the file sparse again. It logs to `-LogDir`, prints the allocated size and free space at each step, and takes `-WhatIf`. It treats a native tool's stderr as output, so wsl's "Sparse VHDs are experimental" note no longer stops Windows PowerShell 5.1.
- It runs under Windows PowerShell 5.1, so it omits `#requires -Version 7.0` (`repository-family.md`).
- New module `WindowsHostElevation.Common.psm1`, also 5.1-parsable, owns the elevation check: `Assert-HostAdministrator -Message`. `Compact-WslDisk.ps1` and `Clear-DiskSpace.ps1` import it; `Clear-DiskSpace.ps1` throws the same message as before. Proven by the new suite `WindowsHostElevation.Common.Tests.ps1`; 4 new mutants bite (`host.elevation-guard-*`).
- `rancher-desktop-linux-containers.md` § Getting disk space back from WSL replaces "The virtual disk only grows": find the space, free it in the guest, return it to Windows. `INDEX.md` and `windows-disk-usage.md` point there.
- Proven: new suite `Host.WslDiskCompact.Tests.ps1` (registry resolution, the free-space guard, stderr and exit codes, the wait deadline); `Bootstrap.Ps51Compat.Tests.ps1` now also keeps this script 5.1-parsable and refuses `??`, `&&` and `||` in both of its scripts; 8 new mutants bite (`host.wsl-compact-*`); a `-WhatIf` run and a parse under Windows PowerShell 5.1.
- Not proven: a compact by the script itself; the procedure it automates was run by hand.

## 2026-12-14 — The build-space reclaim removes stale build trees from `-build` volumes

- Finished one-off build trees in the C++ consumers' `/build` volume had filled a host's disk, and no step reached them: the `volumes` step removes only a whole unused volume, and only below the floor.
- `reclaim-build-space.sh` runs a new first step, `stale_build_trees`, at any free space. In every named volume whose name ends in `-build` (or each `--build-volume=NAME`), it removes a top-level entry when nothing anywhere under it was written for `--build-tree-age-days` (default 3), and logs each removal with its size. It also runs beside unrelated containers, such as a long-running service: a volume a running container mounts keeps its trees, and every tree stays when the mounts cannot be read. A build process still stops every step, and a running container still stops the floor-driven ones. `--dry-run` prints `would remove`.
- The floor-driven `volumes` step now also keeps every `-build` volume, next to the compile-cache names it already kept (`sccache`, `ccache`, `cargo`, `uv-cache`, `-uv`), so a full disk never wipes a whole build volume.
- Proven: new cases in `test-reclaim-build-space.sh` (old, fresh and deep-fresh trees, a volume mounted by name or by a path inside it, an unrelated container, unreadable mounts, a non-`-build` volume, `--build-volume`, the age flag, dry run, a met floor, kept build and cache volumes); 14 new mutants bite (`host.reclaim-build-trees-*`, `host.reclaim-build-process-stops-every-step`, `host.reclaim-container-skips-floor-steps`, `host.reclaim-keeps-build-volumes`).
- Not proven: a run against a real nerdctl store; this change enables no timer.

## 2026-12-14 — run-in-ci-image.sh runs every local container with both sccache levels

- The owner wants every local run in the container with sccache, disk level plus S3 level. The C++ consumers' wrappers passed no `--secret-file`, so their local runs had no S3 level, and their disk level died with the container unless the wrapper mounted a volume.
- **S3 level by default.** Without `--secret-file`, the runner mounts the host's key file (`KATAGLYPHIS_SCCACHE_S3_FILE`, else `~/.config/kataglyphis/sccache-s3.env`) when it exists. A key file that is not mode 600 fails the run, as `--secret-file` does. `--no-s3-level` or `KATAGLYPHIS_SCCACHE_S3=off` leaves it out. `--secret-file` together with `--no-s3-level` is refused. Through Rancher's distro the key file is skipped with a notice; an explicit `--secret-file` there is still refused.
- With the level on, the container starts the sccache server with it before the command. Otherwise the first compile would autostart a server without it, and the drain would fail the run.
- **Disk level by default.** With no caller volume at `SCCACHE_DIR` (default `/var/cache/sccache`), the runner mounts the named volume `<checkout directory, lowercased>-sccache` there. `--no-sccache-volume` leaves it out.
- **`RUSTC_WRAPPER` by default.** Without a caller's `--env RUSTC_WRAPPER=…`, the container points it at the image's `/opt/scripts/core/sccache-launcher.sh`, else at the checkout's `third_party/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh`. The images ship it empty. cc-rs wraps its C compiles only in a `RUSTC_WRAPPER` named `sccache`, so a build script's C stays uncached, not broken. `--env RUSTC_WRAPPER=` keeps it empty.
- **`KATAGLYPHIS_IN_CONTAINER=1` by default**, which the consumers' host-run guards read; a caller's value wins.
- Every run prints `run-in-ci-image.sh: sccache: disk level …, S3 level on|off (<reason>), RUSTC_WRAPPER …; KATAGLYPHIS_IN_CONTAINER=…` before the command.
- `sccache_s3_host_key_file` in `sccache-s3-level.sh` owns the key file's path. `init-sccache.sh`, `set-sccache-s3-level.sh` and `cross-stage-build.sh` call it instead of repeating the literal.
- New suite `test-run-in-ci-image-defaults.sh`. `test-run-in-ci-image-secret.sh` and `test-run-in-ci-image-wsl.sh` cover the auto mount, both opt-outs, the mode refusal, the Rancher skip and an explicit `--secret-file` that wins. The runner suites point `KATAGLYPHIS_SCCACHE_S3_FILE` at a path of their own, so a host key file does not leak into them. 18 new mutants.
- Consumers need only the pin bump. A wrapper's own `--volume <repo>-sccache:/var/cache/sccache` and `--env KATAGLYPHIS_IN_CONTAINER=1` still work, and both can go.

## 2026-12-14 — A full sccache cache that misses names its cap

- A C++ consumer's clang debug lane had 0 hits in 584 compiles on run after run, with `Cache size` at its 1,200 MiB cap; the stats said only "cache may be dead".
- Cause: one cold run of that lane leaves 1,688 MiB, so LRU evicts the build's first entries before the run ends and the saved archive holds only its tail. Hash keys were stable: uncapped, a second cold build in a fresh container hit 574 of 586; under the 1,200 MiB cap it hit 0, as in CI.
- `dump_compiler_cache_stats` reads exact sizes from sccache's JSON stats and, for a cache within 10 % of its cap that served under half the requests, warns that the cap is below the working set.
- New suite `test-sccache-cap-bound.sh`; six mutants. `build-cache-tiers.md` explains the mechanism, `sccache-standard.md` lists the trap.

## 2026-12-14 — Media final installs the OpenMP OpenBLAS before it proves the free-threaded torch

- The amd64 chain's media stage failed in `finalize-media.sh`: the free-threaded proof of `torch-2.15.0+openblas` (cp315t) could not load `libopenblas.so.0`. The chain's `+openblas` torch is never auditwheel-repaired, and only `setup-torch-venv.sh` in the package stage installed `libopenblas0-openmp`.
- `openblas_torch_runtime_install` (`platform.sh`) is now the one helper. It installs `libopenblas0-openmp` and selects it with `openblas_select_openmp`, and only when a wheel store holds a `+openblas` torch. Media final's `install-deps.sh` calls it for `/opt/wheels` and `/opt/wheels-free-threaded`, and fails the stage if it fails. `setup-torch-venv.sh` calls the same helper instead of its own copy. ROCm, arm64 and riscv64 install nothing.
- The non-free-threaded torch is not loaded in media final: `smoke-media.sh` imports torch only from `/opt/venv`, which the package stage builds.
- Proven: new cases in `test-openblas-torch.sh`, which cover the free-threaded store alone, a ROCm wheel, a failed apt install, the order in `finalize-media.sh` and the fatal exit. Five new mutants turn it red, and two are re-anchored. Not proven: a media run; the next amd64 chain proves it.

## 2026-12-14 — The hub runs its own nightly model: a pull request runs the cheap gates, develop its full round nightly

- New `nightly.yml` (*Nightly · develop when it moved*): daily at 01:07 UTC, before every consumer's, and on dispatch with `force`. It calls the local `nightly-gate.yml`, then `linux-x64.yml`, `docs.yml` and `windows-x64.yml` when `develop` moved, and ends in the `Nightly verdict` job through the local `nightly-verdict` action. The docs lane `needs:` the Linux lane, so a red round publishes nothing.
- `linux-x64.yml` and `docs.yml` take `workflow_call` and lose their push to `develop`. `linux-x64.yml` loses its push to `main` as well, since the nightly run graded that commit; `docs.yml` keeps it for the `main` site. On a pull request, preflight, the nine mutation shards and the site skip by a job-level `if:`; `submodule-cycles` and `Type-check Sphinx configuration` still run. `docs.yml` passes `publish-on-schedule: true`, so the nightly run publishes the develop site.
- `windows-x64.yml` (PowerShell lint, Pester, patch drift; no build) becomes a nightly lane: `workflow_call` and dispatch only, no push and no pull request. Nothing on `main` needed its push.
- `docs.yml` and `llm-stack-serving.yml` cancel a pull request's run when a newer push supersedes it. Every other run gets its own concurrency group, so no publish and no `develop` run is ever cancelled.
- Trigger fixes: `llm-stack-serving.yml` pushes only on `develop` and `main`, `ansible.yml` takes pull requests into `develop` and `main` only, `retry-disk-refusal.yml` retries the nightly run, and `develop-red.yml` watches hourly instead of twice an hour.
- `branch-and-release-strategy.md` § The hub's own nightly run, `ci-build-triggers.md`, `gate-operations.md`, `project-info.md` and the README badges say so.
- Proven: new suite `test-hub-nightly.sh`, and `Lint.AnalyzerPin.Tests.ps1` now pins the nightly call of the Windows lane instead of its push and PR paths; 14 new mutants bite (`linux-lane.hub-*`, `windows-lane.hub-*`, `docs-site.hub-*`, `release.hub-nightly-*`).
- Not proven: a real scheduled run. `develop`'s required checks still list preflight, the nine mutation shards and the docs site, which a pull request no longer reports: they must leave the protection before this merges.

## 2026-12-14 — The drain finds sccache 0.21's failed S3 writes again

- The amd64 compiler stage failed its S3 check: 31 of 11752 writes failed, and the drain re-put "0 of 0".
- sccache 0.21 logs a failed write only at `debug` and opendal's `warn`; the hub's empty `SCCACHE_LOG` kept errors only.
- The S3 server now starts with `opendal::services=warn` added to its filter. The drain re-puts only `write … failed` paths, and fails when the log names fewer than the stats count.
- Proven against the real 0.21.0 and a fake S3 that answers 503: before, FAIL with 0 of 0; after, 3 of 3 re-put and the check passes.
- Four `sccache.s3-*` mutants; one existing mutant follows the new call.

## 2026-12-14 — The nightly gate: cheap gates on develop, a nightly round when develop moved, `Nightly verdict` for `main`

- New reusable `nightly-gate.yml` and `linux/scripts/nightly-changed.sh`. The gate lists the caller's earlier completed runs on `develop` through the Actions API, leaves out this run and cancelled runs, and outputs `run`, `previous-sha` and `previous-conclusion`. `run` is `true` with no earlier run, with `force`, off `develop`, or when the newest earlier run graded another commit. A failed read fails the job.
- New action `nightly-verdict` (`linux/scripts/nightly-verdict.sh`) for the `Nightly verdict` job: red on a failed or cancelled gate or lane and on a moved `develop` whose every lane was skipped, and an unmoved `develop` copies the earlier conclusion.
- `compiler-cache-save` with `enabled: auto`, and `container-ci-windows.yml`'s cache save, also save on a scheduled run of the default branch.
- `build-docs.yml` and `docs-pages.yml` take `publish-on-schedule` (default `false`). `await-green-runs.sh` takes `AWAIT_EVENT` (default `push`); `build-docs.yml` passes `schedule` in a scheduled run and `push` otherwise, so a dispatch still waits on the commit's push runs.
- Additive: no caller changes, and no repository's triggers change here. `branch-and-release-strategy.md` describes the model (local verification before a merge into `develop`, the nightly run, the `main` ruleset), `adopting-in-a-new-project.md` holds the `nightly.yml` template, `ci-build-triggers.md` says no consumer runs it yet.
- Proven: new suites `test-nightly-changed.sh`, `test-nightly-verdict.sh` and `test-compiler-cache-save.sh`, new cases in `test-await-green-runs.sh` and `test-docs-site.sh`; 22 new mutants bite (`release.nightly-*`, `actions.compiler-cache-save-schedule`, `windows-lane.compiler-cache-save-schedule`, `docs-site.await-green-event*`, `docs-site.build-docs-*-schedule`, `docs-site.docs-pages-publish-on-schedule`).
- Not proven: a real scheduled run, the API's ordering of the runs list, and a ruleset holding against `git push <sha>:main`. The hub's own nightly run proves them.

## 2026-12-14 — Renovate clones the hub's docs submodule

- Lock maintenance #733 failed its artifact update: `docs/uv.lock` takes the Sphinx theme by path from `third_party/DocumANTation`, which Renovate did not clone.
- `.github/renovate.json` sets `cloneSubmodules`; the shared preset does not, so consumers clone nothing extra.
- New suite `test-renovate-submodule-locks.sh` ties a locked path source inside a submodule to that setting; two mutants.

## 2026-12-14 — The OpenVINO plugin EP moves to 1.9.0, which builds against ONNX Runtime 1.31

- `ORT_OPENVINO_EP_VERSION` 1.8.1 → 1.9.0, with its archive sha256. The amd64 media build failed in `onnxruntime-ep-openvino`: 1.8.1's `ov_factory.cc` uses `Ort::Experimental::EpContextConfig`, which ONNX Runtime 1.31.1 names `Ort::EpContextConfig`; 1.9.0 uses the new name. Its `deps.cmake` pins (GSL, JSON, googletest) and the OpenVINO 2026.4 floor are unchanged. Its new protobuf and ONNX fetch (`cmake/onnx_proto.cmake`) only runs when `OVEP_PLUGIN_PRODUCTION_BUILD` is OFF; our build sets it ON.
- Not proven: the plugin build itself; the next amd64 media run proves it.

## 2026-12-14 — The target Cargo receipts no longer depend on the image's environment

- `target_cargo_pipeline_tests.py` runs its bash captures without `TARGET_ARCH`, `TARGETARCH`, `CC`, `CXX`, `CHILD_STATE` and `BINDING` from the caller. The receipts freeze `declare -p`, and the current family image exports `TARGET_ARCH`, so all 1728 receipts read `declare -x` and the suite failed unmutated, taking its 43 mutation entries with it.
- Proven: the suite passes in the image with `TARGET_ARCH` exported and with it unset; all 43 `lib.target-cargo-*` entries bite.

## 2026-12-14 — The QNN cache mount is shared, and no call site names ccache

- The five QNN-resolving RUNs of `Dockerfile.media` mount `qnn-sdk-<arch>` with `sharing=shared`. With `locked`, the amd64 chain's `onnxruntime-gpu` and `onnxruntime-genai-verify` steps waited 14 to 16 minutes each behind litert, tvm and the app wheelhouse, which hold the mount for their whole build, though QNN is off on amd64. `qnn_pinned_community_zip` now fetches into `qairt-<v>.zip.<pid>.part` and renames only a verified download onto the zip; a failed fetch leaves no file.
- `append_cmake_cache_linker_args` takes the resolver's pick even where no `ccache` binary exists, pins nothing when the resolver finds no cache, and no longer hides the resolver's warning or falls back to `ccache` by name. A caller without `common.sh` fails loudly.
- IREE's wheelhouse does the same: no `ccache` fallback, ccache's size and sloppiness only when the resolver picked ccache, and the log names the real launcher instead of "IREE ccache ON". A failed cache setup stops the build. ccache's limit is read with `ccache --get-config max_size`; the old `awk` never matched `ccache -p`.
- Proven: `test-iree-compiler-cache.sh` (new), new cases in `test-cmake-compiler-cache-pin.sh` and `test-qnn-community-zip.sh`, and eight mutants that each turn their suite red. Not proven: a chain run with the shared mount; the next amd64 media run should show both onnxruntime steps finishing in seconds.

## 2026-12-14 — The CPU torch's oneDNN check reads what torch built with

- The amd64 chain's media stage built the CPU torch for 71 minutes, then failed its own check: `CMakeCache.txt lacks USE_MKLDNN:BOOL=ON`. Torch 2.15 configures through scikit-build-core and `cmake/EnvVarForwarding.cmake`, which stores a forwarded `USE_*` as a STRING (`USE_MKLDNN:STRING=1`); the cache keeps it even when a dependent option drops it.
- `_torch_assert_openblas_omp` now reads oneDNN from `build/env_forwarded.txt`, the effective values torch records at the end of configure. The BLAS and libgomp lines still come from the cache.
- Cases in `test-torch-rocm-build.sh` for the 2.15 layout, a dropped option and a missing record; two mutants.
