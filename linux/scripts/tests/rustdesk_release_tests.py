"""Offline tests for RustDesk release selection and its Ansible wiring."""

from __future__ import annotations

import hashlib
import importlib.util
import json
import subprocess
import sys
import unittest
from pathlib import Path
from typing import Any

import yaml

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "linux/ansible/scripts/rustdesk_release.py"
SPEC = importlib.util.spec_from_file_location("rustdesk_release", SCRIPT)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"cannot load {SCRIPT}")
SELECTOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SELECTOR)


def asset(
    version: str,
    architecture: str,
    extension: str,
    *,
    variant: str = "plain",
    digest: str | None = None,
    url: str | None = None,
) -> dict[str, Any]:
    prefix = "rustdesk-unattended-wayland" if variant == "unattended-wayland" else "rustdesk"
    name = f"{prefix}-{version}-{architecture}.{extension}"
    digest = digest or hashlib.sha256(name.encode()).hexdigest()
    return {
        "name": name,
        "browser_download_url": url or f"https://github.com/rustdesk/rustdesk/releases/download/{version}/{name}",
        "digest": f"sha256:{digest}",
    }


def release(
    version: str,
    assets: list[dict[str, Any]],
    *,
    tag: str | None = None,
    prerelease: bool = False,
    draft: bool = False,
) -> dict[str, Any]:
    return {
        "tag_name": tag or version,
        "prerelease": prerelease,
        "draft": draft,
        "assets": assets,
    }


def select(
    payload: Any,
    *,
    platform: str = "linux",
    architecture: str = "aarch64",
    variant: str = "plain",
    installed: str = "1.5.4",
) -> dict[str, Any]:
    return SELECTOR.select_release(payload, platform, architecture, variant, installed)


def walk_tasks(value: Any) -> list[dict[str, Any]]:
    found: list[dict[str, Any]] = []
    if isinstance(value, list):
        for item in value:
            found.extend(walk_tasks(item))
    elif isinstance(value, dict):
        if "name" in value:
            found.append(value)
        for key in ("block", "always", "tasks"):
            if key in value:
                found.extend(walk_tasks(value[key]))
    return found


def task_named(relative: str, name: str) -> dict[str, Any]:
    tasks = walk_tasks(yaml.safe_load((ROOT / relative).read_text()))
    matches = [task for task in tasks if task.get("name") == name]
    if len(matches) != 1:
        raise AssertionError(f"expected one {name!r} task in {relative}, found {len(matches)}")
    return matches[0]


