#!/usr/bin/env python3
"""Adversarial payload, checksum, metadata-copy and safe-archive tests."""

from __future__ import annotations

import io
import os
import tarfile
import tempfile
import unittest
from collections.abc import Callable
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

from release_data_item_fixture import (
    Fixture,
    FixtureTest,
    add_archive_entry,
    archive_bytes,
    attribution,
    contract_entries,
    open_archive,
    read_json,
    rebuild_sums,
    subject,
)


def asset_entries(fixture: Fixture) -> list[tuple[str, bytes | None]]:
    """A valid asset archive, including both optional license files."""
    name = fixture.name
    return [
        (name, None),
        (f"{name}/ATTRIBUTION.txt", attribution(read_json(fixture.spec_path))),
        (f"{name}/scene.obj", b"scene bytes\n"),
        (f"{name}/LICENSES", None),
        (f"{name}/LICENSES/MIT.txt", b"asset license text\n"),
        (f"{name}/LICENSES/nested", None),
        (f"{name}/LICENSES/nested/NOTICE", b"nested asset notice\n"),
    ]


def special_archive(
    entries: list[tuple[str, bytes | None]], name: str, entry_type: bytes, compression: str
) -> bytes:
    """Add a link or special member to an otherwise valid archive."""
    output = io.BytesIO()
    with open_archive(output, compression) as archive:
        for member, content in entries:
            add_archive_entry(archive, member, content)
        special = tarfile.TarInfo(name)
        special.type = entry_type
        special.linkname = "scene.obj"
        archive.addfile(special)
    return output.getvalue()


