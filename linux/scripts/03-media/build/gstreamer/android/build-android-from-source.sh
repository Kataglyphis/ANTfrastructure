#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../android-build-preamble.sh"

# Arguments
GST_VERSION="${GSTREAMER_VERSION:?build-android-from-source.sh: GSTREAMER_VERSION unset}"
ANDROID_SDK="${ANDROID_HOME:-/opt/android-sdk}"
ANDROID_NDK="${ANDROID_NDK_HOME:-${ANDROID_HOME:-/opt/android-sdk}/ndk/${ANDROID_NDK_VERSION:?build-android-from-source.sh: ANDROID_NDK_VERSION unset}}"
INSTALL_PATH="${GSTREAMER_ROOT_ANDROID:-/opt/android/gstreamer}"
TARGET_ARCH="${TARGET_ARCH:-${TARGETARCH:-arm64}}"

while [[ $# -gt 0 ]]; do
  case $1 in
    --gst-version=*) GST_VERSION="${1#*=}"; shift ;;
    --android-sdk=*) ANDROID_SDK="${1#*=}"; shift ;;
    --android-ndk=*) ANDROID_NDK="${1#*=}"; shift ;;
    --android-api=*) ANDROID_API_LEVEL="${1#*=}"; shift ;;
    --prefix=*)      INSTALL_PATH="${1#*=}"; shift ;;
    --target-arch=*) TARGET_ARCH="${1#*=}"; shift ;;
    --with-onnx-inference) shift ;;
    *) shift ;;
  esac
done

export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true

if [ -f /opt/scripts/core/cross-env.sh ]; then
    # shellcheck disable=SC1091
    source /opt/scripts/core/cross-env.sh
fi

android_build_preamble_init "GStreamer Android build" "${ANDROID_API_LEVEL:-34}"

if [ -f /opt/scripts/core/platform.sh ]; then
    source /opt/scripts/core/platform.sh || exit $?
else
    source "${SCRIPT_DIR}/../../../../01-core/platform.sh" || exit $?
fi

declare -F host_python_path >/dev/null || { echo "Error: platform.sh lacks host_python_path" >&2; exit 1; }

resolve_host_python() {
    if command -v host_python_bin >/dev/null 2>&1; then
        host_python_bin
        return
    fi

    host_python_path explicit
}

patch_cerbero_system_m4_usage() {
    local autoconf_recipe="recipes/build-tools/autoconf.recipe"
    local libtool_recipe="recipes/build-tools/libtool.recipe"

    [ -f "${autoconf_recipe}" ] || return 0
    [ -f "${libtool_recipe}" ] || return 0

    android_apply_patch cerbero/001-drop-m4-dependency.patch \
      "$(pwd)" "Cerbero drop m4 dependency from autoconf/libtool recipes"
}

# <tag> <dead url prefix> <live url prefix>: the live host serves the byte-identical tarball, still guarded by the recipe's checksum.
cerbero_redirect_source_host() {
    local tag="$1" dead="$2" live="$3" f patched=0
    while IFS= read -r f; do
        [ -n "${f}" ] || continue
        sed -i "s|${dead}|${live}|g" "${f}"
        patched=$((patched + 1))
    done < <(grep -rlF -e "${dead}" recipes/ packages/ 2>/dev/null || true)
    echo "cerbero: ${dead} -> ${live} (${patched} file(s) patched, ${tag})"
}

override_pkgconfig_dead_mirror() {
    # PKGCFG-MIRROR: macports serves the byte-identical tarball.
    cerbero_redirect_source_host PKGCFG-MIRROR https://gstreamer.freedesktop.org/src/mirror/pkg-config https://distfiles.macports.org/pkgconfig/pkg-config
    cerbero_redirect_source_host PKGCFG-MIRROR https://pkgconfig.freedesktop.org/releases https://distfiles.macports.org/pkgconfig
    if [ -f recipes/pkg-config.recipe ]; then
        echo "cerbero: pkg-config mirror override → $(grep -m1 "url = " recipes/pkg-config.recipe | tr -d ' ') (PKGCFG-MIRROR)"
    else
        echo "WARNING: recipes/pkg-config.recipe missing — the pkg-config mirror override found no recipe" >&2
    fi
}

