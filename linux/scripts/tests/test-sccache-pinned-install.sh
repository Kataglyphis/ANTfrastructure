#!/usr/bin/env bash
# base-image.sh's install_sccache_pinned: the asset URL per arch, no download without a pin, and the install and work directories.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

FN="$(t_fn_src "${TESTS_DIR}/../01-core/base-image.sh" install_sccache_pinned)" || exit 1

# _install_probe <machine> <stubs> [VAR=value...]: install_sccache_pinned for that machine, its downloads and installs replaced by the <stubs> definitions; the first output line, through sed, since head's early exit SIGPIPEs the probe before it cleans up.
_install_probe() {
  local machine="$1" stubs="$2"
  shift 2
  env "$@" bash -c 'eval "$1"; _stub_machine="$2"
    uname() { printf "%s\n" "${_stub_machine}"; }
    '"${stubs}"'
    install_sccache_pinned' _ "${FN}" "${machine}" 2>&1 | sed -n 1p
}

# _url <machine> [VAR=value...]: the URL the installer asks for, or what it logged instead.
_url() {
  local machine="$1"; shift
  _install_probe "${machine}" 'log() { echo "LOG $*"; }; warn() { echo "WARN $*"; }
    download_verified_file() { echo "URL $1 SHA $2"; return 1; }' "$@"
}

PINS=(SCCACHE_LINUX_VERSION=0.18.0-1bd7432-pr2809 SCCACHE_LINUX_X86_64_SHA256=aa
  SCCACHE_LINUX_AARCH64_SHA256=bb SCCACHE_LINUX_RISCV64_SHA256=cc)
HUB=https://github.com/Kataglyphis/ANTfrastructure/releases/download/sccache-v

t_case "the hub's release, by the same asset names as upstream's, for all three arches"
t_assert_eq "URL ${HUB}0.18.0-1bd7432-pr2809/sccache-v0.18.0-1bd7432-pr2809-x86_64-unknown-linux-musl.tar.gz SHA aa" \
  "$(_url x86_64 "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}")"
t_assert_eq "URL ${HUB}0.18.0-1bd7432-pr2809/sccache-v0.18.0-1bd7432-pr2809-aarch64-unknown-linux-musl.tar.gz SHA bb" \
  "$(_url aarch64 "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}")"
t_assert_eq "URL ${HUB}0.18.0-1bd7432-pr2809/sccache-v0.18.0-1bd7432-pr2809-riscv64gc-unknown-linux-musl.tar.gz SHA cc" \
  "$(_url riscv64 "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}")"

t_case "mozilla's release is one pin away, and without a download base nothing is downloaded"
t_assert_eq "URL https://github.com/mozilla/sccache/releases/download/v0.19.0/sccache-v0.19.0-x86_64-unknown-linux-musl.tar.gz SHA aa" \
  "$(_url x86_64 SCCACHE_LINUX_VERSION=0.19.0 SCCACHE_LINUX_X86_64_SHA256=aa SCCACHE_LINUX_DOWNLOAD_BASE=https://github.com/mozilla/sccache/releases/download/v)"
t_assert_contains "$(_url x86_64 "${PINS[@]}")" "WARN SCCACHE_LINUX_DOWNLOAD_BASE unset"

t_case "no pinned SHA or no asset for the arch: nothing is downloaded"
t_assert_contains "$(_url riscv64 SCCACHE_LINUX_VERSION=0.18.0)" "WARN no SHA256 pinned for sccache/riscv64gc-unknown-linux-musl"
t_assert_contains "$(_url s390x "${PINS[@]}")" "LOG No pinned sccache asset for s390x"

# The host is a literal so a revert to mozilla's base fails here; the version is read, so a bump needs no edit.
PIN_FILE="${VERSIONS_ENV:-${TESTS_DIR}/../01-core/versions.env}"
shipped() { sed -n "s/^$1=//p" "${PIN_FILE}" | head -n 1; }
VER="$(shipped SCCACHE_LINUX_VERSION)"
SHIPPED=(SCCACHE_LINUX_VERSION="${VER}" SCCACHE_LINUX_DOWNLOAD_BASE="$(shipped SCCACHE_LINUX_DOWNLOAD_BASE)"
  SCCACHE_LINUX_X86_64_SHA256="$(shipped SCCACHE_LINUX_X86_64_SHA256)"
  SCCACHE_LINUX_AARCH64_SHA256="$(shipped SCCACHE_LINUX_AARCH64_SHA256)"
  SCCACHE_LINUX_RISCV64_SHA256="$(shipped SCCACHE_LINUX_RISCV64_SHA256)")

