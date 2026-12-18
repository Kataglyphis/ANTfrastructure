#!/usr/bin/env bash
# The ESP add-on's tools, run as its runtime user (uid 1001, not root); see docs/addon-images.md#the-esp-add-on-latest-esp
set -euo pipefail

_SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=linux/scripts/06-packaging/smoke-common.sh
source "${_SCRIPT_DIR}/smoke-common.sh"

: "${ESP32_ENV:?ESP32_ENV names the env file the image sets}"
_esp_ok=0

# Runs the command in a subshell that has sourced the env file, as a firmware build does.
_in_esp_env() {
  # shellcheck source=/dev/null
  ( . "${ESP32_ENV}" && "$@" )
}

_esp_row() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then
    pass "${name}"
    _esp_ok=$((_esp_ok + 1))
  else
    fail "${name}"
  fi
}

_esp_row "env file is readable" test -r "${ESP32_ENV}"
_esp_row "espflash runs" _in_esp_env espflash --version
_esp_row "Xtensa target is known" _in_esp_env sh -c 'rustc +esp --print target-list | grep -qx xtensa-esp32s3-none-elf'
_esp_row "cargo +esp runs" _in_esp_env cargo +esp --version
_esp_row "idf.py runs" _in_esp_env idf.py --version
_esp_row "ESP-WHO tree is present" _in_esp_env sh -c 'test -d "${ESP_WHO_DIR}"'

# The consumer contract's esp32 row, judged here because :latest no longer carries the stack.
# shellcheck source=linux/scripts/06-packaging/runtime-consumer-contract.sh
source "${_SCRIPT_DIR}/runtime-consumer-contract.sh"

# <probe text>: one row; only OK holds, since a SKIP or payload-off here would mean the add-on ships no ESP stack.
esp_contract_row() {
  local line
  line="$(_consumer_image_tool_verdict esp32 "$1")"
  case "${line}" in
    OK\ *) pass "consumer contract: ${line#OK }"; _esp_ok=$((_esp_ok + 1)) ;;
    *) fail "consumer contract: ${line}" ;;
  esac
}

esp_contract_row "$(bash -c "$(_consumer_esp32_probe)" 2>/dev/null)"

[ "${_esp_ok}" -gt 0 ] || { printf 'esp-smoke: asserted nothing\n' >&2; exit 1; }
smoke_summary
