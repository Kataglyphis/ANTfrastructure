"""Runs the self-test gate steps under mocked Get-Volume and docker; real ReFS, diskpart and daemons need a Windows run."""

from __future__ import annotations

import re
import shutil
import subprocess
import tempfile
import unittest
from collections.abc import Callable
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[3]
WORKFLOW = ROOT / '.github/workflows/actions-selftest.yml'
DAEMON = 'The daemon reports the data-root it was moved to'
PROBE = 'The probe resolved a data-root and a free-space figure'
PROLOGUE = 'The prologue reports the tree and the drive it used'
REFS_RULE = (
    r"if ($dFs -eq 'ReFS') { $ok = ($root -like '?:\docker') -and "
    r"($root.Substring(0,1) -in 'R','S','T','U','V','W','X','Y') } "
    r"else { $ok = $root -eq 'D:\docker' }"
)
LIVE_CHECK = 'if ($live -ine $root)'
NTFS_D = {'dfs': 'NTFS', 'rfs': 'NTFS', 'root': 'D:\\docker', 'free': '200.0', 'live': 'D:\\docker',
          'fmt': 'empty', 'aroot': 'D:\\docker', 'afree': '200.0'}
REFS_D = {'dfs': 'ReFS', 'rfs': 'NTFS', 'root': 'R:\\docker', 'free': '206.8', 'live': 'R:\\docker',
          'fmt': 'empty', 'aroot': 'R:\\docker', 'afree': '206.8'}


def _daemon(sc: dict[str, str]) -> dict:
    return {'steps.datar.outputs.data-root': sc['root'], 'steps.datar.outputs.free-gb': sc['free']}


def _probe(sc: dict[str, str]) -> dict:
    return {'steps.assertdisk.outputs.data-root': sc['aroot'], 'steps.assertdisk.outputs.free-gb': sc['afree'],
            'steps.datar.outputs.data-root': sc['root']}


def _prologue(sc: dict[str, str]) -> dict:
    return {'steps.prep.outputs.data-root': sc['root'], 'steps.prep.outputs.workspace': 'D:\\ws',
            'steps.prep.outputs.image': 'ghcr.io/example/image:tag'}


def _prelude(sc: dict[str, str], gh_output: Path) -> str:
    vols = {'C': 'NTFS', 'D': sc['dfs'], 'R': sc.get('rfs', 'NTFS')}
    vols.update({letter: 'NTFS' for letter in 'STUVWXY'})
    table = '; '.join(f"{k}='{v}'" for k, v in sorted(vols.items()))
    works = '$true' if sc.get('fmt') == 'works' else '$false'
    return (
        f'$script:Volumes = @{{ {table} }}\n'
        f"$script:LiveRoot = '{sc['live']}'\n"
        f'$script:FmtWorks = {works}\n'
        f"$env:GITHUB_OUTPUT = '{gh_output}'\n"
        'function Get-Volume { param([string]$DriveLetter) '
        '[pscustomobject]@{ DriveLetter = $DriveLetter; FileSystemType = $script:Volumes[$DriveLetter] } }\n'
        'function docker {\n'
        '  $global:LASTEXITCODE = 0\n'
        "  if ($args -contains '--format') { if ($script:FmtWorks) { return $script:LiveRoot }; return '' }\n"
        "  if ($args.Count -ge 1 -and $args[0] -eq 'info') { "
        "return @('Client: Docker Engine', (' Docker Root Dir: ' + $script:LiveRoot)) }\n"
        "  return ''\n"
        '}\n'
        'function Test-Path { param($LiteralPath, $Path) return $true }\n'
    )


def _fill(script: str, values: dict[str, str]) -> str:
    def swap(match: re.Match[str]) -> str:
        expr = match.group(1).strip()
        if expr not in values:
            raise AssertionError('no value for ' + expr)
        return values[expr]

    filled = re.sub(r'\$\{\{\s*(.+?)\s*\}\}', swap, script)
    assert '${{' not in filled, 'an expression was left unfilled'
    return filled


def _verdict(script: str, values: dict[str, str], sc: dict[str, str], tmp: Path) -> tuple[bool, str]:
    path = tmp / 'step.ps1'
    path.write_text(_prelude(sc, tmp / 'gh-output.txt') + _fill(script, values), encoding='utf-8')
    done = subprocess.run(['pwsh', '-NoProfile', '-NonInteractive', '-File', str(path)],
                          capture_output=True, text=True, timeout=300, check=False)
    return done.returncode == 0, done.stdout + done.stderr


