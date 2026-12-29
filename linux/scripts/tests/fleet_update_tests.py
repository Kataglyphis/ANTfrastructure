"""Tests for the end of Update the fleet on the control node: Semaphore's recreation and the delayed reboot; nothing is restarted."""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[3]
UPDATE = ROOT / "linux/ansible/playbooks/update.yml"
PLAYBOOK = os.environ.get("ANSIBLE_PLAYBOOK") or shutil.which("ansible-playbook")
RECREATE = "Recreate the services that run this update, after it has ended"
REBOOT = "Schedule a delayed reboot (control node; inline would kill the run)"
# systemd-run's own check, which failed the run of 2026-12-20.
FAKE_SYSTEMD_RUN = '''#!/bin/sh
for argument in "$@"; do
  case "$argument" in
    --working-directory=*..*) echo "WorkingDirectory= expects a normalized path or '~'" >&2; exit 1 ;;
  esac
done
printf '%s\\n' "$@" > "$FAKE_LOG"
'''


def update_tasks() -> list[dict]:
    plays = yaml.safe_load(UPDATE.read_text(encoding="utf-8"))
    return next(play for play in plays if play["name"] == "Keep the fleet up to date")["tasks"]


def number(pattern: str, text: str) -> int:
    match = re.search(pattern, text)
    if match is None:
        raise AssertionError(f"{pattern} is not in {text}")
    return int(match[1])


class RebootOrderTests(unittest.TestCase):
    def test_nothing_logs_in_after_the_reboot_is_scheduled(self) -> None:
        names = [task["name"] for task in update_tasks()]
        self.assertIn(RECREATE, names)
        self.assertEqual(REBOOT, names[-1])

    def test_the_reboot_leaves_time_to_recreate_semaphore(self) -> None:
        tasks = {task["name"]: task for task in update_tasks()}
        timer = number(r"--on-active=(\d+)", tasks[RECREATE]["ansible.builtin.command"]["argv"])
        delay = number(r"shutdown -r \+(\d+)$", tasks[REBOOT]["ansible.builtin.command"])
        self.assertGreaterEqual(delay * 60 - timer, 120)

    def test_systemd_gets_a_normalized_directory(self) -> None:
        # RecreateTimerTests proves it for real, but only where Ansible is installed.
        argv = next(task for task in update_tasks() if task["name"] == RECREATE)["ansible.builtin.command"]["argv"]
        self.assertRegex(argv, r"'--working-directory=' \+ \([^()]*\) \| normpath,")


@unittest.skipUnless(PLAYBOOK, "set ANSIBLE_PLAYBOOK or put ansible-playbook on PATH")
class RecreateTimerTests(unittest.TestCase):
    def test_systemd_accepts_the_timer(self) -> None:
        with tempfile.TemporaryDirectory(prefix="fleet-update-") as temporary:
            work = Path(temporary).resolve()
            playbooks = work / "linux/ansible/playbooks"
            playbooks.mkdir(parents=True)
            fake = work / "bin/systemd-run"
            fake.parent.mkdir()
            fake.write_text(FAKE_SYSTEMD_RUN, encoding="utf-8")
            fake.chmod(0o755)
            task = next(task for task in update_tasks() if task["name"] == RECREATE)
            play = playbooks / "play.yml"
            play.write_text(yaml.safe_dump([{
                "hosts": "localhost", "connection": "local", "gather_facts": False, "tasks": [task],
                "vars": {
                    "ansible_env": {"PATH": "/usr/bin"},
                    "managed_compose_projects": ["linux/homeassistant/compose.yaml"],
                    "managed_compose_deferred_services": ["semaphore"],
                },
            }]), encoding="utf-8")
            log = work / "log"
            config = work / "ansible.cfg"
            config.touch()
            run = subprocess.run(
                [str(PLAYBOOK), "-i", "localhost,", str(play)], text=True, capture_output=True, check=False, timeout=60, cwd=work,
                env=os.environ | {"PATH": f"{fake.parent}:{os.environ['PATH']}", "FAKE_LOG": str(log), "ANSIBLE_CONFIG": str(config)},
            )
            self.assertEqual(0, run.returncode, run.stdout + run.stderr)
            arguments = log.read_text(encoding="utf-8").splitlines()
            self.assertIn(f"--working-directory={work}", arguments)
            self.assertEqual(["up", "-d", "--force-recreate", "semaphore"], arguments[-4:])


if __name__ == "__main__":
    unittest.main()
