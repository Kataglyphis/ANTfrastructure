<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# riscv64 cross lanes: build on amd64, test under QEMU

**Owner decision 2026-10-01 (CON48).** A consumer's riscv64 lane cross-compiles on the
amd64 GitHub runner and runs only the tests under QEMU user-mode. It is the Linux
counterpart of the Windows arm64 hybrid: build fast natively, exercise the target arch
where it matters. A fully emulated riscv64 build was rejected: QEMU riscv64 measured
20-30x slower than native amd64 (cargo installs 87 s / 113 s on amd64 against 1813 s /
3500 s on riscv64, [`consumer-image-contract.md`](consumer-image-contract.md)), which
puts the C++ repos past GitHub's 6 h job limit.

Consumers: OxidANT (the pilot), AccelerANTgine, BeschleunigerBallett. OmniAccelerANT has
no lane yet. The image ships the Flutter it needs.

## The pieces

| piece | where it runs | what it does |
| --- | --- | --- |
| `.github/actions/setup-riscv64-cross` | runner host | registers QEMU's riscv64 binfmt handler with the `F` flag, builds the sysroot (`sysroot-mode`), outputs `docker-args` |
| `linux/scripts/02-toolchain/riscv64-sysroot.sh` | runner host or dev box | writes an allowlist of the family image's riscv64 child into a directory, by `--mode export` or `--mode skopeo` |
| `linux/scripts/02-toolchain/oci-layers-extract.py` | runner host or dev box | the skopeo mode's extractor: applies the layer blobs in order, whiteouts included, and keeps only the allowlist |
| `linux/scripts/02-toolchain/riscv64-cross-smoke.sh` | inside the amd64 image | cross-builds C, C++, a GStreamer link and Rust against the sysroot and runs each under QEMU |
| `.github/workflows/riscv64-sysroot-probe.yml` | GitHub, on dispatch | builds the sysroot both ways on fresh runners, times them, diffs the trees, runs the smoke on each |
| `linux/scripts/lib/riscv64-cross.sh` | inside the amd64 image | `riscv64_cross_env`: compiler wrappers, Cargo, cc-rs, pkg-config, CMake and QEMU settings; fails when riscv64 ELF cannot run |
| `cmake/toolchains/riscv64-linux-gnu.cmake` | CMake | the cross toolchain; `$RISCV64_CMAKE_TOOLCHAIN_FILE` names it |
| `.github/workflows/container-ci-riscv64.yml` | GitHub | the reusable lane: host prep, the action, the compiler cache, one container step |

A consumer lane is one `uses:` onto the reusable workflow and one script that sources the
library:

```bash
antfrastructure_source linux/scripts/lib/riscv64-cross.sh
riscv64_cross_env
cargo test --workspace --locked --target riscv64gc-unknown-linux-gnu   # or:
cmake --preset <one inheriting kataglyphis-linux-riscv64-cross> && cmake --build ... && ctest
```

A **Python** consumer skips the sysroot and the script: `python-ci-linux.yml`'s
`arches: riscv64` row runs the riscv64 image under QEMU on an amd64 runner, tests
only unless `package-emulated: true` adds the arch-specific wheel
(`docs/python-ci.md` § riscv64).

Nothing names `qemu`: binfmt runs riscv64 binaries directly, so `cargo test`, `ctest`, a
test that spawns another riscv64 binary (`assert_cmd`) and CMake's `try_run` all work
unchanged. The toolchain's `CMAKE_CROSSCOMPILING_EMULATOR` is `/usr/bin/env` for that
reason: it only tells CMake it may execute target binaries.

Locally (rootless nerdctl), binfmt is already registered in containerd's namespace by
`setup-rootless-binfmt.sh`; build the sysroot once and mount it read-only:

```bash
bash linux/scripts/02-toolchain/riscv64-sysroot.sh --dest ~/rv/sysroot --engine nerdctl
nerdctl run --rm -v ~/rv/sysroot:/opt/riscv64-sysroot:ro -e RISCV64_SYSROOT=/opt/riscv64-sysroot \
  -v "$PWD:/workspace" -w /workspace ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest \
  bash -lc '<the lane script>'
```

