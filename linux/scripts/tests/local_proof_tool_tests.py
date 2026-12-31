#!/usr/bin/env python3
"""Check preserved tool closures and refusal behavior with doubles; no real cleanup or image acceptance."""

import ast
import copy
import hashlib
import json
import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TOOLS = ROOT / 'linux/scripts/local-proof'
HOST = ROOT / 'linux/host-config'


class ToolTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix='ant-local-proof-')
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name)
        self.env = dict(os.environ, HOME=str(self.work), LC_ALL='C', PYTHONDONTWRITEBYTECODE='1')

    def run_tool(self, path: Path, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run([sys.executable, str(path), *args], env=self.env, capture_output=True, text=True, timeout=30, check=False)

    def fake_tool(self, path: Path) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.symlink_to(Path(__file__).with_name('operational_systemd_fixture.py'))

    def media_control_fixture(self) -> tuple[Path, Path, Path]:
        root = self.work / 'media-root'
        script = root / 'linux/scripts/local-proof/run-media-lane-controls.sh'
        script.parent.mkdir(parents=True)
        script.write_bytes((TOOLS / script.name).read_bytes())
        core = root / 'linux/scripts/01-core'
        core.mkdir()
        core.joinpath('python-probe.sh').write_text(
            'ci_image_python_require() { printf "bootstrap\\n" >> "$OPERATIONAL_BOOTSTRAP"; '
            'PREFLIGHT_PYTHON="$OPERATIONAL_MEDIA_TOOLS/python"; }\n')
        binary = self.work / 'media-bin'
        for name in ['git', 'bash']:
            self.fake_tool(binary / name)
        trace = self.work / 'media-trace.jsonl'
        self.env.update(PATH=str(binary) + os.pathsep + os.environ['PATH'], OPERATIONAL_SOURCE_TRACE=str(trace),
                        OPERATIONAL_BOOTSTRAP=str(self.work / 'bootstrap.log'), OPERATIONAL_MEDIA_TOOLS=str(binary))
        manifest = self.work / 'selected.json'
        manifest.write_text('[{"id":"synthetic-control"}]\n')
        return script, manifest, trace

    def run_media_control(self, script: Path, proof: Path, manifest: Path) -> subprocess.CompletedProcess:
        return subprocess.run(['/bin/bash', str(script), str(proof), str(manifest)], env=self.env,
                              capture_output=True, text=True, timeout=30, check=False)

    def test_media_controls_refuse_before_bootstrap_and_preserve_existing_patch(self) -> None:
        script, manifest, _ = self.media_control_fixture()
        for case in ['missing-directory', 'missing-manifest', 'existing-patch']:
            with self.subTest(case=case):
                (self.work / 'bootstrap.log').unlink(missing_ok=True)
                proof = self.work / case
                if case != 'missing-directory':
                    proof.mkdir()
                if case == 'existing-patch':
                    (proof / 'as-tested-source.patch').write_text('preserved source patch')
                result = self.run_media_control(script, proof, manifest if case != 'missing-manifest' else self.work / 'absent')
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertFalse((self.work / 'bootstrap.log').exists())
                if case == 'existing-patch':
                    self.assertEqual((proof / 'as-tested-source.patch').read_text(), 'preserved source patch')

    def test_media_controls_keep_manifest_and_propagate_failed_source_phase(self) -> None:
        script, manifest, trace = self.media_control_fixture()
        for case in ['passed', 'existing-manifest', 'failed-phase']:
            with self.subTest(case=case):
                proof = self.work / case
                proof.mkdir()
                trace.write_text('')
                self.env['OPERATIONAL_FAIL_SCRIPT'] = 'source-check.sh' if case == 'failed-phase' else ''
                if case == 'existing-manifest':
                    (proof / 'selected-mutations.json').write_text('preserved manifest')
                result = self.run_media_control(script, proof, manifest)
                self.assertEqual(result.returncode, {'passed':0, 'existing-manifest':1, 'failed-phase':47}[case], result.stderr)
                suite_calls = {Path(row['args'][0]).name for row in map(json.loads, trace.read_text().splitlines())
                               if row['program'] == 'bash'}
                self.assertTrue({'test-proof-workflows.sh', 'test-relocate-quality-venv.sh'} <= suite_calls)
                calls = [row for row in map(json.loads, trace.read_text().splitlines())
                         if row['program'] == 'bash' and Path(row['args'][0]).name == 'source-check.sh']
                self.assertEqual(len(calls), 0 if case == 'existing-manifest' else 1)
                if case == 'existing-manifest':
                    self.assertEqual((proof / 'selected-mutations.json').read_text(), 'preserved manifest')
                else:
                    self.assertEqual((proof / 'selected-mutations.json').read_bytes(), manifest.read_bytes())
                self.assertEqual('structural gates passed' in result.stdout, case == 'passed')

    def test_media_controls_refuse_source_patch_index_and_worktree_drift(self) -> None:
        script, manifest, trace = self.media_control_fixture()
        for mode in ['patch', 'index', 'dirty', 'git-failure']:
            with self.subTest(mode=mode):
                proof = self.work / mode
                proof.mkdir()
                trace.write_text('')
                self.env['OPERATIONAL_SOURCE_MODE'] = mode
                result = self.run_media_control(script, proof, manifest)
                self.assertEqual(result.returncode, 47 if mode == 'git-failure' else 1, result.stderr)
                self.assertNotIn('structural gates passed', result.stdout)
                calls = [json.loads(line) for line in trace.read_text().splitlines()]
                self.assertTrue(any(row['program'] == 'bash' and Path(row['args'][0]).name == 'source-check.sh' for row in calls))

    def test_inventory_retains_every_canonical_file_and_machine_portability(self) -> None:
        inventory = json.loads((TOOLS / 'inventory.json').read_text())
        self.assertEqual(len({row['name'] for row in inventory['scripts']}), len(inventory['scripts']))
        selected = [row for row in inventory['scripts'] if row['classification'] == 'versioned']
        self.assertGreater(len(selected), 40)
        for row in selected:
            with self.subTest(tool=row['name']):
                path = ROOT / row['canonical']
                self.assertTrue(path.is_file())
                self.assertNotIn('/home/bigjuicyjones', path.read_text())
                self.assertNotIn('/logs/', str(path.relative_to(ROOT)))
                if path.suffix == '.py':
                    ast.parse(path.read_text())

    def test_cross_probe_receipt_refusals(self) -> None:
        result = self.run_tool(TOOLS / 'test-probe-cross-clang-image.py', '--source', str(ROOT))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)['refusal_controls'], 28)

    def test_sdk_parent_receipt_refusals(self) -> None:
        for extra in [(), ('--current-profile',)]:
            with self.subTest(profile=extra):
                result = self.run_tool(TOOLS / 'test-native-oci-cross-qualification.py', *extra)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(json.loads(result.stdout)['refusal_controls'], 9)

    def test_current_compiler_profile_requires_explicit_complete_scope(self) -> None:
        subject = runpy.run_path(str(TOOLS / 'proof_subject.py'))['image_subject']
        base = {'local_image':'ant-local/webgpu-fixture:cross-compiler-amd64', 'unit':'fixture.service'}
        self.assertFalse(subject(base)['cross_required'])
        self.assertTrue(subject(dict(base, launcher_contract=2))['cross_required'])
        current = dict(base, source_proofs={})
        for profile in ['', 'native-only', 'compiler-cross-cpu-unknown']:
            for candidate in [base, current]:
                with self.subTest(profile=profile, current=candidate is current), self.assertRaisesRegex(AssertionError, 'profile'):
                    subject(dict(candidate, image_qualification_profile=profile))
        with self.assertRaisesRegex(AssertionError, 'complete compiler CPU profile'):
            subject(dict(current, image_qualification_profile=None))
        with self.assertRaisesRegex(AssertionError, 'complete compiler CPU profile'):
            subject(current)
        self.assertTrue(subject(dict(current, image_qualification_profile='compiler-cross-cpu'))['cross_required'])

    def test_sdk_image_profile_refusals(self) -> None:
        result = self.run_tool(TOOLS / 'test-sdk-image-profile.py', '--source', str(ROOT))
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(result.stdout)
        self.assertEqual(receipt['refusal_controls'], 85)
        self.assertEqual(receipt['foreign_refusals'], 14)
        self.assertEqual(receipt['positive_controls'], 6)
        self.assertFalse(receipt['actual_image_acceptance'])

    def sdk_transport_fixture(self) -> dict:
        self.fake_systemd()
        data = runpy.run_path(str(TOOLS / 'sdk_profile_fixture.py'))['producer_fixture']()
        data['plan'].update(source=str(ROOT), expected_pins={'GCC_VERSION':'16.2.0','LLVM_RELEASE':'23.1.5'})
        data['invocation'].update(source=str(ROOT), output=str(self.work))
        data['invocation']['command'][-9] = str(ROOT / 'linux/scripts/build-cross-stage.sh')
        data['invocation']['command'][-1] = str(self.work / 'logs')
        for name in ['parent','full','plan']:
            (self.work / (name + '.json')).write_text(json.dumps(data[name]))
        data['invocation'].update(parent_OCI_proof=str(self.work / 'parent.json'), SDK_source_full_preflight_proof=str(self.work / 'full.json'))
        (self.work / 'sdk-invocation.json').write_text(json.dumps(data['invocation']))
        original = self.work / 'original'
        original.mkdir()
        original.joinpath('invocation.json').write_text(json.dumps({'input_sha256':{'plain-load.py':hashlib.sha256((TOOLS / 'probe-soname-load.py').read_bytes()).hexdigest()}}))
        for name in ['git','nerdctl']:
            binary = self.work / ('bin/git' if name == 'git' else '.local/bin/nerdctl')
            self.fake_tool(binary)
        self.env.update(OPERATIONAL_GIT_REVISION='synthetic-fixture', OPERATIONAL_IMAGE_FIXTURE=str(self.work / 'image.json'),
                        OPERATIONAL_UNIT_FIXTURE=str(self.work / 'units.json'))
        return data

    def test_sdk_image_profile_launch_transport(self) -> None:
        data = self.sdk_transport_fixture()
        terminal = {'LoadState':'loaded','ActiveState':'active','SubState':'exited','MainPID':'0','ExecMainStatus':'0','Result':'success'}
        for kind in ['compiler','sdk','current','sdk-arm64','sdk-riscv64']:
            sdk = kind.startswith('sdk')
            arch = kind.removeprefix('sdk-') if kind.startswith('sdk-') else 'amd64'
            with self.subTest(kind=kind):
                profile = copy.deepcopy(data['plan'])
                if kind == 'current':
                    profile.pop('launcher_contract')
                    profile.update(source_proofs={}, image_qualification_profile='compiler-cross-cpu')
                (self.work / 'plan.json').write_text(json.dumps(profile))
                stage = copy.deepcopy(data['invocation'])
                stage.update(target_arch=arch, unit=f'webgpu-normal-sdk-{arch}-99999999-1.service',
                             image='ant-local/webgpu-fixture:cross-sdk-' + arch)
                stage['command'][-5] = arch
                (self.work / 'sdk-invocation.json').write_text(json.dumps(stage))
                unit = 'webgpu-' + ('sdk' if sdk else 'compiler') + '-image-qualification-' + kind + '.service'
                units = {data['plan']['unit']:terminal, stage['unit']:terminal, unit:{'LoadState':'not-found'}}
                (self.work / 'units.json').write_text(json.dumps(units))
                image = stage['image'] if sdk else data['plan']['local_image']
                facts = {'RepoDigests':[image.rsplit(':',1)[0] + '@sha256:' + 'a' * 64], 'Architecture':'amd64',
                         'Os':'linux','Id':'sha256:' + 'b' * 64, 'Config':{'Env':[f'TARGET_ARCH={arch}',f'TARGETARCH={arch}',
                                                                                  'BUILD_MODE=cross','BUILDPLATFORM=linux/amd64']}}
                (self.work / 'image.json').write_text(json.dumps([facts]))
                self.env['OPERATIONAL_EXPECTED_IMAGE'] = image
                output = self.work / kind
                arguments = ['launch','--plan',str(self.work / 'plan.json'),'--output',str(output),'--unit',unit,
                             '--original-qualification',str(self.work / 'original'),'--plain-load-probe',str(TOOLS / 'probe-soname-load.py')]
                if sdk:
                    arguments += ['--sdk-invocation',str(self.work / 'sdk-invocation.json')]
                result = self.run_tool(TOOLS / 'compiler-image-qualification.py',*arguments)
                self.assertEqual(result.returncode,0,result.stderr)
                record = json.loads((output / 'invocation.json').read_text())
                self.assertEqual(record['image'],image)
                self.assertEqual(record['subject']['native_prefix'],'/opt/llvm-target' if sdk and arch == 'amd64' else '/opt/llvm-target-amd64')
                if sdk:
                    for field, name in [('sdk_invocation_sha256','sdk-invocation.json'), ('compiler_parent_sha256','parent.json'), ('source_proof_sha256','full.json')]:
                        self.assertEqual(record['subject'][field],hashlib.sha256((self.work / name).read_bytes()).hexdigest())
                self.assertEqual(record['sdk_native_checks_required'],sdk)
                self.assertEqual(record['cross_wrapper_checks_required'],not sdk)
                self.assertIn('/qualify-with-cross.sh',record['command'])
                self.assertEqual(record['command'][-1], 'sdk-' + arch if sdk else '/opt/llvm-target-amd64')
                self.assertEqual(record['command'].count('--env'),1)
                if arch != 'amd64':
                    facts['Config']['Env'][0] = 'TARGET_ARCH=amd64'
                    (self.work / 'image.json').write_text(json.dumps([facts]))
                    altered = [str(self.work / (kind+'-wrong-image')) if arg == str(output) else arg for arg in arguments]
                    rejected = self.run_tool(TOOLS / 'compiler-image-qualification.py',*altered)
                    self.assertNotEqual(rejected.returncode,0)
                    self.assertIn('Foreign SDK image environment differs',rejected.stderr)
                    self.assertFalse((self.work / (kind+'-wrong-image')).exists())

    def fake_systemd(self) -> None:
        binary = self.work / 'bin'
        binary.mkdir()
        for name in ['systemctl', 'systemd-run']:
            path = binary / name
            self.fake_tool(path)
        self.env['PATH'] = str(binary) + os.pathsep + os.environ['PATH']

    def test_direct_failure_audit_preserves_only_observed_assertion_failures(self) -> None:
        self.fake_systemd()
        self.fake_tool(self.work / '.local/bin/nerdctl')
        unit = 'source-failed-fixture.service'
        terminal = {'Id':unit, 'LoadState':'loaded', 'ActiveState':'failed', 'SubState':'failed',
                    'MainPID':'0', 'ExecMainStatus':'23', 'Result':'exit-code', 'ExecMainExitTimestampMonotonic':'1'}
        (self.work / 'units.json').write_text(json.dumps({unit:terminal}))
        (self.work / 'containers.jsonl').write_text('')
        self.env.update(OPERATIONAL_UNIT_FIXTURE=str(self.work / 'units.json'),
                        OPERATIONAL_PS_FIXTURE=str(self.work / 'containers.jsonl'))
        for name, marker, preflight in [('missing',False,False), ('late',True,True), ('direct',True,False)]:
            with self.subTest(case=name):
                out = self.work / name
                out.mkdir()
                (out / 'invocation.json').write_text(json.dumps({'unit':unit, 'source':str(ROOT),
                    'owner_label':'org.kataglyphis.migraphx-source', 'run_id':'fixture-run'}))
                (out / 'cleanup.json').write_text(json.dumps({'exit_status':0, 'run_id':'fixture-run'}))
                (out / 'container.cid').write_text('a' * 64)
                (out / 'selected-mutations.json').write_text('[{"id":"not-started"}]')
                (out / 'python-type-tests.log').write_text('1/2 assertion(s) FAILED\n' if marker else 'passed\n')
                if preflight:
                    (out / 'preflight.log').write_text('a later phase ran\n')
                result = self.run_tool(TOOLS / 'audit-failed-source-check.py', '--directory', str(out))
                if name != 'direct':
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn('Direct failure cannot' if preflight else 'Missing direct suite', result.stderr)
                    self.assertFalse((out / 'failure-proof.json').exists())
                    continue
                self.assertEqual(result.returncode, 0, result.stderr)
                proof = json.loads((out / 'failure-proof-stopped.json').read_text())
                self.assertEqual(proof['raw_status'], 23)
                self.assertEqual(proof['actual_mutations_passed'], 0)
                self.assertEqual(proof['direct_failed_logs'], ['python-type-tests.log'])
                self.assertFalse(proof['source_accepted'])
                self.assertFalse(proof['mutation_execution_started'])
                self.assertFalse((out / 'mutations.log').exists())

    def test_cleanup_requires_existing_owner_authorization_before_launch(self) -> None:
        self.fake_systemd()
        policy = self.work / 'policy.md'
        policy.write_text('Unrelated operational notes.\n')
        result = self.run_tool(HOST / 'autonomous-safe-prune.py', 'launch', '--directory', str(self.work / 'output'),
                               '--unit', 'webgpu-safe-prune-fixture.service', '--authorization', str(policy))
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('AssertionError', result.stderr)
        self.assertFalse((self.work / 'output').exists())

    def test_cleanup_refuses_mid_build_budget_below_100(self) -> None:
        policy = self.work / 'policy.md'
        policy.write_text('agents may run the existing `linux/host-config/prune-safe.sh` autonomously')
        result = self.run_tool(HOST / 'autonomous-safe-prune.py', 'launch', '--directory', str(self.work / 'output'),
                               '--unit', 'webgpu-safe-prune-fixture.service', '--authorization', str(policy), '--keep-gb', '99')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('AssertionError', result.stderr)
        self.assertFalse((self.work / 'output').exists())

    def cleanup_fixture(self) -> dict:
        snapshot = {'cachemount_ids': ['cache-a', 'cache-b'], 'image_records': [dict(zip(
            ['Repository', 'Tag', 'Digest', 'ID', 'Platform'], ['local/tool', 'keep', 'sha256:a', 'sha256:a', 'linux/amd64']))],
                    'running_containers': [], 'buildkit_record_types': {'regular': {'in_use': 0}},
                    'disk_free_bytes': 200 * 1024**3}
        for name in ['before', 'after']:
            (self.work / name).mkdir()
            (self.work / name / 'snapshot.json').write_text(json.dumps(snapshot))
        (self.work / 'prune.exit-status').write_text('0\n')
        (self.work / 'prune.log').write_text('fixture only\n')
        (self.work / 'disk.sh').write_text('_disk_guard_free_gb() { printf "180\\n"; }\n')
        return copy.deepcopy(snapshot)

    def verify_cleanup(self, *extra: str) -> subprocess.CompletedProcess:
        return self.run_tool(HOST / 'verify-safe-prune.py', '--directory', str(self.work), '--keep-gb', '120',
                             '--disk-helper', str(self.work / 'disk.sh'), *extra)

    def test_cleanup_receipt_positive_control(self) -> None:
        self.cleanup_fixture()
        result = self.verify_cleanup()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(json.loads(result.stdout)['reserve_satisfied'])

    def test_cleanup_receipt_refuses_missing_cachemount(self) -> None:
        snapshot = self.cleanup_fixture()
        snapshot['cachemount_ids'].pop()
        (self.work / 'after/snapshot.json').write_text(json.dumps(snapshot))
        result = self.verify_cleanup()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('AssertionError', result.stderr)
        self.assertFalse((self.work / 'proof.json').exists())

    def test_cleanup_receipt_refuses_changed_image(self) -> None:
        snapshot = self.cleanup_fixture()
        snapshot['image_records'][0]['Digest'] = 'sha256:changed'
        (self.work / 'after/snapshot.json').write_text(json.dumps(snapshot))
        result = self.verify_cleanup()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('AssertionError', result.stderr)
        self.assertFalse((self.work / 'proof.json').exists())

    def test_idle_cleanup_receipt_refuses_busy_store(self) -> None:
        snapshot = self.cleanup_fixture()
        snapshot['buildkit_record_types']['regular']['in_use'] = 1
        (self.work / 'after/snapshot.json').write_text(json.dumps(snapshot))
        result = self.verify_cleanup('--idle-store')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('AssertionError', result.stderr)
        self.assertFalse((self.work / 'proof.json').exists())

    def checkpoint_fixture(self) -> list[str]:
        self.fake_systemd()
        units = {}
        command = []
        for index in [1, 2]:
            directory = self.work / f'preflight-{index}'
            directory.mkdir()
            invocation = {'revision': str(index) * 40, 'run_id': f'owned-{index}', 'unit': f'source-{index}.service',
                          'source': str(directory / 'source'), 'full_registry': 100 + index}
            directory.with_name(directory.name + '-invocation.json').write_text(json.dumps(invocation))
            (directory / 'run.json').write_text(json.dumps({'source_revision': invocation['revision'],
                'owner_run_id': invocation['run_id'], 'status': 'running'}))
            units[invocation['unit']] = {'Id': invocation['unit'], 'LoadState': 'loaded', 'ActiveState': 'activating',
                                        'SubState': 'start', 'MainPID': str(index), 'Result': 'success', 'ExecMainStatus': '0'}
            command += ['--preflight', str(directory)]
        fixture = self.work / 'units.json'
        fixture.write_text(json.dumps(units))
        self.env['OPERATIONAL_UNIT_FIXTURE'] = str(fixture)
        (self.work / 'state.json').write_text(json.dumps({'accepted_checkpoint': 'preserve', 'live_units': ['stale']}))
        (self.work / 'CURRENT.md').write_text('Historical evidence must remain.\n')
        return command + ['--state', str(self.work / 'state.json'), '--markdown', str(self.work / 'CURRENT.md')]

    def test_checkpoint_retains_both_live_units_and_unrelated_evidence(self) -> None:
        command = self.checkpoint_fixture()
        for index in [1, 2]:
            result = self.run_tool(TOOLS / 'checkpoint-proof-runs.py', *command, '--output', str(self.work / f'checkpoint-{index}.json'))
            self.assertEqual(result.returncode, 0, result.stderr)
            state = json.loads((self.work / 'state.json').read_text())
            self.assertEqual(len(state['live_units']), 2)
            self.assertEqual(state['accepted_checkpoint'], 'preserve')
            self.assertFalse(state['operational_runs']['acceptance_claimed'])
            text = (self.work / 'CURRENT.md').read_text()
            self.assertEqual(text.count('<!-- operational-runs-current:start -->'), 1)
            self.assertIn('Historical evidence must remain.', text)

    def test_checkpoint_refuses_mismatched_run_identity_before_writing(self) -> None:
        command = self.checkpoint_fixture()
        path = self.work / 'preflight-2/run.json'
        record = json.loads(path.read_text())
        record['owner_run_id'] = 'another-owner'
        path.write_text(json.dumps(record))
        result = self.run_tool(TOOLS / 'checkpoint-proof-runs.py', *command, '--output', str(self.work / 'checkpoint.json'))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('AssertionError', result.stderr)
        self.assertFalse((self.work / 'checkpoint.json').exists())
        self.assertEqual(json.loads((self.work / 'state.json').read_text())['live_units'], ['stale'])


    CHANGELOG = (
        '# Changelog\n\n> **Older entries** are archived, newest archive first:\n'
        '> [`2026-12-09 … 2026-12-13`](docs/changelog-archive-2026-12-13.md) ·\n> Archive past ~700 lines.\n\n'
        '## 2026-12-17 — kept newest\n\n- See [a](docs/glossary.md).\n\n'
        '## [1.0.0] - 2026-12-14\n\n- Release notes stay in the root.\n\n'
        '## 2026-12-15 — moved first of its date\n\n- See [b](<docs/b c.md>) and [web](https://example.invalid/).\n\n'
        '## 2026-12-16 — kept between\n\n- Text.\n\n'
        '## 2026-12-14 — moved older\n\n- See [root](README.md?plain=1#top).\n\n'
        '## 2026-12-15 — moved second of its date\n\n- Text.\n\n'
        '## 2026-12-13 — moved oldest\n\n- Last.\n')

    @staticmethod
    def headings(text: str) -> list[str]:
        return [line for line in text.splitlines() if line.startswith('## ')]

    def changelog_fixture(self) -> Path:
        root = self.work / 'repo'
        (root / 'docs').mkdir(parents=True)
        (root / 'CHANGELOG.md').write_text(self.CHANGELOG)
        (self.work / 'receipt').mkdir()
        return root

    def test_changelog_archive_collects_interleaved_dates_newest_first(self) -> None:
        root = self.changelog_fixture()
        result = self.run_tool(TOOLS / 'archive-changelog-date.py', '--source', str(root), '--through', '2026-12-15',
                               '--receipt', str(self.work / 'receipt/receipt.json'))
        self.assertEqual(result.returncode, 0, result.stderr)
        archive = (root / 'docs/changelog-archive-2026-12-15.md').read_text()
        self.assertEqual(self.headings(archive), ['## 2026-12-15 — moved first of its date', '## 2026-12-15 — moved second of its date',
                                          '## 2026-12-14 — moved older', '## 2026-12-13 — moved oldest'])
        self.assertIn('# Changelog archive — 2026-12-13 … 2026-12-15', archive)
        self.assertIn('[b](<b c.md>) and [web](https://example.invalid/)', archive)
        self.assertIn('[root](../README.md?plain=1#top)', archive)
        self.assertIn('[the 2026-12-09 … 2026-12-13 archive](changelog-archive-2026-12-13.md)', archive)
        changelog = (root / 'CHANGELOG.md').read_text()
        self.assertEqual(self.headings(changelog), ['## 2026-12-17 — kept newest', '## [1.0.0] - 2026-12-14', '## 2026-12-16 — kept between'])
        self.assertIn('> [`2026-12-13 … 2026-12-15`](docs/changelog-archive-2026-12-15.md) ·\n> [`2026-12-09', changelog)
        self.assertIn('- See [a](docs/glossary.md).\n\n## [1.0.0]', changelog)
        receipt = json.loads((self.work / 'receipt/receipt.json').read_text())
        self.assertEqual(receipt['moved_entry_dates'], {'2026-12-15': 2, '2026-12-14': 1, '2026-12-13': 1})
        self.assertEqual(receipt['kept_sections'], 3)
        self.assertEqual(len(receipt['rebased_links']), 2)

    def test_changelog_archive_refuses_a_cutoff_without_its_own_date_and_an_existing_archive(self) -> None:
        for case in ['no-section-that-day', 'archive-exists']:
            with self.subTest(case=case):
                root = self.changelog_fixture() if case == 'no-section-that-day' else self.work / 'repo'
                through = '2026-12-12' if case == 'no-section-that-day' else '2026-12-15'
                if case == 'archive-exists':
                    (root / 'docs/changelog-archive-2026-12-15.md').write_text('kept')
                result = self.run_tool(TOOLS / 'archive-changelog-date.py', '--source', str(root), '--through', through,
                                       '--receipt', str(self.work / f'receipt/{case}.json'))
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual((root / 'CHANGELOG.md').read_text(), self.CHANGELOG)
                self.assertFalse((self.work / f'receipt/{case}.json').exists())

    def test_changelog_archive_waits_for_the_entries_to_be_joined(self) -> None:
        root = self.changelog_fixture()
        (root / 'changelog.d').mkdir()
        (root / 'changelog.d/2026-12-15-new.md').write_text('# 2026-12-15 — new\n\n- Text.\n')
        result = self.run_tool(TOOLS / 'archive-changelog-date.py', '--source', str(root), '--through', '2026-12-15',
                               '--receipt', str(self.work / 'receipt/receipt.json'))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('changelog.d still holds entries', result.stderr)
        self.assertEqual((root / 'CHANGELOG.md').read_text(), self.CHANGELOG)

    def test_changelog_archive_verify_refuses_a_lost_section_or_a_misordered_archive(self) -> None:
        tool = runpy.run_path(str(TOOLS / 'archive-changelog-date.py'))
        cut = tool['plan'](self.CHANGELOG, '2026-12-15')
        root = cut['preamble'] + ''.join(cut['kept'])
        archive = tool['join_sections'](cut['rebased'])
        tool['verify'](self.CHANGELOG, root, archive, '2026-12-15')
        bad = {'lost': (root, tool['join_sections'](cut['rebased'][:-1])),
               'reworded': (root, archive.replace('- Last.', '- Changed.')),
               'misordered': (root, tool['join_sections'](cut['rebased'][::-1])),
               'left-in-root': (root + cut['moved'][0], tool['join_sections'](cut['rebased'][1:]))}
        for case, (have_root, have_archive) in bad.items():
            with self.subTest(case=case), self.assertRaises(SystemExit):
                tool['verify'](self.CHANGELOG, have_root, have_archive, '2026-12-15')

if __name__ == '__main__':
    unittest.main()
