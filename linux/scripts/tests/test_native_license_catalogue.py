#!/usr/bin/env python3
"""The license catalogue the packages share: its own rules, its readers and the check of a repository's inventories."""

from __future__ import annotations

import collections
import contextlib
import hashlib
import io
import json
import re
import sys
import tempfile
import unittest
from pathlib import Path
from typing import TYPE_CHECKING, Any
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path[:0] = [str(ROOT / "linux/scripts/06-packaging"), str(ROOT / "linux/scripts"), str(ROOT / "docs/scripts")]
import license_obligations
import third_party_notices_tree as tree
import verify_native_licenses
from third_party_notices_catalogue import (
    CATALOGUE,
    Catalogue,
    inventory_rows,
    main,
    names_version,
    packaged_name,
)
from third_party_notices_core import SOURCE_LICENSE, NoticeError, read_env_file

if TYPE_CHECKING:
    from collections.abc import Iterator

PINS = ("versions.env", "tool-pins.env")
PLATFORMS = {"linux", "windows", "android", "windows-python", "web"}
FONTS = "linux/scripts/05-frameworks/flutter/fallback-fonts.lock"
FFMPEG = "linux/scripts/03-media/build/ffmpeg"
CODECS = "windows/scripts/build/Build-FfmpegCodecs.ps1"
GSTREAMER = "windows/scripts/build/Build-GstreamerFromSource.ps1"
# What Pythons built outside this repository link in: CPython's Windows build, and the one for Linux that uv installs.
PYTHONS = {("cpython", "windows-python", name) for name in ("bzip2", "mpdecimal", "xz", "zlib-ng", "zstd")} | {
    ("cpython", "linux", name) for name in ("bzip2", "expat", "libedit", "libffi", "libuuid", "mpdecimal", "ncurses", "openssl", "sqlite", "xz",
                                            "zlib", "zstd", "berkeley-db")} | {
    ("tcl", "linux", "libtommath"), ("tcl", "linux", "zlib"), ("tk", "linux", "libx11"), ("tk", "linux", "libxau"), ("tk", "linux", "libxcb")}
MAIL = re.compile(r"[\w.+-]+@[\w-]+\.\w+")
TITLE = re.compile(r"(GNU (?:LESSER |LIBRARY )?GENERAL|M(?:OZILLA|ozilla)) (?:PUBLIC LICENSE|Public License)\s+Version (\d(?:\.\d)?)")
FAMILY = {"GNU GENERAL": "GPL", "MOZILLA": "MPL", "Mozilla": "MPL"}
# Words that the notice of a well-known license holds, without punctuation and comment marks.
GRANTS = {
    r"(MIT|X11|ICU|Unicode)(?!-(open|CMU|Modern))": "permission is hereby granted free of charge",
    r"MIT-(open-group|CMU)|HPND|ISC|0BSD": "permission to use copy modify",
    r"BSD-|Sleepycat": "redistribution and use in source and binary forms",
    r"Apache-": "apache license",
    r"BSL-": "boost software license",
    r"Zlib": "the origin of this software must not be misrepresented",
    r"CC0-": "cc0",
    r"CC-BY-": "creative commons",
    r"CDLA-": "community data license agreement",
    r"OFL-": "sil open font license",
    r"LicenseRef-Intel-Simplified": "intel simplified software license",
}
# A part's description names the platforms that build it, if not all do.
PLACES = {"Linux": {"linux"}, "Ubuntu": {"linux"}, "Windows": {"windows", "windows-python"}, "Android": {"android"}}


def license_ids(expression: str) -> set[str]:
    """The license and exception ids of an SPDX expression."""
    return set(re.findall(r"[\w.+-]+", expression)) - {"AND", "OR", "WITH"}


def plain_words(data: bytes) -> str:
    """A text's words in lower case, so that line breaks and comment marks do not matter."""
    return " ".join(re.findall(r"[a-z0-9]+", data.decode("utf-8", "replace").lower()))


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def run_check(inventory: Path, rows: tuple[dict, ...], *options: str) -> tuple[int, str]:
    """verify_native_licenses.py over an inventory of these rows: its exit code and its messages."""
    inventory.write_text(json.dumps({"components": rows}), encoding="utf-8")
    said = io.StringIO()
    with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
        code = verify_native_licenses.main([str(inventory), *options])
    return code, said.getvalue()


