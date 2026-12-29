#!/usr/bin/env bash
# Fixture SDKs verify FFmpeg flags and canonical opt-ins without downloads or FFmpeg builds.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# shellcheck source=linux/scripts/tests/sourced-module-fixture.sh
source "${TESTS_DIR}/sourced-module-fixture.sh"
DNN="${TESTS_DIR}/../03-media/build/ffmpeg/ffmpeg-dnn-backends.sh"

t_case "ffmpeg-dnn-backends.sh exists and parses"
t_assert_ok test -f "${DNN}"
t_assert_ok bash -n "${DNN}"

t_export_pins TENSORFLOW_C_VERSION TENSORFLOW_C_SHA256
# Fake SDK layout so ensure_tensorflow_c_sdk short-circuits (cached-SDK check).
_sdk="$(mktemp -d)"
mkdir -p "${_sdk}/tensorflow-c/lib" "${_sdk}/tensorflow-c/include/tensorflow/c"
touch "${_sdk}/tensorflow-c/lib/libtensorflow.so" \
      "${_sdk}/tensorflow-c/include/tensorflow/c/c_api.h"

# _run_probe <0 = pkg-config path | 1 = synth-pkgconfig path>: prints the exported flag vars.
_run_probe() {
  t_run_sourced_module "${DNN}" "
    FFMPEG_SDK_CACHE='${_sdk}'
    ffmpeg_probe_pkg_config_feature() { return $1; }
    ffmpeg_enable_via_synth_pkgconfig() { return 0; }
  " "    ffmpeg_probe_libtensorflow >/dev/null
    t_fixture_fields \
      \"\${_FFMPEG_TF_EXTRA_CFLAGS:-}\" \"\${_FFMPEG_TF_EXTRA_LDFLAGS:-}\" \
      \"\${_FFMPEG_TF_EXTRA_LIBS:-}\" \"\${LD_LIBRARY_PATH:-}\"
  "
}

for _path in 0 1; do
  _label="pkg-config"; [ "${_path}" = "1" ] && _label="synth-pkgconfig"
  t_case "TF probe (${_label} path) runs to success"
  _out="$(_run_probe "${_path}")"
  t_assert_ok test -n "${_out}"
  IFS='|' read -r _cflags _ldflags _libs _ldpath <<< "${_out}"

  t_case "TF probe (${_label} path): _FFMPEG_TF_EXTRA_LIBS is exactly -lstdc++"
  t_assert_eq "-lstdc++" "${_libs}" "arch libs in the GLOBAL --extra-libs kill FFmpeg's executed sanity check"

  t_case "TF probe (${_label} path): no -ltensorflow anywhere in the extra flags"
  _flags_joined="${_cflags} ${_ldflags} ${_libs}"
  t_assert_ok bash -c "case '${_flags_joined}' in *-ltensorflow*) exit 1;; *) exit 0;; esac"

  t_case "TF probe (${_label} path): cflags/ldflags point into the SDK cache"
  t_assert_eq "-I${_sdk}/tensorflow-c/include" "${_cflags}"
  t_assert_eq "-L${_sdk}/tensorflow-c/lib" "${_ldflags}"

  t_case "TF probe (${_label} path): SDK lib dir exported on LD_LIBRARY_PATH (executed checks must load the .so)"
  t_assert_contains "${_ldpath}" "${_sdk}/tensorflow-c/lib"
done

rm -rf "${_sdk}"

# FFMPEG_ENABLE_TF keeps the large, optional TF C SDK off by default; ONNX Runtime stays ungated.
BUILD="${TESTS_DIR}/../03-media/build/ffmpeg/build-ffmpeg.sh"
VERSIONS="${TESTS_DIR}/../01-core/versions.env"
DOCKERFILE="${TESTS_DIR}/../../Dockerfile.media"

t_case "versions.env defines FFMPEG_ENABLE_TF and it defaults OFF (0)"
t_assert_ok grep -qE '^FFMPEG_ENABLE_TF=0$' "${VERSIONS}"

