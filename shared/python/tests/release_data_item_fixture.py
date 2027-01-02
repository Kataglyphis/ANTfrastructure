#!/usr/bin/env python3
"""Disposable data-item checkouts and payloads; no test uses a real producer release."""

from __future__ import annotations

import hashlib
import io
import json
import subprocess
import sys
import tarfile
import tempfile
import unittest
from collections.abc import Callable
from pathlib import Path
from typing import Any
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import release_data_item as subject

SHA = "a" * 40
TAG_OBJECT = "b" * 40


def write_json(path: Path, value: dict[str, Any]) -> None:
    """Write the line-ended JSON layout used by the producers."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


def read_json(path: Path) -> dict[str, Any]:
    """Read a fixture's mutable metadata."""
    value = json.loads(path.read_text(encoding="utf-8"))
    assert isinstance(value, dict)
    return value


def add_archive_entry(archive: tarfile.TarFile, name: str, content: bytes | None) -> None:
    """Add one regular file or directory to an in-memory fixture archive."""
    entry = tarfile.TarInfo(name)
    entry.mtime = 0
    if content is None:
        entry.type = tarfile.DIRTYPE
        entry.mode = 0o755
        archive.addfile(entry)
    else:
        entry.type = tarfile.REGTYPE
        entry.mode = 0o644
        entry.size = len(content)
        archive.addfile(entry, io.BytesIO(content))


def open_archive(output: io.BytesIO, compression: str) -> tarfile.TarFile:
    """Open a fixture archive with a literal, type-checkable compression mode."""
    if compression == "gz":
        return tarfile.open(fileobj=output, mode="w:gz")
    if compression == "xz":
        return tarfile.open(fileobj=output, mode="w:xz")
    raise ValueError(f"unsupported fixture compression: {compression}")


def archive_bytes(entries: list[tuple[str, bytes | None]], compression: str) -> bytes:
    """Build a small tar in memory; None denotes a directory."""
    output = io.BytesIO()
    with open_archive(output, compression) as archive:
        for name, content in entries:
            add_archive_entry(archive, name, content)
    return output.getvalue()


def contract_entries() -> list[tuple[str, bytes | None]]:
    """Build the complete project and fixture contract from revision sources."""
    return [
        ("LICENSE", b"project license\n"),
        ("NOTICE", b"project notice\n"),
        ("contracts", None),
        ("contracts/inference-v1.json", b"{}\n"),
        ("contracts/fixtures", None),
        ("contracts/fixtures/LICENSE", b"fixture license\n"),
        ("contracts/fixtures/NOTICE", b"fixture notice\n"),
        ("contracts/fixtures/two_cats.jpg", b"fixture image"),
    ]


