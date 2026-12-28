#!/usr/bin/env bash
# install-vvdec.sh up to its configure, with stub git and cmake: which linker the build inherits
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
VVDEC="${TESTS_DIR}/../03-media/build/gstreamer/common/install-vvdec.sh"

_WORK="$(mktemp -d)"
trap 'rm -rf "${_WORK}"' EXIT
mkdir -p "${_WORK}/bin"
_stub() { printf '#!/bin/sh\n%s\n' "$2" > "${_WORK}/bin/$1"; chmod +x "${_WORK}/bin/$1"; }
_stub ld.lld 'exit 0'
_stub git 'for d; do :; done; mkdir -p "$d"; printf "%s" "$d" > "$VVDEC_SEEN.tree"'
# The configure stops here, so nothing is built or installed.
_stub cmake 'printf "LDFLAGS=%s SHARED=%s\n" "${LDFLAGS:-}" "${CMAKE_SHARED_LINKER_FLAGS:-}" > "$VVDEC_SEEN"; exit 1'

_configure() {  # <LDFLAGS the stage exports>
  rm -f "${_WORK}/seen"
  env -u CMAKE_SHARED_LINKER_FLAGS PATH="${_WORK}/bin:${PATH}" VVDEC_SEEN="${_WORK}/seen" USE_CCACHE=0 USE_LLD=true \
    LDFLAGS="$1" VVDEC_VERSION=v0 bash "${VVDEC}" > "${_WORK}/out" 2>&1
  # A failed configure leaves the script's clone behind.
  rm -rf "$(cat "${_WORK}/seen.tree")"
  cat "${_WORK}/seen" 2>/dev/null || cat "${_WORK}/out"
}

t_case "vvdec never links with lld, which cannot read GCC's LTO objects"
_seen="$(_configure "")"
t_assert_contains "${_seen}" "LDFLAGS=" "the configure was reached"
t_assert_eq 0 "$(grep -c 'fuse-ld=lld' <<<"${_seen}")" "the stage's USE_LLD=true does not reach the link"

t_case "an lld flag the stage already exports is dropped, and the rest of LDFLAGS stays"
_seen="$(_configure "-fuse-ld=lld -Wl,-z,relro")"
t_assert_contains "${_seen}" "-Wl,-z,relro"
t_assert_eq 0 "$(grep -c 'fuse-ld=lld' <<<"${_seen}")"

t_summary
