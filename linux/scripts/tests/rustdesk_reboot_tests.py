"""Loopback proofs for the trusted Windows reboot lane; no Windows host is touched.

The temporary action raises real Ansible connection exceptions and returns scripted boot times.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from typing import Any

import yaml

ROOT = Path(__file__).resolve().parents[3]
REBOOT = ROOT / "linux/ansible/tasks/reboot-windows-trusted.yml"
PLAYBOOK = os.environ.get("ANSIBLE_PLAYBOOK") or shutil.which("ansible-playbook")
FAKE_ACTION = '''import json
import os
from ansible.errors import AnsibleConnectionFailure
from ansible.plugins.action import ActionBase

class ActionModule(ActionBase):
    def run(self, tmp=None, task_vars=None):
        result = super().run(tmp, task_vars)
        state = os.environ["FAKE_WIN_SHELL_STATE"]
        try:
            with open(state, encoding="utf-8") as stream:
                index = int(stream.read())
        except FileNotFoundError:
            index = 0
        with open(state, "w", encoding="utf-8") as stream:
            stream.write(str(index + 1))
        sequence = json.loads(os.environ["FAKE_WIN_SHELL_SEQUENCE"])
        item = sequence[min(index, len(sequence) - 1)]
        if item.get("unreachable"):
            raise AnsibleConnectionFailure("fake disconnect")
        result.update(stdout=item.get("stdout", ""), rc=0, changed=False)
        return result
'''


@unittest.skipUnless(PLAYBOOK, "set ANSIBLE_PLAYBOOK or put ansible-playbook on PATH")
class RebootPollTests(unittest.TestCase):
    def run_reboot(self, responses: list[dict[str, Any]], timeout: int = 4) -> tuple[int, int, str]:
        with tempfile.TemporaryDirectory(prefix="rustdesk-reboot-") as temporary:
            work = Path(temporary)
            action = work / "collections/ansible_collections/ansible/windows/plugins/action/win_shell.py"
            action.parent.mkdir(parents=True)
            action.write_text(FAKE_ACTION, encoding="utf-8")
            play = work / "play.yml"
            play.write_text(yaml.safe_dump([{
                "hosts": "localhost",
                "connection": "local",
                "gather_facts": False,
                "vars": {
                    "rustdesk_pwsh_trusted_runtime": "fake-pwsh",
                    "trusted_reboot_timeout": timeout,
                    "trusted_reboot_poll_delay": 1,
                },
                "tasks": [
                    {
                        "name": "Run the production trusted reboot lane",
                        "ansible.builtin.include_tasks": str(REBOOT),
                    },
                    {
                        "name": "Show the poll result",
                        "ansible.builtin.debug": {
                            "msg": "attempt={{ trusted_reboot_poll_attempt }} ok={{ trusted_reboot_poll_ok }} after={{ trusted_reboot_boot_after_value }} batches={{ trusted_reboot_poll_batch_count }} size={{ trusted_reboot_poll_batch_size }}",
                        },
                    },
                ],
            }], sort_keys=False), encoding="utf-8")
            config = work / "ansible.cfg"
            config.write_text("[defaults]\nretry_files_enabled = False\n", encoding="utf-8")
            state = work / "state"
            environment = os.environ.copy()
            environment.update({
                "ANSIBLE_CONFIG": str(config),
                "ANSIBLE_COLLECTIONS_PATH": str(work / "collections"),
                "ANSIBLE_NOCOLOR": "1",
                "FAKE_WIN_SHELL_STATE": str(state),
                "FAKE_WIN_SHELL_SEQUENCE": json.dumps(responses),
            })
            run = subprocess.run(
                [str(PLAYBOOK), "-i", "localhost,", str(play)],
                text=True,
                capture_output=True,
                check=False,
                timeout=60,
                env=environment,
            )
            calls = int(state.read_text(encoding="utf-8")) if state.exists() else 0
            return run.returncode, calls, run.stdout + run.stderr

    def assert_success_after_two_polls(self, responses: list[dict[str, Any]]) -> None:
        rc, calls, output = self.run_reboot(responses)
        self.assertEqual(0, rc, output)
        self.assertEqual(4, calls, output)
        self.assertIn("attempt=2 ok=True after=200 batches=4 size=1", output)

    def test_disconnect_is_retried_until_a_new_boot_answers(self) -> None:
        self.assert_success_after_two_polls([
            {"stdout": "100"},
            {"stdout": ""},
            {"unreachable": True},
            {"stdout": "200"},
        ])

    def test_old_boot_answer_is_not_completion(self) -> None:
        self.assert_success_after_two_polls([
            {"stdout": "100"},
            {"stdout": ""},
            {"stdout": "100"},
            {"stdout": "200"},
        ])

    def test_success_on_the_final_attempt_completes(self) -> None:
        rc, calls, output = self.run_reboot([
            {"stdout": "100"},
            {"stdout": ""},
            {"stdout": "100"},
            {"stdout": "100"},
            {"stdout": "200"},
        ], timeout=3)
        self.assertEqual(0, rc, output)
        self.assertEqual(5, calls, output)
        self.assertIn("attempt=3 ok=True after=200 batches=3 size=1", output)

    def test_unchanged_boot_fails_at_the_attempt_limit(self) -> None:
        rc, calls, output = self.run_reboot([
            {"stdout": "100"},
            {"stdout": ""},
            {"stdout": "100"},
        ], timeout=2)
        self.assertNotEqual(0, rc, output)
        self.assertEqual(4, calls, output)
        self.assertIn("trusted_reboot_poll_ok", output)

    def test_persistent_disconnect_fails_at_the_attempt_limit(self) -> None:
        rc, calls, output = self.run_reboot([
            {"stdout": "100"},
            {"stdout": ""},
            {"unreachable": True},
        ], timeout=2)
        self.assertNotEqual(0, rc, output)
        self.assertEqual(4, calls, output)
        self.assertIn("trusted_reboot_poll_ok", output)

    def test_sixteen_batches_fail_without_recursing_too_deep(self) -> None:
        rc, calls, output = self.run_reboot([
            {"stdout": "100"},
            {"stdout": ""},
            {"unreachable": True},
        ], timeout=16)
        self.assertNotEqual(0, rc, output)
        self.assertEqual(18, calls, output)
        self.assertIn("after 16 attempts in 16 batches", output)
        self.assertNotIn("RecursionError", output)
        self.assertNotIn("maximum recursion depth", output)


if __name__ == "__main__":
    unittest.main()
