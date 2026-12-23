#!/usr/bin/env bash
# Tests python-app-package.sh's flatpak format: what it hands the hub's packager, how it installs and proves the result.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="$(cd "${TESTS_DIR}/../06-packaging" && pwd)/python-app-package.sh"
_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
eval "$(t_fn_src "${SUBJECT}" package_flatpak)" || exit 1
eval "$(t_fn_src "${SUBJECT}" verify_package)" || exit 1

BUNDLE="${_work}/bundle"
mkdir -p "${BUNDLE}/bin"
printf '#!/bin/sh\necho "gui ran: $*"\n' > "${BUNDLE}/bin/demo-gui"
chmod +x "${BUNDLE}/bin/demo-gui"
printf 'license\n' > "${BUNDLE}/LICENSE"

# shellcheck disable=SC2034  # package_flatpak, eval'd above, reads them as its script's globals
{
  APP_ID=demo
  APP_NAME='Demo App'
  ARTIFACT_ID=demo
  VERSION=1.2.3
  UNAME_ARCH=aarch64
  DESCRIPTION='a demo'
  ICON=images/logo.png
  GUI_SCRIPT=demo-gui
  SELF_TEST=(demo-gui --self-test)
  FLATPAK_ID=io.github.demo.app
  FINISH_ARGS='--device=all --filesystem=xdg-videos'
}

err() { printf 'ERR %s\n' "$*"; exit 1; }
app() { case "$1" in flatpak_id) printf '%s\n' "${FLATPAK_ID}" ;; flatpak_finish_args) printf '%s\n' "${FINISH_ARGS}" ;; esac; }
app_packaging_ensure_flatpak_runtime() { echo runtime >> "${_work}/calls"; }
app_packaging_sanitize_package_name() { echo demo-app; }
app_packaging_assert_artifact() { if [ -s "$1" ]; then return 0; fi; return 1; }
app_packaging_package_linux_bundle_flatpak() {
  printf 'package %s %s\nbinary=%s\nid=%s\nargs=%s\nversion=%s\n' "$1" "$2" "${APP_PACKAGING_BINARY_NAME}" \
    "${APP_PACKAGING_APP_ID}" "${KATAGLYPHIS_FLATPAK_FINISH_ARGS}" "${APP_PACKAGING_VERSION}" >> "${_work}/calls"
  cp -a "${APP_PACKAGING_BUNDLE_DIR}" "${_work}/staged"
  printf 'bytes\n' > "${APP_PACKAGING_OUT_DIR}/demo-app-1.2.3.flatpak"
}
verify_gpu_package() { echo "gpu $2" >> "${_work}/calls"; }
verify_python_app_package_license() { echo "license $2" >> "${_work}/calls"; }
app_packaging_flatpak_install_user() { echo "install $1" >> "${_work}/calls"; return "${INSTALL_RC:-0}"; }
prove() { echo "prove $*" >> "${_work}/calls"; }
flatpak() { echo "flatpak $*" >> "${_work}/calls"; }

run_package() {
  rm -rf "${_work}/staged" "${_work}/calls" "${_work}/out" && mkdir -p "${_work}/out" "${_work}/w"
  : > "${_work}/calls"
  (OUT_DIR="${_work}/out" WORK_DIR="${_work}/w" RUN_TESTS="${RUN_TESTS:-true}" required_provider="${required_provider:-}" package_flatpak) \
    > "${_work}/log" 2>&1
}

t_case 'the packager gets a root wrapper, the reverse-DNS id and the app.json grants'
t_assert_ok run_package
_calls="$(cat "${_work}/calls")"
t_assert_contains "${_calls}" 'package arm64 Demo App'
t_assert_contains "${_calls}" 'binary=demo-flatpak'
t_assert_contains "${_calls}" 'id=io.github.demo.app'
t_assert_contains "${_calls}" 'args=--device=all --filesystem=xdg-videos'
t_assert_contains "${_calls}" 'version=1.2.3'

t_case 'the wrapper starts the GUI script from wherever the bundle lands'
ln -sf "${_work}/staged/demo-flatpak" "${_work}/link"
t_assert_eq 'gui ran: --x y' "$("${_work}/link" --x y)"

t_case 'the bundle keeps the AppImage naming'
t_assert_ok test -s "${_work}/out/demo-1.2.3-aarch64.flatpak"
t_assert_contains "${_calls}" 'license files/lib/demo-app/LICENSE'

t_case 'it is installed, proved inside the sandbox and removed again'
t_assert_contains "${_calls}" "install ${_work}/out/demo-1.2.3-aarch64.flatpak"
t_assert_contains "${_calls}" 'prove /app/lib/demo-app flatpak run --user --command=/app/lib/demo-app/bin/demo-gui io.github.demo.app --self-test'
t_assert_contains "${_calls}" 'flatpak uninstall --user -y --noninteractive io.github.demo.app'

t_case '--no-test installs nothing'
RUN_TESTS=false t_assert_ok run_package
t_assert_eq '' "$(grep -E '^(install|prove|flatpak)' "${_work}/calls")"

t_case 'a failing install fails the format'
INSTALL_RC=1 t_assert_fails run_package
t_assert_contains "$(cat "${_work}/log")" 'does not install'

t_case 'a GPU bundle has no Flatpak'
required_provider=CUDAExecutionProvider t_assert_fails run_package
t_assert_contains "$(cat "${_work}/log")" 'GPU bundle has no Flatpak'
t_assert_eq '' "$(cat "${_work}/calls")"

t_case 'an app.json without flatpak_id is refused'
FLATPAK_ID='' t_assert_fails run_package
t_assert_contains "$(cat "${_work}/log")" 'flatpak_id'

t_case 'an app without an icon is refused'
ICON='' t_assert_fails run_package
t_assert_contains "$(cat "${_work}/log")" 'needs an icon'

t_summary
