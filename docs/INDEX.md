<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Documentation index — who owns which topic

**Consumer repos link ONE hop: here.** A consuming project's `AGENTS.md` points at this page (or
at a heading in one of the files below) instead of restating a procedure, so reorganising the
docs means fixing this page, not hunting links across every consumer repository.

**Why:** on 2026-08-11 the Dev Drive filter command was written out in three places —
`windows-builds.md` here, OmniAccelerANT's `AGENTS.md` and its `docs/source/platforms.md`. All
three copies were **wrong** the same way (unquoted filter list, missing `/volume`), while
`windows-container-build-performance.md` had the correct version the whole time *plus* a warning
that people get it wrong exactly that way. Copying caused it.

## Where does a piece of knowledge belong?

One question decides it:

> **Would this still be true in a different project?**

- **Yes** → it belongs here. The consumer links to it.
- **No** → it belongs in the consumer.

The two halves of one topic often split:

| Knowledge | Owner | Why |
|---|---|---|
| How to allow the `bindFlt`/`wcifs` filters on a Dev Drive | **here** | True for any repo on a Dev Drive |
| Dart's `copySync`/`renameSync` failing on a bind mount | OmniAccelerANT | Only matters because that app is Flutter |
| `--isolation process` caps, and never using it for `docker build` | **here** | A property of the engine and image |
| Which CMake presets a project ships, and their names | the project | Nobody else has those presets |
| The hidden base presets those presets inherit | **here** | Every C++ consumer sets them alike |
| The `#requires -Version 7.0` rule for the build modules | **here** | A property of the modules |
| Which of those modules a project imports | the project | Its own build |

## Topic → owning document

### Start here

