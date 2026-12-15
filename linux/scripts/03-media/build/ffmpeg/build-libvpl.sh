#!/usr/bin/env bash
# Intel's oneVPL dispatcher at LIBVPL_VERSION, static and PIC inside FFmpeg's libraries as on Windows; sourced by build-ffmpeg.sh: docs/linux-accelerator-images.md#intel-gpu-user-space

ffmpeg_libvpl_url() { printf 'https://github.com/intel/libvpl/archive/refs/tags/v%s.tar.gz' "$1"; }

# Both pins, refused when empty or malformed: an unset pin means the version was not forwarded, never "take any".
ffmpeg_libvpl_pins_ok() {
    pin_format_ok LIBVPL_VERSION '^[0-9]+\.[0-9]+\.[0-9]+$' 'a pinned release' || return 1
    pin_format_ok LIBVPL_SHA256 '^[0-9a-f]{64}$' 'a 64-hex sha256'
}

# <prefix> <array name>: a static, PIC dispatcher; upstream leaves CXX_LIB unset, so its vpl.pc would link a C test without libstdc++.
ffmpeg_libvpl_cmake_args() {
    local -n _flca_out="$2"
    _flca_out=(-G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_INSTALL_PREFIX=$1" -DCMAKE_INSTALL_LIBDIR=lib
        -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=OFF -DINSTALL_EXAMPLES=OFF
        -DCXX_LIB=-lstdc++)
}

# <prefix>: fetch, verify, build and install the dispatcher; fails unless libvpl.a and vpl.pc landed.
ffmpeg_build_libvpl() {
    local prefix="$1" work="$1.build" archive
    local -a args=()
    ffmpeg_libvpl_pins_ok || return 1
    rm -rf "${work}" "${prefix}"; mkdir -p "${work}/src"
    archive="${work}/libvpl-${LIBVPL_VERSION}.tar.gz"
    download_verified_file "$(ffmpeg_libvpl_url "${LIBVPL_VERSION}")" "${LIBVPL_SHA256}" "${archive}" || return 1
    tar -xf "${archive}" -C "${work}/src" --strip-components=1 || return 1
    ffmpeg_libvpl_cmake_args "${prefix}" args
    append_cmake_cache_linker_args args || return $?
    if cross_build_is_active; then append_cmake_cross_args args; fi
    cmake -S "${work}/src" -B "${work}/build" "${args[@]}" || return 1
    run_cmake_build_with_fallback "${work}/build" "${NPROC:-2}" || return 1
    cmake --install "${work}/build" || return 1
    [ -f "${prefix}/lib/libvpl.a" ] && [ -f "${prefix}/lib/pkgconfig/vpl.pc" ] \
        || { echo "ERROR: libvpl ${LIBVPL_VERSION} installed no lib/libvpl.a and lib/pkgconfig/vpl.pc under ${prefix}" >&2; return 1; }
    grep -E '^Libs:.* -lstdc\+\+' "${prefix}/lib/pkgconfig/vpl.pc" >/dev/null \
        || { echo "ERROR: ${prefix}/lib/pkgconfig/vpl.pc does not link libstdc++; FFmpeg's C check cannot link the static dispatcher" >&2; return 1; }
}

# amd64 only: the pinned dispatcher ahead of every other vpl.pc on PKG_CONFIG_PATH, so FFmpeg's libvpl check finds ours.
ffmpeg_stage_libvpl() {
    local prefix="${FFMPEG_LIBVPL_PREFIX:-${TMPDIR:-/tmp}/libvpl-prefix}"
    [ "$(cross_target_arch)" = amd64 ] || return 0
    ffmpeg_build_libvpl "${prefix}" || die "amd64 ships Quick Sync, but the pinned libvpl did not build"
    export PKG_CONFIG_PATH="${prefix}/lib/pkgconfig${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}"
    echo "libvpl ${LIBVPL_VERSION} (static) staged at ${prefix}"
}
