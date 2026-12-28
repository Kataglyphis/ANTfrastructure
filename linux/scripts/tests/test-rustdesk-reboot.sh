#!/usr/bin/env bash
# Real-Ansible loopback proofs with a fake win_shell action; no installer or fleet host is touched.
set -euo pipefail
# test-deps: linux/ansible/tasks/update-rustdesk-linux.yml linux/ansible/tasks/resolve-rustdesk-pwsh.yml linux/ansible/inventory/group_vars/all/rustdesk.yml linux/ansible/tasks/reboot-windows-trusted.yml linux/ansible/tasks/reboot-windows-trusted-poll.yml linux/ansible/tasks/reboot-windows-trusted-poll-once.yml
python3 "$(dirname "${BASH_SOURCE[0]}")/rustdesk_reboot_tests.py" "$@"
