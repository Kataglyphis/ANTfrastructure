#!/usr/bin/env bash
# The arm64 GenieX CLI install: arm64 only, pins read from tool-pins.env, every download SHA-checked, launcher and notices in place. docs/geniex-local-ai-setup.md § Shipped in the ARM64 images
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
ROOT="$(cd "${SCRIPTS}/../.." && pwd)"
INSTALL="${SCRIPTS}/06-packaging/install-geniex.sh"
PINS="${SCRIPTS}/01-core/tool-pins.env"
TORCH="${ROOT}/linux/Dockerfile.torch"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT
_pin() { sed -n "s/^$1=//p" "${PINS}" | head -1; }
_VER="$(_pin GENIEX_VERSION)"
_CPU_SHA="$(_pin GENIEX_LINUX_ARM64_CPU_SHA256)"
_LIC_SHA="$(_pin GENIEX_LICENSE_SHA256)"
_NOT_SHA="$(_pin GENIEX_NOTICE_SHA256)"

# A core dir holding the real downloads.sh and pins, with download_verified_file replaced: it records each call and fabricates the artifact.
mkdir -p "${_work}/core" "${_work}/bin" "${_work}/src"
cp "${SCRIPTS}/01-core/load-versions-env.sh" "${SCRIPTS}/01-core/downloads.sh" "${PINS}" "${_work}/core/"
cat >> "${_work}/core/downloads.sh" <<'DL'
download_verified_file() {
  printf '%s %s\n' "$1" "$2" >> "${FAKE_DL_LOG}"
  [ -z "${FAKE_DL_FAIL:-}" ] || return 1
  case "$1" in
    *.tar.gz)
      local tree="${FAKE_SRC}/geniex-cli-linux-arm64-cpu-${FAKE_VER}"
      rm -rf "${tree}"; mkdir -p "${tree}/llama_cpp"
      printf '#!/bin/sh\n[ "$1" = --version ] && { echo "GenieX CLI Version:     %s"; exit 0; }\nexit 2\n' "${FAKE_REPORT:-${FAKE_VER}}" > "${tree}/geniex"
      chmod +x "${tree}/geniex"
      : > "${tree}/libgeniex.so"; : > "${tree}/llama_cpp/libllama.so"
      tar -czf "$3" -C "${FAKE_SRC}" "geniex-cli-linux-arm64-cpu-${FAKE_VER}" ;;
    *LICENSE) printf 'licence text\n' > "$3" ;;
    *NOTICE)  printf 'notice text\n' > "$3" ;;
    *) return 1 ;;
  esac
}
DL
printf '#!/bin/sh\n[ "$1" = -m ] && { echo "%s"; exit 0; }\nexec /usr/bin/uname "$@"\n' '${FAKE_ARCH}' > "${_work}/bin/uname"
chmod +x "${_work}/bin/uname"
export FAKE_VER="${_VER}" FAKE_SRC="${_work}/src" FAKE_DL_LOG="${_work}/dl.log"
_install() {
  # $1 arch, $2 core dir; prefix, bin and doc dirs are per arch so runs do not share state.
  : > "${FAKE_DL_LOG}"
  FAKE_ARCH="$1" PATH="${_work}/bin:${PATH}" bash "${INSTALL}" "${_work}/prefix-$1" "$2" "${_work}/bin-$1" "${_work}/doc-$1" 2>&1
}

t_case "arm64 takes the pinned CPU tarball, LICENSE and NOTICE, each at its pinned digest"
_out="$(_install aarch64 "${_work}/core")"; _rc=$?
t_assert_eq "0" "${_rc}" "the install succeeds"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "/releases/download/${_VER}/geniex-cli-linux-arm64-cpu-${_VER}.tar.gz ${_CPU_SHA}"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "GenieX/${_VER}/LICENSE"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "${_LIC_SHA}"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "${_NOT_SHA}"
t_assert_ok test -x "${_work}/prefix-aarch64/${_VER}/geniex"
t_assert_ok test -f "${_work}/prefix-aarch64/${_VER}/libgeniex.so"
t_assert_ok test -f "${_work}/doc-aarch64/LICENSE"
t_assert_ok test -f "${_work}/doc-aarch64/NOTICE"
t_assert_ok test -f "${_work}/prefix-aarch64/${_VER}/NOTICE"
t_assert_contains "$(cat "${_work}/bin-aarch64/geniex")" 'LD_LIBRARY_PATH="${GENIEX_PREFIX}'
t_assert_contains "$(cat "${_work}/bin-aarch64/geniex")" "GENIEX_PREFIX=\"${_work}/prefix-aarch64/${_VER}\""
t_assert_contains "$(PATH="/usr/bin:/bin" "${_work}/bin-aarch64/geniex" --version)" "${_VER}"
t_assert_contains "${_out}" "GenieX CLI ${_VER} (CPU build)"