# A textual read of executable python: callers must refuse whatever it cannot parse.
_cerbero_recipe_str() {
    sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*f\\{0,1\\}['\"]\\([^'\"]*\\)['\"].*/\\1/p" "$1" | head -1
}

_cerbero_soundtouch_archive_url() {
    local ver="$1" nam="$2" url_tpl="$3" url
    # ver/nam are spliced into a sed replacement and a URL, so only a plain version/name charset passes.
    case "${ver}${nam}" in
        *[!A-Za-z0-9._+-]*)
            echo "WARNING: soundtouch name/version have unexpected characters ('${nam}' '${ver}'); leaving recipe as-is" >&2
            return 1 ;;
    esac

    # The recipe's own url: a hardcoded one would re-pin over upstream's fix once the recipe moves source.
    url="$(printf '%s' "${url_tpl}" | sed \
        -e "s|%(version)s|${ver}|g" -e "s|%(name)s|${nam}|g" \
        -e "s|{version}|${ver}|g" -e "s|{name}|${nam}|g")"
    case "${url}" in
        *'%('*|*'{'*)
            echo "WARNING: soundtouch url '${url_tpl}' has placeholders this script cannot expand; leaving recipe as-is" >&2
            return 1 ;;
    esac
    # Only a Forgejo auto-archive justifies trading the pinned hash for TLS plus the tag.
    case "${url}" in
        https://codeberg.org/*/archive/*) ;;
        *)
            echo "WARNING: soundtouch no longer fetches a Codeberg auto-archive (${url}); TOFU re-pin SKIPPED, upstream's tarball_checksum stands" >&2
            return 1 ;;
    esac

    printf '%s' "${url}"
}

override_soundtouch_codeberg_checksum() {
    # Forgejo re-compresses Codeberg auto-archives, so the hash drifts while the source does not.
    local recipe="recipes/soundtouch.recipe"
    [ -f "${recipe}" ] || return 0
    command -v curl >/dev/null 2>&1 && command -v sha256sum >/dev/null 2>&1 || {
        echo "WARNING: curl/sha256sum unavailable; cannot dynamic-pin soundtouch checksum" >&2
        return 0
    }

    local ver nam cur url_tpl url tmp actual
    ver="$(_cerbero_recipe_str "${recipe}" version)"
    nam="$(_cerbero_recipe_str "${recipe}" name)"
    url_tpl="$(_cerbero_recipe_str "${recipe}" url)"
    cur="$(sed -n "s/^[[:space:]]*tarball_checksum[[:space:]]*=[[:space:]]*['\"]\([0-9a-fA-F]*\)['\"].*/\1/p" "${recipe}" | head -1)"
    if [ -z "${ver}" ] || [ -z "${cur}" ] || [ -z "${nam}" ] || [ -z "${url_tpl}" ]; then
        echo "WARNING: could not parse soundtouch name/version/url/checksum from recipe; leaving as-is" >&2
        return 0
    fi
    url="$(_cerbero_soundtouch_archive_url "${ver}" "${nam}" "${url_tpl}")" || return 0

    tmp="$(mktemp)"
    if curl -fsSL --retry 3 --retry-all-errors --connect-timeout 20 -o "${tmp}" "${url}"; then
        # `|| actual=""` keeps a failing sha256sum under pipefail from aborting before the guard below.
        actual="$(sha256sum "${tmp}" | awk '{print $1}')" || actual=""
        if [ -z "${actual}" ]; then
            echo "WARNING: could not hash the fetched soundtouch archive; leaving recipe as-is" >&2
        elif [ "${actual}" != "${cur}" ]; then
            sed -i "s/${cur}/${actual}/g" "${recipe}"
            echo "Re-pinned soundtouch tarball checksum ${cur} -> ${actual} (live Codeberg archive ${ver})"
        else
            echo "soundtouch tarball checksum already matches live Codeberg archive (${cur})"
        fi
    else
        echo "WARNING: could not pre-fetch soundtouch archive to re-pin checksum; leaving recipe as-is" >&2
    fi
    rm -f "${tmp}"
}

