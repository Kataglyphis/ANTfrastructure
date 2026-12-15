<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# What `:latest` promises its consumers

This page is the **contract** side of the runtime image: the properties another
repository's CI lane may build on, written down so they are a promise rather
than an accident of the last build. Everything here is asserted per arch by
`check_consumer_contract` in `linux/scripts/06-packaging/runtime-consumer-contract.sh`,
loaded by `smoke-runtime-image.sh`, against the shipped bytes as the image's user.

It exists because on 2026-09-04 four properties a consuming lane depended on were
all broken at once in `:latest-cross`, every runtime gate stayed green, and the
lane in the other repo is where they were found. A property nobody wrote down is
a property nothing can keep.

## The contract

Run as the image's own user (`kataglyphis`, uid 1001), with no privileged flags
and no extra `-e`:

| # | Promise | Consumer symptom when it breaks |
|---|---|---|
| 1 | `CCACHE_DIR` and `SCCACHE_DIR` point **outside** `/workspace` and are writable | the cache is written into the consumer's bind-mounted checkout, pollutes their working tree, can be swept into CI artifacts, and on a non-ext4 host mount `flatpak-builder` aborts: *"Can't initialize ccache use: Failed to set permissions of /workspace/.ccache/disabled/ccache.conf: Operation not permitted"* |
| 2 | `$RUSTUP_HOME/tmp` and `$CARGO_HOME` are writable | *"could not create temp file …: Permission denied (os error 13)"* — Corrosion, cargokit and `flutter_rust_bridge_codegen` cannot run. Not workaroundable by redirecting the variable: the toolchains live in that tree, and `rustup toolchain install` (fRB asks for the `nightly` channel, the image pins a dated nightly) writes there too |
| 3 | `ANDROID_HOME` and `ANDROID_SDK_ROOT` are set, `$ANDROID_HOME/platform-tools` exists, and the SDK's `cmdline-tools/latest/bin` + `platform-tools` are on `PATH` (`:latest-android`, amd64; `:latest` has none since the add-on split, [why](#per-arch-exemptions)) | `flutter build apk` stops with *"[!] No Android SDK found"*. Under CodeQL's `database create --command=…` the exit 1 aborts before the database is finalised, so the lane reports *"bundle source directory not found: build/app/outputs/flutter-apk"* — three steps from the cause |
| 4 | `java` is on `PATH` and `JAVA_HOME` names a JDK with `bin/javac` | Gradle stops the Android lane with *"JAVA_HOME is not set and no 'java' command could be found in your PATH"*, and `flutter doctor` reports *"No Java Development Kit (JDK) found"* |
| 5 | `appimagetool` is READABLE by the image user, not merely executable | it is an AppImage and reads `/proc/self/exe` for its own squashfs offset, so mode 711 gives *"Cannot open /proc/self/exe: Permission denied"* and produces no `.AppImage` |
| 6 | Every path under `/opt/flutter` is owned by uid 1001, `packages/flutter_tools/.dart_tool` included | `flutter pub get` fails with *"Cannot open file … package_config.json (OS Error: Permission denied, errno = 13)"* |
| 7 | `CHROME_EXECUTABLE` names Chrome for Testing, which renders a page headless as uid 1001, and `chromedriver` of the same version is on `PATH` (amd64, arm64; [why](#browser-tests-run-in-chrome-for-testing)) | `flutter doctor` reports *"Cannot find Chrome executable at google-chrome"*, and `flutter test --platform chrome` has no browser |
| 8 | On `:latest-android` (amd64), `$ANDROID_HOME` holds the pinned emulator and one x86_64 system image with ARM translation, and `android-avd.sh` is on `PATH` ([why](#the-android-emulator-runs-on-amd64-with-kvm)) | an Android lane has no device: `adb` reports *"no devices/emulators found"* |
| 9 | `pkg-config gtk4` is >= 4.10 and resolves every `Requires`, and `ldd -r` resolves every library and symbol of the `libgtk-4.so.1` it names (`gtk4-dev`, [why](#gtk-4-for-gtk4-rs)) | OxidANT's GTK GUI stops in a gtk4-rs build script: *"The system library `graphene-gobject-1.0` required by crate `graphene-sys` was not found"*; on riscv64 it builds and dies at start: *"symbol lookup error: /usr/lib/riscv64-linux-gnu/libgtk-4.so.1: undefined symbol: g_get_monotonic_time_ns"* |

Row 6 is the one a consumer cannot repair at runtime. The directory sits in a
read-only overlay layer, so a non-owner can neither empty nor rename it — both
were attempted and refused — and the only workaround is mounting a tmpfs with
`mode=1777` over it. Rows 1–5 are merely expensive to work around, and the point
of writing them down is that nobody should have to.

`/workspace` is the WORKDIR and the consumer's checkout. Nothing the image
generates by itself may land there; that is what makes row 1 a location
assertion and not only a permission one.

The compiler-cache defaults the shared library already declares
(`linux/scripts/01-core/compiler-cache.sh`) are `/var/cache/ccache` and
`/var/cache/sccache`, and the image ships both as `drwxrwxrwt`. An image ENV
that contradicts our own library is the failure shape row 1 guards.

**Neither cache directory is a `VOLUME`.** The image declares exactly one,
`/workspace` (`VOLUME ["${WORKDIR}"]` in `Dockerfile.torch`, confirmed in
`Config.Volumes` of all three shipped children), so a container's compiler cache lives in its writable layer
and dies with it. A lane that wants the cache to survive has to mount something
there itself — and that is the reason row 1 is a LOCATION assertion: a cache
pointed back into the bind-mounted checkout would persist, by polluting the
consumer's working tree.


### The Android lane needs a JDK

`02-toolchain/android-sdk.sh` installs the full `openjdk-21-jdk` in the stage
that BUILDS the SDK, but `Dockerfile.package` copied only `/opt/android-sdk` until the add-on split —
apt had put the JDK in `/usr/lib/jvm`, which is not part of that COPY. The
runtime image therefore carried a complete Android SDK and no Java at all, and
the failure surfaces in Gradle rather than in Flutter, one layer below where a
reader looks.

The runtime image installs `JDK_PACKAGE` (`01-core/versions.env`,
`openjdk-21-jdk-headless`, ~286 MB with its JRE) by name rather than through
`append_available_packages`, which SKIPS what apt does not have: a silently
skipped JDK would ship the same broken image the gate exists to catch. Headless
is deliberate — a container build needs `javac`, not AWT.

`JAVA_HOME` cannot be written literally, because Ubuntu's path carries both the
version and the architecture (`java-21-openjdk-riscv64`). `anchor_java_home`
resolves it once from the installed `javac` and parks the symlink
`/usr/lib/jvm/default-java`, which the image ENV names. A JDK bump then needs no
Dockerfile edit, and a JDK that installed no compiler fails the stage instead of
shipping a JRE that Gradle cannot use.


### Executable is not usable

`ensure_appimagetool` (`02-toolchain/packaging-deps.sh`) downloads into a
`mktemp` file, which is `0600`, and made it executable with `chmod +x` — which
adds the x bits and leaves r for the owner only, i.e. `0711`. `mv` carries that
mode to `/usr/local/bin/appimagetool`, so the tool was executable by everyone
and readable by root alone.

That is fatal for this particular tool and invisible for most others:
appimagetool is itself an AppImage, so it opens `/proc/self/exe` to find where
its squashfs payload starts. As uid 1001 that open is refused and the run dies
with `Failed to get fs offset for /proc/self/exe`, having produced nothing.

The install site now sets `0755` explicitly rather than relying on `+x` over
whatever mode the download landed with, and the contract gate asserts
readability rather than presence — `command -v` finding it says nothing about
whether the image's own user can run it.

## How the gate proves it

One `nerdctl run`, not one per assertion. `_consumer_contract_probe` emits facts
only — `WHO`, `ENV`, `WRITE`, `DIR`, `FACT` lines and a `CCPROBE_DONE` sentinel —
and `_consumer_contract_verdicts` reaches every verdict on the host, so each
failure path is provable from a *recorded* probe capture rather than from a
doctored 30 GB image. `linux/scripts/tests/test-runtime-image-gates.sh` drives it
with the capture measured in the broken 2026-09-04 image and with the fixed one.

Three details are load-bearing:

- **Writability is a real create + delete** of a file in the directory, not
  `[ -w ]`. `access(2)` answers yes for uid 0 and says nothing about a read-only layer.
- **The probe must have run as the image's own `Config.User`.** As root every
  directory answers writable, so a probe that reports any other identity fails
  the gate outright instead of reporting every row green.
- **No row may report nothing.** A missing fact is `NOFACT` and fails, an empty
  row table fails as *asserted NOTHING*, and a verdict verb no arm handles fails.
  A gate arm that can only ever skip is how all four defects shipped.

Each red row quotes the symptom from the *consuming* repository's log, not our
path, because that is the sentence someone will paste into a search.

## Per-arch exemptions

`_consumer_contract_exempt` is a `<arch>:<row>` table, same contract as
`_parity_exempt`: listed means reviewed, and an arm that **stops** applying fails
so the table cannot rot in place. Each arm is re-checked by **its own** probe
fact, named by `_consumer_exempt_fact`; `yes` is `STALE` and names the arm for
deletion, a missing fact is `NOFACT` and never a grant.

Fourteen arms. The first two were measured on the image shipped 2026-09-05 rather
than argued from the build graph, the next three on the CON50 proof images of 2026-10-01:

| arm | rot fact | what the image reports |
|---|---|---|
| `dart-tool` | `flutter-sdk` | `packages/flutter_tools/.dart_tool` must exist and be writable. The riscv64 flutter stage creates it, owned by the runtime uid, so riscv64 is checked, not exempt |
| `appimagetool` | `appimagetool-readable` | no `appimagetool` on `PATH` at all — `packaging-deps.sh`'s asset table covers x86_64/aarch64/armhf/i686 and refuses the rest |
| `flatpak-runtimes` | `flutter-sdk` | no refs: Flathub builds the freedesktop runtimes for x86_64 and aarch64 only, and the installer skips every other arch |
| `appimage-runtime` | `flutter-sdk` | no runtime: it is carved out of `appimagetool`, which riscv64 does not have |
| `riscv64:chrome` | `chrome` | `CHROME_EXECUTABLE` is empty: Chrome for Testing publishes `linux64` and `linux-arm64` only |
| `arm64:android-emulator` | `android-emulator` | no `$ANDROID_HOME/emulator`: Google publishes the Linux emulator for x86_64 hosts only |
| `riscv64:android-emulator` | `android-emulator` | as on arm64 |
| `riscv64:cargo-qa-tools` | `cargo-qa-tools` | none of the three tools: none publishes a riscv64 binary, and the riscv64 lanes cross-build on amd64 ([below](#the-cargo-qa-tools)) |
| `riscv64:playwright` | `playwright-present` | no `playwright` module: Playwright publishes no riscv64 wheel or browser |
| `arm64:mingw`, `riscv64:mingw` | `mingw-present` | no `x86_64-w64-mingw32-gcc`: the owner took mingw for amd64 only (CON239) |
| `arm64:flet-build`, `riscv64:flet-build` | `flet-build-present` | no `flet-build`: Flet's Android build needs the amd64-only SDK ([below](#flet-builds-android-apks-offline)) |
| `riscv64:esp32` | `esp32-present` | no `$ESP32_ENV`: esp-rs publishes Xtensa toolchains for x86_64 and aarch64 Linux only ([below](#the-esp32-s3-firmware-toolchains)) |

**Open gap (2026-09-25):** the `flatpak-runtimes` and `appimage-runtime` arms are re-checked by `flutter-sdk`,
another row's fact, because `_consumer_exempt_fact` maps every row but
`appimagetool` to it. A riscv64 image that gained Flatpak runtimes or an AppImage
runtime would still read `EXEMPT`, which is the rot the next paragraph describes.

`flutter-owner` was an arm too and is gone. The same probe measures
`find /opt/flutter ! -uid 1001` as **0** on riscv64, which is the row *passing*,
not a row to skip: the riscv64 SDK is handed to the runtime uid.
Exempting it also hid the defect the row exists for — a root-written SDK would
have read as a documented exception on that arch. Until 2026-09-05 the
`appimagetool` arm was re-checked with `FACT flutter-sdk`, i.e. by another row's
fact, so a riscv64 appimagetool could never have been noticed; that is what
`_consumer_exempt_fact` fixes.

The Android SDK is not exempt anywhere. The parity table asserts the
`android-sdk` prefix on every arch. The row is *skipped*, not exempted, only when the
image says it ships no SDK. Every `:latest` since the add-on split has no `/opt/android`
at all, which skips the row too. Two writers put the marker `/opt/android/.android-payload-off`
there:

- `android-sdk.sh`, when the android stage runs on a non-amd64 host. Upstream ships the
  NDK for `linux-x86_64` only, so there is nothing to install.
- `prune-host-payload.sh` writes the marker on amd64 only, when `HOST_PAYLOAD` is off. On arm64 and riscv64 it removes `/opt/android` instead (CON342). They are off by default since 2026-10-13
  ([why](artifact-copy-completeness.md#the-host-payload-stays-with-the-host-that-runs-it)).
  Until then `/opt/android-sdk/platform-tools` was in all three shipped arches, as
  measured on 2026-09-04, though only amd64 can run it.

A payload-off image leaves `ANDROID_HOME` and `ANDROID_SDK_ROOT` empty. The row fails one
that still sets either, because a consumer would find an empty SDK behind the variable.
A missing fact is still `NOFACT`.

### The Flatpak runtimes ship with the image

`flatpak list --runtime` in the shipped image returned **zero refs**. Every consumer
run therefore re-downloaded the whole runtime set — roughly 1.9 GB across seven refs,
the single largest download in their build.

Two of the seven (`Platform` and `Sdk`) were already installed here; the other five
were left to each consumer run. All seven are installed now:

| ref | pinned by |
| --- | --- |
| `org.freedesktop.Platform//<ver>` | `FLATPAK_RUNTIME_VERSION` |
| `org.freedesktop.Sdk//<ver>` | `FLATPAK_RUNTIME_VERSION` |
| `org.freedesktop.Platform.Locale//<ver>` | `FLATPAK_RUNTIME_VERSION` |
| `org.freedesktop.Sdk.Locale//<ver>` | `FLATPAK_RUNTIME_VERSION` |
| `org.freedesktop.Platform.GL.default//<ver>` | `FLATPAK_RUNTIME_VERSION` |
| `org.freedesktop.Platform.GL.default//<ver>-extra` | `FLATPAK_RUNTIME_VERSION` |
| `org.freedesktop.Platform.codecs-extra//<ver>-extra` | `FLATPAK_RUNTIME_VERSION` |

`GL.default` appears twice on purpose: the base branch and its `extra` sibling are
two separate refs, and a build that resolves one still fetches the other.

The runtime is **26.08** since 2026-10-07. freedesktop-sdk 25.08 changed two names,
both read from flathub's own listing and `Platform//26.08`'s metadata that day:
the extra branches are spelled `<ver>-extra` (24.08 said `24.08extra`), and the
`openh264` extension is gone. `Platform//26.08` declares `codecs-extra//<ver>-extra`
instead, which ships FFmpeg, x264 (with its GStreamer plugin), x265 and libde265 and
no openh264, so `FLATPAK_OPENH264_VERSION` went with it. A consumer flatpak that
loaded the runtime's openh264 must bring its own H.264 codec or use x264.
`flatpak install Platform//26.08` pulls `GL.default` (both branches), `Locale` and
`codecs-extra` as related refs; the seven-ref list names them so that a failure
says which one.

`INSTALL_FLATPAK_RUNTIMES` defaults to **true** since 2026-09-05. Flathub builds
these for `x86_64` and `aarch64` only, so on any other architecture the install is a
guaranteed 404 rather than a transient failure — the installer skips those arches
outright instead of retrying, and riscv64 images ship without Flatpak runtimes by
construction.

### The web lane toolchain

Measured in a consumer run, the Flutter **web** lane rebuilt its own tools on every
invocation: `flutter_rust_bridge_codegen build-web` shells out to `wasm-pack`, and
both were a from-source `cargo install` — 258 crates for `wasm-pack`, 174 for
`flutter_rust_bridge_codegen` — followed by a nightly `rustup` auto-install through
a path rustup itself calls deprecated.

The image now installs all three ahead of time:

| what | pin | why it must be here |
| --- | --- | --- |
| `nightly` toolchain + `rust-src` + `wasm32-unknown-unknown` | `RUST_NIGHTLY_TOOLCHAIN` (`nightly-YYYY-MM-DD`) | `flutter_rust_bridge_codegen build-web` runs wasm-pack with `RUSTUP_TOOLCHAIN=nightly` and `-Z build-std`. A **dated** toolchain is immutable, so `rustup toolchain install <pin>` is a genuine no-op on a warm image; the floating channel is UPDATED by that command, and the update renames files out of the read-only image layer (`Invalid cross-device link`). Consumers that still name the channel get it auto-installed at runtime into the writable `RUSTUP_HOME` — works, but pays the download per run; FRB's `--wasm-pack-rustup-toolchain` names the pin instead. |
| `wasm-pack` | `WASM_PACK_VERSION` | 258 crates per consumer run |
| `flutter_rust_bridge_codegen` | `FLUTTER_RUST_BRIDGE_VERSION` | 174 crates per consumer run |

Both crate versions live in `01-core/versions.env`. Where upstream publishes a
release binary for the arch, the image takes that instead of compiling: the same
two `cargo install`s cost 87 s / 113 s on amd64 but **768 s / ~1170 s on arm64**
and **1813 s / 3500 s on riscv64**, which is the shape of QEMU user-mode
emulation rather than a defect. `install_web_lane_prebuilt` downloads the
`x86_64-` or `aarch64-unknown-linux-musl` asset and verifies it against a
per-arch `*_SHA256` pin in `versions.env`, the way sccache and binaryen are
already fetched. Anything else — riscv64, which upstream publishes no asset for,
a missing pin, a failed or mismatching download, a tarball without the binary in
it — falls back to the from-source leg
([below](#building-the-web-lane-tools-from-source)), so a consumer still gets the
pinned `--locked` build rather than whatever the index resolves to that day, and
nothing unverified is ever installed. **The four hashes bump with the two
versions.**

That leaves one open question rather than an assumption: whether a riscv64 web
lane exists at all. The tools are installed uniformly because an arch-conditional
image is harder to reason about than a slower one, and because "we assumed nobody
uses it" is how the Android layer ended up built for the wrong ABI.

`install_web_lane_toolchain` is **non-fatal for availability** — a missing nightly
pin, an unpinned version and a failed `cargo install` each `WARN` and continue. The
trade is deliberate: a consumer that has to build its own tools is slow, a consumer
that cannot build the image at all is worse. What it does fail on — a bad knob, or
a binary that claims to be good and is not — is in the next section.

### Building the web-lane tools from source

riscv64 has no upstream binary, so its package stage used to compile both tools
under QEMU on every chain: 960 s + 1,665 s of a 3,384 s RUN (riscv64 layer file
times, 2026-09-22). That compile now has two replacements, and the old build stays
one switch away, verbatim. Owner decision 2026-09-23: both options, cross the default.

| Path | Where it compiles | When |
| --- | --- | --- |
| cross | `Dockerfile.android`, stage `web-lane-tools`: `cargo install --target <triple>` under the hub's own `setup_linux_cross_env`, before `final` swaps the amd64-hosted cross GCC out | the target is in `WEB_LANE_TOOLS_CROSS_ARCHES` and is not the build platform's own arch |
| native | the package stage, with rv64gc Rust: `cargo install --locked <tool> --version <pin> --root <scratch>` under QEMU on the amd64 host, natively on a riscv64 or arm64 build host | `WEB_LANE_TOOLS_SOURCE=native`, or when `auto` finds no usable cross artifact |
| cache | the package stage's cachemount `web-lane-tools-bin-<arch>` | a native build whose exact key was built before |
| legacy | the package stage, exactly as before 2026-09-23: `cargo install --locked <tool> --version <pin>` into `CARGO_HOME` | `WEB_LANE_TOOLS_SOURCE=legacy` only |

The cross producer compiles through `setup_sccache`, and its key carries that wrapper as `rustc_wrapper=sccache`. An exported `RUSTC_WRAPPER=""` does not reach it, because `setup_sccache` sets the variable. `USE_SCCACHE=0` is the switch: the producer marks its artifact `failed`. `WEB_LANE_TOOLS_SOURCE=auto` then builds natively with a warning, and `cross` fails the RUN.

**native is not the old build.** It compiles where the old build did, with the same
rv64gc Rust, but four things differ: it forces vendored static bzip2, xz and zstd
(the old build linked whatever pkg-config found in the stage); it installs a bare
binary copied out of a scratch `--root`, so `CARGO_HOME` has no `.crates.toml` /
`.crates2.json` entry for it; a binary that fails the gate stops the build (the old
build installed anything cargo produced); and it reads the cache first, so it may
not compile at all (`WEB_LANE_TOOLS_CACHE=refresh` or `off` forces a compile).
**legacy** is the old build, verbatim: cargo installs into `CARGO_HOME` itself (and
records it there), in the stage's own environment, with no gate, no cache, no
provenance line, and a failed `cargo install` only WARNs. It ignores
`WEB_LANE_TOOLS_CACHE` and never reads the cross artifact.

riscv64's web-lane tools have two build paths; keep both. By default android cross-builds
`wasm-pack` and `flutter_rust_bridge_codegen`, and the package stage installs them after a
fail-loud gate. `WEB_LANE_TOOLS_SOURCE=native` (plus `WEB_LANE_TOOLS_CACHE=refresh` for a fresh
compile) is the gated in-stage native build, and `legacy` is the old build verbatim. Never remove
either, never let `legacy` drift from the old command, and never soften the gate on a binary that
claims to be good.

amd64 and arm64 are untouched: they install upstream's sha-pinned musl binary
first and reach this code only if that download fails.

`cargo-expand` (`CARGO_EXPAND_VERSION`, `tool-pins.env`) and `cxxbridge` (crate `cxxbridge-cmd`,
`CXXBRIDGE_CMD_VERSION`) publish no binary for any arch. `install_rust_codegen_tools` builds both
through this path in `native` mode on every arch, so they get the same gate and cache; `legacy`
still means the old `cargo install`. On riscv64 that is a QEMU compile on the first chain, then a
cache hit.

**Picking a path.** Export `WEB_LANE_TOOLS_SOURCE` before `build-cross-chain.sh` or
the runtime helpers:

- `auto` (default) takes the cross artifact when its manifest says `status=ok`, it
  was built for this exact key, and it passes the gate. Anything else builds
  natively, with a `WARN` that ends `the cross fast path was not taken`.
- `cross` requires the artifact: absent, `failed` or another key is an ERROR. A
  `skipped` manifest is not, because the producer was never asked to build that
  arch; the package builds natively.
- `native` never reads the artifact. It still reads the cache, so add
  `WEB_LANE_TOOLS_CACHE=refresh` for a guaranteed fresh compile.
- `legacy` is the build the package stage ran before 2026-09-23, unchanged (above).
  Use it to rule the new paths out, or when a consumer needs cargo's install record.

`WEB_LANE_TOOLS_CACHE` is `on` (default), `refresh` (never read an entry, store the
new build) or `off` (neither). `RUNTIME_NO_CACHE=1` does not empty a cachemount;
`refresh` is its equivalent here. `WEB_LANE_TOOLS_CROSS_ARCHES` (default `riscv64`,
a comma list, or `none`) is the arches android cross-builds for. A build host whose
own arch is the target — the riscv64 X100, an arm64 Jetson on
`CROSS_BUILD_PLATFORM=linux/arm64` — always gets `skipped: native-build-platform`,
so `auto` builds natively there with nothing set.

All three are Dockerfile ARGs that `lib-orchestrator.sh` forwards only when they are
set, so leaving them unset moves no cache key. They are deliberately not in
`versions.env`: a line there re-keys the whole chain from base.

**The key.** Eight fields: schema, tool, version, target triple, rustc release,
RUSTFLAGS, the C environment and `--locked`. Who built it (`built_by=cross:amd64`,
`native:riscv64`) is recorded, never keyed. The cross key carries cross-env.sh's
RVV flags (`-C target-feature=+v,+zvl128b`; a test pins the copy); the native key
carries none, as the old build never set any. Both force vendored static bzip2,
xz and zstd, because under `PKG_CONFIG_ALLOW_CROSS` those `-sys` crates link the
build host's library
([failure-modes.md](linux-cross-failures.md#a-cross-built-rust-tool-links-the-build-hosts-libbz2)).
`legacy` has no key: it caches nothing.

**The gate** (`wlt_assert_binary`) reads the staged bytes before anything is
installed: ELF64, the arch's machine, lp64d on riscv64, glibc's own loader as
`PT_INTERP`, `NEEDED` only from libc's family, no `GLIBC_` version above the
image's glibc, and `--version` printing exactly `<tool> <pin>`. No readelf is a
refusal, not a skip. Artifact and cache entries must also match their recorded
sha256.

**Fatal or not.** Availability still only WARNs: a failed `cargo install`, a
producer that could not build (it records `status=failed` and android stays
green), an unusable artifact under `auto`, no `rustc -V` release under `auto` or
`native`. These fail the package stage: a bad knob value, checked before anything
else, so a typo stops amd64 and arm64 too; a binary that claims to be good and is
not — a `status=ok` artifact failing its sha or its gate, in `auto` and `cross`
alike, or a native build cargo reported as a success that fails the gate; an image
whose glibc `getconf` cannot report, or an `install` into `CARGO_HOME/bin` that
fails; and `cross` with no usable artifact, including no `rustc -V` release to key
an expected one by. A cache entry that fails its checks is deleted with a `WARN`
and rebuilt. `legacy` fails on nothing but a bad knob.

**Provenance.** Each cross, cache or native install appends `tool= version=
source=cross|cache|native sha256= key=` to `/usr/local/share/web-lane-tools/provenance`.
All three install a bare binary with no `.crates.toml`, which is what amd64 and arm64
already ship from upstream: a consumer's own `cargo install <tool>` then stops on
`binary already exists` unless it passes `--force`. `legacy` writes no provenance
line, and cargo records its install, as before.

**Not covered.** Behaviour beyond `--version`: no automated riscv64 `build-web`
consumer exists. A binary and manifest forged consistently by someone who can write
the build host's cachemounts, the same trust boundary as the cargo, uv and apt
mounts. The Jetson → riscv64 cross leg is untested; it records `failed` and falls
back. The cross build ran in a probe (about 73 s at 32 vCPU, 2026-09-22), never yet
in a chain.

### The AppImage runtime ships with the tool

Every AppImage begins with a small ELF **runtime** that `appimagetool` prepends to
the payload. When that runtime is not already on disk, `appimagetool` fetches it
from GitHub on each run — so a consumer's packaging step depends on GitHub being up
at build time, and fails offline.

The runtime is staged at image-build time instead, and it is **not downloaded**.
Upstream publishes it only under the moving `continuous` tag, which is the exact
mutable-asset trap that already broke `appimagetool` itself once (a `continuous`
re-upload changed the bytes under a pinned SHA256, and `download_verified_file`
reported a tamper-shaped "checksum mismatch" that was only upstream drift). Since
every AppImage *starts* with the runtime, and `appimagetool` is itself an AppImage
pinned to an immutable versioned tag with a recorded SHA256, the runtime is taken
out of the tool's own bytes, up to where its squashfs payload starts. It is
therefore pinned transitively and arch-correct by construction — no second
download, no second pin to keep in step.

The offset is found by reading the file for the squashfs superblock, never by
running the tool: QEMU user-mode cannot self-mount a foreign-arch AppImage, and
`appimagetool --appimage-offset` gave `Exec format error` on aarch64 (2026-09-06).

It is written to two places, as `runtime-<uname -m>`:

| path | why |
| --- | --- |
| `/etc/skel/.local/share/appimagekit/` | the runtime user is created later, and inherits `/etc/skel` |
| `${HOME}/.local/share/appimagekit/` | the build user that runs the packaging step now |

`ensure_appimagetool_runtime` is a no-op, not a failure, when `appimagetool` is
absent (riscv64 has no upstream build) or when no squashfs superblock is found in it:
a missing runtime costs a consumer one download, and is never worth failing a
toolchain stage over.

**Staged is not used: `appimagetool` 1.9 must be told** (measured 2026-10-18). The old
AppImageKit read `~/.local/share/appimagekit/`; 1.9.1 never does, and without `--runtime-file`
it downloads `continuous` on every build, staged copy or not. Under `--network none` the image's
own tool failed (`Failed to download runtime file`) with the runtime present in both places. So
every packager names it:

| packager | how |
| --- | --- |
| the Flutter AppImage (`app_packaging_package_linux_bundle_appimage`) and `python-app-package.sh` | `app_packaging_appimage_runtime_file` in `lib/app-packaging.sh`: `$HOME`'s copy, else `/etc/skel`'s, passed as `--runtime-file` |
| CPack's AppImage generator (`kataglyphis_cpack_common`) | `CPACK_APPIMAGE_RUNTIME_FILE`, set from the same two paths at configure time |

Proven offline the same day: OrchestrANT's AppImage through `python-app-package.sh` and
AccelerANTgine's through `cpack -G AppImage` both built under `--network none`, and the CPack one
failed again with the variable emptied. A consumer that calls `appimagetool` itself passes
`--runtime-file "$(app_packaging_appimage_runtime_file)"` when that prints a path.

### What changes with the next `:latest`

These are in source and not yet in a published image. Drop the workaround once your
lane runs on the next `:latest`.

| What | Before | After |
| --- | --- | --- |
| A window on arm64/riscv64 Vulkan (CON41) | the loader lists no `VK_KHR_{xcb,xlib,wayland}_surface`, so a windowed test aborts and only amd64 renders under `xvfb-run` | all three arches list them; the image smoke fails an arch that does not ([why](vulkan-foreign-arch-sdk.md#the-loader-carries-the-window-systems)) |
| clang-tidy on a compile database naming `/usr/bin/clang++` (CON39) | selects the distro GCC 16; BeschleunigerBallett passes `--extra-arg=--gcc-toolchain=${GCC_PREFIX}` | `/usr/bin` carries the cfg pair too, so it selects `${GCC_PREFIX}` ([`linux-cross-builds.md` § Clang cross wrappers](linux-cross-builds.md#clang-cross-wrappers)) |
| An atheris source build (CON38) | `Failed to find libFuzzer`: its `find_libfuzzer.sh` probes only `lib/linux/libclang_rt.fuzzer_no_main-<arch>.a` | the fuzzer, asan and ubsan archives are linked under that name as well; riscv64 still needs `LIBFUZZER_LIB`, since atheris' probe knows no riscv64 |
| lavapipe on arm64/riscv64 (CON44) | 4-lane subgroups: a draw that builds an acceleration structure SEGVs; BeschleunigerBallett exports `LP_NATIVE_VECTOR_WIDTH=256` itself | the image sets `LP_NATIVE_VECTOR_WIDTH=256` on every arch, and the smoke fails a lavapipe whose `subgroupSize` is not 8 ([why](linux-cross-failures.md#lavapipe-segfaults-building-an-acceleration-structure-on-arm64)) |
| A C host that loads GStreamer or libcamera first | `libunwind.so.8` from `libgstreamer-1.0`/`libcamera-base` turns a C++ exception through `std::call_once` into a SIGSEGV | both build without libunwind ([why](linux-cross-failures.md#an-exception-through-stdcall_once-segfaults-in-libunwind)) |
| `gst-inspect-1.0 -b` on amd64 (CON47) | lists `libgstvalidatessim.so` | lists nothing; the SSIM plugin still works under `gst-validate-1.0` ([why](linux-cross-failures.md#the-core-registry-blacklists-libgstvalidatessimso)) |
| A browser for `flutter test --platform chrome` (CON50) | none; `flutter doctor` reports *"Cannot find Chrome executable"* | Chrome for Testing and its chromedriver on amd64 and arm64, `CHROME_EXECUTABLE` set ([how](#browser-tests-run-in-chrome-for-testing)) |
| An Android device on amd64 (CON50) | none; Android tests ran on the x64 VM only | the emulator and an x86_64 system image with ARM translation, booted by `android-avd.sh` on `/dev/kvm` ([how](#the-android-emulator-runs-on-amd64-with-kvm)) |
| The Android SDK on arm64 and riscv64 (CON96) | `/opt/android-sdk`, `/opt/android` and the builder's x86_64 rustup ship in both, 3.41 GB of layers no arm64 or riscv64 host can run; `ANDROID_HOME` points at x86_64 tools | both trees empty, with `/opt/android/.android-payload-off`; `ANDROID_HOME`, `ANDROID_SDK_ROOT` and the six Android roots empty, nothing Android on `PATH`. Build Android from the amd64 image, as before. `HOST_PAYLOAD_ARCHES=amd64,arm64,riscv64` builds the old shape ([why](artifact-copy-completeness.md#the-host-payload-stays-with-the-host-that-runs-it)) |
| `VULKAN_SDK` and the variables `setup-env.sh` derives from it, after the entrypoint (CON48) | `/opt/vulkan/<version>/<arch>`; a riscv64 lane under QEMU in the amd64 image overrides `VULKAN_SDK` and `VK_ADD_LAYER_PATH` (`riscv64_cross_env`) | `/opt/vulkan/active` on every arch; the boot smoke fails an arch dir ([why](linux-cross-failures.md#vulkan-env-names-an-arch-specific-sdk-dir)) |

## amd64 needs an x86-64-v3 CPU

From the first image built after the CON264 switch, the amd64 image and **every package built in
it** need a CPU with AVX2, FMA and BMI2: Intel Haswell (2013), AMD Excavator (2015), or newer. The
entrypoint refuses an older CPU with the cause; a run that replaces the entrypoint dies with
`Illegal instruction`. clang and Rust keep their generic defaults, so a consumer that wants the
level from them passes it: [`amd64-x86-64-v3-baseline.md`](amd64-x86-64-v3-baseline.md#not-covered).

## The Android SDK roots are advertised

`Dockerfile.android` advertises where each Android payload lives; `Dockerfile.package`
COPYs the payload those names point at but, until 2026-09-05, never re-declared the
names. A consumer that found `/opt/android` in the runtime image therefore still had
no way to be told where anything inside it was, and every Android lane hardcoded the
paths or re-downloaded the SDKs. The Android add-on, `:latest-android`, re-declares all six. `:latest` declares
none, and arm64 and riscv64 ship no Android payload in either tag
([why](artifact-copy-completeness.md#the-host-payload-stays-with-the-host-that-runs-it)):

| variable | value |
| --- | --- |
| `GSTREAMER_ROOT_ANDROID` | `/opt/android/gstreamer` |
| `ONNXRUNTIME_ROOT_ANDROID` | `/opt/android/onnxruntime` |
| `LITERT_ROOT_ANDROID` | `/opt/android/litert` |
| `OPENCV_ROOT_ANDROID` | `/opt/android/opencv` |
| `IREE_ROOT_ANDROID` | `/opt/android/iree` |
| `OPENCV_ANDROID_JNI_DIR` | `/opt/android/opencv/sdk/native/jni` |

Two shapes here are deliberate and a tidy-up would break both. Each name gets its
**own** `ENV` instruction, because the env-knob owner scan reads only the first name
of an instruction — collapsing them into one backslash-continued `ENV`, the way
`Dockerfile.android` writes them, would leave five of the six with no recorded owner.
And the OpenCV key is `OPENCV_ROOT_ANDROID`, never a bare `OpenCV_DIR`: that is the
name `find_package(OpenCV)` reads, so pointing it at the Android SDK would hijack
every **Linux** OpenCV consumer in the same image.

These are paths, not versions, so they are outside the advertised-version-key gate
(`verify_advertised_keys.py`); what holds them is the runtime smoke's path checks.

## Run it locally first

Every check runs in the family image or on this host before a GitHub runner is awaited.
A runner is the fallback for what neither can run. Pulling the current `:latest` is always
worth it. Do not wait on a runner before the next local step. The owner decision is in
[decisions.md](decisions.md).

```bash
nerdctl pull --platform linux/amd64 ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest
nerdctl run --rm --user root -v "$PWD":/workspace -w /workspace \
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest bash -lc '<the lane's script>'
```

- Pick the image the lane uses, from the same registry. A Linux lane that names no
  `image:` runs `:latest` (`CI_IMAGE_LINUX_TAG` in `versions.env`); a GPU lane runs
  `:latest-nvidia` or `:latest-rocm`; arm64 and riscv64 lanes run the same manifest with
  `--platform linux/arm64` or `linux/riscv64`, natively on an arm64 host or under QEMU.
  `:winamd64` needs a Windows host. Every tag: [Published images](overview.md#published-images-and-tag-hints).
- Only when GitHub alone has what the check needs (a GPU or OS this host lacks, a
  secret, a Pages deploy) does the GitHub run come first.
- The local image is only as current as its last pull. Compare `clang --version` in the image
  with `LLVM_RELEASE` in `versions.env`; a stale image proves a stale toolchain.
- The preflight and the mutation gate run on this host with the CI job's setup: `pytest` and
  PyYAML (the image has no pytest), and the packages in the job's `apt-get install` step.
- The image carries `sccache` at `/usr/local/bin/sccache`; this host has none, so a suite that
  needs it runs in the image.
- A local pass is not a runner pass. Name in the report which proof ran here and which is
  still open on a runner.
- Under rootless nerdctl, pass `--user root`: the image runs as uid 1001, which cannot
  write a bind-mounted checkout there.
- For Flutter, set `TAR_OPTIONS=--no-same-owner`; Flutter's SDK unpacks fail on
  ownership otherwise.
- The lint gates run outside the image, with the flags of the repository's
  `lint-gates.yml`: `bash third_party/ANTfrastructure/linux/scripts/run-lint-gates.sh "$PWD" --ratchets`.
- Not the cross images: `:cross-android-*` carry an `llvm-ar` that does not
  load; a C++ build there fails before it starts.
- Only GitHub closes an issue: a `develop` run on GitHub is what closes a
  develop-red issue; a local run does not.

## Two things worth knowing before you configure a lane

- `:latest` is a proper multi-arch index (it was called `:latest-cross` until
  2026-09-22; that name is retired). An arm64 runner gets arm64
  binaries; there is no longer any reason to pin `-amd64` and no `rustc: 1: ELF:
  not found` to work around.
- **The image ships Flutter at `/opt/flutter`**, the default of the hub's
  `flutter_lane_prepare_env` (`05-frameworks/flutter/lane-prologue.sh`), which
  installs nothing: a lane that points it at `/workspace/flutter` stops with
  `no Flutter SDK at /workspace/flutter`, and a lane with its own installer
  re-downloads the SDK every run for nothing. `sccache` and `appimagetool` are on
  `PATH` as well.

## What changes with the image after CON11

In source since 2026-09-26; shipped in `:latest` on 2026-09-29 (index `sha256:696642b2…`, BACKLOG CON37). Each item
retires a workaround a consumer carries today; drop it once your lane runs on that image.

| What | Before | After |
| --- | --- | --- |
| A bare `clang`/`clang++` | selects the distro GCC 16, so linking a library the image's GCC built fails (`std::format` symbols, `GLIBCXX_3.4.36`) | `<native-triple>-clang{,++}.cfg` beside the compiler select `${GCC_PREFIX}`; a `--target` build loads neither |
| `clang-tidy`, `llvm-profdata`, `llvm-cov`, `llvm-symbolizer`, `ld.lld`, … on `PATH` | LLVM 21, which cannot read what LLVM 23 wrote | clang's own, linked into `/usr/local/bin`. `clang-format` and `llvm-config` stayed 21 until CON71 moved every LLVM tool to the pin (§ Every LLVM tool is the pinned release) |
| `-fsanitize=fuzzer` with the image's clang | no libFuzzer runtime | built with compiler-rt (without a private libc++) |
| `VIRTUAL_ENV`, `UV_PYTHON` | point at the root-owned `/opt/venv`, over an activated venv | empty in the ENV and unset by the entrypoint; `/opt/venv/bin` stays first on `PATH` |
| A Vulkan device | none (`nvidia_icd.json` only) | lavapipe, a CPU device (`mesa-vulkan-drivers`) |
| `perf`, `jq`, `Xvfb`, gperftools' `libprofiler` | absent | installed (`linux-perf` carries `perf` on 26.04) |
| A caller's `LD_LIBRARY_PATH`/`GST_PLUGIN_PATH` | the entrypoint put `/opt/libcamera` ahead of it, and a host `libstdc++` in it shadowed GCC's | the image's libcamera goes after it and `${GCC_PREFIX}`'s runtime before it, so a Raspberry Pi host-libcamera run needs no `--entrypoint` |
| The distro GStreamer 1.28 runtime | installed beside `/opt/gstreamer` | dropped on amd64; kept on arm64/riscv64, where `libgstgtk4.so` needs Ubuntu's GTK 4 |
| Android API 37 | missing although pinned (a stale SDK cache) | `platforms/android-37.0` and `build-tools/37.0.0` |
| TVM on amd64 | `import tvm` works, but its compiler library needs an LLVM the image lacks, so TVM loads runtime-only and compiles nothing | linked against `/usr/local/llvm-target`'s LLVM (X86 codegen, as arm64's is AArch64); the image smoke compiles one PrimFunc |

## The Android SDK roots are advertised

`Dockerfile.android` sets `GSTREAMER_ROOT_ANDROID`, `ONNXRUNTIME_ROOT_ANDROID`,
`LITERT_ROOT_ANDROID`, `OPENCV_ROOT_ANDROID` and `IREE_ROOT_ANDROID`, but that is
the *build* stage. Until the add-on split, `Dockerfile.package` COPYed the payload those names point at
and used to stop there, so a consumer of the shipped image found `/opt/android`
populated and no name telling it what was where. The reported symptom:

```
CMake Error at CMakeLists.txt:18 (message):
  GSTREAMER_ROOT_ANDROID must be set
```

All five are re-declared in the runtime image, with `OPENCV_ANDROID_JNI_DIR`
beside them, one `ENV` instruction each — the env-knob owner scan reads the first
name of an instruction only, so a single multi-name `ENV` would leave five of the
six unowned.

There is deliberately **no** bare `OpenCV_DIR`. That is the name
`find_package(OpenCV)` resolves, and pointing it at the Android SDK would hijack
every *Linux* OpenCV consumer in the same image. `OPENCV_ANDROID_JNI_DIR` names
the Android tree instead, to be passed explicitly:

```bash
cmake -DOpenCV_DIR="${OPENCV_ANDROID_JNI_DIR}" ...
```

## Every LLVM tool is the pinned release

Owner decision 2026-10-06 (BACKLOG CON71): every LLVM tool a lane can name is the pinned LLVM,
`LLVM_RELEASE` on Linux and `LLVM_WINDOWS_VERSION` on Windows (23.1.5 today). That includes
`clang-format` and `llvm-config`, which stayed LLVM 21 on Linux until then (CON15).

**Linux.** Ubuntu's packages put about a hundred unversioned LLVM names in `/usr/bin`, all LLVM 21.
The package stage's `wire_pinned_llvm_tools` diverts each of them with `dpkg-divert`:
- a name the pinned LLVM has points into `/usr/local/llvm-target/bin`;
- a name it lacks leaves `PATH`. The originals sit in `/usr/lib/distro-llvm-names`.
- `bugpoint` is the only permanent gap: LLVM 23 removed it.
- The `-NN` names (`clang-tidy-21`, `scan-build-21`, ...) still reach LLVM 21. They ask for it by
  name. The distro rustc's `rust-*` links are left alone too.

An `apt-get install` of a distro LLVM package later does not undo the diversion. The pinned
build carries lldb (without Python, Lua, libedit or curses scripting) and the LLVM utilities
(`FileCheck`, `not`, `yaml2obj`, `llvm-tblgen`), so no name falls back to 21.
`validate-compilers.sh smoke` checks two things and fails the image on either:
- 26 tools report `LLVM_RELEASE`, lldb and `FileCheck` included;
- no unversioned `/usr/bin` name resolves into a distro LLVM.

**Windows.** `C:\llvm-patched\bin` is first on `PATH` once the entrypoint has run, ahead of
VsDevCmd's MSVC directory (its `llvm-symbolizer` is a 23.0.0git fork) and `C:\runtime\iree\bin`
(IREE's own `clang`, `llvm-link` and `FileCheck`, 23.0.0git). The patched LLVM installs the utilities,
so `FileCheck` is the pinned one too. `clangd` and `lldb` come from scoop's official 23.1.5 release.
`Test-Toolchain.ps1` checks the base stage's tools against `LLVM_WINDOWS_VERSION`, and
`Test-Container.ps1` checks 21 tools in the finished image against clang-cl's release.

**What it changes for a consumer:**
- **A Linux format gate now grades with clang-format 23, as Windows always did.** Files formatted
  with 21 can come back changed. Re-run the formatter once and commit the result.
- **`llvm-config` names an LLVM built for the image's own arch only** (CON35). A build that wants
  another backend from it needs its own LLVM.
- **`scan-build-21` is still LLVM 21's analyzer.** Call `scan-build` for the pinned one.

## What the image stages so a run does not

These contract rows are not about permissions at all. They ask whether a
thing is *present*. Without it, every consumer run fetches or rebuilds it, or cannot
get it at all as uid 1001. Each row names what a consumer's build hit before its fix:

| Row | Absent means |
| --- | --- |
| `flatpak-runtimes` | `flatpak list --runtime` returns **0 refs**; seven `org.freedesktop` refs, ~1.9 GB, re-downloaded per run per arch |
| `appimage-runtime` | `appimagetool` refetches `runtime-<arch>` from GitHub, so packaging hangs on GitHub being reachable |
| `web-lane-tools` | `wasm-pack` (258 crates) and `flutter_rust_bridge_codegen` (174) are `cargo install`ed from source in every run |
| `cargo-qa-tools` | `cargo-audit`, `cargo-deny` and `cargo-tarpaulin` are `cargo install`ed from crates.io before every OxidANT security and coverage step |
| `free-threaded-python` | every `3.15t` leg has uv download a free-threaded CPython first, its patch version unpinned |
| `lint-tools` | `shellcheck` and `hadolint` are not on `PATH`, so OrchestrANT's coding bench grades every bash and Dockerfile answer with `[shellcheck SKIPPED: not on PATH]` |
| `uv-cache-seed` | the riscv64 Python lane's `uv sync` of the `test` extra builds numpy, matplotlib, contourpy, pillow, line-profiler, psutil and pyyaml under QEMU: 108 min of a 6 h job |
| `gnu-time` | `/usr/bin/time` is missing, so a lane that measures peak RSS wraps its command in a Python `getrusage(RUSAGE_CHILDREN)` script ([why](#gnu-time-measures-peak-rss)) |

The first three share one verdict function; `cargo-qa-tools` and `free-threaded-python`
have their own, because they compare versions (and `free-threaded-python` also where the
interpreter came from). The cost of each is written down once, in
`_consumer_contract_symptom`, which is also what the failure message prints.

### Consumer builds need the network

Offline consumer builds are not part of this contract (owner, 2026-11-03). A consumer's
own locked packages, crates and Flutter artifacts come from the network, so a dependency
that is missing only with networking disabled is not an image gap. Image-owned caches stay,
such as [the riscv64 uv cache seed](#the-riscv64-uv-cache-seed): they save build time and the
image proves them.

### The Flatpak runtimes ship with the image

`install_flatpak_runtime` had existed for months behind
`INSTALL_FLATPAK_RUNTIMES`, which defaulted to **false** — so the capability was
there and switched off, and it covered two of the seven refs. It now defaults to
true and installs all seven, `Platform.GL.default` twice because the base branch
and its `extra` sibling are separate refs.

Flathub builds these for x86_64 and aarch64 only. On any other arch the install is
a guaranteed 404 rather than a flake, so the function returns early and the row is
exempt on riscv64.

The install passes `--no-related` (2026-10-28). Without it flatpak adds the extensions
that match the **build host's** GPU, so the image's content depended on who built it:
the published `cross-sdk-amd64` carries `org.freedesktop.Platform.VAAPI.nvidia`, and a
build on an AMD host pulled `org.freedesktop.Platform.amd.amf`, whose `libamfrt64.so`
embeds its own ONNX Runtime and failed the ORT census (`UNREGISTERED`) in the
`:latest-rocm` runtime smoke. The seven refs above are the whole set now.

### The AppImage runtime ships with the tool

`appimagetool` embeds a type-2 runtime into every AppImage it builds, and fetches
it at build time if it is not on disk. Upstream publishes that runtime **only**
under the moving `continuous` tag — the exact mutable-asset trap that made
`appimagetool` itself move to a pinned version tag (TS1, 2026-08-15), so it cannot
be SHA-pinned.

It is not downloaded. Every AppImage *begins* with that runtime, and
`appimagetool` is already SHA-pinned, so `ensure_appimagetool_runtime` finds the
squashfs superblock in the tool's file and copies the bytes before it out. Pinned
transitively, correct by construction for whatever arch the tool is. It lands in
`/etc/skel` as well as root's home, so the runtime user created later inherits it.
Staged is not enough: `appimagetool` 1.9 uses it only when named with `--runtime-file`
([how every packager does](#the-appimage-runtime-ships-with-the-tool)).

### The web-lane toolchain

`flutter_rust_bridge_codegen build-web` shells out to `wasm-pack ... -Z build-std`,
which resolves the nightly **channel** unless FRB's `--wasm-pack-rustup-toolchain`
names the pin, so rustup auto-installed one per run through a path it calls
deprecated. The package stage installs the dated pin `RUST_NIGHTLY_TOOLCHAIN`, not
the channel ([why](#the-web-lane-toolchain)), with `rust-src` and
`wasm32-unknown-unknown`, plus both binaries at pinned versions, on a cargo
registry cachemount.

`WASM_PACK_VERSION` and `FLUTTER_RUST_BRIDGE_VERSION` are advertised as image ENV
and compared against what the binaries report, which is also the proof that they
are installed. A slow consumer beats an image that cannot be built, so only a
defect fails the stage; riscv64's from-source leg is
[above](#building-the-web-lane-tools-from-source).

### The cargo QA tools

The package stage installs `cargo-audit`, `cargo-deny` and `cargo-tarpaulin` at
`CARGO_AUDIT_VERSION`, `CARGO_DENY_VERSION` and `CARGO_TARPAULIN_VERSION` on amd64 and
arm64 (CON65). Each is its upstream release binary, verified against a
`CARGO_*_LINUX_{X86_64,AARCH64}_SHA256` pin; `cargo-audit`'s aarch64 build is a glibc
one, the rest are musl. A missing pin or a failed download stops the stage: there is
no source fallback, which would cost hundreds of crates per tool under QEMU.

- The pins are read from `versions.env` inside the stage, not forwarded as
  build-args, so they are not advertised ENV. The `cargo-qa-tools` contract row
  compares what each binary reports with the pins instead, asking `cargo <tool> --version`:
  `cargo-mutants` rejects a direct `--version`.
- **cargo-mutants on amd64 only (CON238).** The package stage adds `cargo-mutants` at
  `CARGO_MUTANTS_VERSION`, upstream's x86_64 glibc binary verified against
  `CARGO_MUTANTS_LINUX_X86_64_SHA256`; upstream publishes no aarch64 Linux build, so arm64
  ships none and its row must report `cargo-mutants=` empty. OxidANT's weekly
  `rust-mutants.yml` runs it on amd64.
- **riscv64 ships none of them.** None publishes a riscv64 binary, and no riscv64
  lane runs them: those lanes cross-build on the amd64 image. The row is exempt
  there and fails as `STALE` if one ever appears.
- `cargo_security_checks.sh` and `cargo_coverage.sh` call `cargo_install_pinned`
  (`_cargo_wrapper.sh`). It uses the binary already on `PATH` when it reports the pin,
  and `cargo install`s it otherwise. A plain `cargo install` would fail on these:
  `binary already exists`, since cargo did not install them. **So a consumer's hub pin
  must include this before it builds on an image that ships them.**

### The pinned consumer tools

Each tool below is pinned, installed in the package or torch stage, and asserted by its own
contract row. The row runs the tool on a small input as uid 1001 and compares one `FACT` line
with the pins (`_consumer_image_tool_verdict`). A tool that is missing or off its pin is `BAD`.

| row | what the image ships | pin | arches |
| --- | --- | --- | --- |
| `auditwheel` | `auditwheel` and `patchelf` in `/opt/venv` (CON190) | `PY_AUDITWHEEL_VERSION`, `PY_PATCHELF_VERSION` | all |
| `rust-codegen` | `cargo expand` and `cxxbridge`, each run on a real crate or bridge (CON197, CON145) | `CARGO_EXPAND_VERSION`, `CXXBRIDGE_CMD_VERSION` | all |
| `slangc` | `$SLANGC`, compiling a compute shader to WGSL (CON287) | `SLANG_VERSION`, `SLANG_SOURCE_COMMIT` | all |
| `vulkan-dev` | `pkg-config vulkan` from the SDK under `/opt/vulkan`, not Ubuntu's, and a `vulkan.h` program linked with its flags (CON176) | `VULKAN_VERSION` | all |
| `googletest` | `$GOOGLETEST_SOURCE_DIR`, configured offline through `FetchContent` (CON335) | `GOOGLETEST_VERSION` | all |
| `playwright` | Playwright for Python, rendering a page in Chromium and Firefox (CON137, CON312) | `PY_PLAYWRIGHT_VERSION`, `PLAYWRIGHT_FIREFOX_*` | amd64, arm64 |
| `appimage-inspect` | `unsquashfs` and `appimage-inspect` (CON214) | `squashfs-tools` from Ubuntu | all |
| `libsecret` | `libsecret-1.so.0`, loaded with `ctypes` (CON105) | `libsecret-1-0` from Ubuntu | all |
| `mingw` | a PE built by `x86_64-w64-mingw32-gcc`, and `rustc --target x86_64-pc-windows-gnu` (CON239) | Ubuntu, `install-rust.sh` | amd64 |
| `flet-build` | Flet's Android build prerequisites: libpython and the PyO3 config per ABI, the Rust Android targets, writable caches, the template | `FLET_BUILD_VERSION` | `:latest-android`, amd64 |
| `flet-client` | Flet's desktop and web client built on the image's Flutter, its libraries resolving ([below](#flets-desktop-and-web-client)) | `FLET_BUILD_VERSION`, `FLUTTER_VERSION` | amd64, arm64; riscv64 unproven (CON70) |
| `esp32` | `$ESP32_ENV`: ESP-IDF's `hello_world` built for esp32s3, and `rustc +esp` naming the Xtensa target (CON309) | `ESPUP_*`, `ESPFLASH_*`, `ESP_RUST_TOOLCHAIN_VERSION`, `ESP_IDF_*`, `ESP_WHO_COMMIT` | amd64, arm64 |

The `flet-build` row checks prerequisites only. A real `flet-build build apk` is a lane step
([below](#flet-builds-android-apks-offline)). On `:latest` the row is `SKIP`: that image ships no Android payload.

### slangc and googletest

The Vulkan SDK's `slangc` lags Slang's releases. The package stage installs Slang's own release
at `SLANG_VERSION` into `/opt/slang` (`install-pinned-dev-tools.sh`), verified against
`SLANG_LINUX_{X86_64,AARCH64}_SHA256`, and sets `SLANGC=/opt/slang/bin/slangc`.
`slang-compile.sh` takes `$SLANGC` first, then `$VULKAN_SDK/bin/slangc`, then `PATH`. The release's
`libslang-llvm.so` (150 MB, used only for host CPU targets) is left out, as in the SDK build. The
install fails unless `slangc -version` reports the pin and emits both WGSL and SPIR-V.

riscv64 has no release, so it builds the pinned version from source (owner decision 2026-12-07).
`slang-source.sh` runs in the android stage, where the amd64-hosted cross GCC still is. It clones
the release tag with its submodules and refuses any commit but `SLANG_SOURCE_COMMIT`. It builds
Slang's generators with the host compiler, then cross-builds with the options of upstream's
android preset, through the compiler cache. The result lands in an android image directory with
a stamp that names the version, the commit and the arch. The package stage copies that tree to
the Slang prefix only if the stamp matches the pins, then runs the same WGSL and SPIR-V check
under emulation. An arch builds from source exactly when no release checksum is pinned for it.
The pins live in the main versions file, since the android stage reads them.

The same step unpacks googletest `GOOGLETEST_VERSION` (`GOOGLETEST_SHA256`) to
`/opt/googletest/src` and sets `GOOGLETEST_SOURCE_DIR`. A consumer's `FetchContent` then
downloads nothing:

```bash
cmake -S . -B build -DFETCHCONTENT_SOURCE_DIR_GOOGLETEST="${GOOGLETEST_SOURCE_DIR}"
```

The Windows images carry the same source at `C:\opt\googletest\src` (`GOOGLETEST_SOURCE_DIR`), installed by
`windows/scripts/build/Install-PinnedGoogletest.ps1` from the same pins; `WindowsGoogletest.Common.Tests.ps1` checks the
installer offline (CON335).

### The ESP32-S3 firmware toolchains

A firmware lane needs Espressif's Xtensa Rust, `espflash` and ESP-IDF. The `:latest-esp` add-on installs
them with `install-esp32-toolchain.sh`, so no lane downloads a toolchain:

- `espup` and `espflash` are the pinned esp-rs releases, checked against their SHA-256s.
  `espup` installs Xtensa Rust `ESP_RUST_TOOLCHAIN_VERSION` as the `esp` toolchain into
  `/opt/esp32/rustup`. The image's own rustup home stays as it was.
- ESP-IDF is the commit of `ESP_IDF_VERSION` (`ESP_IDF_COMMIT`) in `/opt/esp-idf`. Its `install.sh`
  puts the esp32s3 tools and the Python env in `/opt/esp-idf-tools`, each checked by ESP-IDF's
  own SHA-256 list.
- ESP-WHO is `ESP_WHO_COMMIT` in `/opt/esp-who`, with its submodules. A build that patches it
  copies the tree first, since the image's copy is read-only.

`ESP32_ENV=/opt/esp32/env.sh` puts both on `PATH`:

```bash
. "${ESP32_ENV}"
cargo +esp build --release --locked   # a no_std Xtensa firmware crate
idf.py set-target esp32s3 && idf.py build
```

The install fails unless ESP-IDF builds its `hello_world` for esp32s3 offline. Crates and ESP-IDF
managed components still come from their registries. riscv64 has no esp-rs toolchain; there the
step writes `/opt/esp32/.esp32-off`.

### AppImage inspection without running it

`appimage-inspect` (`linux/scripts/06-packaging/appimage-inspect.sh`) reads an AppImage's SquashFS
payload without executing the file. It finds the payload at the end of the ELF runtime's
section headers, checks the `hsqs` magic, lists it with `unsquashfs -lln` and refuses device
nodes, absolute symlinks, symlinks that leave the tree, `..` components and names it cannot
parse. `extract` checks the listing first, writes only into a new directory, and caps the bytes
written (default 4096 MiB) with `ulimit -f`:

```bash
appimage-inspect list MyApp.AppImage
appimage-inspect extract MyApp.AppImage ./out 2048
```

It is a structural check, not a malware scan. An extracted binary is still untrusted.

### Playwright runs Chromium and Firefox

`/opt/venv` carries Playwright for Python at `PY_PLAYWRIGHT_VERSION` on amd64 and arm64.
Chromium is the image's Chrome for Testing: pass `executable_path=os.environ["CHROME_EXECUTABLE"]`
([§ Browser tests](#browser-tests-run-in-chrome-for-testing)). Firefox is Playwright's own build,
installed by `install-playwright-browsers.sh` into `PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright`.
Every user can read it.

- The revision is the one the wheel's `browsers.json` names. The step fails if
  `PLAYWRIGHT_FIREFOX_REVISION` differs. A Playwright bump re-pins the revision and its
  `PLAYWRIGHT_FIREFOX_LINUX_{X64,ARM64}_SHA256`.
- The system libraries come from `playwright install-deps firefox`, Playwright's list for Ubuntu 26.04.

riscv64 has neither the wheel nor a browser; `/opt/ms-playwright/.playwright-off` says why.

### The app venv runs OrchestrANT's Flet UIs

`/opt/venv` is synced with OrchestrANT's `frontend` extra beside `ml-ai` and `docs` (CON106,
owner decision 2026-10-26), so the image runs the YOLO viewer (`--ui flet`), the camera stream
page and the benchmark viewer: flet, flet-desktop, flet-web, FastAPI (held below 0.145 for
flet-web 1.0.4) and uvicorn, all wheels on cp315 amd64 and arm64. The Windows torch stage syncs
the same extra; its markers leave flet-web and FastAPI off Windows. Each verify of that venv fails
without flet and flet-desktop. **riscv64 has none of it**:
every `frontend` requirement is marked off riscv64 by the app's pyproject, so
APP-PARITY records the absences and VENV-SET leaves the extra out of riscv64's contract.

The clients come from the image too: `FLET_VIEW_PATH` and `FLET_WEB_PATH` name the ones built
on `FLUTTER_VERSION` ([below](#flets-desktop-and-web-client)), so flet_desktop downloads nothing.

### The dartdoc guide renderer's parser

`/opt/venv` holds markdown-it-py at the version `dartdoc-guides.requirements.txt` pins. A docs
build that renders its guides with `dartdoc-build.sh` therefore downloads nothing. The runtime
smoke's `DARTDOC-PARSER` row checks the version:
[`shared-script-libraries.md` § The parser in the image](shared-script-libraries.md#the-parser-in-the-image).

### PowerShell

The package stage puts `pwsh` at `PWSH_VERSION` on `PATH` (`/usr/local/bin/pwsh`, the tree in
`/opt/microsoft/powershell/7`) on amd64 and arm64, with PSScriptAnalyzer at
`PSSCRIPTANALYZER_VERSION` and Pester at `PESTER_VERSION` in its `$PSHOME/Modules`, which every
user's module path reads (CON131, CON273). `pwsh` and PSScriptAnalyzer come from their GitHub
releases, Pester from the PowerShell Gallery, each through `download_verified_file` against
`PWSH_LINUX_{X64,ARM64}_SHA256`, `PSSCRIPTANALYZER_NUPKG_SHA256` and `PESTER_NUPKG_SHA256`;
`install_pwsh` fails the stage when `pwsh` does not report its pin or does not list a module at
its pin. Pester is the floor `windows-x64.yml` ensures, so a Pester-style suite, which
`Invoke-Tests.ps1` skips without it, also runs in the image (`run-in-ci-image.sh`). The consumer is
OrchestrANT's benchmark lab: 41 of its tests drive pwsh, and outside a container only the bare
runner had one. **riscv64 has neither**: PowerShell publishes no riscv64 build, and those tests
skip there ([image-decisions.md](image-decisions.md#deliberate--not-gaps)).

### shellcheck and hadolint

The torch stage puts them on `PATH` in `/usr/local/bin` (CON83): shellcheck on every arch,
hadolint on amd64 and arm64, at the
`SHELLCHECK_VERSION` and `HADOLINT_VERSION` pins in `tool-pins.env`, the same pins the
hub's lint gates bootstrap. `install-lint-tools.sh` takes each release binary through
`download_verified_install` against its per-arch SHA256, and fails the stage when a tool
does not report its pin.

- **shellcheck** publishes a riscv64 build, pinned as `SHELLCHECK_LINUX_RISCV64_SHA256`.
  `lint-shell.sh` bootstraps the same asset on a riscv64 host.
- **hadolint publishes none for riscv64, and the riscv64 image ships without it.**
  A source build under QEMU took about two hours of every riscv64 wrapper, and CI lints
  Dockerfiles on amd64 anyway. `install-lint-tools.sh` prints
  `NOTE: hadolint publishes no riscv64 binary; none is installed` there.
- **gitleaks** (owner decision 2026-11-20, CON222): the secret scan's `GITLEAKS_VERSION` on amd64 and arm64, so
  `lint-secrets.sh` finds it on `PATH` and the gate runs without network. The install fails unless the binary reports
  the pin and finds a GitHub-shaped token it plants at run time. gitleaks publishes no riscv64 build, so the riscv64
  image ships none, and `lint-secrets.sh` refuses to run there.
- The pins live in `tool-pins.env`, not `versions.env`: only the torch stage reads them,
  so a lint-tool bump rebuilds the torch stage, never the compiler.

The `lint-tools` contract row compares what the three binaries report with the pins, on
every arch; on riscv64 it requires that neither hadolint nor gitleaks reports at all.

### GNU time measures peak RSS

To measure how much memory a build step needs, run it under GNU time and read one line:

```bash
/usr/bin/time -v -o build.time cmake --build build -j2
grep 'Maximum resident set size' build.time
```

Without `-o` the report goes to stderr, mixed into the command's own. Bash's `time` keyword
prints only wall and CPU times, which is why the path matters. The package stage installs
Ubuntu's `time` package by name on every arch, so apt fails the stage when the package is
missing: uid 1001 cannot install it later.

The `gnu-time` contract row runs `/usr/bin/time -v true` as the image user. It holds only for a
nonzero peak, because a zero is no measurement. Without the binary the row fails with the shell's
own error, so a missing tool never reads as a missing fact. No arch is exempt.

### The riscv64 uv cache seed

PyPI has no cp314 riscv64 wheel for numpy, matplotlib, contourpy, pillow, line-profiler,
psutil or pyyaml, and no cp314t one either. OrchestrANT's riscv64 lane therefore built all of them under QEMU in
every run's `uv sync --extra test`: 108 min of a 6 h job, numpy alone 107 min
(2026-10-07). The image ships the result instead (CON83), for the GIL and the
free-threaded leg (CON110).

The rule: riscv64's Python lane gets a uv cache seed, not a wheel store. A locked `uv sync` takes a
built sdist from the cache only, so never turn it into a `--find-links` store, and never prove it
with `--no-build`, which refuses every sdist, cached or not. The torch stage also installs
shellcheck at its `tool-pins.env` pin on every arch, and hadolint on amd64 and arm64 only; riscv64
ships no hadolint.

- **The contract is a uv cache, not a wheel store.** `PYTHON_UV_CACHE_SEED`
  (`/opt/uv-cache-seed`) is a uv cache directory holding only the wheels uv built from
  source for the app lock's `test` extra. A `--find-links` store does not work here:
  `uv sync --locked` installs what the lock names, by URL and hash, and a local wheel is
  neither. uv looks a built sdist up in its cache by that same source, so a cache entry
  is what a locked sync can use. `uv sync --no-build` cannot use one either: it refuses
  every sdist, cached or not (measured 2026-10-09).
- **Consumers copy it, they do not point at it.** uv writes its cache, and the seed is
  root-owned. `ci_tests.sh` and `ci-wheel-smoke.sh` call `uv_cache_seed_restore`
  (`02-toolchain/python/ci-common.sh`), which copies the seed into `uv cache dir` when
  its record says `seeded yes` for this arch; anything else is a log line, never an
  error. Another consumer runs the same copy: `cp -R "$PYTHON_UV_CACHE_SEED/." "$(uv cache dir)/"`.
- **How it is built.** `06-packaging/uv-cache-seed.sh build`, in the torch stage's last
  layers, fetches the app at `APP_REF` (the shipped tree has no `.git`, and its riscv64
  `pyproject.toml` is edited), and runs ci_tests' own sync, `uv sync --locked --dev
  --extra test`, without the project, twice through one cache: on `X.Y+gil` and on the
  free-threaded `X.Yt` (CON110), each on the image's interpreter with
  `UV_PYTHON_DOWNLOADS=never`; a venv that comes back as the other build fails the stage.
  The `uv-seed-<arch>` cache mount keeps the builds
  between chains. The seed is a copy of that cache after `uv cache prune --ci`, which
  drops every download and unpacked sdist and keeps the built wheels, and after removing
  every version neither sync installed.
- **How it is proved.** At build, a fresh copy syncs the same lock into a fresh venv per
  interpreter, and the stage fails when uv prints a `Built` line or adds a wheel under `sdists-v*/`.
  `seed-record.txt` names the arch, the app commit, the extras, uv, both Pythons, every
  built wheel by its ABI tag (`built numpy 2.5.1 cp315t`), and one proof per Python.
  `uv-cache-seed.sh verify` checks that record, both passes and their proofs, and that
  every listed wheel is in the cache under its own ABI tag (`cp315` and `cp315t` share the
  python tag); the `uv-cache-seed` contract row runs it. On
  riscv64 it wants `seeded for riscv64`, elsewhere a `not seeded` record.
- **What it costs.** Measured 2026-10-09 in `:latest`'s riscv64 child under QEMU on the
  32-core build host, for OrchestrANT 5785f696: 3172 s cold, building 8 wheels (the 7 above
  and the pure-Python sdist `antlr4-python3-runtime`), and 89 s warm, sync, copy and proof
  included. The seed is 21 MB; the work cache 671 MB. A chain pays the cold build once, then
  only for a package whose locked version moved. The `X.Yt` pass, measured 2026-10-20 in the same
  child for OrchestrANT de144d10, with the GIL pass warm: 1271 s, building the 7 compiled wheels
  again as `cp314t` (the pure `antlr4` wheel serves both). The seed is then 40 MB and 15 wheels.
- **What it does not cover.** Only the `test` extra of the app the image builds
  (OrchestrANT). Another consumer's lock hits the seed only where it resolves the same
  versions from PyPI. A uv bump re-keys the cache layout, and the next chain rebuilds
  the seed with it; a consumer on an older image keeps a seed its newer uv may not read.

### The GIL Python travels into app bundles

`/usr/local`'s CPython is the runtime of every Linux app bundle: `python-app-bundle.sh` stages
it as a movable tree instead of downloading python-build-standalone. Keep it
`--enable-shared`, with `_sysconfigdata` importable, and do not add files to its
`site-packages` that a bundle should not carry (the stage drops them). The runtime smoke's
`RELOCATABLE-PY` row proves a moved copy on every arch:
[`python-app-bundles.md` § The relocated image CPython](python-app-bundles.md#the-relocated-image-cpython).

### The free-threaded Python

The image ships the free-threaded twin of `PYTHON_VERSION` (`3.15.2t` today) on every
arch, riscv64 included (CON66), so a `3.15t` leg downloads no interpreter. Since 2026-10-11 the hub's
Python legs refuse to: a missing one fails the leg ([`python-ci.md` § Free-threaded and GIL legs](python-ci.md#free-threaded-and-gil-legs-in-one-container)).

- **It is built from source in the toolchain stage**, from the same SHA256-pinned
  tarball as the GIL build (owner decision 2026-10-07). Until then the package stage
  installed uv's python-build-standalone download. `build_python.sh` builds each of its
  `PYTHON_VARIANTS` (`gil,freethreaded`) in turn. The second one is `--disable-gil`,
  with PGO and LTO on the build arch and LTO alone for each cross arch, where PGO would
  have to run the foreign interpreter. The cost lands in the toolchain stage, and every
  stage after it rebuilds when the pass changes. Measured on a 32-core host on
  2026-10-07: 6.5 minutes natively, 4.7 of them the PGO profile run, and under 2 minutes
  per cross arch. The shipped trees are 138 MB (amd64), 120 MB (arm64) and 233 MB
  (riscv64).
- **Each cross configure compiles through the compiler-cache resolver.** The launcher goes into that configure's `CC` and `CXX` only; the native build stays bare. Each variant's stage then strips the launcher from the cross tree's sysconfig files and fails if a cache name is left there.
- **It lives in `/opt/python-freethreaded`**, with `/usr/local/bin/python3.15t` linked
  to it, so it never shadows the GIL `/usr/local`: `python3`, `pip3` and `python3.pc`
  stay the GIL build's. A `3.15t` request finds it on `PATH`. A plain `3.15` request
  never takes it ([`python-ci.md` § Free-threaded and GIL legs](python-ci.md#free-threaded-and-gil-legs-in-one-container)).
  The binary finds `libpython3.15t.so` through its own RUNPATH, set with `LDFLAGS_NODIST`
  so that it stays out of sysconfig: a `cp3XYt` wheel built against it inherits none.
- **Every artifact stages one tree per arch**, at
  `/opt/python-cross-ft/<arch>/opt/python-freethreaded`, the build arch's included and in
  either build mode, so `Dockerfile.package` takes the target arch's with one COPY.
  - A cross arch's tree is a real `make altinstall`, with its bytecode, `python3.15t-config`
    and config dir. The GIL cross trees are copies of the build tree.
  - It keeps `_ctypes`, which the GIL cross trees build without (`ac_cv_header_ffi_h=no`),
    because it ships as the runtime interpreter.
  - No tree carries the static `libpython3.15t.a` (`--without-static-libpython`): its fat
    LTO objects were 155 MB on amd64 and 435 MB on riscv64, and nothing links them.
  - No staged tree carries the test suite. The cross trees are built `--disable-test-modules`,
    and the build arch's stage drops `lib/python3.15t/test` to match.
  - `pip` is in the build arch's tree only; the cross builds run `--without-ensurepip`.
- **The build stages keep it too**, for the `cp3XYt` wheel builds: toolchain, media and
  android carry the build arch's interpreter at `/opt/python-freethreaded` and
  `/usr/local/bin/python3.15t`, and each `CROSS_TARGETS` arch's tree under
  `/opt/python-cross-ft/`. The media stage builds its twins with it
  ([§ The free-threaded wheels](#the-free-threaded-wheels)).
- **Each stage checks it.**
  - `build_python.sh` fails a cross tree without `_ssl`, `_hashlib`, `_sqlite3`, `zlib`,
    `_bz2`, `_lzma` or `_ctypes`.
  - `smoke-toolchain.sh` runs the twin and checks every staged arch's tree.
  - The package stage stops when the COPY'd interpreter is missing, does not report
    `PYTHON_VERSION` with the GIL off, or cannot import ssl, sqlite3, ctypes, zlib, lzma
    and bz2.
  - The `free-threaded-python` contract row checks the same on the shipped image, and
    that `sysconfig`'s prefix is `/opt/python-freethreaded`, which tells the source build
    from a python-build-standalone one.
- **Its sysconfig names only tools the image runs.** A cross arch's tree (arm64, riscv64)
  records the toolchain stage's `/opt/gcc-<ver>/bin/<triplet>-ar`, and the target image's GCC
  prefix has no `ar`: on riscv64, pillow's `cp314t` build died with exit 127 (measured 2026-10-20
  in `:latest`; arm64's `aarch64-linux-gnu-ar` is missing the same way). The torch stage runs `06-packaging/free-threaded-sysconfig-tools.py fix`, which
  points every compiler tool (`CC`, `CXX`, `AR`, the link commands) that does not exist at the
  same name on `PATH` (`riscv64-linux-gnu-ar`, from binutils), in the sysconfig data, its JSON
  twin and the config `Makefile`, then fails the build if any tool still does not run. Test:
  `test-free-threaded-sysconfig-tools.sh`.

### The free-threaded wheels

Every wheel the media stage builds for a package whose own code declares free-threading
support also ships as a proved free-threaded (`cp3XYt`) twin, in a store of its own: `/opt/wheels-free-threaded`
(owner request 2026-10-07; no version in the name since 2026-10-12, so a Python upgrade renames nothing). That holds for the cross-built arches too, arm64 and riscv64, since
2026-10-09 in source (CON75, CON79 1b). The GIL wheels are built exactly as before.

The rules for the twins:

- `03-media/free-threaded-twins.txt` decides, row by row against a `versions.env` pin, so a bump
  re-reads the evidence. It is the one table both lanes read (`ft_wheel_table`, Windows'
  `Get-FreeThreadedTwinTable`), so never copy a row into either reader.
- A wheel the table does not classify fails a native media build.
- Never install a twin into a GIL venv, and keep the library and its table mounted per file,
  outside `01-core` and `runtime/`.

- **Which packages.** One table decides, `linux/scripts/03-media/free-threaded-twins.txt`, and
  both lanes read that file: `ft_wheel_table` here, `Get-FreeThreadedTwinTable` on Windows, so
  their verdicts cannot differ. Each row names the `versions.env` pin its evidence was read at,
  and `test-free-threaded-wheels.sh` fails when that pin moves, so a bump re-reads the evidence.
  The media RUNs that build or store a twin mount it beside `free-threaded-wheels.sh`, and a
  missing table stops them rather than reading every package as unclassified.

  | Package | Verdict | Evidence, at the pinned tag |
  | --- | --- | --- |
  | `onnxruntime` (every flavour) | twin | `PYBIND11_MODULE(..., py::mod_gil_not_used())`, pybind11 v3.0.2 |
  | `av` (PyAV) | twin | `setup.py`: `"freethreading_compatible": True` |
  | `apache-tvm-ffi` | twin | `core.pyx`: `# cython: freethreading_compatible = True` |
  | `iree-base-runtime` | twin | `nanobind_add_module(... FREE_THREADED ...)` |
  | `iree-base-compiler` | twin | MLIR's `nanobind_add_module(... FREE_THREADED ...)` |
  | `torch` | twin while `FT_TORCH_TWIN=1` | `torch/csrc/Module.cpp`: `PyUnstable_Module_SetGIL(module, Py_MOD_GIL_NOT_USED)`; the chain builds torch on riscv64 and for the amd64 rocm image |
  | `numpy` | twin while `FT_TORCH_TWIN=1` | `multiarraymodule.c`: `{Py_mod_gil, Py_MOD_GIL_NOT_USED}`; no chain build ships a numpy wheel, so the row only classifies one |
  | `apache-tvm` | none needed | `wheel.py-api = "py3"`: its one `py3` wheel installs on `3.15t` |
  | `torchvision` | none needed | `setup.py`: `bdist_wheel` tags `py3-none` and both extensions build with `py_limited_api=True`, one wheel for every CPython |
  | `onnxruntime-genai`, `ai-edge-litert`, `hailort` | GIL only | no free-threading marker |
  | libcamera's pycamera, OpenCV's `cv2` | GIL only | no marker, and they ship in the tree, not as wheels |

- **A knob row.** `twin:<KNOB>` names a `versions.env` switch: the row is a twin only while
  that key is `1`. `FT_TORCH_TWIN=1` is the default, and `Dockerfile.media` takes it in the
  app-wheelhouse RUN, which builds the twin, and in the final RUN, whose store check expects
  it. On Windows only the rocm image has one. It ships the torch twin in its free-threaded store while the knob is on
  (an owner decision, [windows-rocm.md](windows-rocm.md#the-free-threaded-torch-twin)).
- **How a twin is built.** Each build runs a second pass on a `3.15t` venv whose build
  executors are pinned to the GIL build venv's own versions, in the GIL pass's tree, so
  only what sees Python rebuilds. Measured in `:latest` on 32 cores (2026-10-07):

  | Package | Twin pass, cold compiler cache | Warm | What the twin pass rebuilds |
  | --- | --- | --- | --- |
  | ONNX Runtime CPU (GIL pass: 760 s at `-j11`) | 97 s | 11-40 s | 539 of 3206 objects, every target whose compile line carries the Python and NumPy include dirs; of the wheel's four libraries only `onnxruntime_pybind11_state.so` differs |
  | ONNX Runtime CUDA, `:latest-nvidia` (GIL RUN: 12 672 s, 578 CUDA objects) | 192 s | 32 s | no CUDA object; the C++ targets that see Python, from the compiler cache |
  | ONNX Runtime MIGraphX, `:latest-rocm` (GIL RUN: 1311 s, 590 HIP objects) | | 57 s | no HIP object; 106 C++ objects |
  | PyAV | 28 s | 14 s | all 50 extensions, re-Cythonized because the fresh venv's Cython includes are newer: all of PyAV sees Python |
  | apache-tvm-ffi | 29 s | | all 34 steps: scikit-build-core's reconfigure rebuilds the small C++ core too |
  | IREE compiler and runtime (GIL pass: 55 s configure, 2334 s build at `-j16`) | 25 s | | 58 of 5452 objects, the bindings alone (below) |

  The GPU rows are chain runs, not the 32-core measurement: nvidia 20261010-125556 (first) and
  20261010-202726 (warm), rocm 20261009-152508. Each GPU build hands the pass its own
  `BUILD_ARGS` and build dir, and the pass appends only `Python_EXECUTABLE`, as the last define. No GPU script passes a Python include dir, so FindPython
  re-resolves the `3.15t` headers, NumPy include and SOABI in the warm cache (CMake 4.4.4, checked
  on a scratch project). A carried GIL `Python_INCLUDE_DIR` would survive that reconfigure, which
  is the riscv64 torch twin's bug below. `test-free-threaded-wheels.sh` holds both GPU flavours
  to that.
  The IREE row is from a cold compiler cache, the full in-tree LLVM, and a settled GIL tree.
  The runtime-only tree, before the settle, took 130 s at `-j4` and recompiled 464 of its 723
  objects.
  - **Why the GIL tree configures twice.** IREE's first configure leaves `IREE_HAVE_LIBBACKTRACE`
    unset and a second one sets it
    ([linux-cross-builds.md § IREE](linux-cross-builds.md#iree-linux-lane)). On an unsettled
    compiler tree the twin's reconfigure would change 1272 compile lines, 757 of them compiler
    sources, and relink the 339 MB `libIREECompiler.so`. The GIL pass therefore configures twice
    (17 s more), and the twin's reconfigure (11 s) then changes only what sees Python.
  - **What the twin pass rebuilds.** 27 IREE compiler binding objects, 20 runtime binding
    objects and 11 MLIR Python objects. It then relinks nanobind's free-threaded libraries,
    `libMLIRPythonSupport-mlir.so` and the 15 modules.
  - **What differs from the GIL wheels.** The extension modules, `libMLIRPythonSupport-mlir.so`,
    and nanobind's library (`libnanobind-mlir.so` in the GIL wheel, `libnanobind-ft-mlir.so` in
    the twin), plus `WHEEL` and `RECORD`. Everything else is byte-identical, including
    `libIREECompiler.so` and the ten runtime tools.

- **How a cross twin is built.** The amd64 build host's own `3.15t` (`/opt/python-freethreaded`)
  runs the build tooling, and `ft_target_resolve` reads the target's tree, which the toolchain
  stages at `/opt/python-cross-ft/<arch>` (CON66). That gives the target's headers, its
  `libpython3.15t.so`, its `EXT_SUFFIX` (`.cpython-315t-riscv64-linux-gnu.so`, read from the
  tree's `_sysconfigdata_t_*.py` without running it) and the wheel platform (`linux_riscv64`).
  `ft_target_env` then points the build's sysconfig at a private copy of that file, the way the
  GIL cross pass points it at the target's GIL one:
  - PyAV compiles against the target headers with that suffix.
  - tvm-ffi's scikit-build-core reruns in the cross pass's build dir.
  - IREE reconfigures its runtime tree with the target `3.15t` include dir and library.
  - ORT passes `Python_INCLUDE_DIR` to `build.sh`.
  - The riscv64 torch reruns its warm scikit-build tree with the target `3.15t` on the
    command line, where the toolchain file's cache entries cannot reach. Its `CMAKE_ARGS` are
    built afresh rather than appended to the GIL pass's: that pass's `-DPYTHON_INCLUDE_DIR` heads
    `torch_python`'s include path, so a twin that kept it compiled against the GIL `pyconfig.h`.
    That twin's `libtorch_python.so` was byte-identical to the GIL wheel's, and it segfaulted in
    `dlopen` under the target `3.14t` (2026-10-10). The fixed pass takes about 240 s warm, and its
    `libtorch_python.so` imports `_Py_DecRefShared` and `PyUnstable_Module_SetGIL`.

  A cross build that is missing the target tree fails its twin, rather than skipping it.
- **How a twin is proved.** Before it is stored, `ft_soabi_gate` wants a `cp3XY-cp3XYt` name
  whose platform tag names the suffix's machine, and the free-threaded SOABI on every
  version-tagged module. A cross build gates against the target's suffix. Natively, a fresh
  `3.15t` venv takes the wheel alone, where `free-threaded-wheel.py prove` loads every compiled
  module and fails when the GIL comes back on. A cross twin is unpacked instead and proved by
  the target's own `3.15t` under qemu-user (`ft_prove_wheel_on_target`): `-L` names the root
  holding the target's loader, and the target tree's `lib` leads `LD_LIBRARY_PATH`. A bare `.so` counts as a module only when it exports
  `PyInit_<name>`, so ORT's bundled `libonnxruntime_providers_shared.so` is not loaded as one.
  Before a module loads, its enclosing package is imported. A package whose body cannot run in a
  `--no-deps` venv is registered unrun instead, as an import in progress leaves it: `torch._C`'s
  init imports `torch`, whose body needs `typing_extensions`. numpy's test modules need the real
  `numpy`, which is why the import is tried first.
  A proof never fails with an empty reason. `faulthandler` prints a segfault's stack, the verdict
  names the exit status or signal, and `FT_PROVE_TRACE` names the module that was loading.
  A twin that fails any of it fails its RUN; inside TVM's best-effort build that withdraws
  TVM, as any failure there does.
- **How the stores stay apart.** `collect-artifacts.sh` moves the twins into `FT_WHEELS_DIR`
  only, and the ORT twin gets its own manifest, `ort-provenance-free-threaded.sha256`.
  `verify-wheels.sh` is ABI-exact on both stores: a `cp3XYt` wheel or module in `/opt/wheels`
  fails it, and so does anything but `cp3XY-cp3XYt` in the twin store. The final RUN then
  repairs and verifies the twins with `--free-threaded`, and `free-threaded-store.sh` proves
  them again on the repaired bytes. A cross build proves them under qemu-user again. A build,
  native or cross, fails there when the store is not exactly one twin per GIL wheel the table
  expects a twin of, or when a GIL wheel has no row. It writes `free-threaded-store.txt`: the
  build mode, each twin, one `want <family>` line per family it expects, and one line per package
  without one, with its reason.
- **What ships.** `Dockerfile.torch` copies `/opt/wheels-free-threaded` into `:latest`, late, so a
  new twin re-keys no venv layer, and the export delivery seals it with `/opt/wheels`. Nothing
  installs a twin: an X.Yt venv takes them with `uv pip install /opt/wheels-free-threaded/<wheel>`.
  The image names the store in `PYTHON_WHEELS_FREE_THREADED`, as Windows' does since CON91 (its
  older images set `PYTHON_WHEELS_CP314T`, which every reader still takes), and `uv_reconcile_chain_ort` gives an X.Yt
  venv's ONNX Runtime from it
  ([`python-ci.md` § Trap 3](python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi)).
- **How the shipped image proves it.** The runtime smoke's `FT-STORE` gate
  (`06-packaging/check-free-threaded-wheels.sh`) wants the store, its record and that variable
  on every arch.
  On every arch, native or cross-built, the store holds exactly the twin families of
  `/opt/venv` that the record wants, the installed ORT flavour's own twin included. Each twin
  loads every compiled module on `/usr/local/bin/python3.15t` with the GIL off, under QEMU on
  a foreign arch. A `/opt/venv` package whose family the record does not want gets an `OK`
  line naming it: PyPI's torch on amd64 and arm64, and PyPI's IREE compiler on a cross arch,
  whose chain builds the IREE runtime only.
  The GPU images pass it with both ORT twins: `:latest-nvidia` (2026-10-11, index
  sha256:810f36b3) proves `onnxruntime_gpu` and `onnxruntime_dnnl`, `:latest-rocm` (2026-10-09,
  index sha256:a5d68fbe) `onnxruntime_migraphx` and `onnxruntime_dnnl`, and the ORT census
  grades each twin's members against the flavour's `ort-provenance-free-threaded.sha256`.
- **Not covered yet.** The cross twins are in source since 2026-10-09 and unproved until a
  chain publishes them. Proved so far without a chain: PyAV 19.0.1's twin, cross-built against
  the published riscv64 image's FFmpeg and `3.14t` tree. All 50 modules loaded with the GIL off
  on riscv64 under QEMU, through `FT-STORE`'s own probe and verdict. A minimal C module went
  through `ft_store_twin` the same way, and its `Py_mod_gil`-less control was refused. Windows
  builds no twin of a knob row. The IREE compiler twin was proved locally in
  `:latest` amd64 on 2026-10-07, but not yet in a chain:
  - `prove` loaded its 14 compiled modules with the GIL off.
  - A 3.14t venv parsed MLIR in-process, compiled an `add` function to a VMFB and ran it on
    `local-task` from 8 threads.
  - `iree-compile` and `iree-run-module` ran from the twins.

### Offline free-threaded probe dependencies

The normal ORT factory import initializes NumPy. Its generic compiled-module declaration probe
does not execute that full import. The prepared runtime layer therefore stages NumPy separately
in `/opt/ft-probe-deps`; it does not change `/opt/wheels-free-threaded` or its exact family set.
`build-free-threaded-probe-deps.sh` reads `PY_NUMPY_VERSION` and the Python pin. Its companion
`free-threaded-probe-deps.py` requires the matching `free-threaded-probe-deps.json` lock and a
running target FT interpreter with the GIL off. Copy all three files together.

AMD64 and ARM64 retain their exact official wheels. RISC-V retains the verified original sdist
and builds its wheel on the target interpreter, including under QEMU. uv leaves its sdist tree in its
output directory. So it builds beside the pool, and only the wheel moves in. The dedicated per-arch
BuildKit cache retains the wheel and receipt; every reuse rechecks input/output hashes and runs
a normal NumPy import in a fresh offline venv with the GIL checked before and after. Source builds
use the shared compiler-cache launcher, report its statistics to stderr and drain the shared S3
layer. No cache-size or GC policy changes are part of this layer.

The receipt binds the upstream URL/hash, NumPy version, Python FT tag, architecture and exact
wheel hash. Validation also checks wheel metadata, the original license, ELF class/byte order
and machine, and refuses extra files or symlinks. ELF headers do not prove a complete loader
closure, and the receipt trusts the image builder for the source-to-wheel relation. The wheel
retains its complete bundled notices; the curated NumPy entry does not enumerate its transitive
native library licenses.

`FT-STORE` installs only that checked wheel into its disposable venv with `--offline --no-index
--no-deps`, before the existing module and full ORT factory controls. A failed dependency install
emits `FTS NOINSTALL` and fails the verdict. Source-level fixtures prove refusal and dispatch;
they do not establish RISC-V execution, the final image matrix, GPU availability or inference.

## The Windows image ships lavapipe

The Windows amd64 image and the arm64 bundle carry Mesa's lavapipe — a CPU Vulkan
device, the only software one that also runs the ray-tracing goldens — with the
target arch's Khronos loader and `vulkaninfo.exe`, all SHA256-pinned, in
`C:\runtime\lavapipe` (CON50). Since lavapipe 26.3.0 neither the image nor the
host installer sets `LP_NATIVE_VECTOR_WIDTH`: Mesa 26.3 deleted the BVH sort that
needed 8-lane subgroups (`ebcfbe60`), so each arch runs its native width, 128 bits
on arm64, and the smoke gate fails an image that sets it. The amd64 image registers the ICD in HKLM at build time — a container
process is elevated, and the loader ignores `VK_DRIVER_FILES` there. The arm64
bundle cannot register it while it is packed, so the device needs the one-time
HKLM registration the bundle README names; `Test-Arm64Bundle.ps1` runs
`vulkaninfo --summary` and fails a device without the llvmpipe device.
`:winamd64` carries the device since the 2026-10-04 republish (the smoke lists
llvmpipe); the `:winarm64` bundle is published and its device gate lists llvmpipe (12/12 on the Snapdragon X).

## The Windows image compiles with clang-cl and links with lld-link

A Windows build that names no compiler gets LLVM's: the image sets `CC` and `CXX` to `clang-cl`
and `CC_LD` and `CXX_LD` to `lld-link`. CMake then picks `lld-link` and `llvm-lib` from beside
clang-cl, meson and cc-rs follow `CC`, and cargo links with `lld-link`. The smoke gate configures a
CMake project with no compiler named and fails unless it gets clang-cl, lld-link and a binary
without MSVC's Rich header. MSVC stays for its headers, libraries and the Visual Studio generator,
which ignores `CC`. Which build names which tool:
[windows-cross-builds.md](windows-cross-builds.md#clang-cl-everywhere).

## Native DLL provenance

Windows images carry manifests that tie shipped DLLs to their source and original license texts:

| Manifest | Root | Covers |
| --- | --- | --- |
| `C:\runtime\share\native-provenance\gstreamer.json` | `C:\runtime` | Every DLL meson installed for GStreamer, OpenSSL, and the gst-plugins-rs contract plugins |
| `%ONNX_ROOT%\provenance\directml.json` | `%ONNX_ROOT%` | `bin\DirectML.dll`, compared with the pinned nuget |
| `%ONNX_ROOT%\provenance\onednn.json` | `%ONNX_ROOT%` | `bin\dnnl.dll` for the DNNL EP (amd64), with the oneDNN clone's commit and origin |
| `C:\runtime\cuda-runtime\provenance.json` | `C:\runtime\cuda-runtime` | The flattened CUDA and cuDNN DLLs, on nvidia images |
| `%FFMPEG_ROOT%\provenance\ffmpeg.json` | `%FFMPEG_ROOT%` | FFmpeg's DLLs and tools, with the GPL texts and the source offer below |

Each entry has `file`, `sha256`, `source` (`name`, `version`, `url`, and a hash or revision when known) and `notices`
(`path`, `sha256`). Paths are relative to the root. Check one with `Assert-NativeProvenanceManifest` from
`WindowsNativeProvenance.Common.psm1`, and a package's import closure with `Get-NativeClosureGap`.

A manifest records where bytes came from and proves they are unchanged. It does not cover code a Rust plugin links
statically, decide whether a license suits your distribution, or prove GPU inference. The NVIDIA display driver is
a host dependency and is not listed.

The CUDA runtime ships only names on Attachment A of the CUDA EULA or in cuDNN's terms. `nvfatbin_130_0.dll` is not on
that list, so it left the image; `Copy-CudaRuntime.ps1` fails on any new unlisted DLL.

ONNX Runtime's provider DLLs now sit in `%ONNX_ROOT%\bin` beside `onnxruntime.dll`, where the core loads them from.
Nothing under `%ONNX_ROOT%\lib` is a provider DLL any more. Import libraries stay there.

GStreamer inference pipelines use `onnxinference`, `tfliteinference` and the tensor decoders. NNStreamer's `tensor_filter`,
`tensor_transform` and `tensor_decoder` are not in these images, and GStreamer has no `onnxruntime` element.

`onnxinference` refuses a model without a `<model>.modelinfo` file beside it (`Failed to load modelinfo`). Each section names one
tensor, with `type`, `dims` and `dir` matching the model. GStreamer's `modelinfo-helper` in gst-devtools writes one.
Windows images before this fix failed every session with a garbled path, whatever the model.

### The FFmpeg source offer

The Windows FFmpeg is GPLv3: it is configured with `--enable-gpl --enable-version3` and links x264 and x265 (and the
BSD dav1d and MIT libvpl) statically. Its build ships what a package needs to carry it (owner decision):

- `%FFMPEG_ROOT%\licenses\{ffmpeg,x264,x265,dav1d,libvpl}\`: the licence texts from the top of each exact source tree; libvpl's folder also holds its `third-party-programs.txt`.
- `%FFMPEG_ROOT%\share\sources\ffmpeg\`: the exact archive each was built from, `build\` with the two build
  scripts and the FFmpeg patches, `sources.json` (name, version, revision, URL, file, SHA-256) and
  `SOURCE-OFFER.txt`, the same list for a reader.
- `ffmpeg.json`: every `bin` DLL and tool, with all of the above as its notices.

x264 is a clone, so its archive is `git archive` of the pinned commit. `Publish-NativeSourceOffer`
(`WindowsSourceOffer.Build.psm1`) writes it; `Get-NativeSourceOfferFinding` checks it, and the smoke gate runs that
check. The prebuilt BtbN fallback (`FFMPEG_ALLOW_PREBUILT=1`) writes no offer, so the gate refuses that image.
FFmpeg's archive is pinned on both lanes. Each hashes the tag's GitHub archive by its decompressed stream against
`FFMPEG_SHA256`, because GitHub may re-gzip the same tar. Linux's git fallback must land on `FFMPEG_TAG_COMMIT`.
Renovate moves the tag and `spec_ffmpeg_tag_commit` the other two
([what one call moves](dependency-pins-and-lockfiles.md#what-one-call-does-not-move)).
Whether GPL parts may sit beside the MSVC runtime is still open.

A package that carries the DLLs carries the texts and the offer, and its release the archives.
`Copy-NativeSourceOffer` (`WindowsSourceOffer.Common.psm1`) copies, for each owner DLL a bundle holds, every notice of
its manifest entry. Licence texts keep `licenses\<component>\`; the two offer files go to `licenses\<owner>-source\`.
`Assert-PackageSourceOffer` then compares each one in the finished ZIP, MSIX or MSI with the image's bytes. An image
that predates the offer has no manifest: both print a warning and pass, so a consumer is not red before the rebuild.
The smoke gate makes every newer image carry the manifest, so the warning cannot hide a lost offer.
`Export-NativeSourceArchive` then copies the archives, build scripts and patches to the package folder's
`source-offer/`, each checked against its SHA-256. The release attaches them
([collecting the release files](branch-and-release-strategy.md#collecting-the-release-files)).

## The CUDA plugin EP

`:latest-nvidia`'s CUDA EP is ORT 1.31's plugin build of the same code
([linux-accelerator-images.md](linux-accelerator-images.md#the-cuda-plugin-ep)): the module keeps its
name, `/usr/local/lib/onnxruntime-gpu/lib/libonnxruntime_providers_cuda.so`, and the
`onnxruntime-gpu` wheel in `/opt/venv` registers it on import, so Python's
`providers=["CUDAExecutionProvider"]` is unchanged. A C++ or Rust consumer registers that path under
the name `CUDAExecutionProvider` once per process before it creates a session
(`Ort::Env::RegisterExecutionProviderLibrary`; in Rust `Environment::register_ep_library`, `ort` 2.0.0-rc.15);
the legacy `OrtSessionOptionsAppendExecutionProvider_CUDA` bridge is gone with `GetProvider`.

## NVIDIA's plugin TensorRT EP

`:latest-nvidia` ships NVIDIA's standalone TensorRT plugin EP
([linux-accelerator-images.md](linux-accelerator-images.md#the-plugin-tensorrt-ep)) and names it:

| Variable | Linux (`linux/Dockerfile.package`, nvidia variant with `ENABLE_TENSORRT`) |
|---|---|
| `ORT_TENSORRT_EP_ROOT` | `/usr/local/lib/onnxruntime-ep-tensorrt`; empty in every other image |

Load `${ORT_TENSORRT_EP_ROOT}/lib/libonnxruntime_ep_tensorrt.so` as
`TensorRTPluginExecutionProvider`, the way [AMD's plugin MIGraphX EP](#amds-plugin-migraphx-ep)
shows. The in-tree `TensorrtExecutionProvider` left the GPU prefix and the wheel on
2026-11-08; under TensorRT ≥ 11.4 the FP16/INT8/BF16 options are ignored. The Python app bundles
do not carry it: it is an image-root module a consumer registers by path.

## ONNX Runtime loader evidence

`shared/python/verify_ort_loader_trace.py` checks glibc `LD_DEBUG=libs` output from
the actual package launch. Its profile mode preserves the profile bytes in a private
temporary file, requires the canonical `verify_ort_profile.py` provider verdict and
two complete sequential runs by default, then selects exactly `TRACE_PREFIX.PID`.
Every selected ORT or plugin init record in that trace must carry the profile's
process ID and belong to the caller's expected package directory, including duplicates.
An internal HIP probe can fork before loading its runtime and write unrelated library
records under its child PID into that same trace. Those records do not supply required
ORT/plugin evidence. A selected core or plugin under a foreign or malformed PID still
fails, even when a correct parent record also exists.

```sh
python3 -I shared/python/verify_ort_loader_trace.py \
  --trace-prefix evidence/loader --runtime-root /absolute/bundle/lib \
  --profile evidence/migraphx-profile.json --device migraphx-plugin \
  --plugin libmigraphx-ep.so
```

For AppImages, supply the extraction parent as `--runtime-root` and the relative
payload directory, such as `--appimage-subdir usr/lib/oxidant/lib`. The extraction
directory must be `appimage_extracted_` followed by exactly 32 lowercase hex digits.
Canonical CLI roots, malformed trace paths, missing libraries and linked trace files fail.
Parent segments in a traced path, such as `/usr/bin/../lib/accelerantgine/libonnxruntime.so.1`,
require explicit `--resolve-root /usr/lib/accelerantgine` while those files still exist.
The normalized lexical parent must match the expected package directory, and the original
path must resolve strictly to a file inside that real root. A symlink before `..` can change
the actual destination, so lexical normalization alone is insufficient. Without live resolution,
parent segments remain refused. Repeated separators, dot components and backslashes stay invalid;
receipts retain each original trace path rather than replacing the evidence with a normalized copy.

Copy `verify_ort_profile.py` beside the new CLI when using profile mode. The Python
API `verify_loader_traces` also accepts a caller-owned directory regex for archived
evidence layouts. Calls without a profile aggregate traces and make no inference
claim. Even a profile-bound success proves paths and process association: it does
not authenticate the traces, compare library bytes, establish a single ORT session,
prove a clean host or close the source/licence inventory. Preserve finished-package
byte proofs and the original profile/trace evidence separately.

## AMD's plugin MIGraphX EP

`:latest-rocm` ships AMD's plugin MIGraphX execution provider, its only MIGraphX EP since 2026-11-08, and names it.
`:winamd64-rocm` ships the same plugin beside DirectML under the same variable:

| | Linux (`linux/Dockerfile.package`, rocm variant only) | Windows (`windows/Dockerfile.rocm-migraphx`, rocm lane only) |
|---|---|---|
| `ORT_AMDGPU_EP_ROOT` | `/usr/local/lib/onnxruntime-ep-amdgpu`; empty in every other variant | `C:\runtime\lib\onnxruntime-ep-amdgpu`; unset in every other image and with `-NoRocmSpikes` |
| Module | `${ORT_AMDGPU_EP_ROOT}/lib/libmigraphx-ep.so` | `%ORT_AMDGPU_EP_ROOT%\migraphx-ep.dll`, at the root, not under `lib\` |
| Notices | `licenses/`, `provenance.txt` | `LICENSE`, `licenses\` (the seeds and `AMDMIGraphX\`), `provenance.txt` |

The Windows root also holds the module's load closure. The smoke gate fails an image that breaks the row
([windows-rocm.md](windows-rocm.md#the-plugin-eps-consumer-contract)). Register the module once per process. Then
select the device it reports. The EP's name is the name you register, `MIGraphX` in the shared helpers:

- Python (`onnxruntime` 1.31): `ort.register_execution_provider_library("MIGraphX", path)`, then
  `so.add_provider_for_devices([d for d in ort.get_ep_devices() if d.ep_name == "MIGraphX"], {})`.
- C++: `Ort::Env::RegisterExecutionProviderLibrary("MIGraphX", path)`, then
  `SessionOptions::AppendExecutionProvider_V2` with the matching `OrtEpDevice`.
- Rust (`ort` 2.0.0-rc.15): the one `Environment` that `ort::init_from(dylib)?.build()?` returns, kept alive by the
  consumer (`ort` holds only a weak reference) and passed to every `Session::builder(&env)`:
  `env.register_ep_library("MIGraphX", path)`, then the device
  from `Environment::devices()` whose `ep()` is `"MIGraphX"`, appended with `SessionBuilder::with_devices` (its
  option keys need the `MIGraphX.` prefix; a key without it is dropped) or the raw
  `SessionOptionsAppendExecutionProvider_V2`. The crate has no `register_execution_provider_library`.

Read in the plugin's source at `ORT_AMDGPU_EP_COMMIT`, not run on a card: it takes exactly one device, the card is
chosen by the option `device_id`, and an option it does not list (`migraphx_mem_limit` among them) fails the
session. A profile of such a session names its nodes `MIGraphX`, which `verify_ort_profile.py --device migraphx`
requires.

`MIGraphXExecutionProvider` no longer exists in the image: the built-in provider was unmaintained
upstream and bound a strided partition output onto ORT's dense buffer on MIGraphX ≤ 2.18
([failure-modes](linux-cross-failures.md#a-linux-amd-package-returns-fewer-drifting-detections-on-migraphx)); the plugin
refuses that case loudly and supports every op MIGraphX parses. The rocm image's ORT is the CPU build
(`onnxruntime`, not `onnxruntime-migraphx`). Do not use `get_available_providers()` to discover an
unregistered plugin; register its module and select a matching device. The reported available list
may also include a plugin after registration, so it is not a proof of session activation. A Python app bundle built from the image carries the module
beside the chain ORT as `onnxruntime/capi/libmigraphx-ep.so`, and its self-test reports it under
`registered_plugin_eps` ([python-app-bundles.md](python-app-bundles.md#linux-gpu-bundles)). A native package that
carries the module beside the chain core leaves it unpatched and states its launcher's library path to the bundle
census ([Prove your bundle ships the image's ONNX Runtime](#prove-your-bundle-ships-the-images-onnx-runtime)).
Either package resolves the module in the order under [Which module a package loads](#which-module-a-package-loads),
and carries the root's licence texts and provenance beside it (`stage_plugin_ep_notices`,
[third-party-licenses.md](third-party-licenses.md#a-plugin-eps-own-texts)).
Why and how it is built:
[linux-accelerator-images.md](linux-accelerator-images.md#amds-plugin-migraphx-ep); the move per consumer is
BACKLOG CON231 step 2.

The shared Python owner is `shared/python/ort_plugin_eps.py`, declared as the exact
`ort-plugin-registration-python` asset. Give its consumer-manifest row a path inside
the installed application package, then import that copy. The runtime-binding protocol
keeps its library argument positional-only and marks the unused declaration with an
underscore prefix, so strict dead-code checks can grade the shared copy without an exception.
`register_plugin_library` uses the supplied ORT binding, not an implicit import; only a successful native call
enters its locked per-binding cache. A missing advertised root or module is fatal,
while an absent advertisement and absent bundled module leave CPU use untouched.
`registered_plugin_names` reports those successful calls. `select_plugin_device`
registers first and selects the requested matching device from fresh `get_ep_devices()`
results; pass that device to `SessionOptions.add_provider_for_devices`. Both take `reuse_existing=True`, as
the native helper does. A device another library already listed is then used without
registering again. It is never reported as this helper's registration. Omit the
`providers` argument of `InferenceSession` (or pass `None`): a nonempty constructor
provider list overrides providers already attached through session options. The
[Python session implementation](https://github.com/microsoft/onnxruntime/blob/main/onnxruntime/python/onnxruntime_inference_collection.py)
warns about this precedence. MIGraphX registration itself queries HIP devices, so a
GPU-less CPU path must not claim successful registration merely from module presence.

The native owner is `shared/native/ort_plugin_eps.hpp`, the exact
`ort-plugin-registration-native` asset. Include the owning runtime's C API header and
instantiate `PluginRegistry<OrtApi>` with that API table and its `OrtEnv`. Every caller
of the same environment shares one registry; retain both API and environment for its
whole lifetime. Keep session ownership alive until before that environment is released.
It returns failure text and consumes failed statuses instead of entering aborting
`ORT_NO_EXCEPTIONS` C++ wrappers. Without an advertised root it resolves the loaded
core from an address in that supplied API, then finds a bundled module beside it;
callers may supply an explicit absolute bundle directory. An advertised image root
still wins. Missing optional modules and dangling bundle links remain distinct; fallback
compares the queried file-status enum, allowing exact mirrors under conservative consumer
filesystem guards. Registration and V2 attachment
are separate from session creation and real operator placement. The compiled fake API
suite proves policy, and a real-header object checks signatures; neither proves a new
runtime image, packaged inference or Windows loading.

An append that must coexist with another library's registration can pass `true` as
the final `reuse_existing` argument to `append_provider`. The default append and
explicit `register_library` still require native registration. The opt-in validates
the module and any registry-owned name/path binding first, then attaches the selected
matching device already offered by the same environment without registering twice.
Enumeration and append failures remain fatal. Such devices do not enter
`registered_libraries()`: reuse neither authenticates the external factory's module
nor proves inference, and it does not coordinate external unregistration.

`test-ort-plugin-native-mutation-controls.sh` compiles and links every external-device
mutation before requiring a policy assertion or a lower independent check count.
Compiler warnings, link failures, crashes and malformed reports cannot satisfy that
control. Its own negative controls reject those outcomes and an unchanged passing
fixture. The ordinary native suite stays separate so a failing compiler cannot mask
a registration-policy test; both suites share the fixture compiler and result parser.
Object compilation and linking are separate, allowing the supplied compiler cache
to store compilation results. These fake API fixtures do not prove ORT ABI or GPU use.

The Rust policy owner is `shared/rust/ort_plugin_eps.rs`, the exact
`ort-plugin-registration-rust` asset. Its adapter receives the owning environment, returns
explicit enumeration failures and attaches the selected matching device with plain options.
The pinned crate's `Environment::devices()` discards `GetEpDevices` errors, so an adapter must
use its typed C API when preserving that error. `register_ep_library` returns a weak handle;
dropping that handle does not unregister the library. Keep one locked registration cache per
environment and never replace a successfully registered name with another canonical path.
`append_provider_reusing_external` attaches a device another library of the process already
registered, as the native helper's `reuse_existing` does. It never records that registration as
its own and keeps an enumeration failure an error; ordinary `append_provider` always registers.
The prepared OxidANT adapter holds a weak environment reference and resolves its bundled module
beside the actual loaded C API owner. Its fake-adapter tests prove policy/concurrency only;
actual crate compilation, runtime teardown and finished-package inference remain separate checks.

`shared/rust/loaded_module.rs` resolves a symbol's owning loaded file on Linux and Windows. Linux preserves filename bytes and spaces, prefers the kernel mapping link and refuses ambiguous escaped newlines in its text fallback. This locates a path; it neither authenticates mapped bytes nor retains a module lifetime. The Dart fixture loads the library relatively, changes cwd, and independently rejects an expected path naming a different existing module.

The exact shared asset rows cover this lookup, Rust worker binding and test companion, C source/header and HIP executable source/header. Consumers declare their own destinations; package transport still needs the corresponding target-native built worker.

The prepared Linux worker transport is `shared/rust/isolated_helper.rs` with
`shared/native/isolated_helper.c` and `.h`. The control-only supervisor owns the fresh
executable's `waitpid`; the parent validates its complete private packet and EOF before
accepting a status collected by another runtime. Keep descriptor closure, parent-death
guards, raw exec failures and timeout kill/reap. The worker runs application work only after
`execve` and exits normally, including runtime teardown. The actual Dart VM fixture covers
external reaping and12 isolated-worker cases. Nine native executable/fake-HIP checks now
preserve cleanup/error exits and a17-byte LSan failure through the actual worker wait; the
controls run before Dart child cleanup. The required real report rejects a compiled early
exit86 without sanitizer teardown; matching status alone cannot pass. The actual probe also
passes under the local engine default seccomp profile. These shared fixture results do not establish Cargo wiring, a real HIP driver,
installed-bridge, package or hardware acceptance. Details and the original negative control:
[child ownership](failure-modes.md#a-native-child-returns-echild-while-running-under-dart).

Repeated registration never silently changes the path behind a name. The helper
coordinates its own calls only; it does not coordinate external unregistration.
Fake-binding and shared-copy tests prove these policies, not native ABI compatibility,
a working driver, operator placement or packaged inference. The consumer integrations
and hardware profile criteria above remain required.

### Which module a package loads

The three shared helpers look for the module in one order. A native package that registers the
plugin with code of its own keeps the same order:

1. `ORT_AMDGPU_EP_ROOT` set and not empty: `${ORT_AMDGPU_EP_ROOT}/lib/libmigraphx-ep.so` and nothing
   else. A relative root, a root that is no directory and a missing module are errors. None of them
   falls back to the packaged copy.
2. Unset or empty: `libmigraphx-ep.so` beside the ORT core the process uses. For a native package
   that is the directory of the library behind its `OrtApi` (the native helper reads it from an address in
   that table). For a Python bundle it is `onnxruntime/capi` of the imported binding.
3. Neither: no module. The Python resolver returns `None`; the C++ registry returns `false` and the
   Rust one an `Err`, both with "MIGraphX plugin is unavailable". Running on the CPU then is the
   caller's choice. A dangling link in step 2 is an error, not an absent module.

`:latest-rocm` sets the variable, and every other variant sets it empty. So a package started inside
the rocm image loads the image's module, not its own. This is the trap `ORT_DYLIB_PATH` sets for the
core, and the fix is the same: start a package check in that image with `ORT_AMDGPU_EP_ROOT=` (empty
reads as unset). The hub's Python bundle self-test does so for every call. A resolver that takes the packaged copy when the root holds no module turns a broken
root into a silent switch of module; use the order above instead.

### Historical OxidANT workspace replay

The preserved 11 November 2026 canonical prepared-workspace run passes 912 tests
in 64 summaries without failed, ignored or filtered cases. It includes required
CPU models, GenAI, GTK, GStreamer, software Vulkan and post-test
ORT/tract/XNNPACK photograph parity, with the normal image entrypoint. Its raw
log SHA256, cleanup and independent container-absence receipts are rechecked.

The newer 955-file prepared package snapshot matches the recorded 953-file
inventory's declared Rust, Cargo, native and shader hashes; 17 documentation,
script and test paths differ. Seven files in the historic source root no longer
match that inventory. Preserve the evidence and do not treat the historic root
as an unchanged current checkout. Recorded Hub-pin integration, fresh-image
execution and actual finished GPU packages still require their own receipts.

## Qualcomm's plugin QNN EP

`:latest` on arm64 ships Qualcomm's plugin QNN execution provider, built from its pinned ORT fork
([qnn-linux.md](qnn-linux.md#the-plugin-ep)); the ORT CPU library carries no in-tree QNN EP since
2026-11-08.

| Variable | Linux (`linux/Dockerfile.package`, arm64 only) |
|---|---|
| `ORT_QNN_EP_ROOT` | `/usr/local/lib/onnxruntime-ep-qnn`; empty on amd64 and riscv64 |

The library is `${ORT_QNN_EP_ROOT}/lib/libonnxruntime_providers_qnn.so`, with the QAIRT backends
(`libQnnHtp.so`, `libQnnGpu.so`, the HTP skels) beside it. Register it under the name
`QNNExecutionProvider`, select the device it reports, and pass plain provider options
(`backend_type`: `htp`, `gpu`; `backend_path` for an explicit backend); run options carry the `qnn.`
prefix (`qnn.perf_mode`). The Python, C++ and Rust calls are the ones under
[AMD's plugin MIGraphX EP](#amds-plugin-migraphx-ep), with this name and root. Windows arm64 ships
the same plugin as `onnxruntime_providers_qnn.dll` under its own `ORT_QNN_EP_ROOT`. The move per
consumer is BACKLOG CON232; nothing in the fleet has run QNN on a Linux device yet.

## Intel's plugin OpenVINO EP

`:latest` and both variants on amd64 ship Intel's plugin OpenVINO execution provider over the chain's
own OpenVINO ([linux-accelerator-images.md](linux-accelerator-images.md#openvino-and-its-onnx-runtime-plugin)).

| Variable | Linux (`linux/Dockerfile.package`, amd64 only) |
|---|---|
| `ORT_OPENVINO_EP_ROOT` | `/usr/local/lib/onnxruntime-ep-openvino`; empty on arm64 and riscv64 |
| `INTEL_OPENVINO_DIR` | `/opt/openvino`; empty on arm64 and riscv64 |

The library is `${ORT_OPENVINO_EP_ROOT}/lib/libonnxruntime_providers_openvino_plugin.so`. Register
it under the name `OpenVINOExecutionProvider` and select the device it reports (CPU, GPU or NPU).
The calls are the ones under [AMD's plugin MIGraphX EP](#amds-plugin-migraphx-ep), with this name
and root. `PKG_CONFIG_PATH` and `CMAKE_PREFIX_PATH` name `/opt/openvino` on amd64, so a C or C++
build finds `openvino.pc` and `OpenVINOConfig.cmake` without a path of its own.

## The ort crate links the chain ONNX Runtime

Both published images set the environment of the Rust `ort` / `ort-sys` crates,
so a Rust build inside them links the chain ONNX Runtime and can never fetch
pyke's prebuilt one (G3 of the
[ONNX Runtime single-source rule](onnxruntime-single-source.md)).

| Variable | Windows (`windows/Dockerfile`, final) | Linux (`linux/Dockerfile.package`, every variant) |
|---|---|---|
| `ORT_LIB_LOCATION` | `$ONNX_ROOT\lib` (holds `onnxruntime.lib`) | `${ONNXRUNTIME_OUTPUT_DIR}/lib` = `/usr/local/lib/onnxruntime-cpu/lib` |
| `ORT_PREFER_DYNAMIC_LINK` | `1` | `1` |
| `ORT_SKIP_DOWNLOAD` | `1` | `1` |
| `ORT_DYLIB_PATH` | `$ONNX_ROOT\bin\onnxruntime.dll` | `${ONNXRUNTIME_OUTPUT_DIR}/lib/libonnxruntime.so` |

Why these four, read from `ort-sys` 2.0.0-rc.15 (the checksum OxidANT's
`Cargo.lock` pins since 2026-11-20; rc.13 read the same) and `ort` 2.0.0-rc.15:
- `build/main.rs:47-67` reads `ORT_LIB_PATH`, then `ORT_LIB_LOCATION`, before the
  download branch (an enabled `pkg-config` feature is tried before both; no consumer enables it). With `ORT_PREFER_DYNAMIC_LINK` set to `1` or `true` the build
  script emits `rustc-link-lib=onnxruntime` from that directory; without it,
  ort-sys tries a static link the chain does not ship.
- The first SET one of `CARGO_NET_OFFLINE`, `ORT_SKIP_DOWNLOAD` and `ORT_OFFLINE`
  decides, and only exactly `1` or `true` skips the download. An empty value is
  set, so an empty `CARGO_NET_OFFLINE` re-arms the download, and an empty
  `ORT_LIB_PATH` still outranks `ORT_LIB_LOCATION`.
- `ort`'s load-dynamic opens `ORT_DYLIB_PATH`, otherwise a bare file name, which on
  Windows reaches `System32\onnxruntime.dll` (Windows ML 1.17) before PATH.
- `ort`'s default features include `download-binaries` (and, in rc.15, `copy-dylibs` and `api-31`).

**What it means for a consumer.**
- An `ort-sys` build in the image links the chain import library, so a shipped
  bundle must carry the chain DLL or `.so` beside the app.
- Keep `ORT_LIB_PATH` unset and never export a falsy `CARGO_NET_OFFLINE`.
- On the Linux GPU variants the variables name the CPU chain build, which is what
  `ld.so` resolves. An NVIDIA consumer points both at `onnxruntime-gpu/lib`, which is
  chain-built too; rocm has no such tree, its MIGraphX EP is the plugin under
  `ORT_AMDGPU_EP_ROOT` over the CPU core. On `:winarm64` they name the aarch64 chain ORT.
- `ORT_DYLIB_PATH` is baked in, so inside the image a program that honours it loads
  the image's copy, not one staged beside its exe. A bundle smoke run inside the
  image should unset it to exercise the staged copy.

**How it is proven on the shipped image.** Windows: Test-Container section 19,
`Get-OrtCrateEnvFinding`, on every lane. Linux: the contract row `ort-crate-env`.
Its probe reports `ORT_LIB_PATH` and `CARGO_NET_OFFLINE` as `<unset>` when they
are not set, and the row passes only with `ORT_LIB_PATH` unset and
`CARGO_NET_OFFLINE` unset, `1` or `true`; a missing line reads as set-but-empty and
fails. Both compare values untrimmed, as ort-sys does. The static half is
`verify-critical-fixes.sh` fix11. Not covered: Rust builds outside the images, and
the live in-image `cargo build -vv` of a scratch ort-sys crate, which is still to
run at the next image build.

### The chain ONNX Runtime wheels

- **Linux:** `/opt/onnxruntime-wheels`, advertised as `ORT_CHAIN_WHEEL_DIR`, holds
  exactly the ORT and GenAI wheels `/opt/venv` was installed from.
  `setup-torch-venv.sh stage_chain_ort_wheels` proves the venv against it at build
  time. The census that proof runs ships at
  `/opt/scripts/03-media/final/ort-venv-census.py`; its command line and output
  lines are a contract that `python_uv.sh` and `setup-torch-venv.sh` read. The free-threaded
  twins of those flavours sit in `/opt/wheels-free-threaded` (`PYTHON_WHEELS_FREE_THREADED`).
- **Windows:** the same wheels sit in `C:\runtime\wheels` (`PYTHON_WHEELS`). The
  census ships at `C:\temp\scripts\ort-venv-census.py`, beside the module copy whose
  `Sync-UvChainOnnxRuntime` runs it; `Build-TorchApp.ps1` reads that staged sibling
  and feeds its source to the app venv's interpreter.
- **Who gets them:** a consumer on the hub's Python CI has its venvs reconciled onto
  them inside our images
  ([`python-ci.md` § Trap 3](python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi)).
  Anyone else calls `uv_reconcile_chain_ort <venv>` or
  `Sync-UvChainOnnxRuntime -VenvPath <venv>`.

### Prove your bundle ships the image's ONNX Runtime

Run the ORT census (G6) inside the image you built in, after staging the runtime
DLLs or `.so` files. The reference is that image's chain ORT.
- Windows: `Import-Module C:\temp\scripts\modules\WindowsOrtProvenance.Common.psm1`,
  then `if (-not (Test-OrtProvenanceTree -Root <bundle>)) { exit 1 }`. `-PassThru`
  returns the census object.
- Linux: `bash third_party/ANTfrastructure/linux/scripts/06-packaging/check-ort-provenance.sh <bundle>`.

Tree mode models a client loader. A DLL's imports resolve from the directory of
the exe that loads it, then System32 (assumed to hold Windows ML's
`onnxruntime.dll`), then PATH, never from the DLL's own directory; a `.pyd` also
searches its own directory first. So ship `onnxruntime.dll` beside the exe, not
beside a plugin. A bundle fails as STALE with an older chain DLL, FOREIGN with a
NuGet, PyPI or pyke ORT (statically linked ones included), and UNRESOLVED when an
importer has no app-local chain copy or a Linux `.so` has neither an `$ORIGIN`
RUNPATH to one nor a stated launcher library path that holds one.

**A Linux module you must not patch.** A package that carries AMD's plugin keeps
`libmigraphx-ep.so` byte for byte the image's (`ort_assert_plugin_module`), so its closure
`--protect`s the module, the module gets no `$ORIGIN` RUNPATH (its own names image paths only), and
the census alone calls its `libonnxruntime.so.1` import UNRESOLVED. Never patch the module and never exempt the finding.
Where the package's launcher puts the chain core's directory on the loader's library path
(`LD_LIBRARY_PATH`, or the bundled loader's `--library-path`), state that path, relative to the
bundle and in the launcher's order, after the step that writes the launcher:

`bash third_party/ANTfrastructure/linux/scripts/06-packaging/check-ort-provenance.sh --library-path lib/glibc:lib <bundle>`

What the import then lands on must still be the chain ORT. The census trusts the path and does
not read the launcher, so the directory that holds the core has to reach the loader on every way
the launcher starts the program. `bundle-loader.sh` hands the loader `<lib>/glibc:<lib>` only
when it starts the program through the bundled loader; on a host whose glibc is new enough it
starts the program with no library path, unless `--external-library-path` or the consumer's own
launcher line exports `LD_LIBRARY_PATH` with `<lib>` first. Without one, the module loads there
only because the process already holds `libonnxruntime.so.1` (`ld.so` matches a loaded SONAME),
which the census does not model and only a load of the module on such a host shows.
`bundle-loader.sh --library-path DIR[:DIR...]` writes stated directories into both paths, and the
closure walker takes the same option. A Python app bundle's builder uses all three for its `capi`,
where the chain core sits beside the module
([python-app-bundles.md](python-app-bundles.md#linux-gpu-bundles)). What the option refuses and how
the probe resolves it: [`cross-build-verification.md` § E](cross-build-verification.md#e-ort-single-source).

## GenAI's library and headers

The text bindings of [`language-ai.md`](language-ai.md) compile against the chain GenAI, never a
download. On Linux it is `/usr/local/lib/onnxruntime-genai`: `lib/libonnxruntime-genai.so`,
`include/ort_genai.h` (C++) and `include/ort_genai_c.h` (C, the Rust
binding's input). llguidance links in statically, so the install has no `libllguidance*`.
On Windows it is `ONNX_GENAI_ROOT`.

**How it is proven.** Since 2026-10-30 the media stage's `onnxruntime-genai` artifact check fails
without the library or either header, and the producer stops when a header is missing
(`test-genai-artifact-gate.sh`). Before, a wheel alone passed and the C header was copied with
`|| true`. Not covered: the stages after media copy the tree without re-checking it, and the
Windows smoke gate only looks for `ort_genai*.h`.

## GTK 4 for gtk4-rs

OxidANT's GTK GUI (`gui_unix`, gtk4-rs 0.11 with `v4_10`) is mandatory since 2026-10-20, so
every Linux image builds and runs it (CON129). Each arch builds against the GTK 4 it already
runs:

| Arch | `gtk4` | The package stage adds |
| --- | --- | --- |
| amd64 | 4.14.5, `/opt/gstreamer`'s own | `libgraphene-1.0-dev`, `libvulkan-dev`: the two `Requires` its `gtk4.pc` lacked |
| arm64 | 4.22.4, Ubuntu's | `libgtk-4-dev` |
| riscv64 | 4.22.4, Ubuntu's | `libgtk-4-dev`; the prefix's GLib 2.86.3 yields to Ubuntu's 2.88.0 |

`gtk4_dev_packages` (`06-packaging/package-image-wiring.sh`) picks the row by whether the
GStreamer prefix ships `libgtk-4.so.1`, so a variant follows its own prefix. amd64 takes no
`libgtk-4-dev`: it would pull back `libgtk-4-1` and the distro GStreamer 1.28 runtime that
`drop_redundant_distro_gtk4` drops (CON21), and `PKG_CONFIG_PATH` and `000-gstreamer.conf`
would still pick the prefix's GTK 4.

- **riscv64's GLib.** GStreamer's riscv64 cross build falls back to its own GLib 2.86.3, and
  the loader took it before Ubuntu's 2.88.0. Ubuntu's GTK 4 then died at start
  (`undefined symbol: g_get_monotonic_time_ns`, and `g_markup_parse_context_get_offset`),
  and PyGObject could not import (*"Typelib file for namespace 'GObject', version '2.0' not
  found"*, in the `:latest` of 2026-10-11 too). `yield_older_prefix_glib` deletes the prefix's
  GLib libraries and `.pc` files when the distro's GLib is newer, so riscv64 runs GStreamer on
  Ubuntu's GLib, as amd64 and arm64 do: 290 plugins, none blacklisted, before and after. A
  prefix GLib as new as the distro's stays; our build wins its soname.
- **`/usr/include/vulkan` exists now** (Ubuntu's 1.4.341, from `libvulkan-dev`, every arch).
  The SDK's headers stay `$VULKAN_SDK/include`; CMake's `FindVulkan` takes those first.
- **The gate.** `verify_gtk4_dev_surface` fails the package stage unless `gtk4` >= 4.10
  resolves with every `Requires` and `ldd -r` resolves its library. Row 9 runs the same
  function as uid 1001 in the shipped image.
- **riscv64 cross lanes need nothing new.** The sysroot's allowlist already carries
  `usr/include`, `usr/lib/riscv64-linux-gnu` and `usr/share/pkgconfig`. The old "breaks cross
  builds" reason was the media stage's `:riscv64` installs into the amd64 build container,
  whose `python3-minimal` postinst cannot run there; the package stage installs on the target
  platform.

Measured on 2026-10-20 in throwaway containers of `:latest` (`b52f8c34`) with these functions
applied, as uid 1001:

| Arch | Build | Run |
| --- | --- | --- |
| amd64 | `cargo build -p kataglyphis_cli --features gui_unix`, 1 min 58 s | `kataglyphis_cli gui` up after 12 s under Xvfb |
| arm64 (QEMU) | `cargo check -p kataglyphis_gui --features gui_unix`, 17 min 53 s | a gtk4-rs window on GTK 4.22.4 |
| riscv64 | `cargo build -p kataglyphis_cli --features gui_unix --target riscv64gc-unknown-linux-gnu` in the amd64 image, against the yielded child's sysroot | `kataglyphis_cli gui` up after 90 s under QEMU and Xvfb; 290 GStreamer plugins, PyGObject imports |

## Browser tests run in Chrome for Testing

`flutter test --platform chrome` needs a browser, and Ubuntu 26.04 ships Chromium as a
snap only. The image ships Google's Chrome for Testing instead (CON50), the build
Playwright also downloads, from Google's own bucket:

| what | where | pin in `versions.env` |
| --- | --- | --- |
| Chrome for Testing (Stable) | `/opt/chrome-for-testing/chrome`, started by `/usr/local/bin/chrome` | `CHROME_FOR_TESTING_VERSION`, a SHA256 per arch |
| chromedriver of the same version | `/usr/local/bin/chromedriver` | `CHROMEDRIVER_LINUX64_SHA256`, `CHROMEDRIVER_LINUX_ARM64_SHA256` |

`CHROME_EXECUTABLE=/usr/local/bin/chrome` on amd64 and arm64. It is **empty on
riscv64**, where Google publishes no build, so a lane runs the browser leg only when
the variable is set:

```bash
if [ -n "${CHROME_EXECUTABLE:-}" ]; then
  flutter test --platform chrome
else
  echo "no browser in this image on $(uname -m); browser tests skipped"
fi
```

A lane that runs the hub's Dart gate gets this by passing `--test-platform chrome` to
`05-frameworks/flutter/flutter_checks.sh` (since 2026-10-05). Where the variable is empty it
runs the tests on the VM instead, so the gate never passes on zero tests.

A test file that reads the checkout with `dart:io` cannot run in a browser. Mark it
`@TestOn('vm')` (or one test `testOn: 'vm'`), and the browser leg skips it while the VM
leg still runs it. Measured on OmniAccelerANT (2026-10-01, the proof image below): 37
tests pass in Chrome, including all four of the native plugin's.
`pinned_artefacts_test.dart` and `settings_asset_paths_test.dart` fail there only for
`dart:io` (*"Unsupported operation: Platform._script"*, *"_Namespace"*), and one
`webrtc_settings_test.dart` case asserts the off-web behaviour.

`06-packaging/install-chrome-for-testing.sh` is the package stage's last RUN, after the
emulator, so a Chrome bump re-runs one layer of about 0.45 GB (+0.2 GB compressed per
arch). It installs the zip's `deb.deps` under their Ubuntu 26.04 names (only
`fonts-liberation` was new), checks every ELF with `ldd`, compares both binaries with
the pin, and renders a JavaScript page headless. The runtime smoke's `chrome` row
repeats the last two as uid 1001.

The image's Chrome starts through `/usr/local/bin/chrome`; its emulator is amd64-only.
`CHROME_EXECUTABLE` names that wrapper, which adds `--no-sandbox --no-zygote`: never point it at
the binary, and never ship a setuid sandbox helper. Keep the emulator's system image at an API
whose ARM translator runs arm64 apps (35; 30 SIGILLs).

### Why the wrapper passes `--no-sandbox` and `--no-zygote`

`/usr/local/bin/chrome` is
`exec /opt/chrome-for-testing/chrome/chrome --no-sandbox --no-zygote --disable-dev-shm-usage "$@"`.
Point `CHROME_EXECUTABLE` at it, never at the binary.

- **Sandbox.** Chrome sandboxes its renderers with user namespaces, or with a
  setuid-root helper. The image ships no setuid helper. Whether a container may create
  user namespaces is the host's call: Docker's default seccomp profile, the AppArmor
  restriction of Ubuntu 23.10+ hosts and qemu-user can each refuse them. Measured
  2026-10-01 as uid 1001: the bare binary started on amd64 under Rancher Desktop, and on
  arm64 under qemu-user it died with *"No usable sandbox! If you are running on Ubuntu
  23.10+ …"*. The container is the isolation boundary and a test browser loads only the
  consumer's own pages, so the wrapper turns the sandbox off everywhere. Flutter passes
  `--no-sandbox` itself only when headless; the wrapper also covers `flutter run -d
  chrome` under Xvfb and chromedriver.
- **Zygote.** Under qemu-user the zygote's children die with *"qemu: uncaught target
  signal 5 (Trace/breakpoint trap)"*, and `--dump-dom` prints nothing. The package
  stage builds arm64 under QEMU, so its own headless check failed until the wrapper
  passed `--no-zygote` (a page then took 21 s). Without a sandbox the zygote buys
  nothing on native hardware either.
- **`/dev/shm`.** A container's defaults to 64 MB, which a renderer can exhaust;
  `--disable-dev-shm-usage` moves that to `/tmp`.

## The Android emulator runs on amd64 with KVM

The amd64 add-on ships the Android emulator and one x86_64 system image with ARM
translation, so an arm64-v8a APK installs and runs (CON50). Both come from Google's
zips, each SHA256-pinned, and their SHA-1 equals Google's repository XML:

| what | where | pin in `versions.env` |
| --- | --- | --- |
| emulator | `$ANDROID_HOME/emulator` | `ANDROID_EMULATOR_VERSION`, `ANDROID_EMULATOR_BUILD` |
| `system-images;android-<API>;google_apis;x86_64` | `$ANDROID_HOME/system-images/android-<API>/google_apis/x86_64` | `ANDROID_EMULATOR_API`, `ANDROID_EMULATOR_SYSIMG_REVISION` |
| `android-avd.sh create\|start\|stop [name]` | `/usr/local/bin` | — |

- **amd64 only.** Google publishes the Linux emulator for x86_64 hosts only, and
  GitHub's arm64 runners have no KVM. arm64 and riscv64 record that in
  `/opt/android/.android-emulator-off`. It adds 4.66 GB to the `:latest-android` image (+2.1 GB
  compressed); the system image is 3.5 GB of it.
- **API 35, not 30.** API 30's translator (`ndk_translation` 0.2.2) stops
  OmniAccelerANT's release APK right after the Flutter engine starts:
  *"ndk_translation: Undefined instruction 0x7ee1b800"* (scalar `FCVTZU`), then SIGILL.
  API 35's translator runs the same APK. `test-chrome-and-emulator.sh` refuses an older
  pin.

A lane needs an x86_64 host with KVM, and the device passed in:

```bash
docker run --device /dev/kvm --group-add "$(stat -c %g /dev/kvm)" \
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest bash -lc '
    android-avd.sh start          # creates the AVD once, boots headless, waits for sys.boot_completed
    adb install --abi arm64-v8a build/app/outputs/flutter-apk/app-release.apk
    android-avd.sh stop'
```

- **The KVM device.** uid 1001 is not in the device's group, hence `--group-add`;
  without it `android-avd.sh start` stops with *"/dev/kvm is not usable by uid 1001"*.
  On a GitHub-hosted x64 runner, make the device usable first:
  `echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules`,
  then `sudo udevadm control --reload-rules && sudo udevadm trigger --name-match=kvm`.
- **The AVD.** It lives in `$ANDROID_AVD_HOME` (default `~/.android/avd`), because
  `$ANDROID_HOME` is root-owned. `android-avd.sh` writes the two ini files itself:
  `avdmanager` does not recognise an emulator installed from its zip (*"\"emulator\"
  package must be installed!"*). `AVD_PORT`, `AVD_BOOT_TIMEOUT`, `AVD_RAM_MB`,
  `AVD_CORES` and `AVD_DATA_SIZE` tune it.
- **`--abi arm64-v8a`.** An APK that also carries an `x86_64` slice is otherwise
  installed as x86_64, and a library built for arm64 only is then missing.
- **Measured 2026-10-01** under Rancher Desktop with KVM, in the proof image: boot in
  25 s, `ro.product.cpu.abilist=x86_64,arm64-v8a`, and OmniAccelerANT's release APK
  installed with `primaryCpuAbi=arm64-v8a` and stayed up.
- **What the image cannot prove.** The build host has no KVM, so the runtime smoke never
  boots it. Its `android-emulator` row checks the parts as uid 1001: the emulator runs,
  both versions equal the pins, and `android-avd.sh` is on `PATH`.

## Flet builds Android APKs offline

The amd64 add-on builds a Flet app's APK for arm64-v8a and x86_64 with its own Flutter, JDK 21 and
SDK, and downloads nothing for the toolchain (CON321). `06-packaging/install-flet-build.sh` sets
it up in the add-on's stage:

| what | where | pin |
| --- | --- | --- |
| `flet-build`, flet-cli in its own venv | `/usr/local/bin`, `/opt/flet/venv` | `FLET_BUILD_VERSION`, `flet-build.requirements.txt` |
| the patched build template, Flet's CPython (3.14.10 as a transition: it moves to the versions.env Python once our own digest-pinned build exists) and dart-bridge per ABI | `$FLET_CACHE_DIR` (`/opt/flet/cache`) | `FLET_*_SHA256` in `versions.env` |
| flet's Android wheels | `/opt/flet/wheels` | `flet-build-android-wheels.requirements.txt` |
| warm Gradle and pub caches | `$GRADLE_USER_HOME` (`/opt/gradle`), `$PUB_CACHE` (`/opt/pub-cache`) | one stub `flet build apk` at image build |
| `libpython3.X.so` and a PyO3 config per ABI | `/opt/android/python/<abi>/` | the CPython tarballs above |

Our own CPython for Android builds against beeware's source deps (`CPYTHON_ANDROID_DEP_*`). GitHub publishes no
digests for those assets, so the pins are the digests of the release assets, and no build step reads them yet.

```bash
flet-build build apk --yes --arch arm64-v8a x86_64
# A PyO3 module for each ABI, linked against the APK's libpython:
PYO3_CONFIG_FILE=/opt/android/python/arm64-v8a/pyo3-config.txt \
CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$(ls -d "$ANDROID_HOME"/ndk/*)/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang" \
  cargo build --release --target aarch64-linux-android
```

Flet's own checks name another toolchain, so `flet-build` runs flet-cli through
`flet-build-shim.py`, which changes four things:

- Flutter: Flet wants the Flutter minor it was released with (1.1.x wants 3.47) and
  otherwise installs that SDK. The shim gives it the image's version.
- JDK: Flet accepts JDK 17 only and otherwise downloads Temurin 17. The shim gives it the
  major of `$JAVA_HOME`.
- SDK packages: Flet runs `sdkmanager` for API 35 and build-tools 34, which the read-only SDK
  refuses. The shim names `ANDROID_COMPILE_SDK` and `ANDROID_BUILD_TOOLS`.
- Offline: `dart run serious_python:main` resolves packages online even when the pub cache
  is warm. The shim runs `flutter pub get --offline` first, and gives pip `/opt/flet/wheels`
  through `PIP_FIND_LINKS`.

The template is patched once, at image build, in the cache, since flet-cli never revalidates a
cached template:

- AGP, KGP and Gradle come from `/opt/flutter`'s `gradle_utils.dart`, the versions
  `flutter create` writes. Flet 1.1.4 ships AGP 8.13.2, and Flutter 3.50's Gradle plugin needs
  AGP 9.1.1 or newer. Skipping the check is no fix: the plugin then fails on an AGP 9 API.
- Every subproject gets the image's compileSdk, build-tools, NDK and CMake, as
  OmniAccelerANT's root build does. Plugins ask for `flutter.ndkVersion`, an NDK the image
  lacks, and AGP then tries to install it.
- serious_python's downloads are skipped when their file exists. Otherwise their ETag check
  needs the network even with the seeded tarball there. Its Gradle unpacks every ABI in Flet's
  manifest, so `armeabi-v7a` is seeded too, although the APK leaves it out.

The app's own Python dependencies still come from PyPI and `pypi.flet.dev` unless a lane
provides them. The wheelhouse only covers `flet` itself. Gradle and pub caches are writable by
uid 1001. A build that needs a new Maven or pub package fetches it.

## Flet's desktop and web client

The package stage builds Flet's `client/` at `FLET_BUILD_VERSION` on the image's own Flutter,
not on Flet's pin (owner decision, CON102). `06-packaging/install-flet-client.sh` does it on amd64
and arm64:

| what | where | from |
| --- | --- | --- |
| the desktop client, `flet` and its `lib/` | `$FLET_VIEW_PATH` (`/opt/flet-client/linux`) | `flutter build linux --release` |
| the web client | `$FLET_WEB_PATH` (`/opt/flet-client/web`) | `flutter build web --wasm --release` |
| the stamp the `flet-client` row reads | `/opt/flet-client/BUILD` | Flet's pin and Flutter's `frameworkVersion` |

- Core controls only. `flet-client-trim.py` drops every extension from `pubspec.yaml` and
  `main.dart`, and refuses a client whose two files disagree. OrchestrANT's UIs need only core
  controls, and the trimmed client links no libmpv, libsecret or GStreamer (37 MB).
- The source archive is checked against `FLET_CLIENT_SOURCE_SHA256`. Its packages are locked in
  `flet-client.pubspec.lock`, which carries a sha256 per package, and `pub get --enforce-lockfile`
  refuses anything else. When `FLET_BUILD_VERSION` or `FLUTTER_VERSION` moves, regenerate the lock
  in the image and review it: `bash install-flet-client.sh relock <out>`.
- Windows x64 builds the same client in `:winamd64`. The final RUN of `windows/Dockerfile` runs
  `windows/scripts/build/Install-FletClient.ps1 -Arch amd64` with the same pins, trim and lock, and
  writes `C:\opt\flet-client\windows` (`FLET_VIEW_PATH`) and `C:\opt\flet-client\web`
  (`FLET_WEB_PATH`). Only an image build on a Windows host proves it.
- Windows arm64 has no client in its image. Flutter cannot cross-build Windows arm64, so its client
  is built on a `windows-11-arm` runner, not in the cross-built `:winarm64` image.
- riscv64 builds its client on the pinned engine. The package stage copies the engine store from
  the flutter stage. `flet-engine-mirror.py` serves that store on loopback as the flutter tool's
  mirror, for one build. Without the store, both directories stay empty beside `.flet-client-off`,
  and the row fails. Nothing here shows riscv64 Flet works; a chain run does.
- **Main until stable, riscv64 only** (owner decision). riscv64's Flutter is the main commit
  `FLUTTER_RISCV64_MAIN_COMMIT`, never a branch name; every other arch stays on `FLUTTER_VERSION`.
  The pin is `bump:hold`. `bump_versions.py`'s report row compares `FLUTTER_RISCV64_SUPPORT_COMMIT`
  (the PR's merge commit) with the stable `FLUTTER_COMMIT`. Once stable descends from it, the row
  says so: build riscv64 on `FLUTTER_VERSION` and delete both keys.
- Measured on `:latest` amd64: each build takes one to four minutes, and an app run under xvfb with
  `FLET_VIEW_PATH` set connected on Impeller.
- An app bundle carries this client when its `packaging/app.json` sets `flet_client`
  ([python-app-bundles.md](python-app-bundles.md#the-consumers-side-packagingappjson)). The image's
  `licenses/` beside the client holds Flet's LICENSE and Flutter's NOTICES.Z, with a sha256 manifest.

## The riscv64 Flutter engine

Google hosts no riscv64 Flutter artifacts at the pinned commit, so `linux/Dockerfile.flutter` builds them.
Its riscv64 branch builds the pinned `FLUTTER_RISCV64_MAIN_COMMIT` and passes the other arches through.

- The builder is `05-frameworks/flutter/build-riscv64-engine.sh`; its functions are in
  `riscv64-engine-lib.sh`. It runs gn with upstream's riscv64 arguments, then ninja on the targets
  that produce the archives.
- Its gn arguments are upstream's riscv64 set without `--rbe`, since a local build has no RBE.
- The compile goes through the compiler-cache resolver, as every other stage does. `re_compile_cache` takes the launcher from `compiler_cache_launcher`, passes gn `--ccache`, and points the engine's `build/toolchain/linux/BUILD.gn` at an sccache path, since upstream hard-codes `ccache`. A ccache answer keeps upstream's prefix. The RUN carries both cache mounts and the S3 secret.
- The debug build also names the patched SDK and web SDK archive targets, which the store layout needs. Only gn's `--full-dart-sdk` puts the web SDK target in the graph, and upstream allows it only where an SDK is made, so the debug step alone passes it.
- A warm cache's checkout runs the engine's githooks, which need `vpython3`; `re_checkout` turns them off for that one checkout ([failure](linux-cross-failures.md#env-vpython3-no-such-file-or-directory-in-the-riscv64-engine-checkout)).
- The archives go to `/opt/flutter-engine/flutter_infra_release/flutter/<commit>/`, the layout the
  flutter tool reads. The SDK goes to `/opt/flutter`, with its `.git`.
- `smoke-riscv64-flutter.sh` checks the layout only. It checks the pin, each zip and the riscv64
  ELF of the Dart SDK's `bin/dart`. It runs no riscv64 binary.
- The chain builds it on riscv64 only, beside `media` on `sdk`: riscv64 media keeps `sdk` as its parent, as amd64 and arm64 do. The local default handoff does not refuse riscv64 Media and checks no flutter parent proof. The compile through the resolver has not run in a chain yet. See BACKLOG CON70.
- The engine's fetch is the one exception to the sha256 rule (see [decisions](decisions.md)): git dependencies
  stay pinned by commit hash and CIPD packages by tag. `linux/scripts/verify_engine_deps_pins.py` reads
  its row, `linux/scripts/engine-deps.allow`; it is not in preflight yet (see the CHANGELOG).
- One CIPD package is internal, so no tag can be read from outside. `linux/scripts/engine-cipd-digest.allow` lists
  it by instance digest; the gate accepts a digest only for the package its row names, and fails a row the
  DEPS no longer pins.
- The stage hands `/opt/flutter` to the runtime uid in its own RUN, so `flutter-owner` (asserted on riscv64) is unproven
  until a chain run. The riscv64 `dart-tool` row is checked, not exempt: the stage creates `.dart_tool`.

## DeepStream in `:latest-nvidia`

`:latest-nvidia` (amd64) carries NVIDIA DeepStream 9.1 (CON42). What a consumer can rely on was
measured on the published index `sha256:810f36b3…` on 2026-10-12, on an RTX 2080. How the tree
is built and gated, and every pipeline that ran:
[`linux-accelerator-images.md` § DeepStream](linux-accelerator-images.md#deepstream-nvidia-variant).

| What | Where, or what to do |
| --- | --- |
| DeepStream root | `/opt/nvidia/deepstream/deepstream`, a link to the versioned `/opt/nvidia/deepstream/deepstream-9.1`; the SDK headers are in its `sources/includes` |
| GStreamer plugins | the link `/opt/gstreamer/lib/x86_64-linux-gnu/gstreamer-1.0/deepstream` puts them on the image's own plugin path. They registered with `GST_PLUGIN_PATH` unset, replaced or appended to, so a consumer sets nothing |
| `nvstreammux` | `ENV USE_NEW_NVSTREAMMUX=yes` selects the new mux, the only one that runs here. It has no `width`/`height`; a source with several surfaces per frame, such as `nvdewarper`, needs `num-surfaces-per-frame` |
| TensorRT | DeepStream's TensorRT 10.16.1, on the loader path through `/etc/ld.so.conf.d/010-deepstream-tensorrt.conf`: `libnvinfer.so.10` resolves to `/opt/nvidia/deepstream/tensorrt-10.16.1.11/lib`. From the first build after 2026-10-20, TensorRT 11's runtime `.so` files sit in `/usr/lib/x86_64-linux-gnu` beside it, without headers ([§ TensorRT 11](linux-accelerator-images.md#tensorrt-11)); never load TensorRT 11 with `RTLD_GLOBAL` in a process that runs `nvinfer` |
| Helper libraries | `libcustom2d_preprocess.so`, `libpostprocess_impl.so` and `libcustom_videoimpl.so` live in `…/deepstream/lib/`, not in `lib/gst-plugins/`. NVIDIA configs that name the latter need editing |
| Sample data | not in the image. NVIDIA's `deepstream-sample-data_9.1.0.deb` installs into the tree with `dpkg -i`, as root |

**A GPU host.** Every pipeline ran with the GPU handed in as a CDI device, on
`nvidia-container-toolkit` 1.20.1 and driver 595.58.03, the minimum NVIDIA names for DeepStream
9.1; `--gpus all` exposed the GPU as well. The host setup, rootless included, is linked from
[§ What needs a GPU host](linux-accelerator-images.md#what-needs-a-gpu-host). The toolkit may
load the image's CUDA 13.4 compat driver in place of the host's, which is why `nvidia-smi`
inside reports CUDA 13.4. DeepStream ran on either.

**How it is proven.** The runtime smoke's `check_deepstream` registers the elements with
CUDA's driver stubs on every nvidia image. Everything else needs a GPU, which no lane has, so it
was measured by hand.

Three traps:
- **No GPU, no DeepStream.** Without the driver's `libcuda.so.1` the plugins cannot load, and the
  GStreamer registry blacklists them. Reused once a GPU is there, that registry still hides
  them: 30 files stayed blacklisted. The image ships no registry; never carry
  `~/.cache/gstreamer-1.0` from a GPU-less run into a GPU one.
- **A root-owned tree.** The runtime user (uid 1001) ran the decode, inference, tracker and
  demux pipelines and built its own engine, but `nvinfer` cannot store an engine next to a model
  in the root-owned DeepStream tree. It logs `failed to serialize cude engine` and builds the
  engine again on every start. Give `model-engine-file` a writable path.
- **Two elements do not work here:** the legacy `nvstreammux` and `nvblender`. Both are
  NVIDIA's prebuilt code, and both read a buffer's mapping after releasing it, which GStreamer
  1.28 and newer turn into a NULL pointer. `nvblender` also stalls with two inputs, on
  GStreamer 1.24 too.