| Looking for | Read |
|---|---|
| **An error message** — symptom → cause → fix, both lanes | [`failure-modes.md`](failure-modes.md) |
| Linux and cross-lane failures: the sessions, lanes and image builds that fail on Linux | [`linux-cross-failures.md`](linux-cross-failures.md) |
| Windows failures: the layer store, networking, buildkitd, Stevedore and the Windows build | [`windows-failures.md`](windows-failures.md) |
| Other failures: GPU, toolchain, CI and cache | [`other-failures.md`](other-failures.md) |
| **Wiring a new project to this repo** | [`adopting-in-a-new-project.md`](adopting-in-a-new-project.md) |
| **The family's repositories** — what each is and who vendors it, how one is laid out, **the README rule**, contributing, licence and contact | [`repository-family.md`](repository-family.md) |
| Writing docs: where text goes, the style rules with a before and after each, and templates for a topic page, a failure entry and an `AGENTS.md` "Common tasks" block | [`writing-docs.md`](writing-docs.md) |
| What a family term means: admission, census, chain, closure, companion, floor, lane, phase, proof, ratchet, receipt, seal | [`glossary.md`](glossary.md) |
| Owner decisions the docs cite, each with its date and reason | [`decisions.md`](decisions.md) |
| **Models and scenes outside the code** — ModelANT, AssetANT, the SHA-256 lock, the hub's fetcher `fetch-data-lock.py` and `kataglyphis_fetch_data`, what stays tracked | [`data-repositories.md`](data-repositories.md) |
| **Language AI across the family** — the owner's 2026-10-30 decisions, the one engine (chain GenAI), the text contract every binding offers, ModelANT's model packages and their search order, Llama and Gemma obligations, and the roadmap IDs (`LAI-*`) the backlogs name | [`language-ai.md`](language-ai.md) |
| What is published, what is in it, the feature matrix | [`overview.md`](overview.md) |
| **Consumer acceptance and replay for an immutable image** — the candidate, receipt and promotion policy | [`image-acceptance.md`](image-acceptance.md) |
| **GPU package receipt bindings** — exact files, CI identity, trust and promotion limits | [`gpu-artifact-receipts.md`](gpu-artifact-receipts.md) |
| Prerequisites, tests, roadmap, contribution, contact | [`project-info.md`](project-info.md) |
| **Repository size, what is large, and the 2026-10 history rewrite** | [`project-info.md` § Repository size](project-info.md#repository-size-and-large-files) |
| Licences of bundled software, what each one **obliges this project to do**, and the corresponding source for copyleft components | [`third-party-licenses.md`](third-party-licenses.md) |
| Local staging of the FFmpeg n9.1, x264 and x265 licence texts and source archives: the pins they resolve to, SHA-256 values and the owner's open judgements | [`licence-staging.md`](licence-staging.md) |
| **Known vulnerabilities** — the lockfile audit (`security-audit.sh`), running `grype`, and why the raw count misleads on these images | [`vulnerability-scanning.md`](vulnerability-scanning.md) |
| **SBOM** — generating it, and what it is for (CVE scanning, procurement, release diffs, policy gates) | [`sbom.md`](sbom.md) |
| **SBOM** — the curated half (source-built components, which no image scanner can see) | [`deps/sbom-curated.spdx.json`](deps/sbom-curated.spdx.json), generated by [`scripts/generate_sbom.py`](scripts/generate_sbom.py) |
| **SBOM** — the scanner half (apt/pip/npm, thousands of packages) | [`../.github/workflows/sbom.yml`](../.github/workflows/sbom.yml) runs `syft` against the published image |
| **Recurring host and local proof scripts** — canonical drivers, toolkit inventory, checkpointing, compiler/linker diagnostics and authorized cleanup | [`local-proof-workflows.md`](local-proof-workflows.md) |
| Rules an automated agent must follow | [`../AGENTS.md`](../AGENTS.md) |
| **ONNX Runtime has one source: the chain** — every ORT consumer on both lanes and how it reaches the chain build, the six guards (census, build gate + stamp, crate env, static denylist, invariant, bundle census) and what each cannot see, and how to add a consumer | [`onnxruntime-single-source.md`](onnxruntime-single-source.md) |

### Windows

| Looking for | Read |
|---|---|
| The image itself: what is installed, entrypoint, known traps | [`windows-builds.md`](windows-builds.md) |
| Windows build matrix and commands: the component matrix, build commands and prerequisites | [`windows-build-matrix.md`](windows-build-matrix.md) |
| Windows script reference: the scripts, the pin suite and the structural test helpers | [`windows-script-reference.md`](windows-script-reference.md) |
| Windows sources, smoke tests and lane notes: the patch policy, ONNX Runtime sources and smoke tests | [`windows-sources-and-smoke.md`](windows-sources-and-smoke.md) |
| **ROCm on Windows** (`-Variant rocm`): the layer in the sdk slot, `-rocm` tags, what each media component enables, redistribution | [`windows-rocm.md`](windows-rocm.md) |
| **NVIDIA runtime evidence** — cached Windows image DLLs, SDK provenance and remaining verification | [`windows-nvidia-runtime-evidence-2026-10-30.md`](windows-nvidia-runtime-evidence-2026-10-30.md) |
| **Rules you must not regress** when editing the Windows chain, grouped | [`windows-build-invariants.md`](windows-build-invariants.md) |
| **Which lane to build on**: BuildKit, nerdctl, the removed classic docker lane; isolation policy, preflight gates, RDNA4 A/B history | [`windows-build-lanes.md`](windows-build-lanes.md) |
| CPU/memory envelope, the sccache wiring, GPU in containers, vendor-specific DXGI selection, the 125-layer budget | [`windows-build-resources.md`](windows-build-resources.md) |
| **sccache across build hosts**: the host's WebDAV as level 0, a shared S3 bucket as level 1, the key as BuildKit secrets, the upload drain, the client scripts | [`windows-build-resources.md` § Two cache levels](windows-build-resources.md#two-cache-levels) |
| **The same bucket for the Linux chain**: the disk cache mount as level 0, the key and endpoint as one BuildKit secret, the drain that ends every sccache RUN, `set-sccache-s3-level.sh` | [`build-cache-tiers.md` § The shared S3 level](build-cache-tiers.md#the-shared-s3-level) |
| **Bazel's action cache** on the host's dufs (the LiteRT builds), and ORT's nvcc keeping sccache but for its PTX-only targets | [`windows-build-resources.md` § Bazel's cache](windows-build-resources.md#bazels-cache), [§ Persistent compile cache (sccache)](windows-build-resources.md#persistent-compile-cache-sccache) |
| **The shared bucket's server**: Garage on a VPS behind the FritzBox's WireGuard, firewall, size cap, rebuild runbook | [`linux/sccache-s3/README.md`](../linux/sccache-s3/README.md) |
| **The home fleet's weekly update**: Ansible on pi-1 run by Semaphore UI, the inventory's obfuscated names, the schedule, a host that is off, Garage, and each run's log | [`linux/ansible/README.md`](../linux/ansible/README.md) |
| **Monitoring the fleet**: node_exporter and windows_exporter on every host, Prometheus, Alertmanager and Grafana on pi-1, alerts to the phone, adding a host | [`linux/monitoring/README.md`](../linux/monitoring/README.md) |
| **Home Assistant on pi-1**: tracked vs live config, secrets, one file per feature in `packages/`, the Ansible page, the energy meter | [`linux/homeassistant/README.md`](../linux/homeassistant/README.md) |
| **Why the home-lab stacks live in the hub** (Home Assistant, Nextcloud AIO, Ansible) | [`overview.md` § Home-lab stacks](overview.md#home-lab-stacks-deliberately-here) |
| **The home network's addresses**: placeholders in docs and examples, the real values in the gitignored `site.local.env` | [`site.local.env.example`](../site.local.env.example) |
| **clang-cl sanitizers**: why `-shared-libsan`, trap-mode UBSan, Microsoft's ASan runtime over LLVM's, and who stages the DLL | [`windows-clang-cl-sanitizers.md`](windows-clang-cl-sanitizers.md) |
| **The sanitizer modules on every compiler**: Debug-only generator expressions, the defaults, the combinations each toolchain drops, clang-cl's trap-mode UBSan | [`../cmake/README.md`](../cmake/README.md#sanitizers-what-the-modules-actually-do) |
| Stevedore post-install fixes, disk inventory, delegated maintenance/new-host limits, ghcr login, service recovery | [`windows-stevedore-and-docker.md`](windows-stevedore-and-docker.md) |
| **Local fixes to upstream projects** — every third-party source change the Windows chain carries, graded, and the 12 prepared-but-unsent submissions | [`upstream-windows-patches.md`](upstream-windows-patches.md) |
| **Building for Windows-on-ARM**: why there is no arm64 image, the clang-cl cross lane, arch gates, what reached runtime parity with amd64 and what stays amd64-only | [`windows-cross-builds.md`](windows-cross-builds.md) |
| **A consumer's Windows products**: the reusable `container-ci-windows.yml` lane, the product folder and its DLL closure (`Copy-PeImportClosure`), and CPack's `KATAGLYPHIS_PACKAGE_DLL_DIR` | [`windows-cross-builds.md` § Consumer cross lanes](windows-cross-builds.md#consumer-cross-lanes-container-ci-windowsyml) |
| **Signing a consumer's MSIX** — `Invoke-MsixPackage -Sign -SigningRoot <repo root>` and the certificate scripts | [`adopting-in-a-new-project.md` § 7](adopting-in-a-new-project.md#7-certificates--packaging-windows) |
| Bind mount vs tar-pipe, **Dev Drive filter setup**, container reuse, measured timings | [`windows-container-build-performance.md`](windows-container-build-performance.md) |
| **The image does not fit on C:** — moving Docker's data-root to the big drive | [`windows-container-build-performance.md`](windows-container-build-performance.md#the-image-does-not-fit-on-c-and-that-is-the-default) |
| **The CI prologue on hosted runners** — the Windows cleanup after the pull, the Linux pull first, measured per mode | [`windows-container-build-performance.md`](windows-container-build-performance.md#the-prologue-on-hosted-runners) |
| Setting up a brand-new Windows host | [`windows-host-setup.md`](windows-host-setup.md) |
| Where the space on a Windows system drive goes, and the reclaim procedure | [`windows-disk-usage.md`](windows-disk-usage.md) |
| **GPU test runs on the Windows host** — the steps from a fresh container build to a run in the interactive session, the session facts to record, and when a session move or a driver install needs the user's approval | [`windows-gpu-test-runs.md`](windows-gpu-test-runs.md) |
| **`git@github.com` auth on Windows** — two OpenSSH agents, why `ssh-add` reaches the wrong one, and the two causes behind one `Permission denied (publickey)` | [`windows-host-setup.md`](windows-host-setup.md#b0-ssh-agent--one-passphrase-then-never-again) |
| The agentic loop's PowerShell module and its API | [`windows-agentic-loop.md`](windows-agentic-loop.md) |
| **ghcr.io login failing on Windows** (`--password-stdin`, `credsStore`), `--network=host`, `host.docker.internal` | [`windows-stevedore-and-docker.md`](windows-stevedore-and-docker.md#docker-on-windows-registry-auth-networking-service-recovery) |
| **Remote access to a Windows host with RustDesk** — Chocolatey's MSI package and its weekly update task (winget has none, Scoop's is portable), direct IP access on TCP 21118 with no server in the path, the permanent password, why `rustdesk.exe` prints only into a pipe | [`windows-host-setup.md`](windows-host-setup.md#phase-f--remote-access-rustdesk-admin) |
| Defender performance mode, `ExecutionPolicy`, PATH reload, VS/winget updates, `bcdedit` one-time boot | [`windows-host-setup.md`](windows-host-setup.md#appendix--host-odds-and-ends) |
| **General Windows / PowerShell commands** — disk, exe debugging, SSH server, WoL, media capture. Not repo-specific | [`windows-reference.md`](windows-reference.md) |
| Build matrix and sanitizer env for the loop | [`agentic-loop-build-matrix.md`](agentic-loop-build-matrix.md) |
| GPL and LGPL parts in the Windows installers: which files ship, where each file list is set, which texts come with them | [`gpl-windows-installers.md`](gpl-windows-installers.md) |

### Linux

| Looking for | Read |
|---|---|
| Building in the Linux image, presets, the basics | [`linux-build-basics.md`](linux-build-basics.md) |
| Running Linux containers on a Windows host | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md) |
| **A bind mount that resolves but is empty** — containerd's own mount namespace, Windows vs WSL path form, and why the obvious `/mnt` probe misleads | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#an-empty-mount-is-not-a-missing-drive) |
| **Setting up WSL2 itself**: store-less install, `wsl.conf` interop, `usbipd` passthrough | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#setting-up-wsl2-itself) |
| **Getting disk space back from WSL**: find it with `disk-hogs.sh`, free it in the guest, compact a dense `ext4.vhdx` once with `Compact-WslDisk.ps1` and keep it sparse | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#getting-disk-space-back-from-wsl) |
| **Sizing WSL2 for container builds** — the shared VM cap, `.wslconfig`, earlyoom, a cap per container, a lean editor: why a build froze the Windows host | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#sizing-the-vm-for-container-builds) |
| **A Windows-on-Arm laptop as a development host** — unified memory, sizing on 32 GB and 8 cores, what to run locally and what to leave to CI, lavapipe's vector width, after a freeze | [`windows-on-arm-dev-host.md`](windows-on-arm-dev-host.md) |
| **A named volume that is silently a directory** — `-v name:/path` is a bind under Windows nerdctl; use the long `--mount type=volume` form | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#-v-namepath-is-a-bind-under-windows-nerdctl) |
| **Running an arm64 container locally** — Rancher's VM ships no emulators, so `binfmt` must be registered once per VM boot | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#registering-arm64-emulation-in-ranchers-vm-per-vm-boot) |
| **The Android emulator in Rancher's VM** — load the KVM module and open `/dev/kvm`, once per VM boot | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#kvm-in-ranchers-vm-for-the-android-emulator-per-vm-boot) |
| **A lane under a rootless engine on a Linux host** — `--user 0:0` for the bind-mounted checkout, `TAR_OPTIONS=--no-same-owner` with it | [`linux-build-basics.md`](linux-build-basics.md#a-lane-under-a-rootless-engine-on-a-linux-host-runs-as-root) |
| **flatpak/AppImage fail on emulated arm64** — bubblewrap's user namespace and static-PIE loading, neither of which `qemu-user` carries | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#emulated-arm64-cannot-run-bubblewrap-or-static-pie) |
| Cross-compilation chain and its stages | [`linux-cross-builds.md`](linux-cross-builds.md) |
| **Vulkan SDK on foreign arches** — LunarG ships x86_64 only, so arm64/riscv64 are cross-built; what the target prefix contains, why it used to hold two binaries, and how the cross set grew to the vendor's own 24 components (VK2, VK4) | [`vulkan-foreign-arch-sdk.md`](vulkan-foreign-arch-sdk.md) |
| **Artifact-copy completeness** — why a built component can vanish between the build stage and `:latest` (Flutter, ArmNN), and the gate + manifest + smoke that prevent it | [`artifact-copy-completeness.md`](artifact-copy-completeness.md) |
| Failure classes seen in cross builds | [`cross-build-verification.md`](cross-build-verification.md) |
| **GCC sanitizers in the Linux image** — which GCC ships libsanitizer on each arch, the three gates, and why a sanitized binary runs only natively | [`cross-build-verification.md`](cross-build-verification.md#the-native-gcc-ships-libsanitizer) |
| **`:latest-slim`** — the toolchain-free subset of `:latest` for docs and pure-Python lanes: what it holds, how it is built from the published index, its smoke contract | [`slim-image.md`](slim-image.md) |
| **`:latest-esp`** and the other feature add-ons — built FROM the published `:latest` by digest: how they are built, the ESP firmware add-on | [`addon-images.md`](addon-images.md) |
| **What `:latest` promises a consuming repo** — the cache/rustup/ANDROID_HOME/`/opt/flutter`-ownership contract, its acceptance check, and the per-arch exemption table | [`consumer-image-contract.md`](consumer-image-contract.md) |
| Whether the secret-scan gate runs with networking off on each image arch, and why riscv64 has no scan | [`gitleaks-offline-evaluation.md`](gitleaks-offline-evaluation.md) |
| **onnxruntime-genai on riscv64** (GEN1) — the self-built lane, its upstream patch, the `GENAI_ALLOW_RISCV64` escape hatch, the four-tier smoke, and the 2026-09-03 measurement that closed it | [`gen1-riscv64-genai.md`](gen1-riscv64-genai.md) |
| **QNN / QAIRT on Linux** — the arm64-only opt-in lane: staging the login-gated SDK, the `QAIRT_HEADERS_DIR` trap that must name the dir *holding* `Qnn*.h`, upstream's unhashed 1.5 GB download, and which framework switches are real | [`qnn-linux.md`](qnn-linux.md) |
| **riscv64 venv parity** — the `/opt/venv` package set measured on the shipped images, and what riscv64 carries that the other arches do not | [`riscv64-venv-parity.md`](riscv64-venv-parity.md) |
| **Prepared upstream submissions** — the artefacts too big to inline in the register, and the verification behind them | [`upstream/README.md`](upstream/README.md) |
| **Which local patches to send upstream** — every third-party source change the *Linux* chain carries, graded by the work left before a merge request. Windows half: [`upstream-windows-patches.md`](upstream-windows-patches.md) | [`upstreamable-patches.md`](upstreamable-patches.md) |
| **riscv64 builds at RVA23 (with vector)** — why enabling RVV costs no compatibility, why `rva23u64_zifencei` and not `rv64gcv`, and the four consumers that need more than `-march` | [`riscv64-rva23-baseline.md`](riscv64-rva23-baseline.md) |
| **amd64 builds for x86-64-v3** — the CPU floor it sets for the image and for every package built in it, where it is set, what is not covered, the gates | [`amd64-x86-64-v3-baseline.md`](amd64-x86-64-v3-baseline.md) |
| **riscv64 consumer lanes** (CON48) — cross-build on the amd64 runner, test under QEMU: the sysroot from the image's riscv64 child, the distro clang, the QEMU CPU model, and the arch-specific variables the lane overrides | [`riscv64-cross-test-lanes.md`](riscv64-cross-test-lanes.md) |
| **IREE's two-stage cross build** — why the host stage runs COMPILER=ON in the default (runtime-only target) configuration, the three tools it must install, and the WERROR / OUTPUT_FORMAT_C flags stage 2 requires | [`iree-two-stage-build.md`](iree-two-stage-build.md) |
| CUDA / ROCm / accelerator image variants | [`linux-accelerator-images.md`](linux-accelerator-images.md) |
| **Intel GPU user space in the amd64 images**: the free VA driver, Quick Sync runtime and OpenCL ICD, and what is not proven | [`linux-accelerator-images.md`](linux-accelerator-images.md#intel-gpu-user-space) |
| **NVIDIA on arm64 (SBSA)**: building natively on an arm64 host, and running the image on a Jetson | [`linux-accelerator-images.md`](linux-accelerator-images.md#nvidia-on-arm64-sbsa-one-image-for-servers-and-jetson) |
| **DeepStream** in the nvidia variant: what ships, TensorRT 10 beside 11, the gates, the licence decision | [`linux-accelerator-images.md`](linux-accelerator-images.md#deepstream-nvidia-variant) |
| **TensorRT 11** in the nvidia variant: the runtime `.so` files only, the ORT TensorRT EP, the SLA's redistribution terms | [`linux-accelerator-images.md`](linux-accelerator-images.md#tensorrt-11) |
| **Running `:latest-rocm` on an AMD GPU**: `--group-add`, the ROCm roots, the two ROCm stacks; the GPU runtime gate | [`linux-accelerator-images.md`](linux-accelerator-images.md#running-it-on-an-amd-gpu) |
| **Setting up a Linux build host**: GPU drivers, CUDA, runtime config, performance mode, GRUB recovery | [`linux-host-setup.md`](linux-host-setup.md) |
| **Reproducible quality checks in Ubuntu WSL2**: pinned tool setup and the Linux plus PowerShell check runner | [`linux-host-setup.md`](linux-host-setup.md#d5-the-host-tools-preflight-needs-and-never-asked-for) |
| **General Linux commands** — disk, text/log filtering, users, networking, SSH, media/OCR, remote desktop, git. Not repo-specific | [`linux-reference.md`](linux-reference.md) |
| Hailo `.hef` compilation and Jetson board procedures | [`linux-accelerator-images.md`](linux-accelerator-images.md#edge-accelerators) |
| **Hailo in the image chain** — plan, upstream matrix (device families and branches, licences, TAPPAS's GStreamer gap) and the stage/gate design | [`hailo-support.md`](hailo-support.md) |
| Raw `gst-launch-1.0` pipelines, and building GStreamer from source on a device | [`runtime-services.md`](runtime-services.md#raw-gst-launch-10-pipelines-debugging-below-the-app) |
| **GStreamer tensor inference on Linux** — the inference elements the images carry, the CPU and GPU routes, and what is still unproved | [`gstreamer-tensor-inference.md`](gstreamer-tensor-inference.md) |
| Removing a stale GStreamer source install; Android GStreamer (built with cerbero; the prebuilt tarball is the fallback) | [`runtime-services.md`](runtime-services.md#removing-a-previous-source-install) |
| Detached containers, tmux, and bind-mount file ownership | [`rancher-desktop-linux-containers.md`](rancher-desktop-linux-containers.md#long-running-work-detached-containers--tmux) |
| Slow `apt update`, unattended-upgrade policy, excluding Docker from auto-upgrades | [`linux-host-setup.md`](linux-host-setup.md#phase-e--package-sources-and-automatic-updates) |
| **Remote access to a Linux host with RustDesk** — the `unattended-wayland` .deb that captures DRM/KMS (works with the session locked and on Wayland), the service that accepts connections before login, and the `ipc_service` signature | [`linux-host-setup.md`](linux-host-setup.md#phase-f--remote-access-rustdesk) |
| What filled the disk, and `/tmp` exhaustion during a build | [`linux-host-setup.md`](linux-host-setup.md#finding-what-filled-the-disk) |
| **UFW dropping container traffic**, host suspend during a build, APT pinning | [`linux-host-setup.md`](linux-host-setup.md#b6-ufw-silently-breaks-container-networking) |
| **Installing the container stack rootless** — the nerdctl-full bundle into `$HOME/.local` with no sudo, repointing the systemd --user units, and the CNI plugins rootless nerdctl looks for under the prefix | [`linux-host-setup.md`](linux-host-setup.md#b3c-install-rootless-into-homelocal-no-sudo) |
| **Installing a Python CLI tool on a riscv64 host** (no wheels → source builds: Rust target, OpenSSL/libffi headers, dropping optional accelerators). Worked example: Mistral Vibe | [`linux-host-setup.md`](linux-host-setup.md#d4-python-cli-tools-that-build-from-source-on-riscv64) |

### Build, CI and tooling

Wiring a new project: [Start here](#start-here).

| Looking for | Read |
|---|---|
| **The sccache standard**: a disk level and the shared S3 level on every host, the per-host checklist, best practices | [`sccache-standard.md`](sccache-standard.md) |
| **What is cached where**, and which tier a miss came from | [`build-cache-tiers.md`](build-cache-tiers.md) |
| **Turning sccache off** with `SCCACHE_DISABLE=1`, and the per-user log a uid gets when it cannot open `SCCACHE_ERROR_LOG` | [`build-cache-tiers.md` § Disabled caching and the error log](build-cache-tiers.md#disabled-caching-and-the-error-log) |
| **A Linux package that runs outside the image** — `kataglyphis_install_linux_closure`, the ELF closure walker `elf-closure.sh`, an `$ORIGIN` RUNPATH per ELF, the glibc launcher, GStreamer from the package alone, and the `clean-host-package-check` action on `ubuntu-26.04` | [`linux-build-basics.md`](linux-build-basics.md#linux-packages-that-run-outside-the-image) |
| **A Python app as a relocatable folder** — the input to its zip/MSI/MSIX/tar.gz/deb/AppImage packages: `packaging/app.json`, both builders, the import walk + G6 + self-test gates, and why Windows ships the image's OpenCV instead of PyPI's | [`python-app-bundles.md`](python-app-bundles.md) |
| Python CI: the shared lanes, and the three `uv` traps (`--all-extras` vs declared conflicts, `UV_PYTHON` beating the venv, a synced venv's ONNX Runtime reconciled onto the chain wheels), and GIL vs free-threaded legs in one container | [`python-ci.md`](python-ci.md) |
| Code quality: C++ formatter guidance + this repo's own gates (design notes per slug) | [`code-quality-tooling.md`](code-quality-tooling.md) |
| Gate operations: where the gates run, the allowlist contract, proving a gate can go red | [`gate-operations.md`](gate-operations.md) |
| Gate reports and the proof registry: the gate table, generated quality reports, measurements as JSON | [`gate-reports.md`](gate-reports.md) |
| The mutation gate (`mutations`): sharded in CI, mutation ids and their proof | [`mutation-gate.md`](mutation-gate.md) |
| Size and complexity gates: code size, comment size, shell complexity, dead functions, PowerShell complexity | [`size-and-complexity-gates.md`](size-and-complexity-gates.md) |
| README and documentation gates: README length and badges, doc prose, doc links, AGENTS drift | [`readme-and-docs-gates.md`](readme-and-docs-gates.md) |
| Shell and container gates: Dockerfile lint, the shellcheck ratchet, stdout returns, trailing conditionals | [`shell-and-container-gates.md`](shell-and-container-gates.md) |
| Duplication and knob contracts: code-dupes and env-knobs, the 2026-09 tightening | [`duplication-and-knob-contracts.md`](duplication-and-knob-contracts.md) |
| Gate history: the nine gates that left the unproven list (2026-09-05) | [`gate-history.md`](gate-history.md) |
| Windows PowerShell complexity report, strict limits and current measurement policy | [`code-quality-tooling.md` § Windows PowerShell complexity](size-and-complexity-gates.md#windows-powershell-complexity) |
| **`dart format`**: never `dart format .`; the `environment: sdk:` floor picks the style, for code generators too | [`code-quality-tooling.md`](cpp-and-python-tooling.md#dart-format-the-tracked-files-in-the-floors-style) |
| **A Flutter app's gates**: the Dart coverage floor, the web artefacts gate (title, sqlite3.wasm, 8-bit icons), the Linux runner's unwinder order (`KataglyphisFlutterUnwinder.cmake` and its gate), frame timings against earlier runs | [`code-quality-tooling.md`](cpp-and-python-tooling.md#the-dart-coverage-floor) |
| **The Flutter web shell** both apps copy into `web/`: loading screen, cookie notice, and the markup `index.html` must carry | [`../shared/web/README.md`](../shared/web/README.md) |
| Which preflight gate has a test, a mutation, or neither — the derived table | [`code-quality-gates.md`](code-quality-gates.md) |
| **Weekly fleet health** — `fleet-health.py` and `fleet-health.yml`: the AI repos' tree metrics and GitHub state graded against the previous run, exit codes, storage and the owner routine | [`fleet-health.md`](fleet-health.md) |
| **A consumer page that restates a hub page** — `doc-dupes --against-hub` in `run-lint-gates.sh --ratchets`, off until the consumer seeds `doc-dupes-hub.allow` | [`code-quality-tooling.md`](readme-and-docs-gates.md#consumer-pages-against-the-hub-doc-dupes---against-hub) |
| Prose that may only get better: the `doc-prose` ratchet, its census, the limits for a new page and the `AGENTS.md` word budget | [`code-quality-tooling.md`](readme-and-docs-gates.md#doc-prose-doc-prose) |
| Which repos consume this hub, and which entry points they actually reach | [`consumer-inventory.md`](consumer-inventory.md) |
| **Upgrading dependencies** — Renovate as a local CLI, direct submodules initialized on apply and moved to each remote default branch tip, and lock file maintenance (every lock to its newest in-range release) | [`dependency-updates.md`](dependency-updates.md) |
| Dependency rewrite driver: how the Renovate driver edits and audits a value, and when it refuses | [`dependency-rewrite-driver.md`](dependency-rewrite-driver.md) |
| Dependency pins and lockfiles: the pins, the lockfile maintenance and the version bumps | [`dependency-pins-and-lockfiles.md`](dependency-pins-and-lockfiles.md) |
| Dependency fleet and sources: the fleet of repositories, the source of truth and the CMake dependencies | [`dependency-fleet-and-sources.md`](dependency-fleet-and-sources.md) |
| A scheduled Renovate report: every third day, report only, on the Snapdragon through WSL and Windows Task Scheduler, with its exit codes, log and one-time setup | [`renovate-scheduled-report.md`](renovate-scheduled-report.md) |
| Compiling a Slang shader tree to SPIR-V and WGSL | [`slang-shader-compilation.md`](slang-shader-compilation.md) |
| The sourceable cores in `linux/scripts/lib/` — cmake-build, ctest-run, docs-build, app-packaging, compiler-llvm-tools, linker-select (`KATAGLYPHIS_LINKER`, lld or mold) and the rest — and the consumer entry points beside them (`run-lint-gates.sh`, `run-in-ci-image.sh`, `ci-image-ref.sh`) | [`shared-script-libraries.md`](shared-script-libraries.md) |
| Job counts, per-job memory, why a build got OOM-killed | [`build-parallelism-memory-tuning.md`](build-parallelism-memory-tuning.md) |
| **GCC module compiles that merge a large header into every module** (memory, `has CRC mismatch`): header units from a JSON map, enabled by one CMake call | [`gcc-header-units.md`](gcc-header-units.md) |
| Watching resource use during a build | [`build-resource-monitoring.md`](build-resource-monitoring.md) |
| **Giving a build a credential** without baking it into a layer | [`build-secrets.md`](build-secrets.md) |
| Finding the real error in a large build log | [`build-resource-monitoring.md`](build-resource-monitoring.md#mining-a-build-log-for-the-actual-failure) |
| Capping CPU so a build leaves the host usable | [`build-parallelism-memory-tuning.md`](build-parallelism-memory-tuning.md#capping-cpu-so-the-host-stays-usable) |
| Building on an SBC or small VM: swap, zram, forcing `-j1` | [`build-parallelism-memory-tuning.md`](build-parallelism-memory-tuning.md#the-other-end-building-on-a-memory-constrained-host) |
| **Every checkout on its branch tip** — the superproject and every submodule, recursively, fast-forward only (`git-sync-branches.sh`) | [`adopting-in-a-new-project.md`](adopting-in-a-new-project.md#putting-every-checkout-on-its-branch) |
| **A checkout after a history rewrite** — local work saved, branches and submodules moved, old blobs dropped (`git-adopt-rewritten-history.sh`) | [`adopting-in-a-new-project.md`](adopting-in-a-new-project.md#after-a-history-rewrite) |
| **Submodule conflicts on merge**, bumping the pin, shallow fetches | [`adopting-in-a-new-project.md`](adopting-in-a-new-project.md#submodule-maintenance) |
| **Submodule URLs are `https://`, never `git@`** — no key on a runner, in the Renovate container or in an anonymous clone | [`adopting-in-a-new-project.md`](adopting-in-a-new-project.md#submodule-urls-are-https-never-git) |
| Broken submodule checkout, `core.longpaths`, `git clean -fdx`, ssh-agent on Windows | [`adopting-in-a-new-project.md`](adopting-in-a-new-project.md#recovering-a-broken-submodule-checkout) |
| **Branches, CI rounds and releases** — `develop` runs Linux x64 on every push, `[ci <lane>]` or a dispatch runs the rest, `main` moves by fast-forward to a fully green commit and every push to it releases only when every lane is green; the reusable `release-publish.yml` and the release collector `collect-release-assets.sh` | [`branch-and-release-strategy.md`](branch-and-release-strategy.md) |
| Which CI lanes run when, per repository, while the repositories move to that rule; what is still path-filtered or gated | [`ci-build-triggers.md`](ci-build-triggers.md) |
| **Publishing docs or a site over FTP** — the one composite action, its pin, and why a failed publish always fails the job | [`ftp-deploys.md`](ftp-deploys.md) |
| **Building, checking and publishing a docs site** — the reusable `build-docs.yml` (inputs, the `FTP_*` secrets, each repository's move onto it), the markdown builder, `docs-pages.yml` for GitHub Pages, the site `.htaccess`, the built-site link gate, staging ORT Web for an app and the detector parity of its builds | [`docs-sites.md`](docs-sites.md) |
| Reading pipeline status from the terminal | [`github-cli-pipeline-monitoring.md`](github-cli-pipeline-monitoring.md) |
| **A local Forgejo mirror of a GitHub repository** — the proof of concept, the shim for a submodule URL that git's object check refuses, and its limits | [`forgejo-local-mirror.md`](forgejo-local-mirror.md) |
| **Mistral Vibe + GLM-5.2** — setting up the Z.ai GLM-5.2 coding agent (CLI + VS Code) on Mistral La Plateforme | [`mistral-vibe-glm-setup.md`](mistral-vibe-glm-setup.md) |
| **GenieX on Snapdragon** — on-device OpenAI-compatible server (Adreno GPU / Hexagon NPU), serving a coding agent inside WSL2 | [`geniex-local-ai-setup.md`](geniex-local-ai-setup.md) |
| **The LLM gateway** — APISIX in front of the GenieX lanes: aliases, per-client keys, the GenieX rules (tools prompt, overflow fallback, T=0, timeouts), `serve-stack.sh`, the e2e test and the acceptance procedure | [llm-stack README, Gateway](../linux/llm-stack/README.md#gateway) |
| **Benchmarking an LLM endpoint** — speed *and* correctness, TTFT vs decode, concurrent lanes, named backends (`ollama`, `geniex-*`), and the capability benchmarks (coding, tool calling, the agent loop, embeddings, sweeps). **Lives in OrchestrANT now**: the `orchestrant.benchmark` runner plus `benchmarks/` (tools, viewer, tracked results, roadmap and the 2026-09-05 panel review) | [OrchestrANT benchmarks](https://github.com/Kataglyphis/OrchestrANT/tree/main/benchmarks) |
| **Connecting a model to the NAS** (Word/Excel/PDF/images) — why the Hexagon NPU cannot read a page, the OCR-model shortlist and file-type routing, the `bench_docs.py` bake-off design, and the machine-topology corrections. **Lives in OrchestrANT now**, beside the census tool and its tests | [OrchestrANT benchmarks](https://github.com/Kataglyphis/OrchestrANT/tree/main/benchmarks/docs/nas-document-ai.md) |
| **A model answers fast but wrong** (whitespace, random multilingual tokens) — GGUF tensor types, the sub-4-bit i-quant bug | [`geniex-local-ai-setup.md` § 1n, i-quants](geniex-local-ai-setup.md#i-quants-below-4-bits), tool: [inspect_gguf.py](https://github.com/Kataglyphis/OrchestrANT/tree/main/benchmarks/inspect_gguf.py) |

### Also owned here, not under `docs/`

| Looking for | Where |
|---|---|
| The five shell-safety bug classes (all found live) | [`shared-script-libraries.md` § Shell safety conventions](shared-script-libraries.md#shell-safety-conventions) |
| Reusable PowerShell modules | `windows/scripts/modules/` — resolved via the consumer's `Resolve-BuildModule.ps1` |
| Which hub function to call before writing your own helper: container, MSIX/MSI, config, build-step, logging, cargo, packaging, CI | [`adopting-in-a-new-project.md` § *Reach for these before writing a helper*](adopting-in-a-new-project.md#reach-for-these-before-writing-a-helper) |
| **Reuse before adding functionality** — check the repo and its submodules; add shared behavior once and consume it | [`adopting-in-a-new-project.md` § Reuse before adding functionality](adopting-in-a-new-project.md#reuse-before-adding-functionality) |
| Reusable bash libraries | `linux/scripts/lib/` and `linux/scripts/01-core/` |
| Generic Python CI drivers | `linux/scripts/02-toolchain/python/ci_*.sh` |
| CI composite actions | [`../.github/actions/README.md`](../.github/actions/README.md) |
| Where a repo's Sphinx sources live | `docs/source/` in every consumer (`docs-build.sh`'s default); `docs/conf.py` beside the pages here and in DocumANTation — see [`adopting-in-a-new-project.md` § 8](adopting-in-a-new-project.md) |
| Canonical `.clang-format`, `.clang-tidy`, `.cmake-format.yaml`, `gcovr.cfg`, `.pre-commit-config.yaml`, and the Dart `analysis_options.yaml` consumers `include:` by reference | [`../shared/config/README.md`](../shared/config/README.md) |
| Copy-and-edit templates (`Resolve-BuildModule.ps1`, `antfrastructure.sh`, the `renovate-local.sh` wrapper, `AGENTS.md` skeleton, agentic-loop config), and the consumer git hooks used by reference | [`../shared/windows/templates/`](../shared/windows/templates/README.md), [`../shared/linux/templates/`](../shared/linux/templates/README.md), `../shared/templates/`, `../shared/agentic-loop/templates/` |
| Reusable CI workflows (`workflow_call`) — the Python lanes, the Windows container lane (x64, and the arm64 cross lanes with their `windows-11-arm` run job), the docs-site lane, the release's version check and publish, the lint aggregator, the submodule-pin suite | [`../.github/workflows/python-ci-linux.yml`](../.github/workflows/python-ci-linux.yml), [`../.github/workflows/python-ci-windows.yml`](../.github/workflows/python-ci-windows.yml), [`../.github/workflows/container-ci-windows.yml`](../.github/workflows/container-ci-windows.yml), `../.github/workflows/build-docs.yml`, `../.github/workflows/release-publish.yml`, `../.github/workflows/lint-gates.yml`, `../.github/workflows/submodule-pins.yml` |
| Hub references in consumer workflows: the `@develop` exemption, what it lets drift in, and the options the owner has not decided | [`consumer-workflow-refs.md`](consumer-workflow-refs.md) |
| Who still calls each hub entry point (weekly, every consumer cloned) | [`consumer-inventory.md`](consumer-inventory.md), `../.github/workflows/consumer-inventory.yml` |
| Which family `develop` is red right now: the `develop-red` issues | [`github-cli-pipeline-monitoring.md` § A red develop opens an issue](github-cli-pipeline-monitoring.md#a-red-develop-opens-an-issue), `../.github/workflows/develop-red.yml` |
| The composite actions exercised against themselves — what a green tick does and does not prove | [`../.github/actions/README.md`](../.github/actions/README.md), `../.github/workflows/actions-selftest.yml` |
| The submodule-pin invariant as a lane a consumer can `uses:` | [`adopting-in-a-new-project.md` § 9](adopting-in-a-new-project.md), `../.github/workflows/submodule-pins.yml` |
| **Generated output committed to a consumer's index**: the shared `Repo.GeneratedArtifacts.Tests.ps1` and the repo's `generated-artifacts.txt`; why `**/__pycache__/` matches nothing | [`adopting-in-a-new-project.md` § 9](adopting-in-a-new-project.md#9-quality-gates) |
| **A C++ consumer's CMake presets**: the hidden `kataglyphis-*` bases in `cmake/presets/`, the census that proves a move kept every value, and the shared `CMakePresets.Integrity.Tests.ps1` over the graph and the `Build-Windows.config.psd1` rows | [`../cmake/README.md`](../cmake/README.md#presets) |
| Workflow file and display names across the family (`linux-x64.yml`, `Linux x64 · …`), and the 2026-09-24 rename table | [`adopting-in-a-new-project.md` § Workflow file names and display names](adopting-in-a-new-project.md#workflow-file-names-and-display-names) |
| How long the shared lanes keep package, report and hand-off artifacts (`artifact-retention-days`) | [`python-ci.md` § How long the artifacts live](python-ci.md#how-long-the-artifacts-live) |
| One Linux arch per caller of the Python lane (`arches`) | [`python-ci.md` § One arch per caller](python-ci.md#one-arch-per-caller-the-arches-input) |
| **A Python repo's Windows CI build** without a `Build-Windows.ps1` of its own: `Invoke-PythonCiBuild.ps1` and the repo's `scripts\windows\python-ci.psd1` | [`python-ci.md` § The Windows build driver](python-ci.md#the-windows-build-driver) |
| **A CMake product's Windows build** (configurations, gates, bundle, staged tests, MSIX) with a thin `Build-Windows.ps1`: `Invoke-CmakeProductBuild.ps1` and the repo's `scripts\windows\Build-Windows.config.psd1` | [`cmake-product-build.md`](cmake-product-build.md) |

### Backlogs, history and archives

Everything here is *record*, not instruction. A live rule found only in one of these moves to its
owning page above.

| Looking for | Read | What's in it |
|---|---|---|
| Open refactor work, Linux side | [`refactoring-backlog.md`](refactoring-backlog.md) |
| Every open gap in the published images | [`BACKLOG.md`](../BACKLOG.md) | What a consumer lane hits or works around in `:latest`, `:winamd64` and the `:winarm64` bundle, each with its evidence and what closes it, plus what a 2026-09-25 re-measurement closed and what is deliberate. |
| What the images deliberately leave out, and gaps checked closed | [`image-decisions.md`](image-decisions.md) | The decided non-gaps (CPython 3.15 only, the CUDA arch set, riscv64 omissions …) and the 2026-09-25 checks that closed stale consumer notes; not a task list |
| What to read in a running chain's log | [`build-watch-list.md`](build-watch-list.md) | The 2026-09-05 wave's closure changes, grouped by stage: the log line that proves each one worked and the line that means it failed, plus the read-only probes to run on the shipped bytes afterwards. Why: eleven backlog entries closed on static proof, and a first rebuild attempt still found two build-killing bugs. |
| Open refactor work, Windows chain | [`windows-refactor-backlog.md`](windows-refactor-backlog.md) |
| What changed and why, current wave | [`../CHANGELOG.md`](../CHANGELOG.md) |
| Changelog entries 2026-12-06 … 2026-12-08 | [`changelog-archive-2026-12-08.md`](changelog-archive-2026-12-08.md) | Linux and Windows build, packaging, GPU, pin, gate and CI history. |
| Backlog notes 2026-09-17 … 2026-12-02 | [`backlog-archive-2026-12-02.md`](backlog-archive-2026-12-02.md) | Dated notes that stood above the first section of BACKLOG.md |
| Changelog entries 2026-11-18 … 2026-12-06 | [`changelog-archive-2026-12-06.md`](changelog-archive-2026-12-06.md) | Linux and Windows build, packaging, CI-host, Semaphore and consumer-hook history. |
| Changelog entries 2026-11-15 … 2026-11-17 | [`changelog-archive-2026-11-17.md`](changelog-archive-2026-11-17.md) | Preserved Linux and Windows source, workflow and acceptance history. |
| Changelog entries 2026-11-13 … 2026-11-14 | [`changelog-archive-2026-11-14.md`](changelog-archive-2026-11-14.md) | Preserved Linux and Windows build, test and acceptance history. |
| Changelog entries 2026-11-07 … 2026-11-12 | [`changelog-archive-2026-11-12.md`](changelog-archive-2026-11-12.md) | Build, cache, packaging, consumer hooks and acceptance history. |
| Changelog entries 2026-11-05 … 2026-11-06 | [`changelog-archive-2026-11-06.md`](changelog-archive-2026-11-06.md) | Compiler caches, Windows TensorRT acquisition and GPU runtime fixes. |
| Changelog entries 2026-11-05 | [`changelog-archive-2026-11-05.md`](changelog-archive-2026-11-05.md) |
| Changelog entries 2026-10-23 … 2026-11-04 | [`changelog-archive-2026-11-04.md`](changelog-archive-2026-11-04.md) | Linux and Windows build, cache, packaging and acceptance history. |
| Changelog entries 2026-10-20 … 2026-10-22 | [`changelog-archive-2026-10-22.md`](changelog-archive-2026-10-22.md) | Linux and Windows build fixes, shared tooling and CI regression coverage. |
| Changelog entries 2026-10-19 | [`changelog-archive-2026-10-19.md`](changelog-archive-2026-10-19.md) | The docs and script consolidation into the hub (README rule, docs sites, release workflow, shared Windows/Linux helpers), the hub pin round, Python 3.15 in the Windows docs, the sccache config facts. |
| Changelog entries 2026-10-13 … 2026-10-18 | [`changelog-archive-2026-10-18.md`](changelog-archive-2026-10-18.md) | The family's history rewrite, Linux packages that start outside the image, sccache's shared S3 level and its bucket, native Windows arm64 wheels, ORT 1.31.0 (CON95) and LiteRT v2.3.0, the branch and release rule for every repo. |
| Changelog entries 2026-10-08 … 2026-10-12 | [`changelog-archive-2026-10-12.md`](changelog-archive-2026-10-12.md) | CON90's Python 3.15 and the Windows chain following it (CON91), pinned pip installs and clang-cl sdists there (CON88, CON89, CON93), LiteRT-LM's checked bazel tools, GStreamer through sccache. |
| Changelog entries 2026-10-01 … 2026-10-07 | [`changelog-archive-2026-10-07.md`](changelog-archive-2026-10-07.md) | The free-threaded CPython and its cp314t wheel twins (CON66, CON74, CON79), ROCm 10.1 (CON73), the Renovate bumps (CON72), `git-sync-branches.sh`, DeepStream in the nvidia builds (CON42). |
| Changelog entries 2026-09-22 … 2026-09-30 | [`changelog-archive-2026-09-30.md`](changelog-archive-2026-09-30.md) | The Windows arm64 cross lanes and their DLL closures, the ORT census, the ROCm and MIGraphX Windows builds, compiler caches kept across Linux runs, one-line comments in every language. |
| Changelog entries 2026-09-08 … 2026-09-21 | [`changelog-archive-2026-09-21.md`](changelog-archive-2026-09-21.md) |
| Changelog entries 2026-08-29 … 2026-09-07 | [`changelog-archive-2026-09-07.md`](changelog-archive-2026-09-07.md) | The 2026-09-07 backlog-audit day, the 2026-09-03 reconstruction, the GenieX/QNN rounds and everything back to 2026-08-29. |
| Changelog entries 2026-08-14 … 2026-08-28 | [`changelog-archive-2026-08-28.md`](changelog-archive-2026-08-28.md) |
| Changelog entries through 2026-08-13 | [`changelog-archive-2026-08-13.md`](changelog-archive-2026-08-13.md) |
| Settled Windows backlog items | [`2026-08-11`](windows-backlog-archive-2026-08-11.md) · [`2026-08-17`](windows-backlog-archive-2026-08-17.md) · [`2026-08-21`](windows-backlog-archive-2026-08-21.md) · [`2026-08-26`](windows-backlog-archive-2026-08-26.md) · [`2026-08-31`](windows-backlog-archive-2026-08-31.md) · [`2026-09-17`](windows-backlog-archive-2026-09-17.md) · [`2026-10-23`](windows-backlog-archive-2026-10-23.md) · [`2026-10-24`](windows-backlog-archive-2026-10-24.md) |
| Settled Linux refactor items | [`refactoring-backlog-archive-2026-08-10.md`](refactoring-backlog-archive-2026-08-10.md) |
| Closed Linux refactor items (2026-08-27) | [`refactoring-backlog-archive-2026-08-27.md`](refactoring-backlog-archive-2026-08-27.md) | Everything the backlog closed up to 2026-08-27, including the entries that were REFUTED or RETRACTED rather than fixed. |
| Closed Linux refactor items (2026-08-30) | [`refactoring-backlog-archive-2026-08-30.md`](refactoring-backlog-archive-2026-08-30.md) | The OpenCV-sccache REFUTATION (pre-UDS wrong-server bug, not OpenCV-specific) and the F2 one-resolver cache consolidation. |
| Closed Linux refactor items (2026-08-31) | [`refactoring-backlog-archive-2026-08-31.md`](refactoring-backlog-archive-2026-08-31.md) | The A1 closure window: the logging.sh ERR-trap bug, the complexity queue, the modules.sh dir-walker REFUTATION, the IREE toothless-gate finding, and GEN1 (riscv64 GenAI built + wired ON). |
| Closed Linux refactor items (2026-09-02) | [`refactoring-backlog-archive-2026-09-02.md`](refactoring-backlog-archive-2026-09-02.md) | The RVA23 rebuild window: libyuv's RVV rows, the cache-key blast radius, the duplication baseline review, and the riscv64 venv gate's dangling ORT edges. |
| Closed Linux refactor items (2026-09-03) | [`refactoring-backlog-archive-2026-09-03.md`](refactoring-backlog-archive-2026-09-03.md) | A1 (riscv64 GenAI token sanity) and A2 (QNN fan-out) closed by real builds; the WA–WJ and XK–XR rounds |
| Closed Linux refactor items (2026-09-07) | [`refactoring-backlog-archive-2026-09-07.md`](refactoring-backlog-archive-2026-09-07.md) | The thirteen the 2026-09-05 chain and the wave after it closed: CC1/CL1/VK1/AB1/APP1 with what the chain measured on the shipped bytes, then CS1 (owner decision), VK3, CS2, CS3, DISK3, R1, YB and F3 -- all landed on an idle tree and none proven by a build. |
| Closed Linux refactor items (2026-09-09) | [`refactoring-backlog-archive-2026-09-09.md`](refactoring-backlog-archive-2026-09-09.md) | VK2 closed by two sdk runs: 20/20 Vulkan cross-components on both foreign arches, verified on the shipped bytes, plus the host/target apt pocket asymmetry that kept riscv64 at 19/20. |
| Closed Linux refactor items (2026-09-17) | [`refactoring-backlog-archive-2026-09-17.md`](refactoring-backlog-archive-2026-09-17.md) | AS1's three apt-source neighbours, CON1/CON2/CON3/CON5/CON6, the two F1 seams and the full F4 27-extraction window — all landed on an idle tree, none proven by a build — plus the Windows-Python extent-gate quirk recorded not fixed. |
| Closed Linux refactor items (2026-10-23) | [`refactoring-backlog-archive-2026-10-23.md`](refactoring-backlog-archive-2026-10-23.md) | F1's empty function-size and complexity lists, their gate evidence, and the shared image/rootfs wrapper sequence. |
| Upstream submissions and issue drafts | [`upstream/hcsshim-lost-shutdown-notification-issue.md`](upstream/hcsshim-lost-shutdown-notification-issue.md), [`upstream/windows-containers-lsm-session-event-hang.md`](upstream/windows-containers-lsm-session-event-hang.md), [`../windows/upstream/README.md`](../windows/upstream/README.md), [`../linux/upstream/README.md`](../linux/upstream/README.md) |
| The libstdc++ `-nostdinc++` note | [`upstream-libstdcxx-c++23-nostdinc++.md`](upstream-libstdcxx-c++23-nostdinc++.md) |

## Invariants by topic

The one-line rules that used to sit in `AGENTS.md` live on these pages.

| Section |
|---|
| [windows-build-invariants.md § Script, test and packaging invariants](windows-build-invariants.md#script-test-and-packaging-invariants) |
| [shared-script-libraries.md § Companion files a copied helper needs](shared-script-libraries.md#companion-files-a-copied-helper-needs) |
| [shared-script-libraries.md § Shell helper invariants](shared-script-libraries.md#shell-helper-invariants) |
| [onnxruntime-single-source.md § Build, plugin and WebGPU invariants](onnxruntime-single-source.md#build-plugin-and-webgpu-invariants) |
| [code-quality-tooling.md § Test harness and lint invariants](gate-operations.md#test-harness-and-lint-invariants) |
| [python-app-bundles.md § Packaging and licence invariants](python-app-bundles.md#packaging-and-licence-invariants) |
| [linux-accelerator-images.md § AMD source-stack invariants](linux-accelerator-images.md#amd-source-stack-invariants) |
| [image-acceptance.md § Acceptance invariants](image-acceptance.md#acceptance-invariants) |
| [cross-build-verification.md § Compiler and SDK proof invariants](cross-build-verification.md#compiler-and-sdk-proof-invariants) |
| [gpu-artifact-receipts.md § GPU workflow invariants](gpu-artifact-receipts.md#gpu-workflow-invariants) |
| [local-proof-workflows.md § Cleanup and relocation invariants](local-proof-workflows.md#cleanup-and-relocation-invariants) |
| [dependency-updates.md § Renovate driver invariants](dependency-updates.md#renovate-driver-invariants) |
| [build-cache-tiers.md § Cache probe invariants](build-cache-tiers.md#cache-probe-invariants) |
| [python-ci.md § uv and free-threaded invariants](python-ci.md#uv-and-free-threaded-invariants) |
| [local-proof-workflows.md § Local launch and handoff invariants](local-proof-workflows.md#local-launch-and-handoff-invariants) |
| [repository-family.md § Reuse invariants](repository-family.md#reuse-invariants) |
| [third-party-licenses.md § Source-original notice invariants](third-party-licenses.md#source-original-notice-invariants) |
| [windows-stevedore-and-docker.md § Delegated maintenance invariants](windows-stevedore-and-docker.md#delegated-maintenance-invariants) |
| [branch-and-release-strategy.md § Release invariants](branch-and-release-strategy.md#release-invariants) |
| [shared-script-libraries.md § Key shared utilities](shared-script-libraries.md#key-shared-utilities) |
| [windows-host-setup.md § Host disk reclaim](windows-host-setup.md#host-disk-reclaim) |

## Where does a piece of knowledge belong? (from AGENTS.md)

Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10), changing only the heading, the
relative links and the repository count; shortened on 2026-10-19. The RULES stayed there; this is
the reference behind them.

`AGENTS.md`'s reuse rules are about code. The same discipline applies to **what you write down**,
and [the question above](#where-does-a-piece-of-knowledge-belong) decides it. Most topics split
down the middle: "allow the `bindFlt`/`wcifs` filters on a Dev Drive" is ours; "Dart's
`copySync` fails on a bind mount" is OmniAccelerANT's, because it only matters for a Flutter
app.

**Link rather than restate**: restating has produced three broken copies of one command (the
2026-08-11 Dev Drive filter incident, told at the top of [`docs/INDEX.md`](INDEX.md)).
[`shared/templates/AGENTS.md.template`](../shared/templates/README.md) is the consumer-side
skeleton that keeps the split visible.

**A caution against automating this:** a keyword check ("this consumer doc mentions wcifs")
cannot tell *restating* from *applying*. OmniAccelerANT's AddressSanitizer section legitimately
discusses image-level runtimes, because which ASan runtime a Flutter/COM app can survive is a
property of that app. A human has to read it.

## Documentation maintenance, as AGENTS.md carried it

Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10), changing only the heading and the
relative links; shortened on 2026-10-19. The RULES stayed there; this is the reference behind
them.

- **Pre-commit hooks:** run **`make hooks`** once after clone; it points `core.hooksPath` at
  `linux/host-config/git-hooks`. What they run: [the gate list](gate-operations.md#where-the-gates-run).
- **These gates guard the docs; none is optional.** They exist because this tree lost a licence
  page, a doc index and ~50 cross-references to silent drift on a single day. Run them with
  `PREFLIGHT_ONLY=doc-links,doc-dupes,doc-prose,sbom,version-snapshot,readme-length bash linux/scripts/preflight.sh`.
  - `doc-links` — every relative link, deep-link anchor, `file.md § Heading` prose reference,
    and index coverage against BOTH `docs/INDEX.md` and the Sphinx toctree. **Rename a heading
    and this fails**, which is the point.
  - `doc-dupes` — a passage stated twice. Deliberate rule-page / mechanism-page
    overlap is budgeted in `docs/scripts/doc-dupes.allow`, which also fails on a stale entry, so
    it cannot decay into a blanket exemption. **Do not add an entry to silence a finding**; give
    the passage one owner and link to it. `docs/INDEX.md` decides which page owns what.
  - `sbom` / `version-snapshot` — the generated licence pages and the curated SBOM must match
    `deps.json` + `versions.env`.
  - `readme-length` — a root README fails over 100 lines. Over 700 words or 160 characters a line
    fails too, unless a census row holds it.
  - `doc-prose` — a page's prose rates may only fall; a new page meets fixed limits. The style:
    [`writing-docs.md`](writing-docs.md).
- **Adding a dependency is a docs change.** A new component needs an entry in
  `docs/deps/deps.json` with an `spdx` id and, if that licence is copyleft, a `source` block, or
  the build fails; a component this repo patches also needs a `modified` marker. Procedure,
  schema and worked examples: [`docs/third-party-licenses.md`](third-party-licenses.md)
  § Maintaining this list. Regenerate with `sync_versions.py --write` and
  `generate_sbom.py --write`.
- **Never hand-edit a generated block.** The licence tables, the version snapshot and
  `docs/deps/sbom-curated.spdx.json` are rewritten from `deps.json` + `versions.env`; edits
  between the `generated:` markers are lost on the next run, and the gate says so.
- Dockerfiles or Linux helpers changed → update `docs/linux-cross-builds.md`,
  `docs/linux-build-basics.md`, `docs/project-info.md`.
- Windows Dockerfiles/scripts changed → update `docs/windows-builds.md`.
- Version defaults changed → run `python3 docs/scripts/sync_versions.py --write`, then
  `python3 docs/scripts/generate-website-licenses.py --write`.
- The canonical `custom.css` lives in the DocumANTation submodule: change it there and commit in
  that repo, then `cd docs && make html` to verify.
- Add a row here when you add a page; the `doc-links` gate fails a page that no row and no
  toctree entry names.
- The docs gates run over this tree, not over a guess. `doc-links` checks every cross-reference
  and every `docs/*.md` pointer in code; `doc-dupes` catches a passage reworded into a second
  page. Budgets live in `docs/scripts/*.allow` with a reason, and a stale row fails.
- A consumer page that restates a hub page fails too, once the consumer seeds
  `doc-dupes-hub.allow`: `doc-dupes --against-hub` in `run-lint-gates.sh --ratchets`
  ([`code-quality-tooling.md`](readme-and-docs-gates.md#consumer-pages-against-the-hub-doc-dupes---against-hub)).
- A README's procedures go to `docs/`, family facts to this hub, and the README links to both.
  The `readme-length` gate checks it.
- Keep the docs lock current. Local docs builds sync `docs/uv.lock` through Astral uv; the image
  build checks it offline while using its shipped Sphinx stack. Change `docs/pyproject.toml` and
  the lock together; see [`project-info.md`](project-info.md#building-the-hubs-docs).
- How each gate decides, and what its allowlist means:
  [`code-quality-tooling.md`](code-quality-tooling.md).

## If you are about to write a procedure in a consumer repo

Check this page first. If the topic is listed, link instead: one sentence of orientation plus the
link, then only what is specific to your project. BeschleunigerBallett's `AGENTS.md` does this
well in its submodule-pins invariant section: it states the one project-specific coupling
(FUZZTEST and the Abseil pin move together), links the shared suite for the mechanism, and keeps
only its own measured numbers locally.