override_glib_libiconv_dep() {
    # CERB-ICONV: see docs/upstreamable-patches.md § 17. cerbero: glib does not declare its libiconv dependency on Android
    local recipe="recipes/glib.recipe"
    [ -f "${recipe}" ] || {
        echo "WARNING: recipes/glib.recipe missing - glib<-libiconv dep NOT declared (CERB-ICONV)" >&2
        return 0
    }
    if grep -q "CERB-ICONV" "${recipe}"; then
        echo "cerbero: glib <- libiconv dep already declared (CERB-ICONV)"
        return 0
    fi

    cp "${recipe}" "${recipe}.cerb-iconv.bak"
    sed -i \
      -e "s|^\([[:space:]]*\)if self.config.target_platform == Platform.ANDROID and DistroVersion.get_android_api_version(self.config.target_distro_version) < 28:|\1if self.config.target_platform == Platform.ANDROID:  # CERB-ICONV: declare on every API level (link-order race)|" \
      "${recipe}"

    if ! grep -q "CERB-ICONV" "${recipe}"; then
        mv -f "${recipe}.cerb-iconv.bak" "${recipe}"
        echo "WARNING: glib's API<28 libiconv guard not found (upstream reformat?) - dep NOT declared (CERB-ICONV)" >&2
        return 0
    fi
    # Recipes are exec'd python, so compile() catches a botched sed now instead of hours into the build.
    if command -v python3 >/dev/null 2>&1 \
       && ! python3 -c "import sys; compile(open(sys.argv[1]).read(), sys.argv[1], 'exec')" "${recipe}" 2>/dev/null; then
        mv -f "${recipe}.cerb-iconv.bak" "${recipe}"
        echo "WARNING: glib<-libiconv edit broke recipe syntax - reverted (CERB-ICONV)" >&2
        return 0
    fi
    rm -f "${recipe}.cerb-iconv.bak"
    echo "cerbero: glib <- libiconv dep -> $(grep -m1 "CERB-ICONV" "${recipe}" | sed 's/^[[:space:]]*//')"
}

# Concurrency: override with JOBS, or tune ANDROID_GSTREAMER_PER_JOB_MB.
PER_JOB_MB="${ANDROID_GSTREAMER_PER_JOB_MB:-1500}"

# Pass the cap: this lane OOMs at media_jobs' generic per-job budget.
[ -n "${JOBS:-}" ] || JOBS="$(media_jobs "${PER_JOB_MB}")"

export JOBS
export CMAKE_BUILD_PARALLEL_LEVEL="${JOBS}"
export MAKEFLAGS="-j${JOBS}"
export NINJAFLAGS="-j${JOBS}"

export CARGO_BUILD_JOBS="${JOBS}"
# Capping codegen units caps the RAM each crate takes.
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS="${JOBS}"

echo "Using JOBS=${JOBS} (CMAKE_BUILD_PARALLEL_LEVEL=${CMAKE_BUILD_PARALLEL_LEVEL}, CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS}, per_job_mb=${PER_JOB_MB})"

# Host dependencies
echo "==> Pre-installing dependencies..."
apt_update_retry apt-get update
apt-get install -y --no-install-recommends \
    autotools-dev automake autoconf libtool g++ autopoint \
    make cmake ninja-build bison flex nasm pkg-config \
    libxv-dev libx11-dev libx11-xcb-dev libpulse-dev \
    gettext build-essential libxext-dev libxi-dev \
    x11proto-record-dev libxrender-dev libgl1-mesa-dev \
    libxfixes-dev libxdamage-dev libxcomposite-dev libasound2-dev \
    gperf wget libxtst-dev libxrandr-dev libglu1-mesa-dev \
    libegl1-mesa-dev git m4 xutils-dev ccache \
    libssl-dev

# Cerbero checkout
cd /opt
if [ ! -d "cerbero" ]; then
    # Hard-fail on a missing tag: cerbero pins every downstream GStreamer source, so a moving branch is unreproducible.
    echo "==> Cloning cerbero at pinned tag: $GST_VERSION"
    if ! git clone --depth 1 --branch "$GST_VERSION" https://gitlab.freedesktop.org/gstreamer/cerbero.git; then
        echo "Error: cerbero has no tag '$GST_VERSION'." >&2
        echo "       Fix GSTREAMER_VERSION in versions.env (or add a 40-hex CERBERO_COMMIT" >&2
        echo "       pin there and extend this clone) — refusing the moving-branch fallback." >&2
        exit 1
    fi
    cd cerbero
