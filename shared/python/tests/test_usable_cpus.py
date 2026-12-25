#!/usr/bin/env python3
"""usable_cpus.py against every case of shared/contracts/usable-cpus.json, broken text and fake cgroup trees."""

import json
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import usable_cpus as cpus

CONTRACT = json.loads((ROOT.parent / "contracts/usable-cpus.json").read_text(encoding="utf-8"))


class UsableCpusTest(unittest.TestCase):
    def tree(self, membership: bytes, limits: dict[str, bytes]) -> tuple[Path, Path]:
        """A cgroup root holding each relative directory's cpu.max, and a /proc/self/cgroup naming `membership`."""
        temp = tempfile.TemporaryDirectory(prefix="usable-cpus-")
        self.addCleanup(temp.cleanup)
        root, proc = Path(temp.name) / "cgroup", Path(temp.name) / "proc-self-cgroup"
        root.mkdir()
        for relative, text in limits.items():
            directory = root / relative
            directory.mkdir(parents=True, exist_ok=True)
            (directory / "cpu.max").write_bytes(text)
        proc.write_bytes(membership)
        return root, proc

    def test_contract_every_case_gives_its_usable_count(self) -> None:
        self.assertEqual(CONTRACT["schema_version"], 1, "a new schema needs a new reader")
        for case in CONTRACT["cases"]:
            with self.subTest(case["name"]):
                self.assertEqual(cpus.usable_of(case["affinity"], case["cpu_max"]), case["expect"]["usable"])

    def test_broken_text_sets_no_limit(self) -> None:
        for text in ("", "100000", "100000 0", "fifty 100000", "100000 often", "-1 100000", "1.5 1", "1 1 1"):
            with self.subTest(text):
                self.assertEqual(cpus.usable_of(4, [text]), 4)
                self.assertEqual(cpus.usable_of(4, [text, "200000 100000"]), 2)

    def test_walk_reads_from_the_own_cgroup_up_to_the_root(self) -> None:
        root, proc = self.tree(b"12:cpu:/v1\n0::/user.slice/app\n",
                               {"user.slice/app": b"max 100000\n", ".": b"400000 100000\n"})
        self.assertEqual(cpus.cgroup_cpu_max(root, proc), ["max 100000", None, "400000 100000"])

    def test_walk_outside_the_namespace_reads_only_the_root(self) -> None:
        root, proc = self.tree(b"0::/../../other\n", {".": b"200000 100000\n", "other": b"100000 100000\n"})
        self.assertEqual(cpus.cgroup_cpu_max(root, proc), ["200000 100000"])

    def test_walk_without_a_v2_cgroup_reads_nothing(self) -> None:
        root, proc = self.tree(b"4:cpu,cpuacct:/docker/1\n", {".": b"100000 100000\n"})
        self.assertEqual(cpus.cgroup_cpu_max(root, proc), [])
        self.assertEqual(cpus.cgroup_cpu_max(root, proc.with_name("missing")), [])

    def test_walk_survives_bytes_that_are_no_text(self) -> None:
        root, proc = self.tree(b"0::/caf\xe9\n", {".": b"\xff\xfe 100000\n"})
        found = cpus.cgroup_cpu_max(root, proc)
        self.assertEqual((len(found), found[0]), (2, None))
        self.assertEqual(cpus.usable_of(4, found), 4)

    def test_affinity_is_the_mask_or_the_machine_without_one(self) -> None:
        bound = {"cpu_count": lambda: 64, "sched_getaffinity": lambda _pid: {3, 5}}
        for case, system, count in (("a mask of two CPUs", bound, 2), ("no mask", {"cpu_count": lambda: 6}, 6),
                                    ("no count either", {"cpu_count": lambda: None}, 1)):
            with self.subTest(case), patch.object(cpus, "os", SimpleNamespace(**system)):
                self.assertEqual(cpus.affinity_count(), count)

    def test_process_count_is_the_mask_capped_by_the_quota(self) -> None:
        self.assertGreaterEqual(cpus.usable_cpus(), 1)
        with patch.object(cpus, "affinity_count", return_value=8), \
                patch.object(cpus, "cgroup_cpu_max", return_value=["max 100000", "300000 100000", None]):
            self.assertEqual(cpus.usable_cpus(), 3)


if __name__ == "__main__":
    unittest.main()
