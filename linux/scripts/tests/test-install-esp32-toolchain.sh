#!/usr/bin/env bash
# 06-packaging/install-esp32-toolchain.sh offline: arch and cross refusals, the pinned clone, the VERSION the contract reads; see docs/consumer-image-contract.md#the-esp32-s3-firmware-toolchains
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/install-esp32-toolchain.sh"
CORE="${TESTS_DIR}/../01-core"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# <snippet>: the installer's functions, a failure printed as DIE instead of exiting the test.
_run() {
  bash -c 'source "$4"; source "$1"
    esp_die() { printf "DIE %s\n" "$*"; exit 1; }
    eval "$3"' _ "${SUBJECT}" "${_work}" "$1" "${CORE}/platform.sh" 2>&1
}

t_case "amd64 and arm64 name their esp-rs host and pins; riscv64 has none"
t_assert_eq "x86_64-unknown-linux-gnu ESPUP_X86_64_SHA256 ESPFLASH_X86_64_SHA256" "$(_run 'esp_host amd64')"
t_assert_eq "aarch64-unknown-linux-gnu ESPUP_AARCH64_SHA256 ESPFLASH_AARCH64_SHA256" "$(_run 'esp_host arm64')"
t_assert_eq "no" "$(_run 'esp_host riscv64 && echo yes || echo no')"

t_case "riscv64 and a cross build record why they have no toolchains and download nothing"
for _c in riscv64:native amd64:cross; do
  _out="$(_run "download_verified_cached() { echo DOWNLOADED; }
    ESP32_HOME=\$2/esp-${_c%%:*}; ESP_ARCH=${_c%%:*} BUILD_MODE=${_c#*:} TR_CORE_DIR=${CORE} main; cat \"\${ESP32_HOME}/.esp32-off\"")"
  t_assert_contains "${_out}" "arch=${_c%%:*}" "${_c}"
  t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c DOWNLOADED || true)" "${_c}: nothing is downloaded"
done

t_case "the clone lands at exactly the pinned commit, and a commit the remote lacks stops the build (mutation)"
git init -q "${_work}/remote"
echo one > "${_work}/remote/README"
t_git_commit "${_work}/remote"
_head="$(git -C "${_work}/remote" rev-parse HEAD)"
_out="$(_run "esp_clone_at file://\$2/remote \$2/clone ${_head} && git -C \$2/clone rev-parse HEAD")"
t_assert_contains "${_out}" "${_head}"
_out="$(_run "esp_clone_at file://\$2/remote \$2/clone2 0123456789abcdef0123456789abcdef01234567")"
t_assert_contains "${_out}" "DIE file://${_work}/remote has no commit 0123456789abcdef0123456789abcdef01234567"

t_case "VERSION is the line the shipped-image contract compares, without its hello= field"
_out="$(_run 'ESP32_HOME=$2/esp ESPUP_VERSION=v0.19.0 ESPFLASH_VERSION=v4.6.0 ESP_RUST_TOOLCHAIN_VERSION=1.97.0.0 ESP_IDF_VERSION=v5.5.6
  ESP_WHO_COMMIT=b6ac2be404f65027ff3a2bc231a946d2d475ba91; mkdir -p "${ESP32_HOME}"; esp_write_env; cat "${ESP32_HOME}/VERSION"; grep -c RUSTUP_HOME "${ESP32_HOME}/env.sh"')"
t_assert_contains "${_out}" "espup=0.19.0 espflash=4.6.0 rust=1.97.0.0 idf=5.5.6 esp-who=b6ac2be404f6"
t_assert_contains "${_out}" "1" "env.sh points rustup at the ESP home, not the image's"

t_case "ESP-IDF's install.sh runs on a PATH without the image's venvs"
t_assert_eq "/opt/vulkan/bin:/usr/local/bin:/usr/bin" "$(_run 'esp_path_without_venvs /opt/vulkan/bin:/opt/venv/bin:/usr/local/bin:/opt/python/.venv/bin:/usr/bin')"

t_case "tool-pins.env pins every value the installer reads"
for _k in ESPUP_VERSION ESPUP_X86_64_SHA256 ESPUP_AARCH64_SHA256 ESPFLASH_VERSION ESPFLASH_X86_64_SHA256 ESPFLASH_AARCH64_SHA256 \
          ESP_RUST_TOOLCHAIN_VERSION ESP_IDF_VERSION ESP_IDF_COMMIT ESP_WHO_COMMIT; do
  t_assert_eq 1 "$(grep -c "^${_k}=" "${CORE}/tool-pins.env")" "${_k}"
done

t_summary