else
    cd cerbero
fi

patch_cerbero_system_m4_usage
override_soundtouch_codeberg_checksum
override_pkgconfig_dead_mirror
# SPANDSP-MIRROR: soft-switch.org now redirects to an unrelated site and serves HTML; GStreamer's mirror has the recipe's tarball.
cerbero_redirect_source_host SPANDSP-MIRROR https://www.soft-switch.org/downloads/spandsp/ https://gstreamer.freedesktop.org/src/mirror/
# ZBAR-MIRROR: linuxtv.org answers every non-browser client with a JavaScript bot challenge (2026-10-29); the Wayback Machine's id_ view serves the recipe's byte-identical tarball.
cerbero_redirect_source_host ZBAR-MIRROR https://linuxtv.org/downloads/zbar/ https://web.archive.org/web/2025id_/https://linuxtv.org/downloads/zbar/
override_glib_libiconv_dep

# Python venv
HOST_PYTHON="$(resolve_host_python)"
export UV_PYTHON="${HOST_PYTHON}" \
       MEDIA_HOST_PYTHON="${HOST_PYTHON}"
uv venv --seed --python "${HOST_PYTHON}" .venv
source .venv/bin/activate
export UV_PYTHON="${VIRTUAL_ENV}/bin/python" \
       MEDIA_HOST_PYTHON="${VIRTUAL_ENV}/bin/python"
uv pip install distro "setuptools==70.0.0" wheel

# Build host
BUILD_ARCH=$(uname -m)
case "$BUILD_ARCH" in
    x86_64|amd64) CERBERO_HOST_ARCH="X86_64" ;;
    aarch64|arm64) CERBERO_HOST_ARCH="ARM64" ;;
    *) echo "Unsupported: $BUILD_ARCH"; exit 1 ;;
esac

# Target architecture
case "$TARGET_ARCH" in
    arm64|aarch64)
        CERBERO_TARGET_ARCH="ARM64"
        CONFIG_NAME="android_arm64"
        ;;
    amd64|x86_64|x64)
        CERBERO_TARGET_ARCH="X86_64"
        CONFIG_NAME="android_x86_64"
        ;;
    riscv64|riscv|rv64*)
        CERBERO_TARGET_ARCH="RISCV64"
        CONFIG_NAME="android_riscv64"
        ;;
    armv7|arm)
        CERBERO_TARGET_ARCH="ARMv7"
        CONFIG_NAME="android_armv7"
        ;;
    *)
        echo "Unsupported target: $TARGET_ARCH"
        exit 1
        ;;
esac

# Cerbero state dir: see docs/build-cache-tiers.md § 1.1 The cerbero state cachemount (CERB-CACHE)
CERBERO_HOME="${CERBERO_HOME:-/var/cache/cerbero}"

# CERB-HOME-GUARD: CERBERO_HOME's contents get rm -rf'd, so only a dedicated state dir is accepted.
cerbero_home_reject() {
    echo "ERROR: CERBERO_HOME='${CERBERO_HOME}' is not a usable cerbero state dir: $1" >&2
    echo "       Its CONTENTS are rm -rf'd on cleanup and on CERBERO_CACHE_RESET=1." >&2
    echo "       Use a dedicated path, e.g. the default /var/cache/cerbero (the" >&2
    echo "       BuildKit cachemount target); do NOT point it at the checkout." >&2
    exit 1
}
case "${CERBERO_HOME}" in
    /*) ;;
    *) cerbero_home_reject "must be an absolute path" ;;
esac
case "${CERBERO_HOME}" in
    *//*|*/./*|*/../*|*/.|*/..)
        cerbero_home_reject "must be normalized (no '//', '.' or '..' components)" ;;
esac
CERBERO_HOME="${CERBERO_HOME%/}"
[ -n "${CERBERO_HOME}" ] || cerbero_home_reject "must not be the filesystem root"
[ "$(dirname "${CERBERO_HOME}")" != "/" ] \
    || cerbero_home_reject "must not be a top-level directory (/opt would erase the SDK/NDK/GCC)"
