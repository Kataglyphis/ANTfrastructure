#!/usr/bin/env bash
# The image's shellcheck on every arch, hadolint, gitleaks and gersemi on amd64 and arm64; see docs/consumer-image-contract.md#shellcheck-and-hadolint
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
ROOT="$(cd "${SCRIPTS}/../.." && pwd)"
INSTALL="${SCRIPTS}/06-packaging/install-lint-tools.sh"
PINS="${SCRIPTS}/01-core/tool-pins.env"
TORCH="${ROOT}/linux/Dockerfile.torch"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT
_pin() { sed -n "s/^$1=//p" "${PINS}" | head -1; }

# A core dir whose download_verified_install records its call and installs a binary that reports FAKE_<tool>_VERSION.
mkdir -p "${_work}/core" "${_work}/bin"
cp "${SCRIPTS}/01-core/load-versions-env.sh" "${PINS}" "${_work}/core/"
cat > "${_work}/core/downloads.sh" <<'DL'
download_verified_install() {
  printf '%s %s\n' "$1" "$2" >> "${FAKE_DL_LOG}"
  case "$1" in
    *shellcheck*) printf '#!/bin/sh\n[ "$1" = --version ] || { echo "${FAKE_SC_FINDING:-SC2086}"; exit 1; }\necho "version: %s"\n' "${FAKE_SC_VERSION}" > "$3" ;;
    *hadolint*)   printf '#!/bin/sh\n[ "$1" = --version ] || { echo "DL3008"; exit 1; }\necho "Haskell Dockerfile Linter %s"\n' "${FAKE_HL_VERSION}" > "$3" ;;
    *gitleaks*)   printf '#!/bin/sh\n[ "$1" = version ] && { echo "%s"; exit 0; }\nexit ${FAKE_GL_RC:-7}\n' "${FAKE_GL_VERSION}" > "$3" ;;
  esac
  chmod +x "$3"
}
download_verified_file() { download_verified_install "$@"; }
DL
printf '#!/bin/sh\n[ "$1" = -m ] && { echo "${FAKE_ARCH}"; exit 0; }\nexec /usr/bin/uname "$@"\n' > "${_work}/bin/uname"
chmod +x "${_work}/bin/uname"
# uv records its call and leaves a gersemi that reports FAKE_GM_VERSION and exits FAKE_GM_RC on a check.
cat > "${_work}/bin/uv" <<'UV'
#!/bin/sh
printf '%s env=%s downloads=%s\n' "$*" "${UV_PROJECT_ENVIRONMENT}" "${UV_PYTHON_DOWNLOADS}" >> "${FAKE_UV_LOG}"
[ -z "${FAKE_UV_RC:-}" ] || exit "${FAKE_UV_RC}"
mkdir -p "${UV_PROJECT_ENVIRONMENT}/bin"
printf '#!/bin/sh\n[ "$1" = --version ] && { printf "gersemi %s\\nPython 3.15.2\\n"; exit 0; }\nexit %s\n' "${FAKE_GM_VERSION}" "${FAKE_GM_RC:-1}" > "${UV_PROJECT_ENVIRONMENT}/bin/gersemi"
chmod +x "${UV_PROJECT_ENVIRONMENT}/bin/gersemi"
UV
chmod +x "${_work}/bin/uv"
SC_V="$(_pin SHELLCHECK_VERSION)"; HL_V="$(_pin HADOLINT_VERSION)"; GL_V="$(_pin GITLEAKS_VERSION)"
GM_PROJECT="${ROOT}/quality/gersemi"
GM_V="$(grep -o 'gersemi==[0-9.]*' "${GM_PROJECT}/pyproject.toml" | cut -d= -f3)"
export FAKE_SC_VERSION="${SC_V#v}" FAKE_HL_VERSION="${HL_V#v}" FAKE_GL_VERSION="${GL_V}" FAKE_GM_VERSION="${GM_V}" FAKE_DL_LOG="${_work}/dl.log" FAKE_UV_LOG="${_work}/uv.log"
_install() {
  : > "${FAKE_DL_LOG}"
  : > "${FAKE_UV_LOG}"
  FAKE_ARCH="$1" PATH="${_work}/bin:${PATH}" bash "${INSTALL}" "${_work}/prefix-$1" "${_work}/core" "${GM_PROJECT_DIR:-${GM_PROJECT}}" "${_work}/env-$1" 2>&1
}

