#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../01-core/load-versions-env.sh
source /opt/scripts/core/load-versions-env.sh
_rust_pin_source_status=$?
if [ "${_rust_pin_source_status}" -ne 0 ]; then
  printf 'ERROR: Rust installer failed to source load-versions-env.sh (status %s)\n' "${_rust_pin_source_status}" >&2
  exit "${_rust_pin_source_status}"
fi
unset _rust_pin_source_status
if ! declare -F load_raw_pin_if_empty >/dev/null 2>&1; then
  printf 'ERROR: Rust installer requires load_raw_pin_if_empty from load-versions-env.sh\n' >&2
  exit 1
fi

# Also rerun on foreign-arch runtime images. docs/linux-cross-failures.md#the-copied-rust-toolchain-is-the-builders-arch

if [ -f /opt/scripts/core/platform.sh ]; then
  # shellcheck disable=SC1091
  source /opt/scripts/core/platform.sh
fi

# cross-env.sh provides for_each_cross_target (the shared cross-target loop).
if [ -f /opt/scripts/core/cross-env.sh ]; then
  # shellcheck disable=SC1091
  source /opt/scripts/core/cross-env.sh
fi

host_arch="${TARGETARCH:-$(dpkg --print-architecture)}"
host_rust_target="$(rust_target_triple_for_arch "${host_arch}")" || {
  echo "Unsupported Rust host architecture: ${host_arch}" >&2
  exit 1
}

if [ "${BUILD_MODE:-native}" = "cross" ]; then
  rust_targets="$(arch_list_csv_normalize "${CROSS_TARGETS}" 2>/dev/null || printf '%s' "${CROSS_TARGETS}")"
else
  rust_targets="${host_arch}"
fi

# Pinned: an unpinned rustup installs today's stable, not what the shipped images carry.
: "${RUST_VERSION:?install-rust.sh: RUST_VERSION unset}"
: "${CARGO_C_VERSION:?install-rust.sh: CARGO_C_VERSION unset}"

# Download to a file, never curl | sh (a truncated stream runs half a script); RUSTUP_INIT_SHA256 pins it.
load_raw_pin_if_empty RUSTUP_INIT_SHA256 RUSTUP_INIT_SHA256 /opt/scripts/core/versions.env
# The tag URL, never sh.rustup.rs: that one moves under the pin. See docs/linux-cross-failures.md#rustup-init-script-does-not-match-pinned-rustup_init_sha256
load_raw_pin_if_empty RUSTUP_VERSION RUSTUP_VERSION /opt/scripts/core/versions.env
: "${RUSTUP_VERSION:?install-rust.sh: RUSTUP_VERSION unset}"
# shellcheck source=../01-core/verified-script-install.sh
source /opt/scripts/core/verified-script-install.sh
_rust_installer_source_status=$?
if [ "${_rust_installer_source_status}" -ne 0 ]; then exit "${_rust_installer_source_status}"; fi
unset _rust_installer_source_status
if ! declare -F verified_script_install >/dev/null; then
  printf 'ERROR: Rust installer requires verified_script_install from verified-script-install.sh\n' >&2
  exit 1
fi
_rust_install_hash_failure() {
  echo "ERROR: rustup-init script does not match pinned RUSTUP_INIT_SHA256 (upstream rotated it, or tampering)" >&2
  rm -f "$1"
  exit 1
}
rustup_init="$(mktemp "${TMPDIR:-/tmp}/rustup-init-XXXXXX.sh")"
export RUSTUP_VERSION
verified_script_install "${rustup_init}" \
  "https://raw.githubusercontent.com/rust-lang/rustup/${RUSTUP_VERSION}/rustup-init.sh" "${RUSTUP_INIT_SHA256:-}" _rust_install_hash_failure \
  -y --profile minimal --default-toolchain "${RUST_VERSION}"
rustc --version
cargo --version

if [ "${RUST_INSTALL_CARGO_C:-1}" = "1" ]; then
  cargo install --locked --version "${CARGO_C_VERSION}" cargo-c
fi

try_rustup() {
  "$@" && return 0
  printf 'WARNING: optional rustup command failed: %s\n' "$*" >&2
}

# A required add runs three times before it fails: under qemu-user rustup's download aborted once with SIGABRT mid-component (docs/linux-cross-failures.md#rustup-component-add-aborts-under-qemu-user).
rustup_required() {
  local attempt
  for attempt in 1 2 3; do
    "$@" && return 0
    printf 'WARNING: required rustup command failed (attempt %s of 3): %s\n' "${attempt}" "$*" >&2
    [ "${attempt}" -eq 3 ] || sleep 5
  done
  return 1
}

# Required: the runtime has no rustup, and cargo clippy would silently fall back to Ubuntu's older /bin toolchain.
rustup_required rustup component add clippy

# Required: without rustfmt a consumer's cargo fmt gate cannot run at all.
rustup_required rustup component add rustfmt

# Required: consumer lanes check wasm32 on stable, and the runtime has no rustup to add it.
rustup_required rustup target add wasm32-unknown-unknown

# Required: Cargokit builds an Android app's Rust for it, and adding it per build needs the network.
rustup_required rustup target add aarch64-linux-android

# Required on amd64 (CON239): OxidANT's push type-checks Windows on the GNU target, beside mingw in the package image.
if [ "${host_rust_target}" = x86_64-unknown-linux-gnu ]; then
  rustup_required rustup target add x86_64-pc-windows-gnu
fi

# Pinned nightly (a bare "nightly" floats to today's build).
: "${RUST_NIGHTLY_TOOLCHAIN:?install-rust.sh: RUST_NIGHTLY_TOOLCHAIN unset}"
nightly_toolchain="${RUST_NIGHTLY_TOOLCHAIN}-${host_rust_target}"
try_rustup rustup toolchain install "${nightly_toolchain}"
try_rustup rustup component add rust-src --toolchain "${nightly_toolchain}"
try_rustup rustup target add wasm32-unknown-unknown --toolchain "${nightly_toolchain}"

# Per-target callback: add the stable + pinned-nightly rust target.
add_rust_target() {
  local target="$1" rust_target
  rust_target="$(rust_target_triple_for_arch "${target}")" || {
    echo "Unsupported Rust target: ${target}" >&2
    exit 1
  }
  rustup target add "${rust_target}"
  try_rustup rustup target add --toolchain "${nightly_toolchain}" "${rust_target}"
}

# amd64 is included: the host/target arch itself must get its rust target added.
for_each_cross_target add_rust_target --include-amd64 "${rust_targets}"
