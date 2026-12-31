#!/usr/bin/env python3
"""grant_reclaim_permission.py on settings in a temporary home; the real ~/.claude is never read, and Claude Code itself is not run."""

import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import grant_reclaim_permission as permission

CONTRACT = json.loads(permission.CONTRACT.read_text(encoding="utf-8"))
WANTED, OLDER = CONTRACT["text"], CONTRACT["replaces"]
QUOTED = json.dumps(WANTED)
COMMANDS = ("bash linux/host-config/reclaim-build-space.sh --agent", "pwsh -File windows/scripts/host/Free-BuildDiskSpace.ps1 -Apply")


def grant(text: str) -> str:
    return permission.grant(text, WANTED, OLDER)


def shared_start(one: str, other: str) -> int:
    return next((at for at, pair in enumerate(zip(one, other)) if pair[0] != pair[1]), min(len(one), len(other)))


def allowed(text: str) -> list[object]:
    return json.loads(text)["autoMode"]["allow"]


class ContractTest(unittest.TestCase):
    def test_the_text_names_both_commands_and_what_stays_excluded(self) -> None:
        self.assertEqual(CONTRACT["schema_version"], 1, "a new schema needs new readers")
        for part in (*COMMANDS, "do not run", "by exact name", "without force", "without their volumes",
                     "that no container uses, running or not", "a registry still has them",
                     "Running containers, named volumes, compile caches, unfinished work, network drives and second disks stay excluded"):
            self.assertIn(part, WANTED)
        for command in COMMANDS:
            script = command.split()[-2]
            self.assertTrue((ROOT.parents[1] / script).is_file(), f"{script} is allowed and does not exist")

    def test_each_older_text_is_another_one(self) -> None:
        self.assertEqual(len({WANTED, *OLDER}), 1 + len(OLDER))


class LayoutTest(unittest.TestCase):
    def assert_only_added(self, old: str, new: str) -> None:
        """Every byte of the old file is still there, in its order, around one new piece."""
        head = shared_start(old, new)
        tail = shared_start(old[head:][::-1], new[head:][::-1])
        self.assertGreater(len(new), len(old))
        self.assertEqual(head + tail, len(old), f"more than one place changed: {new!r}")

    def test_the_text_goes_behind_the_defaults_in_the_layout_of_the_list(self) -> None:
        cases = {
            '{\n  "autoMode": {\n    "allow": [\n      "$defaults",\n      "mine"\n    ]\n  },\n  "env": {"A":  1}\n}\n':
                '{\n  "autoMode": {\n    "allow": [\n      "$defaults",\n      ' + QUOTED + ',\n      "mine"\n    ]\n  },\n  "env": {"A":  1}\n}\n',
            '{"autoMode":{"allow":["$defaults","mine"]},"x":1}': '{"autoMode":{"allow":["$defaults", ' + QUOTED + ',"mine"]},"x":1}',
            '{\r\n\t"autoMode": {\r\n\t\t"allow": [\r\n\t\t\t"$defaults"\r\n\t\t]\r\n\t}\r\n}':
                '{\r\n\t"autoMode": {\r\n\t\t"allow": [\r\n\t\t\t"$defaults",\r\n\t\t\t' + QUOTED + '\r\n\t\t]\r\n\t}\r\n}',
        }
        for old, new in cases.items():
            with self.subTest(old):
                self.assertEqual(grant(old), new)
                self.assert_only_added(old, new)

    def test_a_new_list_starts_with_the_defaults(self) -> None:
        block = '"allow": [\n        "$defaults",\n        ' + QUOTED + '\n      ]'
        cases = {
            '{\n   "model": "x"\n}\n': '{\n   "model": "x",\n   "autoMode": {\n      "allow": [\n         "$defaults",\n         ' + QUOTED + "\n      ]\n   }\n}\n",
            '{\r\n  "model": "x"\r\n}':
                '{\r\n  "model": "x",\r\n  "autoMode": {\r\n    "allow": [\r\n      "$defaults",\r\n      ' + QUOTED + "\r\n    ]\r\n  }\r\n}",
            '{"model":"x"}': '{"model":"x", "autoMode": {"allow": ["$defaults", ' + QUOTED + "]}}",
            '{\n  "autoMode": {\n      "soft_deny": ["$defaults", "never"]\n  }\n}':
                '{\n  "autoMode": {\n      "soft_deny": ["$defaults", "never"],\n      ' + block + "\n  }\n}",
        }
        for old, new in cases.items():
            with self.subTest(old):
                self.assertEqual(grant(old), new)
                self.assert_only_added(old, new)
        for old in ("{}", "{ }\n", '{"autoMode": {}}', '{\n  "autoMode": {\n  }\n}'):
            with self.subTest(old):
                self.assertEqual(allowed(grant(old)), ["$defaults", WANTED])

    def test_a_list_without_the_defaults_does_not_get_them(self) -> None:
        self.assertEqual(allowed(grant('{"autoMode": {"allow": ["mine", "more"]}}')), ["mine", "more", WANTED])
        self.assertEqual(allowed(grant('{"autoMode": {"allow": []}}')), [WANTED])

    def test_everything_else_keeps_its_value(self) -> None:
        settings = {"env": {"allow": ["no"], "autoMode": {"allow": ["no"]}}, "hooks": [[], {}, "}]", 'a "quoted" \\ one', None, 1.5],
                    "autoMode": {"environment": ["$defaults"], "allow": ["$defaults", "caf\u00e9 \u2603"], "hard_deny": []}, "last": True}
        for indent in (None, 2, "\t"):
            for ascii_only in (True, False):
                old = json.dumps(settings, indent=indent, ensure_ascii=ascii_only)
                new = grant(old)
                self.assert_only_added(old, new)
                want = json.loads(old)
                want["autoMode"]["allow"].insert(1, WANTED)
                self.assertEqual(json.loads(new), want)

    def test_a_repeated_key_counts_as_every_reader_counts_it(self) -> None:
        new = grant('{"autoMode": {"allow": ["$defaults", "dead"]}, "autoMode": {"allow": ["$defaults"], "allow": ["$defaults", "live"]}}')
        self.assertEqual(allowed(new), ["$defaults", WANTED, "live"])


