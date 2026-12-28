"""Tests for the by-hand PC updates: the real playbooks over fake Windows modules; no host is touched."""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[3]
ANSIBLE = ROOT / "linux/ansible"
PLAYBOOK = os.environ.get("ANSIBLE_PLAYBOOK") or shutil.which("ansible-playbook")
# Ansible resolves every module of an included file, also of tasks it then skips.
MODULES = (
    "win_ping", "win_shell", "win_copy", "win_reboot", "win_service", "win_reg_stat",
    "win_tempfile", "win_get_url", "win_package", "win_file",
)
FAKE_ACTION = '''import os
from ansible.errors import AnsibleConnectionFailure
from ansible.plugins.action import ActionBase

class ActionModule(ActionBase):
    _supports_check_mode = True

    def run(self, tmp=None, task_vars=None):
        result = super().run(tmp, task_vars)
        host = task_vars["inventory_hostname"]
        name = self._task.action.rsplit(".", 1)[-1]
        with open(os.environ["FAKE_LOG"], "a", encoding="utf-8") as stream:
            stream.write(f"{host} {name}\\n")
        if host in os.environ["FAKE_OFF"].split(","):
            raise AnsibleConnectionFailure("fake: switched off")
        command = str(self._task.args.get("_raw_params") or self._task.args.get("cmd") or "")
        answer = "NONE"
        if "RebootPending" in command:
            answer = "yes"
        elif "explorer" in command:
            answer = os.environ["FAKE_SIGNED_IN"]
        elif "Get-PSDrive" in command:
            answer = "5" if host in os.environ["FAKE_FULL"].split(",") else "100"
        result.update(changed=False, rc=0, stdout=answer, stdout_lines=[answer])
        return result
'''


class PcWiringTests(unittest.TestCase):
    def test_pcs_stay_out_of_the_scheduled_and_monitored_group(self) -> None:
        groups = yaml.safe_load((ANSIBLE / "inventory/hosts.yml").read_text(encoding="utf-8"))["all"]["children"]
        self.assertTrue(groups["pcs"]["hosts"])
        self.assertFalse(set(groups["pcs"]["hosts"]) & set(groups["windows"]["hosts"]))
        self.assertNotIn("children", groups["windows"])

    def test_the_pc_run_never_restarts_a_signed_in_user(self) -> None:
        plays = yaml.safe_load((ANSIBLE / "playbooks/update-pcs.yml").read_text(encoding="utf-8"))
        self.assertEqual("update-windows.yml", plays[-1]["ansible.builtin.import_playbook"])
        self.assertEqual({"update_windows_hosts": "pcs_reachable", "windows_reboot_when_signed_in": False, "windows_min_free_gb": 20}, plays[-1]["vars"])
        tasks = yaml.safe_load((ANSIBLE / "playbooks/update-windows.yml").read_text(encoding="utf-8"))[0]["tasks"]
        reboot = next(task for task in tasks if "ansible.windows.win_reboot" in task)
        self.assertIn("windows_restart_allowed | bool", reboot["when"])

    def test_semaphore_offers_the_pc_run_without_a_schedule(self) -> None:
        setup = (ANSIBLE / "scripts/semaphore-setup.sh").read_text(encoding="utf-8")
        self.assertIn("'Update my PCs|playbooks/update-pcs.yml|'\n", setup)


@unittest.skipUnless(PLAYBOOK, "set ANSIBLE_PLAYBOOK or put ansible-playbook on PATH")
class PcRunTests(unittest.TestCase):
    def run_playbook(self, name: str, *, off: str = "", signed_in: str = "0", full: str = "") -> tuple[int, list[str], str]:
        with tempfile.TemporaryDirectory(prefix="pc-updates-") as temporary:
            work = Path(temporary)
            actions = work / "collections/ansible_collections/ansible/windows/plugins/action"
            actions.mkdir(parents=True)
            for module in MODULES:
                (actions / f"{module}.py").write_text(FAKE_ACTION, encoding="utf-8")
            inventory = work / "hosts.yml"
            inventory.write_text(yaml.safe_dump({"all": {
                "vars": {"ansible_connection": "local", "rustdesk_update": False},
                "children": {
                    "windows": {"hosts": {"win-1": {}}},
                    "pcs": {"hosts": {"pc-1": {}, "pc-2": {}}},
                },
            }}), encoding="utf-8")
            log = work / "log"
            log.touch()
            (work / "ansible.cfg").write_text("[defaults]\nretry_files_enabled = False\n", encoding="utf-8")
            run = subprocess.run(
                [str(PLAYBOOK), "-i", str(inventory), str(ANSIBLE / "playbooks" / name)],
                text=True, capture_output=True, check=False, timeout=60,
                env=os.environ | {
                    "ANSIBLE_CONFIG": str(work / "ansible.cfg"),
                    "ANSIBLE_COLLECTIONS_PATH": str(work / "collections"),
                    "ANSIBLE_NOCOLOR": "1",
                    "FAKE_LOG": str(log), "FAKE_OFF": off, "FAKE_SIGNED_IN": signed_in,
                    "FAKE_FULL": full,
                },
            )
            return run.returncode, log.read_text(encoding="utf-8").splitlines(), run.stdout + run.stderr

    def test_a_pc_that_is_off_is_skipped_and_a_signed_in_user_keeps_the_session(self) -> None:
        rc, calls, output = self.run_playbook("update-pcs.yml", off="pc-2", signed_in="1")
        self.assertEqual(0, rc, output)
        self.assertIn("on: pc-1; off, skipped: pc-2", output)
        self.assertIn("RESTART DUE on pc-1", output)
        self.assertIn("pc-1 win_shell", calls)
        self.assertNotIn("pc-1 win_reboot", calls)
        self.assertEqual({"pc-2 win_ping"}, {call for call in calls if call.startswith("pc-2")})
        self.assertFalse([call for call in calls if call.startswith("win-1")])

    def test_a_pc_nobody_uses_restarts(self) -> None:
        rc, calls, output = self.run_playbook("update-pcs.yml")
        self.assertEqual(0, rc, output)
        self.assertIn("pc-1 win_reboot", calls)
        self.assertIn("pc-2 win_reboot", calls)
        self.assertNotIn("RESTART DUE", output)

    def test_a_pc_with_a_full_disk_is_refused_and_the_others_go_on(self) -> None:
        rc, calls, output = self.run_playbook("update-pcs.yml", full="pc-2")
        self.assertNotEqual(0, rc, output)
        self.assertIn("DISK FULL on pc-2: 5 GB free, updates need 20", output)
        self.assertEqual(["pc-2 win_ping", "pc-2 win_shell"], [call for call in calls if call.startswith("pc-2")])
        self.assertIn("pc-1 win_reboot", calls)

    def test_a_run_without_any_pc_says_so(self) -> None:
        rc, calls, output = self.run_playbook("update-pcs.yml", off="pc-1,pc-2")
        self.assertNotEqual(0, rc, output)
        self.assertIn("No PC answered", output)
        self.assertEqual({"pc-1 win_ping", "pc-2 win_ping"}, set(calls))

    def test_the_scheduled_windows_run_leaves_the_pcs_alone(self) -> None:
        rc, calls, output = self.run_playbook("update-windows.yml", signed_in="1")
        self.assertEqual(0, rc, output)
        self.assertIn("win-1 win_reboot", calls)
        self.assertFalse([call for call in calls if call.startswith("pc-")])


if __name__ == "__main__":
    unittest.main()
