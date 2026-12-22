# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Named-volume hand-over checks over the recording engine; no real volume or chown as root is covered."""

import getpass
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

    def test_a_volume_in_the_checkout_is_copied_neither_in_nor_back(self) -> None:
        # The recorded copy script runs over two directories here; a stub replaces setpriv, which needs root.
        user = getpass.getuser()
        _, calls = self.helper(
            "--volume", "t:/workspace/target/", "--volume", "d:/workspace/deep/target", "--volume", "c:/cargo",
            PROOF_ENGINE_INFO="rootless", PROOF_ENGINE_CREATED="2026-10-01", PROOF_ENGINE_IMAGE_USER=user,
        )
        at = calls[-1].index("run-in-ci-image")
        excludes = calls[-1][at + 3:]
        self.assertEqual(excludes, ["--exclude=./target", "--exclude=./deep/target"])
        plain = self.root.parent
        host, work, stub = plain / "host", plain / "work", plain / "stub"
        for path in ("target/old", "deep/target/old", "src/target/kept", "src/code"):
            (host / path).parent.mkdir(parents=True, exist_ok=True)
            (host / path).write_text("host")
        stamp = 1_700_000_000_123_456_789
        os.utime(host / "src/code", ns=(stamp, stamp))
        for path in (work / "target", work / "deep/target", stub):
            path.mkdir(parents=True)
        (stub / "setpriv").write_text('#!/bin/sh\nwhile [ "${1#--}" != "$1" ]; do shift; done\nexec "$@"\n')
        (stub / "setpriv").chmod(0o755)
        script = calls[-1][at - 1]
        for path, own in (("/host-checkout", host), ("/workspace", work), ("/tmp/run-in-ci-image.copied", plain / "copied")):
            script = script.replace(path, str(own))
        run = f"cd {work} && for f in target/new deep/target/new src/target/new; do echo run > $f; done"
        env = {**os.environ, "PATH": f"{stub}{os.pathsep}{os.environ['PATH']}"}
        subprocess.run(["bash", "-c", script, "run-in-ci-image", user, run, *excludes], env=env, check=True)
        files = lambda root: sorted(str(p.relative_to(root)) for p in root.rglob("*") if p.is_file())
        kept = ["src/code", "src/target/kept", "src/target/new"]
        self.assertEqual(files(work), sorted(["target/new", "deep/target/new", *kept]))
        self.assertEqual(files(host), sorted(["target/old", "deep/target/old", *kept]))
        self.assertEqual((work / "src/code").stat().st_mtime_ns, 1_700_000_000_123_456_789)