# The checkout /opt/cerbero is deleted after the build: reject it and every ancestor of it.
# shellcheck disable=SC2194  # the constant subject is deliberate: the VARIABLE
# is the pattern here, which is what tests "is CERBERO_HOME an ancestor of it?"
case "/opt/cerbero/" in
    "${CERBERO_HOME}"/*)
        cerbero_home_reject "would delete the cerbero checkout at /opt/cerbero" ;;
esac
# State inside the checkout is deleted with it, so nothing would ever resume.
case "${CERBERO_HOME}/" in
    /opt/cerbero/*)
        cerbero_home_reject "must not live inside the cerbero checkout /opt/cerbero (deleted after the build)" ;;
esac

CERBERO_PREFIX="${CERBERO_HOME}/dist/android_${TARGET_ARCH}"
mkdir -p "${CERBERO_HOME}"
mkdir -p "${CERBERO_PREFIX}"

cerbero_state_is_mounted() {
    # Uncertain means "not mounted": the cleanup then deletes the state instead of baking it into a layer.
    [ -d "${CERBERO_HOME}" ] || return 1
    grep -qF " ${CERBERO_HOME} " /proc/self/mountinfo 2>/dev/null && return 0
    local dev_state dev_parent
    dev_state="$(stat -c %d "${CERBERO_HOME}" 2>/dev/null)" || return 1
    dev_parent="$(stat -c %d "$(dirname "${CERBERO_HOME}")" 2>/dev/null)" || return 1
    if [ -n "${dev_state}" ] && [ "${dev_state}" != "${dev_parent}" ]; then return 0; fi
    return 1
}

cerbero_state_empty() {
    local state_dir="$1"
    find "${state_dir}" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
}

# Contents only: rm -rf on the mountpoint itself fails EBUSY after emptying it and kills the run.
CERBERO_CACHE_RESET="${CERBERO_CACHE_RESET:-0}"
if [ "${CERBERO_CACHE_RESET}" = "1" ]; then
    echo "==> CERBERO_CACHE_RESET=1 — clearing ${CERBERO_HOME} for a cold cerbero build"
    cerbero_state_empty "${CERBERO_HOME}"
fi

if cerbero_state_is_mounted; then
    # Log the price: this store trades host disk for restartability.
    CERBERO_STATE_SIZE_ON_ENTRY="$(du -sh "${CERBERO_HOME}" 2>/dev/null | cut -f1 || echo unknown)"
    if [ -f "${CERBERO_HOME}/cache-file.cache" ]; then
        echo "==> cerbero state cache HIT: resuming from ${CERBERO_HOME} (${CERBERO_STATE_SIZE_ON_ENTRY} on the cachemount, CERB-CACHE)"
    else
        echo "==> cerbero state cache MISS: ${CERBERO_HOME} is mounted but cold (${CERBERO_STATE_SIZE_ON_ENTRY}, CERB-CACHE)"
    fi
else
    echo "WARNING: ${CERBERO_HOME} is NOT a cachemount — this run cannot resume, and its" >&2
    echo "         state is deleted at the end instead of shipping in the layer (CERB-CACHE)" >&2
fi

# <dir>: cerbero hard-codes `ccache` as its wrapper, so a shim of that name hands each compile to the one resolver's launcher.
cerbero_compiler_cache_shim() {
    local dir="$1" launcher q
    if ! declare -F _resolve_compiler_cache_launcher >/dev/null || ! declare -F setup_sccache >/dev/null; then
        echo "ERROR: cerbero's compiler cache needs 01-core/compiler-cache.sh, the one resolver" >&2
        return 1
    fi
    launcher="$(_resolve_compiler_cache_launcher)" || return 1
    [ -n "${launcher}" ] || return 0
    q="$(printf '%q' "${launcher}")"
    mkdir -p "${dir}"
    # ccache's own commands (-s, -z, --version) mean nothing to sccache; refusing them keeps a caller from misreading it.
    {
        printf '#!/usr/bin/env bash\nlauncher=%s\n' "${q}"
        cat <<'SHIM'
# vvdec's CMake launches ccache on top of cerbero's; sccache refuses a wrapper, and the pair waits for two compile slots.
while [ "${1##*/}" = ccache ]; do shift; done
case "${1:-}" in ""|-*) printf 'ccache shim: "%s" is a ccache command; this build caches through %s\n' "${1:-}" "${launcher}" >&2; exit 2 ;; esac
exec "${launcher}" "$@"
SHIM
    } > "${dir}/ccache"
    chmod 755 "${dir}/ccache"
    printf '%s\n' "${launcher}"
}

