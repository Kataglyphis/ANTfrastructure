<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Documentation index — who owns which topic

This index names each topic's one owning page. Link the owner; never restate it.
Consumers link here or to a page below, so a reorganised hub changes only this page. Add a
row for each new page: the `doc-links` gate fails a page without one.

## Where does a piece of knowledge belong?

Ask: would this still be true in a different project?

- Yes: it belongs in the hub, and the consumer links it.
- No: it belongs in the consumer.

One topic often splits. Allowing the `bindFlt` and `wcifs` filters on a Dev Drive is the hub's;
Dart's `copySync` failing on a bind mount is OmniAccelerANT's, because only a Flutter app hits it.
The `#requires -Version 7.0` rule for the build modules is the hub's; which modules a project
imports is the project's. A keyword check cannot tell restating from applying, so a person reviews
the split. Where a rule, a mechanism, a change or a decision goes inside one repository:
[writing-docs.md § Where text goes](writing-docs.md#where-text-goes).

## Topic → owning document

### Start here

| Topic | Page |
|---|---|
| Rules for agents, the family rules, the canonical commands | [`../AGENTS.md`](../AGENTS.md) |
| The repositories, who uses whom, their layout, shared GitHub settings, merged branches, the README rule, contributing, licence, contact | [`repository-family.md`](repository-family.md) |
| Writing a page, a rule, a failure entry or a README; the word budgets | [`writing-docs.md`](writing-docs.md) |
| Family terms: admission, census, chain, closure, floor, lane, proof, ratchet, receipt | [`glossary.md`](glossary.md) |
| Owner decisions with their dates and reasons | [`decisions.md`](decisions.md) |
| What is published, what is in it, tags, the feature matrix, the repo map | [`overview.md`](overview.md) |
| Wiring a new project to the hub: submodule, resolver, actions, hooks, submodule upkeep | [`adopting-in-a-new-project.md`](adopting-in-a-new-project.md) |
| An error message: symptom, cause, fix | [`failure-modes.md`](failure-modes.md) |
| Linux and cross-lane failures | [`linux-cross-failures.md`](linux-cross-failures.md) |
| Runtime smoke failures after the add-on split, a Vulkan SDK or a Firefox bump | [`runtime-smoke-addon-failures.md`](runtime-smoke-addon-failures.md) |
| Windows failures: networking, buildkitd, Stevedore | [`windows-failures.md`](windows-failures.md) |
| Windows failures: the hcsshim layer store | [`windows-layer-failures.md`](windows-layer-failures.md) |
| Windows failures: stalled steps, unreadable files | [`windows-stall-failures.md`](windows-stall-failures.md) |
| Windows failures: GPU SDKs, ONNX Runtime, IREE, TVM, QNN | [`windows-gpu-ml-failures.md`](windows-gpu-ml-failures.md) |
| Windows failures: FFmpeg, GStreamer, WebRTC | [`windows-media-failures.md`](windows-media-failures.md) |
| Windows failures: arm64, riscv64, cross builds | [`windows-cross-failures.md`](windows-cross-failures.md) |
| Windows failures: compile, link, sccache | [`windows-compile-failures.md`](windows-compile-failures.md) |
| Windows failures: scripts, CI, fetches | [`windows-script-failures.md`](windows-script-failures.md) |
| GPU, toolchain, CI and cache failures | [`other-failures.md`](other-failures.md) |
| Prerequisites, tests, roadmap, repository size, the hub's docs build | [`project-info.md`](project-info.md) |
| Models and scenes outside the code: ModelANT, AssetANT, the SHA-256 lock | [`data-repositories.md`](data-repositories.md) |
| Language AI across the family: the engine, the text contract, `LAI-*` ids | [`language-ai.md`](language-ai.md) |
| What `:latest` promises a consumer; running checks locally first | [`consumer-image-contract.md`](consumer-image-contract.md) |
| Consumer acceptance and replay before a tag moves | [`image-acceptance.md`](image-acceptance.md) |
| GPU package receipts: files, CI identity, promotion limits | [`gpu-artifact-receipts.md`](gpu-artifact-receipts.md) |
| A GPU package from build to release: variants, names, clean host, your own check, promotion | [`gpu-hand-receipts.md`](gpu-hand-receipts.md) |
| Checking finished Linux GPU packages: the image, the whole candidate, your layout, the ONNX Runtime it loads, handover | [`linux-gpu-package-checks.md`](linux-gpu-package-checks.md) |
| Building a Windows MSI: the hub's one WiX source, its facts, your additions, upgrades | [`msi-packages.md`](msi-packages.md) |
| GStreamer plugins and the VC++ runtime in a Windows package | [`windows-package-runtime.md`](windows-package-runtime.md) |
| Checking a finished Windows installer: install, start, remove | [`windows-installed-package-check.md`](windows-installed-package-check.md) |
| ONNX Runtime's one source, the chain, and its guards | [`onnxruntime-single-source.md`](onnxruntime-single-source.md) |
| Proving in CMake that ONNX Runtime and GenAI are the chain's; AMD's plugin module | [`chain-onnxruntime-in-cmake.md`](chain-onnxruntime-in-cmake.md) |
| ORT run paths: final at build time, the packaging pass; a C++ program that crashes after DNNL | [`ort-run-paths.md`](ort-run-paths.md) |
| Playwright's Firefox ORT, registered in the census by hash | [`browser-private-ort.md`](browser-private-ort.md) |
| Bundled software's licences and their obligations; adding a dependency | [`third-party-licenses.md`](third-party-licenses.md) |
| FFmpeg, x264, x265, dav1d and libvpl licence texts and sources | [`licence-staging.md`](licence-staging.md) |
| A product package's third-party notices, its inventory and the tree reader | [`third-party-notices.md`](third-party-notices.md) |
| A native library's license, copyright and texts; a version pin that moved | [`native-license-catalogue.md`](native-license-catalogue.md) |
| GPL and LGPL parts in the Windows installers | [`gpl-windows-installers.md`](gpl-windows-installers.md) |
| Known vulnerabilities: `security-audit.sh`, `grype` | [`vulnerability-scanning.md`](vulnerability-scanning.md) |
| The SBOM, its curated half ([`deps/sbom-curated.spdx.json`](deps/sbom-curated.spdx.json), from [`scripts/generate_sbom.py`](scripts/generate_sbom.py)) and its scanner half ([`sbom.yml`](../.github/workflows/sbom.yml)) | [`sbom.md`](sbom.md) |
| Recurring host and proof scripts, run artifacts, authorized cleanup | [`local-proof-workflows.md`](local-proof-workflows.md) |

### Linux images

| Topic | Page |
|---|---|
| Building in the Linux image, presets, packages that run outside it | [`linux-build-basics.md`](linux-build-basics.md) |
| Package launchers: the list of glibc's libraries, a launcher's environment, GStreamer in a bundle | [`linux-package-launchers.md`](linux-package-launchers.md) |
| The cross chain: stages, commands, handoff, push and publish rules | [`linux-cross-builds.md`](linux-cross-builds.md) |
| Stage uploads beside the next build | [`stage-uploads.md`](stage-uploads.md) |
| Building `:latest`, nvidia and rocm in a row; uploads beside the next build; one arch at a time on a small disk | [`family-run.md`](family-run.md) |
| The autopilot pinned to one commit; why `:latest` never moves backwards | [`chain-autopilot-pin.md`](chain-autopilot-pin.md) |
| Cross-build verification and failure classes; GCC sanitizers | [`cross-build-verification.md`](cross-build-verification.md) |
| CUDA, ROCm, SBSA, DeepStream, TensorRT, Intel GPU, Hailo and Jetson | [`linux-accelerator-images.md`](linux-accelerator-images.md) |
| Hailo in the image chain | [`hailo-support.md`](hailo-support.md) |
| `:latest-slim` | [`slim-image.md`](slim-image.md) |
| `:latest-gates` | [`gates-image.md`](gates-image.md) |
| `wasm-bindgen` in `:latest` | [`image-wasm-bindgen.md`](image-wasm-bindgen.md) |
| Browser AI runtimes, [Safari](web-ai-runtimes.md#safari) included | [`web-ai-runtimes.md`](web-ai-runtimes.md) |
| `:latest-esp` and other add-ons | [`addon-images.md`](addon-images.md) |
| Python on Android | [`android-python.md`](android-python.md) |
| Android SDK, NDK and CMake in an app's Gradle build | [`addon-images.md`](addon-images.md#an-app-builds-on-the-images-sdk-parts) |
| Why a built component can vanish before `:latest` | [`artifact-copy-completeness.md`](artifact-copy-completeness.md) |
| The foreign-arch Vulkan SDK | [`vulkan-foreign-arch-sdk.md`](vulkan-foreign-arch-sdk.md) |
| The amd64 `x86-64-v3` floor | [`amd64-x86-64-v3-baseline.md`](amd64-x86-64-v3-baseline.md) |
| The riscv64 RVA23 floor | [`riscv64-rva23-baseline.md`](riscv64-rva23-baseline.md) |
| riscv64 consumer lanes: build on amd64, test under QEMU | [`riscv64-cross-test-lanes.md`](riscv64-cross-test-lanes.md) |
| riscv64 `/opt/venv` parity | [`riscv64-venv-parity.md`](riscv64-venv-parity.md) |
| riscv64 uv cache seed: the free-threaded Meson loader path | [`riscv64-uv-cache-seed.md`](riscv64-uv-cache-seed.md) |
| onnxruntime-genai on riscv64 | [`gen1-riscv64-genai.md`](gen1-riscv64-genai.md) |
| IREE's two-stage cross build | [`iree-two-stage-build.md`](iree-two-stage-build.md) |
| PyAV's wheel | [`pyav.md`](pyav.md) |
| QNN and QAIRT on Linux arm64 | [`qnn-linux.md`](qnn-linux.md) |
| The NPU of a Snapdragon PC: packaging, options, speed | [`qnn-windows.md`](qnn-windows.md) |
| GStreamer tensor inference | [`gstreamer-tensor-inference.md`](gstreamer-tensor-inference.md) |
| Runtime services, raw `gst-launch-1.0` pipelines, Android GStreamer, the webserver image | [`runtime-services.md`](runtime-services.md) |
| The offline secret scan per arch | [`gitleaks-offline-evaluation.md`](gitleaks-offline-evaluation.md) |
| Setting up a Linux build host: drivers, rootless stack, disk, apt, UFW, RustDesk, WSL2 checks | [`linux-host-setup.md`](linux-host-setup.md) |
| Automated RustDesk updates on Linux and Windows | [`rustdesk-updates.md`](rustdesk-updates.md) |
| Updating Windows PCs that are not always on, by one click | [`pc-updates.md`](pc-updates.md) |
| Rootless container runs | [`rootless-container-runs.md`](rootless-container-runs.md) |
| Freeing disk space on any host: one command, the daily run, its permission | [`automatic-reclaim.md`](automatic-reclaim.md) |
| Linux containers on a Windows host: wslc, WSL2, mounts, what wslc cannot run | [`linux-containers-on-windows.md`](linux-containers-on-windows.md) |
| Getting disk space back from WSL: `disk-hogs.sh`, `Compact-WslDisk.ps1` | [`linux-containers-on-windows.md`](linux-containers-on-windows.md#getting-disk-space-back-from-wsl) |
| WSL writes fail while C: has room, or WSL stops with `ERROR_FILE_CORRUPT`: `Repair-WslDisk.ps1` | [`wsl-disk-repair.md`](wsl-disk-repair.md) |
| No `wsl` call returns: `Restart-WslService.ps1`. Slow SSD: `Update-SsdTrim.ps1` | [`wsl-disk-repair.md`](wsl-disk-repair.md#no-wsl-call-returns) |
| Container images of a WSL distro on their own vhdx: `New-WslImageDisk.ps1`, `image-disk.sh` | [`wsl-image-disk.md`](wsl-image-disk.md) |
| General Linux commands, not repo-specific | [`linux-reference.md`](linux-reference.md) |

### Windows image

| Topic | Page |
|---|---|
| The image: what is installed, entrypoint, the reusable module | [`windows-builds.md`](windows-builds.md) |
| Rules not to regress when editing `windows/` | [`windows-build-invariants.md`](windows-build-invariants.md) |
| Lanes: BuildKit, nerdctl, isolation, local tags, resuming | [`windows-build-lanes.md`](windows-build-lanes.md) |
| The component matrix, build commands and prerequisites | [`windows-build-matrix.md`](windows-build-matrix.md) |
| The scripts, the pin suite, the structural test helpers | [`windows-script-reference.md`](windows-script-reference.md) |
| The diagnostic probes under `windows/scripts/diagnostics/` | [`windows-diagnostic-probes.md`](windows-diagnostic-probes.md) |
| clang-cl, lld-link and LLVM assemblers for every Windows build; the Rich-header smoke gate | [`windows-clang-cl.md`](windows-clang-cl.md) |
| Patch policy, ONNX Runtime sources, smoke tests | [`windows-sources-and-smoke.md`](windows-sources-and-smoke.md) |
| CPU and memory envelope, sccache levels, Bazel's cache, GPU in containers | [`windows-build-resources.md`](windows-build-resources.md) |
| Bind mount versus tar-pipe, Dev Drive filters, data-root, the hosted-runner prologue | [`windows-container-build-performance.md`](windows-container-build-performance.md) |
| The arm64 bundle, the clang-cl cross lane, consumer cross lanes, TensorRT plugin EPs | [`windows-cross-builds.md`](windows-cross-builds.md) |
| ROCm on the Windows lane | [`windows-rocm.md`](windows-rocm.md) |
| NVIDIA runtime provenance | [`windows-nvidia-runtime-evidence-2026-10-30.md`](windows-nvidia-runtime-evidence-2026-10-30.md) |
| clang-cl sanitizers | [`windows-clang-cl-sanitizers.md`](windows-clang-cl-sanitizers.md) |
| Stevedore fixes, recurring delegated maintenance, ghcr login, service recovery | [`windows-stevedore-and-docker.md`](windows-stevedore-and-docker.md) |
| Delegated one-shot image plans, approval, task ACL and receipts | [`windows-delegated-one-shot.md`](windows-delegated-one-shot.md) |
| Fresh Windows host setup, SSH agent, RustDesk, host disk reclaim | [`windows-host-setup.md`](windows-host-setup.md) |
| Run ROCm on an AMD card under WSL | [`linux-amd-wsl.md`](linux-amd-wsl.md) |
| Let a Windows machine into another host by SSH key | [`ssh-host-keys.md`](ssh-host-keys.md) |
| Where a Windows system drive's space goes | [`windows-disk-usage.md`](windows-disk-usage.md) |
| GPU test runs on a Windows host | [`windows-gpu-test-runs.md`](windows-gpu-test-runs.md) |
| A Windows-on-Arm laptop as a development host | [`windows-on-arm-dev-host.md`](windows-on-arm-dev-host.md) |
| The agentic loop's PowerShell module | [`windows-agentic-loop.md`](windows-agentic-loop.md) |
| The agentic loop's build matrix and sanitizer environment | [`agentic-loop-build-matrix.md`](agentic-loop-build-matrix.md) |
| General Windows and PowerShell commands, not repo-specific | [`windows-reference.md`](windows-reference.md) |

### Caches and build resources

| Topic | Page |
|---|---|
| The sccache standard on every host | [`sccache-standard.md`](sccache-standard.md) |
| What is cached where, the shared S3 level, caching discipline | [`build-cache-tiers.md`](build-cache-tiers.md) |
| How CI makes a compiler cache smaller before GitHub stores it | [`ci-compiler-cache-pack.md`](ci-compiler-cache-pack.md) |
| Job counts, per-job memory, CPU caps, small hosts | [`build-parallelism-memory-tuning.md`](build-parallelism-memory-tuning.md) |
| Watching resources; finding the real error in a build log | [`build-resource-monitoring.md`](build-resource-monitoring.md) |
| Giving a build a credential without baking it in | [`build-secrets.md`](build-secrets.md) |
| GCC header units | [`gcc-header-units.md`](gcc-header-units.md) |
| Compiling Slang shaders to SPIR-V and WGSL | [`slang-shader-compilation.md`](slang-shader-compilation.md) |

### CI, gates and tooling

| Topic | Page |
|---|---|
| Branches, CI rounds, releases, `release-publish.yml` | [`branch-and-release-strategy.md`](branch-and-release-strategy.md) |
| A release that does not build the same commit twice, `release-finished.yml` | [`release-build-once.md`](release-build-once.md) |
| Quick tests for every change, all tests every night | [`quick-and-full-tests.md`](quick-and-full-tests.md) |
| Bundling small changes; skipping a build the pull request proved | [`save-runner-time.md`](save-runner-time.md) |
| Version numbers, tags, release titles, the latest-release badge | [`versioning.md`](versioning.md) |
| Which lanes run when; small checks in one job | [`ci-build-triggers.md`](ci-build-triggers.md), [`one-lint-job.md`](one-lint-job.md) |
| Local runs that GitHub then skips | [`proof-receipts.md`](proof-receipts.md), for apps [`lane-receipts.md`](lane-receipts.md) |
| Reading pipeline status with `gh`; the `develop-red` issues | [`github-cli-pipeline-monitoring.md`](github-cli-pipeline-monitoring.md) |
| Hub references in consumer workflows, `@develop` and nothing else | [`consumer-workflow-refs.md`](consumer-workflow-refs.md) |
| Who calls which hub entry point | [`consumer-inventory.md`](consumer-inventory.md) |
| Weekly fleet health | [`fleet-health.md`](fleet-health.md) |
| The shared Bash libraries, shell safety, `run-lint-gates.sh`, `run-in-ci-image.sh`, the API generator | [`shared-script-libraries.md`](shared-script-libraries.md) |
| Python CI lanes, `uv` traps, the Windows driver, artifact retention, speed | [`python-ci.md`](python-ci.md), [`python-lane-speed.md`](python-lane-speed.md) |
| A CMake product's Windows build with a thin `Build-Windows.ps1` | [`cmake-product-build.md`](cmake-product-build.md) |
| A Python app as a relocatable folder and its packages | [`python-app-bundles.md`](python-app-bundles.md) |
| An app package's description, licence, version history and update address | [`app-package-metadata.md`](app-package-metadata.md) |
| A Flatpak of that Python app, `flatpak_id` and its grants | [`python-app-flatpak.md`](python-app-flatpak.md) |
| Its window, its models | [`python-app-flet.md`](python-app-flet.md), [`python-app-genai.md`](python-app-genai.md) |
| A C++ consumer's CMake presets: the hidden `kataglyphis-*` bases in `cmake/presets/`, the move census, `CMakePresets.Integrity.Tests.ps1` | [`../cmake/README.md`](../cmake/README.md#presets) |
| C++, Python and Dart tooling: formatters, `dart format`, coverage floors | [`cpp-and-python-tooling.md`](cpp-and-python-tooling.md) |
| The gate catalogue, one section per gate | [`code-quality-tooling.md`](code-quality-tooling.md) |
| Where the gates run, the allowlist contract, proving a gate can go red | [`gate-operations.md`](gate-operations.md) |
| Which script suites a change runs, the suite declarations, the unit and integration tiers | [`test-tiers.md`](test-tiers.md) |
| Gate reports and the proof registry | [`gate-reports.md`](gate-reports.md) |
| Line endings: the `crlf-blobs` commit gate, LF agent clones on Windows | [`line-endings.md`](line-endings.md) |
| Which gate has a test, a mutation or neither | [`code-quality-gates.md`](code-quality-gates.md) |
| The mutation gate | [`mutation-gate.md`](mutation-gate.md) |
| Capping what a push proves on a slow host | [`push-budget.md`](push-budget.md) |
| Merging parallel branches: the append-only merge driver | [`parallel-branch-merges.md`](parallel-branch-merges.md) |
| The mutation gate's Windows lane and its marker gate, `pester-lane` | [`mutation-gate-windows-lane.md`](mutation-gate-windows-lane.md) |
| Code size, comment size, complexity, dead functions | [`size-and-complexity-gates.md`](size-and-complexity-gates.md) |
| README length and badges, doc prose, doc links, AGENTS drift, doc dupes against the hub | [`readme-and-docs-gates.md`](readme-and-docs-gates.md) |
| Dockerfile lint, the shellcheck ratchet, shell patterns | [`shell-and-container-gates.md`](shell-and-container-gates.md) |
| Code dupes and environment-knob contracts | [`duplication-and-knob-contracts.md`](duplication-and-knob-contracts.md) |
| Gates that left the unproven list | [`gate-history.md`](gate-history.md) |
| Renovate, run locally; Renovate driver invariants | [`dependency-updates.md`](dependency-updates.md) |
| How the Renovate driver edits a value, and when it refuses | [`dependency-rewrite-driver.md`](dependency-rewrite-driver.md) |
| Pins, `versions.env`, `tool-pins.env`, lockfiles, version bumps | [`dependency-pins-and-lockfiles.md`](dependency-pins-and-lockfiles.md) |
| The repository fleet, the source of truth, CMake dependencies | [`dependency-fleet-and-sources.md`](dependency-fleet-and-sources.md) |
| The daily GitHub cleanup: runs, artifacts, caches, branches | [`github-cleanup.md`](github-cleanup.md) |
| The scheduled Renovate report | [`renovate-scheduled-report.md`](renovate-scheduled-report.md) |
| Building, checking and publishing a docs site | [`docs-sites.md`](docs-sites.md) |
| The one layout of every docs site, and what its README decides | [`docs-site-structure.md`](docs-site-structure.md) |
| The switcher between the family's docs sites, on dartdoc and rustdoc pages | [`docs-family-menu.md`](docs-family-menu.md) |
| Publishing lane results as Shields endpoints on a Pages branch | [`lane-badges.md`](lane-badges.md) |
| Publishing over FTP | [`ftp-deploys.md`](ftp-deploys.md) |
| A local Forgejo mirror | [`forgejo-local-mirror.md`](forgejo-local-mirror.md) |
| GenieX on Snapdragon: an on-device OpenAI-compatible server | [`geniex-local-ai-setup.md`](geniex-local-ai-setup.md) |
| Mistral Vibe with GLM-5.2 | [`mistral-vibe-glm-setup.md`](mistral-vibe-glm-setup.md) |

### Owned here, outside `docs/`

| Topic | Where |
|---|---|
| Recording with OBS: a webcam whose blurred background follows you | [`../shared/obs/README.md`](../shared/obs/README.md) |
| CI composite actions and their self-test | [`../.github/actions/README.md`](../.github/actions/README.md) |
| Reusable workflows: Python lanes, the Windows container lane, docs, release, lane badges, lint gates, submodule pins | [`python-ci-linux.yml`](../.github/workflows/python-ci-linux.yml), [`python-ci-windows.yml`](../.github/workflows/python-ci-windows.yml), [`container-ci-windows.yml`](../.github/workflows/container-ci-windows.yml), `build-docs.yml`, `release-publish.yml`, [`publish-lane-badges.yml`](../.github/workflows/publish-lane-badges.yml), `lint-gates.yml`, `submodule-pins.yml`, [`cmake-product-pester.yml`](../.github/workflows/cmake-product-pester.yml) |
| Canonical tool configs: clang-format, clang-tidy, gersemi, gcovr, pre-commit, Dart analysis, Ruff | [`../shared/config/README.md`](../shared/config/README.md) |
| Consumer templates: `AGENTS.md`, README, BACKLOG, `quality-report.toml` | [`../shared/templates/README.md`](../shared/templates/README.md) |
| Bootstrap templates and consumer git hooks | [`../shared/windows/templates/`](../shared/windows/templates/README.md), [`../shared/linux/templates/`](../shared/linux/templates/README.md) |
| CMake modules and sanitizers | [`../cmake/README.md`](../cmake/README.md) |
| The shared C++ headers: linking them, their tests | [`../shared/native/README.md`](../shared/native/README.md) |
| The Flutter web shell | [`../shared/web/README.md`](../shared/web/README.md) |
| PowerShell modules, resolved through `Resolve-BuildModule.ps1` | `windows/scripts/modules/` |
| Bash libraries and Python CI drivers | `linux/scripts/lib/`, `linux/scripts/01-core/`, `linux/scripts/02-toolchain/python/` |
| The LLM stack and its gateway | [`../linux/llm-stack/README.md`](../linux/llm-stack/README.md) |
| The shared sccache bucket's server | [`../linux/sccache-s3/README.md`](../linux/sccache-s3/README.md) |
| The home fleet's weekly update with Ansible | [`../linux/ansible/README.md`](../linux/ansible/README.md) |
| Fleet monitoring: exporters, Prometheus, Alertmanager, Grafana | [`../linux/monitoring/README.md`](../linux/monitoring/README.md) |
| Home Assistant's tracked configuration | [`../linux/homeassistant/README.md`](../linux/homeassistant/README.md) |
| Home network addresses: placeholders here, real values in the ignored `site.local.env` | [`../site.local.env.example`](../site.local.env.example) |
| LLM benchmarks and document AI | [OrchestrANT benchmarks](https://github.com/Kataglyphis/OrchestrANT/tree/main/benchmarks) |

### Records

Records hold history, not instructions. A live rule found only here moves to its owning page.

| Record | Page |
|---|---|
| Open gaps in the published images | [`../BACKLOG.md`](../BACKLOG.md) |
| What changed | [`../CHANGELOG.md`](../CHANGELOG.md), [`changelog-entries.md`](changelog-entries.md) |
| What the images leave out on purpose, and closed checks | [`image-decisions.md`](image-decisions.md) |
| What to read in a running chain's log | [`build-watch-list.md`](build-watch-list.md) |
| Open refactor work: Linux, Windows | [`refactoring-backlog.md`](refactoring-backlog.md), [`windows-refactor-backlog.md`](windows-refactor-backlog.md) |
| The local-patch register: record schema, gate, staleness job, filing checklist | [`patch-register.md`](patch-register.md) |
| Local patches to send upstream: Linux, Windows | [`upstreamable-patches.md`](upstreamable-patches.md), [`upstream-windows-patches.md`](upstream-windows-patches.md) |
| Linux upstream patch detail: toolchain, GStreamer, media, ML libraries, ONNX Runtime | [`upstream-patches-toolchain.md`](upstream-patches-toolchain.md), [`upstream-patches-gstreamer.md`](upstream-patches-gstreamer.md), [`upstream-patches-media.md`](upstream-patches-media.md), [`upstream-patches-ml.md`](upstream-patches-ml.md), [`upstream-patches-onnxruntime.md`](upstream-patches-onnxruntime.md) |
| Linux ML patch evidence: OpenCV, LiteRT and Hailo | [`upstream-patches-ml-evidence.md`](upstream-patches-ml-evidence.md) |
| The Windows upstream inventory, by upstream | [`ONNX Runtime`](upstream-windows-onnxruntime.md), [`GStreamer/meson media`](upstream-windows-media.md), [`GStreamer/meson evidence`](upstream-windows-media-evidence.md), [`LiteRT`](upstream-windows-litert.md), [`OpenCV and IREE`](upstream-windows-opencv-iree.md), [`native libraries`](upstream-windows-native.md), [`host and tools`](upstream-windows-host.md) |
| Windows FFmpeg and codec upstream inventory and evidence | [`upstream-windows-media-ffmpeg.md`](upstream-windows-media-ffmpeg.md#ffmpeg-evidence) |
| Consumer repositories' local changes to upstream code | [`upstream-consumer-patches.md`](upstream-consumer-patches.md) |
| Prepared upstream submissions and issue drafts | [`upstream/README.md`](upstream/README.md), [`hcsshim`](upstream/hcsshim-lost-shutdown-notification-issue.md), [`Windows-Containers`](upstream/windows-containers-lsm-session-event-hang.md), [`upstream-libstdcxx-c++23-nostdinc++.md`](upstream-libstdcxx-c++23-nostdinc++.md), [`../windows/upstream/README.md`](../windows/upstream/README.md), [`../linux/upstream/README.md`](../linux/upstream/README.md) |
| Changelog archives | [`2026-12-15`](changelog-archive-2026-12-15.md) · [`2026-12-13`](changelog-archive-2026-12-13.md) · [`2026-12-08`](changelog-archive-2026-12-08.md) · [`2026-12-06`](changelog-archive-2026-12-06.md) · [`2026-11-17`](changelog-archive-2026-11-17.md) · [`2026-11-14`](changelog-archive-2026-11-14.md) · [`2026-11-12`](changelog-archive-2026-11-12.md) · [`2026-11-06`](changelog-archive-2026-11-06.md) · [`2026-11-05`](changelog-archive-2026-11-05.md) · [`2026-11-04`](changelog-archive-2026-11-04.md) · [`2026-10-22`](changelog-archive-2026-10-22.md) · [`2026-10-19`](changelog-archive-2026-10-19.md) · [`2026-10-18`](changelog-archive-2026-10-18.md) · [`2026-10-12`](changelog-archive-2026-10-12.md) · [`2026-10-07`](changelog-archive-2026-10-07.md) · [`2026-09-30`](changelog-archive-2026-09-30.md) · [`2026-09-21`](changelog-archive-2026-09-21.md) · [`2026-09-07`](changelog-archive-2026-09-07.md) · [`2026-08-28`](changelog-archive-2026-08-28.md) · [`2026-08-13`](changelog-archive-2026-08-13.md) |
| Backlog archive | [`2026-12-02`](backlog-archive-2026-12-02.md) |
| Linux refactor archives | [`2026-08-10`](refactoring-backlog-archive-2026-08-10.md) · [`2026-08-27`](refactoring-backlog-archive-2026-08-27.md) · [`2026-08-30`](refactoring-backlog-archive-2026-08-30.md) · [`2026-08-31`](refactoring-backlog-archive-2026-08-31.md) · [`2026-09-02`](refactoring-backlog-archive-2026-09-02.md) · [`2026-09-03`](refactoring-backlog-archive-2026-09-03.md) · [`2026-09-07`](refactoring-backlog-archive-2026-09-07.md) · [`2026-09-09`](refactoring-backlog-archive-2026-09-09.md) · [`2026-09-17`](refactoring-backlog-archive-2026-09-17.md) · [`2026-10-23`](refactoring-backlog-archive-2026-10-23.md) |
| Windows backlog archives | [`2026-08-11`](windows-backlog-archive-2026-08-11.md) · [`2026-08-17`](windows-backlog-archive-2026-08-17.md) · [`2026-08-21`](windows-backlog-archive-2026-08-21.md) · [`2026-08-26`](windows-backlog-archive-2026-08-26.md) · [`2026-08-31`](windows-backlog-archive-2026-08-31.md) · [`2026-09-17`](windows-backlog-archive-2026-09-17.md) · [`2026-10-23`](windows-backlog-archive-2026-10-23.md) · [`2026-10-24`](windows-backlog-archive-2026-10-24.md) |

## Invariants by topic

The one-line rules under each project priority live on these pages.

| Section |
|---|
| [windows-build-invariants.md § Script, test and packaging invariants](windows-build-invariants.md#script-test-and-packaging-invariants) |
| [shared-script-libraries.md § Companion files a copied helper needs](shared-script-libraries.md#companion-files-a-copied-helper-needs) |
| [shared-script-libraries.md § Shell helper invariants](shared-script-libraries.md#shell-helper-invariants) |
| [shared-script-libraries.md § Key shared utilities](shared-script-libraries.md#key-shared-utilities) |
| [onnxruntime-single-source.md § Build, plugin and WebGPU invariants](onnxruntime-single-source.md#build-plugin-and-webgpu-invariants) |
| [gate-operations.md § Test harness and lint invariants](gate-operations.md#test-harness-and-lint-invariants) |
| [python-app-bundles.md § Packaging and licence invariants](python-app-bundles.md#packaging-and-licence-invariants) |
| [linux-accelerator-images.md § AMD source-stack invariants](linux-accelerator-images.md#amd-source-stack-invariants) |
| [image-acceptance.md § Acceptance invariants](image-acceptance.md#acceptance-invariants) |
| [cross-build-verification.md § Compiler and SDK proof invariants](cross-build-verification.md#compiler-and-sdk-proof-invariants) |
| [gpu-artifact-receipts.md § GPU workflow invariants](gpu-artifact-receipts.md#gpu-workflow-invariants) |
| [local-proof-workflows.md § Cleanup and relocation invariants](local-proof-workflows.md#cleanup-and-relocation-invariants) |
| [local-proof-workflows.md § Local launch and handoff invariants](local-proof-workflows.md#local-launch-and-handoff-invariants) |
| [dependency-updates.md § Renovate driver invariants](dependency-updates.md#renovate-driver-invariants) |
| [build-cache-tiers.md § Cache probe invariants](build-cache-tiers.md#cache-probe-invariants) |
| [python-ci.md § uv and free-threaded invariants](python-ci.md#uv-and-free-threaded-invariants) |
| [repository-family.md § Reuse invariants](repository-family.md#reuse-invariants) |
| [third-party-licenses.md § Source-original notice invariants](third-party-licenses.md#source-original-notice-invariants) |
| [windows-stevedore-and-docker.md § Delegated maintenance invariants](windows-stevedore-and-docker.md#delegated-maintenance-invariants) |
| [windows-delegated-one-shot.md § One-shot invariants](windows-delegated-one-shot.md#one-shot-invariants) |
| [branch-and-release-strategy.md § Release invariants](branch-and-release-strategy.md#release-invariants) |
| [windows-host-setup.md § Host disk reclaim](windows-host-setup.md#host-disk-reclaim) |
