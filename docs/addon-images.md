# Feature add-ons: `:latest-<addon>`

An add-on is an image built FROM the published `:latest` index, pinned by digest. It holds one stack that most lanes skip, so `:latest` stays within what a 72 GB hosted runner can pull ([tag naming](overview.md#tag-naming)).

## How it is built

`linux/scripts/build-addon-image.sh --addon <name>` takes a name from `linux/scripts/01-core/addon-images.txt`, one per line. That file is the one list of add-ons: the CI gate and the container actions read it too ([a CI lane in an add-on](#a-ci-lane-in-an-add-on)). The builder:

1. pins the published `:latest` index by its own digest, which `--dry-run` prints with each arch's child;
2. builds the add-on's Dockerfile once per arch, from that arch's child of the index: `linux/Dockerfile.<name>`, or `linux/Dockerfile.android-addon` for android, since `linux/Dockerfile.android` is the chain's Android stage;
3. runs the `<name>-smoke` target, and tags the `<name>` target as `:latest-<name>-<arch>` only if it passes;
4. with `--push`, publishes the per-arch images and the `:latest-<name>` index. A run never drops an arch the published index carries.

`--addon slim` is the same builder, through `build-slim-image.sh` ([slim-image.md](slim-image.md)). `--addon gates` derives from the published `:latest-slim` instead ([gates-image.md](gates-image.md)). A variant chain (`CROSS_VARIANT`) refuses to derive an add-on.

Every promotion of `:latest` builds the add-ons, because an add-on is as old as the `:latest` it derives from. `build-runtime-manifest.sh` does it between the promotion and the dispatch of the consumers' lanes, so the chain, the family run, the autopilot and a promotion by hand all do.

- Android is on; `CROSS_ANDROID_IMAGE=0` turns it off.
- The others are off until their first published run: `CROSS_SLIM_IMAGE=1`, `CROSS_GATES_IMAGE=1` (after slim) and `CROSS_ESP_IMAGE=1`.
- `chain-latest.sh` and `family-run.sh` hand the switches you set to their unit, and their plan names them.
- A failed add-on leaves `:latest` promoted and the lanes dispatched, and fails the run. It holds back no other add-on but gates, which derives from slim, and no variant of a family run.

## A CI lane in an add-on

A Linux lane runs in an add-on by passing `addon: <name>` to `prepare-linux-ci-host` and `run-in-linux-container`, and omitting `image:`:

```yaml
- uses: Kataglyphis/ANTfrastructure/.github/actions/prepare-linux-ci-host@develop
  with:
    addon: esp
- uses: Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop
  with:
    addon: esp
    script: bash scripts/linux/build_firmware.sh
```

- `resolve-image.sh`, in `prepare-linux-ci-host`, asks `ci-image-ref.sh --addon <name>` for `${IMAGE_REGISTRY_PREFIX}:latest-<name>`, the tag this builder publishes. `prepare-linux-ci-host` reports it as its `image` output.
- The step fails on a name not in `addon-images.txt`, and on an `image` other than the default beside it, since one of the two would be ignored.
- The ref is a tag, as the `image` default is. The add-on pins its `:latest` parent by digest when it is built.
- The Windows actions have no add-ons.

The `workflow-lint` gate, `verify_ci_image_refs.py`, accepts `:latest-<name>` for each listed add-on, so a lane needs no EXCUSED row. It refuses a typo (`:latest-espp`), an arch-suffixed child (`:latest-esp-amd64`) and an unlisted name. It also grades a literal `addon:` at a call site against the list. A spelled-out add-on ref handed to `image:` or written into a script is a copy, and the finding names `addon:` or `ci-image-ref.sh --addon` instead. `test-ci-image-ref.sh` holds the gate's cases, `test-resolve-ci-image.sh` the actions'.

It does not cover an `addon:` set from an expression, which the action refuses at run time, or an add-on that is listed but not yet published, which fails at the pull.

A new add-on is a line in `addon-images.txt`, with its Dockerfile and its `<name>-smoke` target. A lane can name it once the first `--push` has published `:latest-<name>`.

## The ESP add-on (`:latest-esp`)

[`Dockerfile.esp`](../linux/Dockerfile.esp) installs espup's Xtensa Rust, espflash and ESP-IDF with `install-esp32-toolchain.sh`, and sets `ESP32_ENV`. The contract is in [consumer-image-contract.md](consumer-image-contract.md#the-esp32-s3-firmware-toolchains).

- amd64 and arm64 only: esp-rs publishes no riscv64 build.
- The installer builds ESP-IDF's `hello_world` for esp32s3 offline before the image is tagged.
- `:latest` ends as the runtime user, who cannot write `/opt`, so the install RUN switches to root and the stage switches back.
- `:latest` sets `BUILD_MODE=cross`, which the installer reads as a cross artifact build and skips, so the install RUN sets `BUILD_MODE=native`: it runs on the target arch.
- `esp-smoke` runs `smoke-esp-image.sh` as the runtime user (uid 1001, `kataglyphis`), not root, because a firmware lane runs its tools as that user.
- `:latest` no longer judges the consumer contract's `esp32` row, so `esp-smoke` does: `esp_contract_row` runs the contract's own probe in the add-on and passes only on `OK`. The stage copies `runtime-consumer-contract.sh` and `tool-pins.env` in a checkout's layout, so the row reads the checkout's pins.

## The Android add-on (`:latest-android`)

[`Dockerfile.android-addon`](../linux/Dockerfile.android-addon) takes the Android stack off `:latest`: the Android SDK and NDK, the prebuilt Android libraries (`*_ROOT_ANDROID`), the emulator with one x86_64 system image, and flet's Android build. The SDK and NDK run on linux-x86_64 only, so the add-on is amd64 alone.

- The payload comes from the chain's `cross-android-amd64` artifact, pinned by digest, because `:latest` no longer carries `/opt/android`. The chain must have pushed that artifact before the add-on builds.
- The installers are the ones `:latest` ran before, unchanged. The add-on's ENVs name the same trees the chain's Android stage advertises ([consumer-image-contract.md](consumer-image-contract.md#the-android-sdk-roots-are-advertised)).
- `android-smoke` runs `smoke-android-image.sh` as uid 1001: the chain's `smoke-android.sh` checks, the emulator and system image, flet's Python per ABI, the GStreamer, ONNX Runtime and OpenCV trees, and a C program that it compiles and links against LiteRT.
- `/opt/android/litert` holds `lib/libLiteRt.so` and the C API's headers under `include`. LiteRT has no install rule for them, so `litert-app-files.sh` places them. The C++ API would also need Abseil's headers and stays out. An app links the C API like this: `-I$LITERT_ROOT_ANDROID/include -L$LITERT_ROOT_ANDROID/lib -lLiteRt`.
- Every user can read and run the SDK. The installer, the add-on's `COPY` and the smoke each see to it ([why](#an-android-tool-is-there-but-uid-1001-cannot-run-it)).
- It asserts `/opt/android` and `/opt/android-sdk` present and not empty (`_ANDROID_ADDON_PREFIXES`). `:latest`'s ARCH-PARITY table asserted them until the stack moved here.
- `:latest` keeps the JDK (`JAVA_HOME`). Gradle and `flutter doctor` need `java` on every lane, so the JDK is not part of the add-on.

### An app builds on the image's SDK parts

`/opt/android-sdk` is read-only. A Gradle module that asks for a platform, build tools, an NDK or a CMake the image does not ship makes Gradle install it, and the build stops with `The SDK directory is not writable`. [`shared/native/android/image-sdk.gradle`](../shared/native/android/image-sdk.gradle) puts every Android module of an app on the shipped parts, the published plugins too. Apply it in the app's root `build.gradle.kts`:

```kotlin
apply(from = "../third_party/ANTfrastructure/shared/native/android/image-sdk.gradle")
```

The line stands above `evaluationDependsOn`. Below it, the app is evaluated too early. Gradle then stops with `project ':app' does not specify 'compileSdk'`, or, in an app that names one, with `the project is already evaluated`.

| Part | The image's variable | A module reads it as |
|---|---|---|
| compile SDK | `ANDROID_EXTRA_COMPILE_SDK` | |
| build tools | `ANDROID_EXTRA_BUILD_TOOLS` | |
| NDK | `ANDROID_NDK_VERSION` | |
| CMake, for a module with a CMake build | `ANDROID_CMAKE_VERSION` | `rootProject.ext.kataglyphisCmake` |
| the ABI of the image's prebuilt libraries | `ANDROID_TARGET_ABI` | `rootProject.ext.kataglyphisAbi` |

- Outside the image no variable is set, and the submodule's `versions.env` answers. A developer's machine then asks for the same parts.
- The variables win over the submodule, so an image older than the pin still builds.
- Flet's template has a block of its own, on the image's other SDK pair ([Flet builds](consumer-image-contract.md#flet-builds-android-apks-offline)).

`test-android-image-sdk.sh` runs the script in a real Gradle build, with a stand-in for the Android plugin. It needs `gradle` and a JDK, which GitHub's runners have. Only an app's Android lane shows that the plugin takes the values.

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

## An add-on runs this checkout's scripts

An add-on stage starts from `:latest`, whose `/opt/scripts/core` is as old as that index. A hub script the add-on runs comes from the current checkout, so every library and pin file it sources must come from that checkout too.

Each add-on Dockerfile names its plan with `LABEL org.kataglyphis.build-script-closure=<profile>`: `esp-addon` or `android-addon`, both including `addon-core`, under `linux/scripts/script-closures/`. `build-addon-image.sh` stages that plan as the `hub-scripts` build context ([selected script closures](shared-script-libraries.md#selected-script-closures)). The Dockerfile names it through a `FROM hub-scripts AS <name>-scripts` alias, as `Dockerfile.sdk` does, and each RUN mounts it read-only at `/<name>-scripts`. The plan keeps the checkout's layout, `06-packaging/` beside `01-core/`, so an installer finds its libraries where it looks in a checkout and never falls back to `/opt/scripts/core`. The plan lists single files, so a change to an unlisted script keys no add-on layer.

### The `addon-closure` gate

`verify_addon_script_closure.py` reads every `linux/Dockerfile.*` stage that resolves, through an ARG default, to an image tagged `:latest`, and every stage built FROM one. For each RUN there it follows the `.sh` scripts the RUN runs from a context bind mount, a COPY or the staged `hub-scripts` plan or its alias, and fails when:

- a file of `linux/scripts/01-core` that a script reading `TR_CORE_DIR` names outside a comment is not mounted at `$TR_CORE_DIR/<file>` from that same file, and so on through each mounted library (`load-versions-env.sh` names `versions.env`). Unset, `TR_CORE_DIR` is `01-core` beside the script's directory, as the installers resolve it;
- `TR_CORE_DIR` is under `/opt/scripts`;
- a sibling file the script names is not mounted or copied beside it;
- a RUN sets a variable to an `/opt/scripts` path, runs a script from there or from a path nothing mounts, or a script sources one there.

`test-addon-script-closure.sh` holds its cases, and the `addon-closure.*` recipes in `docs/scripts/mutations.d/` break each rule.

It does not cover:

- a library sourced through a path built at run time from a list, such as `smoke-common.sh`'s best-effort `platform.sh` lookup, which prefers `/opt/scripts/core`;
- Python, which it does not follow; the add-ons' Python helpers import only the standard library today;
- a chain stage: its parent is the same run's image, whose `/opt/scripts` is current;
- a name it over-reads: a library named only in a message is still required, which is safe.

## Not yet

- The build proof of `:latest-esp`: the next add-on build's `esp-smoke` printing the `esp32` contract row as held on amd64 and arm64 (CON309).
- The chain proof of `:latest-android` and of `:latest` without `/opt/android` (CON342): the next promotion builds the add-on by itself. The chain's gates no longer read the Android stack from `:latest`: `smoke-runtime-image.sh` and `runtime-consumer-contract.sh` skip its rows, and `smoke-android-image.sh` judges the ABI and the flet prerequisites in the add-on.

## `has no linux/amd64 child`

**Symptom.** `build-addon-image.sh` stops with `[esp] ghcr.io/…@sha256:<digest> has no linux/amd64 child`, although `:latest` carries amd64.

**Cause.** `registry_pin_ref` pinned the index's first child, not the index. `nerdctl manifest inspect --verbose` prints one entry per child and no index digest, and `registry-digest.py` took the first. That pin is a single manifest with no children, so every arch fails. Stage and wrapper tags are single manifests; this builder is the one caller that pins an index, and its dry run did not pin.

**Fix.** For an index, `registry-digest.py` reads the tag from the registry: the sha256 of the bytes served, which must match `Docker-Content-Digest`, with the `~/.docker/config.json` login. The index must list every child nerdctl saw. A single manifest still pins its `.Descriptor.digest`. `--dry-run` prints the pin and each arch's child; `test-registry-digest.sh` keeps the first child from returning.

## `installer_pin_defaults: command not found`

**Symptom.** `build-addon-image.sh --addon esp` fails on amd64 with `/tmp/esp/install-esp32-toolchain.sh: line 115: installer_pin_defaults: command not found` (exit 127).

**Cause.** `Dockerfile.esp` mounted only the installer. The installer finds its libraries at `../01-core` beside itself, and failing that at `/opt/scripts/core`. In the add-on that is the copy baked into `:latest`, older than `installer_pin_defaults`, and its `tool-pins.env` is as old. `Dockerfile.android-addon` had the same skew: the flet step set `TR_CORE_DIR=/opt/scripts/core`, the emulator step fell back to it, and a COPY put today's `versions.env` beside the old libraries.

**Fix.** Each add-on RUN mounts its installer with the libraries and pin files it reads from a staged script-closure plan, laid out as a checkout ([this checkout's scripts](#an-add-on-runs-this-checkouts-scripts)). The `addon-closure` gate fails an add-on RUN that leaves one out.

## An Android tool is there, but uid 1001 cannot run it

**Symptom.** `android-smoke` fails for `ndk-build`, `aapt2`, `zipalign` and `apksigner`, although the files are in the image. The chain's own Android smoke passed.

**Cause.** The Android CLI installs most executables as `-rwxr--r--`. The chain's smoke runs as root, which may run them. The add-on and every lane run as uid 1001, which may not.

**Fix.** `android-sdk.sh` runs `chmod -R a+rX` over the SDK, a restored cache tree included. The add-on's `COPY --chmod=a+rX` does the same for an artifact built before that. `smoke-android.sh` reads the mode bits, so it fails as root too, and it tells a closed tool from a missing one. `test-android-sdk-rights.sh` covers all three.
