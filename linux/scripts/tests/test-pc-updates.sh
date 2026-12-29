#!/usr/bin/env bash
# The by-hand PC updates: wiring, and the real playbooks over fake Windows modules; no host is touched.
set -euo pipefail
# test-deps: linux/ansible/playbooks/update-pcs.yml linux/ansible/playbooks/update-windows.yml linux/ansible/playbooks/find-reachable.yml linux/ansible/inventory/hosts.yml linux/ansible/scripts/semaphore-setup.sh linux/ansible/tasks/update-rustdesk-windows.yml
python3 "$(dirname "${BASH_SOURCE[0]}")/pc_update_tests.py" "$@"
