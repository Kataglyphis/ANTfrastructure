# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Named-volume hand-over checks over the recording engine; no real volume or chown as root is covered."""

import os
import subprocess
import unittest
from pathlib import Path


def handed_volumes(calls: list[list[str]]) -> list[list[str]]:
    """The root runs that hand a named volume to the run's user."""
    return [call for call in calls if call[0] == "run" and "sh" in call and "-c" in call
            and any("chown" in word for word in call)]


class VolumeHandOverChecks(unittest.TestCase):
    root: Path

    def helper(
        self, *options: str, **environment: str
    ) -> tuple[subprocess.CompletedProcess[bytes], list[list[str]]]:
        raise NotImplementedError

    def test_a_named_volume_is_handed_to_the_user_the_run_has(self) -> None:
        handed = handed_volumes
        result, calls = self.helper(
            "--user",
            "1000:1000",
            "--volume",
            "cache:/cache",
            "--platform",
            "linux/arm64",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        first = handed(calls)
        self.assertEqual(len(first), 1)
        self.assertEqual(
            first[0][-7:-4] + first[0][-2:],
            ["example.invalid/image", "sh", "-c", "1000:1000", "/cache"],
        )
        self.assertEqual(first[0][first[0].index("--user") + 1], "0:0")
        self.assertIn("type=volume,source=cache,target=/cache", first[0])
        self.assertEqual(first[0][first[0].index("--platform") + 1], "linux/arm64")
        self.assertLess(calls.index(first[0]), len(calls) - 1)
        for root in ("0:0", "0", "root", "root:root"):
            result, calls = self.helper("--user", root, "--volume", "cache:/cache")
            self.assertEqual(handed(calls), [], root)
        result, calls = self.helper("--user", "1000:1000")
        self.assertEqual(handed(calls), [])
        # Without --user the image's own user runs, and only a local copy names it.
        result, calls = self.helper(
            "--volume",
            "cache:/cache",
            PROOF_ENGINE_CREATED="2026-10-01T08:00:00Z",
            PROOF_ENGINE_IMAGE_USER="1001",
        )
        self.assertEqual(handed(calls)[0][-2:], ["1001", "/cache"])
        self.assertNotIn("pull", [call[0] for call in calls])
        result, calls = self.helper(
            "--volume",
            "cache:/cache",
            "--platform",
            "linux/arm64",
            PROOF_ENGINE_IMAGE_USER="1001",
        )
        self.assertIn(
            ["pull", "--platform", "linux/arm64", "example.invalid/image"], calls
        )
        self.assertEqual(handed(calls)[0][-2:], ["1001", "/cache"])
        result, calls = self.helper(
            "--volume", "cache:/cache", PROOF_ENGINE_CREATED="2026-10-01T08:00:00Z"
        )
        self.assertEqual(handed(calls), [])


    def test_the_hand_over_reaches_nested_entries_and_skips_owned_ones(self) -> None:
        result, calls = self.helper("--user", "1000:1000", "--volume", "cache:/cache")
        self.assertEqual(result.returncode, 0, result.stderr)
        script = handed_volumes(calls)[0][-4]
        volume = self.root / "volume"
        (volume / "sdists-v10/.git").mkdir(parents=True)
        (volume / "sdists-v10/.git/HEAD").write_text("x")
        (volume / "builds-v0").symlink_to("sdists-v10")
        stub = self.root / "stub"
        stub.mkdir()
        log = self.root / "chown.log"
        (stub / "chown").write_text(f'#!/bin/sh\nprintf "%s\\n" "$@" >> "{log}"\n')
        (stub / "chown").chmod(0o755)
        env = {**os.environ, "PATH": f"{stub}{os.pathsep}{os.environ['PATH']}"}

        def hand(spec: str) -> None:
            subprocess.run(["sh", "-c", script, "sh", spec, str(volume)], env=env, check=True)

        hand(f"{os.getuid()}:{os.getgid()}")
        self.assertFalse(log.exists(), "an entry the user and group own already is left alone")
        # A group the files lack stands in for root's; a non-root test cannot create root-owned files.
        other = f"{os.getuid()}:{os.getgid() + 4242}"
        hand(other)
        words = log.read_text().splitlines()
        self.assertEqual(words[:2], ["-h", other])
        nested = ("", "sdists-v10", "sdists-v10/.git", "sdists-v10/.git/HEAD", "builds-v0")
        self.assertEqual(sorted(words[2:]), sorted(str(volume / path) for path in nested))
