# Feature add-ons: `:latest-<addon>`

An add-on is an image built FROM the published `:latest` index, pinned by digest. It holds one stack that most lanes skip, so `:latest` stays within what a 72 GB hosted runner can pull ([tag naming](overview.md#tag-naming)).

## How it is built

`linux/scripts/build-addon-image.sh --addon <name>`:

1. pins the published `:latest` index by digest;
2. builds `linux/Dockerfile.<name>` once per arch, from that arch's child of the index;
3. runs the `<name>-smoke` target, and tags the `<name>` target as `:latest-<name>-<arch>` only if it passes;
4. with `--push`, publishes the per-arch images and the `:latest-<name>` index. A run never drops an arch the published index carries.

`--addon slim` is the same builder, through `build-slim-image.sh` ([slim-image.md](slim-image.md)). A variant chain (`CROSS_VARIANT`) refuses to derive an add-on.

The chain builds an add-on after the manifest lane when its opt-in knob is set: `CROSS_SLIM_IMAGE=1` for slim, `CROSS_ESP_IMAGE=1` for ESP. Each stays opt-in until its first published run.

## The ESP add-on (`:latest-esp`)

[`Dockerfile.esp`](../linux/Dockerfile.esp) installs espup's Xtensa Rust, espflash and ESP-IDF with `install-esp32-toolchain.sh`, and sets `ESP32_ENV`. The contract is in [consumer-image-contract.md](consumer-image-contract.md#the-esp32-s3-firmware-toolchains).

- amd64 and arm64 only: esp-rs publishes no riscv64 build.
- The installer builds ESP-IDF's `hello_world` for esp32s3 offline before the image is tagged.
- `esp-smoke` runs `smoke-esp-image.sh` as the runtime user (uid 1001, `kataglyphis`), not root, because a firmware lane runs its tools as that user.

## Not yet

- `:latest-android`. Android leaves `:latest` after the lean tag's chain proof, in one change with its add-on.
- The chain proof of `:latest-esp`: the next chain's `OK esp32` on amd64 and arm64 (CON309).