## The building blocks, measured (2026-10-01)

On `:latest` index `1a913b84` (amd64 `502a5e9d`, riscv64 `d5e4db6b`).

The compiler is the image's own clang, as on x64. `riscv64_cross_llvm_dir` takes
`/usr/local/llvm-target` when its `llc` lists `riscv64`. An image without that backend falls
back to the newest `/usr/lib/llvm-*` that has it, Ubuntu's clang 22.1.2. That one refuses valid
code: beside a header module it reports `std::__detail::__common_cmp_cat` with `different
definitions in different modules` when a file orders a `std::pair`.
The same files compile with the image's clang 23, so a riscv64 lane that shows this error runs the
fallback. The lane's log names the clang that it took.

**The amd64 image's cross GCC cannot be used as it ships** (CON22: no binutils, no
sysroot). `riscv64-linux-gnu-gcc` 16.2.0 is there and its default `-march` is the
baseline, but `/opt/gcc-16.2.0/bin/riscv64-linux-gnu-{as,ld,ar}` link to
`/usr/bin/riscv64-linux-gnu-*`, which do not exist, so GCC falls back to the host `as`:
`Fatal error: invalid -march= option`. Its libc headers are expected at
`/usr/riscv64-linux-gnu/include`, also absent: `fatal error: features.h`. The clang route
needs neither.

**Sysroot: the riscv64 child of the same index.** The libraries a test binary links and
loads are the target image's own: glibc, GCC 16.2.0's libstdc++ (`/opt/gcc-16.2.0/lib`),
GStreamer, ONNX Runtime, OpenCV, the Vulkan SDK prefix, Mesa, GTK 4 (CON129). `riscv64-sysroot.sh` takes
the index digest the local tag was pulled from (`RepoDigests`), looks up its
`linux/riscv64` manifest, and exports an allowlist (`RISCV64_SYSROOT_PATHS`): 4.9 GB, 90 s
locally. A path missing from the image fails the export: the contract moved. 149
absolute symlinks (`/etc/alternatives`, `.so` dev links) are made relative, or they would
resolve against the build container's root. `etc/ld.so.cache` comes along, so the riscv64
loader finds every prefix of the image under QEMU.

**Rust:** `riscv64gc-unknown-linux-gnu` is installed for 1.98.1. The linker is the clang
wrapper; `CARGO_TARGET_RISCV64GC_UNKNOWN_LINUX_GNU_RUSTFLAGS` carries the image's
`+v,+zvl128b`, which rustc 1.98 still reports as unstable features (a warning per crate).

**pkg-config:** `riscv64_cross_env` removes the image's amd64 `PKG_CONFIG_PATH` and any inherited
Rust target path before exporting both direct and Rust target `PKG_CONFIG_LIBDIR` and
`PKG_CONFIG_SYSROOT_DIR` values. `PKG_CONFIG_PATH` takes precedence over `PKG_CONFIG_LIBDIR`;
leaving the native path in place makes GStreamer's `.pc` files emit
`/opt/riscv64-sysroot/opt/gstreamer/lib/x86_64-linux-gnu`, where the riscv64 libraries do not
exist. The GStreamer cross smoke now uses these exports without overriding them, and fails if an
x86_64 link path returns. The local cross-env fixture plants native values and proves they are
removed; it does not replace a full image/sysroot link test.

**QEMU: 10.2.3, `rva23u64`.** The action registers `tonistiigi/binfmt:qemu-v10.2.3-68`,
pinned by digest; its `qemu-riscv64` is byte-identical (`3ddd4d6e…`) to the one this dev
host's rootless binfmt uses, so a local run is the CI run. The image's glibc needs RVV 1.0
([`riscv64-rva23-baseline.md`](riscv64-rva23-baseline.md)), and the CPU model decides
whether it runs at all:

| `-cpu` | the image's riscv64 `coreutils`, `gst-inspect-1.0` (289 plugins) |
| --- | --- |
| default, `max`, `rva23u64` | run |
| `rv64`, `rva22u64` | `Illegal instruction`, rc 132 |