t_case "amd64 and arm64 take all three release binaries, each at its own pinned checksum"
_out="$(_install x86_64)"
t_assert_contains "${_out}" "shellcheck ${SC_V} and Haskell Dockerfile Linter ${HL_V#v} in ${_work}/prefix-x86_64 (x86_64)"
t_assert_contains "${_out}" "gitleaks ${GL_V} and gersemi ${GM_V} in ${_work}/prefix-x86_64 (x86_64)"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "shellcheck-${SC_V}.linux.x86_64.tar.xz $(_pin SHELLCHECK_LINUX_X86_64_SHA256)"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "${HL_V}/hadolint-linux-x86_64 $(_pin HADOLINT_LINUX_X86_64_SHA256)"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "v${GL_V}/gitleaks_${GL_V}_linux_x64.tar.gz $(_pin GITLEAKS_LINUX_X64_SHA256)"
_out="$(_install aarch64)"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "shellcheck-${SC_V}.linux.aarch64.tar.xz $(_pin SHELLCHECK_LINUX_AARCH64_SHA256)"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "${HL_V}/hadolint-linux-arm64 $(_pin HADOLINT_LINUX_ARM64_SHA256)"
t_assert_contains "$(cat "${FAKE_DL_LOG}")" "v${GL_V}/gitleaks_${GL_V}_linux_arm64.tar.gz $(_pin GITLEAKS_LINUX_ARM64_SHA256)"

t_case "amd64 and arm64 take gersemi from its uv.lock into a root-owned venv, compiled, on the image's Python"
for _a in x86_64 aarch64; do
  _install "${_a}" > /dev/null
  t_assert_eq "sync --project ${GM_PROJECT} --locked --no-install-project --compile-bytecode --python /usr/local/bin/python3 env=${_work}/env-${_a} downloads=never" "$(cat "${FAKE_UV_LOG}")" "${_a}"
  t_assert_eq "gersemi ${GM_V}" "$("${_work}/prefix-${_a}/gersemi" --version | head -1)" "${_a}: on PATH"
done

t_case "riscv64 takes shellcheck's riscv64 release and installs no hadolint, no gitleaks and no gersemi"
t_assert_ok test -n "$(_pin SHELLCHECK_LINUX_RISCV64_SHA256)"
_out="$(_install riscv64)"
t_assert_contains "${_out}" "NOTE: hadolint publishes no riscv64 binary; none is installed"
t_assert_contains "${_out}" "NOTE: gitleaks publishes no riscv64 binary; none is installed"
t_assert_ok test ! -e "${_work}/prefix-riscv64/gitleaks"
t_assert_contains "${_out}" "NOTE: gersemi publishes no riscv64 wheel; none is installed"
t_assert_eq "" "$(cat "${FAKE_UV_LOG}")" "uv never builds a wheel under QEMU"
t_assert_ok test ! -e "${_work}/prefix-riscv64/gersemi"
t_assert_contains "${_out}" "shellcheck ${SC_V} and no hadolint in ${_work}/prefix-riscv64 (riscv64)"
t_assert_eq "shellcheck-${SC_V}.linux.riscv64.tar.xz $(_pin SHELLCHECK_LINUX_RISCV64_SHA256)" "$(sed 's|.*/||' "${FAKE_DL_LOG}")" "one download, shellcheck's"
t_assert_ok test ! -e "${_work}/prefix-riscv64/hadolint"

