#!/usr/bin/env bash
# build_python.sh refreshes the target arch's apt index when its sources file survived a layer that wiped the lists.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
BUILD_PY="${TESTS_DIR}/../02-toolchain/python/build_python.sh"

_fns="$(t_fn_src "${BUILD_PY}" _python_cross_has_apt_index)"$'\n'"$(t_fn_src "${BUILD_PY}" _python_cross_target_apt_index)" || exit 1
_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# _run <sources-file-present 0|1> <index-present 0|1>: prints the actions the helper took.
_run() {
  rm -rf "${_work:?}/etc" "${_work:?}/lists"
  mkdir -p "${_work}/etc" "${_work}/lists"
  [ "$1" = 1 ] && : > "${_work}/etc/ubuntu-ports-arm64.sources"
  [ "$2" = 1 ] && : > "${_work}/lists/ports.ubuntu.com_ubuntu-ports_dists_resolute_main_binary-arm64_Packages.lz4"
  : > "${_work}/lists/archive.ubuntu.com_ubuntu_dists_resolute_main_binary-amd64_Packages"
  bash -c "warn() { echo \"WARN \$*\"; }
cross_apt_sources_file_for_arch() { printf '%s' '${_work}/etc/ubuntu-ports-'\"\$1\"'.sources'; }
ubuntu_default_archive_mirror_url() { echo archive; }
ubuntu_default_ports_mirror_url() { echo ports; }
ubuntu_arch_uses_ports() { [ \"\$1\" != amd64 ]; }
ubuntu_write_deb822_source() { echo \"WRITE \$1 \$2 \$4\"; : > \"\$1\"; }
apt-get() { echo \"APT \$*\"; }
apt_update_retry() { \"\$@\"; }
${_fns}
_python_cross_has_apt_index() { compgen -G '${_work}/lists/*_binary-'\"\$1\"'_Packages*' >/dev/null; }
_python_cross_target_apt_index arm64 resolute" 2>&1
}

t_case "a sources file without an index still updates (mutation)"
_out="$(_run 1 0)"
t_assert_contains "${_out}" "APT update -qq" "the file survived a lists wipe; without the update arm64 packages are unknown"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c '^WRITE' || true)" "the present file is kept"

t_case "a missing sources file is written, then the index is fetched"
_out="$(_run 0 0)"
t_assert_contains "${_out}" "WRITE ${_work}/etc/ubuntu-ports-arm64.sources ports arm64"
t_assert_contains "${_out}" "APT update -qq"

t_case "file and index present: no update (mutation)"
_out="$(_run 1 1)"
t_assert_eq "" "${_out}" "an update per target costs a full index fetch"

t_case "the index check matches the target arch only, compressed or not (mutation)"
_idx="$(t_fn_src "${BUILD_PY}" _python_cross_has_apt_index)" || exit 1
mkdir -p "${_work}/l2"
: > "${_work}/l2/archive_dists_resolute_main_binary-amd64_Packages"
t_assert_eq "no" "$(bash -c "${_idx}"$'\n'"_python_cross_has_apt_index arm64 '${_work}/l2' && echo yes || echo no")" \
  "the host's index is no arm64 index"
: > "${_work}/l2/ports_dists_resolute_main_binary-arm64_Packages.lz4"
t_assert_eq "yes" "$(bash -c "${_idx}"$'\n'"_python_cross_has_apt_index arm64 '${_work}/l2' && echo yes || echo no")"

t_summary
