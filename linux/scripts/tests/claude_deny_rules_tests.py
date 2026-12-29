#!/usr/bin/env python3
"""The tracked rm deny rules against a model of Claude Code's Bash matching; Claude Code itself is not run."""

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SETTINGS = ROOT / '.claude/settings.json'
VERBS = ('rm -rf', 'rm -fr')
HOMES = ('~', '$HOME', '${HOME}', '/home/someuser')
CRITICAL = ('.ssh', '.config', '.claude', '.local/share/buildkit', '.local/share/containerd')
SYSTEM = ('/etc', '/usr', '/var', '/boot', '/opt')
ROOTS = ('/', '~', '~/', '$HOME', '$HOME/', '${HOME}', '${HOME}/')
OWNER_ALLOWED = (
    '~/.cache/kata-buildcache/x', '$HOME/.cache/kata-buildcache/x', '/home/someuser/.cache/kata-buildcache/x',
    '~/work/x', '/home/someuser/work/x', 'logs/quarantine-1', '/home/someuser/.cache/kataglyphis/hub-x',
    '~/.cache/kataglyphis/hub-x', '$HOME/.cache/kataglyphis/hub-x', '/tmp/scratch',
    '~/GitHub/repo/target', '$HOME/GitHub/repo/target',
    '${HOME}/GitHub/repo/target', '/home/someuser/GitHub/repo/target',
)
OTHER_DENIES = [
    'Bash(winget uninstall*)', 'Bash(choco uninstall*)', 'Bash(scoop uninstall*)',
    'PowerShell(winget uninstall*)', 'PowerShell(choco uninstall*)', 'PowerShell(scoop uninstall*)',
    'PowerShell(Uninstall-Package*)', 'PowerShell(Remove-AppxPackage*)', 'PowerShell(systemreset*)',
    'PowerShell(Remove-Item C:\\*)', 'PowerShell(Remove-Item D:\\*)', 'PowerShell(Remove-Item $env:USERPROFILE*)',
    'PowerShell(Remove-Item $env:LOCALAPPDATA*)', 'PowerShell(Remove-Item $env:APPDATA*)',
    'PowerShell(Remove-Item $HOME*)', 'PowerShell(Remove-Item ~*)',
]


def deny_rules() -> list[str]:
    return json.loads(SETTINGS.read_text(encoding='utf-8'))['permissions']['deny']


def bash_patterns() -> list[str]:
    return [r[len('Bash('):-1] for r in deny_rules() if r.startswith('Bash(rm ')]


def matches(pattern: str, command: str) -> bool:
    """A `*` matches any text, slashes and spaces included; the rest is literal and spans the whole command."""
    return re.fullmatch('.*'.join(re.escape(part) for part in pattern.split('*')), command, re.DOTALL) is not None


def denied(command: str) -> bool:
    return any(matches(p, command) for p in bash_patterns())


class DenyRuleTests(unittest.TestCase):
    def test_model_matches_documented_wildcards(self) -> None:
        self.assertTrue(matches('rm -rf /etc*', 'rm -rf /etc/x'))
        self.assertTrue(matches('rm -rf /home/*/.ssh*', 'rm -rf /home/u/.ssh/id'))
        self.assertFalse(matches('rm -rf /etc*', 'sudo rm -rf /etc'))
        self.assertFalse(matches('rm -rf ~', 'rm -rf ~/x'))

    def test_root_and_home_themselves_are_denied(self) -> None:
        for verb in VERBS:
            for target in ROOTS:
                self.assertTrue(denied(f'{verb} {target}'), f'{verb} {target}')

    def test_the_checkout_folder_itself_is_denied(self) -> None:
        for verb in VERBS:
            for home in HOMES:
                for tail in ('', '/'):
                    cmd = f'{verb} {home}/GitHub{tail}'
                    self.assertTrue(denied(cmd), cmd)

    def test_critical_trees_and_their_contents_are_denied(self) -> None:
        for verb in VERBS:
            for home in HOMES:
                for sub in CRITICAL:
                    for tail in ('', '/', '/x/y'):
                        cmd = f'{verb} {home}/{sub}{tail}'
                        self.assertTrue(denied(cmd), cmd)
            for path in SYSTEM:
                for tail in ('', '/', '/lib/x'):
                    self.assertTrue(denied(f'{verb} {path}{tail}'), f'{verb} {path}{tail}')

    def test_owner_approved_build_artifacts_are_not_denied(self) -> None:
        for verb in VERBS:
            for target in OWNER_ALLOWED:
                self.assertFalse(denied(f'{verb} {target}'), f'{verb} {target}')

    def test_no_rule_names_a_machine_user(self) -> None:
        for rule in deny_rules():
            self.assertNotRegex(rule, r'/home/[^*]', rule)

    def test_the_other_denies_are_unchanged(self) -> None:
        self.assertEqual([r for r in deny_rules() if not r.startswith('Bash(rm ')], OTHER_DENIES)


if __name__ == '__main__':
    unittest.main()
