<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# wasm-bindgen in the Linux image

`:latest` ships `wasm-bindgen`, `wasm-bindgen-test-runner` and `wasm2es6js` in `$CARGO_HOME/bin` on every arch, so a
browser lane compiles none of them.

## Which release

The CLI refuses a module that another release built. The pin `WASM_BINDGEN_VERSION` in `tool-pins.env` therefore follows
OxidANT's `Cargo.lock`, and `bump_versions.py` reads it there. `install-pinned-dev-tools.sh` takes upstream's archive,
checks it against the arch's `WASM_BINDGEN_LINUX_*_SHA256` and stops when a tool does not report the pin.

## A consumer on another release

It calls `ensure_wasm_bindgen <Cargo.lock>` from [the shared library](shared-script-libraries.md) as before:

- The lock names the image's release: nothing is installed.
- The lock names another one: `cargo install` replaces the three files.

The second case works because the install writes the entry that `cargo install` would leave in `.crates.toml`. Without
that entry cargo stops with `binary already exists in destination`.

## How it is checked

The `wasm-bindgen` row of [the consumer contract](consumer-image-contract.md#the-pinned-consumer-tools) runs the CLI and
the test runner as uid 1001 and asks `cargo install --list` for the entry.