class Shipped(unittest.TestCase):
    """The catalogue in this repository."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.data = json.loads(CATALOGUE.read_text(encoding="utf-8"))
        cls.catalogue = Catalogue()

    def evidence(self) -> list[tuple[str, dict]]:
        return [(row["id"], proof) for row in self.data["components"] for proof in row.get("evidence", [])]

    def test_every_stored_text_is_pinned_and_belongs_to_a_component(self) -> None:
        folder = self.catalogue.folder
        stored = {path.relative_to(folder).as_posix() for path in folder.rglob("*") if path.is_file()}
        self.assertEqual(stored, set(self.data["texts"]))
        for path in stored:
            with self.subTest(path):
                self.catalogue.read(path)
        self.assertEqual({path for _, proof in self.evidence() for path in proof.get("texts", [])}, stored)

    def test_a_component_s_own_text_is_the_upstream_file_or_the_lines_named(self) -> None:
        for ident, proof in self.evidence():
            for path in proof.get("texts", []):
                if not path.startswith("standard/"):
                    with self.subTest(path):
                        self.assertTrue(path.startswith(f"{ident}/"))
                        if "lines" in proof:
                            first, last = map(int, proof["lines"].split("-"))
                            self.assertEqual(self.catalogue.read(path).count(b"\n"), last - first + 1)
                        else:
                            self.assertEqual(self.data["texts"][path], proof["sha256"])

    def test_ids_are_unique_and_every_component_has_evidence_or_a_notice(self) -> None:
        ids = [row["id"] for row in self.data["components"]]
        self.assertEqual(ids, sorted(set(ids)))
        for row in self.data["components"]:
            with self.subTest(row["id"]):
                self.assertTrue(row["name"] and row["spdx"] and row["url"].startswith("https://"))
                self.assertTrue(row.get("notice") or any("texts" in proof for proof in row.get("evidence", [])))
                self.assertIsNone(MAIL.search(json.dumps(row.get("copyright", []))))

    def test_a_sleepycat_library_says_where_its_complete_source_and_its_users_source_is(self) -> None:
        for row in self.data["components"]:
            users = [user for user in self.data["components"] if any(held["id"] == row["id"] for held in user.get("holds", []))]
            for ident, proof in self.evidence() if "Sleepycat" in row["spdx"] else []:
                if ident == row["id"] or (ident in {user["id"] for user in users} and "linux" in proof["platforms"]):
                    with self.subTest(row["id"], source_of=ident):
                        self.assertRegex(row["notice"], rf"https://\S*{re.escape(proof['version'])}")

    def test_a_gnu_or_mozilla_component_says_where_the_shipped_version_s_source_is(self) -> None:
        for row in self.data["components"]:
            read = {platform for proof in row.get("evidence", []) for platform in proof["platforms"]}
            if SOURCE_LICENSE.search(row["spdx"]):
                self.assertEqual(set(row.get("sources", {})), read, row["id"])
            for platform, address in row.get("sources", {}).items():
                with self.subTest(row["id"], platform=platform):
                    shipped = self.catalogue.evidence(row["id"], [platform])
                    self.assertTrue(address.startswith("https://"))
                    self.assertTrue(names_version(address, shipped[:1]), address)
                    self.assertNotRegex(address, r"//git\.libcamera\.org", "it ends on a sign-in page")
                    for folder in re.findall(r"ANTfrastructure/tree/develop/(\S+)", address):
                        self.assertTrue(list((ROOT / folder).glob("*.patch")), folder)

    def test_the_licenses_that_ask_for_source_are_those_of_the_obligations(self) -> None:
        asked = {spdx for spdx in license_obligations.OBLIGATIONS if SOURCE_LICENSE.search(spdx)}
        self.assertEqual(asked, license_obligations.SOURCE_REQUIRED - {"LicenseRef-Distro-Bundle"})

    def test_the_parts_name_exactly_the_licenses_of_the_expression(self) -> None:
        for row in self.data["components"]:
            if "parts" in row:
                with self.subTest(row["id"]):
                    named = set().union(*(license_ids(part["spdx"]) for part in row["parts"]))
                    self.assertEqual(named, license_ids(row["spdx"]))
                    stored = {path for proof in row["evidence"] for path in proof.get("texts", [])}
                    self.assertLessEqual({path for part in row["parts"] for path in part.get("texts", [])}, stored)

    def notices(self) -> Iterator[tuple[str, set[str], list[str]]]:
        """Each part outside the GNU and Mozilla licenses, on each platform that builds it: its licenses and its stored texts."""
        for row in self.data["components"]:
            platforms = sorted({platform for proof in row.get("evidence", []) for platform in proof["platforms"]})
            stored = {platform: list(self.catalogue.texts(row["id"], [platform])) for platform in platforms}
            whole = {"what": "", "spdx": row["spdx"], "texts": [path for paths in stored.values() for path in paths]}
            for part in row.get("parts", [whole] if whole["texts"] else []):
                own = {ident for ident in license_ids(part["spdx"]) if not re.match("L?GPL-|MPL-", ident)}
                named = set().union(*(places for word, places in PLACES.items() if word in part["what"]))
                built = sorted(named & set(platforms)) or platforms
                for platform in built if own else []:
                    yield f"{row['id']} on {platform}: {part['what']}", own, [path for path in part.get("texts", []) if path in stored[platform]]

    def test_a_part_outside_the_gnu_and_mozilla_licenses_has_its_notice_on_every_platform(self) -> None:
        for where, own, texts in self.notices():
            said = " ".join(plain_words(self.catalogue.read(path)) for path in texts)
            grants = {words for pattern, words in GRANTS.items() if any(re.match(pattern, ident) for ident in own)}
            with self.subTest(where):
                self.assertTrue(texts, "no stored text")
                self.assertEqual([words for words in sorted(grants) if words not in said], [])

    def test_a_gnu_or_mozilla_license_ships_its_text(self) -> None:
        for row in self.data["components"]:
            for platform in sorted({p for proof in row.get("evidence", []) for p in proof["platforms"]}):
                texts = (self.catalogue.read(path).decode("utf-8", "replace") for path in self.catalogue.texts(row["id"], [platform]))
                shipped = [(FAMILY.get(title, "LGPL"), float(version)) for title, version in TITLE.findall("\n".join(texts))]
                for family, version, later in re.findall(r"\b(L?GPL|MPL)-(\d\.\d)(-or-later)?", row["spdx"]):
                    with self.subTest(row["id"], platform=platform, license=f"{family}-{version}{later}"):
                        self.assertTrue(any(name == family and (own == float(version) or later and own > float(version))
                                            for name, own in shipped))

    def test_the_choice_between_two_licenses_is_said_and_both_texts_ship(self) -> None:
        self.assertIn("LGPL-2.1-only OR MPL-1.1", self.catalogue.component("libnice")["spdx"])
        self.assertIn("under the GNU Lesser General Public License, version 2.1.", self.catalogue.notice("libnice"))
        for platform in ("linux", "windows"):
            texts = self.catalogue.texts("libnice", [platform])
            self.assertLessEqual({"standard/LGPL-2.1.txt", "standard/MPL-1.1.txt"}, set(texts))

    def test_each_evidence_row_names_its_platforms_version_and_file(self) -> None:
        for ident, proof in self.evidence():
            with self.subTest(ident, url=proof["url"]):
                self.assertTrue(proof["platforms"] and set(proof["platforms"]) <= PLATFORMS)
                self.assertTrue(proof["version"] and proof["url"].startswith("https://"))
                self.assertRegex(proof["sha256"], r"^[0-9a-f]{64}$")
                self.assertTrue(proof.get("texts") or proof.get("states"))

    def test_no_two_texts_of_a_platform_share_a_packaged_name(self) -> None:
        for row in self.data["components"]:
            for platform in {p for proof in row.get("evidence", []) for p in proof["platforms"]}:
                names = collections.Counter(map(packaged_name, self.catalogue.texts(row["id"], [platform])))
                self.assertEqual([name for name, count in names.items() if count > 1], [], row["id"])

    def test_the_held_components_are_those_that_the_builds_link_statically(self) -> None:
        linux = {path.stem.removeprefix("build-") for path in (ROOT / FFMPEG).glob("build-*.sh")
                 if "-DBUILD_SHARED_LIBS=OFF" in path.read_text(encoding="utf-8")}
        codecs = re.findall(r"New-CodecComponent -Name '([^']+)'", (ROOT / CODECS).read_text(encoding="utf-8"))
        wraps = re.findall(r"'-D(\w+):default_library=static'", (ROOT / GSTREAMER).read_text(encoding="utf-8"))
        built = {("ffmpeg", "linux", name) for name in linux} | {("ffmpeg", "windows", name) for name in codecs}
        built |= {("gstreamer", "windows", {"vpx": "libvpx"}.get(name, name)) for name in wraps}
        held = {(row["id"], platform, part["id"]) for row in self.data["components"]
                for part in row.get("holds", []) for platform in part["platforms"]}
        self.assertEqual(held, built | PYTHONS)
        for _, platform, ident in held:
            with self.subTest(ident, platform=platform):
                self.assertTrue(self.catalogue.texts(ident, [platform]))
                self.assertNotIn("holds", self.catalogue.component(ident))

    def test_the_licenses_were_read_at_the_pinned_versions(self) -> None:
        pinned: dict[str, str] = {}
        for name in PINS:
            pinned |= read_env_file(ROOT / "linux/scripts/01-core" / name)
        moved = {key: f"{value} -> {pinned.get(key)}" for key, value in self.data["pins"].items() if pinned.get(key) != value}
        self.assertEqual(moved, {}, "read the license files of the new version, then update shared/licenses/"
                         "native-components.json: docs/native-license-catalogue.md#when-a-pinned-version-moves")

    def test_each_pin_is_the_version_of_every_file_read_from_its_repository(self) -> None:
        repository = re.compile(r"https://(?:raw\.githubusercontent\.com/[^/]+/[^/]+|gitlab\.[^/]+/.+?(?=/-/)|.*(?=/))")
        for pin, value in self.data["pins"].items():
            # Ubuntu's release stands for its libraries, whose own versions the evidence has.
            if pin == "UBUNTU_VERSION":
                continue
            said = re.compile(rf"(?<![\d.]){re.escape(value.removesuffix('-meson').lstrip('nv'))}(?!\.?\d)")
            sources: set[tuple[str, str, str]] = set()
            others: dict[str, set[tuple[str, str, str]]] = {}
            for ident, proof in self.evidence():
                found = repository.match(proof["url"])
                self.assertIsNotNone(found, proof["url"])
                keys = {(ident, found[0] if found else "", platform) for platform in proof["platforms"]}
                if said.search(" ".join((proof["version"], proof["url"], proof.get("archive_sha256", "")))):
                    sources |= keys
                else:
                    others.setdefault(proof["url"], set()).update(keys)
            with self.subTest(pin):
                self.assertTrue(sources, "no file was read at this version")
                self.assertEqual([url for url, keys in others.items() if keys & sources], [])

    def test_the_fallback_fonts_are_the_ones_that_a_web_build_fetches(self) -> None:
        lock = (ROOT / FONTS).read_text(encoding="utf-8")
        family = re.compile(r"https://fonts\.gstatic\.com/s/([^/]+/[^/]+)/")
        read = [proof for ident, proof in self.evidence() if ident == "noto-fallback-fonts" and family.match(proof["url"])]
        self.assertEqual({family.findall(proof["url"])[0] for proof in read}, set(family.findall(lock)),
                         "the lock moved: docs/native-license-catalogue.md#when-a-pinned-version-moves")
        for proof in read:
            self.assertIn(proof["sha256"], lock)


class RepositoryCheck(unittest.TestCase):
    """verify_native_licenses.py over a small repository, against the shipped catalogue."""

    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name)
        (self.base / "texts").mkdir()
        (self.base / "texts/own.txt").write_text("A license that no shared component has.\n", encoding="utf-8")

    def check(self, *rows: dict, texts: str = "texts") -> tuple[int, str]:
        """The exit code and the messages for an inventory of these rows."""
        return run_check(self.base / "native.json", rows, "--texts", str(self.base / texts))

    def test_an_inventory_of_ids_and_of_components_of_its_own_passes(self) -> None:
        own = {"id": "demo", "name": "Demo (its engine)", "license": "MIT", "source": "https://example.org"}
        self.assertEqual(self.check({"id": "zlib", "files": ["z*.dll"], "version": "1"}, own),
                         (0, "OK: 1 of 2 native components take their license from the shared catalogue\n"))

    def test_an_answer_the_catalogue_gives_is_found(self) -> None:
        for row, message in (
            ({"id": "zlib", "name": "zlib", "spdx": "Zlib"}, "zlib: leave out name, spdx; the license catalogue answers"),
            ({"id": "zlib", "source": "https://zlib.net"}, "zlib: leave out source; the license catalogue answers"),
            ({"id": "pcre", "name": "PCRE2 (10.47)", "license": "BSD-3-Clause"}, "PCRE2 (10.47): the license catalogue has it as 'pcre2'"),
            ({"name": "XZ Utils", "license": "0BSD"}, "XZ Utils: the license catalogue has it as 'xz'"),
            ({"id": "zlbi", "files": ["z*.dll"]}, "zlbi: the license catalogue has no such component, and the row has no name of its own"),
            ({"id": "zlib", "platforms": "windows"}, "zlib: platforms is no list of names: 'windows'"),
            ({"id": "zlib", "platforms": ["windwos"]}, "zlib: the license catalogue has no evidence for windwos"),
        ):
            with self.subTest(message):
                code, said = self.check(row)
                self.assertEqual(code, 1)
                self.assertIn(message, said)

    def test_a_copy_of_a_shared_text_is_found_whatever_its_line_breaks(self) -> None:
        text = Catalogue().read("standard/MPL-2.0.txt")
        (self.base / "texts/deep").mkdir()
        (self.base / "texts/deep/COPYING").write_bytes(text.replace(b"\n", b"\r\n  "))
        code, said = self.check({"id": "zlib"})
        self.assertEqual(code, 1)
        self.assertIn("texts/deep/COPYING: a copy of the license catalogue's standard/MPL-2.0.txt", said)
        self.assertNotIn("own.txt", said)

    def test_nothing_to_check_is_no_pass(self) -> None:
        (self.base / "empty").mkdir()
        for folder in ("empty", "gone"):
            code, said = self.check({"id": "zlib"}, texts=folder)
            self.assertEqual(code, 1)
            self.assertIn(f"{folder}: no text to check", said)
        self.assertIn("the inventory lists no component", self.check()[1])


class Synthetic(unittest.TestCase):
    """A small catalogue and the readers on top of it."""

    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name)
        self.texts = {"zlib/1.3/LICENSE": b"zlib text\n", "standard/MIT.txt": b"MIT text\n", "ort/LICENSE": b"ort text\n",
                      "codec/COPYING": b"codec text\n"}
        for path, data in self.texts.items():
            (self.base / "texts" / path).parent.mkdir(parents=True, exist_ok=True)
            (self.base / "texts" / path).write_bytes(data)
        self.file = self.base / "catalogue.json"
        proof = {"url": "https://example.org/LICENSE", "sha256": sha256(b"zlib text\n")}
        self.data: dict[str, Any] = {
            "version": 1,
            "texts": {path: sha256(data) for path, data in self.texts.items()},
            "components": [
                {"id": "zlib", "name": "zlib", "spdx": "Zlib", "url": "https://zlib.net/", "source": "https://example.org/zlib",
                 "evidence": [{"platforms": ["windows"], "version": "1.3", **proof, "texts": ["zlib/1.3/LICENSE", "standard/MIT.txt"]},
                              {"platforms": ["windows", "linux", "windows-python"], "version": "1.4", **proof, "states": "Zlib"}]},
                {"id": "ort", "name": "ONNX Runtime", "spdx": "MIT", "url": "https://onnxruntime.ai/", "notice": "Upstream's.",
                 "parts": [{"what": "the library", "spdx": "MIT"}, {"what": "Eigen, linked in", "spdx": "MPL-2.0"}],
                 "holds": [{"id": "codec", "platforms": ["windows"], "binaries": ["onnxruntime*.dll"]}],
                 "evidence": [{"platforms": ["windows"], "version": "v1", **proof, "texts": ["ort/LICENSE"]}]},
                {"id": "crt", "name": "C runtime", "spdx": "LicenseRef-CRT", "url": "https://example.org/", "notice": "Redistributable."},
                {"id": "codec", "name": "Codec", "spdx": "BSD-2-Clause", "url": "https://example.org/codec",
                 "evidence": [{"platforms": ["windows", "linux"], "version": "5", **proof, "texts": ["codec/COPYING"]}]},
            ],
        }
        self.write_catalogue(self.data)

    def write_catalogue(self, data: object) -> None:
        self.file.write_text(json.dumps(data), encoding="utf-8")

    def check(self, *rows: dict) -> tuple[int, str]:
        """The repository check over these rows, against the small catalogue."""
        with mock.patch.object(verify_native_licenses, "Catalogue", lambda: Catalogue(self.file)):
            return run_check(self.base / "native.json", rows)

    def stage(self, *rows: dict, platform: str = "windows") -> tuple[int, str, Path]:
        """Run the tree reader over one tree; the exit code, its messages and the notices folder."""
        root = self.base / "tree"
        (root / "bin").mkdir(parents=True, exist_ok=True)
        for name in ("Demo.exe", "zlib1.dll", "onnxruntime.dll", "crt.dll"):
            (root / "bin" / name).write_bytes(b"MZ")
        for name in ("LICENSE", "ort.txt"):
            (root / name).write_text(f"{name} of the tree\n")
        manifest = self.base / "components.json"
        manifest.write_text(json.dumps({"version": 1, "project_binaries": ["Demo.exe"], "components": rows}))
        messages = io.StringIO()
        with contextlib.redirect_stdout(messages), contextlib.redirect_stderr(messages):
            code = tree.main(["--manifest", str(manifest), "--root", str(root), "--dest", str(root / "licenses"), "--platform", platform,
                              "--repo", str(self.base), "--project", "Demo", "--project-license", "LICENSE",
                              "--catalogue", str(self.file), "--define", "ORT=v2"])
        return code, messages.getvalue(), root / "licenses"

    ROWS = ({"id": "zlib", "binaries": ["zlib1.dll"]}, {"id": "ort", "binaries": ["onnxruntime.dll"]}, {"id": "crt", "binaries": ["crt.dll"]})

    def test_a_row_with_only_an_id_gets_answers_version_and_texts(self) -> None:
        code, messages, notices = self.stage(*self.ROWS)
        self.assertEqual(code, 0, messages)
        listed = (notices / "THIRD-PARTY-NOTICES.txt").read_text()
        for block in (
            ("zlib\n  Version: 1.3\n  License: Zlib\n  Homepage: https://zlib.net/\n  Source: https://example.org/zlib\n"
             "  File: bin/zlib1.dll\n  License text: licenses/third-party/zlib/1.3/LICENSE\n"
             "  License text: licenses/third-party/zlib/MIT.txt\n"),
            ("ONNX Runtime\n  Version: v1\n  License: MIT\n  Homepage: https://onnxruntime.ai/\n"
             "  Notice: Parts: MIT (the library); MPL-2.0 (Eigen, linked in). Upstream's.\n"),
            "C runtime\n  License: LicenseRef-CRT\n  Homepage: https://example.org/\n  Notice: Redistributable.\n  File: bin/crt.dll\n",
        ):
            self.assertIn(block, listed)
        self.assertEqual((notices / "third-party/zlib/1.3/LICENSE").read_bytes(), b"zlib text\n")

    def test_a_row_s_own_version_texts_and_notice(self) -> None:
        for own in ([{"root": "install", "path": "ort.txt"}], {"windows": [{"root": "install", "path": "ort.txt"}], "linux": []}):
            row = {"id": "ort", "binaries": ["onnxruntime.dll"], "version_var": "ORT", "notice": "Ours.", "texts": own}
            code, messages, notices = self.stage(self.ROWS[0], row, self.ROWS[2])
            self.assertEqual(code, 0, messages)
            listed = (notices / "THIRD-PARTY-NOTICES.txt").read_text()
            self.assertIn("  Version: v2\n  License: MIT\n", listed)
            self.assertIn(" Upstream's. Ours.\n  File: bin/onnxruntime.dll\n  License text: ort.txt\n\n", listed)
        self.assertEqual(Catalogue(self.file).complete({"id": "zlib", "version": "9"}, "windows")["version"], "9")

    def test_the_list_gives_the_source_of_the_shipped_version_and_refuses_that_of_another(self) -> None:
        self.data["components"][0]["sources"] = {"windows": "https://example.org/zlib-1.3.tar.gz"}
        self.write_catalogue(self.data)
        zlib, *others = self.ROWS
        code, messages, notices = self.stage(zlib, *others)
        self.assertEqual(code, 0, messages)
        self.assertIn("  Source: https://example.org/zlib-1.3.tar.gz\n", (notices / "THIRD-PARTY-NOTICES.txt").read_text())
        self.assertEqual(Catalogue(self.file).source("zlib", "linux"), "https://example.org/zlib")
        self.assertEqual(self.stage({**zlib, "version": "9"}, *others)[:2], (
            1, ("FAIL: third-party notices: zlib: the license catalogue has the source of 1.3, but the package has 9, "
                "and the row's shipped_sources has no address of it for windows\n")))

    def test_a_row_names_the_source_of_the_version_that_an_older_image_holds(self) -> None:
        self.data["components"][0]["sources"] = {"windows": "https://example.org/zlib-1.3.tar.gz"}
        self.write_catalogue(self.data)
        zlib, *others = self.ROWS
        old = {"1.2.9": {"windows": "https://example.org/zlib-1.2.9.tar.gz"}}
        for version, address in (("1.2.9", "zlib-1.2.9.tar.gz"), ("1.3", "zlib-1.3.tar.gz")):
            with self.subTest(version):
                code, messages, notices = self.stage({**zlib, "version": version, "shipped_sources": old}, *others)
                self.assertEqual(code, 0, messages)
                listed = (notices / "THIRD-PARTY-NOTICES.txt").read_text()
                self.assertIn(f"  Version: {version}\n", listed)
                self.assertIn(f"  Source: https://example.org/{address}\n", listed)
        for wrong in ({"1.2.9": {"linux": "https://example.org/zlib-1.2.9.tar.gz"}}, {"1.2.9": {"windows": "https://example.org/zlib-1.3.tar.gz"}}):
            with self.subTest(wrong):
                code, messages, _ = self.stage({**zlib, "version": "1.2.9", "shipped_sources": wrong}, *others)
                self.assertEqual(code, 1)
                self.assertIn("has no address of it for windows", messages)

    def test_an_address_that_moves_with_the_version_stands_in_sources_alone(self) -> None:
        """shipped_sources replaces that field for an older image, and a notice would keep the recipe's address."""
        for ident, known in Catalogue().components.items():
            with self.subTest(ident):
                self.assertNotRegex(known.get("notice", ""), r"/(?:tree|blob|commit)/[0-9a-f]{40}")

    def test_a_gnu_component_without_the_exact_source_stops_the_package(self) -> None:
        zlib = self.data["components"][0]
        zlib["spdx"] = "LGPL-2.1-only"
        for exact in (None, "https://example.org/zlib-1.2.tar.gz", "https://example.org/zlib-1.3.1.tar.gz", "https://example.org/zlib-11.3.tar.gz"):
            zlib["sources"] = {"windows": exact} if exact else {}
            self.write_catalogue(self.data)
            with self.subTest(exact):
                code, messages, _ = self.stage(*self.ROWS)
                said = ("FAIL: third-party notices: zlib: the license catalogue names no source of the version "
                        f"on windows: {exact or 'no address'}\n")
                self.assertEqual((code, messages), (1, said))
        zlib["sources"] = {"windows": "https://example.org/zlib-1.3.tar.gz"}
        self.write_catalogue(self.data)
        self.assertEqual(self.stage(*self.ROWS)[0], 0)

    def test_a_row_with_texts_of_its_own_names_the_catalogue_s_that_it_still_needs(self) -> None:
        row = {"id": "ort", "binaries": ["onnxruntime.dll"], "texts": [{"root": "install", "path": "ort.txt"}, {"root": "catalogue", "path": "ort/LICENSE"}]}
        code, messages, notices = self.stage(self.ROWS[0], row, self.ROWS[2])
        self.assertEqual(code, 0, messages)
        self.assertIn("  License text: ort.txt\n  License text: licenses/third-party/ort/LICENSE\n", (notices / "THIRD-PARTY-NOTICES.txt").read_text())

    def test_a_component_linked_into_a_file_is_listed_with_that_file(self) -> None:
        zlib, _, _ = self.ROWS
        both = {"id": "ort", "binaries": ["onnxruntime.dll", "crt.dll"]}
        for rows, version in (((zlib, both), "5"), ((zlib, both, {"id": "codec", "version": "6"}), "6")):
            code, messages, notices = self.stage(*rows)
            self.assertEqual(code, 0, messages)
            self.assertIn(f"Codec\n  Version: {version}\n  License: BSD-2-Clause\n  Homepage: https://example.org/codec\n"
                          "  File: bin/onnxruntime.dll\n  License text: licenses/third-party/codec/COPYING\n",
                          (notices / "THIRD-PARTY-NOTICES.txt").read_text())
        self.assertEqual(Catalogue(self.file).held("ort", ["linux"]), [])

    def test_an_inventory_of_full_rows_does_not_read_the_catalogue(self) -> None:
        self.file.unlink()
        full = {"id": "zlib", "name": "zlib", "spdx": "Zlib", "binaries": ["*.dll"], "notice": "Ours."}
        code, messages, _ = self.stage(full)
        self.assertEqual(code, 0, messages)

    def test_a_full_row_needs_no_catalogue(self) -> None:
        """AccelerANTgine's model test fills the reader by hand, without an inventory file."""
        stager = tree.Stager.__new__(tree.Stager)
        stager.variables, stager.components, stager.platform = {}, {}, "windows"
        self.assertEqual(stager.component({"id": "model", "name": "Model", "spdx": "MIT", "notice": "Ours."}).spdx, "MIT")

    def test_every_reader_refuses_a_wrong_row_with_the_same_words(self) -> None:
        zlib, ort, crt = self.ROWS
        catalogue, dest = Catalogue(self.file), self.base / "licenses"
        for own, message in (
            ({"id": "gone"}, "gone: the license catalogue has no such component, and the row has no name of its own"),
            ({"url": "https://zlib.net"}, "zlib: leave out url; the license catalogue answers"),
            ({"name": "zlib", "spdx": "MIT"}, "zlib: leave out name, spdx; the license catalogue answers"),
            ({"platforms": "windows"}, "zlib: platforms is no list of names: 'windows'"),
            ({"platforms": []}, "zlib: platforms is no list of names: []"),
            ({"platforms": ["windows", "Linux"]}, "zlib: the license catalogue has no evidence for Linux"),
            ({"id": "crt", "platforms": ["Windows"]}, "crt: the license catalogue has no evidence for Windows"),
        ):
            row = {**zlib, "platforms": ["windows"], **own}
            with self.subTest(message):
                with self.assertRaises(NoticeError) as refused:
                    catalogue.stage([{**ort, "platforms": ["windows"]}, row], ["windows"], dest)
                self.assertEqual(str(refused.exception), message)
                self.assertFalse(dest.exists())
                others = [other for other in (ort, crt) if other["id"] != row["id"]]
                self.assertEqual(self.stage(row, *others)[:2], (1, f"FAIL: third-party notices: {message}\n"))
                inventory = (self.base / "native.json").as_posix()
                self.assertEqual(self.check(row, *others), (1, f"FAIL: native licenses: {inventory}: {message}\n"))

    def test_the_tree_reader_refuses_a_row_without_its_key_and_a_changed_text(self) -> None:
        zlib, ort, crt = self.ROWS
        for own in ({"spdx": "Zlib"}, {"id": ""}):
            code, messages, _ = self.stage({**zlib, **own}, ort, crt)
            self.assertEqual(code, 1)
            self.assertIn("component needs id, name and spdx", messages)
        (self.base / "texts/ort/LICENSE").write_bytes(b"ort text\r\n")
        code, messages, _ = self.stage(*self.ROWS)
        self.assertEqual(code, 1)
        self.assertIn("ort/LICENSE: the text does not match its sha256 in the license catalogue", messages)

    def test_a_platform_nobody_has_read_is_refused(self) -> None:
        catalogue = Catalogue(self.file)
        with self.assertRaisesRegex(NoticeError, "^ort: the license catalogue has no evidence for linux$"):
            catalogue.complete({"id": "ort", "texts": [{"root": "repo", "path": "x"}]}, "linux")
        self.assertEqual(catalogue.evidence("crt", ["linux"]), [])
        with self.assertRaisesRegex(NoticeError, "^gone: the license catalogue has no such component$"):
            catalogue.texts("gone", ["windows"])

    def test_texts_name_the_evidence_they_stand_for(self) -> None:
        catalogue = Catalogue(self.file)
        found = catalogue.texts("zlib", ["windows", "linux"])
        self.assertEqual({path: [row["version"] for row in rows] for path, rows in found.items()},
                         {"zlib/1.3/LICENSE": ["1.3"], "standard/MIT.txt": ["1.3"]})
        with self.assertRaisesRegex(NoticeError, "^zlib/LICENSE: the license catalogue has no such text$"):
            catalogue.read("zlib/LICENSE")

    def test_an_inventory_is_json_or_toml_and_never_empty(self) -> None:
        rows = [{"id": "zlib", "platforms": ["windows"]}]
        files = {"a.json": json.dumps({"components": rows}), "a.toml": '[[component]]\nid = "zlib"\nplatforms = ["windows"]\n'}
        for name, text in files.items():
            (self.base / name).write_text(text, encoding="utf-8")
            self.assertEqual(inventory_rows(self.base / name), rows)
        wrong = {"b.json": "{}", "c.json": '{"components": []}', "d.json": "[]", "b.toml": 'title = "none"\n', "e.json": '{"components": ["zlib"]}'}
        for name, text in wrong.items():
            (self.base / name).write_text(text, encoding="utf-8")
            with self.assertRaisesRegex(NoticeError, "is no table$" if name == "e.json" else "the inventory lists no component$"):
                inventory_rows(self.base / name)

    def test_staging_copies_the_texts_of_the_platforms_a_row_ships_on(self) -> None:
        catalogue, dest = Catalogue(self.file), self.base / "licenses"
        rows = [{"id": "zlib", "platforms": ["windows", "linux"]}, {"id": "codec", "platforms": ["linux"]},
                {"id": "own", "name": "Own part", "spdx": "MIT"}, {"id": "crt", "platforms": ["windows"]}]
        written = catalogue.stage(rows, ["windows", "windows-python"], dest)
        self.assertEqual([path.relative_to(dest).as_posix() for path in written], ["zlib/1.3/LICENSE", "zlib/MIT.txt"])
        self.assertEqual({path.relative_to(dest).as_posix(): path.read_bytes() for path in dest.rglob("*") if path.is_file()},
                         {"zlib/1.3/LICENSE": b"zlib text\n", "zlib/MIT.txt": b"MIT text\n"})
        with self.assertRaisesRegex(NoticeError, "^zlib: the row names no platforms$"):
            catalogue.stage([{"id": "zlib"}], ["windows"], dest)

    def test_staging_copies_the_texts_of_what_is_linked_in_and_keeps_the_build_s_own(self) -> None:
        catalogue, dest = Catalogue(self.file), self.base / "licenses"
        rows = [{"id": "ort", "platforms": ["windows"]}]
        written = catalogue.stage(rows, ["windows"], dest)
        self.assertEqual([path.relative_to(dest).as_posix() for path in written], ["ort/LICENSE", "codec/COPYING"])
        self.assertEqual((dest / "codec/COPYING").read_bytes(), b"codec text\n")
        for name in ("ort/LICENSE", "codec/COPYING"):
            (dest / name).write_bytes(b"of the build\n")
        self.assertEqual([path.relative_to(dest).as_posix() for path in catalogue.stage(rows, ["windows"], dest)], ["ort/LICENSE"])
        self.assertEqual((dest / "codec/COPYING").read_bytes(), b"of the build\n")

    def test_the_command_copies_an_inventory_s_texts_and_names_each(self) -> None:
        inventory, dest = self.base / "native.toml", self.base / "out"
        inventory.write_text('[[component]]\nid = "zlib"\nplatforms = ["linux"]\n', encoding="utf-8")
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            self.assertEqual(main([str(inventory), str(dest), "--platform", "linux"]), 0)
        expected = {f"zlib/{packaged_name(path)}" for path in Catalogue().texts("zlib", ["linux"])}
        self.assertEqual(set(said.getvalue().split()), expected)
        self.assertEqual({path.relative_to(dest).as_posix() for path in dest.rglob("*") if path.is_file()}, expected)
        with contextlib.redirect_stderr(said):
            self.assertEqual(main([str(inventory), str(dest), "--platform", "Linux"]), 1)
        self.assertIn("FAIL: license catalogue: Linux: the license catalogue knows no such platform\n", said.getvalue())

    def broken(self) -> list[tuple[Any, str]]:
        """Catalogues that no reader can use, and what each is refused with."""
        zlib = self.data["components"][0]
        proof = zlib["evidence"][0]
        return [
            ([], "the license catalogue needs version 1"),
            ({**self.data, "version": 2}, "the license catalogue needs version 1"),
            ({"version": 1, "texts": self.data["texts"]}, "the license catalogue needs texts and components"),
            ({"version": 1, "components": [zlib]}, "the license catalogue needs texts and components"),
            ({**self.data, "texts": list(self.data["texts"])}, "the license catalogue needs texts and components"),
            ({**self.data, "components": {"zlib": zlib}}, "components is no list"),
            ({**self.data, "components": [{**zlib, "name": "", "spdx": None}]}, "a row of components needs name, spdx: {'id': 'zlib', "),
            ({**self.data, "components": [{**zlib, "parts": [{"spdx": "MIT"}]}]}, "zlib: a row of parts needs what"),
            ({**self.data, "components": [{**zlib, "holds": ["ort"]}]}, "zlib: a row of holds needs id, platforms, binaries"),
            ({**self.data, "components": [{**zlib, "evidence": [{**proof, "platforms": []}]}]}, "zlib: a row of evidence needs platforms"),
        ]

    def test_a_broken_catalogue_is_named_and_no_traceback(self) -> None:
        for data, message in self.broken():
            with self.subTest(message):
                self.write_catalogue(data)
                staged, checked = self.stage(*self.ROWS)[:2], self.check(*self.ROWS)
                for (code, messages), reader in ((staged, "third-party notices"), (checked, "native licenses")):
                    self.assertEqual(code, 1)
                    self.assertTrue(messages.startswith(f"FAIL: {reader}: "))
                    self.assertIn(message, messages)
        self.file.write_text("{ no json", encoding="utf-8")
        self.assertIn("the license catalogue is no JSON", self.stage(*self.ROWS)[1])


if __name__ == "__main__":
    unittest.main(verbosity=1)
