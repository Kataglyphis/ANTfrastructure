#!/usr/bin/env python3
"""Test the upload identity that GPU jobs hand over; no GPU, CI service or upload is exercised."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from collections.abc import Mapping
from pathlib import Path
from typing import Any

SCRIPT = Path(__file__).resolve().parents[1] / "gpu_artifact_metadata.py"
# One repository's script, as docs/gpu-artifact-receipts.md shows it.
CONSUMER = f"""
import sys
sys.path.insert(0, {str(SCRIPT.parent)!r})
import gpu_artifact_metadata as metadata
sys.exit(metadata.main(metadata.Contract(
    names=("app-{{vendor}}-linux-{{arch}}.tar.gz", "app-{{vendor}}_*_{{deb}}.deb", "app-{{vendor}}-*-{{machine}}.AppImage"),
    values={{"proof_sha256": "GPU_PROOF"}})))
"""
FILES = ["app_1_amd64.deb", "app-1.tar.gz", "app-1.AppImage"]
NAMED = {
    ("nvidia", "x64"): ["app-nvidia_1_amd64.deb", "app-nvidia-linux-x64.tar.gz", "app-nvidia-1-x86_64.AppImage"],
    ("nvidia", "arm64"): ["app-nvidia_1_arm64.deb", "app-nvidia-linux-arm64.tar.gz", "app-nvidia-1-aarch64.AppImage"],
    ("amd", "x64"): ["app-amd_1_amd64.deb", "app-amd-linux-x64.tar.gz", "app-amd-1-x86_64.AppImage"],
}


class MetadataTest(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.output = self.root / "output"
        self.record = self.root / "record.json"
        self.packages = self.root / "packages"
        self.packages.mkdir()
        self.consumer = self.root / "consumer.py"
        self.consumer.write_text(CONSUMER)
        self.env = {
            **os.environ,
            "GITHUB_OUTPUT": str(self.output),
            "GITHUB_REPOSITORY": "Kataglyphis/Example",
            "GITHUB_SHA": "a" * 40,
            "GITHUB_RUN_ID": "41",
            "GITHUB_RUN_ATTEMPT": "2",
            "GPU_VENDOR": "nvidia",
            "GPU_ARCH": "x64",
            "GPU_ARTIFACT_ID": "59",
            "GPU_ARTIFACT_DIGEST": "sha256:" + "b" * 64,
            "GPU_ARTIFACT_FILES": "\n".join(FILES),
            "GPU_PROOF": "d" * 64,
        }

    def run_tool(
        self, mode: str, path: Path, script: Path, env: Mapping[str, str]
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, "-I", str(script), mode, str(path)],
            env={**self.env, **env},
            capture_output=True,
            text=True,
            check=False,
        )

    def accept(self, mode: str, path: Path, script: Path = SCRIPT, env: Mapping[str, str] = {}) -> str:
        self.output.write_text("")
        result = self.run_tool(mode, path, script, env)
        self.assertEqual(result.returncode, 0, result.stderr)
        return self.output.read_text()

    def refuse(
        self, reason: str, mode: str, path: Path, script: Path = SCRIPT, env: Mapping[str, str] = {}
    ) -> None:
        self.output.write_text("")
        result = self.run_tool(mode, path, script, env)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(reason, result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        self.assertEqual(self.output.read_text(), "", "a refused step has no outputs")

    def test_a_record_resolves_to_the_upload_it_was_made_from(self) -> None:
        self.assertEqual(self.accept("create", self.record), "")
        digest = "sha256:" + "b" * 64
        block = "\n".join(["files<<GPU_PACKAGE_FILES", *sorted(FILES), "GPU_PACKAGE_FILES", ""])
        self.assertEqual(self.accept("resolve", self.record), f"artifact_id=59\nartifact_digest={digest}\n{block}")
        self.refuse("File exists", "create", self.record)

    def test_another_commit_attempt_or_tuple_is_refused(self) -> None:
        self.accept("create", self.record)
        for update in (
            {"GITHUB_REPOSITORY": "Kataglyphis/Other"},
            {"GITHUB_SHA": "c" * 40},
            {"GITHUB_RUN_ID": "42"},
            {"GITHUB_RUN_ATTEMPT": "3"},
            {"GPU_VENDOR": "amd"},
            {"GPU_ARCH": "arm64"},
        ):
            with self.subTest(update=update):
                self.refuse("another commit, run attempt or GPU tuple", "resolve", self.record, env=update)

    def test_a_malformed_job_identity_stops_every_step(self) -> None:
        self.accept("create", self.record)
        for key, value, reason in (
            ("GITHUB_REPOSITORY", "Example", "invalid repository"),
            ("GITHUB_SHA", "a" * 39, "commit SHA"),
            ("GITHUB_RUN_ID", "0", "invalid run_id"),
            ("GITHUB_RUN_ATTEMPT", "02", "invalid run_attempt"),
            ("GPU_VENDOR", "intel", "unsupported GPU"),
        ):
            for mode, path in (("select", self.packages), ("create", self.root / "new"), ("resolve", self.record)):
                with self.subTest(key=key, mode=mode):
                    self.refuse(reason, mode, path, env={key: value})
        self.refuse("unsupported GPU", "create", self.root / "new", env={"GPU_VENDOR": "amd", "GPU_ARCH": "arm64"})
        self.assertFalse((self.root / "new").exists())

    def test_a_changed_record_is_refused(self) -> None:
        self.accept("create", self.record)
        original: dict[str, Any] = json.loads(self.record.read_text())
        for key, value in (
            ("artifact_id", "0"),
            ("artifact_id", 59),
            ("artifact_digest", "f" * 63),
            ("artifact_digest", "sha512:" + "b" * 64),
            ("files", ["../evil.deb", *FILES[1:]]),
            ("files", ["x.deb\nfiles<<BAD", *FILES[1:]]),
            ("files", ["a b.deb", *FILES[1:]]),
            ("files", ["CON.deb", *FILES[1:]]),
            ("files", [FILES[0], FILES[0], FILES[2]]),
            ("files", [*FILES, "app-1.whl"]),
            ("files", FILES[:2]),
            ("files", "\n".join(FILES)),
            ("files", None),
            ("extra", "1"),
        ):
            with self.subTest(key=key, value=value):
                self.record.write_text(json.dumps({**original, key: value}))
                self.refuse("", "resolve", self.record)
        for key in original:
            with self.subTest(missing=key):
                self.record.write_text(json.dumps({k: v for k, v in original.items() if k != key}))
                self.refuse("exactly the expected keys", "resolve", self.record)
        text = json.dumps(original)
        self.record.write_text(text.replace('"run_id"', '"run_id": "41", "run_id"', 1))
        self.refuse("duplicate JSON key: run_id", "resolve", self.record)
        self.record.write_text("[]")
        self.refuse("exactly the expected keys", "resolve", self.record)

    def test_select_names_one_regular_file_per_format(self) -> None:
        for name in FILES:
            (self.packages / name).write_bytes(b"x")
        (self.packages / "notes.txt").write_bytes(b"x")
        listed = self.accept("select", self.packages)
        for name in FILES:
            self.assertIn(f"\n{name}\n", listed)
            self.assertIn(f"\n{self.packages.as_posix()}/{name}\n", listed)
        self.assertNotIn("notes", listed)
        extra = self.packages / "other.deb"
        extra.write_bytes(b"x")
        self.refuse("expected one regular .deb", "select", self.packages)
        extra.unlink()
        first = self.packages / FILES[0]
        first.unlink()
        self.refuse("expected one regular .deb", "select", self.packages)
        first.symlink_to(self.packages / FILES[1])
        self.refuse("expected one regular .deb", "select", self.packages)

    def test_a_repository_states_its_names_and_values_once(self) -> None:
        for (vendor, arch), files in NAMED.items():
            record = self.root / f"{vendor}-{arch}.json"
            env = {"GPU_VENDOR": vendor, "GPU_ARCH": arch, "GPU_ARTIFACT_FILES": "\n".join(files)}
            with self.subTest(vendor=vendor, arch=arch):
                self.accept("create", record, self.consumer, env)
                self.assertIn(f"proof_sha256={'d' * 64}\n", self.accept("resolve", record, self.consumer, env))
                self.refuse("exactly the expected keys", "resolve", record, env=env)
            for other, names in NAMED.items():
                if other != (vendor, arch):
                    with self.subTest(names=other):
                        env["GPU_ARTIFACT_FILES"] = "\n".join(names)
                        self.refuse("expected one package named", "create", self.root / "no", self.consumer, env)

    def test_another_architectures_package_in_the_directory_is_not_passed_over(self) -> None:
        for name in (*NAMED["nvidia", "x64"], NAMED["nvidia", "arm64"][0]):
            (self.packages / name).write_bytes(b"x")
        self.refuse("expected one regular .deb", "select", self.packages, self.consumer)

    def test_a_repositorys_value_is_required_and_checked(self) -> None:
        self.env["GPU_ARTIFACT_FILES"] = "\n".join(NAMED["nvidia", "x64"])
        for value in ("d" * 63, "D" * 64, "sha256:" + "d" * 64, ""):
            with self.subTest(value=value):
                self.refuse("invalid proof_sha256", "create", self.record, self.consumer, {"GPU_PROOF": value})
        proof = self.env.pop("GPU_PROOF")
        self.refuse("GPU_PROOF", "create", self.record, self.consumer)
        self.consumer.write_text(CONSUMER.replace("proof_sha256", "proof"))
        self.refuse("proof must end in one of", "create", self.record, self.consumer, {"GPU_PROOF": proof})
        self.assertFalse(self.record.exists())


if __name__ == "__main__":
    unittest.main()
