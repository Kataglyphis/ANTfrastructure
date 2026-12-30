#!/usr/bin/env bash
# Every check of the playbooks that needs Ansible: syntax, ansible-lint and the suites that run them; see docs/gates-image.md#the-ansible-lock
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# <command> <requirements file>: the release on PATH is the one that file pins.
at_pin() {
  local got
  got="$("$1" --version 2>/dev/null | sed -n '1s/^[^0-9]*\([0-9][0-9.]*\).*/\1/p')" || true
  grep -qxE "[a-z-]+==${got:-none}" "$2"
}
at_pins() {
  at_pin ansible-community requirements.txt || return 1
  at_pin ansible-lint requirements-lint.txt
}

# The gates image holds an older release than the pull request that moves a pin, which must be checked with the new one.
if ! at_pins; then
  echo "check-playbooks: Ansible on PATH is not at the pins; installing requirements.lock"
  venv="$(mktemp -d)"
  trap 'rm -rf "${venv}"' EXIT
  python3 -m venv "${venv}"
  "${venv}/bin/python3" -m pip install --quiet --disable-pip-version-check --require-hashes --only-binary :all: -r requirements.lock
  PATH="${venv}/bin:${PATH}"
  at_pins || { echo "check-playbooks: requirements.lock is behind requirements*.txt; run the command in its second line here" >&2; exit 1; }
fi

# The gitignored host_vars are absent in CI; every playbook parses without them.
for playbook in playbooks/*.yml; do
  ansible-playbook --syntax-check "${playbook}"
done
ansible-lint playbooks tasks
ANSIBLE_PLAYBOOK="$(command -v ansible-playbook)" RUN_TESTS_ONLY="test-fleet-update.sh test-pc-updates.sh test-rustdesk-reboot.sh" \
  bash ../scripts/tests/run-tests.sh
