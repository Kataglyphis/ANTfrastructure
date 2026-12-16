# Linux Build Basics

**Building in and against the Linux images**: the stage hierarchy, single-image builds, multi-arch
runs, the caching map, and the apt-mirror workaround. The cross-compiler lane that produces these
images is [`linux-cross-builds.md`](linux-cross-builds.md); a specific error message is
[`failure-modes.md`](failure-modes.md).

> **Build logging** — which orchestrators accept `--log-dir`, and how to capture the ones that do
> not: [`linux-cross-builds.md`](linux-cross-builds.md#build-logging).

## Image Hierarchy

```
ubuntu:26.04
└── base                                (:base)
    ├── compiler/toolchain              (:cross-compiler-amd64)
    │   └── sdk                         (:cross-sdk-<arch>)
    │       ├── media                   (:cross-media-<arch>)
    │       │   └── android             (:cross-android-<arch>)
    │       └── gpu (variant chain)     (-stages:cross-toolchain-nvidia-<arch>, :cross-toolchain-rocm-<arch>)
    │           └── media → android     (:cross-media-<variant>-<arch> → :cross-android-<variant>-<arch>)
    └── runtime-base                    (:latest-base-<arch>)
        └── package                     (:latest-package-<arch>)
            └── torch/wrapper           (:latest-<arch>)
                └── manifest            (:latest)
```

**Two Build Lanes:**

| Lane | Platform | Purpose | Tag prefix |
|------|----------|---------|------------|
| **Cross lane** | `linux/amd64` | Compile artifacts for all target arches | `:cross-*` |
| **Runtime lane** | Target platform | Package cross artifacts into target-native images | `:latest-*` |

The release target is the multi-arch manifest
`ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest`, assembled from the per-arch wrappers
`:latest-{amd64,arm64,riscv64}`. The stage graph with its tags, platforms and contents:
[`overview.md`](overview.md); a variant's tags:
[`linux-accelerator-images.md`](linux-accelerator-images.md).

## Build Flow

The full `:latest` pipeline:

1. **Cross lane** (stages 1-5, `linux/amd64`, or natively on the build host's own platform with
   `CROSS_BUILD_PLATFORM`):
   - `base` → `compiler` → `sdk` → `media` → `android`
2. **Runtime lane** (stage 6, target platform via QEMU/binfmt for foreign arches):
   - `base` → `package` → `torch`/`wrapper` → `manifest`
   - The arches build one after another. Each wrapper uploads in the background while the next
     arch builds, the content gates and smokes run for every arch at once during the uploads, and
     `manifest` waits for the last upload
     ([why](linux-cross-builds.md#the-wrapper-push-runs-beside-the-next-build)).

The stage graph itself — `CROSS_STAGE_ORDER`, the orchestration helpers and the digest-pinning
API — is owned by
[`linux-cross-builds.md`](linux-cross-builds.md#stage-graph-management-functions-stage-defssh). The
canonical build commands (orchestrator, single-stage, compiler, verification, dry-run):
[`linux-cross-builds.md` § The command reference AGENTS.md used to carry](linux-cross-builds.md#the-command-reference-agentsmd-used-to-carry).

## Rootless Build Networking (host tuning)

This host's rootless BuildKit is tuned for fast build-time downloads. Do not regress these
settings; the exact drop-in files and how to re-apply them are in `docs/project-info.md`.

- The OCI worker runs with `--oci-worker-net=host` (via
  `~/.config/systemd/user/buildkit.service.d/override.conf`), so every `RUN` step (for example the
  LLVM `git fetch` in the cross-compiler build) uses host networking instead of the slow rootless
  bridge/slirp path. A plain `nerdctl build` already gets it; you do not need `--network host`.
- Docker Hub pulls are mirrored through `mirror.gcr.io`, but mirrors only speed up `FROM ...` image
  pulls, not in-build `git`/`curl` downloads.

## Caching Layers (what is cached where)

The chain caches at every level it can; know the map before "optimizing":

| Layer | Mechanism | Notes |
|---|---|---|
| Image layers | BuildKit layer cache (per RUN/COPY vertex) | The foundation. The expensive compiler RUNs bind-mount ONLY their per-file source closure, so unrelated edits don't bust them. |
| Cross-run stage cache | `--cache-to type=local` exports under `~/.cache/kata-buildcache/<stage-slug>` | Written by every chain stage; the between-stage disk guard LRU-prunes but PROTECTS slugs of stages still to run. |
| Other hosts | inline registry cache (`--cache-to type=inline` on push) | Embedded in the image config, so immune to ghcr's oversized-blob 400s. |
| Rust | sccache through the guarded launcher (`01-core/sccache-launcher.sh`), ON by default since 2026-08-27 | `setup_sccache` exports `RUSTC_WRAPPER=<launcher>` (`compiler-cache.sh:199`), and `setup-gstreamer.sh:50` runs it before `build-gstreamer-monorepo.sh`'s `build_gstreamer_monorepo` tests `[ -z "${RUSTC_WRAPPER+x}" ]`, so gst-plugins-rs is wired without `ENABLE_SCCACHE_RUST`; that gate now only covers the `media_common_init` copy of the call (`03-media/core/common.sh`). The 2026-08-20 disable (server dying at 99%) was the shared-TCP-port server reaching a sibling step's daemon; `SCCACHE_SERVER_UDS` cured it, and with the launcher a hiccup costs hits, not the build. Opt out with `RUSTC_WRAPPER=""`, as `Dockerfile.toolchain` and `Dockerfile.package` do. The full multi-tier design is specced in the backlog (the roadmap below). |
| C/C++ objects | **sccache** since 2026-08-26 (owner decision, reversing the 2026-08-17 "full switch rejected"), mandatory: an unusable sccache fails the stage, and nothing falls back to ccache | Every launcher resolves through `compiler_cache_launcher()` in `01-core/common.sh`: GCC via `build-gcc.sh --ccache` (a historical name: it means "use the compiler cache"), LLVM via `CMAKE_*_COMPILER_LAUNCHER`, media via `compiler-cache.sh`, the riscv64 Flutter engine via `re_compile_cache`. Relativization is per launcher: `CCACHE_BASEDIR` for ccache, `SCCACHE_BASEDIRS` for sccache (so `SCCACHE_LINUX_VERSION` pins a release in `versions.env`; the distro 0.13.0 lacks it). sccache's sloppiness knobs (`file_stat_matches`, `ignore_time_macros`) have no env path; `Dockerfile.base` writes them into `/etc/sccache/config.toml`, where they never apply, because the chain always sets `SCCACHE_DIR` (below). Direct mode has an env path, `SCCACHE_DIRECT`, which `ensure_sccache_env` sets to `false` (why: below). Both cache mounts stay on every heavy RUN (§ Caching discipline in AGENTS.md). |
| Package managers | apt / cargo / uv / pip cache mounts | `sharing=locked` throughout. |
| Sources | GCC tarball shared across host+targets (`GCC_TARBALL_CACHE_DIR`); LLVM source under `/var/cache/llvm-src`; ONNX-web + ffmpeg-sdks version-keyed mounts | The remaining media clones (opencv/gstreamer/ffmpeg/onnx) re-fetch on a cache bust. Read the backlog item before adding mounts: `clone_or_update_repo` needs corrupt-dir hardening first, or a killed run poisons the shared source cache. |
| GC budget | `~/.config/buildkit/buildkitd.toml` pins `gckeepstorage` | Without it, buildkit's DEFAULT GC decided whether the multi-hour layers survive between runs. Restart buildkitd BETWEEN runs only (`systemctl --user restart buildkit`), never while a build solves. |

### Why compiler caches AND BuildKit layer caching — the multiplication

The two work at different granularities and cover each other's blind spots; neither replaces the
other:

- **BuildKit layer cache** is binary per RUN step: hit = 0 seconds, miss = the whole step
  re-executes. Its blind spot is the moment you pay: a one-character edit to any file in a step's
  mount closure re-runs the entire multi-hour compile.
- **Compiler caches** (ccache/sccache) work per translation unit: when the layer MISSES, they turn a
  from-scratch compile into mostly cache lookups. One changed file re-links, thousands of unchanged
  objects hit.
- **They multiply:** the layer cache is the fast path for "nothing changed", the compiler cache the
  amortizer for "something changed". A closure edit that costs hours cold costs minutes warm.
- **Defense in depth:** compiler caches live in `--mount=type=cache` volumes that survive
  layer-cache loss (GC, evictions, worker resets; see the 2026-08-08 unexplained base cache-miss),
  and a remote tier survives even cache-mount loss and extends across hosts.

### Why sccache for C/C++, with ccache kept as the fallback (SUPERSEDES the old HYBRID)

> This section used to argue that ccache should own C/C++ and sccache only Rust. The owner reversed
> that on 2026-08-26 and the C/C++ switch shipped. The arguments are updated, not deleted, because
> all three still hold, the hit-rate one included: the switch accepted that cost, it did not refute
> it.

- **The old "ccache wins C/C++" argument was conditional, and its condition holds today.** It rested
  on sccache's C/C++ path "always preprocessing", true whenever preprocessor-cache mode (sccache's
  analogue of ccache's direct mode) is off, and it is off. `Dockerfile.base` still writes
  `use_preprocessor_cache_mode = true` into `/etc/sccache/config.toml` (`SCCACHE_CONF`), which never
  applies: sccache reads the file, but while `SCCACHE_DIR` is set it builds `[cache.disk]` from the
  environment and drops the file's
  ([`build-cache-tiers.md`](build-cache-tiers.md#the-shipped-images-cache-dirs)). The environment's
  default turns the mode on, so `ensure_sccache_env` in `01-core/common.sh` exports
  `SCCACHE_DIRECT="${SCCACHE_DIRECT:-false}"` on every launcher resolution. The mode was turned off on 2026-08-26 after it broke two builds: it
  re-reads the INPUT FILE to store the entry AFTER the compile, CMake's TryCompile probes delete
  their scratch dir immediately, and the re-read's ENOENT is FATAL to sccache. It killed OpenCV's
  compiler test, then onnxruntime's, three times running. The cost is hit rate, not correctness;
  `SCCACHE_DIRECT=true` re-enables it. So sccache's C/C++ hit costs a preprocess that ccache's
  direct-mode hit does not.
- **The real operating difference is failure behaviour, not hit rate.** sccache HARD-FAILS on a
  compiler it cannot identify; ccache just execs it. That is why ccache stays installed and mounted
  as the fallback, and why `linux/scripts/02-toolchain/probe-sccache.sh` exists: run it inside the
  compiler image before committing hours to a change; it asserts per compiler shape that the
  compile survives AND that cache activity was recorded.
- **sccache is irreplaceable for Rust AND the GPU compilers**: ccache cannot wrap rustc, nvcc's
  device compiles or hipcc (ROCm); sccache handles all three first-class. With
  `CUDA_ARCHITECTURES="75;86;87;89;120"` every CUDA kernel compiles FIVE times, so for the GPU
  onnxruntime/opencv builds this is the single biggest cache lever in the repo. Gates:
  `ENABLE_SCCACHE_RUST` (only the `media_common_init` call; the gstreamer lane wires Rust regardless,
  see the Rust row above), `ENABLE_SCCACHE_CUDA` (nvcc in the ONNX GPU build and OpenCV's CUDA
  config; default 1 since 2026-10-17) and `ENABLE_SCCACHE_HIP` (hipcc in the ONNX AMD build; default
  1 as well, [build-cache-tiers.md § 5.4](build-cache-tiers.md#nvcc--hipcc)).
- Both need **measurement to stderr** (the stream the 2MiB step-log clip never cuts): an unmeasured
  cache regresses invisibly (proved live: the launcher never reached LLVM's nested sub-builds, 0%
  gain on identical inputs).
- `compiler-cache.sh::setup_sccache` has documented this division of labor all along; 2026-08-08
  wired the Rust half behind a gate, and 2026-08-27 put it on by default through the guarded
  launcher (32668ed, plus 9cc5d72: `setup_sccache` had been exporting bare `sccache`
  unconditionally, which defeated the wiring entirely).

**Roadmap to "everything cached" (all specced, closure-batched):** ccache `remote_storage` +
`SCCACHE_REDIS` against one host-local backend (shared infra with the Windows lane's sccache; no
cross-OS hits, shared plumbing) → launcher forwarding into LLVM's nested sub-builds → version-keyed
source-tree mounts once `clone_or_update_repo` is corrupt-dir-hardened → NDK download cache.
Cache-mount coverage in the Dockerfiles is already complete where work happens (verified
2026-08-08: the thin-looking package/torch counts are symlink/validation steps with nothing to
cache).

**Process rule that beats every mechanism:** between chain runs that should cache-hit each other,
touch nothing in the base/toolchain closures (01-core, 02-toolchain, versions.env, the bundled smoke
scripts, the Dockerfiles): identical context bytes turn the next run into a pure re-export.
`--no-push` full chains from `base` are supported since 2026-08-30 via the local OCI-layout handoff;
only runs RESUMED mid-chain are refused (`docs/linux-cross-builds.md`).

## Running the published image

```bash
nerdctl run -it --rm ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest

# The default CMD is a shell — nothing listens until you start a server.
# Publishing 8443 only helps once one is running inside; the separate
# :webserver image is the one that serves HTTP, on 80/443.
nerdctl run -it --rm -p 8443:8443 ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest
```

Rootful nerdctl needs `sudo`. The sudo-less route is the rootless containerd + BuildKit stack this
repo builds with, not the `docker` group, which nerdctl never consults (containerd's socket is
`root:root 0660`). That stack also installs without sudo:
[`linux-host-setup.md` § B3c](linux-host-setup.md#b3c-install-rootless-into-homelocal-no-sudo).
On a Jetson, rootless nerdctl needs three extra flags:
[§ B2b](linux-host-setup.md#b2b-a-gpu-container-on-a-jetson-with-rootless-nerdctl). The WebRTC
signalling server behind port 8443:
[`runtime-services.md` § WebRTC Streaming](runtime-services.md#webrtc-streaming).

### A lane under a rootless engine on a Linux host runs as root

Rootless nerdctl maps the host user to the container's root, so the image's uid 1001 lands on a
subuid that may not write a bind-mounted checkout: `Cannot open file, path =
'.dart_tool/package_config.json' (OS Error: Permission denied, errno = 13)`. Pass `--user 0:0`
when `nerdctl info` reports `name=rootless` on a Linux host; every file the lane writes is then the
host user's. As root, GNU tar also restores an archive's owners, and one beyond the engine's 65,536
subuids fails the extraction (Flutter's `gradle-wrapper.tgz` carries uid 397546: `Cannot change
ownership to uid 397546, gid 5000: Invalid argument`), so `TAR_OPTIONS=--no-same-owner` goes with
the user. CI and wslc need neither. `run-in-ci-image.sh` passes both only for a root image.
Otherwise it runs the image's user on a copy
([how](shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image)).

## Optional Ubuntu Apt Mirror Workaround

- When the default Ubuntu archive mirror is slow, add both `--build-arg USE_FAST_UBUNTU_MIRROR=true`
  and `--build-arg FAST_UBUNTU_MIRROR_URL=...`. A German mirror, for example:
  `--build-arg FAST_UBUNTU_MIRROR_URL=http://de.archive.ubuntu.com/ubuntu/`.
- The helper rewrites archive **and** `security.ubuntu.com` entries to the mirror by default (AS1: a
  host `-security` on a different archive than the target pocket reproduces the Multi-Arch:same
  skew); `FAST_UBUNTU_REWRITE_SECURITY=false` is the explicit opt-out, and a mirror must carry
  `-security` for the arches you build.
- Helper scripts expose the same behavior via `--fast-ubuntu-mirror` and `--fast-ubuntu-mirror-url`.

Generic usage:

```bash
mkdir -p ./logs/build-logs
sudo nerdctl build \
  --build-arg USE_FAST_UBUNTU_MIRROR=true \
  --build-arg FAST_UBUNTU_MIRROR_URL=http://de.archive.ubuntu.com/ubuntu/ \
  -f <dockerfile> \
  . 2>&1 | tee ./logs/build-logs/nerdctl-build.log
```

Supported Dockerfiles: `linux/Dockerfile.base`, `linux/Dockerfile.toolchain`,
`linux/Dockerfile.sdk`, `linux/Dockerfile.media`, `linux/Dockerfile.android`,
`linux/Dockerfile.package`, `linux/Dockerfile.nvidia`, `linux/Dockerfile.amd`,
`linux/Dockerfile.torch`. Not supported / not needed: `linux/webserver/Dockerfile` is not wired for
this flag; `windows/Dockerfile` does not use apt.

Local smoke validation for the shared package+wrapper flow (native mode). Native mode takes an
android image built natively for the target, and nothing publishes one (the chain's is
`:cross-android-<arch>`), so put your own in place of `:android` below:

```bash
mkdir -p ./logs/build-logs && \
nerdctl build --platform linux/amd64 \
  -t local/kataglyphis:latest-wrapper-smoke-amd64 \
  -f linux/Dockerfile.package \
  --target wrapper-smoke \
  --build-arg BASE_IMAGE=ghcr.io/kataglyphis/kataglyphis_beschleuniger:base \
  --build-arg ARTIFACT_IMAGE=ghcr.io/kataglyphis/kataglyphis_beschleuniger:android \
  --build-arg ARTIFACT_PLATFORM=linux/amd64 \
  --build-arg TARGET_ARCH=amd64 \
  --build-arg BUILD_MODE=native \
  . 2>&1 | tee ./logs/build-logs/wrapper-smoke-native.log
```

Cross-mode variant (validates cross-assembled artifacts):

```bash
mkdir -p ./logs/build-logs && \
nerdctl build --platform linux/amd64 \
  -t local/kataglyphis:latest-wrapper-smoke-amd64 \
  -f linux/Dockerfile.package \
  --target wrapper-smoke \
  --build-arg BASE_IMAGE=ghcr.io/kataglyphis/kataglyphis_beschleuniger:base \
  --build-arg ARTIFACT_IMAGE=ghcr.io/kataglyphis/kataglyphis_beschleuniger:cross-android-amd64 \
  --build-arg ARTIFACT_PLATFORM=linux/amd64 \
  --build-arg TARGET_ARCH=amd64 \
  --build-arg BUILD_MODE=cross \
  . 2>&1 | tee ./logs/build-logs/wrapper-smoke-cross.log
```

The `build-runtime-manifest.sh` helper uses the same local-only handoff internally, so
`--skip-manifest` and other non-push runs do not require a registry-visible base/package tag.
`build-runtime-manifest.sh --manifest-only` (alias `--repair`) creates/pushes the manifest only, to
repair a manifest from existing per-arch wrappers without rebuilding images. The runtime helpers
still run the Torch stage on the real target platform, so the final image includes `/opt/venv`.

The app wheelhouse, GCC compilation patterns (native vs Canadian cross), the clang/cc symlink setup
and LLVM_RELEASE forwarding through SDK rebuilds: `docs/linux-cross-builds.md`.

## Multi-Arch Build

> **QEMU/binfmt:** If foreign-architecture builds/runs fail with `exec format error`, register the
> QEMU emulators first. On this **rootless** host use `linux/scripts/setup-rootless-binfmt.sh`
> (**no sudo**): a plain `nerdctl run --rm --privileged tonistiigi/binfmt --install all` prints "OK"
> but does **not** take effect rootless (it registers in a throwaway namespace; why: *Host
> prerequisite: QEMU/binfmt* in `docs/linux-cross-builds.md`). `build-runtime-manifest.sh`
> auto-registers before its runtime smokes. Registration is per-boot; `--install-service` makes it
> persistent.

### RISC-V64 example

```bash
mkdir -p ./logs/build-logs && \
nerdctl build --platform linux/riscv64 --build-arg GSTREAMER_VERSION=1.29.2 --build-arg FRESH_RUN_ID="$(date +%s)" \
  -t ghcr.io/kataglyphis/kataglyphis_beschleuniger:riscv -f linux/Dockerfile.media \
  . 2>&1 | tee ./logs/build-logs/riscv64-build.log
```

`Dockerfile.media` builds FROM `BASE_IMAGE` (default `local/kataglyphis:sdk`), which must be a
riscv64 sdk image here. It carries no registry cache ref on purpose: ghcr rejects an
oversized `mode=max` cache blob with `400 Bad Request`, failing the build
([`build-cache-tiers.md` § 4](build-cache-tiers.md)). The chain's own riscv64 media is a cross
build: `build-cross-stage.sh --stage media --arch riscv64`.

`linux/Dockerfile.torch` is the final wrapper image; build it through the orchestrator, or validate
packaging more cheaply via the `wrapper-smoke` target in `Dockerfile.package` (see
`docs/linux-cross-builds.md` § "Local wrapper smoke validation").

For media-build validation before the slow gstreamer+libcamera serial tail, `Dockerfile.media`
exposes a `media-smoke` alias that stops at the `media-inputs` aggregation stage:

```bash
mkdir -p ./logs/build-logs && \
nerdctl build --platform linux/amd64 \
  -t local/kataglyphis:media-smoke-amd64 \
  -f linux/Dockerfile.media --target media-smoke \
  --build-arg BASE_IMAGE=local/kataglyphis:cross-sdk-amd64 \
  . 2>&1 | tee ./logs/build-logs/media-smoke-amd64.log
```

For a hands-off cross build of `:latest`, use the orchestrator `linux/scripts/build-cross-chain.sh`:
it chains `base -> compiler -> sdk -> media -> android -> runtime` with digest-pinned stage handoff.
The full pipeline: `docs/linux-cross-builds.md`; the stage handoff rules: `AGENTS.md`.

## Linux packages that run outside the image

A package built in `:latest` links what only the image has, and the image hides that: every library
is there, so a check inside it passes. On 2026-10-16 AccelerANTgine 0.0.1's `.deb`, tarball and
AppImage started nowhere else: GCC 16.2's `libstdc++` (`GLIBCXX_3.4.36`, newer than any distro's,
Ubuntu 26.04's included) and the chain ONNX Runtime were neither bundled nor declared, and the
executable had no RUNPATH to its own `lib/`.

### What a package carries

`kataglyphis_install_linux_closure` in `cmake/CPackCommon.cmake` is the Linux twin of
`kataglyphis_install_package_dlls`. At install time, so in every CPack generator's staged tree and
in the flatpak's `cmake --install`, it runs the [ELF closure walker](#the-elf-closure-walker): every
library the installed files need goes to `lib/<PRIVATE_DIR>`, found through `$ORIGIN` RUNPATHs.

- The C++ compiler's runtime directory is searched first, since the image has two `libstdc++`.
- `SYSTEM` names what the package's `Depends` bring instead (a distro's GStreamer); `PROTECT` copies
  the chain ORT unpatched for G6.
- `NO_DEFAULT_SYSTEM` removes the walker's built-in system list; provide each actual host dependency
  with `SYSTEM`. `EXTERNAL_LIBRARY_PATH` requires `LOADER` and preserves nonempty host SDK paths.
- `PRESERVE_ORT_IN_APPIMAGE` requires that external launcher and prevents CPack's AppImage generator
  from patching wheel-matched `libonnxruntime*.so*` files after the install-time provenance check.
  Verify the finished AppImage against the wheel as well as the staged tree.
- Never `lib/` itself: `ldconfig` would serve a bundled `libstdc++` to every program.
- Only the top-level project's call counts: a project embedded by `add_subdirectory` (AccelerANTgine
  in OmniAccelerANT's plugin, until it left) would otherwise rewrite the consumer's bundle, chain ORT included.

**Every bundled ELF needs its own `$ORIGIN` RUNPATH, because RUNPATH is not transitive.** It serves
the direct dependencies of the file that carries it, nothing else: a plugin the executable
`dlopen`s does not search the executable's `$ORIGIN/lib`, so a library in the bundle that only the
executable's RUNPATH reaches is present and still not found (measured in OmniAccelerANT's Flutter
bundle). So the closure gives each user of a bundled library an `$ORIGIN`-relative RUNPATH, and
`--check` fails a file whose library is in the lib dir but not on its own RUNPATH.

### The ELF closure walker

`06-packaging/elf-closure.sh --bundle DIR --lib-dir DIR [options]`; `python-app-closure.sh` is the
same script under the name `CPackCommon.cmake`, `python-app-bundle.sh` and the consumers call. Every
ELF in the bundle gets the libraries it lacks copied into the lib dir, under the name the loader asks
for, and by default an `$ORIGIN` RUNPATH to them.

- **Where a library comes from:** `--from SONAME-GLOB=DIR`, that directory or nowhere (the chain ORT,
  the compiler's `libstdc++`); then each `--search` in order; then `--ldconfig`, the ld.so cache.
- **`--ldd`** takes a file's libraries from `ldd` instead of its NEEDED entries: transitively, found
  where the loader finds them. A library that an excluded one needs therefore still travels. The
  walker rejects a failed or incomplete inspection, including output that omits a direct NEEDED
  entry; a valid ELF with no dynamic dependencies may still be static or the loader itself.
- **Host SDK dependencies:** `--direct-only GLOB` limits matching bundle files to their direct
  NEEDED entries; `--reject-source-root DIR` refuses to copy from a host-runtime source tree.
  Only use these with explicitly declared host dependencies and a clean-host package test.
- **Never copied:** the built-in system list (`--no-default-system` drops it, for a bundle that
  carries its C runtime), `--system` (the package's `Depends` bring it) and `--exclude` (the
  target's own copy has to load: libcamera, whose IPA and tuning match the target's kernel).
- <a id="the-default-system-list"></a>The default system list is glibc and the GL dispatch
  libraries (`libGL`, `libEGL`, `libGLX`, `libOpenGL`). The host's driver plugs into those. GLib,
  GObject, X11, ICE and SM travel, since a clean Ubuntu 26.04 has none of them. An AMD package that
  left GLib to the host did not start there. The bundled copies come from the image, which is never
  older than the target. A package whose `Depends` brings one names it with `--system`. A tarball
  or AppImage needs the GL dispatch libraries on the host; a `.deb` declares their packages.
- **`--relocatable`** counts a RUNPATH entry only inside the bundle: an image path such as
  `/opt/gstreamer/lib` resolves in the image and is dead on the target. **`--no-runpath`** copies
  and patches nothing else; **`--check`** copies nothing and fails on what a finished bundle lacks.
- <a id="dead-run-path-entries"></a>Dead run path entries: under `--relocatable`, only an
  `$ORIGIN` entry that stays inside the bundle is kept. The walker drops any other entry, such as a
  build host's `/tools/deps/lib`, and keeps DT_RPATH as DT_RPATH. A protected file, or any file under
  `--no-runpath`, stays unpatched. Any dead entry in a protected file fails the walk: it ships as is,
  and a target that has that directory serves the file from it. Under `--no-runpath`, a dead DT_RPATH
  fails, because it outranks the launcher's library path; a dead DT_RUNPATH is left, because it comes
  after that path.
  `--check` fails on a dead entry in any file it would patch.
- **`--library-path DIR[:DIR...]`** names bundle directories that every launcher hands the loader.
  A library there resolves ahead of any RUNPATH, as `ld.so` searches it; a link out of the bundle
  does not count. The entries follow the census's rules: relative, physical, inside the bundle.
  A ROCm Python bundle states its `capi` this way, because the plugin MIGraphX EP there must stay
  unpatched ([python-app-bundles.md](python-app-bundles.md#linux-gpu-bundles)).

| Bundle | Options |
| --- | --- |
| A Flutter bundle | `--relocatable --no-runpath --no-default-system --system <its list> --from 'libonnxruntime*=<chain dir>' --from 'libstdc++.so.6=<compiler dir>' --from 'libgcc_s.so.1=<compiler dir>' --search <GStreamer libdir> --ldconfig` |
| A container-less GStreamer bundle | `--ldd --no-default-system --no-runpath --exclude 'libcamera.so.*' --exclude 'libcamera-base.so.*' --exclude 'libonnxruntime.so*'` |

Run against OmniAccelerANT's Flutter and ObservANT walkers and OxidANT's host-libcamera walker on
bundles of `:latest`'s own libraries (2026-10-19), each call above produced the same files, byte for
byte. Suite `tests/test-elf-closure.sh`; the `packaging.elf-closure-*` mutations prove it.

### The ELF hardening gate

`06-packaging/verify-elf-hardening.sh FILE[:executable|library][:fortify|no-fortify]...` reads each
shipped ELF with `readelf` and requires PIE (an executable's type DYN with an INTERP segment), a
`GNU_RELRO` segment, BIND_NOW, a `__stack_chk_fail` import and, unless the spec says `no-fortify`, a
`__*_chk` import from `_FORTIFY_SOURCE`. It prints one `hardening ok:` line per file with what it
found, one `hardening FAIL:` line per missing property, and exits 1 on any; 2 is a usage error.
`Hardening.cmake` gives GCC and Clang on Linux the PIE and `-z relro -z now` half (CON294:
BeschleunigerBallett had linked with neither, while AccelerANTgine had set them itself). A consumer
extracts its packages and names the ELFs, as AccelerANTgine's `verify-package-hardening.sh` does;
a binary that calls nothing `_FORTIFY_SOURCE` can bound, such as a small demo, takes `no-fortify`.
`tests/test-verify-elf-hardening.sh` compiles a hardened fixture and one per missing property.
Its PE twin is `Assert-PeHardening -Path <files> [-NoCfg <leaf names>]` in
`windows/scripts/modules/WindowsPeHardening.Common.psm1`: it reads each file's DllCharacteristics
and throws naming every PE without DYNAMIC_BASE, NX_COMPAT, HIGH_ENTROPY_VA (PE32+) or GUARD_CF,
the bit BeschleunigerBallett's binaries lacked before CON290; `-NoCfg` waives CFG for a
third-party DLL built without it. `windows/scripts/tests/PeHardening.Tests.ps1` holds it on synthetic PEs. Six refusal mutations check the required bits, header offset and fatal verdict; they do not inspect a real linked consumer binary.

### glibc travels, and a newer host glibc wins

**glibc travels too, with `LOADER`** (2026-10-17). The image links against glibc 2.43, newer than
Debian 13's 2.41 and Ubuntu 24.04's 2.39. `06-packaging/bundle-loader.sh` moves each executable
into `lib/<PRIVATE_DIR>` beside the image's loader, puts glibc's libraries in its `glibc/`, and
leaves a launcher in its place.

**The launcher takes the bundled glibc only when the host's is older** (2026-10-17): it reads the
host loader's `--version`, and on the bundled version or newer it starts the program itself, under
its own name (`exec -a`). A host glibc newer than the bundled one must win, because the host's GL
drivers are built against it: the app flatpak aborted at start on org.freedesktop.Platform 26.08,
whose Mesa needs `GLIBC_2.44`, under the bundled 2.43 (`No provider of eglGetPlatformDisplayEXT
found`). The same holds for any distro newer than the image. On an older host it runs the program
through the bundled loader with `--library-path <lib>/glibc:<lib>`, as ObservANT's does; glibc sits
apart from `<lib>` so the host loader never finds it through a RUNPATH.
`KATAGLYPHIS_BUNDLED_GLIBC=1` forces that path, for a test or a host whose newer glibc misbehaves.

The bundled loader makes `/proc/self/exe` name the loader, so a program that finds its data from
there (a Flutter runner) takes `--beside`: it stays in its directory as `<name>.bin` with the loader
next to it, and only glibc goes to `<lib>/glibc`. A second run finds its own launcher and stops. The
launcher reads the host's version through a command substitution: with `read < <(...)` that child
outlived the `exec` as a stray child of the program, which Python's `forkserver` warns about. A
Python app bundle puts the same launcher on its interpreter
([`python-app-bundles.md`](python-app-bundles.md#the-images-glibc-travels)).

### Immutable native helpers

A helper whose compiled bytes are part of a package proof must retain those bytes during
relocation. Call `kataglyphis_install_linux_closure(LOADER PRIVATE_DIR <name> TARGETS <targets>
IMMUTABLE_HELPERS <installed-relative-path>...)`. A helper installed in `libexec/` or `lib/`
belongs in this list; ordinary executable `TARGETS` are resolved under the install bindir.
Library-only targets are supported when the call supplies immutable helpers. Embedded projects
still leave their parent's install tree alone. Consumers can require
`COMMAND kataglyphis_linux_immutable_helpers` before using the new argument with a pinned Hub.

The shared `bundle-loader.sh --preserve-bytes BUNDLE LIB-DIR EXECUTABLE...` leaves a launcher at
each selected path and moves its original ELF to `LIB-DIR/<basename>-bin`. `--beside` keeps the
native file next to its launcher as `<basename>.bin`. Both loader branches use the private library
directory without patching the helper's RUNPATH. `--external-library-path` additionally retains
nonempty host SDK directories after that private directory. Without this opt-in, a helper's host
loader receives only the private library directory. Arguments and worker exit statuses survive
both branches. Legacy RPATH is refused because it takes precedence over the launcher's path.

Helpers must be regular executable files inside the bundle. Library directories must also stay
inside it. CMake requires literal relative paths without traversal and unique helper basenames;
existing native payloads refuse replacement. Rerunning the same launcher policy is idempotent;
changing byte-preservation policy requires freshly staged executables.

CMake wraps helpers before its ordinary launcher and ELF closure steps, protects each exact
private native path, then compares its hash with the original staged helper. The one generated
AppImage patcher combines those basenames with optional ORT preservation. Its shared
`patchelf-keep-glibc.sh --keep-name BASENAME` option is repeatable and checks only the final target
argument, so a similarly named flag value cannot suppress an unrelated patch.

`bash linux/scripts/tests/test-linux-immutable-helpers.sh --output-dir NEW_ABSOLUTE_DIR` retains
the real fixture's build logs, relocated trees and TGZ/DEB outputs. The default invocation cleans
its temporary directory. These checks prove transport and stage-to-package byte identity for the
fixture. Consumers must separately compare their successful build artifact with every finished
package payload, including AppImages, and exercise installed DEBs and actual AppRun. The helper
transport authenticates no source and proves neither GPU inference nor complete licences.

### ONNX Runtime providers and host SDK paths

Source `linux/scripts/06-packaging/ort-runtime-bundle.sh` and call
`stage_ort_runtime DEST ORT_DIR cpu|nvidia|amd`, or invoke the script with the same arguments.
It stages the two chain ORT aliases and, for a GPU variant, the shared provider and its CUDA or
MIGraphX provider. It checks all requested inputs before writing and copies their bytes unchanged.
The caller must prove provenance, match all staged ORT files to their wheel, and carry its license
texts. Staging does not test a GPU or make vendor runtime libraries available.
An AMD package `--protect`s the staged plugin module in its closure, because its checks compare
the module with the image's byte for byte; the closure then gives it no `$ORIGIN` RUNPATH (its own
names image paths only), and the package's G6 call states the launcher's library path instead
([`consumer-image-contract.md`](consumer-image-contract.md#prove-your-bundle-ships-the-images-onnx-runtime)).

`bundle-loader.sh --external-library-path` preserves nonempty `LD_LIBRARY_PATH` entries for host
SDK libraries while putting the bundle's private library directory first. It supports either the
normal layout or `--beside`, on both host and bundled glibc paths. CMake callers opt in with
`kataglyphis_install_linux_closure(LOADER EXTERNAL_LIBRARY_PATH ...)`. An existing launcher made
without the option must be restaged. Specify the vendor libraries separately as host dependencies;
an empty path element never adds the current directory to the loader search. The staging and closure
suites exercise these behaviors, but do not establish GPU compatibility or runtime redistribution.

`bundle-loader.sh --library-path DIR[:DIR...]` puts bundle directories on both glibc paths of the
launcher: after `<lib>` in the bundled loader's `--library-path`, and in an exported
`LD_LIBRARY_PATH` for the host-glibc `exec`, which takes no option. With `--external-library-path`
they sit between `<lib>` and the host's entries. The entries follow the census's rules, so the path
the closure and G6 are told is the one the launcher writes. A rerun with another path is refused.

`bundle-loader.sh --gcc-unwinder` preloads the bundle's `libgcc_s.so.1` so GCC's unwinder owns
`_Unwind_*` ahead of a Flutter engine's own; an AMD bundle needs it
([the failure](linux-cross-failures.md#a-flutter-app-on-rocm-aborts-with-filesystem_error)).

`LOADER` turns `dpkg-shlibdeps` off (it reads the bundled glibc as the system's and pins
`libc6 (<< 2.44)`), so `DEBIAN_DEPENDS` names what the system still brings; it also hands CPack's
AppImage generator `patchelf-keep-glibc.sh`, because the generator patches every library without a
RUNPATH, and a patched loader segfaults. AccelerANTgine's `.deb`, tarball and AppImage start on
Debian 13 (a Raspberry Pi 5) and Ubuntu 26.04 this way. Without `LOADER` the packages need glibc 2.43:
Ubuntu 26.04 and newer.

Native AMD packages load the CPU ORT core and carry `libmigraphx-ep.so` separately. Source
`ort-runtime-bundle.sh` before `ort-package-proof.sh`, then call
`ort_package_stage_amdgpu_licenses ROOT LIB_DIR NEW_LICENSE_DIR` after staging the module.
An optional fourth `NEW_PROVENANCE_FILE` also stages the image's original `provenance.txt`.
Keep this file outside the exact license tree, with an existing parent inside `ROOT`.
Pass the same fourth path to `ort_package_verify_amdgpu` when checking finished payloads.
Missing, empty or linked originals, changed or linked payloads, escaping parents and existing
stage targets fail. Copy failures retain their raw status; staging is not atomic.
The destination parent must already exist inside `ROOT`; stale destinations refuse. The helper
copies the image's complete original license tree, preserving transitive texts, and requires its
original plugin LICENSE before writing. Allocation and copy errors retain their raw statuses.
A native AMD package stages with this helper. It writes the layout of `stage_plugin_ep_notices`.
It also checks the module and keeps every path inside `ROOT`. The other helper serves the Python
bundle and other plugin roots
([third-party-licenses.md](third-party-licenses.md#a-plugin-eps-own-texts)).

Run `ort_package_verify_amdgpu ROOT LIB_DIR PLUGIN_LICENSE_DIR` on every extracted finished
format. It refuses an escaping or different module, the legacy in-tree provider, missing or
changed original texts and extra inventory entries. This supplements the CPU wheel's core/notice
proof; it does not prove ELF architecture, runtime linkage, provider registration or GPU inference.
Use `ort_package_require_program ROOT FILE` for required launchers and native companions;
it checks regular executable files and containment, while callers bind their exact bytes separately.

### GStreamer loads from the package alone

The family's packages carry the image's own GStreamer, never the host's (owner rule, 2026-10-17):
a host's `/usr/lib/*/gstreamer-1.0` plugins are built against another GStreamer. Four settings
make GStreamer use the package and nothing else:

| Variable | Value | Why |
| --- | --- | --- |
| `GST_PLUGIN_PATH` | the package's `gstreamer-1.0/` | the bundled plugins |
| `GST_PLUGIN_SYSTEM_PATH`, `GST_PLUGIN_SYSTEM_PATH_1_0` | empty | unset, GStreamer adds the host's plugin directories |
| `GST_REGISTRY_FORK` | `no`, only where no `gst-plugin-scanner` travels | GStreamer scans in-process instead of warning `External plugin loader failed` |
| `GST_REGISTRY` | one file per installed copy, under `$XDG_CACHE_HOME` | a copy never reads a registry another GStreamer wrote |

A launcher can write them (a Python app bundle's do:
[`python-app-bundles.md` § GStreamer](python-app-bundles.md#gstreamer)), or the library that starts
GStreamer sets them from an ELF constructor, each only when unset, so a user's value still wins
(AccelerANTgine's `bundled_gstreamer.cpp`, OmniAccelerANT's `runtime_paths.cc`). The plugins'
libraries come through the closure; the image reaches `/opt/gstreamer/lib`, `/opt/ffmpeg/lib` and
`/opt/libcamera/lib` only through `ld.so.conf`, so the closure's search list must name them.

libcamera installs under `lib` on every lane. Meson on Debian picks `lib/<triplet>` for a native
build and `lib` for a cross build. So amd64 put `libgstlibcamera.so` under
`/opt/libcamera/lib/x86_64-linux-gnu/gstreamer-1.0`, where neither `GST_PLUGIN_PATH`,
`ld.so.conf` nor `gstreamer-bundle.sh` looks, and every amd64 bundle reported the optional plugin
missing. `build-libcamera.sh` passes `--libdir=lib`, and `smoke-media.sh` fails an image whose
plugin is not in `/opt/libcamera/lib/gstreamer-1.0`. It does not prove that a camera works.

**A package with `webrtcsink` ships the scanner and names it in `GST_PLUGIN_SCANNER`, without the
fork setting.** An in-process scan of a fresh registry can register `webrtcsink` before its encoders,
so a filesystem listing that plugin first ends the stream with `No codec available`. Pass the scanner
to `bundle-loader.sh`, which leaves a launcher that picks the same glibc as the executables
(AccelerANTgine's `CPackOptions.cmake`). A broken scanner falls back in process with only the warning
above, so a check has to fail on that warning.

`06-packaging/gstreamer-bundle.sh copy --dest DIR --plugin NAME...` copies the named plugins out of
the image (a missing `--plugin` fails, a missing `--optional` is named). `gstreamer-bundle.sh check
--plugins DIR ELEMENT...` asks the image's `gst-inspect-1.0` for each element under exactly the
environment above and fails on one that no bundled plugin provides or that loads from elsewhere. A
new element in a pipeline goes into the check's list and its plugin into the copy's, or the build
fails.

### The proof

The `clean-host-package-check` action, in a job on `ubuntu-26.04` / `ubuntu-26.04-arm` after the
lane, installs the `.deb` with apt, which resolves `Depends` as on a user's machine, runs `ldd` over
every installed ELF, and starts a command with `LD_BIND_NOW=1`; the tarball unpacked anywhere and
the AppImage get the same. `linux/scripts/tests/test-linux-closure-install.sh` covers the CMake
function itself.

## Consumer bash libraries (`linux/scripts/lib/`)

Reusable libraries consumer repos source directly from the submodule. The full set, one section
each, is [`shared-script-libraries.md`](shared-script-libraries.md); among them:

- `agentic-loop.sh` — planner/executor loop core (see `docs/windows-agentic-loop.md` for the
  config contract; the bash side is its parity twin and reads the same
  `shared/agentic-loop/prompts/`).
- `app-runner.sh` — generic application launcher: `--exe-name/--build-dir/
  --build-type` arg parsing, executable discovery (candidate ladder +
  bounded find fallback), `LD_LIBRARY_PATH` export, and caller hooks
  (`app_runner_post_vulkan_hook`, `app_runner_env_hook`,
  `APP_RUNNER_ENABLE_SHADER_CLEAN`). Consumers keep only per-profile
  wrappers (defaults + hooks); see BeschleunigerBallett
  `scripts/linux/run-{debug,profile,release}.sh` for the pattern.
- `ctest-run.sh` — the test-phase twin of `cmake-build.sh`: runs ctest over an already-built tree
  (CI builds once and tests several: plain, ASan, TSan) with verbose, uploadable output.
- `docs-build.sh` — Sphinx docs build helper (not to be confused with the
  `02-toolchain/python/ci_build_docs.sh` CI helper).
- `rust-toolchain.sh` — Rust toolchain prerequisites that must not assume rustup
  (`ensure_wasm32_target`, `ensure_wasm_bindgen <Cargo.lock>`; see
  [`shared-script-libraries.md`](shared-script-libraries.md#rust-toolchainsh--the-wasm32-std-and-a-locked-wasm-bindgen)).

The last three were invisible until the 2026-08-08 orphan sweep: useful, and referenced by nothing,
no doc included. None of `lib/` ships in the images (no Dockerfile copies it): consumers source it
from their submodule, and in this repo `preflight.sh` and `flutter_checks.sh` source
`lib/code-quality.sh`.

### Cargo release metadata

`linux/scripts/02-toolchain/rust/cargo_release.sh` retains its whole-workspace
release build followed by the explicit `kataglyphis_cli` build. Set both
`CARGO_RELEASE_WORKSPACE_MESSAGES` and `CARGO_RELEASE_CLI_MESSAGES` to capture
their individual `--message-format=json-render-diagnostics` stdout. Both unset
or empty preserves ordinary console output and the original Cargo arguments.
The script declares `ANT_CARGO_RELEASE_JSON_API=1` on its second line; callers
that require these outputs must check that marker before invoking an older pin.

The two paths must identify different regular files or new files. Canonical
aliases and existing hardlinks to the same file refuse; directories and FIFOs
refuse before opening either output. Parent allocation and truncation precede
the normal shared Cargo wrapper, so failed wrapper setup cannot leave stale
metadata behind. Wrapper and Cargo failures retain their raw status, and a
failed workspace build cannot start the CLI phase.

Cargo calls remain at their original source-level phase boundaries. Wrapper
aliases, caller bindings and alias changes after the workspace call still
apply to the CLI; capture does not move both calls into an early parsed function.

Each file contains one unfiltered Cargo stdout stream; stderr and the driver's
own messages stay outside it. Cargo's compiler-message JSON stays in the stream.
Use the workspace stream for a root
native-library artifact and the later CLI stream for its final executable;
their build-script OUT_DIRs can differ. Do not concatenate the streams or weaken
the native-helper stager's single successful build requirement. Capturing logs
does not authenticate source, a build, linkage, runtime behavior or licences.
The caller still binds the final module/helper bytes and verifies finished
packages. Stub protocol fixtures do not establish an actual workspace release.

### Cargo native helper staging

`linux/scripts/06-packaging/stage-cargo-native-helper.py` selects one helper build script by exact Cargo package ID and requires one selected native artifact in the same successful JSON-lines build. Supply `--messages`, `--package-id`, `--module`, `--name-env`, `--path-env`, `--target` and an existing canonical `--destination`. The two environment keys name the helper basename and full path; the latter must equal that build script's exact `out_dir` plus basename. `cargo pkgid --locked -p PACKAGE` supplies the package ID without copying a version.

Capture the actual `cargo build --message-format=json-render-diagnostics` stdout; a failed, incomplete, repeated or test-only build cannot identify a packaged module. The selected helper must be a regular executable, and both native headers must match the requested Linux target. The script copies and hashes the exact helper, publishes without replacing an existing file, and prints its basename. It does not scan old Cargo directories. A copied script carries `ort_census_probe.py`, which owns its ELF identity and streaming hash helpers.

The JSON belongs to the caller: this is no authenticated build or linkage attestation, complete ELF validation, runtime test or finished-package proof. Packaging must place the helper beside the actual loaded module, preserve its loader/runtime closure and verify the final files. The shared source suite uses synthetic ELF headers for selection and copy controls; an actual Cargo build and target execution are separate evidence.
