#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# The PyAV wheel against our FFmpeg. See docs/linux-cross-builds.md § Cross Python wheels

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"

case "${1:-}" in
  -h|--help)
    echo "Usage: $0"
    echo ""
    echo "Build the PyAV (av) wheel against the source-built FFmpeg."
    echo ""
    echo "Environment:"
    echo "  PYAV_VERSION     PyAV release tag without the leading v (required)"
    echo "  FFMPEG_PREFIX    FFmpeg install prefix (default: /opt/ffmpeg)"
    echo "  PYAV_WHEELS_DIR  Wheel output dir (default: /opt/pyav/wheels)"
    echo "  PYAV_FT_WHEELS_DIR  free-threaded twin output dir (default: /opt/pyav/wheels-free-threaded)"
    echo "  USE_CCACHE       Compile through sccache (default: true)"
    exit 0
    ;;
esac

# No PYAV_VERSION default on purpose: Dockerfile.media and versions.env (via media_common_init) set it.
: "${FFMPEG_PREFIX:=/opt/ffmpeg}"
: "${PYAV_WHEELS_DIR:=/opt/pyav/wheels}"
: "${PYAV_FT_WHEELS_DIR:=/opt/pyav/wheels-free-threaded}"
: "${PYAV_SRC:=${TMPDIR:-/tmp}/pyav-$$}"

BUILD_PYTHON=""
FFMPEG_LIBDIR=""
NPROC="$(media_jobs)"

# The final gate refuses an image without PyAV, hours later, so a missing wheel stops the stage here.
pyav_fail() {
    err "PyAV wheel not built: $*"
}

pyav_preflight() {
    if cross_build_is_active; then
        if ! cross_target_python_dev_ready; then
            pyav_fail "target Python $(cross_target_python_major_minor 2>/dev/null || echo '?') dev files are missing for $(cross_target_triplet 2>/dev/null || echo target)"
        fi
    fi

    # Explicit paths, never a glob-and-pick (backlog: nondeterministic file picks).
    local candidate
    for candidate in "${FFMPEG_PREFIX}/lib" "${FFMPEG_PREFIX}/lib64"; do
        if [ -f "${candidate}/libavcodec.so" ]; then
            FFMPEG_LIBDIR="${candidate}"
            break
        fi
    done
    [ -n "${FFMPEG_LIBDIR}" ] || pyav_fail "no libavcodec.so under ${FFMPEG_PREFIX}/lib or ${FFMPEG_PREFIX}/lib64"
    [ -f "${FFMPEG_PREFIX}/include/libavcodec/avcodec.h" ] \
        || pyav_fail "no ${FFMPEG_PREFIX}/include/libavcodec/avcodec.h"
    # --ffmpeg-dir pins this prefix over the cross pkg-config sysroot; it assumes <dir>/lib, so pyav_link_flags carries lib64.
    info "FFmpeg for PyAV: headers=${FFMPEG_PREFIX}/include libs=${FFMPEG_LIBDIR}"

    BUILD_PYTHON="$(host_python_bin)" || pyav_fail "no host Python interpreter"
    [ -x "${BUILD_PYTHON}" ] || pyav_fail "host Python ${BUILD_PYTHON} is not executable"
    info "Build interpreter: ${BUILD_PYTHON} ($("${BUILD_PYTHON}" --version 2>&1))"
}

# Re-pins PyAV's range: the base stage's `--upgrade cython` could have moved past its `<4`.
pyav_install_build_requirements() {
    if command -v uv >/dev/null 2>&1; then
        UV_PYTHON="${BUILD_PYTHON}" uv pip install --quiet \
            "setuptools>=78" "cython>=3.3.0,<4" wheel \
            || warn "could not refresh PyAV build requirements; using whatever the base stage installed"
    fi
    "${BUILD_PYTHON}" -c 'import setuptools, Cython, wheel' >/dev/null 2>&1 \
        || pyav_fail "build interpreter lacks setuptools/Cython/wheel"
    info "PyAV build requirements: Cython $("${BUILD_PYTHON}" -c 'import Cython; print(Cython.__version__)' 2>/dev/null || echo '?'), setuptools $("${BUILD_PYTHON}" -c 'import setuptools; print(setuptools.__version__)' 2>/dev/null || echo '?')"
}

