#!/usr/bin/env bash
# <tool-pins.env> [gates root]: the gates image's contract, row by row; a row that cannot run is a failure: docs/gates-image.md#the-contract
set -euo pipefail

PINS="${1:?tool-pins.env is required}"
GATES_ROOT="${2:-/opt/gates}"
RUNTIME_UID="${RUNTIME_UID:-1001}"
_SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=linux/scripts/06-packaging/smoke-rows.sh
source "${_SCRIPT_DIR}/smoke-rows.sh"
# shellcheck source=linux/scripts/01-core/load-versions-env.sh
source "${LOAD_VERSIONS_ENV:-$(dirname "${PINS}")/load-versions-env.sh}"
load_versions_env "${PINS}"

# <tool> <pin> <version line filter>: the tool runs and reports exactly its pin.
_pin() {
  local tool="$1" pin="$2" filter="$3" got
  command -v "${tool}" >/dev/null 2>&1 || { printf '  %s is not on PATH\n' "${tool}" >&2; return 1; }
  got="$("${tool}" --version 2>&1 | sed -n "${filter}" | head -n1)" || true
  smoke_is "${got}" "${pin:-a pin}"
}
_uid() { smoke_is "$(id -u)" "${RUNTIME_UID}"; }
_shellcheck() { _pin shellcheck "${SHELLCHECK_VERSION#v}" 's/^version: //p'; }
_actionlint() { _pin actionlint "${ACTIONLINT_VERSION}" '1s/^[^0-9]*\([0-9][0-9.]*\).*/\1/p'; }
_hadolint() { _pin hadolint "${HADOLINT_VERSION#v}" 's/.*Linter \([0-9][0-9.]*\).*/\1/p'; }
_gitleaks() { _pin gitleaks "${GITLEAKS_VERSION}" '1s/^[^0-9]*\([0-9][0-9.]*\).*/\1/p'; }
_ruff() { _pin ruff "${RUFF_VERSION}" 's/^ruff \([0-9][0-9.]*\).*/\1/p'; }
_ty() { _pin ty "${TY_VERSION}" 's/^ty \([0-9][0-9.]*\).*/\1/p'; }
_gersemi() { _pin gersemi "$(sed -n 's/^dependencies = \["gersemi==\([0-9.]*\)"\].*/\1/p' "${GATES_ROOT}/quality/gersemi/pyproject.toml")" 's/^gersemi \([0-9][0-9.]*\).*/\1/p'; }
# <package> <requirements file>: the version linux/ansible pins, from the copy the installer left.
_ansible_pin() { sed -n "s/^$1==//p" "${GATES_ROOT}/ansible/$2"; }
_ansible() { _pin ansible-community "$(_ansible_pin ansible requirements.txt)" 's/^Ansible community version \([0-9][0-9.]*\).*/\1/p'; }
_ansible_lint() { _pin ansible-lint "$(_ansible_pin ansible-lint requirements-lint.txt)" 's/^ansible-lint \([0-9][0-9.]*\).*/\1/p'; }
# The path the suites over real playbooks take from the image's environment.
_ansible_playbook() {
  smoke_is "$(command -v ansible-playbook)" "${ANSIBLE_PLAYBOOK:-the ANSIBLE_PLAYBOOK the image sets}" || return 1
  ansible-playbook --version >/dev/null
}
# What the fleet's playbooks use beside ansible.builtin; test-gates-image.sh holds the list to them.
_ansible_collections() {
  local found name missing=0
  found="$(ansible-galaxy collection list 2>/dev/null)" || true
  for name in ansible.posix ansible.windows community.general community.windows; do
    grep -q "^${name} " <<< "${found}" || { printf '  collection %s is not found\n' "${name}" >&2; missing=1; }
  done
  return "${missing}"
}
_python_modules() { python3 -I -c 'import markdown_it, pytest, yaml'; }
_jq() { smoke_is "$(printf '{"a":1}' | jq -r .a)" 1; }
_git() { git --version >/dev/null; }
# The seeded cache serves a locked sync of the quality project offline, as lint-python-types.sh runs it.
_uv_offline_sync() {
  local dir rc=0
  dir="$(mktemp -d)"
  UV_OFFLINE=1 UV_PROJECT_ENVIRONMENT="${dir}/venv" uv sync --quiet --project "${GATES_ROOT}/quality" --locked --no-install-project || rc=1
  [ "${rc}" -ne 0 ] || { [ -x "${dir}/venv/bin/ruff" ] && [ -x "${dir}/venv/bin/ty" ]; } || rc=1
  rm -rf "${dir}"
  return "${rc}"
}
# No pwsh, by owner decision: the suites that need it run on the bare runner.
_no_pwsh() {
  if command -v pwsh >/dev/null 2>&1; then
    printf '  pwsh is on PATH: %s\n' "$(command -v pwsh)" >&2
    return 1
  fi
}

smoke_row runtime-user _uid
smoke_row shellcheck-pin _shellcheck
smoke_row actionlint-pin _actionlint
smoke_row hadolint-pin _hadolint
smoke_row gitleaks-pin _gitleaks
smoke_row ruff-pin _ruff
smoke_row ty-pin _ty
smoke_row gersemi-pin _gersemi
smoke_row ansible-pin _ansible
smoke_row ansible-lint-pin _ansible_lint
smoke_row ansible-playbook _ansible_playbook
smoke_row ansible-collections _ansible_collections
smoke_row python-modules _python_modules
smoke_row jq _jq
smoke_row git _git
smoke_row uv-offline-sync _uv_offline_sync
smoke_row no-pwsh _no_pwsh
smoke_row no-toolchain smoke_no_toolchain

smoke_rows_verdict gates-smoke
