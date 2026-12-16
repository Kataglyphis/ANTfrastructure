#!/usr/bin/env bash
# install-sccache.sh's own cases: destination, pins, reuse, dry run, flags and the read-back; no network, no real sccache.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
INSTALLER="${TESTS_DIR}/../../host-config/install-sccache.sh"
# The installer sets strict mode when it is sourced; this suite keeps its own options.
_suite_opts="$(set +o)"
# shellcheck source=linux/host-config/install-sccache.sh
source "${INSTALLER}"
eval "${_suite_opts}"

# Loaded as main loads them; the URL, arch and digest cases belong to test-sccache-pinned-install.sh.
unset SCCACHE_INSTALL_DIR
load_pins
REAL_PIN_FILE="${PIN_FILE}"

# _fake_sccache <path> <version>: an sccache stand-in that answers --version and nothing else.
_fake_sccache() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<SH
#!/usr/bin/env bash
case "\$1" in
  --version) echo "sccache $2" ;;
  *) exit 1 ;;
esac
SH
  chmod 755 "$1"
}

# _release_tarball <dir>: an upstream-shaped release whose sccache reports the pinned version; prints its path.
_release_tarball() {
  local top="sccache-v${SCCACHE_LINUX_VERSION}-fixture"
  _fake_sccache "$1/src/${top}/sccache" "${SCCACHE_LINUX_VERSION}"
  tar -czf "$1/release.tar.gz" -C "$1/src" "${top}"
  printf '%s\n' "$1/release.tar.gz"
}

# _stub_curl <dir>: a curl that logs to <dir>/curl.log and fails, so an unexpected download shows up.
_stub_curl() {
  mkdir -p "$1/stubs"
  cat > "$1/stubs/curl" <<SH
#!/usr/bin/env bash
echo "curl \$*" >> "$1/curl.log"
exit 6
SH
  chmod 755 "$1/stubs/curl"
}

# _run_installer <dir> [args...]: the installer as a script, in a cleared environment with HOME under <dir>; OUT and RC hold its output and status.
_run_installer() {
  local dir="$1"
  shift
  # shellcheck disable=SC2034 # passed by name to t_run_clean
  local -a env_pairs=(PATH="${dir}/stubs:${PATH}" HOME="${dir}/home" SCCACHE_INSTALL_DIR="${dir}/bin" DOWNLOAD_RETRY_DELAY=0)
  t_run_clean "${INSTALLER}" env_pairs "$@"
}

# _load_pins_from <pin-file>: load_pins from that file; RC and OUT hold its status and output, then the shipped pins load again.
_load_pins_from() {
  PIN_FILE="$1"
  RC=0
  OUT="$(load_pins 2>&1)" || RC=$?
  PIN_FILE="${REAL_PIN_FILE}"
  load_pins
}

t_case "the destination is ~/.local/bin unless root, and SCCACHE_INSTALL_DIR overrides it"
CASE_DIR="$(t_mktemp -d)"
id() { echo 1000; }
t_assert_eq "${CASE_DIR}/home/.local/bin" "$(HOME="${CASE_DIR}/home" install_dir)" "a user gets ~/.local/bin"
id() { echo 0; }
t_assert_eq /usr/local/bin "$(install_dir)" "root keeps the owner's /usr/local/bin"
t_assert_eq "${CASE_DIR}/elsewhere" "$(SCCACHE_INSTALL_DIR="${CASE_DIR}/elsewhere" install_dir)" "SCCACHE_INSTALL_DIR overrides the default"
unset -f id

t_case "the pins are the file's values, which overwrite exported ones, and a malformed pin is refused"
STRAY_SHA="$(printf 'stray' | sha256sum | cut -d' ' -f1)"
export SCCACHE_LINUX_X86_64_SHA256="${STRAY_SHA}"
load_pins
t_assert_eq "$(sed -n 's/^SCCACHE_LINUX_X86_64_SHA256=//p' "${REAL_PIN_FILE}" | head -n 1)" "${SCCACHE_LINUX_X86_64_SHA256}" "the file's x86_64 digest wins over the export"
CASE_DIR="$(t_mktemp -d)"
sed 's/^SCCACHE_LINUX_RISCV64_SHA256=.*/SCCACHE_LINUX_RISCV64_SHA256=not-a-digest/' "${REAL_PIN_FILE}" > "${CASE_DIR}/versions.env"
_load_pins_from "${CASE_DIR}/versions.env"
t_assert_eq 1 "${RC}" "a malformed pin is refused"
t_assert_contains "${OUT}" "SCCACHE_LINUX_RISCV64_SHA256='not-a-digest' is not a sha256" "the refusal names the pin"

