# Feature add-ons: `:latest-<addon>`

An add-on is an image built FROM the published `:latest` index, pinned by digest. It holds one stack that most lanes skip, so `:latest` stays within what a 72 GB hosted runner can pull ([tag naming](overview.md#tag-naming)).

## How it is built

`linux/scripts/build-addon-image.sh --addon <name>`:

1. pins the published `:latest` index by its own digest, which `--dry-run` prints with each arch's child;
2. builds the add-on's Dockerfile once per arch, from that arch's child of the index: `linux/Dockerfile.<name>`, or `linux/Dockerfile.android-addon` for android, since `linux/Dockerfile.android` is the chain's Android stage;
3. runs the `<name>-smoke` target, and tags the `<name>` target as `:latest-<name>-<arch>` only if it passes;
4. with `--push`, publishes the per-arch images and the `:latest-<name>` index. A run never drops an arch the published index carries.

`--addon slim` is the same builder, through `build-slim-image.sh` ([slim-image.md](slim-image.md)). `--addon gates` derives from the published `:latest-slim` instead ([gates-image.md](gates-image.md)). A variant chain (`CROSS_VARIANT`) refuses to derive an add-on.

The chain builds an add-on after the manifest lane when its opt-in knob is set: `CROSS_SLIM_IMAGE=1` for slim, `CROSS_GATES_IMAGE=1` for gates (after slim), `CROSS_ESP_IMAGE=1` for ESP, `CROSS_ANDROID_IMAGE=1` for android. Each stays opt-in until its first published run.

## The ESP add-on (`:latest-esp`)

[`Dockerfile.esp`](../linux/Dockerfile.esp) installs espup's Xtensa Rust, espflash and ESP-IDF with `install-esp32-toolchain.sh`, and sets `ESP32_ENV`. The contract is in [consumer-image-contract.md](consumer-image-contract.md#the-esp32-s3-firmware-toolchains).

- amd64 and arm64 only: esp-rs publishes no riscv64 build.
- The installer builds ESP-IDF's `hello_world` for esp32s3 offline before the image is tagged.
- `esp-smoke` runs `smoke-esp-image.sh` as the runtime user (uid 1001, `kataglyphis`), not root, because a firmware lane runs its tools as that user.

## The Android add-on (`:latest-android`)

[`Dockerfile.android-addon`](../linux/Dockerfile.android-addon) takes the Android stack off `:latest`: the Android SDK and NDK, the prebuilt Android libraries (`*_ROOT_ANDROID`), the emulator with one x86_64 system image, and flet's Android build. The SDK and NDK run on linux-x86_64 only, so the add-on is amd64 alone.

- The payload comes from the chain's `cross-android-amd64` artifact, pinned by digest, because `:latest` no longer carries `/opt/android`. The chain must have pushed that artifact before the add-on builds.
- The installers are the ones `:latest` ran before, unchanged. The add-on's ENVs name the same trees the chain's Android stage advertises ([consumer-image-contract.md](consumer-image-contract.md#the-android-sdk-roots-are-advertised)).
- `android-smoke` runs `smoke-android-image.sh` as uid 1001: the chain's `smoke-android.sh` checks, the emulator and system image, flet's Python per ABI, and the four prebuilt trees.
- `:latest` keeps the JDK (`JAVA_HOME`). Gradle and `flutter doctor` need `java` on every lane, so the JDK is not part of the add-on.

### Migration: the lanes that read the Android stack from `:latest`

The lanes are declared in `shared/config/image-consumer-lanes.json`: `latest` serves the `linux`, `android` and `web` lanes. The consumer repositories are not checked out in the hub, so each consumer confirms its own rows before it switches.

| Lane on `:latest` | Consumers that declare it (`image-consumers.json`) | What the lane reads from `:latest` | Switches to |
|---|---|---|---|
| `android`: Android SDK and NDK builds | AccelerANTgine, OxidANT, ANThology, OmniAccelerANT, jotrockenmitlocken | `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `ANDROID_NDK_HOME` and `ANDROID_NDK_ROOT`, `ANDROID_TARGET_ABI`, `GSTREAMER_ROOT_ANDROID`, `ONNXRUNTIME_ROOT_ANDROID`, `LITERT_ROOT_ANDROID`, `OPENCV_ROOT_ANDROID`, `IREE_ROOT_ANDROID`, `OPENCV_ANDROID_JNI_DIR`, and the trees under `/opt/android-sdk` and `/opt/android` | `:latest-android` |
| `android`: Android emulator on KVM | any consumer that boots a device | `android-avd.sh` (on `PATH` in `:latest`, but the emulator it boots is `$ANDROID_HOME/emulator`, which only the add-on has) and the x86_64 system image | `:latest-android` |
| `android`: Flet's Android APKs | any consumer that runs `flet build apk` | `/opt/android/python/<abi>` (libpython, pyo3-config), `FLET_CACHE_DIR`, `GRADLE_USER_HOME`, `PUB_CACHE` | `:latest-android` |
| `android` and `web`: Flutter | every Flutter consumer (ANThology, OmniAccelerANT, jotrockenmitlocken) | `PUB_CACHE=/opt/pub-cache` is the warm cache the flet step filled; without it the lane uses its own pub cache | `:latest-android` if the lane builds for Android; otherwise no change |
| `android`: JDK | every Android lane | `JAVA_HOME` and `java` | stays on `:latest` |

To check a consumer: search its lanes for the names above and for `/opt/android`. A lane that matches moves its image tag to `:latest-android` in the same change. A lane that only builds `linux` or `web` stays on `:latest`.

## Not yet

- The chain proof of `:latest-esp`: the next chain's `OK esp32` on amd64 and arm64 (CON309).
- The chain proof of `:latest-android` and of `:latest` without `/opt/android` (CON342): the next chain run with `CROSS_ANDROID_IMAGE=1` publishes the add-on. The chain's gates no longer read the Android stack from `:latest`: `smoke-runtime-image.sh` and `runtime-consumer-contract.sh` skip its rows, and `smoke-android-image.sh` judges the ABI and the flet prerequisites in the add-on.

## `has no linux/amd64 child`

**Symptom.** `build-addon-image.sh` stops with `[esp] ghcr.io/…@sha256:<digest> has no linux/amd64 child`, although `:latest` carries amd64.

**Cause.** `registry_pin_ref` pinned the index's first child, not the index. `nerdctl manifest inspect --verbose` prints one entry per child and no index digest, and `registry-digest.py` took the first. That pin is a single manifest with no children, so every arch fails. Stage and wrapper tags are single manifests; this builder is the one caller that pins an index, and its dry run did not pin.

**Fix.** For an index, `registry-digest.py` reads the tag from the registry: the sha256 of the bytes served, which must match `Docker-Content-Digest`, with the `~/.docker/config.json` login. The index must list every child nerdctl saw. A single manifest still pins its `.Descriptor.digest`. `--dry-run` prints the pin and each arch's child; `test-registry-digest.sh` keeps the first child from returning.