# The sdist, not the tag: only it carries the generated Cython sources. Its checksum sits beside this script: an edit to versions.env rebuilds the compiler image.
pyav_fetch() {
    local ref="${PYAV_VERSION#v}" sha
    local sdist="av-${ref}.tar.gz"
    sha="$(awk -v name="${sdist}" '$2 == name { print $1 }' "${SCRIPT_DIR}/sdist.sha256")"
    [ -n "${sha}" ] || pyav_fail "sdist.sha256 names no ${sdist}; it moves with PYAV_VERSION"
    rm -rf "${PYAV_SRC}"
    mkdir -p "${PYAV_SRC}"
    info "Fetching ${sdist}"
    download_verified_file "https://files.pythonhosted.org/packages/source/a/av/${sdist}" "${sha}" "${PYAV_SRC}.tar.gz" \
        || pyav_fail "could not fetch ${sdist}"
    tar -xzf "${PYAV_SRC}.tar.gz" -C "${PYAV_SRC}" --strip-components=1 || pyav_fail "could not unpack ${sdist}"
    rm -f "${PYAV_SRC}.tar.gz"
    [ -f "${PYAV_SRC}/setup.py" ] || pyav_fail "PyAV ${ref} checkout has no setup.py"
    info "PyAV source: ${PYAV_SRC} (version $(sed -n 's/^__version__ = "\(.*\)"/\1/p' "${PYAV_SRC}/av/about.py" 2>/dev/null || echo '?'))"
}

# sccache wraps the COMPILE command only; the link keeps the bare compiler.
pyav_compile_cc() {
    local cc="$1"
    local _launcher
    media_compiler_launcher _launcher || return $?
    if [ -n "${_launcher}" ]; then
        printf '%s' "${_launcher} ${cc}"
        return 0
    fi
    printf '%s' "${cc}"
}

# -rpath-link, not just -L: GNU ld ignores -L for libav*.so's transitive DT_NEEDED entries.
pyav_link_flags() {
    local flags="-L${FFMPEG_LIBDIR} -Wl,-rpath,${FFMPEG_LIBDIR} -Wl,-rpath-link,${FFMPEG_LIBDIR}"
    local triplet="${CROSS_TARGET_TRIPLET:-}"
    if cross_build_is_active; then
        [ -n "${triplet}" ] || triplet="$(cross_target_triplet 2>/dev/null || true)"
        local dir
        for dir in "/usr/lib/${triplet}" "/lib/${triplet}"; do
            [ -n "${triplet}" ] && [ -d "${dir}" ] || continue
            flags="${flags} -L${dir} -Wl,-rpath-link,${dir}"
        done
        flags="${flags} --sysroot=/"
    fi
    printf '%s' "${flags}"
}

# [python] [wheel dir]: the GIL build by default; rc 1 on a failed setup.py, which the caller decides about.
pyav_build_wheel() {
    local python="${1:-${BUILD_PYTHON}}" wheel_dir="${2:-${PYAV_WHEELS_DIR}}"
    local cc ldshared cflags ldflags ext_suffix="" plat_tag=""
    local -a plat_args=()

    # Must run first: it exports CC/CROSS_TARGET_TRIPLET, which the flag builders read.
    if cross_build_is_active; then
        setup_linux_cross_env
    fi

    cc="${CC:-gcc}"
    # PyAV adds -flto, and lld links GCC's slim LTO objects into an empty module without an error.
    cflags="-O2 -ffat-lto-objects"
    ldflags="$(pyav_link_flags)"

    if cross_build_is_active; then
        local py_mm py_inc py_arch_inc
        if [ -n "${PYAV_TARGET_INCLUDE:-}" ]; then
            # The free-threaded twin: the target's X.Yt headers and suffix, from ft_target_resolve.
            py_inc="${PYAV_TARGET_INCLUDE}" py_arch_inc="${PYAV_TARGET_INCLUDE}" ext_suffix="${PYAV_TARGET_EXT_SUFFIX:?}"
        else
            py_mm="$(cross_target_python_major_minor)" || pyav_fail "cannot resolve the target Python version"
            py_inc="$(cross_target_python_include_dir)" || pyav_fail "cannot resolve the target Python include dir"
            py_arch_inc="$(cross_target_python_arch_include_dir 2>/dev/null || printf '%s' "${py_inc}")"
            ext_suffix=".cpython-${py_mm//./}-${CROSS_TARGET_TRIPLET}.so"
        fi
        # -I first: the TARGET Python headers win over the host ones build_ext appends.
        cflags="-I${py_arch_inc} -I${py_inc} --sysroot=/ ${cflags}"
        plat_tag="$(cross_wheel_platform_tag)" || pyav_fail "cannot resolve the target wheel platform tag"
        plat_args=(--plat-name "${plat_tag}")
        info "PyAV cross: triplet=${CROSS_TARGET_TRIPLET} ext_suffix=${ext_suffix} plat=${plat_tag}"
    fi

    ldshared="${cc} -shared"
    cc="$(pyav_compile_cc "${cc}")"
    info "PyAV compile: CC=${cc} LDSHARED=${ldshared} jobs=${NPROC}"

    (
        cd "${PYAV_SRC}" || exit 1
        export CC="${cc}"
        export LDSHARED="${ldshared}"
        export CFLAGS="${cflags}"
        export LDFLAGS="${LDFLAGS:+${LDFLAGS} }${ldflags}"
        if [ -n "${ext_suffix}" ]; then
            export SETUPTOOLS_EXT_SUFFIX="${ext_suffix}"
            export _PYTHON_HOST_PLATFORM="${plat_tag}"
        fi
        "${python}" setup.py "--ffmpeg-dir=${FFMPEG_PREFIX}" \
            build_ext -j "${NPROC}" \
            bdist_wheel "${plat_args[@]}" -d "${wheel_dir}"
    )
}

