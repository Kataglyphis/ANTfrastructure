"""Loopback proofs for the Windows reboot and PowerShell lookup; no Windows host is touched.

The temporary action raises real Ansible connection exceptions and returns scripted answers.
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
RESOLVE = ROOT / "linux/ansible/tasks/resolve-rustdesk-pwsh.yml"
GROUP = ROOT / "linux/ansible/inventory/group_vars/all/rustdesk.yml"
LINUX = ROOT / "linux/ansible/tasks/update-rustdesk-linux.yml"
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


class FakeWindowsCase(unittest.TestCase):
    def run_tasks(self, tasks: list[dict[str, Any]], variables: dict[str, Any], responses: list[dict[str, Any]]) -> tuple[int, int, str]:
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
                "vars": variables,
                "tasks": tasks,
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


@unittest.skipUnless(PLAYBOOK, "set ANSIBLE_PLAYBOOK or put ansible-playbook on PATH")
class PowerShellLookupTests(FakeWindowsCase):
    STORE = r"C:\Program Files\WindowsApps\Microsoft.PowerShell_7.7.1.0_arm64__8wekyb3d8bbwe\pwsh.exe"

    def lookup(self, *answers: str) -> tuple[int, int, str]:
        return self.run_tasks([
            {"name": "Look up PowerShell 7", "ansible.builtin.include_tasks": str(RESOLVE)},
            {"name": "Show the result", "ansible.builtin.debug": {"msg": "resolved={{ rustdesk_pwsh_resolved }}"}},
        ], yaml.safe_load(GROUP.read_text(encoding="utf-8")), [{"stdout": answer} for answer in answers])

    def test_the_store_and_protected_installations_are_accepted(self) -> None:
        for path in (self.STORE, r"C:\Program Files\ANTfrastructure Maintenance v2\runtime\pwsh.exe"):
            with self.subTest(path=path):
                rc, calls, output = self.lookup(path + "\r\n", "ready\r\n")
                self.assertEqual((0, 2), (rc, calls), output)
                self.assertIn("resolved=" + path.replace("\\", "\\\\"), output)

    def test_an_untrusted_or_missing_powershell_never_runs(self) -> None:
        preview = self.STORE.replace("PowerShell_", "PowerShellPreview_")
        for path in ("", "pwsh.exe", preview, r"C:\Users\Public\pwsh.exe", self.STORE + r"\..\..\x\pwsh.exe"):
            with self.subTest(path=path):
                rc, calls, output = self.lookup(path, "ready")
                self.assertNotEqual(0, rc, output)
                self.assertEqual(1, calls, output)
                self.assertIn("Found no trusted PowerShell 7", output)

    def test_a_powershell_that_does_not_answer_ready_is_refused(self) -> None:
        rc, calls, output = self.lookup(self.STORE, "")
        self.assertNotEqual(0, rc, output)
        self.assertEqual(2, calls, output)
        self.assertNotIn("resolved=", output)


@unittest.skipUnless(PLAYBOOK, "set ANSIBLE_PLAYBOOK or put ansible-playbook on PATH")
class LinuxSessionTests(FakeWindowsCase):
    MANAGER = "1375 /usr/share/rustdesk/rustdesk --server\n1618 /usr/share/rustdesk/rustdesk --cm"
    LIVE = 'tcp 0 0 192.0.2.1:21118 192.0.2.2:40000 users:(("rustdesk",pid=1375,fd=19))'

    def session_open(self, processes: str, connections: str) -> bool:
        block = yaml.safe_load(LINUX.read_text(encoding="utf-8"))[-1]["block"]
        detect = next(task for task in block if task["name"] == "Detect an active RustDesk session")
        rc, _, output = self.run_tasks(
            [detect, {"name": "Show", "ansible.builtin.debug": {"msg": "open={{ rustdesk_session_open | bool }}"}}],
            {"rustdesk_processes": {"stdout": processes}, "rustdesk_connections": {"stdout": connections}},
            [],
        )
        self.assertEqual(0, rc, output)
        return "open=True" in output

    def test_only_a_manager_with_a_live_connection_is_a_session(self) -> None:
        self.assertTrue(self.session_open(self.MANAGER, self.LIVE))
        self.assertFalse(self.session_open(self.MANAGER, 'tcp 0 0 192.0.2.1:22 192.0.2.2:40000 users:(("sshd",pid=9,fd=4))'))
        self.assertFalse(self.session_open("1375 /usr/share/rustdesk/rustdesk --server", self.LIVE))


@unittest.skipUnless(PLAYBOOK, "set ANSIBLE_PLAYBOOK or put ansible-playbook on PATH")
class RebootPollTests(FakeWindowsCase):
    def run_reboot(self, responses: list[dict[str, Any]], timeout: int = 4) -> tuple[int, int, str]:
        show = "attempt={{ trusted_reboot_poll_attempt }} ok={{ trusted_reboot_poll_ok }} after={{ trusted_reboot_boot_after_value }}"
        return self.run_tasks([
            {"name": "Run the production trusted reboot lane", "ansible.builtin.include_tasks": str(REBOOT)},
            {
                "name": "Show the poll result",
                "ansible.builtin.debug": {
                    "msg": show + " batches={{ trusted_reboot_poll_batch_count }} size={{ trusted_reboot_poll_batch_size }}",
                },
            },
        ], {
            "rustdesk_pwsh_resolved": "fake-pwsh",
            "trusted_reboot_timeout": timeout,
            "trusted_reboot_poll_delay": 1,
        }, responses)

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