t_case "a hub build id and its /sccache-v base are pins; a stray id or base is refused"
CASE_DIR="$(t_mktemp -d)"
sed -e 's/^SCCACHE_LINUX_VERSION=.*/SCCACHE_LINUX_VERSION=0.21.0-3d067ce-iwithsysroot/' \
  -e 's|^SCCACHE_LINUX_DOWNLOAD_BASE=.*|SCCACHE_LINUX_DOWNLOAD_BASE=https://example.invalid/releases/download/sccache-v|' "${REAL_PIN_FILE}" > "${CASE_DIR}/versions.env"
_load_pins_from "${CASE_DIR}/versions.env"
t_assert_eq 0 "${RC}" "the hub id and base load: ${OUT}"
sed 's/^SCCACHE_LINUX_VERSION=.*/SCCACHE_LINUX_VERSION=0.21.0-3d067ce-iwithsysroot-plainasm/' "${REAL_PIN_FILE}" > "${CASE_DIR}/versions.env"
_load_pins_from "${CASE_DIR}/versions.env"
t_assert_eq 0 "${RC}" "an id with one label word per patch loads: ${OUT}"
sed 's/^SCCACHE_LINUX_VERSION=.*/SCCACHE_LINUX_VERSION=0.21.0-3d067ce-iwithsysroot-/' "${REAL_PIN_FILE}" > "${CASE_DIR}/versions.env"
_load_pins_from "${CASE_DIR}/versions.env"
t_assert_eq 1 "${RC}" "an id with an empty label word is refused"
sed 's/^SCCACHE_LINUX_VERSION=.*/SCCACHE_LINUX_VERSION=0.21.0-main-iwithsysroot/' "${REAL_PIN_FILE}" > "${CASE_DIR}/versions.env"
_load_pins_from "${CASE_DIR}/versions.env"
t_assert_eq 1 "${RC}" "an id without a 7-hex rev is refused"
sed 's|^SCCACHE_LINUX_DOWNLOAD_BASE=.*|SCCACHE_LINUX_DOWNLOAD_BASE=https://example.invalid/download/sccache-|' "${REAL_PIN_FILE}" > "${CASE_DIR}/versions.env"
_load_pins_from "${CASE_DIR}/versions.env"
t_assert_eq 1 "${RC}" "a base not ending in v is refused"

t_case "the read-back folds the hub id's separators and still matches whole tokens"
CASE_DIR="$(t_mktemp -d)"
_banner_matches() { _fake_sccache "${CASE_DIR}/s" "$2"; SCCACHE_LINUX_VERSION="$1" reports_pin "${CASE_DIR}/s" && echo yes || echo no; }
t_assert_eq yes "$(_banner_matches 0.21.0-3d067ce-iwithsysroot 0.21.0+3d067ce.iwithsysroot)" "the hub build's banner is its pin"
t_assert_eq yes "$(_banner_matches 0.21.0-3d067ce-iwithsysroot-plainasm 0.21.0+3d067ce.iwithsysroot.plainasm)" "a two-patch build's banner is its pin"
t_assert_eq no "$(_banner_matches 0.21.0-3d067ce-iwithsysroot-plainasm 0.21.0+3d067ce.iwithsysroot)" "a one-patch build is not the two-patch pin"
t_assert_eq no "$(_banner_matches 0.21.0-3d067ce-iwithsysroot 0.21.0)" "mozilla's release is not the hub pin"
t_assert_eq no "$(_banner_matches 0.21.0 0.21.0+3d067ce.iwithsysroot)" "the hub build is not mozilla's pin"
t_assert_eq no "$(_banner_matches 0.21.0 10.21.0)" "a longer version is not the pin"
t_assert_eq yes "$(_banner_matches 0.21.0 0.21.0)" "a plain release still matches"

