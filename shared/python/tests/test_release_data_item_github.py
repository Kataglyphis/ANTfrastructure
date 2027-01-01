#!/usr/bin/env python3
"""Mocked-GitHub verification and explicit creation; no command reaches a real gh."""

from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from collections.abc import Callable
from pathlib import Path
from typing import Any
from unittest import mock

from release_data_item_fixture import (
    SHA,
    TAG_OBJECT,
    Fixture,
    FixtureTest,
    rebuild_sums,
    subject,
)

REPO = "owner/repo"


def failure(command: list[str], message: str) -> subprocess.CalledProcessError:
    """Build a fake gh transport failure with a visible diagnostic."""
    return subprocess.CalledProcessError(1, command, stderr=message)


class FakeGitHub:
    """A stateful fake for only the API, download and create commands used by the layer."""

    def __init__(self, prepared: subject.Prepared) -> None:
        self.prepared = prepared
        self.source_payload = prepared.directory
        self.release: dict[str, Any] | None = None
        self.remote_files: dict[str, bytes] = {}
        self.tag_revision = SHA
        self.annotated = True
        self.release_pages: list[list[dict[str, Any]]] | None = None
        self.asset_pages: list[list[dict[str, Any]]] | None = None
        self.on_list: Callable[[int], list[list[dict[str, Any]]] | None] | None = None
        self.after_create: Callable[[], None] | None = None
        self.list_error: subprocess.CalledProcessError | None = None
        self.asset_error: subprocess.CalledProcessError | None = None
        self.tag_error: subprocess.CalledProcessError | None = None
        self.create_error: subprocess.CalledProcessError | None = None
        self.create_error_after = False
        self.commands: list[list[str]] = []
        self.events: list[tuple[str, int]] = []
        self.list_count = 0
        self.tag_count = 0
        self.create_count = 0
        self.download_count = 0
        self.created_notes = ""

    def exist(self) -> None:
        """Make the fake host hold an exact copy of the prepared release, in the fields of GitHub's REST API: a title is `name` there."""
        tag = self.prepared.item.tag
        self.release = {
            "id": 7,
            "tag_name": tag,
            "draft": False,
            "name": tag,
            "body": self.prepared.notes,
        }
        self.remote_files = {path.name: path.read_bytes() for path in self.prepared.files}
        self.release_pages = None
        self.asset_pages = None

    def result(self, command: list[str], value: Any = "") -> subprocess.CompletedProcess[str]:
        """Return a successful captured process, encoding API objects as JSON."""
        stdout = json.dumps(value) if value != "" else ""
        return subprocess.CompletedProcess(command, 0, stdout=stdout, stderr="")

    def _paginated(self, command: list[str], endpoint: str) -> subprocess.CompletedProcess[str]:
        """Serve one fully paginated release or asset listing."""
        if endpoint == f"repos/{REPO}/releases?per_page=100":
            self.list_count += 1
            self.events.append(("list", self.list_count))
            if self.list_error is not None:
                raise self.list_error
            pages = self.on_list(self.list_count) if self.on_list is not None else None
            if pages is None:
                pages = self.release_pages
            if pages is None:
                pages = [[self.release]] if self.release is not None else [[]]
            return self.result(command, pages)
        if endpoint == f"repos/{REPO}/releases/7/assets":
            self.events.append(("assets", self.list_count))
            if self.asset_error is not None:
                raise self.asset_error
            pages = self.asset_pages
            if pages is None:
                pages = [[{"name": name} for name in self.remote_files]]
            return self.result(command, pages)
        raise AssertionError(f"unexpected paginated endpoint: {endpoint}")

    def api(self, command: list[str]) -> subprocess.CompletedProcess[str]:
        """Serve annotated tags and fully paginated release and asset listings."""
        endpoint = command[-1]
        if "--paginate" in command:
            return self._paginated(command, endpoint)
        if endpoint.startswith(f"repos/{REPO}/git/ref/tags/"):
            self.tag_count += 1
            self.events.append(("tag", self.tag_count))
            if self.tag_error is not None:
                raise self.tag_error
            obj = {"type": "tag", "sha": TAG_OBJECT} if self.annotated else {"type": "commit", "sha": self.tag_revision}
            return self.result(command, {"object": obj})
        if endpoint.startswith(f"repos/{REPO}/git/tags/"):
            return self.result(command, {"object": {"type": "commit", "sha": self.tag_revision}})
        raise AssertionError(f"unexpected GitHub API command: {command}")

    def download(self, command: list[str]) -> subprocess.CompletedProcess[str]:
        """Copy only the fake host's published bytes into the requested empty directory."""
        self.download_count += 1
        self.events.append(("download", self.download_count))
        directory = Path(command[command.index("--dir") + 1])
        for name, content in self.remote_files.items():
            (directory / name).write_bytes(content)
        return self.result(command)

    def create(self, command: list[str]) -> subprocess.CompletedProcess[str]:
        """Create fake state once, or retain a planted race failure."""
        self.create_count += 1
        self.events.append(("create", self.create_count))
        if self.create_error is not None and not self.create_error_after:
            raise self.create_error
        files: list[str] = []
        index = 4
        while index < len(command) and not command[index].startswith("--"):
            files.append(command[index])
            index += 1
        notes = Path(command[command.index("--notes-file") + 1])
        self.created_notes = notes.read_text(encoding="utf-8")
        self.remote_files = {Path(name).name: Path(name).read_bytes() for name in files}
        tag = self.prepared.item.tag
        self.release = {"id": 7, "tag_name": tag, "draft": False, "name": tag, "body": self.created_notes}
        self.release_pages = None
        self.asset_pages = None
        if self.after_create is not None:
            self.after_create()
        if self.create_error is not None:
            raise self.create_error
        return self.result(command)

    def __call__(self, command: list[str], **kwargs: Any) -> subprocess.CompletedProcess[str]:
        """Fail closed on every command outside the read/create contract."""
        self.commands.append(command)
        if kwargs.get("check") is not True or kwargs.get("capture_output") is not True or kwargs.get("text") is not True:
            raise AssertionError(f"unsafe subprocess options: {kwargs}")
        if command[:2] == ["gh", "api"]:
            return self.api(command)
        if command[:3] == ["gh", "release", "download"]:
            return self.download(command)
        if command[:3] == ["gh", "release", "create"]:
            return self.create(command)
        raise AssertionError(f"forbidden or unexpected gh command: {command}")