t_case "the shipped pins install the hub release's asset for each arch, at its pinned digest"
t_assert_eq "URL ${HUB}${VER}/sccache-v${VER}-x86_64-unknown-linux-musl.tar.gz SHA $(shipped SCCACHE_LINUX_X86_64_SHA256)" \
  "$(_url x86_64 "${SHIPPED[@]}")"
t_assert_eq "URL ${HUB}${VER}/sccache-v${VER}-aarch64-unknown-linux-musl.tar.gz SHA $(shipped SCCACHE_LINUX_AARCH64_SHA256)" \
  "$(_url aarch64 "${SHIPPED[@]}")"
t_assert_eq "URL ${HUB}${VER}/sccache-v${VER}-riscv64gc-unknown-linux-musl.tar.gz SHA $(shipped SCCACHE_LINUX_RISCV64_SHA256)" \
  "$(_url riscv64 "${SHIPPED[@]}")"
t_assert_eq "3" "$(for k in SCCACHE_LINUX_X86_64_SHA256 SCCACHE_LINUX_AARCH64_SHA256 SCCACHE_LINUX_RISCV64_SHA256; do shipped "$k"; done | grep -cE '^[0-9a-f]{64}$')"

# _dest <machine> [VAR=value...]: the path the owner's install writes to, with the download, tar and install stubbed so nothing is written.
_dest() {
  local machine="$1"; shift
  _install_probe "${machine}" 'log() { :; }; warn() { :; }
    download_verified_file() { return 0; }; tar() { return 0; }
    install() { printf "%s\n" "${@: -1}"; }' "$@"
}

t_case "an image installs to /usr/local/bin, and SCCACHE_INSTALL_DIR moves the install"
t_assert_eq "$(_dest x86_64 "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}")" /usr/local/bin/sccache "no SCCACHE_INSTALL_DIR keeps /usr/local/bin"
t_assert_eq "$(_dest x86_64 "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}" SCCACHE_INSTALL_DIR=/opt/sccache-bin)" /opt/sccache-bin/sccache "SCCACHE_INSTALL_DIR is the destination"

# _archive <VAR=value...>: the file the owner asks the download to write, for a download that fails, so nothing is unpacked or installed.
_archive() {
  env "$@" bash -c 'eval "$1"; uname() { echo x86_64; }
    log() { :; }; warn() { :; }
    download_verified_file() { printf "%s\n" "$3"; return 1; }
    install_sccache_pinned' _ "${FN}" 2>&1 | sed -n 1p
}

t_case "each run gets a new private work directory under TMPDIR, and removes it"
TMP_ROOT="$(t_mktemp -d)"
ARCHIVE="$(_archive "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}" TMPDIR="${TMP_ROOT}")"
ARCHIVE_AGAIN="$(_archive "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}" TMPDIR="${TMP_ROOT}")"
t_assert_contains "${ARCHIVE}" "${TMP_ROOT}/" "the archive is written under TMPDIR"
t_assert_eq different "$([ "${ARCHIVE}" != "${ARCHIVE_AGAIN}" ] && echo different || echo same)" "a second run gets another path, so no name is fixed"
t_assert_eq absent "$([ -e "$(dirname "${ARCHIVE}")" ] && echo present || echo absent)" "its work directory is removed"
t_assert_eq "" "$(ls -A "${TMP_ROOT}")" "nothing else is left under TMPDIR"

t_case "a probe reads the installer's whole output, so a long tail after the first line leaves nothing in TMPDIR"
TAIL_ROOT="$(t_mktemp -d)"
TAIL_FIRST="$(_install_probe x86_64 'log() { :; }; warn() { head -c 200000 /dev/zero | tr "\\0" w; echo; }
    download_verified_file() { echo "URL $1"; return 1; }' "${PINS[@]}" SCCACHE_LINUX_DOWNLOAD_BASE="${HUB}" TMPDIR="${TAIL_ROOT}")"
t_assert_contains "${TAIL_FIRST}" "URL ${HUB}" "the first line is still the download"
t_assert_eq "" "$(ls -A "${TAIL_ROOT}")" "the work directory is gone even after 200 kB more output"

t_summary