t_case "a tool that does not report its pin fails the install, and so does an unpinned arch"
t_assert_contains "$(FAKE_SC_VERSION=0.0.1 _install x86_64)" "shellcheck reports '0.0.1', the pin is ${SC_V}"
t_assert_contains "$(FAKE_HL_VERSION=1.0.0 _install x86_64)" "hadolint reports 'Haskell Dockerfile Linter 1.0.0', the pin is ${HL_V}"
t_assert_contains "$(FAKE_SC_FINDING=clean _install x86_64)" "shellcheck did not report SC2086"
t_assert_contains "$(FAKE_GL_VERSION=8.0.0 _install x86_64)" "gitleaks reports '8.0.0', the pin is ${GL_V}"
t_assert_contains "$(FAKE_GL_RC=0 _install x86_64)" "gitleaks did not report a planted GitHub token (exit 0)"
t_assert_contains "$(FAKE_GL_RC=1 _install aarch64)" "gitleaks did not report a planted GitHub token (exit 1)"
t_assert_contains "$(FAKE_GM_VERSION=0.0.1 _install x86_64)" "gersemi reports 'gersemi 0.0.1', the pin is ${GM_V}"
t_assert_contains "$(FAKE_GM_RC=0 _install x86_64)" "gersemi did not report an unformatted CMakeLists.txt (exit 0)"
t_assert_contains "$(FAKE_GM_RC=2 _install aarch64)" "gersemi did not report an unformatted CMakeLists.txt (exit 2)"
t_assert_contains "$(FAKE_UV_RC=1 _install x86_64)" "the locked gersemi ${GM_V} install failed"
mkdir -p "${_work}/nopin"; : > "${_work}/nopin/pyproject.toml"
t_assert_contains "$(GM_PROJECT_DIR="${_work}/nopin" _install x86_64)" "/nopin/pyproject.toml pins no gersemi"
t_assert_contains "$(_install sparc64)" "no lint tools are pinned for sparc64"
t_assert_eq 1 "$(FAKE_ARCH=sparc64 PATH="${_work}/bin:${PATH}" t_rc bash "${INSTALL}" "${_work}/p" "" "${_work}/core")"

t_case "lint-shell.sh bootstraps the same riscv64 asset on a riscv64 host"
t_assert_eq "shellcheck-${SC_V}.linux.riscv64.tar.xz $(_pin SHELLCHECK_LINUX_RISCV64_SHA256)" "$(
  # shellcheck source=../01-core/lint-tool-release.sh
  source "${SCRIPTS}/01-core/lint-tool-release.sh"
  # shellcheck source=../01-core/tool-pins.env
  source "${PINS}"
  uname() { case "$1" in -s) printf Linux ;; -m) printf riscv64 ;; esac; }
  lint_tool_release_asset shellcheck "${SC_V}"
)"

t_case "the bump modules refresh every new pin with its version"
_bv="$(cat "${ROOT}"/docs/scripts/bump_*.py)"
t_assert_contains "${_bv}" '("SHELLCHECK_LINUX_RISCV64_SHA256", f"shellcheck-{v}.linux.riscv64.tar.xz")'
t_assert_fails grep -qF HADOLINT_SOURCE_SHA256 "${ROOT}"/docs/scripts/bump_tools.py

t_case "the torch stage installs both from release binaries, with no hadolint source build"
_torch="$(cat "${TORCH}")"
t_assert_contains "${_torch}" "bash /opt/scripts/packaging/install-lint-tools.sh"
t_assert_contains "${_torch}" "--mount=type=bind,source=quality/gersemi,target=/tmp/lint-tools/gersemi,ro" "the default GERSEMI_PROJECT"
t_assert_contains "$(cat "${INSTALL}")" 'GERSEMI_PROJECT="${3:-/tmp/lint-tools/gersemi}"'
t_assert_fails grep -qF hadolint-build "${TORCH}"
t_assert_fails grep -qF HADOLINT_SOURCE_SHA256 "${PINS}"

t_case "the shipped-image contract row holds both tools to their tool-pins.env pins (mutation)"
SMOKE="${SCRIPTS}/06-packaging/smoke-runtime-image.sh"
CONSUMER="${SCRIPTS}/06-packaging/runtime-consumer-contract.sh"
# row.sh lies as deep below quality/ as the real file does.
RT="${_work}/tree/linux/scripts/06-packaging"; mkdir -p "${RT}" "${_work}/tree/quality/gersemi" "${_work}/tree/linux/scripts/01-core"
cp "${PINS}" "${_work}/tree/linux/scripts/01-core/"; cp "${GM_PROJECT}/pyproject.toml" "${_work}/tree/quality/gersemi/"
t_fn_src "${CONSUMER}" _consumer_contract_fact >> "${RT}/row.sh" || exit 1
for _fn in _consumer_lint_tools_verdict _consumer_versioned_contract_verdict _consumer_versioned_verdict; do
  t_fn_src "${CONSUMER}" "${_fn}" >> "${RT}/row.sh" || exit 1
