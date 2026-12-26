#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise the cleanup after a timeout and Ctrl+C with a harmless child process."""

import importlib
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
process = importlib.import_module("windows_gpu_process")


# A child that shows for twenty seconds that it lives, below a parent that only waits.
CHILD = """import pathlib, sys, time
for beat in range(200):
    pathlib.Path(sys.argv[1]).write_text(str(beat))
    time.sleep(0.1)
"""
PARENT = "import subprocess, sys; subprocess.run([sys.executable, '-c', sys.argv[1], sys.argv[2]])"


@unittest.skipUnless(os.name == "nt", "requires Windows taskkill")
class GpuProcess(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.alive = Path(folder.name) / "alive"

    def stop(self, error: type[BaseException], popen: type[subprocess.Popen] = subprocess.Popen) -> None:
        """Run the parent until something stops it; the child must be gone as well."""
        with mock.patch.object(subprocess, "Popen", popen), self.assertRaises(error):
            process.run_process([sys.executable, "-c", PARENT, CHILD, str(self.alive)], timeout=3)
        before = self.alive.read_text()
        time.sleep(1)
        self.assertEqual(self.alive.read_text(), before)

    def interrupted(self, *, ended: bool) -> type[subprocess.Popen]:
        """Ctrl+C comes while the check runs, or it has ended the process already."""
        alive = self.alive

        class Interrupted(subprocess.Popen):
            waits = 0

            def wait(self, timeout: float | None = None) -> int:
                Interrupted.waits += 1
                if Interrupted.waits > 1:
                    return super().wait(timeout)
                if ended:
                    super().wait(timeout)
                while not alive.exists():
                    time.sleep(0.05)
                raise KeyboardInterrupt

        return Interrupted

    def test_timeout_terminates_child_tree(self) -> None:
        self.stop(subprocess.TimeoutExpired)

    def test_ctrl_c_terminates_child_tree(self) -> None:
        self.stop(KeyboardInterrupt, self.interrupted(ended=False))

    def test_ctrl_c_may_have_ended_the_process_before(self) -> None:
        self.alive.write_text("")
        with mock.patch.object(subprocess, "Popen", self.interrupted(ended=True)), self.assertRaises(KeyboardInterrupt):
            process.run_process([sys.executable, "-c", ""], timeout=30)


if __name__ == "__main__":
    unittest.main()
