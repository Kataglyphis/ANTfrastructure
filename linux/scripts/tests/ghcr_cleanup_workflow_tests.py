#!/usr/bin/env python3
"""The scheduled GHCR cleanup's cadence, packages and guards; the registry and the PAT stay outside this suite."""

import importlib
import sys
import unittest
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'linux/scripts'))
V = importlib.import_module('verify_workflow_conventions')


def all_steps() -> list[Any]:
    steps: list[Any] = []
    V._steps(V.load_yaml(ROOT / '.github/workflows/ghcr-cleanup.yml'), steps)
    return steps


def prune_steps() -> list[Any]:
    steps: list[Any] = []
    V._steps(V.load_yaml(ROOT / '.github/workflows/ghcr-cleanup.yml'), steps)
    return [V.value(step, 'env') for step in steps if 'ghcr-prune-package.sh' in str(V.value(step, 'run') or '')]


class PruneTests(unittest.TestCase):
    def test_both_packages_are_pruned_with_confirm_age_and_tag_guards(self) -> None:
        envs = prune_steps()
        packages = [V.value(env, 'GHCR_PKG') for env in envs]
        self.assertEqual(packages, [None, 'kataglyphis_beschleuniger-stages'])
        for env in envs:
            with self.subTest(package=V.value(env, 'GHCR_PKG')):
                self.assertEqual((V.value(env, 'GHCR_PRUNE_CONFIRM'), V.value(env, 'KEEP_DAYS')), ('1', '14'))
                self.assertEqual(V.value(env, 'GHCR_TOKEN'), '${{ secrets.GHCR_TOKEN }}')

    def test_only_the_stage_package_lowers_the_empty_inventory_guard(self) -> None:
        public, stages = prune_steps()
        self.assertIsNone(V.value(public, 'MIN_TAGS'))
        self.assertEqual(V.value(stages, 'MIN_TAGS'), '3')

    def test_it_runs_every_third_day(self) -> None:
        workflow = V.load_yaml(ROOT / '.github/workflows/ghcr-cleanup.yml')
        on = V.value(workflow, 'on') or V.value(workflow, True)
        self.assertEqual([V.value(entry, 'cron') for entry in V.value(on, 'schedule')], ['0 3 */3 * *'])


class CandidateTests(unittest.TestCase):
    def test_stale_candidate_tags_are_deleted_before_the_prune_with_confirm_and_the_pat(self) -> None:
        runs = [str(V.value(step, 'run') or '') for step in all_steps()]
        candidate = runs.index('bash linux/host-config/ghcr-prune-candidates.sh')
        self.assertLess(candidate, next(i for i, run in enumerate(runs) if 'ghcr-prune-package.sh' in run))
        script = (ROOT / 'linux/host-config/ghcr-prune-candidates.sh').read_text(encoding='utf-8')
        self.assertIn('--unreferenced-tags-file "${stale}"', script)
        self.assertIn('ghcr-delete-tags.sh" --from-file "${stale}"', script)
        env = V.value(all_steps()[candidate], 'env')
        self.assertEqual(V.value(env, 'GHCR_DELETE_TAGS_CONFIRM'), '1')
        self.assertEqual((V.value(env, 'GH_TOKEN'), V.value(env, 'GHCR_TOKEN')), ('${{ secrets.GHCR_TOKEN }}',) * 2)


if __name__ == '__main__':
    unittest.main()