done
t_fn_src "${CONSUMER}" _rt_env_pin >> "${RT}/row.sh" || exit 1
t_fn_src "${CONSUMER}" _rt_tool_pin >> "${RT}/row.sh" || exit 1
t_fn_src "${CONSUMER}" _rt_gersemi_pin >> "${RT}/row.sh" || exit 1
_lint_row() { bash -c 'source "$1"; _consumer_lint_tools_verdict lint-tools "$2" "$3"' _ "${RT}/row.sh" "$@"; }
_pins_want="shellcheck=${SC_V#v} hadolint=${HL_V#v} gitleaks=${GL_V} gersemi=${GM_V}"
t_assert_eq "OK lint-tools ${_pins_want}" "$(_lint_row "FACT lint-tools ${_pins_want}" "${_pins_want}")"
t_assert_contains "$(_lint_row "FACT lint-tools shellcheck= hadolint=${HL_V#v} gitleaks=${GL_V} gersemi=${GM_V}" "${_pins_want}")" "BAD lint-tools the image has shellcheck= hadolint="
t_assert_contains "$(_lint_row "FACT lint-tools shellcheck=${SC_V#v} hadolint= gitleaks=${GL_V} gersemi=${GM_V}" "${_pins_want}")" "BAD lint-tools"
t_assert_contains "$(_lint_row "FACT lint-tools shellcheck=${SC_V#v} hadolint=${HL_V#v} gitleaks= gersemi=${GM_V}" "${_pins_want}")" "BAD lint-tools" "an image without gitleaks fails the row"
t_assert_contains "$(_lint_row "FACT lint-tools ${_pins_want% *} gersemi=" "${_pins_want}")" "BAD lint-tools" "an image without gersemi fails the row"
t_assert_contains "$(_lint_row "FACT other x" "${_pins_want}")" "NOFACT lint-tools"
t_assert_eq "${SC_V}" "$(bash -c 'source "$1"; _rt_tool_pin SHELLCHECK_VERSION' _ "${RT}/row.sh")" "the row reads tool-pins.env"
_arch_row() { bash -c 'source "$1"; _consumer_versioned_verdict lint-tools "$2" "$3"' _ "${RT}/row.sh" "$@"; }
t_assert_eq "OK lint-tools ${_pins_want}" "$(_arch_row "FACT lint-tools ${_pins_want}" amd64)" "amd64 wants hadolint at its pin"
t_assert_contains "$(_arch_row "FACT lint-tools shellcheck=${SC_V#v} hadolint= gitleaks=${GL_V} gersemi=${GM_V}" amd64)" "BAD lint-tools"
t_assert_eq "OK lint-tools shellcheck=${SC_V#v} hadolint= gitleaks= gersemi=" "$(_arch_row "FACT lint-tools shellcheck=${SC_V#v} hadolint= gitleaks= gersemi=" riscv64)" "riscv64 ships none of the three"
t_assert_contains "$(_arch_row "FACT lint-tools shellcheck=${SC_V#v} hadolint= gitleaks= gersemi=${GM_V}" riscv64)" "BAD lint-tools"
: > "${_work}/tree/quality/gersemi/pyproject.toml"
t_assert_contains "$(_arch_row "FACT lint-tools ${_pins_want% *} gersemi=" amd64)" "BAD lint-tools" "an unreadable pin must not match an image without gersemi"
t_assert_contains "$(_arch_row "FACT lint-tools ${_pins_want}" riscv64)" "BAD lint-tools the image has ${_pins_want}"
_smoke_src="$(cat "${SMOKE}" "${SMOKE%/*}/runtime-consumer-contract.sh")"
t_assert_contains "${_smoke_src}" 'printf '"'"'FACT lint-tools shellcheck=%s hadolint=%s gitleaks=%s gersemi=%s\n'"'"
t_assert_contains "${_smoke_src}" 'lint-tools)    _sc="$(_rt_tool_pin SHELLCHECK_VERSION)"; _hl="$(_rt_tool_pin HADOLINT_VERSION)"; _gl="$(_rt_tool_pin GITLEAKS_VERSION)"'
t_assert_contains "$(grep '^_CONSUMER_CONTRACT_ROWS=' "${SMOKE}")" " lint-tools"

t_summary