t_case "Dockerfile.media ARG FFMPEG_ENABLE_TF defaults OFF (0), matching versions.env"
t_assert_ok grep -qE '^ARG FFMPEG_ENABLE_TF=0$' "${DOCKERFILE}"

t_case "build-ffmpeg.sh gates --enable-libtensorflow behind is_truthy FFMPEG_ENABLE_TF"
t_assert_ok grep -qE 'is_truthy "\$\{FFMPEG_ENABLE_TF:-0\}" && ffmpeg_probe_libtensorflow' "${BUILD}"

t_case "ONNX Runtime backend is NOT gated by any FFMPEG_ENABLE toggle (stays always-on)"
# No FFMPEG_ENABLE_* guard may sit on the `if ffmpeg_probe_libonnxruntime` line.
t_assert_ok grep -qE '^\s*if ffmpeg_probe_libonnxruntime; then' "${BUILD}"

# An empty cache so the cached-SDK short-circuit cannot pre-empt the gate; downloads always fail.
_run_ensure() {
  local _cache _truthy
  _truthy="$(t_fn_src "${TESTS_DIR}/../01-core/platform.sh" is_truthy)" || return $?
  local _files
  _files="$(t_fn_src "${TESTS_DIR}/../03-media/core/common.sh" media_regular_files_present)" || return $?
  _cache="$(mktemp -d)"
  t_run_sourced_module "${DNN}" "
    set +e
    ${_truthy}
    ${_files}
    uname() { printf '%s\n' x86_64; }
    download_file() { echo UNVERIFIED; return 1; }
    download_verified_file() { echo \"VERIFIED \$2\"; return 1; }
    ${2:-}
    FFMPEG_SDK_CACHE='${_cache}'
    ${1:+FFMPEG_ENABLE_TF='$1'}
  " 'ensure_tensorflow_c_sdk 2>&1 || true'
  rm -rf "${_cache}"
}

t_case "ensure_tensorflow_c_sdk: gate FIRES when FFMPEG_ENABLE_TF unset (default off)"
_off_default="$(_run_ensure "")"
t_assert_contains "${_off_default}" "FFMPEG_ENABLE_TF is off"

t_case "ensure_tensorflow_c_sdk: gate FIRES when FFMPEG_ENABLE_TF=0"
_off_explicit="$(_run_ensure "0")"
t_assert_contains "${_off_explicit}" "FFMPEG_ENABLE_TF is off"

t_case "ensure_tensorflow_c_sdk: gate does NOT fire when FFMPEG_ENABLE_TF=1 (download path reached)"
_on="$(_run_ensure "1")"
t_assert_ok bash -c "case '${_on}' in *'FFMPEG_ENABLE_TF is off'*) exit 1;; *) exit 0;; esac"
t_assert_contains "${_on}" "Downloading TensorFlow C SDK"
t_assert_contains "${_on}" "VERIFIED ${TENSORFLOW_C_SHA256}" "the download is checked against the pin"

t_case "ensure_tensorflow_c_sdk: no hash, no download (mutation)"
_unpinned="$(_run_ensure "1" "unset TENSORFLOW_C_SHA256" 2>&1 || true)"
t_assert_contains "${_unpinned}" "TENSORFLOW_C_SHA256 unset"
t_assert_eq "0" "$(grep -c VERIFIED <<<"${_unpinned}" || true)" "neither downloader ran"


# Checked statically: the NVIDIA block runs only inside a CUDA image, which the standard lane never builds.
t_case "the NVIDIA FFmpeg flags stay redistributable (no nonfree pairing)"
_FFB="${TESTS_DIR}/../03-media/build/ffmpeg/build-ffmpeg.sh"
_ff_src="$(sed 's/#.*$//' "${_FFB}")"
t_assert_eq "0" "$(printf '%s' "${_ff_src}" | grep -c -- '--enable-cuda-nvcc' || true)" \
  "--enable-cuda-nvcc requires --enable-nonfree, which is incompatible with --enable-gpl here"
t_assert_eq "0" "$(printf '%s' "${_ff_src}" | grep -c -- '--enable-nonfree' || true)" \
  "--enable-nonfree would make the shipped FFmpeg non-redistributable"
# The hardware codecs stay; read from a file because a `bash -c` subshell cannot see the caller's locals.
_ff_stripped="$(mktemp)"
sed 's/#.*$//' "${_FFB}" > "${_ff_stripped}"
for _flag in nvenc nvdec cuvid ffnvcodec; do
  t_assert_ok grep -q -- "--enable-${_flag}" "${_ff_stripped}"
done
rm -f "${_ff_stripped}"

eval "$(t_fn_src "${DNN}" _ffmpeg_install_tensorflow_archive)"
_archive_root="$(mktemp -d)"
trap 'rm -rf "${_archive_root}"' EXIT
mkdir -p "${_archive_root}/input/lib" "${_archive_root}/input/include/tensorflow/c"
touch "${_archive_root}/input/lib/libtensorflow.so" "${_archive_root}/input/include/tensorflow/c/c_api.h"
command tar -czf "${_archive_root}/valid.tar.gz" -C "${_archive_root}/input" lib include
generate_pkgconfig_file() { printf 'fixture\n' > "$1"; }
_prepare_archive() {
  mkdir -p "${_archive_root}/$1/tensorflow-c"
  cp "${_archive_root}/valid.tar.gz" "${_archive_root}/$1/sdk.tar.gz"
}
_install_archive() {
  _ffmpeg_install_tensorflow_archive "${_archive_root}/$1" "${_archive_root}/$1/tensorflow-c" fixture sdk.tar.gz
}
t_case "a complete TensorFlow archive installs its advertised layout before writing its stamp"
_prepare_archive complete
t_assert_eq 0 "$(t_rc _install_archive complete)"
t_assert_ok test -f "${_archive_root}/complete/tensorflow-c/.complete-fixture"
t_assert_ok test -f "${_archive_root}/complete/tensorflow-c/lib/libtensorflow.so"
t_assert_ok test -f "${_archive_root}/complete/tensorflow-c/include/tensorflow/c/c_api.h"
t_assert_ok test -f "${_archive_root}/complete/tensorflow.pc"
t_case "a corrupt TensorFlow archive is removed and cannot leave a completion stamp"
_prepare_archive corrupt
printf broken > "${_archive_root}/corrupt/sdk.tar.gz"
t_assert_eq 1 "$(t_rc _install_archive corrupt)"
t_assert_fails test -e "${_archive_root}/corrupt/sdk.tar.gz"
t_assert_fails test -e "${_archive_root}/corrupt/tensorflow-c/.complete-fixture"
t_case "a partial TensorFlow layout cannot be stamped complete"
_prepare_archive partial
command tar -czf "${_archive_root}/partial/sdk.tar.gz" -C "${_archive_root}/input" lib
t_assert_eq 1 "$(t_rc _install_archive partial)"
t_assert_fails test -e "${_archive_root}/partial/tensorflow-c/.complete-fixture"
t_case "failed TensorFlow metadata generation cannot stamp an unusable SDK complete"
_prepare_archive metadata-failure
generate_pkgconfig_file() { return 1; }
t_assert_eq 1 "$(t_rc _install_archive metadata-failure)"
t_assert_fails test -e "${_archive_root}/metadata-failure/tensorflow-c/.complete-fixture"

t_case "retrying an unstamped TensorFlow SDK replaces partial trees without nesting them"
generate_pkgconfig_file() { printf 'fixture\n' > "$1"; }
t_assert_eq 0 "$(t_rc _install_archive metadata-failure)"
t_assert_ok test -f "${_archive_root}/metadata-failure/tensorflow-c/.complete-fixture"
t_assert_ok test -f "${_archive_root}/metadata-failure/tensorflow-c/lib/libtensorflow.so"
t_assert_fails test -d "${_archive_root}/metadata-failure/tensorflow-c/lib/lib"

t_summary
