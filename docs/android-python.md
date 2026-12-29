# Our own Python for Android

Flet publishes Android builds of CPython up to 3.14. Every Python in the images is the one in `versions.env`
([decision](decisions.md)), so the add-on builds its own.

## How it is built

`06-packaging/flet-build-python.sh` does it in the
`flet-build` step of `:latest-android` ([the whole step](consumer-image-contract.md#flet-builds-android-apks-offline)):

1. CPython's source at `PYTHON_VERSION`, compiled with CPython's own `Platforms/Android` tooling and the image's NDK, for
   arm64-v8a and x86_64.
2. The libraries CPython links come from beeware's releases, each checked against `CPYTHON_ANDROID_DEP_*`. CPython names
   the versions it wants. The step stops when the pins name others, since CPython would download those unchecked.
3. `package-for-dart.sh` from Flet's python-build packs the result as `python-android-dart-<version>-<abi>.tar.gz`.
4. The Dart bridge is compiled from Flet's source against that CPython.
5. Flet's manifest and the two tables inside the cached serious_python packages get a row for our version. It is the
   default there, so an app needs no setting.

## What a Python bump has to know

- The libraries move by hand. The step's error lists the tags CPython asks for. GitHub shows each asset's digest.
- CPython's build drops an extension module it cannot build and still succeeds. `python-dist` therefore checks the
  archive for `_ssl`, `_sqlite3`, `_decimal` and the others that apps need.
- No index has an Android wheel of msgpack for this Python, so the step builds its pure Python wheel. An app's own
  packages with C or Rust code need a `cp315` Android wheel too, which the app's lane builds.
- `PUB_CACHE` must be the image's. serious_python from another cache knows only Flet's versions.

## An app with ANThology's controls

An app takes them as a wheel, since Flet registers every folder of a package's `flutter/` as a Flutter extension:

```bash
python3 third_party/ANTfrastructure/linux/scripts/06-packaging/flet-build-toolchain.py anthology-wheel \
  --anthology third_party/ANThology --out build/wheels --version 1.0.0
PIP_FIND_LINKS="build/wheels /opt/flet/wheels" flet-build build apk --yes --arch arm64-v8a x86_64
```

Flet's template pins a `material_ui` that ANThology's controls refuse. The add-on's copy of the template takes it and
`cupertino_ui` from `flet-client.pubspec.lock`. Its warm build holds the controls, so such an app builds without a network, apart from its own PyPI packages.

## ONNX Runtime for the emulator

`/opt/android/onnxruntime` is arm64-v8a. Its folder `x86_64/` is a second root with `lib/`, `include/` and `licenses/` for
the x86_64 emulator, built from the same source. The Java archive is arm64-v8a only.

An app for both ABIs packs each library for its own ABI. Without the second one, OxidANT falls back to tract on the
emulator, and a lane there proves nothing about ONNX Runtime. The other Android libraries stay arm64-v8a only.

## What is proven

The step ran on 2026-12-29 in a container of the published `:latest-android`, up to the warm APK for both ABIs. The images
get it with their next build. The image build never starts Android, since its host has no KVM. An app's emulator lane
does that ([the emulator](consumer-image-contract.md#the-android-emulator-runs-on-amd64-with-kvm)).