class ReleaseSelectionTests(unittest.TestCase):
    def test_linux_selects_the_matching_deb_and_ignores_prereleases(self) -> None:
        payload = [
            release("9.0.0", [asset("9.0.0", "aarch64", "deb")], prerelease=True),
            release("1.5.5", [asset("1.5.5", "x86_64", "deb"), asset("1.5.5", "aarch64", "deb")]),
        ]
        result = select(payload)
        self.assertEqual("1.5.5", result["version"])
        self.assertEqual("rustdesk-1.5.5-aarch64.deb", result["asset"])
        self.assertTrue(result["update_needed"])
        self.assertFalse(result["downgrade_blocked"])

    def test_windows_selects_the_matching_msi_for_arm64(self) -> None:
        payload = [release("1.5.5", [
            asset("1.5.5", "x86_64", "msi"),
            asset("1.5.5", "aarch64", "msi"),
            asset("1.5.5", "aarch64", "exe"),
        ])]
        result = select(payload, platform="windows", architecture="ARM64", installed="1.5.3")
        self.assertEqual("rustdesk-1.5.5-aarch64.msi", result["asset"])
        self.assertEqual("aarch64", result["architecture"])

    def test_unattended_variant_never_falls_back_to_the_plain_deb(self) -> None:
        payload = [
            release("1.5.5", [asset("1.5.5", "x86_64", "deb")]),
            release("1.5.3", [
                asset("1.5.3", "x86_64", "deb"),
                asset("1.5.3", "x86_64", "deb", variant="unattended-wayland"),
            ]),
        ]
        result = select(payload, architecture="x86_64", variant="unattended-wayland", installed="1.5.0")
        self.assertEqual("1.5.3", result["version"])
        self.assertEqual("rustdesk-unattended-wayland-1.5.3-x86_64.deb", result["asset"])

    def test_version_order_is_numeric_not_lexicographic(self) -> None:
        payload = [
            release("1.5.9", [asset("1.5.9", "aarch64", "deb")]),
            release("1.5.10", [asset("1.5.10", "aarch64", "deb")]),
        ]
        self.assertEqual("1.5.10", select(payload)["version"])

    def test_trailing_zeroes_and_debian_revisions_are_current(self) -> None:
        payload = [release("1.5.5", [asset("1.5.5", "aarch64", "deb")])]
        for installed in ("1.5.5", "1.5.5.0", "1:1.5.5-1"):
            with self.subTest(installed=installed):
                result = select(payload, installed=installed)
                self.assertTrue(result["installed_matches"])
                self.assertFalse(result["update_needed"])

    def test_a_newer_installed_version_is_not_downgraded(self) -> None:
        payload = [release("1.5.5", [asset("1.5.5", "aarch64", "deb")])]
        result = select(payload, installed="1.5.6")
        self.assertTrue(result["downgrade_blocked"])
        self.assertFalse(result["update_needed"])

    def test_an_epoch_blocks_a_cross_version_downgrade(self) -> None:
        payload = [release("1.5.0", [asset("1.5.0", "aarch64", "deb")])]
        result = select(payload, installed="2:1.0.0-1")
        self.assertTrue(result["downgrade_blocked"])
        self.assertFalse(result["update_needed"])
        self.assertFalse(result["installed_matches"])

    def test_an_unknown_suffix_is_not_equal_to_the_stable_release(self) -> None:
        payload = [release("1.5.5", [asset("1.5.5", "aarch64", "deb")])]
        for installed in ("1.5.5-rc1", "1.5.5+dfsg"):
            with self.subTest(installed=installed):
                result = select(payload, installed=installed)
                self.assertFalse(result["installed_matches"])
                self.assertTrue(result["downgrade_blocked"])
                self.assertFalse(result["update_needed"])

    def test_the_windows_build_number_is_the_same_release(self) -> None:
        payload = [release("1.5.5", [asset("1.5.5", "aarch64", "msi")])]
        before = select(payload, platform="windows", architecture="Arm64", installed="1.5.3+71")
        self.assertTrue(before["update_needed"])
        after = select(payload, platform="windows", architecture="Arm64", installed="1.5.5+72")
        self.assertTrue(after["installed_matches"])
        self.assertFalse(after["update_needed"])

    def test_a_missing_matching_asset_fails(self) -> None:
        payload = [release("1.5.5", [asset("1.5.5", "x86_64", "deb")])]
        with self.assertRaisesRegex(ValueError, "no stable RustDesk release"):
            select(payload)

    def test_drafts_and_prereleases_do_not_count_as_stable(self) -> None:
        payload = [
            release("1.5.5", [asset("1.5.5", "aarch64", "deb")], draft=True),
            release("1.5.6", [asset("1.5.6", "aarch64", "deb")], prerelease=True),
        ]
        with self.assertRaisesRegex(ValueError, "no stable RustDesk release"):
            select(payload)

    def test_a_missing_or_malformed_digest_fails_closed(self) -> None:
        for digest in (None, "not-a-sha256"):
            with self.subTest(digest=digest):
                item = asset("1.5.5", "aarch64", "deb")
                item["digest"] = digest
                with self.assertRaisesRegex(ValueError, "sha256 digest"):
                    select([release("1.5.5", [item])])

    def test_a_newer_bad_digest_does_not_fall_back_to_an_older_asset(self) -> None:
        good = asset("1.5.4", "aarch64", "deb")
        bad = asset("1.5.5", "aarch64", "deb", digest="bad")
        with self.assertRaisesRegex(ValueError, "sha256 digest"):
            select([release("1.5.4", [good]), release("1.5.5", [bad])])

    def test_an_unexpected_download_url_fails_closed(self) -> None:
        item = asset("1.5.5", "aarch64", "deb", url="https://example.invalid/rustdesk.deb")
        with self.assertRaisesRegex(ValueError, "unexpected download URL"):
            select([release("1.5.5", [item])])

    def test_an_unknown_architecture_fails(self) -> None:
        with self.assertRaisesRegex(ValueError, "unsupported linux architecture"):
            select([], architecture="mips")

    def test_the_cli_emits_the_selection_as_json(self) -> None:
        payload = [release("1.5.5", [asset("1.5.5", "aarch64", "deb")])]
        run = subprocess.run(
            [sys.executable, str(SCRIPT), "--platform", "linux", "--arch", "aarch64",
             "--installed-version", "1.5.4"],
            input=json.dumps(payload), text=True, capture_output=True, check=False,
        )
        self.assertEqual(0, run.returncode, run.stderr)
        self.assertEqual("rustdesk-1.5.5-aarch64.deb", json.loads(run.stdout)["asset"])


