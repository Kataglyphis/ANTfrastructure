#!/usr/bin/env bash
# The package list media final's install-deps.sh hands to apt; no apt runs, and the rest of the script is not covered.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
MEDIA_DEPS="${TESTS_DIR}/../03-media/runtime/install-deps.sh"
W="$(t_mktemp -d)"

t_case "media final adds an OpenBLAS for a +rocm twin only, and never names libc6 from FFmpeg's list"
_pk() {
  FFMPEG_PREFIX="${W}/ff" bash -c 'cross_build_is_active() { return 1; }; target_packages=(base)
'"$(sed -n '/^ffmpeg_manifest=/,/^if compgen -G/p' "${MEDIA_DEPS}" | sed "s#/opt/wheels#${W}/$1#")"'
printf "%s " "${target_packages[@]}"' 2>&1
}
mkdir -p "${W}/ff" "${W}/r" "${W}/r-free-threaded" "${W}/c"
printf '%s\n' libaom3 libc6 '' libc6-extra libx264-165 > "${W}/ff/runtime-apt-packages.txt"
: > "${W}/r-free-threaded/torch-2.15.0+rocm10.2-cp315-cp315t-linux_x86_64.whl"
: > "${W}/c/torch-2.15.0+openblas-cp315-cp315-linux_x86_64.whl"
t_assert_eq "base libavif16 libhdf5-310 libwebpdemux2 libaom3 libc6-extra libx264-165 libopenblas0 " "$(_pk r)"
t_assert_eq "base libavif16 libhdf5-310 libwebpdemux2 libaom3 libc6-extra libx264-165 " "$(_pk c)" "the CPU torch has its own helper"

t_summary
