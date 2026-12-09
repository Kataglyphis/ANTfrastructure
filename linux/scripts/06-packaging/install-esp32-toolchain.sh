#!/usr/bin/env bash
# The ESP32-S3 toolchains, so a firmware lane installs none: docs/consumer-image-contract.md#the-esp32-s3-firmware-toolchains
set -euo pipefail

: "${ESP32_HOME:=/opt/esp32}"
: "${IDF_PATH:=/opt/esp-idf}"
: "${IDF_TOOLS_PATH:=/opt/esp-idf-tools}"
: "${ESP_WHO_DIR:=/opt/esp-who}"
: "${TR_CORE_DIR:=$(cd "$(dirname "${BASH_SOURCE[0]}")/../01-core" 2>/dev/null && pwd || echo /opt/scripts/core)}"
: "${TOOL_PINS_ENV:=${TR_CORE_DIR}/tool-pins.env}"
export IDF_PATH IDF_TOOLS_PATH

esp_die() { printf 'install-esp32-toolchain: ERROR: %s\n' "$*" >&2; exit 1; }

# <dpkg arch>: "<rust host> <espup sha key> <espflash sha key>"; non-zero where esp-rs publishes no Linux build.
esp_host() {
  local triple key
  case "$1" in amd64|arm64) ;; *) return 1 ;; esac
  triple="$(arch_rust_target_triple_for "$1")"
  key="${triple%%-*}"
  key="${key^^}"
  printf '%s ESPUP_%s_SHA256 ESPFLASH_%s_SHA256\n' "${triple}" "${key}" "${key}"
}

# <url> <sha key> <out>: a pinned esp-rs release asset, verified.
esp_fetch() {
  download_verified_cached "$1" "${!2:?$2 is not pinned in tool-pins.env}" "$3" "${TEST_RUNTIMES_CACHE_DIR}" \
    || esp_die "the verified download of $1 failed"
}

# espup's Xtensa Rust and GCC in their own rustup home, beside the image's, and espflash.
esp_install_rust() {
  local host="$1" espup_key="$2" espflash_key="$3" tmp
  tmp="$(mktemp -d)"
  mkdir -p "${ESP32_HOME}/bin" "${ESP32_HOME}/rustup" "${ESP32_HOME}/cargo"
  esp_fetch "https://github.com/esp-rs/espup/releases/download/${ESPUP_VERSION:?}/espup-${host}" "${espup_key}" "${tmp}/espup"
  install -m 0755 "${tmp}/espup" "${ESP32_HOME}/bin/espup"
  esp_fetch "https://github.com/esp-rs/espflash/releases/download/${ESPFLASH_VERSION:?}/espflash-${host}.zip" "${espflash_key}" "${tmp}/espflash.zip"
  python3 -I -m zipfile -e "${tmp}/espflash.zip" "${ESP32_HOME}/bin/"
  chmod 0755 "${ESP32_HOME}/bin/espflash"
  RUSTUP_HOME="${ESP32_HOME}/rustup" CARGO_HOME="${ESP32_HOME}/cargo" \
    "${ESP32_HOME}/bin/espup" install --targets esp32s3 --toolchain-version "${ESP_RUST_TOOLCHAIN_VERSION:?}" \
      --export-file "${ESP32_HOME}/export-esp.sh" \
    || esp_die "espup ${ESPUP_VERSION} could not install the Xtensa toolchain ${ESP_RUST_TOOLCHAIN_VERSION}"
  rm -rf "${tmp}" "${ESP32_HOME}/rustup/downloads" "${ESP32_HOME}/rustup/tmp"
}

# <url> <dir> <commit>: a shallow clone at exactly <commit>, its submodules shallow too.
esp_clone_at() {
  local url="$1" dir="$2" commit="$3"
  rm -rf "${dir}"
  git init -q "${dir}"
  git -C "${dir}" remote add origin "${url}"
  git -C "${dir}" fetch -q --depth 1 origin "${commit}" || esp_die "${url} has no commit ${commit}"
  git -C "${dir}" checkout -q --detach FETCH_HEAD
  [ "$(git -C "${dir}" rev-parse HEAD)" = "${commit}" ] || esp_die "${dir} is not at ${commit}"
  git -C "${dir}" submodule update -q --init --recursive --depth 1 || esp_die "the submodules of ${url} at ${commit} did not check out"
}

# <PATH>: without its venvs; ESP-IDF refuses to make its Python env from inside one, and the image's PATH starts with /opt/venv.
esp_path_without_venvs() {
  local dir out=""
  local IFS=:
  for dir in $1; do
    case "${dir}" in */venv/*|*/.venv/*|*/venv|*/.venv) continue ;; esac
    out="${out:+${out}:}${dir}"
  done
  printf '%s\n' "${out}"
}