class GitHubTest(FixtureTest):
    """Run finalization against a fresh fake host for each case."""

    def fake(self, kind: str = "model", variant: str = "detector") -> FakeGitHub:
        """Prepare a valid local payload, then replace all gh processes with the fake."""
        temporary = tempfile.TemporaryDirectory(prefix="data-item-github-")
        self.addCleanup(temporary.cleanup)
        fixture = Fixture(Path(temporary.name) / "checkout", kind, variant)
        prepared = fixture.prepare()
        fake = FakeGitHub(prepared)
        fake.source_payload = fixture.payload
        patcher = mock.patch.object(subject.subprocess, "run", side_effect=fake)
        patcher.start()
        self.addCleanup(patcher.stop)
        return fake

    def assertForbiddenCommandsAbsent(self, fake: FakeGitHub) -> None:
        """Prove no existing-release path gained a repair or replacement command."""
        flattened = [part for command in fake.commands for part in command]
        for forbidden in ("upload", "clobber", "delete", "edit", "--clobber"):
            self.assertNotIn(forbidden, flattened)

    def test_existing_annotated_release_verifies_across_all_pages(self) -> None:
        fake = self.fake()
        fake.exist()
        assert fake.release is not None
        fake.release_pages = [[], [fake.release]]
        names = [path.name for path in fake.prepared.files]
        fake.asset_pages = [[{"name": names[0]}], [{"name": name} for name in names[1:]]]
        self.assertFalse(subject.finalize(REPO, fake.prepared, publish=True))
        self.assertEqual(fake.create_count, 0)
        self.assertEqual(fake.download_count, 1)
        self.assertGreaterEqual(fake.tag_count, 1)
        self.assertForbiddenCommandsAbsent(fake)

    def test_lightweight_tag_also_verifies(self) -> None:
        fake = self.fake()
        fake.exist()
        fake.annotated = False
        subject.verify_existing(REPO, fake.prepared)
        self.assertEqual(fake.create_count, 0)

    def test_absence_is_distinct_from_listing_tag_and_asset_errors(self) -> None:
        fake = self.fake()
        with self.assertRaises(subject.ReleaseNotFound):
            subject.verify_existing(REPO, fake.prepared)
        self.assertEqual(fake.tag_count, 0)
        for attribute in ("list_error", "tag_error", "asset_error"):
            with self.subTest(attribute=attribute), tempfile.TemporaryDirectory():
                other = self.fake()
                other.exist()
                command = ["gh", "api", "fake"]
                setattr(other, attribute, failure(command, "gh: HTTP 500"))
                with self.assertRaises(subject.GitHubError) as caught:
                    subject.verify_existing(REPO, other.prepared)
                self.assertNotIsInstance(caught.exception, subject.ReleaseNotFound)
                self.assertIn("HTTP 500", str(caught.exception))

    def test_malformed_github_objects_are_errors_not_absence(self) -> None:
        for helper in ("tag_commit", "release_assets"):
            with self.subTest(helper=helper), tempfile.TemporaryDirectory():
                fake = self.fake()
                fake.exist()
                with (
                    mock.patch.object(subject.helpers, helper, side_effect=ValueError("malformed response")),
                    self.assertRaises(subject.GitHubError) as caught,
                ):
                    subject.verify_existing(REPO, fake.prepared)
                self.assertNotIsInstance(caught.exception, subject.ReleaseNotFound)
                self.assertIn("malformed response", str(caught.exception))

    def test_draft_wrong_identity_and_wrong_revision_fail_without_writes(self) -> None:
        for mode in ("draft", "title", "revision", "id", "tag"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory():
                fake = self.fake()
                fake.exist()
                assert fake.release is not None
                if mode == "draft":
                    fake.release["draft"] = True
                elif mode == "title":
                    fake.release["name"] = "other"
                elif mode == "revision":
                    fake.tag_revision = "c" * 40
                elif mode == "id":
                    fake.release["id"] = True
                else:
                    fake.release["tag_name"] = "other-v1"
                with self.assertRaises(subject.ReleaseError):
                    if mode == "tag":
                        subject.verify_release(REPO, fake.prepared, fake.release)
                    else:
                        subject.verify_existing(REPO, fake.prepared)
                self.assertEqual(fake.create_count, 0)
                self.assertForbiddenCommandsAbsent(fake)

    def test_wrong_missing_extra_and_colliding_remote_assets_fail(self) -> None:
        for mode in ("wrong", "missing", "extra", "unsafe", "device", "trailing", "unicode", "collision"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory():
                fake = self.fake()
                fake.exist()
                if mode == "wrong":
                    name = next(iter(fake.remote_files))
                    fake.remote_files["wrong-name"] = fake.remote_files.pop(name)
                elif mode == "missing":
                    fake.remote_files.pop(next(iter(fake.remote_files)))
                elif mode == "extra":
                    fake.remote_files["extra"] = b"extra"
                elif mode == "unsafe":
                    fake.remote_files["../unsafe"] = b"unsafe"
                elif mode in ("device", "trailing", "unicode"):
                    name = next(iter(fake.remote_files))
                    fake.remote_files.pop(name)
                    bad = {"device": "CON", "trailing": "demo.", "unicode": "é"}[mode]
                    fake.remote_files[bad] = b"unsafe"
                else:
                    name = next(name for name in fake.remote_files if name != name.upper())
                    fake.remote_files[name.upper()] = b"collision"
                with self.assertRaises(subject.ReleaseError):
                    subject.verify_existing(REPO, fake.prepared)
                self.assertEqual(fake.download_count, 0)
                self.assertEqual(fake.create_count, 0)
                self.assertForbiddenCommandsAbsent(fake)

    def test_remote_bytes_and_notes_must_match(self) -> None:
        for mode in ("bytes", "notes", "trailing-space"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory():
                fake = self.fake()
                fake.exist()
                if mode == "bytes":
                    name = next(iter(fake.remote_files))
                    fake.remote_files[name] += b"tampered"
                elif mode == "notes":
                    assert fake.release is not None
                    fake.release["body"] = "different notes\n"
                else:
                    assert fake.release is not None
                    fake.release["body"] += " "
                with self.assertRaises(subject.ReleaseError):
                    subject.verify_existing(REPO, fake.prepared)
                self.assertEqual(fake.create_count, 0)
                self.assertForbiddenCommandsAbsent(fake)

    def test_notes_allow_only_line_endings_and_trailing_newlines(self) -> None:
        fake = self.fake()
        fake.exist()
        assert fake.release is not None
        fake.release["body"] = fake.prepared.notes.replace("\n", "\r\n") + "\n\n"
        subject.verify_existing(REPO, fake.prepared)
        self.assertEqual(fake.create_count, 0)

    def test_verify_mode_never_creates_an_absent_release(self) -> None:
        fake = self.fake()
        with self.assertRaises(subject.ReleaseNotFound):
            subject.finalize(REPO, fake.prepared, publish=False)
        self.assertEqual(fake.list_count, 1)
        self.assertEqual(fake.tag_count, 0)
        self.assertEqual(fake.create_count, 0)

    def test_publish_rechecks_then_uses_exact_sorted_create_flags(self) -> None:
        fake = self.fake(variant="genai")
        self.assertTrue(subject.finalize(REPO, fake.prepared, publish=True))
        self.assertEqual(fake.create_count, 1)
        self.assertEqual(fake.list_count, 3)
        self.assertEqual(fake.tag_count, 2)
        self.assertEqual(fake.download_count, 1)
        command = next(command for command in fake.commands if command[:3] == ["gh", "release", "create"])
        files = sorted(fake.prepared.files, key=lambda path: path.name)
        count = len(files)
        self.assertEqual(command[:4], ["gh", "release", "create", fake.prepared.item.tag])
        self.assertEqual(command[4:4 + count], [str(path) for path in files])
        self.assertTrue(all(Path(name).parent == fake.prepared.directory for name in command[4:4 + count]))
        flags = command[4 + count:]
        self.assertEqual(
            flags[:-1],
            ["--repo", REPO, "--verify-tag", "--target", SHA, "--title", fake.prepared.item.tag, "--notes-file"],
        )
        self.assertEqual(Path(flags[-1]).name, "notes.md")
        self.assertEqual(fake.created_notes, fake.prepared.notes)
        self.assertNotIn("--clobber", command)
        self.assertEqual(
            [event for event in fake.events if event[0] in ("list", "tag", "create")],
            [("list", 1), ("list", 2), ("tag", 1), ("create", 1), ("list", 3), ("tag", 2)],
        )
        self.assertForbiddenCommandsAbsent(fake)

    def test_final_snapshot_check_follows_tag_without_an_extra_pass(self) -> None:
        fake = self.fake()
        revalidate = subject.revalidate_snapshot
        calls = 0
        def recording(prepared: subject.Prepared) -> None:
            nonlocal calls
            calls += 1
            fake.events.append(("snapshot", calls))
            revalidate(prepared)
        with mock.patch.object(subject, "revalidate_snapshot", side_effect=recording):
            self.assertTrue(subject.finalize(REPO, fake.prepared, publish=True))
        self.assertEqual(calls, 3)
        tag = fake.events.index(("tag", 1))
        create = fake.events.index(("create", 1))
        self.assertEqual(fake.events[tag:create + 1], [("tag", 1), ("snapshot", 2), ("create", 1)])
        self.assertEqual(fake.events[0], ("snapshot", 1))
        self.assertEqual(
            [event for event in fake.events if event[0] in ("list", "tag", "create")],
            [("list", 1), ("list", 2), ("tag", 1), ("create", 1), ("list", 3), ("tag", 2)],
        )

    def test_mutation_after_final_tag_is_caught_before_create(self) -> None:
        fake = self.fake()
        remote_tag = subject._remote_tag
        def mutate_after_tag(repo: str, tag: str, revision: str) -> None:
            remote_tag(repo, tag, revision)
            directory = fake.prepared.directory
            directory.chmod(0o700)
            snapshot = directory / "demo.onnx"
            snapshot.chmod(0o644)
            snapshot.write_bytes(b"changed after remote tag\n")
            (directory / "SHA256SUMS").chmod(0o644)
            rebuild_sums(directory)
        with (
            mock.patch.object(subject, "_remote_tag", side_effect=mutate_after_tag),
            self.assertRaisesRegex(subject.ReleaseError, "immutable payload snapshot changed"),
        ):
            subject.finalize(REPO, fake.prepared, publish=True)
        self.assertEqual(fake.list_count, 2)
        self.assertEqual(fake.tag_count, 1)
        self.assertEqual(fake.create_count, 0)
        self.assertForbiddenCommandsAbsent(fake)

    def test_absence_recheck_verifies_a_racing_existing_release_without_create(self) -> None:
        fake = self.fake()
        def appear(count: int) -> None:
            if count == 2:
                fake.exist()
        fake.on_list = appear
        self.assertFalse(subject.finalize(REPO, fake.prepared, publish=True))
        self.assertEqual(fake.create_count, 0)
        self.assertEqual(fake.list_count, 2)
        self.assertForbiddenCommandsAbsent(fake)

    def test_absence_recheck_rejects_a_racing_draft(self) -> None:
        fake = self.fake()
        def appear(count: int) -> None:
            if count == 2:
                fake.exist()
                assert fake.release is not None
                fake.release["draft"] = True
        fake.on_list = appear
        with self.assertRaises(subject.ReleaseError):
            subject.finalize(REPO, fake.prepared, publish=True)
        self.assertEqual(fake.create_count, 0)
        self.assertForbiddenCommandsAbsent(fake)

    def test_absence_recheck_precedes_the_final_tag_peel_and_create(self) -> None:
        fake = self.fake()
        fake.tag_revision = "c" * 40
        with self.assertRaisesRegex(subject.ReleaseError, "remote tag"):
            subject.finalize(REPO, fake.prepared, publish=True)
        self.assertEqual(fake.list_count, 2)
        self.assertEqual(fake.create_count, 0)
        self.assertEqual([event for event in fake.events if event[0] in ("list", "tag")], [("list", 1), ("list", 2), ("tag", 1)])

    def test_create_error_rechecks_absence_and_remains_failed(self) -> None:
        fake = self.fake()
        fake.create_error = failure(["gh", "release", "create"], "gh: release already exists")
        with self.assertRaises(subject.GitHubError) as caught:
            subject.finalize(REPO, fake.prepared, publish=True)
        message = str(caught.exception)
        self.assertIn("release creation failed", message)
        self.assertIn("post-create recheck: release remains absent", message)
        self.assertIn("no repair", message)
        self.assertEqual(fake.create_count, 1)
        self.assertEqual(fake.list_count, 3)
        self.assertEqual(fake.download_count, 0)
        self.assertEqual(fake.events[-1], ("list", 3))
        self.assertForbiddenCommandsAbsent(fake)

    def test_create_error_rechecks_and_reports_partial_publication(self) -> None:
        fake = self.fake()
        fake.create_error = failure(["gh", "release", "create"], "gh: asset upload failed")
        fake.create_error_after = True
        def corrupt() -> None:
            name = next(iter(fake.remote_files))
            fake.remote_files[name] += b"partial upload"
        fake.after_create = corrupt
        with self.assertRaises(subject.GitHubError) as caught:
            subject.finalize(REPO, fake.prepared, publish=True)
        message = str(caught.exception)
        self.assertIn("asset upload failed", message)
        self.assertIn("post-create recheck: verification failed:", message)
        self.assertEqual(fake.create_count, 1)
        self.assertEqual(fake.list_count, 3)
        self.assertEqual(fake.download_count, 1)
        self.assertForbiddenCommandsAbsent(fake)

    def test_complete_after_create_error_still_fails_then_rerun_verifies(self) -> None:
        fake = self.fake()
        fake.create_error = failure(["gh", "release", "create"], "gh: late upload error")
        fake.create_error_after = True
        with self.assertRaises(subject.GitHubError) as caught:
            subject.finalize(REPO, fake.prepared, publish=True)
        message = str(caught.exception)
        self.assertIn("late upload error", message)
        self.assertIn("a complete release verified; operation remains failed", message)
        self.assertEqual(fake.create_count, 1)
        self.assertEqual(fake.download_count, 1)
        self.assertFalse(subject.finalize(REPO, fake.prepared, publish=True))
        self.assertEqual(fake.create_count, 1)
        self.assertEqual(fake.download_count, 2)
        self.assertForbiddenCommandsAbsent(fake)

    def test_original_mutation_after_prepare_cannot_change_uploaded_bytes(self) -> None:
        fake = self.fake()
        snapshot = fake.prepared.directory / "demo.onnx"
        expected = snapshot.read_bytes()
        original = fake.source_payload / "demo.onnx"
        original.write_bytes(b"changed after preparation\n")
        rebuild_sums(fake.source_payload)
        self.assertTrue(subject.finalize(REPO, fake.prepared, publish=True))
        self.assertEqual(fake.remote_files["demo.onnx"], expected)
        self.assertNotEqual(fake.remote_files["demo.onnx"], original.read_bytes())
        for name, content in fake.remote_files.items():
            self.assertEqual(content, (fake.prepared.directory / name).read_bytes())

    def test_snapshot_mutation_fails_before_any_online_work(self) -> None:
        fake = self.fake()
        fake.prepared.directory.chmod(0o700)
        snapshot = fake.prepared.directory / "demo.onnx"
        snapshot.chmod(0o644)
        snapshot.write_bytes(b"changed snapshot\n")
        (fake.prepared.directory / "SHA256SUMS").chmod(0o644)
        rebuild_sums(fake.prepared.directory)
        with self.assertRaises(subject.ReleaseError):
            subject.finalize(REPO, fake.prepared, publish=True)
        self.assertEqual(fake.list_count, 0)
        self.assertEqual(fake.create_count, 0)
        self.assertForbiddenCommandsAbsent(fake)

    def test_downloaded_payload_is_revalidated_not_only_byte_compared(self) -> None:
        fake = self.fake()
        fake.exist()
        validate = subject._validate_payload
        calls: list[Path] = []
        def recording(item: subject.Item, directory: Path) -> subject.Prepared:
            calls.append(directory)
            return validate(item, directory)
        with mock.patch.object(subject, "_validate_payload", side_effect=recording):
            subject.verify_existing(REPO, fake.prepared)
        self.assertEqual(calls[0], fake.prepared.directory)
        self.assertEqual(len(calls), 2)
        self.assertNotEqual(calls[1], fake.prepared.directory)
        self.assertTrue(calls[1].name.startswith("data-item-published-"))

    def test_published_byte_comparison_is_independent_of_full_validation(self) -> None:
        fake = self.fake()
        fake.exist()
        name = next(iter(fake.remote_files))
        fake.remote_files[name] += b"tampered"
        with (
            mock.patch.object(subject, "_validate_payload", return_value=fake.prepared),
            self.assertRaisesRegex(subject.ReleaseError, "published asset bytes differ"),
        ):
            subject._verify_downloaded_bytes(REPO, fake.prepared)

    def test_post_publish_verification_detects_tampering_without_repair(self) -> None:
        for mode in ("notes", "bytes", "assets"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory():
                fake = self.fake()
                def corrupt(fake: FakeGitHub = fake, mode: str = mode) -> None:
                    assert fake.release is not None
                    if mode == "notes":
                        fake.release["body"] = "corrupted"
                    elif mode == "bytes":
                        name = next(iter(fake.remote_files))
                        fake.remote_files[name] += b"corrupted"
                    else:
                        fake.remote_files["extra"] = b"extra"
                fake.after_create = corrupt
                with self.assertRaises(subject.ReleaseError):
                    subject.finalize(REPO, fake.prepared, publish=True)
                self.assertEqual(fake.create_count, 1)
                self.assertEqual(fake.list_count, 3)
                self.assertForbiddenCommandsAbsent(fake)

    def test_existing_release_paths_never_invoke_repair_commands(self) -> None:
        for publish in (False, True):
            for mode in ("exact", "draft", "notes", "bytes", "revision"):
                with self.subTest(publish=publish, mode=mode), tempfile.TemporaryDirectory():
                    fake = self.fake()
                    fake.exist()
                    assert fake.release is not None
                    if mode == "draft":
                        fake.release["draft"] = True
                    elif mode == "notes":
                        fake.release["body"] = "wrong"
                    elif mode == "bytes":
                        name = next(iter(fake.remote_files))
                        fake.remote_files[name] = b"wrong"
                    elif mode == "revision":
                        fake.tag_revision = "c" * 40
                    if mode == "exact":
                        subject.finalize(REPO, fake.prepared, publish=publish)
                    else:
                        with self.assertRaises(subject.ReleaseError):
                            subject.finalize(REPO, fake.prepared, publish=publish)
                    self.assertEqual(fake.create_count, 0)
                    self.assertForbiddenCommandsAbsent(fake)


if __name__ == "__main__":
    unittest.main()
