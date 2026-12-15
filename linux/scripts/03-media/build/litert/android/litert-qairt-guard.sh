#!/usr/bin/env bash
# Neutralises upstream's unhashed QAIRT download; see docs/qnn-linux.md#no-staged-sdk-upstreams-unhashed-15-gb-download

# shellcheck source=litert-vendors-patch.sh
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/litert-vendors-patch.sh"

# Android stages do not source logging.sh.
_litert_qairt_log() { printf '[%s] %s\n' "$1" "$2" >&2; }

# $1 = LiteRT tree root (default ${LITERT_SRC}). Idempotent; the marker is the guard.
_litert_disable_qairt_header_download() {
    local tree="${1:-${LITERT_SRC:-}}"
    local vendors="${tree}/litert/vendors/CMakeLists.txt"
    [ -f "${vendors}" ] || { _litert_qairt_log WARN "QAIRT download patch: ${vendors} not found -- upstream layout moved"; return 0; }
    litert_vendors_branch_off "${vendors}" KATAGLYPHIS-NO-QAIRT-DOWNLOAD 'if(NOT QAIRT_HEADERS_DIR)' \
        "QAIRT download patch: no staged SDK, so upstream's unhashed QAIRT download stays off and Qualcomm dispatch stays OFF" || return 1
    _litert_qairt_log INFO "LiteRT: no QAIRT SDK staged -- upstream's unhashed QAIRT download disabled (Qualcomm dispatch OFF)"
}
