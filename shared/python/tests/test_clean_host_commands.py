#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The proof of a repository's clean-host commands: the shapes that the family uses pass, and every silent break of them fails."""

import importlib
import json
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from gpu_release_fixture import CONFIG, ROOT

sys.path.insert(0, str(ROOT / "linux/scripts"))
proof = importlib.import_module("verify_clean_host_commands")
ORT = 'bash "$ANTFRASTRUCTURE_DIR/linux/scripts/06-packaging/check-packaged-ort.sh" --gpu ${{ matrix.provider }} --gpu-by-default'
OWN = 'bash "$GITHUB_WORKSPACE/scripts/linux/check-inference.sh"'
UP = '{ rc=0; ORT_DEVICE=cpu BACKEND=ort xvfb-run -a timeout 20 %s || rc=$?; test "$rc" -eq 124; }'
KEYS = {"deb": "DEB", "tarball": "TAR", "appimage": "IMAGE"}
CHECKED = "check-packaged-ort.sh --gpu {provider} --gpu-by-default"
# A program that must run through, one that is checked by a script of the hub or of the repository, and one that must stay up.
SHAPES = {
    "a self-test": (
        ["--self-test --device cpu"],
        "app-monitor --self-test --device cpu",
        "./bin/app-monitor --self-test --device cpu",
        "'\"$APPIMAGE\" --self-test --device cpu'",
    ),
    "the hub's check and a second program": (
        [CHECKED, "media-check"],
        f"{ORT} --lib /opt/app/lib -- app onnx-check && app media-check",
        f"{ORT} --lib lib -- ./app onnx-check && ./app media-check",
        f'{ORT} --appimage "$APPIMAGE" --lib usr/lib/app/lib -- "$APPIMAGE" onnx-check && "$APPIMAGE" media-check',
    ),
    "a script of the repository": (
        ["--gst_check", "check-inference.sh"],
        f'App --gst_check && {OWN} --demo /usr/bin/App_demo && {OWN} --demo /usr/bin/App_demo "$GITHUB_WORKSPACE/models/detector.onnx"',
        f"./usr/bin/App --gst_check && {OWN} --demo ./usr/bin/App_demo",
        f"'\"$APPIMAGE\" --gst_check && {OWN} --appimage \"$APPIMAGE\"'",
    ),
    "a program that must stay up": (
        [CHECKED, "BACKEND=ort ORT_DEVICE=cpu"],
        f"{ORT} --lib /opt/app/lib -- env BACKEND=ort xvfb-run -a timeout 90 /opt/app/app_gpu --onnx-check && {UP % 'app-gpu'}",
        f"{ORT} --lib lib -- env BACKEND=ort xvfb-run -a timeout 90 ./app-gpu --onnx-check && {UP % './app-gpu'}",
        f'{ORT} --appimage "$APPIMAGE" --lib lib -- "$APPIMAGE" --onnx-check && {UP % '"$APPIMAGE"'}',
    ),
}
CALL = """name: gpu
on: workflow_dispatch
jobs:
  clean-host:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/clean-host.yml@develop
    with:
      artifact: ${{ matrix.candidate }}
      gpu-vendor: ${{ matrix.vendor }}
      gpu-arch: ${{ matrix.arch }}
      scan-elves: false
      deb-command: DEB
      tarball-command: TAR
      appimage-command: IMAGE
"""