t_case "a pin written twice is refused, even when both lines agree"
CASE_DIR="$(t_mktemp -d)"
{ cat "${REAL_PIN_FILE}"; grep '^SCCACHE_LINUX_VERSION=' "${REAL_PIN_FILE}"; } > "${CASE_DIR}/versions.env"
_load_pins_from "${CASE_DIR}/versions.env"
t_assert_eq 1 "${RC}" "the duplicate is refused"
t_assert_contains "${OUT}" "SCCACHE_LINUX_VERSION='" "the refusal names the pin"
t_assert_contains "${OUT}" "is not a dotted version" "the refusal says why"

t_case "an installed sccache that reports the pinned version is kept, with no download"
CASE_DIR="$(t_mktemp -d)"
_fake_sccache "${CASE_DIR}/bin/sccache" "${SCCACHE_LINUX_VERSION}"
_stub_curl "${CASE_DIR}"
BEFORE="$(sha256sum "${CASE_DIR}/bin/sccache" | cut -d' ' -f1)"
_run_installer "${CASE_DIR}"
t_assert_eq 0 "${RC}" "the run exits 0"
t_assert_contains "${OUT}" "already at ${SCCACHE_LINUX_VERSION}" "the run says it is already at the pin"
t_assert_eq 0 "$(t_count_lines "${CASE_DIR}/curl.log" 0)" "no download is attempted"
t_assert_eq "${BEFORE}" "$(sha256sum "${CASE_DIR}/bin/sccache" | cut -d' ' -f1)" "the binary is untouched"

t_case "--dry-run names the plan and changes nothing"
CASE_DIR="$(t_mktemp -d)"
_stub_curl "${CASE_DIR}"
_run_installer "${CASE_DIR}" --dry-run
t_assert_eq 0 "${RC}" "the dry run exits 0"
t_assert_contains "${OUT}" "would install into ${CASE_DIR}/bin through install_sccache_pinned" "the plan names the destination and the owner"
t_assert_eq absent "$([ -e "${CASE_DIR}/bin" ] && echo present || echo absent)" "the destination is not created"
t_assert_eq 0 "$(t_count_lines "${CASE_DIR}/curl.log" 0)" "nothing is downloaded"

t_case "an unknown flag is refused with exit 2"
CASE_DIR="$(t_mktemp -d)"
_run_installer "${CASE_DIR}" --bogus
t_assert_eq 2 "${RC}" "the refusal exits 2"

# _install_into <dir>: install_pinned_into into that directory with the download stub the case defined; RC and OUT hold its status and output, and the stub goes away.
_install_into() {
  RC=0
  OUT="$(install_pinned_into "$1" 2>&1)" || RC=$?
  unset -f download_verified_file
}

t_case "install_pinned_into installs through the owner's function and reads the result back against the pin"
CASE_DIR="$(t_mktemp -d)"
FIXTURE="$(_release_tarball "${CASE_DIR}")"
# shellcheck disable=SC2329  # install_sccache_pinned calls this; the installer evals it from base-image.sh
download_verified_file() { cp -- "${FIXTURE}" "$3"; }
_install_into "${CASE_DIR}/bin"
t_assert_eq 0 "${RC}" "the installed binary reads back as the pin"
t_assert_eq "sccache ${SCCACHE_LINUX_VERSION}" "$("${CASE_DIR}/bin/sccache" --version)" "the binary lands in the destination"
t_assert_eq sccache "$(ls -A "${CASE_DIR}/bin")" "nothing else lands there"

t_case "install_pinned_into refuses when the owner keeps the apt sccache, instead of reporting success"
CASE_DIR="$(t_mktemp -d)"
# shellcheck disable=SC2329  # install_sccache_pinned calls this; the installer evals it from base-image.sh
download_verified_file() { return 1; }
_install_into "${CASE_DIR}/bin"
t_assert_eq 1 "${RC}" "the result reads back as a failure"
t_assert_contains "${OUT}" "could not be fetched/verified" "the owner's warning is shown"
t_assert_eq absent "$([ -e "${CASE_DIR}/bin/sccache" ] && echo present || echo absent)" "nothing is installed"

t_summary