CERBERO_CACHE_SHIM_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cerbero-cache-shim.XXXXXX")"
CERBERO_CACHE_LAUNCHER="$(cerbero_compiler_cache_shim "${CERBERO_CACHE_SHIM_DIR}")" || exit 1
CERBERO_USE_CCACHE=False
[ -z "${CERBERO_CACHE_LAUNCHER}" ] || CERBERO_USE_CCACHE=True

# API level to cerbero's DistroVersion
CERBERO_VARIANTS_OVERRIDE=""

# Cerbero's bundled riscv64 Android config requires API 35 and disables Rust.
if [ "${CERBERO_TARGET_ARCH}" = "RISCV64" ]; then
    DISTRO_VERSION="ANDROID_VANILLAICECREAM"
    CERBERO_VARIANTS_OVERRIDE="variants.override('norust')"
    echo "==> Note: Using ANDROID_VANILLAICECREAM for Android riscv64 (Cerbero requirement)"
elif [ "$ANDROID_API_LEVEL" -ge 26 ]; then
    DISTRO_VERSION="ANDROID_OREO"           # API 26+ - Use Oreo for all newer versions
    echo "==> Note: Using ANDROID_OREO for API ${ANDROID_API_LEVEL} (highest available in GStreamer 1.26.9)"
elif [ "$ANDROID_API_LEVEL" -ge 24 ]; then
    DISTRO_VERSION="ANDROID_NOUGAT"         # API 24-25 - Nougat
elif [ "$ANDROID_API_LEVEL" -ge 23 ]; then
    DISTRO_VERSION="ANDROID_MARSHMALLOW"    # API 23 - Marshmallow
elif [ "$ANDROID_API_LEVEL" -ge 21 ]; then
    DISTRO_VERSION="ANDROID_LOLLIPOP_MR1"   # API 21-22 - Lollipop
elif [ "$ANDROID_API_LEVEL" -ge 19 ]; then
    DISTRO_VERSION="ANDROID_KITKAT"         # API 19 - KitKat
else
    echo "Error: Minimum Android API level is 19"
    exit 1
fi

# Cerbero config
cat > ${CONFIG_NAME}.cbc <<EOF
import os
from cerbero.config import Architecture, Distro, Platform, DistroVersion

# Build host configuration
arch = Architecture.${CERBERO_HOST_ARCH}
platform = Platform.LINUX

# Target configuration
target_platform = Platform.ANDROID
target_distro = Distro.ANDROID
target_arch = Architecture.${CERBERO_TARGET_ARCH}
target_distro_version = DistroVersion.${DISTRO_VERSION}

# Android-specific paths
os.environ['ANDROID_SDK_ROOT'] = "${ANDROID_SDK}"
os.environ['ANDROID_NDK_HOME'] = "${ANDROID_NDK}"

android_sdk = "${ANDROID_SDK}"
android_ndk = "${ANDROID_NDK}"

# Build paths
home_dir = "${CERBERO_HOME}"
prefix = "${CERBERO_PREFIX}"
sources = os.path.join(home_dir, "sources")
logs = os.path.join(home_dir, "logs")
cache_file = os.path.join(home_dir, "cache-file.cache")

# Build configuration
${CERBERO_VARIANTS_OVERRIDE}
interactive = False

# FD-OUTAGE (2026-08-24): give every tarball fetch a second freedesktop mirror
# base. Cerbero 1.29.2 hardcodes DEFAULT_MIRRORS =
# ['https://gstreamer.freedesktop.org/src/mirror'] (cerbero/config.py:46) as the
# ONLY fallback, and that base has been flapping 503 since the upstream
# restructure (measured 503-unconditional 2026-08-23; measured intermittent
# 503/200 2026-08-24 — and .../data/src/mirror flaps too, but independently, so
# two bases beat one). extra_mirrors is a first-class config property
# (config.py:321, default [] at :745) that _parse() picks up from this .cbc
# (config.py:956ff) and that ALSO propagates to build_tools_config
# (config.py:908) — so build-tools recipes like pkg-config-dist are covered.
# Fallback order per source.py get_fallback_urls() (:100-114): extra_mirrors
# namespaced ({mirror}/{name}/{fname}) come FIRST, then DEFAULT_MIRRORS
# namespaced (skipped when the primary already starts with it), then
# extra_mirrors flat ({mirror}/{fname}); shell.py download() (:368) tries the
# primary URL first and then walks that list, 2 tries each. Net effect: a
# transient 503 on any single path no longer kills the lane.
extra_mirrors = ['https://gstreamer.freedesktop.org/data/src/mirror']

