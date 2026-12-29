#!/usr/bin/env bash
# The end of Update the fleet on the control node: Semaphore's recreation and the delayed reboot; nothing is restarted.
set -euo pipefail
# test-deps: linux/ansible/playbooks/update.yml
python3 "$(dirname "${BASH_SOURCE[0]}")/fleet_update_tests.py" "$@"
