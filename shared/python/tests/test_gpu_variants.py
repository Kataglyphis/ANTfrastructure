#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The GPU variants, and that nothing else in the hub names others."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "shared/python"))
import gpu_artifact_receipt  # noqa: E402
import gpu_variants  # noqa: E402


class GpuVariantsTest(unittest.TestCase):
    """Each row is read whole, and an unknown name is an error."""

    def test_rows_are_unique_and_the_receipts_accept_the_same_ones(self) -> None:
        rows = json.loads(gpu_variants.CONTRACT.read_text(encoding="utf-8"))["variants"]
        known = gpu_variants.variants()
        self.assertEqual(len(rows), len(known))
        self.assertEqual(
            {(row.platform, row.arch, row.vendor) for row in known.values()},
            gpu_artifact_receipt.DEVICES,
        )

    def test_every_image_is_a_published_gpu_tag(self) -> None:
        lanes = ROOT / "shared/config/image-consumer-lanes.json"
        tags = json.loads(lanes.read_text(encoding="utf-8"))["tags"]
        for prefix, platform in (("gpu-lin", "linux"), ("gpu-win", "windows")):
            published = {tag for tag, lane in tags.items() if lane["lanes"] == prefix}
            used = {row.image_tag for row in gpu_variants.variants().values() if row.platform == platform}
            self.assertEqual(used, published)

    def test_command_prints_one_fact(self) -> None:
        facts = {
            "linux-nvidia-arm64": ("latest-nvidia", "cuda"),
            "linux-amd-x64": ("latest-rocm", "migraphx"),
            "windows-amd-x64": ("winamd64-rocm", "directml"),
        }
        for name, (tag, provider) in facts.items():
            self.assertEqual(self.command(name, "image_tag").stdout, tag + "\n")
            self.assertEqual(self.command(name, "provider").stdout, provider + "\n")

    def test_unknown_names_fail(self) -> None:
        # No image builds AMD packages for arm64.
        for name in ("linux-amd-arm64", "windows-nvidia-arm64", "nvidia-x64", ""):
            refused = self.command(name, "provider")
            self.assertEqual(refused.returncode, 1, name)
            self.assertIn("no GPU variant", refused.stderr)
        self.assertEqual(self.command("linux-amd-x64", "runner").returncode, 2)

    def test_a_table_that_no_reader_understands_whole_is_refused(self) -> None:
        cases = json.loads((ROOT / "shared/contracts/gpu-variants-refused.json").read_text(encoding="utf-8"))
        with tempfile.TemporaryDirectory() as scratch:
            table = Path(scratch) / "variants.json"
            table.write_text(json.dumps(cases["accepted"]), encoding="utf-8")
            self.assertEqual(list(gpu_variants.variants(table)), ["windows-amd-x64", "linux-nvidia-x64"])
            for fault, refused in cases["refused"].items():
                table.write_text(json.dumps(refused), encoding="utf-8")
                with self.subTest(fault), self.assertRaises((KeyError, TypeError, ValueError)):
                    gpu_variants.variants(table)

    @staticmethod
    def command(*args: str) -> subprocess.CompletedProcess[str]:
        """Run the reader as a workflow does."""
        return subprocess.run(
            [sys.executable, "-I", gpu_variants.__file__, *args],
            capture_output=True, text=True, check=False,
        )


if __name__ == "__main__":
    unittest.main()
