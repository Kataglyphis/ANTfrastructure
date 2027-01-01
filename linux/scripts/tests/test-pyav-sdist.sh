#!/usr/bin/env bash
# build-pyav.sh's source and its failures, with a stub download; not covered: the compile, which needs the chain's FFmpeg.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
DIR="${TESTS_DIR}/../03-media/build/pyav"
SH="${DIR}/build-pyav.sh"
W="$(t_mktemp -d)"
for _fn in pyav_fetch pyav_fail main; do eval "$(t_fn_src "${SH}" "${_fn}")"; done
err() { printf 'ERR %s\n' "$*"; exit 1; }
info() { :; }
cleanup() { :; }
download_verified_file() {
  printf '%s %s\n' "$1" "$2" > "${W}/asked"
  mkdir -p "${W}/tree/av-${PYAV_VERSION}" && : > "${W}/tree/av-${PYAV_VERSION}/setup.py"
  tar -czf "$3" -C "${W}/tree" "av-${PYAV_VERSION}"
}
_fetch() { ( export SCRIPT_DIR="${1}" PYAV_SRC="${W}/src"; pyav_fetch ) 2>&1; }

t_case "the pinned PyAV has its sdist's checksum beside the script"
PYAV_VERSION="$(sed -n 's/^PYAV_VERSION=//p' "${TESTS_DIR}/../01-core/versions.env")"
t_assert_ok _fetch "${DIR}"
t_assert_grep "${W}/asked" "^https://files.pythonhosted.org/packages/source/a/av/av-${PYAV_VERSION}.tar.gz [0-9a-f]{64}$"
t_assert_ok test -f "${W}/src/setup.py"

t_case "a version without a checksum downloads nothing"
rm -f "${W}/asked"
PYAV_VERSION=0.0.1
t_assert_contains "$(_fetch "${DIR}")" "ERR PyAV wheel not built: sdist.sha256 names no av-0.0.1.tar.gz"
t_assert_fails test -e "${W}/asked"

t_case "an extension without an init function is refused: lld links GCC's slim LTO objects to nothing"
t_needs "a C compiler, readelf and python3" bash -c 'command -v gcc readelf python3'
eval "$(t_fn_src "${SH}" pyav_exports_module)"
export BUILD_PYTHON=python3
_wheel() {
  mkdir -p "${W}/$1/av"
  printf '%s\n' "$2" | gcc -shared -fPIC -x c -o "${W}/$1/av/_bundle.so" -
  (cd "${W}/$1" && python3 -m zipfile -c "../$1.whl" av)
}
_wheel full 'int PyInit__bundle(void) { return 0; }'
t_assert_ok pyav_exports_module "${W}/full.whl"
_wheel empty 'static int unused;'
t_assert_fails pyav_exports_module "${W}/empty.whl"
t_assert_contains "$(t_fn_src "${SH}" pyav_build_wheel)" "-ffat-lto-objects"

t_case "a PyAV that does not build stops the stage"
for _fn in pyav_preflight pyav_install_build_requirements pyav_fetch pyav_report pyav_build_free_threaded_wheel; do eval "${_fn}() { :; }"; done
pyav_build_wheel() { return 1; }
export PYAV_WHEELS_DIR="${W}/w" PYAV_FT_WHEELS_DIR="${W}/ft" FFMPEG_PREFIX=/x
t_assert_eq "ERR PyAV wheel not built: setup.py bdist_wheel failed (see the log above) rc=1" "$( (main) 2>&1 | tr '\n' ' '; echo "rc=${PIPESTATUS[0]}")"

t_summary
