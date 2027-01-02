#!/usr/bin/env python3
"""Local identity, happy-path payloads, deterministic notes and offline CLI modes."""

from __future__ import annotations

import io
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from functools import partial
from itertools import product
from pathlib import Path
from typing import Any
from unittest import mock

from release_data_item_fixture import (
    SHA,
    Fixture,
    FixtureTest,
    GitFixture,
    archive_bytes,
    contract_entries,
    rebuild_sums,
    subject,
)


def set_or_pop(spec: dict[str, Any], key: str, value: Any) -> None:
    """Set one metadata value, or remove it when the case uses None."""
    if value is None:
        spec.pop(key)
    else:
        spec[key] = value


class HappyPathTest(FixtureTest):
    """The three producer formats retain their exact names and notes."""

    def test_detector_payload_and_notes(self) -> None:
        fixture = self.fixture()
        prepared = fixture.prepare()
        self.assertEqual(
            {path.name for path in prepared.files},
            {
                "demo.onnx", "upstream.pth", "demo.LICENSE", "demo.NOTICE",
                "demo.model.json", "demo.contract.tar.gz", "SHA256SUMS",
            },
        )
        expected = (
            "A disposable detector summary.\n\n"
            "License: Apache-2.0 (see demo.LICENSE and demo.NOTICE).\n\n"
            "Obligations when redistributing:\n- Display the model credit.\n\n"
            "SHA-256:\n```\n" + prepared.checksums + "```\n"
        )
        self.assertEqual(prepared.notes, expected)
        self.assertEqual(fixture.prepare().notes, prepared.notes)

    def test_detector_without_obligations_keeps_one_blank_line(self) -> None:
        fixture = self.fixture()
        fixture.update_spec(lambda spec: spec.pop("license_obligations"))
        prepared = fixture.prepare()
        self.assertNotIn("Obligations", prepared.notes)
        self.assertIn("demo.NOTICE).\n\nSHA-256:\n```\n", prepared.notes)

    def test_genai_uses_only_metadata_derived_packages(self) -> None:
        fixture = self.fixture(variant="genai", version=3)
        prepared = fixture.prepare()
        self.assertEqual(fixture.item().tag, "demo-v3")
        self.assertEqual(
            {path.name for path in prepared.files},
            {
                "demo-cpu.tar.xz", "disposable-model_3_all.deb",
                "disposable-model-3-x86_64.flatpak", "disposable-model-3-aarch64.flatpak",
                "demo.LICENSE", "demo.NOTICE", "demo.model.json",
                "demo.contract.tar.gz", "SHA256SUMS",
            },
        )
        self.assertNotIn("upstream.pth", {path.name for path in prepared.files})
        self.assertIn("A disposable GenAI summary.\n\nLicense: Apache-2.0", prepared.notes)

    def test_an_archive_kind_has_neither_packages_nor_a_loose_checkpoint(self) -> None:
        for variant in ("embedding", "recognition"):
            with self.subTest(variant=variant), tempfile.TemporaryDirectory() as temporary:
                prepared = Fixture(Path(temporary) / "checkout", "model", variant, version=2).prepare()
                self.assertEqual(
                    {path.name for path in prepared.files},
                    {
                        "demo-cpu.tar.xz", "demo.LICENSE", "demo.NOTICE", "demo.model.json",
                        "demo.contract.tar.gz", "SHA256SUMS",
                    },
                )
                self.assertIn(f"A disposable {variant} summary.\n\nLicense: Apache-2.0", prepared.notes)

    def test_asset_payload_credit_and_notes(self) -> None:
        fixture = self.fixture(kind="asset", variant="asset", version=2)
        prepared = fixture.prepare()
        self.assertEqual({path.name for path in prepared.files}, {"demo.tar.xz", "demo.asset.json", "SHA256SUMS"})
        expected = (
            "A disposable asset summary.\n\n"
            "License: CC0-1.0. Attribution: Disposable Author.\n\n"
            "Disposable release notes.\n\n"
            "`tar -xJf demo.tar.xz` gives `demo/`, with its credit in `demo/ATTRIBUTION.txt`.\n\n"
            "SHA-256:\n```\n" + prepared.checksums + "```\n"
        )
        self.assertEqual(prepared.notes, expected)

    def test_asset_without_optional_notes(self) -> None:
        fixture = self.fixture(kind="asset", variant="asset")
        fixture.update_spec(lambda spec: spec.__setitem__("notes", ""))
        prepared = fixture.prepare()
        self.assertNotIn("Disposable release notes.", prepared.notes)
        self.assertIn("Disposable Author.\n\n`tar -xJf", prepared.notes)