# <wheel>: 0 when each of its extensions exports an init function, for any target architecture.
pyav_exports_module() {
    local dir so found=0
    dir="$(mktemp -d)"
    "${BUILD_PYTHON}" -m zipfile -e "$1" "${dir}" || return 1
    while IFS= read -r so; do
        readelf -Ws --dyn-syms "${so}" | grep -Eq -e ' (GLOBAL|WEAK) +DEFAULT +[0-9]+ PyInit_' || { rm -rf "${dir}"; return 1; }
        found=1
    done < <(find "${dir}" -name '*.so')
    rm -rf "${dir}"
    [ "${found}" = 1 ] || return 1
}

# Report the RESULT (the extension actually inside the wheel), never just the intent.
pyav_report() {
    local wheel
    shopt -s nullglob
    local wheels=("${PYAV_WHEELS_DIR}"/av-*.whl)
    shopt -u nullglob
    [ "${#wheels[@]}" -gt 0 ] || pyav_fail "bdist_wheel produced no av-*.whl in ${PYAV_WHEELS_DIR}"
    for wheel in "${wheels[@]}"; do
        info "Built $(basename "${wheel}")"
        pyav_exports_module "${wheel}" || pyav_fail "$(basename "${wheel}") holds no module Python can load"
    done
}

# The same tree again on a free-threaded venv; every PyAV extension sees Python, so all of them recompile.
pyav_build_free_threaded_wheel() {
    local ftvenv="${TMPDIR:-/tmp}/pyav-ft-venv" ftdist="${TMPDIR:-/tmp}/pyav-ft-dist" t0
    # shellcheck source=../../free-threaded-wheels.sh
    source "${SCRIPT_DIR}/../../free-threaded-wheels.sh" || err "PyAV: free-threaded-wheels.sh is not mounted; its RUN needs the per-file mount"
    ft_twin_start av "${ftvenv}" "${BUILD_PYTHON}" setuptools cython wheel \
        || { [ $? -eq 1 ] && return 0; err "PyAV: the free-threaded twin cannot be built (see above)"; }
    t0="$(date +%s)"
    # Empty on a native build; a cross one compiles against the target's X.Yt tree.
    PYAV_TARGET_INCLUDE="${FT_TARGET_INCLUDE:-}" PYAV_TARGET_EXT_SUFFIX="${FT_TARGET_EXT_SUFFIX:-}" \
        pyav_build_wheel "${ftvenv}/bin/python" "${ftdist}" || err "PyAV: the free-threaded setup.py bdist_wheel failed (see the log above)"
    info "PyAV: free-threaded extensions built in $(( $(date +%s) - t0 ))s"
    ft_twin_store_built "${ftdist}" "${PYAV_FT_WHEELS_DIR}" || err "PyAV: no proved free-threaded twin (see above)"
    rm -rf "${ftvenv}" "${ftdist}"
}

cleanup() {
    rm -rf "${PYAV_SRC}"
}

main() {
    # EXIT trap, not a tail call: pyav_fail exits from several depths.
    trap cleanup EXIT
    mkdir -p "${PYAV_WHEELS_DIR}" "${PYAV_FT_WHEELS_DIR}"
    info "build-pyav: version=${PYAV_VERSION} ffmpeg=${FFMPEG_PREFIX} out=${PYAV_WHEELS_DIR}"
    pyav_preflight
    pyav_install_build_requirements
    pyav_fetch
    pyav_build_wheel || pyav_fail "setup.py bdist_wheel failed (see the log above)"
    pyav_report
    pyav_build_free_threaded_wheel
}

main "$@"