class AnsibleWiringTests(unittest.TestCase):
    LINUX = "linux/ansible/tasks/update-rustdesk-linux.yml"
    WINDOWS = "linux/ansible/tasks/update-rustdesk-windows.yml"
    FETCH = "linux/ansible/tasks/fetch-rustdesk-releases.yml"
    RESOLVE = "linux/ansible/tasks/resolve-rustdesk-pwsh.yml"
    REBOOT = "linux/ansible/tasks/reboot-windows-trusted.yml"
    REBOOT_POLL = "linux/ansible/tasks/reboot-windows-trusted-poll.yml"
    REBOOT_POLL_ONCE = "linux/ansible/tasks/reboot-windows-trusted-poll-once.yml"
    WINDOWS_PLAY = "linux/ansible/playbooks/update-windows.yml"

    def test_both_scheduled_update_lanes_include_the_rustdesk_tasks(self) -> None:
        linux = (ROOT / "linux/ansible/playbooks/update.yml").read_text()
        windows = (ROOT / "linux/ansible/playbooks/update-windows.yml").read_text()
        self.assertIn("../tasks/update-rustdesk-linux.yml", linux)
        self.assertIn("../tasks/update-rustdesk-windows.yml", windows)
        for relative in (self.LINUX, self.WINDOWS):
            text = (ROOT / relative).read_text()
            self.assertIn("fetch-rustdesk-releases.yml", text)
            self.assertIn('stdin: "{{ rustdesk_release_items | to_json }}"', text)

    def test_release_pages_recurse_only_after_a_full_page(self) -> None:
        fetch = task_named(self.FETCH, "Fetch the next RustDesk release page when the page was full")
        self.assertEqual("fetch-rustdesk-releases.yml", fetch["ansible.builtin.include_tasks"])
        self.assertEqual([
            "rustdesk_release_more | bool",
            "rustdesk_release_page_number <= (rustdesk_release_page_limit | default(100) | int)",
        ], fetch["when"])
        add = task_named(self.FETCH, "Add the RustDesk release page to the selection input")
        facts = add["ansible.builtin.set_fact"]
        self.assertEqual("{{ rustdesk_release_items + rustdesk_release_response.json }}", facts["rustdesk_release_items"])
        self.assertIn("rustdesk_release_response.json | length ==", facts["rustdesk_release_more"])

    def test_linux_update_and_post_install_gates_are_structural(self) -> None:
        install = task_named(self.LINUX, "Download and install RustDesk")
        self.assertEqual([
            "rustdesk_target.update_needed | bool",
            "(rustdesk_force | default(false) | bool) or not (rustdesk_session_open | bool)",
        ], install.get("when"))
        detect = task_named(self.LINUX, "Detect an active RustDesk session")
        self.assertIn("rustdesk_connections.stdout", detect["ansible.builtin.set_fact"]["rustdesk_session_open"])
        compare = task_named(self.LINUX, "Compare the installed RustDesk package with the selected release")
        command = compare["ansible.builtin.command"]
        self.assertIn("{{ rustdesk_version_after.stdout | trim }}", command["argv"])
        self.assertEqual("{{ rustdesk_release_items | to_json }}", command["stdin"])
        verify = task_named(self.LINUX, "Verify the RustDesk package version and service")
        assertions = verify["ansible.builtin.assert"]["that"]
        self.assertIn("rustdesk_after_selection_json.installed_matches | bool", assertions)
        self.assertNotIn("rustdesk_version_after.stdout | trim == rustdesk_target.version", assertions)

    def test_windows_installer_path_uses_backslashes_only(self) -> None:
        for name, module, key in (
            ("Download the verified RustDesk MSI", "ansible.windows.win_get_url", "dest"),
            ("Install the RustDesk MSI", "ansible.windows.win_package", "path"),
        ):
            path = task_named(self.WINDOWS, name)[module][key]
            self.assertEqual(r"{{ rustdesk_tmp.path }}\{{ rustdesk_target.asset }}", path)

    def test_windows_session_guard_rejects_unknown_state(self) -> None:
        guard = task_named(self.WINDOWS, "Do not drop an active or unverifiable RustDesk session")
        self.assertIn("rustdesk_session.stdout | trim != 'closed'", guard["when"])
        read = task_named(self.WINDOWS, "Read RustDesk processes before an upgrade")
        script = read["ansible.windows.win_shell"]["cmd"]
        self.assertIn("IsNullOrWhiteSpace", script)
        self.assertIn("elseif ($unknown.Count) { 'unknown' }", script)

    def test_windows_legacy_task_is_serialized_and_restored(self) -> None:
        names = [task["name"] for task in walk_tasks(yaml.safe_load((ROOT / self.WINDOWS).read_text()))]
        ordered = [
            "Read the legacy Chocolatey RustDesk schedule",
            "Refuse to race a running Chocolatey RustDesk update",
            "Disable the legacy Chocolatey RustDesk schedule",
            "Recheck the legacy Chocolatey task after disabling it",
            "Refuse a Chocolatey task that started during disable",
            "Prove the legacy Chocolatey task is disabled",
            "Back up RustDesk configuration before the MSI upgrade",
            "Refuse a running legacy task immediately before MSI installation",
            "Install the RustDesk MSI",
            "Mark the RustDesk Windows lane complete",
            "Restore the legacy Chocolatey schedule after a failed lane",
        ]
        positions = [names.index(name) for name in ordered]
        self.assertEqual(sorted(positions), positions)
        running = task_named(self.WINDOWS, "Refuse to race a running Chocolatey RustDesk update")
        self.assertEqual("rustdesk_legacy_task_before.stdout | trim == 'running'", running.get("when"))
        restore = task_named(self.WINDOWS, "Restore the legacy Chocolatey schedule after a failed lane")
        self.assertEqual([
            "rustdesk_legacy_task_changed | default(false) | bool",
            "not (rustdesk_update_complete | default(false) | bool)",
        ], restore["when"])
        disable = task_named(self.WINDOWS, "Disable the legacy Chocolatey RustDesk schedule")
        self.assertIn("elseif ($task.State -eq 'Running') { throw", disable["ansible.windows.win_shell"]["cmd"])
        prove = task_named(self.WINDOWS, "Prove the legacy Chocolatey task is disabled")
        self.assertIn("rustdesk_legacy_task_after.stdout | trim in ['disabled', 'absent']", prove["ansible.builtin.assert"]["that"])
        before_msi = task_named(self.WINDOWS, "Refuse a running legacy task immediately before MSI installation")
        self.assertIn("$task.State -ne 'Disabled'", before_msi["ansible.windows.win_shell"]["cmd"])

    def test_windows_task_probes_distinguish_absence_from_errors(self) -> None:
        names = [
            "Read the legacy Chocolatey RustDesk schedule",
            "Disable the legacy Chocolatey RustDesk schedule",
            "Recheck the legacy Chocolatey task after disabling it",
            "Refuse a running legacy task immediately before MSI installation",
            "Restore the legacy Chocolatey schedule after a failed lane",
        ]
        for name in names:
            with self.subTest(task=name):
                script = task_named(self.WINDOWS, name)["ansible.windows.win_shell"]["cmd"]
                self.assertIn("$tasks = @(Get-CimInstance @query)", script)
                self.assertIn("ErrorAction = 'Stop'", script)
                self.assertIn(
                    "Get-ScheduledTask -TaskName 'RustDesk Update (choco)' -ErrorAction Stop",
                    script,
                )
                self.assertNotIn("Get-ScheduledTask -TaskName 'RustDesk Update (choco)' -ErrorAction SilentlyContinue", script)
        installer = (ROOT / "windows/scripts/host/Install-RustDesk.ps1").read_text()
        self.assertIn("$legacyTasks = @(Get-CimInstance @legacyQuery)", installer)
        self.assertIn("ErrorAction = 'Stop'", installer)
        self.assertIn("Filter = \"TaskName='$script:UpdateTaskName'\"", installer)
        self.assertIn("Get-ScheduledTask -TaskName $script:UpdateTaskName -ErrorAction Stop", installer)
        self.assertNotIn("Get-ScheduledTask -TaskName $script:UpdateTaskName -ErrorAction SilentlyContinue", installer)

    def test_windows_backup_is_required_and_verified(self) -> None:
        backup = task_named(self.WINDOWS, "Back up RustDesk configuration before the MSI upgrade")
        script = backup["ansible.windows.win_shell"]["cmd"]
        self.assertIn("RustDesk service configuration is missing", script)
        self.assertIn("$serviceFiles.Count -eq 0", script)
        self.assertIn("$targetFiles.Count -ne $sourceFiles.Count", script)
        self.assertIn("Users\\*", script)
        verify = task_named(self.WINDOWS, "Verify the RustDesk backup")
        assertions = verify["ansible.builtin.assert"]["that"]
        self.assertIn("rustdesk_backup_facts.copied | length > 0", assertions)
        self.assertIn("'service' in rustdesk_backup_facts.copied", assertions)
        self.assertIn("rustdesk_backup_facts.service_files | int > 0", assertions)

    def test_pwsh_discovery_is_trusted_and_validates_ready(self) -> None:
        group = yaml.safe_load((ROOT / "linux/ansible/inventory/group_vars/all/rustdesk.yml").read_text())
        self.assertEqual(
            r"C:\Program Files\ANTfrastructure Maintenance v2\runtime\pwsh.exe", group["rustdesk_pwsh_trusted_runtime"],
        )
        self.assertEqual(
            r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe", group["rustdesk_pwsh_finder"],
        )
        self.assertNotIn("rustdesk_pwsh_executable", group)
        find = task_named(self.RESOLVE, "Find the machine-wide PowerShell 7")
        self.assertEqual("{{ rustdesk_pwsh_finder }}", find["ansible.windows.win_shell"]["executable"])
        self.assertIn("Get-AppxPackage -AllUsers -Name 'Microsoft.PowerShell' |", find["ansible.windows.win_shell"]["cmd"])
        trust = task_named(self.RESOLVE, "Refuse a PowerShell outside the trusted installations")
        self.assertIn("is search(rustdesk_pwsh_trusted_pattern)", trust["ansible.builtin.assert"]["that"][1])
        probe = task_named(self.RESOLVE, "Prove the chosen PowerShell is version 7 or newer")
        self.assertEqual("{{ rustdesk_pwsh_candidate }}", probe["ansible.windows.win_shell"]["executable"])
        self.assertIn("$PSVersionTable.PSVersion.Major -lt 7", probe["ansible.windows.win_shell"]["cmd"])
        self.assertIn("trim != 'ready'", probe["failed_when"])
        use = task_named(self.RESOLVE, "Use the proven PowerShell for the rest of the RustDesk lane")
        self.assertEqual({
            "rustdesk_pwsh_resolved": "{{ rustdesk_pwsh_candidate }}",
            "ansible_pwsh_interpreter": "{{ rustdesk_pwsh_candidate }}",
        }, use["ansible.builtin.set_fact"])
        windows_text = (ROOT / self.WINDOWS).read_text()
        self.assertNotIn("default('pwsh')", (ROOT / self.RESOLVE).read_text() + windows_text)
        for task in walk_tasks(yaml.safe_load(windows_text)):
            module = task.get("ansible.windows.win_shell")
            if isinstance(module, dict) and "executable" in module:
                self.assertEqual("{{ rustdesk_pwsh_resolved }}", module["executable"])

    def test_windows_bootstrap_precedes_native_probes(self) -> None:
        tasks = walk_tasks(yaml.safe_load((ROOT / self.WINDOWS).read_text()))
        names = [task["name"] for task in tasks]
        ordered = [
            "Resolve PowerShell 7 for the RustDesk Windows lane",
            "Look for the RustDesk service",
            "Read the RustDesk uninstall registry roots",
            "Read RustDesk uninstall display names",
            "Set the RustDesk installation preprobe",
            "Read the installed RustDesk MSI",
        ]
        positions = [names.index(name) for name in ordered]
        self.assertEqual(sorted(positions), positions)
        resolve = task_named(self.WINDOWS, "Resolve PowerShell 7 for the RustDesk Windows lane")
        self.assertEqual("rustdesk_update | default(true) | bool", resolve["when"])
        read = task_named(self.WINDOWS, "Read the installed RustDesk MSI")
        self.assertIn("rustdesk_maybe_installed | default(false) | bool", read["when"])
        for name in ordered[1:4]:
            task = task_named(self.WINDOWS, name)
            self.assertNotIn("failed_when", task)
            self.assertNotIn("ignore_errors", task)
        preprobe = task_named(self.WINDOWS, "Set the RustDesk installation preprobe")
        expression = preprobe["ansible.builtin.set_fact"]["rustdesk_maybe_installed"]
        self.assertIn("selectattr('exists', 'equalto', true)", expression)
        self.assertIn("select('search', '^RustDesk( |$)')", expression)
        roots = task_named(self.WINDOWS, "Read the RustDesk uninstall registry roots")
        names = task_named(self.WINDOWS, "Read RustDesk uninstall display names")
        self.assertIn("ansible.windows.win_reg_stat", roots)
        self.assertIn("ansible.windows.win_reg_stat", names)
        for path in roots["loop"]:
            self.assertTrue(path.startswith("HKLM:\\"), path)
        for task in (roots, names):
            self.assertIn("not (rustdesk_service_probe.exists | default(false) | bool)", task["when"])

    def test_windows_update_needs_no_pinned_powershell(self) -> None:
        host = yaml.safe_load((ROOT / "linux/ansible/inventory/host_vars/win-1/main.yml").read_text())
        self.assertNotIn("ansible_shell_executable", host)
        self.assertNotIn("ansible_pwsh_interpreter", host)
        play_text = (ROOT / self.WINDOWS_PLAY).read_text()
        for name in ("rustdesk_pwsh", "ansible_pwsh_interpreter", "reboot-windows-trusted"):
            self.assertNotIn(name, play_text)
        lane = task_named(self.WINDOWS_PLAY, "Update RustDesk from its GitHub MSI")
        self.assertEqual("../tasks/update-rustdesk-windows.yml", lane["ansible.builtin.include_tasks"])

    def test_an_msi_reboot_is_left_to_a_signed_in_user(self) -> None:
        owed = task_named(self.WINDOWS, "Leave the reboot to a signed-in user")
        self.assertIn("not (windows_restart_allowed | default(true) | bool)", owed["ansible.builtin.set_fact"]["rustdesk_restart_owed"])
        reboot = task_named(self.WINDOWS, "Reboot when the RustDesk MSI requests it")
        self.assertEqual(["rustdesk_restart_requested | bool", "not (rustdesk_restart_owed | bool)"], reboot["when"])
        verify = task_named(self.WINDOWS, "Verify the RustDesk MSI version and service")
        self.assertEqual("not (rustdesk_restart_owed | bool)", verify["when"])

    def test_ssh_gives_up_on_a_dead_connection_within_the_reboot_wait(self) -> None:
        options = dict(
            line.split(maxsplit=1)
            for line in (ROOT / "linux/ansible/ssh_config").read_text().splitlines()
            if line.strip().startswith("ServerAlive")
        )
        silence = int(options["ServerAliveInterval"]) * int(options["ServerAliveCountMax"])
        reboot = task_named("linux/ansible/playbooks/update.yml", "Reboot now and wait (remote hosts only)")
        self.assertGreaterEqual(silence, 120)
        self.assertLessEqual(silence * 2, reboot["ansible.builtin.reboot"]["reboot_timeout"])

    def test_disabled_windows_lane_touches_nothing(self) -> None:
        for task in yaml.safe_load((ROOT / self.WINDOWS).read_text()):
            if "ansible.builtin.set_fact" in task:
                continue
            conditions = task["when"] if isinstance(task["when"], list) else [task["when"]]
            self.assertIn("rustdesk_update | default(true) | bool", conditions, task["name"])

    def test_windows_reboot_commands_are_explicit(self) -> None:
        windows_text = (ROOT / self.WINDOWS).read_text()
        reboot_text = (ROOT / self.REBOOT).read_text()
        for text in (windows_text, reboot_text):
            self.assertNotIn("ansible.windows.win_copy", text)
            self.assertNotIn("ansible.windows.win_reboot", text)
            self.assertNotIn("PowerShell -NoProfile", text)
        schedule = task_named(self.REBOOT, "Schedule the trusted Windows reboot")
        module = schedule["ansible.windows.win_shell"]
        self.assertEqual("{{ rustdesk_pwsh_resolved }}", module["executable"])
        self.assertIn(r"C:\Windows\System32\shutdown.exe", module["cmd"])
        self.assertIn("/r /t 2", module["cmd"])
        poll = task_named(self.REBOOT_POLL_ONCE, "Read the boot time during the trusted Windows reboot poll")
        self.assertEqual(
            "{{ rustdesk_pwsh_resolved }}",
            poll["vars"]["ansible_pwsh_interpreter"],
        )
        self.assertNotIn("until", poll)
        self.assertNotIn("retries", poll)
        self.assertTrue(poll["ignore_unreachable"])
        self.assertFalse(poll["failed_when"])
        evaluate = task_named(self.REBOOT_POLL_ONCE, "Require connectivity and a changed trusted Windows boot time")
        expression = evaluate["ansible.builtin.set_fact"]["trusted_reboot_poll_ok"]
        self.assertIn("trusted_reboot_boot_after.rc | default(-1) | int == 0", expression)
        self.assertIn("not (trusted_reboot_boot_after.unreachable | default(false) | bool)", expression)
        self.assertIn("trusted_reboot_boot_after_value | length > 0", expression)
        self.assertIn("trusted_reboot_boot_after_value != trusted_reboot_boot_before_value", expression)
        batch = task_named(self.REBOOT_POLL, "Poll a bounded batch of trusted Windows boot times")
        self.assertEqual("reboot-windows-trusted-poll-once.yml", batch["ansible.builtin.include_tasks"])
        self.assertIn("range(0, trusted_reboot_poll_batch_size | int)", batch["loop"])
        derive = task_named(self.REBOOT, "Derive the trusted Windows reboot batch size")
        self.assertEqual(
            "{{ ((trusted_reboot_poll_limit | int + 15) / 16) | int }}",
            derive["ansible.builtin.set_fact"]["trusted_reboot_poll_batch_size"],
        )
        count = task_named(self.REBOOT, "Count the trusted Windows reboot poll batches")
        count_expression = count["ansible.builtin.set_fact"]["trusted_reboot_poll_batch_count"]
        self.assertEqual(
            "{{ ((trusted_reboot_poll_limit | int + trusted_reboot_poll_batch_size | int - 1) / (trusted_reboot_poll_batch_size | int)) | int }}",
            " ".join(str(count_expression).split()),
        )
        depth = task_named(self.REBOOT, "Prove the trusted Windows reboot include depth is bounded")
        self.assertIn("trusted_reboot_poll_batch_count | int <= 16", depth["ansible.builtin.assert"]["that"])
        continue_batch = task_named(self.REBOOT_POLL, "Continue with another trusted Windows reboot poll batch")
        self.assertIn(
            "trusted_reboot_poll_attempt | int < trusted_reboot_poll_limit | int",
            continue_batch["when"],
        )
        active = task_named(self.REBOOT_POLL_ONCE, "Determine whether this trusted Windows reboot poll iteration may run")
        self.assertIn(
            "trusted_reboot_poll_attempt | int < trusted_reboot_poll_limit | int",
            active["ansible.builtin.set_fact"]["trusted_reboot_poll_active"],
        )
        prove = task_named(self.REBOOT, "Prove the trusted Windows reboot changed the boot time")
        self.assertIn(
            "trusted_reboot_boot_after_value != trusted_reboot_boot_before_value",
            prove["ansible.builtin.assert"]["that"],
        )
        self.assertNotIn("ansible.windows.win_ping", reboot_text)

    def test_windows_detailed_probe_does_not_suppress_errors(self) -> None:
        read = task_named(self.WINDOWS, "Read the installed RustDesk MSI")
        script = read["ansible.windows.win_shell"]["cmd"]
        self.assertIn("Get-CimInstance Win32_Service -Filter \"Name='RustDesk'\" -ErrorAction Stop", script)
        self.assertIn("Get-ChildItem -LiteralPath $root -ErrorAction Stop", script)
        self.assertIn("Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop", script)
        self.assertIn("refusing a silent skip", script)
        self.assertNotIn("Get-Service -Name RustDesk -ErrorAction SilentlyContinue", script)
        self.assertNotIn(") -ErrorAction SilentlyContinue |", script)

    def test_service_start_verification_is_bounded(self) -> None:
        linux = task_named(self.LINUX, "Read the RustDesk service state after the upgrade")
        self.assertEqual(30, linux["retries"])
        self.assertEqual(2, linux["delay"])
        self.assertIn("active", linux["until"])
        windows = task_named(self.WINDOWS, "Read RustDesk after the MSI upgrade")
        script = windows["ansible.windows.win_shell"]["cmd"]
        self.assertIn("AddSeconds(60)", script)
        self.assertIn("Start-Sleep -Seconds 2", script)

    def test_manual_windows_session_guard_also_fails_closed(self) -> None:
        module = (ROOT / "windows/scripts/modules/WindowsRustDesk.Common.psm1").read_text()
        installer = (ROOT / "windows/scripts/host/Install-RustDesk.ps1").read_text()
        tests = (ROOT / "windows/scripts/tests/Host.RustDesk.Tests.ps1").read_text()
        self.assertIn("if ($unknown.Count) { throw", module)
        self.assertIn("$sourceFiles.Count -eq 0", module)
        self.assertIn("$targetFiles.Count -ne $sourceFiles.Count", module)
        self.assertIn("if (-not $Force -and (Test-RustDeskSessionOpen))", installer)
        self.assertIn("$legacyTask.State -eq 'Running'", installer)
        self.assertIn("$copied -notcontains 'service'", installer)
        self.assertIn("Join-Path $PSHOME 'pwsh.exe'", installer)
        self.assertNotIn("powershell.exe", installer)
        setup = (ROOT / "linux/ansible/scripts/setup-openssh-ansible.ps1").read_text()
        self.assertTrue(setup.startswith("#requires -Version 7.0"))
        self.assertIn("Join-Path $layout.Root 'runtime\\pwsh.exe'", setup)
        self.assertIn("Get-DelegatedMaintenanceLayout", setup)
        self.assertIn("Assert-DelegatedMaintenancePath $shell -Trusted", setup)
        self.assertIn("Assert-DelegatedMaintenanceRuntimeReady $layout.Root", setup)
        self.assertNotIn("powershell.exe", setup)
        self.assertNotIn("C:\\Program Files\\PowerShell", setup)
        self.assertNotIn("Join-Path $PSHOME", setup)
        self.assertIn("Assert-Throws { Test-RustDeskSessionOpen", tests)
        self.assertIn("does not count an empty directory as a backup", tests)

    def test_installers_have_checksum_and_post_install_gates(self) -> None:
        linux = (ROOT / self.LINUX).read_text()
        windows = (ROOT / self.WINDOWS).read_text()
        for text in (linux, windows):
            self.assertIn("rustdesk_target.sha256", text)
            self.assertIn("rustdesk_target.update_needed", text)
            self.assertIn("Verify the RustDesk", text)
        self.assertIn("ansible.builtin.apt", linux)
        self.assertIn("rustdesk_deb_download.stat.checksum == rustdesk_target.sha256", linux)
        self.assertIn("failed_when: rustdesk_processes.rc not in [0, 1]", linux)
        self.assertIn("regex_search('(^|\\s)--cm(\\s|-|$)') is not none", linux)
        self.assertIn("ansible_facts.architecture", linux)
        self.assertIn("ansible.windows.win_package", windows)


if __name__ == "__main__":
    unittest.main()