t_case "amd64 and riscv64 download nothing and install nothing"
for _arch in x86_64 riscv64; do
  _out="$(_install "${_arch}" "${_work}/core")"; _rc=$?
  t_assert_eq "0" "${_rc}" "${_arch} exits 0"
  t_assert_contains "${_out}" "NOTE: GenieX publishes no ${_arch} CLI; none is installed"
  t_assert_eq "" "$(cat "${FAKE_DL_LOG}")" "${_arch} makes no download"
  t_assert_ok test ! -e "${_work}/bin-${_arch}/geniex"
done

t_case "a malformed pin is refused before any download"
mkdir -p "${_work}/badcore/01" && cp "${_work}/core/"* "${_work}/badcore/" 2>/dev/null
sed -i "s/^GENIEX_LINUX_ARM64_CPU_SHA256=.*/GENIEX_LINUX_ARM64_CPU_SHA256=not-a-digest/" "${_work}/badcore/tool-pins.env"
_out="$(_install aarch64 "${_work}/badcore")"; _rc=$?
t_assert_eq "1" "${_rc}" "the install fails"
t_assert_contains "${_out}" "GENIEX_LINUX_ARM64_CPU_SHA256='not-a-digest' is not a lowercase SHA-256 digest"
t_assert_eq "" "$(cat "${FAKE_DL_LOG}")" "no download is attempted"

t_case "a failed download stops the install with a named failure"
rm -rf "${_work}/bin-aarch64"
_out="$(FAKE_DL_FAIL=1 _install aarch64 "${_work}/core")"; _rc=$?
t_assert_eq "1" "${_rc}" "the install fails"
t_assert_contains "${_out}" "the verified GenieX ${_VER} CLI download failed"
t_assert_ok test ! -e "${_work}/bin-aarch64/geniex"

t_case "a binary that reports another release fails the smoke"
_out="$(FAKE_REPORT=v0.6.1 _install aarch64 "${_work}/core")"; _rc=$?
t_assert_eq "1" "${_rc}" "the install fails"
t_assert_contains "${_out}" "geniex --version reports"
t_assert_contains "${_out}" "the pin is ${_VER}"

t_case "the torch stage copies and runs the installer, after the lint tools"
t_assert_grep "${TORCH}" "^COPY --chmod=755 linux/scripts/06-packaging/install-geniex\\.sh /opt/scripts/packaging/install-geniex\\.sh$"
t_assert_grep "${TORCH}" "^RUN --mount=type=secret,id=asset_mirror,required=false bash /opt/scripts/packaging/install-geniex\\.sh$"
t_assert_ok test "$(grep -n 'install-geniex.sh$' "${TORCH}" | tail -1 | cut -d: -f1)" -gt "$(grep -n 'install-lint-tools.sh$' "${TORCH}" | tail -1 | cut -d: -f1)"

t_case "the pins are full digests and a release tag"
t_assert_ok test "$(printf '%s' "${_VER}" | grep -cE '^v[0-9]+\.[0-9]+\.[0-9]+$')" = 1
for _sha in "${_CPU_SHA}" "$(_pin GENIEX_WINDOWS_ARM64_SETUP_SHA256)" "${_LIC_SHA}" "${_NOT_SHA}"; do
  t_assert_ok test "$(printf '%s' "${_sha}" | grep -cE '^[0-9a-f]{64}$')" = 1
done

t_summary