Ubuntu 26.04's `qemu-user` 10.2.1 runs them too. `riscv64_cross_env` sets
`QEMU_CPU=rva23u64`: the profile the image is built for, not whatever `max` grows into.

## The sysroot from the registry (skopeo)

**Why.** A cross job pulls the amd64 `:latest` in `prepare-linux-ci-host` and then, for
`--mode export`, the whole riscv64 child as well (8.51 GB compressed, 72 layers), only to
pipe `docker export` through `tar` for the 5 GB the allowlist keeps. In OxidANT job
115174508048 that second pull plus the export took 457 s; in OrchestrANT job 115220586540,
590 s (a 315 s pull, a 275 s export).

**What `--mode skopeo` does instead.**

1. `skopeo copy docker://<repo>@<riscv64 digest> dir:<layout>` fetches the child's
   manifest and layer blobs, nothing else. The digest is the same `linux/riscv64` entry
   of the index the amd64 image was pulled from (`RepoDigests`), so the pairing stays
   exact; skopeo verifies every blob against it. `skopeo` is on the `ubuntu-26.04` runner
   image, so nothing is downloaded to get it.
2. `oci-layers-extract.py` decompresses the layers in parallel, one process per layer,
   largest first, each into its own staging tree, and keeps only the allowlisted members.
3. It then applies the staged layers in manifest order, as the OCI layer rules say:
   - a `.wh.<name>` whiteout deletes `<name>` from the lower layers, and so does a whiteout
     of an ancestor of an allowlisted path;
   - a `.wh..wh..opq` marker empties its directory of lower content;
   - a directory merges, anything else replaces what was there.

   Each staged tree is moved in by `rename`, so applying costs almost nothing.

**It writes what a non-root GNU tar writes from `docker export`.** Measured on the riscv64
base layer (802 MB): the same 8428 entries, modes, sizes, link targets, file mtimes, link
counts and bytes. The rules that make it so:

- File and directory modes get the umask and lose setuid, setgid and sticky, as tar does
  for an ordinary user.
- A hard link inside the allowlist stays a hard link. One whose target lies outside the
  allowlist gets the target's bytes as its own file; tar's export would fail on it.
- A path missing from the final tree fails the extract, as tar's `Not found in archive` does.
- A device node fails, as it does for an unprivileged tar.

**What it refuses**, all with a test in `test-oci-layers-extract.sh`:

- a `..` member;
- a member under a symlink of its own layer;
- a write through a lower layer's symlink. An upper layer's directory replaces that link,
  so an absolute link such as `/usr/lib/...` never routes files onto the runner.

**skopeo copies 24 blobs at once** (`--image-parallel-copies`, passed only when `skopeo copy
--help` lists it). At its default of six, the 2.36 GB layer waited 34 s behind small ones,
and the copy took 99 s instead of 39 s.

**The default is `skopeo`, and the old path stays one input away.**

- `sysroot-mode: export` on `setup-riscv64-cross` or `container-ci-riscv64.yml` brings back
  the pull and the export, unchanged.
- `riscv64-sysroot.sh` itself defaults to `export`, because a dev box may have no skopeo.

`python-ci-linux.yml` passes `export` on purpose. Its riscv64 row runs the riscv64 image
under QEMU afterwards, so export's pull is reused there, while skopeo would fetch the
child's bytes a second time.

**The probe.** `riscv64-sysroot-probe.yml` (dispatch only) builds the sysroot once per
mode, each on a fresh runner, and records how long the action took. It then diffs the two
trees with `linux/scripts/tests/tree-manifest.py` and cross-runs
`riscv64-cross-smoke.sh` against each. Measured on 2026-10-13 against `:latest` index
`b52f8c34` (riscv64 `7689579f`), binfmt registration included:

| run | export | skopeo | trees | smoke (C, C++, GStreamer 1.29.2, Rust) |
| --- | --- | --- | --- | --- |
| 38426729036 | 415 s (pull 250 s, export 154 s) | 155 s (copy 99 s at six blobs, extract 41 s) | identical, 32791 entries | passes on both |
| 38455969715 | 357 s (pull 215 s, export 131 s) | 78 s (copy 39 s at 24 blobs, extract 32 s) | identical, 32791 entries | passes on both |