class SelfTestGates(unittest.TestCase):
    @classmethod
    def setUpClass(cls: type[SelfTestGates]) -> None:
        if shutil.which('pwsh') is None:
            raise AssertionError('pwsh is required: the self-test gates are PowerShell')
        cls.jobs = yaml.safe_load(WORKFLOW.read_text(encoding='utf-8'))['jobs']

    def _step(self, job: str, name: str) -> str:
        hits = [s['run'] for s in self.jobs[job]['steps'] if s.get('name') == name]
        self.assertEqual(len(hits), 1, f'{job}: step {name!r} must exist exactly once')
        return hits[0]

    def _wrong_verdicts(
        self,
        script: str,
        values_for: Callable[[dict[str, str]], dict[str, str]],
        cases: list[tuple[str, dict[str, str], bool]],
    ) -> list[str]:
        wrong = []
        for label, sc, want_pass in cases:
            with tempfile.TemporaryDirectory() as tmp:
                ok, out = _verdict(script, values_for(sc), sc, Path(tmp))
            if ok != want_pass:
                wrong.append(f'{label}: expected {"pass" if want_pass else "fail"}\n{out[-400:]}')
        return wrong

    def test_daemon_gate_follows_the_volume(self) -> None:
        cases = [
            ('NTFS D:, root on D:', NTFS_D, True),
            ('NTFS D:, format query works', {**NTFS_D, 'fmt': 'works'}, True),
            ('ReFS D:, staged NTFS R:', REFS_D, True),
            ('ReFS D:, staged, format query works', {**REFS_D, 'fmt': 'works'}, True),
            ('ReFS D:, root left on D:', {**REFS_D, 'root': 'D:\\docker', 'live': 'D:\\docker'}, False),
            ('NTFS D:, diverted to R:', {**NTFS_D, 'root': 'R:\\docker', 'live': 'R:\\docker'}, False),
            ('ReFS D:, staged volume is ReFS', {**REFS_D, 'rfs': 'ReFS'}, False),
            ('ReFS D:, root on the system drive', {**REFS_D, 'root': 'C:\\docker', 'live': 'C:\\docker'}, False),
            ('daemon reports another root', {**REFS_D, 'live': 'D:\\docker'}, False),
            ('free-gb is zero', {**NTFS_D, 'free': '0'}, False),
            ('free-gb is not a number', {**NTFS_D, 'free': 'n/a'}, False),
        ]
        self.assertEqual(self._wrong_verdicts(self._step('windows-docker-host', DAEMON), _daemon, cases), [])

    def test_probe_gate_agrees_with_the_move(self) -> None:
        cases = [
            ('probe agrees with the move', REFS_D, True),
            ('probe fell back to D:', {**REFS_D, 'aroot': 'D:\\docker'}, False),
            ('probe resolved nothing', {**REFS_D, 'aroot': ''}, False),
        ]
        self.assertEqual(self._wrong_verdicts(self._step('windows-docker-host', PROBE), _probe, cases), [])

    def test_prologue_gate_follows_the_volume(self) -> None:
        cases = [
            ('NTFS D:, root on D:', NTFS_D, True),
            ('ReFS D:, staged NTFS R:', REFS_D, True),
            ('ReFS D:, root left on D:', {**REFS_D, 'root': 'D:\\docker'}, False),
            ('ReFS D:, root on the system drive', {**REFS_D, 'root': 'C:\\docker'}, False),
            ('NTFS D:, diverted to R:', {**NTFS_D, 'root': 'R:\\docker'}, False),
        ]
        self.assertEqual(self._wrong_verdicts(self._step('windows-container', PROLOGUE), _prologue, cases), [])

    def test_mutants_are_caught(self) -> None:
        daemon = self._step('windows-docker-host', DAEMON)
        self.assertIn(REFS_RULE, daemon, 'mutation anchor moved: update REFS_RULE')
        self.assertIn(LIVE_CHECK, daemon, 'mutation anchor moved: update LIVE_CHECK')
        fixed_only = daemon.replace(REFS_RULE, r"$ok = $root -eq 'D:\docker'")
        format_live = daemon.replace(LIVE_CHECK, "$live = (docker info --format '{{.DockerRootDir}}').Trim(); "
                                     + LIVE_CHECK)
        self.assertEqual(self._caught(fixed_only, REFS_D, _daemon(REFS_D)), [],
                         'a D:-only expectation must fail on a staged NTFS root')
        self.assertEqual(self._caught(format_live, NTFS_D, _daemon(NTFS_D)), [],
                         'a live read through --format must fail where that query is empty')

    def _caught(self, script: str, sc: dict[str, str], values: dict[str, str]) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            ok, _ = _verdict(script, values, sc, Path(tmp))
        return [] if not ok else ['mutant passed']


if __name__ == '__main__':
    unittest.main()