class IdentityTest(FixtureTest):
    """Tag, metadata version and revision identity fail closed."""

    def test_name_derivation_uses_the_final_version_suffix(self) -> None:
        fixture = self.fixture(name="demo-v2_scene", version=12)
        item = fixture.item()
        self.assertEqual((item.name, item.version, item.tag), ("demo-v2_scene", 12, "demo-v2_scene-v12"))

    def test_malformed_tags_are_rejected(self) -> None:
        fixture = self.fixture()
        for tag in ("v1", "demo-v0", "demo-v01", "demo-v-1", "demo-v1extra", "demo-V1", "bad/name-v1", "demo-v1\n"):
            with self.subTest(tag=tag), self.assertRaises(subject.ReleaseError):
                fixture.item(tag=tag)

    def test_metadata_name_must_match(self) -> None:
        fixture = self.fixture()
        fixture.update_spec(lambda spec: spec.__setitem__("name", "other"))
        with self.assertRaisesRegex(subject.ReleaseError, "metadata name"):
            fixture.item()

    def test_asset_version_is_a_non_boolean_integer_equal_to_the_tag(self) -> None:
        cases = (None, True, False, 1.0, "1", 0, -1, 2)
        for value in cases:
            with self.subTest(value=value), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                fixture.update_spec(partial(set_or_pop, key="version", value=value))
                with self.assertRaises(subject.ReleaseError):
                    fixture.item()

    def test_detector_has_no_version_and_validates_any_release(self) -> None:
        for key, value in (("version", 1), ("release", True), ("release", 2), ("release", "1")):
            with self.subTest(key=key, value=value), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", "detector")
                fixture.update_spec(partial(set_or_pop, key=key, value=value))
                with self.assertRaises(subject.ReleaseError):
                    fixture.item()
        fixture = self.fixture(version=4)
        fixture.update_spec(lambda spec: spec.__setitem__("release", 4))
        self.assertEqual(fixture.item().version, 4)

    def test_every_kind_but_a_detector_requires_a_matching_integer_release(self) -> None:
        for variant, value in product(("genai", "embedding", "recognition"), (None, True, 2, "1")):
            with self.subTest(variant=variant, value=value), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", variant)
                fixture.update_spec(partial(set_or_pop, key="release", value=value))
                with self.assertRaises(subject.ReleaseError):
                    fixture.item()

    def test_genai_requires_its_package(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            fixture = Fixture(Path(temporary) / "checkout", "model", "genai")
            fixture.update_spec(lambda spec: spec.pop("package"))
            with self.assertRaisesRegex(subject.ReleaseError, "package"):
                fixture.item()

    def test_revision_is_exactly_40_lowercase_hex_characters(self) -> None:
        fixture = self.fixture()
        for revision in ("", "a" * 39, "a" * 41, "A" * 40, "g" * 40, SHA + "\n"):
            with self.subTest(revision=revision), self.assertRaisesRegex(subject.ReleaseError, "revision"):
                fixture.item(revision=revision)

    def test_duplicate_json_keys_and_non_finite_numbers_are_rejected(self) -> None:
        for raw in ('{"name":"demo","name":"other"}\n', '{"name":"demo","version":NaN}\n'):
            with self.subTest(raw=raw), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", "detector")
                fixture.spec_path.write_text(raw, encoding="utf-8")
                with self.assertRaises(subject.ReleaseError):
                    fixture.item()


class CheckedHeadTest(unittest.TestCase):
    """The real HEAD probe compares the checkout, not a caller-supplied label."""

    @mock.patch.object(subject.subprocess, "run")
    def test_head_command_and_comparison(self, run: mock.MagicMock) -> None:
        run.return_value = subprocess.CompletedProcess([], 0, stdout=SHA + "\n", stderr="")
        root = Path("C:/disposable-checkout")
        subject.checked_head(root, SHA)
        self.assertEqual(
            run.call_args.args[0],
            ["git", "--no-replace-objects", "-C", str(root), "rev-parse", "--verify", "HEAD^{commit}"],
        )
        run.return_value = subprocess.CompletedProcess([], 0, stdout="b" * 40 + "\n", stderr="")
        with self.assertRaisesRegex(subject.ReleaseError, "HEAD"):
            subject.checked_head(root, SHA)

    @mock.patch.object(subject.subprocess, "run")
    def test_invalid_revision_makes_no_git_call(self, run: mock.MagicMock) -> None:
        with self.assertRaises(subject.ReleaseError):
            subject.checked_head(Path("C:/disposable-checkout"), "A" * 40)
        run.assert_not_called()


class GitCommandTest(unittest.TestCase):
    """Every revision query disables replacements and reads the verified blob OID."""

    @mock.patch.object(subject.common.subprocess, "run")
    def test_revision_reads_exact_oid_without_replacements(self, run: mock.MagicMock) -> None:
        oid = "1" * 40
        root = Path("C:/disposable-checkout")
        relative = Path("models/demo/model.json")
        record = f"100644 blob {oid}\t{relative.as_posix()}\0".encode()
        run.side_effect = (
            subprocess.CompletedProcess([], 0, stdout=record, stderr=b""),
            subprocess.CompletedProcess([], 0, stdout=b"original bytes\n", stderr=b""),
        )
        self.assertEqual(subject.read_revision_bytes(root, SHA, relative), b"original bytes\n")
        commands = [call.args[0] for call in run.call_args_list]
        self.assertEqual(
            commands[0],
            ["git", "--no-replace-objects", "-C", str(root), "ls-tree", "-z", SHA, "--", relative.as_posix()],
        )
        self.assertEqual(
            commands[1],
            ["git", "--no-replace-objects", "-C", str(root), "cat-file", "blob", oid],
        )


class OfflineCliTest(FixtureTest):
    """Offline modes render and validate without any GitHub process."""

    def arguments(self, fixture: Fixture, mode: str) -> list[str]:
        """Common CLI arguments for one fixture."""
        return [
            "--kind", fixture.kind, "--root", str(fixture.root), "--tag", fixture.tag,
            "--revision", SHA, mode,
        ]

    def test_identity_only_needs_no_payload_or_github(self) -> None:
        fixture = self.fixture()
        output = io.StringIO()
        with mock.patch.object(subject.subprocess, "run") as run, redirect_stdout(output):
            result = subject.main(self.arguments(fixture, "--identity-only"))
        self.assertEqual(result, 0)
        self.assertIn(fixture.tag, output.getvalue())
        run.assert_not_called()

    def test_notes_only_prints_exact_notes_without_github(self) -> None:
        for kind, variant in (("model", "detector"), ("model", "genai"), ("model", "embedding"), ("asset", "asset")):
            with self.subTest(kind=kind, variant=variant), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", kind, variant)
                expected = fixture.prepare().notes
                output = io.StringIO()
                with mock.patch.object(subject.subprocess, "run") as run, redirect_stdout(output):
                    result = subject.main(self.arguments(fixture, "--notes-only") + ["--payload", str(fixture.payload)])
                self.assertEqual(result, 0)
                self.assertEqual(output.getvalue(), expected)
                run.assert_not_called()

    def test_local_mode_validates_without_printing_notes_or_calling_github(self) -> None:
        fixture = self.fixture()
        output = io.StringIO()
        with mock.patch.object(subject.subprocess, "run") as run, redirect_stdout(output):
            result = subject.main(self.arguments(fixture, "--local") + ["--payload", str(fixture.payload)])
        self.assertEqual(result, 0)
        self.assertNotIn("SHA-256:", output.getvalue())
        run.assert_not_called()

    def test_cleanup_failure_changes_every_payload_mode_to_failure(self) -> None:
        for mode in ("--local", "--notes-only", "--verify-existing", "--publish"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", "detector")
                arguments = self.arguments(fixture, mode) + ["--payload", str(fixture.payload)]
                if mode in ("--verify-existing", "--publish"):
                    arguments += ["--repo", "owner/repo"]
                output, errors = io.StringIO(), io.StringIO()
                with (
                    mock.patch.object(subject.Prepared, "close", side_effect=OSError("injected cleanup failure")) as close,
                    mock.patch.object(subject, "finalize", return_value=False),
                    redirect_stdout(output),
                    redirect_stderr(errors),
                ):
                    result = subject.main(arguments)
                self.assertEqual(result, 1)
                self.assertEqual(output.getvalue(), "")
                self.assertIn("snapshot cleanup failed", errors.getvalue())
                self.assertIn("injected cleanup failure", errors.getvalue())
                close.assert_called()

    def test_cleanup_failure_preserves_unexpected_operation_exception(self) -> None:
        fixture = self.fixture()
        arguments = self.arguments(fixture, "--publish") + [
            "--payload", str(fixture.payload), "--repo", "owner/repo",
        ]
        errors = io.StringIO()
        with (
            mock.patch.object(subject.Prepared, "close", side_effect=OSError("injected cleanup failure")),
            mock.patch.object(subject, "finalize", side_effect=RuntimeError("original operation failure")),
            redirect_stderr(errors),
            self.assertRaisesRegex(RuntimeError, "original operation failure"),
        ):
            subject.main(arguments)
        self.assertIn("snapshot cleanup failed", errors.getvalue())
        self.assertIn("injected cleanup failure", errors.getvalue())

    def test_destructor_cleanup_is_best_effort_only(self) -> None:
        prepared = self.fixture().prepare()
        with mock.patch.object(subject.Prepared, "close", side_effect=OSError("ignored cleanup failure")):
            prepared.__del__()

    def test_finalize_is_an_explicit_alias_for_publish(self) -> None:
        fixture = self.fixture()
        arguments = self.arguments(fixture, "--finalize") + [
            "--payload", str(fixture.payload), "--repo", "owner/repo",
        ]
        self.assertEqual(subject.parse_args(arguments).mode, "publish")

    def test_no_mode_is_an_error_and_never_defaults_to_publish(self) -> None:
        fixture = self.fixture()
        arguments = self.arguments(fixture, "--local")
        arguments.remove("--local")
        with redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as caught:
            subject.parse_args(arguments + ["--payload", str(fixture.payload)])
        self.assertEqual(caught.exception.code, 2)


class ModuleLoadingTest(unittest.TestCase):
    """Python 3.14 dataclasses crash in a module that sys.modules does not hold."""

    def test_common_module_is_registered(self) -> None:
        self.assertIs(sys.modules.get("_data_item_common"), subject.common)

    def test_a_module_is_registered_before_it_runs(self) -> None:
        name = "_data_item_loading_probe"
        self.addCleanup(sys.modules.pop, name, None)
        with tempfile.TemporaryDirectory(prefix="data-item-loading-") as temporary:
            path = Path(temporary) / "probe.py"
            path.write_text("import sys\n\nregistered = __name__ in sys.modules\n", encoding="utf-8")
            self.assertTrue(subject.common.load_module(path, name).registered)


class RealGitCliTest(unittest.TestCase):
    """Exercise the actual isolated script and offline CLI in a real Git checkout."""

    def test_isolated_help_identity_local_and_moved_head(self) -> None:
        with tempfile.TemporaryDirectory(prefix="data-item-real-git-") as temporary:
            git = GitFixture(Path(temporary) / "checkout")
            fixture = git.fixture
            arguments = git.arguments()
            original_arguments = list(arguments)
            with redirect_stdout(io.StringIO()):
                self.assertEqual(subject.main([*arguments, "--identity-only"]), 0)
                self.assertEqual(subject.main([*arguments, "--payload", str(fixture.payload), "--local"]), 0)
                self.assertEqual(subject.main([*arguments, "--payload", str(fixture.payload), "--notes-only"]), 0)
            environment = dict(os.environ)
            environment.pop("PYTHONPATH", None)
            script = Path(subject.__file__).resolve()
            commands = (
                ["--help"],
                [*arguments, "--identity-only"],
                [*arguments, "--payload", str(fixture.payload), "--local"],
            )
            for command_arguments in commands:
                with self.subTest(arguments=command_arguments):
                    result = subprocess.run(
                        [sys.executable, "-I", str(script), *command_arguments],
                        cwd=fixture.root,
                        env=environment,
                        check=False,
                        capture_output=True,
                        text=True,
                    )
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertNotIn("ModuleNotFoundError", result.stderr)
            (fixture.root / "HEAD-moved").write_text("new revision\n", encoding="utf-8")
            git.commit("move HEAD")
            with redirect_stderr(io.StringIO()):
                self.assertEqual(subject.main([*original_arguments, "--identity-only"]), 1)


class RevisionBindingTest(unittest.TestCase):
    """Real Git objects, not dirty working files, define every released source byte."""

    def test_replace_refs_cannot_change_revision_or_publish_dirty_payload(self) -> None:
        with tempfile.TemporaryDirectory(prefix="data-item-replace-") as temporary:
            git = GitFixture(Path(temporary) / "checkout")
            fixture = git.fixture
            relative = Path("models/demo/model.json")
            original = fixture.spec_path.read_bytes()
            alternative = original.replace(b"A disposable detector summary.", b"Replacement summary.")
            self.assertNotEqual(alternative, original)
            self.assertEqual(subject.parse_json(alternative, "replacement")["summary"], "Replacement summary.")
            original_oid = git.git("rev-parse", f"HEAD:{relative.as_posix()}")
            alternative_oid = git.git("hash-object", "-w", "--stdin", input_bytes=alternative)
            git.git("replace", original_oid, alternative_oid)
            revision = git.revision
            replaced_view = git.git_bytes("cat-file", "blob", f"{revision}:{relative.as_posix()}")
            self.assertEqual(replaced_view, alternative)
            self.assertEqual(subject.read_revision_bytes(fixture.root, revision, relative), original)
            self.assertEqual(git.item().spec["summary"], "A disposable detector summary.")
            prepared = git.prepare()
            self.assertIn("A disposable detector summary.", prepared.notes)
            prepared.close()
            fixture.spec_path.write_bytes(alternative)
            (fixture.payload / "demo.model.json").write_bytes(alternative)
            rebuild_sums(fixture.payload)
            with self.assertRaisesRegex(subject.ReleaseError, "metadata copy"):
                git.prepare()
            arguments = [
                *git.arguments(), "--payload", str(fixture.payload), "--repo", "owner/repo", "--publish",
            ]
            with (
                mock.patch.object(subject, "finalize") as finalize,
                redirect_stderr(io.StringIO()),
            ):
                self.assertEqual(subject.main(arguments), 1)
            finalize.assert_not_called()

    def test_dirty_metadata_and_license_sources_cannot_change_revision_bytes(self) -> None:
        with tempfile.TemporaryDirectory(prefix="data-item-dirty-") as temporary:
            git = GitFixture(Path(temporary) / "checkout")
            fixture = git.fixture
            baseline = git.prepare().notes
            fixture.spec_path.write_bytes(b'{"name":"other"}\n')
            (fixture.spec_path.parent / "LICENSE").write_bytes(b"dirty model license\n")
            (fixture.root / "LICENSE").write_bytes(b"dirty project license\n")
            (fixture.root / "contracts/fixtures/LICENSE").write_bytes(b"dirty fixture license\n")
            (fixture.root / "contracts/inference-v1.json").write_bytes(b"dirty contract\n")
            self.assertEqual(git.item().spec["name"], "demo")
            self.assertEqual(git.prepare().notes, baseline)
            (fixture.payload / "demo.model.json").write_bytes(fixture.spec_path.read_bytes())
            (fixture.payload / "demo.LICENSE").write_bytes(b"dirty model license\n")
            rebuild_sums(fixture.payload)
            with self.assertRaisesRegex(subject.ReleaseError, "metadata copy"):
                git.prepare()

    def test_contract_built_from_dirty_sources_fails_revision_comparison(self) -> None:
        with tempfile.TemporaryDirectory(prefix="data-item-dirty-contract-") as temporary:
            git = GitFixture(Path(temporary) / "checkout")
            fixture = git.fixture
            for relative in ("LICENSE", "contracts/fixtures/LICENSE", "contracts/inference-v1.json"):
                (fixture.root / relative).write_bytes(b"dirty source\n")
            entries = [
                (name, b"dirty source\n" if name in {"LICENSE", "contracts/fixtures/LICENSE", "contracts/inference-v1.json"} else content)
                for name, content in contract_entries()
            ]
            fixture.replace_contract(archive_bytes(entries, "gz"))
            with self.assertRaisesRegex(subject.ReleaseError, "contract member differs"):
                git.prepare()

    def test_non_declared_contract_byte_cannot_differ_from_revision(self) -> None:
        with tempfile.TemporaryDirectory(prefix="data-item-contract-json-") as temporary:
            git = GitFixture(Path(temporary) / "checkout")
            fixture = git.fixture
            relative = "contracts/inference-v1.json"
            (fixture.root / relative).write_bytes(b"dirty non-declared contract\n")
            entries = [
                (name, b"dirty non-declared contract\n" if name == relative else content)
                for name, content in contract_entries()
            ]
            fixture.replace_contract(archive_bytes(entries, "gz"))
            with self.assertRaisesRegex(subject.ReleaseError, "contract member differs"):
                git.prepare()

    def test_untracked_required_sources_are_absent_from_the_revision(self) -> None:
        relatives = (
            Path("models/demo/model.json"),
            Path("models/demo/LICENSE"),
            Path("LICENSE"),
            Path("contracts/fixtures/LICENSE"),
        )
        for relative in relatives:
            with self.subTest(relative=relative), tempfile.TemporaryDirectory(prefix="data-item-untracked-") as temporary:
                git = GitFixture(Path(temporary) / "checkout")
                git.git("rm", "--cached", "-q", relative.as_posix())
                git.commit_staged("remove source from revision")
                self.assertTrue((git.fixture.root / relative).is_file())
                with self.assertRaises(subject.ReleaseError):
                    git.prepare()

    def test_symlink_blobs_fail_even_when_worktree_files_are_regular(self) -> None:
        cases = (
            ("model", "detector", Path("models/demo/model.json")),
            ("model", "detector", Path("models/demo/LICENSE")),
            ("model", "detector", Path("LICENSE")),
            ("model", "detector", Path("contracts/fixtures/LICENSE")),
            ("asset", "asset", Path("assets/demo/licenses/MIT.txt")),
        )
        for kind, variant, relative in cases:
            with self.subTest(relative=relative), tempfile.TemporaryDirectory(prefix="data-item-symlink-") as temporary:
                git = GitFixture(Path(temporary) / "checkout", kind, variant)
                source = git.fixture.root / relative
                git.symlink_blob(relative, source.read_text(encoding="utf-8"))
                self.assertTrue(source.is_file())
                self.assertFalse(source.is_symlink())
                with self.assertRaisesRegex(subject.ReleaseError, "regular non-symlink"):
                    git.prepare()


class NotesLimitTest(FixtureTest):
    """The character limit is enforced before online finalization starts."""

    def resized_fixture(self, target: int) -> tuple[Fixture, int]:
        """Resize a summary by the measured note-length delta."""
        fixture = self.fixture()
        baseline = len(fixture.prepare().notes)
        summary_length = len(fixture.item().spec["summary"]) + target - baseline
        fixture.update_spec(lambda spec: spec.__setitem__("summary", "x" * summary_length))
        return fixture, summary_length

    def test_exactly_125000_characters_passes(self) -> None:
        fixture, _ = self.resized_fixture(subject.MAX_NOTES_CHARACTERS)
        self.assertEqual(len(fixture.prepare().notes), subject.MAX_NOTES_CHARACTERS)

    def test_one_more_character_fails_before_any_github_call(self) -> None:
        fixture, _ = self.resized_fixture(subject.MAX_NOTES_CHARACTERS + 1)
        arguments = [
            "--kind", "model", "--root", str(fixture.root), "--tag", fixture.tag,
            "--revision", SHA, "--payload", str(fixture.payload), "--repo", "owner/repo", "--publish",
        ]
        with mock.patch.object(subject.subprocess, "run") as run, redirect_stderr(io.StringIO()):
            self.assertEqual(subject.main(arguments), 1)
        run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