# ESP-IDF at the pinned tag's commit, with the esp32s3 tools and the Python env its install.sh verifies.
esp_install_idf() {
  esp_clone_at https://github.com/espressif/esp-idf.git "${IDF_PATH}" "${ESP_IDF_COMMIT:?}"
  # idf.py --version reads the tag; a fetch by commit carries none.
  git -C "${IDF_PATH}" tag "${ESP_IDF_VERSION:?}" HEAD
  env -u VIRTUAL_ENV PATH="$(esp_path_without_venvs "${PATH}")" "${IDF_PATH}/install.sh" esp32s3 || esp_die "ESP-IDF ${ESP_IDF_VERSION} install.sh esp32s3 failed"
  rm -rf "${IDF_TOOLS_PATH}/dist"
}

# One file a lane sources: both toolchains on PATH, the image's own rustup untouched.
esp_write_env() {
  cat > "${ESP32_HOME}/env.sh" <<ENV
# Sourced by a firmware build: cargo +esp, espflash and idf.py. docs/consumer-image-contract.md#the-esp32-s3-firmware-toolchains
export RUSTUP_HOME=${ESP32_HOME}/rustup
export IDF_PATH=${IDF_PATH} IDF_TOOLS_PATH=${IDF_TOOLS_PATH} ESP_WHO_DIR=${ESP_WHO_DIR}
export PATH=${ESP32_HOME}/bin:${ESP32_HOME}/cargo/bin:\${PATH}
. ${ESP32_HOME}/export-esp.sh
. ${IDF_PATH}/export.sh >/dev/null
ENV
  printf 'espup=%s espflash=%s rust=%s idf=%s esp-who=%s\n' "${ESPUP_VERSION#v}" "${ESPFLASH_VERSION#v}" \
    "${ESP_RUST_TOOLCHAIN_VERSION}" "${ESP_IDF_VERSION#v}" "${ESP_WHO_COMMIT:0:12}" > "${ESP32_HOME}/VERSION"
}

# The toolchains work offline: rustc names the Xtensa target, and ESP-IDF builds its hello_world for esp32s3.
esp_verify() {
  local probe
  probe="$(mktemp -d)"
  cp -R "${IDF_PATH}/examples/get-started/hello_world" "${probe}/"
  # shellcheck source=/dev/null
  ( . "${ESP32_HOME}/env.sh"
    targets="$(rustc +esp --print target-list)" && grep -qx xtensa-esp32s3-none-elf <<<"${targets}" || esp_die "rustc +esp lists no xtensa-esp32s3-none-elf"
    espflash --version >/dev/null || esp_die "espflash ${ESPFLASH_VERSION} does not run"
    cd "${probe}/hello_world"
    { idf.py set-target esp32s3 && idf.py build; } >/dev/null || esp_die "ESP-IDF ${ESP_IDF_VERSION} could not build hello_world for esp32s3"
    [ -s build/hello_world.bin ] || esp_die "the hello_world build wrote no build/hello_world.bin" )
  rm -rf "${probe}"
}

main() {
  local lib host espup_key espflash_key arch
  for lib in downloads.sh load-versions-env.sh platform.sh; do
    # shellcheck source=/dev/null
    source "${TR_CORE_DIR}/${lib}"
  done
  installer_pin_defaults
  load_versions_env "${TOOL_PINS_ENV}"
  arch="${ESP_ARCH:-$(dpkg --print-architecture)}"
  rm -rf "${ESP32_HOME:?}"
  mkdir -p "${ESP32_HOME}"
  if [ "${BUILD_MODE:-native}" = cross ] || ! read -r host espup_key espflash_key < <(esp_host "${arch}"); then
    printf 'reason=%s\narch=%s\n' "esp-rs publishes no ${arch} Linux toolchain, or this is a cross artifact build" "${arch}" > "${ESP32_HOME}/.esp32-off"
    echo "NOTE: no ESP32 toolchains for ${arch} (BUILD_MODE=${BUILD_MODE:-native})"
    return 0
  fi
  esp_install_rust "${host}" "${espup_key}" "${espflash_key}"
  esp_install_idf
  esp_clone_at https://github.com/espressif/esp-who.git "${ESP_WHO_DIR}" "${ESP_WHO_COMMIT:?}"
  esp_write_env
  esp_verify
  chmod -R a+rX "${ESP32_HOME}" "${IDF_PATH}" "${IDF_TOOLS_PATH}" "${ESP_WHO_DIR}"
  echo "OK: ESP32-S3 toolchains: $(cat "${ESP32_HOME}/VERSION")"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