class PayloadTest(FixtureTest):
    """Exact file sets and flat-file safety are checked before release notes."""

    def test_every_required_file_is_enforced(self) -> None:
        for kind, variant in (("model", "detector"), ("model", "genai"), ("model", "embedding"), ("asset", "asset")):
            with tempfile.TemporaryDirectory() as temporary:
                original = Fixture(Path(temporary) / "checkout", kind, variant)
                required = subject.expected_names(original.item()) + ["SHA256SUMS"]
            for name in required:
                with self.subTest(kind=kind, variant=variant, name=name), tempfile.TemporaryDirectory() as temporary:
                    fixture = Fixture(Path(temporary) / "checkout", kind, variant)
                    (fixture.payload / name).unlink()
                    self.assertInvalid(fixture, "payload files differ")

    def test_metadata_cannot_reserve_the_checksum_filename(self) -> None:
        fixture = self.fixture()
        fixture.update_spec(lambda spec: spec.__setitem__("file", "SHA256SUMS"))
        with self.assertRaisesRegex(subject.ReleaseError, "reserve SHA256SUMS"):
            subject.expected_names(fixture.item())

    def test_empty_nested_unsafe_and_colliding_payloads_are_rejected(self) -> None:
        fixture = self.fixture()
        empty = fixture.root / "empty"
        empty.mkdir()
        with self.assertRaisesRegex(subject.ReleaseError, "flat|nonempty"):
            subject.prepare_payload(fixture.item(), empty)
        for name in ("nested", "unsafe", "empty-file"):
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temporary:
                case = Fixture(Path(temporary) / "checkout", "model", "detector")
                if name == "nested":
                    (case.payload / "nested").mkdir()
                elif name == "unsafe":
                    (case.payload / "bad name").write_bytes(b"x")
                else:
                    (case.payload / "empty").touch()
                self.assertInvalid(case, "flat|nonempty|regular")

    def test_casefold_collisions_are_rejected_on_case_insensitive_hosts(self) -> None:
        fixture = self.fixture()
        directory = mock.MagicMock()
        directory.is_symlink.return_value = False
        directory.is_dir.return_value = True
        files = []
        for name in ("demo.onnx", "DEMO.ONNX"):
            file = mock.MagicMock()
            file.name = name
            file.is_symlink.return_value = False
            file.is_file.return_value = True
            file.stat.return_value.st_size = 1
            file.__lt__.side_effect = lambda other, current=name: current < other.name
            files.append(file)
        directory.iterdir.return_value = files
        with self.assertRaisesRegex(subject.ReleaseError, "collide"):
            subject.prepare_payload(fixture.item(), directory)

    def test_win32_and_unicode_flat_names_use_the_shared_rules(self) -> None:
        for name in ("CON", "con.txt", "COM1", "LPT9.flatpak", "demo.", "demo:stream", "demo ", "é"):
            with self.subTest(name=name), self.assertRaises(subject.ReleaseError):
                subject.validate_flat_name(name)
        with self.assertRaisesRegex(subject.ReleaseError, "collision"):
            subject.validate_names(["demo", "DEMO"])
        self.assertEqual(subject.name_key("caf\u00e9"), subject.name_key("cafe\u0301"))

    def test_payload_symlinks_are_rejected(self) -> None:
        fixture = self.fixture()
        try:
            os.symlink(fixture.payload / "demo.onnx", fixture.payload / "linked")
        except OSError as error:
            self.skipTest(f"host cannot create the required symlink fixture: {error}")
        self.assertInvalid(fixture, "flat|nonempty|regular|linked")

    def test_checksum_rows_are_strict_and_complete(self) -> None:
        def rows(text: str) -> list[str]:
            return text.splitlines(keepends=True)

        cases: dict[str, Callable[[str], bytes]] = {
            "crlf": lambda text: text.replace("\n", "\r\n").encode(),
            "vertical-tab": lambda text: text.replace("\n", "\v", 1).encode(),
            "form-feed": lambda text: text.replace("\n", "\f", 1).encode(),
            "file-separator": lambda text: text.replace("\n", "\x1c", 1).encode(),
            "group-separator": lambda text: text.replace("\n", "\x1d", 1).encode(),
            "record-separator": lambda text: text.replace("\n", "\x1e", 1).encode(),
            "unit-separator": lambda text: text.replace("\n", "\x1f", 1).encode(),
            "delete": lambda text: text.replace("\n", "\x7f", 1).encode(),
            "no-final-newline": lambda text: text.rstrip("\n").encode(),
            "one-space": lambda text: text.replace("  ", " ", 1).encode(),
            "binary-marker": lambda text: text.replace("  ", " *", 1).encode(),
            "uppercase-hash": lambda text: (text[:64].upper() + text[64:]).encode(),
            "short-hash": lambda text: text[1:].encode(),
            "blank-row": lambda text: ("\n" + text).encode(),
            "duplicate": lambda text: (rows(text)[0] + text).encode(),
            "missing": lambda text: "".join(rows(text)[1:]).encode(),
            "extra": lambda text: (text + "0" * 64 + "  extra\n").encode(),
            "self": lambda text: (text + "0" * 64 + "  SHA256SUMS\n").encode(),
            "nested": lambda text: text.replace("  demo.onnx", "  nested/demo.onnx", 1).encode(),
            "case-duplicate": lambda text: (text + next(row for row in rows(text) if "  demo.onnx\n" in row).replace("demo.onnx", "DEMO.ONNX")).encode(),
            "non-ascii": lambda text: text.encode() + b"\xff\n",
        }
        for name, mutate in cases.items():
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", "detector")
                path = fixture.payload / "SHA256SUMS"
                path.write_bytes(mutate(path.read_text(encoding="ascii")))
                self.assertInvalid(fixture)

    def test_every_detector_file_is_independently_hashed(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            original = Fixture(Path(temporary) / "checkout", "model", "detector")
            names = [path.name for path in original.payload.iterdir() if path.name != "SHA256SUMS"]
        for name in names:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", "detector")
                (fixture.payload / name).write_bytes(b"tampered without updating SHA256SUMS\n")
                self.assertInvalid(fixture, "hash mismatch")

    def test_genai_package_bytes_are_independently_hashed(self) -> None:
        for name in (
            "disposable-model_1_all.deb",
            "disposable-model-1-x86_64.flatpak",
            "disposable-model-1-aarch64.flatpak",
        ):
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", "genai")
                (fixture.payload / name).write_bytes(b"tampered\n")
                self.assertInvalid(fixture, "hash mismatch")

    def test_checkpoint_hash_is_independent_of_checksum_rows(self) -> None:
        fixture = self.fixture()
        (fixture.payload / "upstream.pth").write_bytes(b"different checkpoint\n")
        rebuild_sums(fixture.payload)
        self.assertInvalid(fixture, "checkpoint bytes")

    def test_asset_hash_pin_is_independent_of_checksum_rows(self) -> None:
        fixture = self.fixture(kind="asset", variant="asset")
        archive = fixture.payload / "demo.tar.xz"
        archive.write_bytes(archive.read_bytes() + b"tampering")
        rebuild_sums(fixture.payload)
        self.assertInvalid(fixture, "asset archive hash")

    def test_all_metadata_copies_are_byte_identical(self) -> None:
        for kind, variant, names in (
            ("model", "detector", ("demo.LICENSE", "demo.NOTICE", "demo.model.json")),
            ("model", "genai", ("demo.LICENSE", "demo.NOTICE", "demo.model.json")),
            ("asset", "asset", ("demo.asset.json",)),
        ):
            for name in names:
                with self.subTest(kind=kind, variant=variant, name=name), tempfile.TemporaryDirectory() as temporary:
                    fixture = Fixture(Path(temporary) / "checkout", kind, variant)
                    (fixture.payload / name).write_bytes(b"tampered metadata\n")
                    rebuild_sums(fixture.payload)
                    self.assertInvalid(fixture, "metadata copy")


class ContractTest(FixtureTest):
    """The existing license verifier checks every declared contract text."""

    def test_each_declared_text_can_be_wrong_or_missing(self) -> None:
        declarations = ("LICENSE", "NOTICE", "contracts/fixtures/LICENSE", "contracts/fixtures/NOTICE")
        for name in declarations:
            for mode in ("wrong", "missing"):
                with self.subTest(name=name, mode=mode), tempfile.TemporaryDirectory() as temporary:
                    fixture = Fixture(Path(temporary) / "checkout", "model", "detector")
                    entries = contract_entries()
                    if mode == "wrong":
                        entries = [(member, b"wrong text\n" if member == name else content) for member, content in entries]
                    else:
                        entries = [(member, content) for member, content in entries if member != name]
                    fixture.replace_contract(archive_bytes(entries, "gz"))
                    self.assertInvalid(fixture, "declared texts|contract files differ|contract member differs")

    def test_contract_rejects_traversal_absolute_paths_and_special_entries(self) -> None:
        cases: dict[str, bytes] = {
            "traversal": archive_bytes(contract_entries() + [("../escape", b"x")], "gz"),
            "absolute": archive_bytes(contract_entries() + [("/escape", b"x")], "gz"),
        }
        for entry_type in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.FIFOTYPE, tarfile.CONTTYPE):
            cases[entry_type.decode("ascii")] = special_archive(
                contract_entries(), "contracts/special", entry_type, "gz"
            )
        for name, content in cases.items():
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "model", "detector")
                fixture.replace_contract(content)
                self.assertInvalid(fixture, "unsafe archive|link or special")


