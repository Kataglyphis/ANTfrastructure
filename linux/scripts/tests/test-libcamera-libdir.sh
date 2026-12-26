#!/usr/bin/env bash
# libcamera installs under lib on every lane, where the image's paths look, the media smoke fails a plugin that is not there, and GCC_VERSION is new enough for its werror; no meson or image runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CAM="${TESTS_DIR}/../03-media/build/libcamera/build-libcamera.sh"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-media.sh"
BUNDLE="${TESTS_DIR}/../06-packaging/gstreamer-bundle.sh"
RUNTIME="${TESTS_DIR}/../03-media/runtime/configure-runtime.sh"
_work="$(t_mktemp -d)"

t_case "libcamera's meson setup pins libdir to lib: native meson on Debian picks lib/<triplet>, cross picks lib"
t_assert_contains "$(sed -n '/^MESON_SETUP_ARGS=(/,/^)/p' "${CAM}")" '--libdir=lib' \
  "the amd64 plugin sat in lib/x86_64-linux-gnu/gstreamer-1.0, outside GST_PLUGIN_PATH, so bundles reported it missing"

t_case "GCC_VERSION builds libcamera with its own werror=true (GCC PR 122197, 16.2.0)"
_gcc_pin="$(sed -n 's/^GCC_VERSION=//p' "${TESTS_DIR}/../01-core/versions.env")"
t_assert_eq "16.2.0" "$(printf '%s\n' 16.2.0 "$_gcc_pin" | sort -V | head -n 1)" "GCC_VERSION=$_gcc_pin predates 16.2.0: its std::shared_ptr gives a false array-bounds warning"

t_case "every consumer of the layout reads lib/gstreamer-1.0 and lib"
for dockerfile in Dockerfile.media Dockerfile.package; do
  t_assert_contains "$(cat "${TESTS_DIR}/../../${dockerfile}")" 'GST_PLUGIN_PATH="${GSTREAMER_PREFIX}/lib/multiarch/gstreamer-1.0:${LIBCAMERA_PREFIX}/lib/gstreamer-1.0"' "${dockerfile}"
done
t_assert_contains "$(t_fn_src "${BUNDLE}" gst_copy)" 'dirs+=("${LIBCAMERA_PREFIX:-/opt/libcamera}/lib/gstreamer-1.0")' "the app bundle's default plugin dir"
t_assert_contains "$(cat "${RUNTIME}")" '000-libcamera.conf "/opt/libcamera/lib"' "the loader config"

eval "$(t_fn_src "${SMOKE}" _smoke_libcamera_plugin)"
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; }

t_case "the media smoke runs the plugin check"
t_assert_contains "$(cat "${SMOKE}")" '_smoke_libcamera_plugin "${LIBCAMERA_PREFIX:-/opt/libcamera}"'

t_case "a plugin under lib/gstreamer-1.0 passes"
mkdir -p "${_work}/good/lib/gstreamer-1.0"
: > "${_work}/good/lib/gstreamer-1.0/libgstlibcamera.so"
t_assert_contains "$(_smoke_libcamera_plugin "${_work}/good")" "PASS libcamera GStreamer plugin"

t_case "a plugin only under lib/<triplet>, the layout a native build left, fails"
mkdir -p "${_work}/native/lib/x86_64-linux-gnu/gstreamer-1.0"
: > "${_work}/native/lib/x86_64-linux-gnu/gstreamer-1.0/libgstlibcamera.so"
t_assert_contains "$(_smoke_libcamera_plugin "${_work}/native")" "FAIL libcamera GStreamer plugin missing from ${_work}/native/lib/gstreamer-1.0"

t_summary
