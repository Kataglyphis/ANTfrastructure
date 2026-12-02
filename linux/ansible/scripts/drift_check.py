#!/usr/bin/env python3
"""Fails when a playbook's dry run would change something: a host has drifted from the repository.

Semaphore runs it weekly as *Check for drift*; see ../README.md#checks. Each playbook runs with --check and
Ansible's JSON callback. A changed task is a file, unit or container that differs from what the repository says, so
somebody changed it by hand or a run did not finish. Run from linux/ansible: scripts/drift_check.py playbooks/a.yml ...
"""

from __future__ import annotations

import json
import os
import subprocess
import sys


def changed_tasks(playbook: str) -> list[str]:
    # Semaphore's profile_tasks would print into the JSON, so only the JSON callback runs.
    env = {k: v for k, v in os.environ.items() if k != "ANSIBLE_CALLBACKS_ENABLED"}
    env["ANSIBLE_STDOUT_CALLBACK"] = "ansible.posix.json"
    run = subprocess.run(["ansible-playbook", "--check", playbook], env=env, capture_output=True, text=True, check=False)
    try:
        result = json.loads(run.stdout)
    except json.JSONDecodeError:
        sys.stderr.write(run.stdout[-2000:] + run.stderr[-2000:])
        raise SystemExit(f"drift_check: {playbook} did not finish (rc={run.returncode})") from None
    found = [
        f"{host}: {task['task']['name']}"
        for play in result.get("plays", [])
        for task in play.get("tasks", [])
        for host, outcome in task.get("hosts", {}).items()
        if outcome.get("changed")
    ]
    if run.returncode not in (0, 2) or any(s.get("failures") or s.get("unreachable") for s in result["stats"].values()):
        found.append(f"{playbook}: failed or unreachable (rc={run.returncode})")
    return found


def main() -> int:
    drift = {playbook: changed_tasks(playbook) for playbook in sys.argv[1:]}
    for playbook, tasks in drift.items():
        print(f"{playbook}: {'no drift' if not tasks else f'{len(tasks)} change(s) a real run would make'}")
        for task in tasks:
            print(f"  {task}")
    return 1 if any(drift.values()) else 0


if __name__ == "__main__":
    sys.exit(main())