def rebuild_sums(payload: Path) -> None:
    """Hash the current fixture files after an intentional mutation."""
    sums = payload / "SHA256SUMS"
    if sums.exists():
        sums.unlink()
    rows = []
    for path in sorted(payload.iterdir(), key=lambda item: item.name):
        if path.is_file():
            rows.append(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n")
    sums.write_text("".join(rows), encoding="ascii", newline="\n")


def attribution(spec: dict[str, Any]) -> bytes:
    """Use the current AssetANT credit layout in archive fixtures."""
    lines = [
        f"{spec['name']}: {spec['summary']}",
        "",
        f"License:     {spec['license']}",
        f"Attribution: {spec['attribution']}",
        "Origin:      unknown",
    ]
    if spec["notes"]:
        lines.append(f"Notes:       {spec['notes']}")
    lines.extend(["", "Packed by AssetANT (fixture)"])
    return ("\n".join(lines) + "\n").encode()


class Fixture:
    """One mutable checkout and its exact payload."""

    def __init__(self, root: Path, kind: str, variant: str, name: str = "demo", version: int = 1) -> None:
        self.root = root
        self.kind = kind
        self.variant = variant
        self.name = name
        self.version = version
        self.payload = root / "payload"
        self.spec_path = root / ("models" if kind == "model" else "assets") / name / ("model.json" if kind == "model" else "asset.json")
        if kind == "model":
            self._model()
        else:
            self._asset()

    @property
    def tag(self) -> str:
        """The fixture's strict immutable tag."""
        return f"{self.name}-v{self.version}"

    def item(self, tag: str | None = None, revision: str = SHA) -> subject.Item:
        """Load this fixture through the real local identity layer."""
        return subject.load_item(self.kind, self.root, tag or self.tag, revision)

    def prepare(self) -> subject.Prepared:
        """Run every local payload check."""
        return subject.prepare_payload(self.item(), self.payload)

    def update_spec(self, change: Callable[[dict[str, Any]], None]) -> None:
        """Mutate checkout metadata, refresh its payload copy, and re-hash the fixture."""
        spec = read_json(self.spec_path)
        change(spec)
        write_json(self.spec_path, spec)
        suffix = "model.json" if self.kind == "model" else "asset.json"
        (self.payload / f"{self.name}.{suffix}").write_bytes(self.spec_path.read_bytes())
        rebuild_sums(self.payload)

    def replace_contract(self, content: bytes) -> None:
        """Replace only the contract and its checksum row."""
        (self.payload / f"{self.name}.contract.tar.gz").write_bytes(content)
        rebuild_sums(self.payload)

    def replace_asset_archive(self, content: bytes) -> None:
        """Replace an archive and move its pin, isolating archive safety from hash pinning."""
        archive = self.payload / f"{self.name}.tar.xz"
        archive.write_bytes(content)
        self.update_spec(lambda spec: spec.__setitem__("sha256", hashlib.sha256(content).hexdigest()))

    def _model(self) -> None:
        model = self.spec_path.parent
        model.mkdir(parents=True)
        (self.root / "contracts/fixtures").mkdir(parents=True)
        texts = {
            self.root / "LICENSE": b"project license\n",
            self.root / "NOTICE": b"project notice\n",
            self.root / "contracts/fixtures/LICENSE": b"fixture license\n",
            self.root / "contracts/fixtures/NOTICE": b"fixture notice\n",
            self.root / "contracts/inference-v1.json": b"{}\n",
            self.root / "contracts/fixtures/two_cats.jpg": b"fixture image",
            model / "LICENSE": b"model license\n",
            model / "NOTICE": b"model notice\n",
        }
        for path, content in texts.items():
            path.write_bytes(content)
        checkpoint = b"upstream checkpoint bytes\n"
        spec: dict[str, Any] = {
            "name": self.name,
            "file": f"{self.name}.onnx" if self.variant == "detector" else f"{self.name}-cpu.tar.xz",
            "summary": f"A disposable {'GenAI' if self.variant == 'genai' else self.variant} summary.",
            "license": "Apache-2.0",
            "license_obligations": ["Display the model credit."],
            "upstream": {
                "commit": SHA,
                "checkpoint": {"file": "upstream.pth", "sha256": hashlib.sha256(checkpoint).hexdigest()},
            },
        }
        if self.variant == "genai":
            spec["kind"] = "text-generation"
            spec["release"] = self.version
            spec["package"] = {"name": "disposable-model"}
        elif self.variant in ("embedding", "recognition"):
            spec["kind"] = f"text-{self.variant}"
            spec["release"] = self.version
        write_json(self.spec_path, spec)
        contract = archive_bytes(contract_entries(), "gz")
        self.payload.mkdir()
        (self.payload / spec["file"]).write_bytes(b"transformed model bytes\n")
        if self.variant == "detector":
            (self.payload / "upstream.pth").write_bytes(checkpoint)
        elif self.variant == "genai":
            release = spec["release"]
            package = spec["package"]["name"]
            for name in (
                f"{package}_{release}_all.deb",
                f"{package}-{release}-x86_64.flatpak",
                f"{package}-{release}-aarch64.flatpak",
            ):
                (self.payload / name).write_bytes(name.encode() + b"\n")
        for name, source in (
            (f"{self.name}.LICENSE", model / "LICENSE"),
            (f"{self.name}.NOTICE", model / "NOTICE"),
            (f"{self.name}.model.json", self.spec_path),
        ):
            (self.payload / name).write_bytes(source.read_bytes())
        (self.payload / f"{self.name}.contract.tar.gz").write_bytes(contract)
        rebuild_sums(self.payload)

    def _asset(self) -> None:
        asset = self.spec_path.parent
        (asset / "licenses/nested").mkdir(parents=True)
        (asset / "licenses/MIT.txt").write_bytes(b"asset license text\n")
        (asset / "licenses/nested/NOTICE").write_bytes(b"nested asset notice\n")
        spec: dict[str, Any] = {
            "name": self.name,
            "version": self.version,
            "file": f"{self.name}.tar.xz",
            "sha256": "0" * 64,
            "summary": "A disposable asset summary.",
            "license": "CC0-1.0",
            "attribution": "Disposable Author",
            "notes": "Disposable release notes.",
            "source": None,
        }
        packed = archive_bytes(
            [
                (self.name, None),
                (f"{self.name}/ATTRIBUTION.txt", attribution(spec)),
                (f"{self.name}/scene.obj", b"scene bytes\n"),
                (f"{self.name}/LICENSES", None),
                (f"{self.name}/LICENSES/MIT.txt", b"asset license text\n"),
                (f"{self.name}/LICENSES/nested", None),
                (f"{self.name}/LICENSES/nested/NOTICE", b"nested asset notice\n"),
            ],
            "xz",
        )
        spec["sha256"] = hashlib.sha256(packed).hexdigest()
        write_json(self.spec_path, spec)
        self.payload.mkdir()
        (self.payload / spec["file"]).write_bytes(packed)
        (self.payload / f"{self.name}.asset.json").write_bytes(self.spec_path.read_bytes())
        rebuild_sums(self.payload)


class GitFixture:
    """A real disposable Git checkout with deterministic local commit helpers."""

    def __init__(self, root: Path, kind: str = "model", variant: str = "detector") -> None:
        self.fixture = Fixture(root, kind, variant)
        self.git("init", "-q")
        self.git("config", "user.name", "Disposable Test")
        self.git("config", "user.email", "disposable@example.invalid")
        self.git("config", "commit.gpgsign", "false")
        self.git("config", "core.hooksPath", str(root / "no-hooks"))
        self.git("config", "core.autocrlf", "false")
        self.commit("disposable fixture")

    def git_bytes(self, *arguments: str, input_bytes: bytes | None = None) -> bytes:
        """Return exact local Git bytes, including any active replacement view."""
        result = subprocess.run(
            ["git", "-C", str(self.fixture.root), *arguments],
            input=input_bytes,
            check=True,
            capture_output=True,
        )
        return result.stdout

    def git(self, *arguments: str, input_bytes: bytes | None = None) -> str:
        """Run one local Git command without hooks, signing or network access."""
        return self.git_bytes(*arguments, input_bytes=input_bytes).decode("utf-8").strip()

    @property
    def revision(self) -> str:
        """Return the currently checked-out full commit ID."""
        return self.git("rev-parse", "HEAD")

    def commit_staged(self, message: str) -> str:
        """Commit the index without refreshing it from the working tree."""
        self.git("commit", "-q", "-m", message)
        return self.revision

    def commit(self, message: str) -> str:
        """Stage every disposable fixture change and commit it locally."""
        self.git("add", "--", ".")
        return self.commit_staged(message)

    def item(self) -> subject.Item:
        """Load identity from this checkout's actual HEAD."""
        return self.fixture.item(revision=self.revision)

    def prepare(self) -> subject.Prepared:
        """Prepare this checkout's payload against its actual HEAD."""
        return subject.prepare_payload(self.item(), self.fixture.payload)

    def arguments(self) -> list[str]:
        """Return the common real-CLI identity arguments."""
        return [
            "--kind", self.fixture.kind, "--root", str(self.fixture.root),
            "--tag", self.fixture.tag, "--revision", self.revision,
        ]

    def symlink_blob(self, relative: Path, target: str = "missing-target") -> None:
        """Commit mode 120000 while leaving a regular working-tree file in place."""
        oid = self.git("hash-object", "-w", "--stdin", input_bytes=target.encode())
        self.git("update-index", "--add", "--cacheinfo", f"120000,{oid},{relative.as_posix()}")
        self.commit_staged("disposable symlink blob")


def working_revision_bytes(root: Path, revision: str, relative: Path) -> bytes:
    """Emulate revision reads for fast units; real Git tests exercise the actual probe."""
    path = root / relative
    if path.is_symlink() or not path.is_file():
        raise subject.ReleaseError(f"source is not a regular revision blob: {relative}")
    return path.read_bytes()


def working_revision_entries(root: Path, revision: str, relative: Path, recursive: bool = False) -> list[Any]:
    """Emulate Git tree entries while retaining working-tree link failures in units."""
    base = root / relative
    if base.is_symlink():
        raise subject.ReleaseError(f"source link is forbidden: {relative}")
    if not base.exists():
        if recursive:
            return []
        raise subject.ReleaseError(f"source is absent: {relative}")
    if not recursive and base.is_dir():
        return [subject.RevisionEntry(relative, "040000", SHA)]
    paths = list(base.rglob("*")) if recursive and base.is_dir() else [base]
    entries = []
    for path in paths:
        if path.is_symlink():
            raise subject.ReleaseError(f"source link is forbidden: {path}")
        if path.is_dir():
            continue
        if not path.is_file():
            raise subject.ReleaseError(f"source is not regular: {path}")
        entries.append(subject.RevisionEntry(path.relative_to(root), "100644", SHA))
    return entries


class FixtureTest(unittest.TestCase):
    """Fast fixtures mock Git probes; disposable real-Git tests cover their security."""

    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="data-item-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name) / "checkout"
        patches = (
            mock.patch.object(subject, "checked_head", return_value=None),
            mock.patch.object(subject, "read_revision_bytes", side_effect=working_revision_bytes),
            mock.patch.object(subject, "revision_entries", side_effect=working_revision_entries),
        )
        for patcher in patches:
            patcher.start()
            self.addCleanup(patcher.stop)

    def fixture(self, kind: str = "model", variant: str = "detector", name: str = "demo", version: int = 1) -> Fixture:
        """Build one fresh disposable item below this test's temporary directory."""
        return Fixture(self.root, kind, variant, name, version)

    def assertInvalid(self, fixture: Fixture, match: str = "") -> None:
        """Require local preparation to reject a mutated fixture."""
        with self.assertRaisesRegex(subject.ReleaseError, match):
            fixture.prepare()