# Toolchain configuration
allow_system_libs = False
use_ccache = ${CERBERO_USE_CCACHE}
EOF

echo "==> Configuration created:"
echo "    Build Host: ${CERBERO_HOST_ARCH}"
echo "    Target: ${CERBERO_TARGET_ARCH}"
echo "    API Level: ${ANDROID_API_LEVEL} (using ${DISTRO_VERSION})"
echo "    Cerbero Home: ${CERBERO_HOME}"
echo "    Prefix: ${CERBERO_PREFIX}"
# Proof-of-effect: the mirror line as WRITTEN into the .cbc, not the heredoc source.
echo "    Extra mirrors: $(grep -m1 '^extra_mirrors = ' "${CONFIG_NAME}.cbc" || echo 'MISSING — FD-OUTAGE fallback NOT configured') (FD-OUTAGE)"

# Cerbero's curl has a connect timeout but no stall timeout; a sourceforge mirror held one open for hours. See docs/linux-cross-failures.md#cerbero-a-fetch-hangs-for-hours-on-a-stalled-mirror
cerbero_curl_stall_guard() {
    CURL_HOME="${CERBERO_HOME}/curl-home"
    mkdir -p "${CURL_HOME}"
    printf 'speed-time = 60\nspeed-limit = 1024\n' > "${CURL_HOME}/.curlrc"
    export CURL_HOME
}

# A 200 error page fails the checksum, which cerbero does not retry or mirror: re-run the fetch alone. See docs/linux-cross-failures.md#cerbero-a-checksum-fails-once
cerbero_fetch_package_retry() {
    local attempt
    cerbero_curl_stall_guard
    for attempt in 1 2 3; do
        uv run ./cerbero-uninstalled -c "${CONFIG_NAME}.cbc" "${CERBERO_JOBS_ARGS[@]}" fetch-package gstreamer-1.0 && return 0
        echo "WARNING: cerbero fetch-package failed (attempt ${attempt}/3); retrying the downloads only" >&2
        [ "${attempt}" -eq 3 ] || sleep 30
    done
    return 1
}

# Try to pass the job limit through Cerbero's CLI if supported (different Cerbero versions vary).
CERBERO_JOBS_ARGS=()
if CERBERO_HELP="$(uv run ./cerbero-uninstalled --help 2>&1)" && grep -q -- '--jobs' <<<"${CERBERO_HELP}"; then
    CERBERO_JOBS_ARGS+=(--jobs "${JOBS}")
elif CERBERO_HELP="$(uv run ./cerbero-uninstalled --help 2>&1)" && grep -q -- '-j' <<<"${CERBERO_HELP}"; then
    CERBERO_JOBS_ARGS+=(-j "${JOBS}")
else
    echo "==> Note: Cerbero CLI has no --jobs/-j; relying on env (MAKEFLAGS/CMAKE_BUILD_PARALLEL_LEVEL/NINJAFLAGS)"
fi