"Identical" covers path, type, mode, size, link count, file mtime, link target and content.

The consumer lanes' `Set up riscv64 cross testing` step, before the switch (median of each
repo's last six runs) and in the first dispatch after it (2026-10-13, the three lanes at
once, all tests green):

| repo | before | after | run | job wall after |
| --- | --- | --- | --- | --- |
| OxidANT | 366 s | 110 s (copy 71 s, extract 31 s) | 38458259151 | 13.5 min |
| AccelerANTgine | 354 s | 96 s (copy 56 s, extract 31 s) | 38458264112 | 15.9 min |
| BeschleunigerBallett | 373 s | 111 s (copy 72 s, extract 32 s) | 38458268864 | 24.6 min |

The copy ran slower than in the probe because three jobs fetched the same blobs at once.

## Traps, each found by a failing run

- **The image's arch-neutral paths are what make QEMU work.** `QEMU_LD_PREFIX` makes every
  absolute `open()` look in the sysroot first. The amd64 image's `LD_LIBRARY_PATH`,
  `GST_PLUGIN_PATH` and `ORT_DYLIB_PATH` name `/opt/gstreamer/lib/multiarch`,
  `/usr/local/lib/onnxruntime-cpu` and the like, so a riscv64 process reading them lands on
  riscv64 files. Two variables were arch-specific until the `:latest` of 2026-10-03: the
  entrypoint sourcing LunarG's `setup-env.sh` pinned them, not the image ENV (CON48,
  [why](linux-cross-failures.md#vulkan-env-names-an-arch-specific-sdk-dir)). It now leaves them on
  `/opt/vulkan/active`, so `riscv64_cross_env` no longer overrides them. An older image
  fails like this:
  - `VK_ADD_LAYER_PATH` names `/opt/vulkan/1.4.357.0/x86_64/...`. A riscv64 loader then
    fails `libVkLayer_khronos_validation.so`, instance creation fails, and wgpu falls back
    to GL: `headless adapter 'llvmpipe' is the OpenGL backend` — Vulkan looked absent.
  - `VULKAN_SDK` (from the same `setup-env.sh`) names the x86_64 prefix:
    `Could NOT find Vulkan (missing: Vulkan_LIBRARY Vulkan_INCLUDE_DIR)`.
    `/opt/vulkan/active` re-roots to riscv64 in CMake and stays x86_64 for `glslc`.
- **A host-triplet path falls through to amd64.** The entrypoint's `gstreamer-env.sh` puts
  `/opt/gstreamer/lib/x86_64-linux-gnu` ahead of `lib/multiarch` in `GST_PLUGIN_PATH`,
  `GI_TYPELIB_PATH` and `LD_LIBRARY_PATH`. The sysroot has no such directory, so QEMU opened the
  host's, and every riscv64 test process warned `Failed to load plugin` about 300 times (OxidANT
  run 40837860172: 1224 warnings, all green). `riscv64_cross_env` drops `/opt/*/lib/<triplet>`
  entries of other arches; `lib/multiarch` reaches the riscv64 files.
- **`execve` is not remapped.** A riscv64 process that starts `/opt/.../tool` gets the
  amd64 tool, natively. That is right for helper tools, wrong for GStreamer's plugin
  scanner, so `GST_REGISTRY_FORK=no`.