class AssetArchiveTest(FixtureTest):
    """Asset tars are inspected in place, never extracted to untrusted paths."""

    def test_traversal_absolute_and_multiple_top_levels_are_rejected(self) -> None:
        cases = ("../escape", "/escape", "other/scene.obj", "demo/../escape", "demo\\escape")
        for member in cases:
            with self.subTest(member=member), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                fixture.replace_asset_archive(archive_bytes(asset_entries(fixture) + [(member, b"x")], "xz"))
                self.assertInvalid(fixture, "unsafe archive|top level")
                self.assertFalse((fixture.root.parent / "escape").exists())

    def test_links_and_special_entries_are_rejected(self) -> None:
        for entry_type in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.FIFOTYPE, tarfile.CHRTYPE, tarfile.BLKTYPE, tarfile.CONTTYPE):
            with self.subTest(entry_type=entry_type), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                content = special_archive(asset_entries(fixture), "demo/special", entry_type, "xz")
                fixture.replace_asset_archive(content)
                self.assertInvalid(fixture, "link or special")

    def test_attribution_must_be_present_with_exact_credit(self) -> None:
        for mode in ("missing", "license", "attribution", "duplicate", "case-collision"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                entries = asset_entries(fixture)
                if mode == "missing":
                    entries = [entry for entry in entries if entry[0] != "demo/ATTRIBUTION.txt"]
                elif mode in ("license", "attribution"):
                    credit = "License: wrong\nAttribution: Disposable Author\n" if mode == "license" else "License: CC0-1.0\nAttribution: wrong\n"
                    entries = [(name, credit.encode() if name == "demo/ATTRIBUTION.txt" else content) for name, content in entries]
                elif mode == "duplicate":
                    entries.append(("demo/ATTRIBUTION.txt", attribution(read_json(fixture.spec_path))))
                else:
                    entries.append(("demo/SCENE.OBJ", b"collision"))
                fixture.replace_asset_archive(archive_bytes(entries, "xz"))
                self.assertInvalid(fixture, "ATTRIBUTION|credit|duplicate|case-colliding")

    def test_optional_license_files_must_be_preserved_byte_for_byte(self) -> None:
        for name in ("demo/LICENSES/MIT.txt", "demo/LICENSES/nested/NOTICE"):
            for mode in ("missing", "wrong"):
                with self.subTest(name=name, mode=mode), tempfile.TemporaryDirectory() as temporary:
                    fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                    entries = asset_entries(fixture)
                    if mode == "missing":
                        entries = [entry for entry in entries if entry[0] != name]
                    else:
                        entries = [(member, b"wrong license\n" if member == name else content) for member, content in entries]
                    fixture.replace_asset_archive(archive_bytes(entries, "xz"))
                    self.assertInvalid(fixture, "preserved license")

    def test_broken_license_directory_symlink_is_rejected(self) -> None:
        fixture = self.fixture(kind="asset", variant="asset")
        licenses = fixture.spec_path.parent / "licenses"
        licenses.rename(fixture.root / "licenses-backup")
        try:
            os.symlink(fixture.root / "missing-license-target", licenses, target_is_directory=True)
        except OSError as error:
            self.skipTest(f"host cannot create the required symlink fixture: {error}")
        self.assertInvalid(fixture, "licenses must be a real directory|source link")

    def test_win32_archive_components_are_rejected_without_extraction(self) -> None:
        members = (
            "demo/scene.obj.",
            "demo/scene.obj ",
            "demo./scene.obj",
            "demo /scene.obj",
            "demo/scene.obj:stream",
            "dem:o/scene.obj",
            "CON/scene.obj",
            "demo/CON",
            "demo/con.txt",
            "demo/COM1",
            "demo/lpt9.tar",
            "demo/AUX.jpg",
            "demo/NUL",
            "demo/CONIN$",
            "demo/CONOUT$.txt",
            "demo/CLOCK$",
        )
        for member in members:
            with self.subTest(member=member), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                content = archive_bytes(asset_entries(fixture) + [(member, b"hostile")], "xz")
                fixture.replace_asset_archive(content)
                self.assertInvalid(fixture, "dot or space|alternate-data|reserved|unsafe")
                self.assertFalse((fixture.root.parent / "scene.obj").exists())

    def test_normalized_archive_paths_are_validated_in_both_forms(self) -> None:
        members = (
            "demo/．．／escape",
            "demo/．/scene.obj",
            "demo/scene.obj：stream",
            "demo/scene.obj．",
            "demo/scene.obj　",
            "demo/COM¹",
            "demo/LPT².txt",
            "demo/ＣＯＮ",
            "／escape",
            "demo＼escape",
        )
        for member in members:
            with self.subTest(member=member), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                content = archive_bytes(asset_entries(fixture) + [(member, b"hostile")], "xz")
                fixture.replace_asset_archive(content)
                self.assertInvalid(fixture, "unsafe|dot or space|alternate-data|reserved|top level|trailing slash")
                self.assertFalse((fixture.root.parent / "escape").exists())

    def test_stable_and_safe_compatibility_unicode_names_are_allowed(self) -> None:
        fixture = self.fixture(kind="asset", variant="asset")
        names = ("demo/café.obj", "demo/東京.obj", "demo/①.obj", "demo/ｏｔｈｅｒ.obj")
        entries = asset_entries(fixture) + [(name, b"stable") for name in names]
        fixture.replace_asset_archive(archive_bytes(entries, "xz"))
        prepared = fixture.prepare()
        prepared.close()
        with tarfile.open(fixture.payload / "demo.tar.xz", mode="r:xz") as archive:
            members = subject.safe_tar_members(archive, "demo")
        for name in names:
            self.assertIn(name, members)

    def test_unicode_normalization_and_casefold_archive_collisions_are_rejected(self) -> None:
        pairs = (
            ("demo/caf\u00e9.obj", "demo/cafe\u0301.obj"),
            ("demo/\uff25.obj", "demo/e.obj"),
            ("demo/scene.obj", "demo/SCENE.OBJ"),
            ("demo/Scene", "demo/scene/child.obj"),
            ("demo/Ｓcene", "demo/scene/child.obj"),
        )
        for first, second in pairs:
            with self.subTest(first=first, second=second), tempfile.TemporaryDirectory() as temporary:
                fixture = Fixture(Path(temporary) / "checkout", "asset", "asset")
                entries = [entry for entry in asset_entries(fixture) if entry[0] != "demo/scene.obj"]
                entries += [(first, b"one"), (second, b"two")]
                fixture.replace_asset_archive(archive_bytes(entries, "xz"))
                self.assertInvalid(fixture, "collision")

    def test_invalid_compression_is_a_controlled_cli_failure(self) -> None:
        fixture = self.fixture(kind="asset", variant="asset")
        fixture.replace_asset_archive(b"not an xz stream")
        errors = io.StringIO()
        arguments = [
            "--kind", "asset", "--root", str(fixture.root), "--tag", fixture.tag,
            "--revision", fixture.item().revision, "--payload", str(fixture.payload), "--local",
        ]
        with redirect_stderr(errors):
            result = subject.main(arguments)
        self.assertEqual(result, 1)
        self.assertIn("Release data item:", errors.getvalue())
        self.assertNotIn("Traceback", errors.getvalue())

    def test_regular_file_with_trailing_slash_is_rejected(self) -> None:
        fixture = self.fixture(kind="asset", variant="asset")
        entries = asset_entries(fixture) + [("demo/odd/", b"not a directory")]
        fixture.replace_asset_archive(archive_bytes(entries, "xz"))
        self.assertInvalid(fixture, "trailing slash|unsafe archive")


if __name__ == "__main__":
    unittest.main()
