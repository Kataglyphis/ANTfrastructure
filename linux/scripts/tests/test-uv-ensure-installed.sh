#!/usr/bin/env bash
# uv_ensure_installed holds the host to UV_VERSION; see docs/linux-host-setup.md#d5-the-host-tools-preflight-needs-and-never-asked-for
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
UV_SH="${TESTS_DIR}/../01-core/python_uv.sh"

_fn="$(t_fn_src "${UV_SH}" uv_ensure_installed)" || exit 1

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT
# A PATH of the few tools the function needs, so no uv of the host can answer.
mkdir -p "${_work}/tools"
for _t in awk sed mktemp rm cat chmod mkdir; do ln -s "$(command -v "${_t}")" "${_work}/tools/${_t}"; done

# _fake_uv <file> <version>: a uv binary that reports <version>.
_fake_uv() {
  mkdir -p "$(dirname "$1")"
  printf '#!/bin/sh\necho "uv %s"\n' "$2" > "$1"
  chmod +x "$1"
}

# _run [VAR=value...]: the function in a clean shell, pin 9.9.9, with an installer stub that leaves the pinned uv in ~/.local/bin and logs its URL.
_run() {
  [ -n "${_KEEP_HOME:-}" ] || rm -rf "${_work:?}/home"
  : > "${_work}/installs"
  env -i HOME="${_work}/home" PATH="${_work}/tools" UV_VERSION=9.9.9 UV_INSTALL_SH_SHA256=pin \
    _MODULE_DIR="${_work}/none" WORK="${_work}" "$@" "${BASH}" -c '
    info() { echo "$@"; }; die() { echo "DIE: $*"; exit 1; }
    verified_script_install() {
      echo "$2" >> "${WORK}/installs"
      mkdir -p "$HOME/.local/bin"
      printf "#!/bin/sh\necho \"uv 9.9.9\"\n" > "$HOME/.local/bin/uv"; chmod +x "$HOME/.local/bin/uv"
    }
    '"${_fn}"'
    uv_ensure_installed' 2>&1
  echo "rc=$?"
}

t_case "a missing uv is installed at the pin"
_out="$(_run)"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "uv version: uv 9.9.9"
t_assert_eq "https://astral.sh/uv/9.9.9/install.sh" "$(cat "${_work}/installs")"

t_case "a stale uv in ~/.local/bin is replaced by the pin"
rm -rf "${_work:?}/home"; _fake_uv "${_work}/home/.local/bin/uv" 0.1.0
_out="$(_KEEP_HOME=1 _run PATH="${_work}/home/.local/bin:${_work}/tools")"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "uv 0.1.0 is not the pinned 9.9.9"
t_assert_contains "${_out}" "uv version: uv 9.9.9"
t_assert_contains "$(cat "${_work}/installs")" "https://astral.sh/uv/9.9.9/install.sh"

t_case "a uv at the pin is kept, wherever it lives, as in the image"
_fake_uv "${_work}/opt/bin/uv" 9.9.9
_out="$(_run PATH="${_work}/opt/bin:${_work}/tools")"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "uv version: uv 9.9.9"
t_assert_eq "" "$(cat "${_work}/installs")" "a pinned uv needs no installer"

t_case "a stale uv outside ~/.local/bin that would shadow the install fails, naming both paths"
_fake_uv "${_work}/usr/bin/uv" 0.1.0
_out="$(_run PATH="${_work}/usr/bin:${_work}/tools")"
t_assert_contains "${_out}" "rc=1"
t_assert_contains "${_out}" "DIE: uv_ensure_installed: ${_work}/usr/bin/uv is uv 0.1.0"
t_assert_contains "${_out}" "${_work}/home/.local/bin/uv"
t_assert_eq "" "$(cat "${_work}/installs")" "nothing is installed behind a shadowing uv"

t_case "no pin fails before anything runs"
_out="$(_run UV_VERSION=)"
t_assert_contains "${_out}" "rc=1"
t_assert_contains "${_out}" "no UV_VERSION"

t_summary
