#!/usr/bin/env bash
# Keeps upstream's unhashed vendor SDK downloads off; see docs/qnn-linux.md#no-staged-sdk-upstreams-unhashed-15-gb-download

# shellcheck source=litert-vendors-patch.sh
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/litert-vendors-patch.sh"

# Android stages do not source logging.sh.
_litert_qairt_log() { printf '[%s] %s\n' "$1" "$2" >&2; }

# <out array> <LiteRT tree root> <1 keeps Qualcomm for a staged QAIRT>: appends the vendor switches to the caller's array.
litert_vendor_fetch_args() {
    local out="$1" tree="$2" keep_qualcomm="${3:-0}"
    local vendors="${tree}/litert/vendors/CMakeLists.txt"
    [ -f "${vendors}" ] || { _litert_qairt_log FATAL "LiteRT vendor switches: ${vendors} not found -- upstream layout moved"; return 1; }
    litert_vendor_off "${out}" "${vendors}" LITERT_ENABLE_MEDIATEK 'if(LITERT_ENABLE_MEDIATEK AND NOT NEUROPILOT_HEADERS_DIR)' || return 1
    if [ "${keep_qualcomm}" != 1 ]; then
        litert_vendor_off "${out}" "${vendors}" LITERT_ENABLE_QUALCOMM 'if(LITERT_ENABLE_QUALCOMM AND NOT QAIRT_HEADERS_DIR)' || return 1
        _litert_qairt_log INFO "LiteRT: no QAIRT SDK staged -- Qualcomm dispatch OFF, so upstream's unhashed QAIRT download never runs"
    fi
    _litert_qairt_log INFO "LiteRT: MediaTek dispatch OFF, so upstream's unhashed NeuroPilot download never runs"
}