# Build
(
    unset RUSTUP_HOME CARGO_HOME RUSTC_WRAPPER
    # cerbero's cargo inherits this environment, so gst-plugins-rs compiles through the same launcher.
    setup_sccache || exit 1
    [ -z "${CERBERO_CACHE_LAUNCHER}" ] || export PATH="${CERBERO_CACHE_SHIM_DIR}:${PATH}"
    export DEBIAN_FRONTEND=noninteractive
    export M4=/usr/bin/m4
    export SETUPTOOLS_USE_DISTUTILS=local
    
    export ANDROID_SDK_ROOT="${ANDROID_SDK}"
    export ANDROID_NDK_HOME="${ANDROID_NDK}"
    
    # Cerbero's bootstrap would apt-get these without -y; fail here, as a swallowed outage resurfaces hours later.
    echo "==> Installing system packages required by Cerbero (non-interactive)"
    apt_update_retry apt-get update
    apt-get install -y --no-install-recommends \
        autoconf automake autopoint autotools-dev binutils bison build-essential \
        ccache cmake curl flex g++ gettext git gperf libasound2-dev libclang-dev \
        libcurl4-openssl-dev libdrm-dev libegl1-mesa-dev libgl1-mesa-dev \
        libglu1-mesa-dev libpulse-dev libssl-dev libtool libva-dev libx11-dev \
        libx11-xcb-dev libxcomposite-dev libxdamage-dev libxext-dev libxfixes-dev \
        libxi-dev libxrandr-dev libxrender-dev libxtst-dev libxv-dev m4 make nasm \
        ninja-build pkg-config python3-dev python3-setuptools x11proto-record-dev \
        xutils-dev

    echo "==> Running Cerbero Bootstrap..."
    uv run ./cerbero-uninstalled -c ${CONFIG_NAME}.cbc "${CERBERO_JOBS_ARGS[@]}" bootstrap
    
    echo "==> Fetching GStreamer's sources..."
    cerbero_fetch_package_retry || exit 1

    echo "==> Building GStreamer..."
    uv run ./cerbero-uninstalled -c ${CONFIG_NAME}.cbc "${CERBERO_JOBS_ARGS[@]}" package gstreamer-1.0
)

# Extract package
mkdir -p "$INSTALL_PATH"

echo "==> Searching for package..."
PACKAGE_FILE=""
while IFS= read -r candidate; do
    case "${candidate}" in
        *-runtime.tar.*) ;; # prefer non-runtime if available
        *) PACKAGE_FILE="${candidate}"; break ;;
    esac
done < <(find . -name "gstreamer-1.0-*android*.tar.*" -type f 2>/dev/null | sort)

if [ -z "${PACKAGE_FILE}" ]; then
    PACKAGE_FILE=$(find . -name "gstreamer-1.0-*android*.tar.*" -type f 2>/dev/null | sort | head -n 1)
fi

if [ -z "$PACKAGE_FILE" ]; then
    echo "Error: Package not found. Listing all tar files:"
    find . -name "*.tar.*" -type f 2>/dev/null || echo "No tar files found"
    exit 1
fi

echo "==> Extracting: $PACKAGE_FILE"

# Avoid "Cannot open: Not a directory" due to previous partial extractions
if [ -z "${INSTALL_PATH}" ] || [ "${INSTALL_PATH}" = "/" ]; then
    echo "Refusing to extract into unsafe INSTALL_PATH='${INSTALL_PATH}'"
    exit 1
fi

rm -rf "${INSTALL_PATH}"
mkdir -p "${INSTALL_PATH}"

tar -xf "$PACKAGE_FILE" -C "$INSTALL_PATH" --strip-components=1

echo ""
echo "==> ✓ Success!"
echo "==> GStreamer ${GST_VERSION} for Android ${TARGET_ARCH} (API ${ANDROID_API_LEVEL})"
echo "==> Installed to: $INSTALL_PATH"
echo ""

# Cleanup (CERB-CACHE): state not on a cachemount is deleted, or it would ship in the layer.
echo "==> Cleaning up the Cerbero checkout..."
CERBERO_SIZE=$(du -sh /opt/cerbero 2>/dev/null | cut -f1 || echo "unknown")
cd /
rm -rf /opt/cerbero
echo "==> Removed the Cerbero checkout (freed ${CERBERO_SIZE})."

if cerbero_state_is_mounted; then
    # Success path only: the pickle marks the rest built, and sources/local keeps the next run network-independent.
    find "${CERBERO_HOME}/sources" -mindepth 1 -maxdepth 1 ! -name local -exec rm -rf {} + 2>/dev/null || true
    echo "==> Kept cerbero state on the cachemount ${CERBERO_HOME} ($(du -sh "${CERBERO_HOME}" 2>/dev/null | cut -f1 || echo unknown)) for the next attempt."
else
    CERBERO_STATE_SIZE=$(du -sh "${CERBERO_HOME}" 2>/dev/null | cut -f1 || echo "unknown")
    cerbero_state_empty "${CERBERO_HOME}"
    echo "==> No cerbero cachemount: emptied ${CERBERO_HOME} (freed ${CERBERO_STATE_SIZE}) to keep it out of the image."
fi