class CleanHostCommandsTest(unittest.TestCase):
    """A repository with an NVIDIA and an AMD package for Linux."""

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.write("scripts/linux/check-inference.sh", "exit 1\n")

    def names(self, wanted: list[str]) -> None:
        """The repository's package list, with what the commands must start."""
        amd = {"candidate": "unverified-app-linux-amd-x64"}
        data = {**CONFIG, "variants": {**CONFIG["variants"], "linux-amd-x64": amd}, "clean-host": wanted}
        self.write(".github/gpu-packages.json", json.dumps(data))

    def write(self, name: str, text: str) -> None:
        """One file of the repository."""
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8", newline="\n")

    def workflow(self, shape: str, **changed: str) -> None:
        """A workflow with the commands of one shape, some of them changed."""
        wanted, deb, tarball, appimage = SHAPES[shape]
        self.names(wanted)
        text = CALL
        for key, command in zip(KEYS.values(), (deb, tarball, appimage), strict=True):
            text = text.replace(f"-command: {key}\n", f"-command: {changed.get(key, command)}\n")
        self.write(".github/workflows/gpu.yml", text)

    def commands(self) -> list[proof.Command]:
        """What the repository's workflow says."""
        return list(proof.commands(self.root.resolve()))

    def command(self, shape: str, package: str, text: str) -> proof.Command:
        """One package's changed command, for NVIDIA on x64."""
        self.workflow(shape, **{KEYS[package]: text})
        return next(row for row in self.commands() if row.package == package and "linux-nvidia-x64" in row.where)

    def judge(self, commands: list[proof.Command]) -> list[tuple[int, str]]:
        """How many programs each command starts, and what is wrong with it."""
        with ThreadPoolExecutor(3) as pool:
            return [(count, "\n".join(wrong)) for count, wrong in pool.map(lambda row: proof.faults(self.root.resolve(), row), commands)]

    def test_the_familys_commands_pass(self) -> None:
        for shape, starts in (("a self-test", [1, 1, 1]), ("the hub's check and a second program", [2, 2, 2]),
                              ("a script of the repository", [3, 2, 2]), ("a program that must stay up", [2, 2, 2])):
            self.workflow(shape)
            rows = self.commands()
            self.assertEqual({row.where.split(", ")[1] for row in rows}, {"linux-nvidia-x64", "linux-nvidia-arm64", "linux-amd-x64"})
            self.assertEqual(self.judge([row for row in rows if "linux-amd-x64" in row.where]), [(count, "") for count in starts], shape)

    def test_a_start_that_lost_what_the_repository_asks_for_fails(self) -> None:
        both, own = "the hub's check and a second program", "a script of the repository"
        checked = "never starts 'check-packaged-ort.sh --gpu cuda --gpu-by-default'"
        cases = (
            (both, "deb", SHAPES[both][1].replace(" --gpu ${{ matrix.provider }}", ""), checked),
            (both, "tarball", SHAPES[both][2].replace(" --gpu-by-default", ""), checked),
            (both, "appimage", SHAPES[both][3].partition(" && ")[0], "never starts 'media-check'"),
            ("a self-test", "deb", "app-monitor --self-test --device auto", "never starts '--self-test --device cpu'"),
            (own, "deb", "App --gst_check", "never starts 'check-inference.sh'"),
        )
        found = self.judge([self.command(shape, package, text) for shape, package, text, _lost in cases])
        for (_shape, _package, text, lost), (_count, wrong) in zip(cases, found, strict=True):
            self.assertIn(lost, wrong, text)

    def test_a_command_that_starts_nothing_fails(self) -> None:
        commands = [self.command("a self-test", "tarball", text) for text in ("true", "test -n app", '": app-monitor --self-test --device cpu"')]
        self.assertEqual(self.judge(commands), [(0, "it starts nothing")] * 3)

    def test_a_failure_that_the_job_would_not_see_fails(self) -> None:
        both, up = "the hub's check and a second program", "a program that must stay up"
        cases = (
            (both, SHAPES[both][1] + " || true", "ended with 1: check-packaged-ort.sh --gpu cuda"),
            (both, SHAPES[both][1].replace(" && ", "; "), "ended with 1: check-packaged-ort.sh --gpu cuda"),
            (up, SHAPES[up][1].replace("-eq 124;", '-eq 124 || test "$rc" -eq 0;'), "ended with 0: BACKEND=ort ORT_DEVICE=cpu app-gpu"),
        )
        found = self.judge([self.command(shape, "deb", text) for shape, text, _ended in cases])
        for (_shape, text, ended), (_count, wrong) in zip(cases, found, strict=True):
            self.assertIn(f"the job goes on although this {ended}", wrong, text)

    def test_a_script_that_is_gone_or_a_command_that_cannot_work_fails(self) -> None:
        with self.assertRaisesRegex(ValueError, "deb-command: scripts/linux/gone.sh is not there"):
            self.judge([self.command("a self-test", "deb", 'bash "$GITHUB_WORKSPACE/scripts/linux/gone.sh"')])
        self.assertIn("it fails although every program succeeds", self.judge([self.command("a self-test", "deb", "app-monitor && false")])[0][1])

    def test_every_linux_package_needs_a_call_with_three_commands(self) -> None:
        self.workflow("a self-test")
        good = (self.root / ".github/workflows/gpu.yml").read_text(encoding="utf-8")
        for old, new, message in (
            ("      gpu-vendor: ${{ matrix.vendor }}\n", "      gpu-vendor: nvidia\n", "no call of clean-host.yml checks linux-amd-x64"),
            ("      gpu-arch: ${{ matrix.arch }}\n", "", "checks linux-nvidia-arm64"),
            ("      gpu-vendor: ${{ matrix.vendor }}\n", "", "checks linux-amd-x64, linux-nvidia-arm64, linux-nvidia-x64"),
            ("      scan-elves: false\n", "", "scan-elves must be false"),
            ("      tarball-command: ./bin/app-monitor", "      other: ./bin/app-monitor", "needs a tarball-command, in one line"),
            ("      deb-command: app-monitor ", "      deb-command: >-\n        app-monitor ", "needs a deb-command, in one line"),
            ("      deb-command: app-monitor ", "      deb-command: app-monitor\n        ", "needs a deb-command, in one line"),
            ("deb-command: app-monitor ", "deb-command: app-monitor ${{ inputs.mode }} ", "only the matrix's columns"),
        ):
            self.assertEqual(good.count(old), 1, old)
            self.write(".github/workflows/gpu.yml", good.replace(old, new))
            with self.assertRaisesRegex(ValueError, message):
                self.commands()

    def test_the_command_line_says_what_is_wrong(self) -> None:
        def ask(*wanted: str) -> subprocess.CompletedProcess[str]:
            self.names(list(wanted))
            command = [sys.executable, "-I", proof.__file__, "--root", str(self.root)]
            return subprocess.run(command, capture_output=True, text=True, check=False)

        self.workflow("a self-test")
        done = ask()
        self.assertEqual((done.returncode, done.stdout.partition(" does")[0]), (1, "FAIL: .github/gpu-packages.json"))
        done = ask("--self-test")
        self.assertEqual((done.returncode, done.stderr), (0, ""), done.stdout)
        # Three packages, and the same words for every variant.
        self.assertIn("each of the 3 starts in 3 commands can stop the job", done.stdout)
        done = ask("--device", "{provider}")
        self.assertEqual(done.returncode, 1)
        self.assertIn("FAIL: .github/workflows/gpu.yml, linux-amd-x64, deb-command: it never starts 'migraphx'", done.stdout)


if __name__ == "__main__":
    unittest.main()
