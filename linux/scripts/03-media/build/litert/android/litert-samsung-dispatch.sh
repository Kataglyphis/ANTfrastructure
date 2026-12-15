#!/usr/bin/env bash
# LITERT_SAMSUNG_DISPATCH switches LiteRT's Samsung Exynos dispatch; see docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off
# shellcheck disable=SC2034 # LITERT_SAMSUNG_CMAKE_ARGS is read by build-android.sh's cmake call

# shellcheck source=litert-vendors-patch.sh
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/litert-vendors-patch.sh"

_litert_samsung_log() { printf '[%s] %s\n' "$1" "$2" >&2; }

# $1 = LiteRT tree root, $2 = build dir. Sets LITERT_SAMSUNG_CMAKE_ARGS; any value but 0 or 1 fails.
litert_samsung_dispatch_cmake_args() {
    LITERT_SAMSUNG_CMAKE_ARGS=()
    case "${LITERT_SAMSUNG_DISPATCH:-}" in
        0) _litert_samsung_dispatch_off "$1" "$2" ;;
        1) _litert_samsung_dispatch_on "$2" ;;
        *) _litert_samsung_log FATAL "LITERT_SAMSUNG_DISPATCH='${LITERT_SAMSUNG_DISPATCH:-}' is not 0 or 1 (not forwarded? see Dockerfile.android ARG/ENV)"
           return 1 ;;
    esac
}

# Any non-empty LITECORE_HEADERS_DIR force-enables Samsung, and an empty one fetches unhashed, so the stub needs the patch.
_litert_samsung_dispatch_off() {
    local vendors="$1/litert/vendors/CMakeLists.txt" stub="$2/_litecore-absent"
    [ -f "${vendors}" ] || { _litert_samsung_log FATAL "Samsung dispatch OFF: ${vendors} not found -- upstream layout moved"; return 1; }
    litert_vendors_branch_off "${vendors}" KATAGLYPHIS-NO-SAMSUNG-DISPATCH 'if(LITECORE_HEADERS_DIR AND NOT LITERT_ENABLE_SAMSUNG)' \
        "Samsung dispatch OFF: LITERT_SAMSUNG_DISPATCH=0, so the stub LITECORE_HEADERS_DIR must not force-enable it" || return 1
    mkdir -p "${stub}"
    LITERT_SAMSUNG_CMAKE_ARGS=("-DLITERT_ENABLE_SAMSUNG:BOOL=OFF" "-DLITECORE_HEADERS_DIR=${stub}")
    _litert_samsung_log INFO "LiteRT: LITERT_SAMSUNG_DISPATCH=0 -- Samsung Exynos dispatch OFF, LiteCore not fetched (owner exception: Samsung's portal answers 403; see docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off)"
}

# Samsung re-packs an archive under the same name, so a checksum failure means re-pin from the live file, never relax the check.
_litert_samsung_dispatch_on() {
    : "${LITECORE_VERSION:?LITECORE_VERSION not forwarded into the android stage (see Dockerfile.android ARG/ENV)}"
    : "${LITECORE_SHA256:?LITECORE_SHA256 not forwarded into the android stage (see Dockerfile.android ARG/ENV)}"
    local root="$1/_litecore" url rc=0 what include
    url="https://soc-developer.semiconductor.samsung.com/api/v1/resource/download-file/ai-litecore-ubuntu2404-v${LITECORE_VERSION}.tar.gz"
    mkdir -p "${root}"
    download_verified_file "${url}" "${LITECORE_SHA256}" "${root}/litecore.tar.gz" 2>"${root}/fetch.err" || rc=$?
    cat "${root}/fetch.err" >&2
    if [ "${rc}" -ne 0 ]; then
        what="download failed: neither the asset mirror nor Samsung served the archive"
        if grep -qi -e 'checksum verification FAILED' "${root}/fetch.err"; then
            what="checksum failed: the archive does not match LITECORE_SHA256"
        fi
        _litert_samsung_log FATAL "Samsung AI LiteCore v${LITECORE_VERSION} download or checksum failed -- ${what} (${url}). See docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off"
        return 1
    fi
    tar -xzf "${root}/litecore.tar.gz" -C "${root}" || return 1
    include="${root}/exynos-ai-litecore-v${LITECORE_VERSION}/include"
    [ -f "${include}/graph_wrapper_api.h" ] \
        || { _litert_samsung_log FATAL "${include}/graph_wrapper_api.h missing from the LiteCore archive"; return 1; }
    LITERT_SAMSUNG_CMAKE_ARGS=("-DLITERT_ENABLE_SAMSUNG:BOOL=ON" "-DLITECORE_HEADERS_DIR=${include}")
    _litert_samsung_log INFO "LiteRT: LITERT_SAMSUNG_DISPATCH=1 -- Samsung Exynos dispatch ON (LiteCore v${LITECORE_VERSION} headers from ${include})"
}

# $1 = configured build dir: the Samsung dispatch target exists exactly when the switch is 1.
litert_samsung_dispatch_verify() {
    local cache="$1/CMakeCache.txt" ninja="$1/build.ninja" want=OFF
    [ "${LITERT_SAMSUNG_DISPATCH:-}" = 1 ] && want=ON
    grep -qx -e "LITERT_ENABLE_SAMSUNG:BOOL=${want}" "${cache}" \
        || { _litert_samsung_log FATAL "LITERT_SAMSUNG_DISPATCH=${LITERT_SAMSUNG_DISPATCH:-} but ${cache} lacks LITERT_ENABLE_SAMSUNG:BOOL=${want}"; return 1; }
    if [ "${want}" = ON ]; then
        grep -qF -e 'LiteRtDispatch_Samsung' "${ninja}" \
            || { _litert_samsung_log FATAL "LITERT_SAMSUNG_DISPATCH=1 but ${ninja} builds no libLiteRtDispatch_Samsung.so"; return 1; }
    elif grep -qF -e 'LiteRtDispatch_Samsung' "${ninja}"; then
        _litert_samsung_log FATAL "LITERT_SAMSUNG_DISPATCH=0 but ${ninja} still builds libLiteRtDispatch_Samsung.so"
        return 1
    fi
    _litert_samsung_log INFO "LiteRT: Samsung Exynos dispatch is ${want} in the configured build, as LITERT_SAMSUNG_DISPATCH=${LITERT_SAMSUNG_DISPATCH} asks"
}