- **clang does not look in a cross GCC's `lib/`** for `libstdc++`: `unable to find library
  -lstdc++`. The wrappers add `-L<sysroot>/opt/gcc-16.2.0/lib`.
- `Cannot find source file: .../bits/std.cc` at CMake's first compiler check: the image linked
  `libstdc++.modules.json` into GCC's libsubdir. CMake counts the map's paths from there. The
  sysroot step now rewrites them (`rebase_module_maps`), and so does `swap-native-gcc.sh` in the image.
- **Link flags on a compile line warn** (`argument unused during compilation`), which a
  `-Werror` build turns into a failure; the wrappers wrap them in
  `--start-no-unused-arguments`.
- **CMake must not pick the image's tools.** The image's `clang-scan-deps` has no riscv64
  backend (C++ modules), and `riscv64-linux-gnu-ar` on `PATH` dangles; the toolchain file
  names the distro LLVM's `clang-scan-deps` and `llvm-*`.
- **`clang-scan-deps` never runs the wrapper.** It reads the command line alone and misses the wrapper's `-march`.
  A header module then fails with `was compiled with the target feature '-supm'`. The toolchain file sets the flags too.
- **The reusable workflow's cache input is `cache-lane`, not `cache-key`.** A consumer's
  literal value under a key named `cache-key` (`riscv64-clang`, say) is a `generic-api-key`
  finding for gitleaks (entropy 3.5), so every caller's secret scan would go red.
- **Corrosion needs `Rust_CARGO_TARGET=riscv64gc-unknown-linux-gnu`**, like the Windows
  arm64 lane's `-Corrosion` switch.
- **Not on a 16 KiB-page host.** QEMU user mode on a kernel with 16 KiB pages (a Raspberry
  Pi 5's: `uname -r` ends in `16k`) cannot map a library's 4 KiB-aligned segments. OxidANT's
  lane failed there on `liborc-0.4.so.0` (2026-10-13): every GStreamer plugin that links ORC
  (`videoconvertscale` among them) failed to load, and the capture tests timed out waiting for a
  frame. Everything else ran. Trust such tests only from a 4 KiB-page host, such as a CI runner.

## What the lanes do not run, and why

- **GPU suites.** No GPU under QEMU. lavapipe does run: OxidANT's whole workspace with
  `KATAGLYPHIS_REQUIRE_GPU=1` passed on riscv64 lavapipe in 16 min 55 s on this 32-core
  host, against 2 min 52 s without it, which on a 4-vCPU runner would eat most of the
  budget. The per-push lanes skip GPU suites and keep a knob to run them. BeschleunigerBallett
  runs its GPU suites on lavapipe once a week instead, in eleven shards of up to 6 h each
  (since 2026-10-06; that repo's AGENTS.md lists the shards). A path-traced frame there costs 98-189 s,
  so its four longest path-tracing tests run a lighter history on riscv64 only
  (`KATAGLYPHIS_PT_GOLDEN_VARIANT=light`, since 2026-10-12).
- **Sanitizers and coverage.** The cross clang (22) has no riscv64 compiler-rt; the
  image's riscv64 runtimes belong to LLVM 23 and pair only with its instrumentation. The
  amd64 and arm64 lanes keep both.
- **Benchmarks and perf suites.** Timing under emulation measures QEMU.

## Status

| repo | lane | runs | excluded |
| --- | --- | --- | --- |
| OxidANT | `linux-riscv64.yml` | `cargo test --workspace`: 358 tests (local 2 min 52 s) | GPU rendering (skips without an adapter; `RISCV64_GPU_TESTS=1`) |
| AccelerANTgine | `linux-riscv64.yml` | Debug ctest (commit, compile, FuzzTest unit mode) + `fuzzTestSuite` | sanitizers, coverage, TSan build, perf |
| BeschleunigerBallett | `linux-riscv64.yml` | Debug ctest (commit, compile, FuzzTest unit mode) + `fuzzTestSuite` on every push; `GoldenRender` and `Integration` (GPU, lavapipe) weekly in eleven shards, four path-traced tests in their light variant | sanitizers, coverage |
| OrchestrANT | `linux-riscv64.yml` | pytest + the arch-specific Cython wheel through `python-ci-linux.yml`'s `arches: riscv64` row with `package-emulated` (the riscv64 image under QEMU, `test` extra): 139 min tests-only on 2026-10-02, the 300-minute budget since 2026-10-03 | static analysis, docs, the `3.15t` leg, the amd64-arm64 app packages |
| OmniAccelerANT | none | — | the lane is not written yet; Flutter is in the riscv64 image |

**Not covered.** A riscv64 *product* build (packages, AppImage) — these lanes test, they do
not ship. The sysroot follows the pulled tag, so a lane is only as fresh as `:latest`.