class OlderTextTest(unittest.TestCase):
    def test_an_older_text_is_replaced_in_its_place(self) -> None:
        for old in OLDER:
            text = json.dumps({"autoMode": {"allow": ["$defaults", old, "mine"]}}, indent=2)
            self.assertEqual(grant(text), text.replace(json.dumps(old), QUOTED))

    def test_no_older_text_stays_beside_the_new_one(self) -> None:
        for held in ([OLDER[0], OLDER[1]], [OLDER[0], OLDER[1], WANTED], [WANTED, OLDER[0], OLDER[0]], ["$defaults", OLDER[1], "mine", OLDER[0]]):
            for indent in (None, 2):
                new = allowed(grant(json.dumps({"autoMode": {"allow": held}}, indent=indent)))
                self.assertEqual(new.count(WANTED), 1, held)
                self.assertEqual([entry for entry in new if entry != WANTED], [entry for entry in held if entry not in (WANTED, *OLDER)])

    def test_words_of_the_owner_s_own_stay(self) -> None:
        own = OLDER[0] + " And one thing more."
        self.assertEqual(allowed(grant(json.dumps({"autoMode": {"allow": ["$defaults", own]}}))), ["$defaults", WANTED, own])


class CommandTest(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory(prefix="reclaim-permission-")
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.settings = self.home / "claude/settings.json"

    def run_command(self, *options: str, folder: str | None = "claude") -> subprocess.CompletedProcess[str]:
        # The home moves too, so no fault of the script can reach the real settings.
        env = {**os.environ, "HOME": str(self.home), "USERPROFILE": str(self.home), "CLAUDE_CONFIG_DIR": str(self.home / folder) if folder else ""}
        return subprocess.run([sys.executable, str(ROOT / "grant_reclaim_permission.py"), *options], env=env, check=False,
                              capture_output=True, text=True, encoding="utf-8", timeout=60)

    def give(self, text: str | bytes) -> None:
        self.settings.parent.mkdir(exist_ok=True)
        self.settings.write_bytes(text if isinstance(text, bytes) else text.encode())

    def copies(self) -> list[Path]:
        return sorted(self.settings.parent.glob("settings.json.*"))

    def test_a_grant_keeps_the_old_file_and_a_second_one_changes_nothing(self) -> None:
        old = b'\xef\xbb\xbf{\r\n  "autoMode": {\r\n    "allow": ["$defaults"]\r\n  }\r\n}\r\n'
        self.give(old)
        if os.name == "posix":
            self.settings.chmod(0o600)
        run = self.run_command()
        self.assertEqual(run.returncode, 0, run.stderr)
        new = self.settings.read_bytes()
        self.assertEqual(new, old.replace(b"]", b", " + QUOTED.encode() + b"]"))
        self.assertEqual([copy.read_bytes() for copy in self.copies()], [old])
        self.assertIn(str(self.copies()[0]), run.stdout)
        self.assertIn(WANTED, run.stdout, "the owner reads what they allow")
        if os.name == "posix":
            self.assertEqual([path.stat().st_mode & 0o777 for path in (self.settings, *self.copies())], [0o600, 0o600])
        again = self.run_command()
        self.assertEqual((again.returncode, self.settings.read_bytes(), len(self.copies())), (0, new, 1))
        self.assertIn("nothing to do", again.stdout)

    def test_a_missing_file_is_made_and_needs_no_copy(self) -> None:
        run = self.run_command(folder=None)
        self.assertEqual(run.returncode, 0, run.stderr)
        made = self.home / ".claude/settings.json"
        self.assertEqual(made.read_text(encoding="utf-8"), json.dumps({"autoMode": {"allow": ["$defaults", WANTED]}}, indent=2) + "\n")
        self.assertEqual([path.name for path in made.parent.iterdir()], ["settings.json"])

    def test_an_empty_file_counts_as_no_settings(self) -> None:
        for empty in (b"", b"\r\n", b"\xef\xbb\xbf"):
            with self.subTest(empty):
                self.give(empty)
                self.assertEqual(self.run_command("--check").stdout, "agents have no permission to free disk space here\n")
                run = self.run_command()
                self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                self.assertEqual(allowed(self.settings.read_text(encoding="utf-8-sig")), ["$defaults", WANTED])
                self.assertIn(empty, [copy.read_bytes() for copy in self.copies()])

    def test_every_run_keeps_a_copy_of_its_own(self) -> None:
        self.give(b"")
        kept = [b'{"run": 1, "longer": "than the next"}', b"{}", b'{"run": 3}']
        with mock.patch.object(permission.time, "strftime", return_value="20260101-000000"), contextlib.redirect_stdout(io.StringIO()):
            for old in kept:
                self.settings.write_bytes(old)
                permission.save(self.settings, b"new")
                self.assertEqual(self.settings.read_bytes(), b"new")
        self.assertCountEqual([copy.read_bytes() for copy in self.copies()], kept)

    def test_settings_that_cannot_be_written_get_no_copy(self) -> None:
        self.give("{}")
        # No file rights here: they do not stop root, which runs this suite in the image.
        with mock.patch.object(Path, "open", side_effect=PermissionError), self.assertRaises(PermissionError):
            permission.save(self.settings, b"new")
        self.assertEqual((self.settings.read_bytes(), self.copies()), (b"{}", []))

    def test_a_refusal_of_the_system_is_one_sentence(self) -> None:
        self.settings.mkdir(parents=True)
        for options in ((), ("--check",)):
            run = self.run_command(*options)
            self.assertEqual((run.returncode, run.stdout), (1, ""))
            self.assertRegex(run.stderr, r"\Anothing is granted: .*settings\.json'\n\Z")

    def test_unreadable_settings_stay_untouched(self) -> None:
        for broken in ("{", '{"a": 1,}', '// note\n{"a": 1}', "[]", '{"autoMode": []}', '{"autoMode": {"allow": {"a": "b"}}}', b'{"a": "\xff"}'):
            with self.subTest(broken):
                self.give(broken)
                before = self.settings.read_bytes()
                for options in ((), ("--dry-run",), ("--check",)):
                    run = self.run_command(*options)
                    self.assertEqual(run.returncode, 1, run.stdout)
                    self.assertIn("stays as it is", run.stdout)
                    self.assertEqual(run.stderr, "", "a refusal is one sentence")
                self.assertEqual((self.settings.read_bytes(), self.copies()), (before, []))

    def test_a_dry_run_names_the_change_and_makes_none(self) -> None:
        for allow, act in (["$defaults"], "would add the text"), (["$defaults", OLDER[0]], "would replace the older text"):
            text = json.dumps({"env": {"TOKEN": "hidden"}, "autoMode": {"allow": allow}})
            self.give(text)
            run = self.run_command("--dry-run")
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertIn(act, run.stdout)
            self.assertNotIn("hidden", run.stdout)
            self.assertEqual((self.settings.read_text(encoding="utf-8"), self.copies()), (text, []))

    def test_the_check_names_a_missing_and_an_older_permission(self) -> None:
        def check() -> tuple[int, str]:
            run = self.run_command("--check")
            self.assertEqual(run.stderr, "")
            return run.returncode, run.stdout.strip()

        self.assertEqual(check(), (0, ""), "a host without Claude Code needs none")
        self.settings.parent.mkdir()
        missing = (1, "agents have no permission to free disk space here")
        self.assertEqual(check(), missing, "a fresh Claude Code has no settings yet")
        self.assertFalse(self.settings.exists())
        self.give(json.dumps({"autoMode": {"allow": ["$defaults"], "soft_deny": [WANTED, OLDER[0]]}}))
        self.assertEqual(check(), missing)
        self.give(json.dumps({"autoMode": {"allow": ["$defaults", OLDER[1]]}}))
        self.assertEqual(check(), (1, "agents have an older permission to free disk space here"))
        self.give(json.dumps({"autoMode": {"allow": ["$defaults", WANTED]}}))
        self.assertEqual(check(), (0, ""))

    def test_the_help_says_who_runs_it(self) -> None:
        run = self.run_command("--help")
        self.assertIn("The owner runs this once per host", run.stdout)
        self.assertIn("An agent never runs it for itself", run.stdout)
        self.assertFalse(self.settings.parent.exists())


if __name__ == "__main__":
    unittest.main()
