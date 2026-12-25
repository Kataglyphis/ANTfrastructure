#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The hand command from the download to the filed receipt, with a fake GitHub and fake packages."""

import contextlib
import importlib
import io
import json
import os
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from typing import Any
from unittest import mock

from gpu_release_fixture import RUN_ID, SLUG, GitHub, Repository, without_job

hand_run = importlib.import_module("gpu_hand_run")
staging = importlib.import_module("stage_gpu_artifact")
LINUX, WINDOWS = "linux-nvidia-x64", "windows-amd-x64"


class HandRunTest(unittest.TestCase):
    """One run with a Linux candidate; each test is a new machine."""

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        self.repository = Repository(self.folder / "checkout")
        self.github = GitHub(self.folder, self.repository)
        self.build(LINUX)
        self.wsl = self.folder / "dxg"
        self.work = self.folder / "work"
        for patch in (
            mock.patch.dict(os.environ, without_job(), clear=True),
            mock.patch.object(hand_run, "gh", self.github.gh),
            mock.patch.object(hand_run, "save", self.github.save),
            mock.patch.object(hand_run, "WSL", self.wsl),
            mock.patch.object(hand_run, "FLOOR", 0),
            mock.patch.object(hand_run.shutil, "which", lambda tool: f"/usr/bin/{tool}"),
            mock.patch.object(hand_run.platform, "machine", return_value="x86_64"),
        ):
            patch.start()
            self.addCleanup(patch.stop)

    def build(self, variant: str) -> None:
        """Let the run build one candidate and check it on a clean host."""
        with mock.patch.dict(os.environ, self.github.job()):
            self.github.build(variant)

    def start(self, variant: str, *words: str, run_id: str = RUN_ID) -> tuple[int, str, str]:
        """Give the command on a machine of the variant's system."""
        system = "Windows" if variant.startswith("windows") else "Linux"
        said, wrong = io.StringIO(), io.StringIO()
        args = ["gpu_hand_run.py", run_id, variant, "--root", str(self.repository.root), "--work", str(self.work), *words]
        with (
            mock.patch.object(hand_run.sys, "argv", args),
            mock.patch.object(hand_run.platform, "system", return_value=system),
            contextlib.redirect_stdout(said),
            contextlib.redirect_stderr(wrong),
        ):
            code = hand_run.main()
        return code, said.getvalue(), wrong.getvalue()

    def refused(self, message: str, variant: str = LINUX, *words: str, run_id: str = RUN_ID) -> None:
        """The command names the reason, and nothing is filed."""
        code, _, wrong = self.start(variant, *words, run_id=run_id)
        self.assertEqual(code, 1)
        self.assertRegex(wrong, message)
        self.assertEqual(self.github.filed, [])
        self.assertFalse((self.work / "receipt.json").exists())

    def rebuild(self) -> None:
        """Build the Linux candidate again, at the checkout's new commit."""
        self.github.uploads.clear()
        self.github.root = Path(tempfile.mkdtemp(dir=self.folder))
        self.work = self.github.root / "work"
        self.repository.revision = self.repository.commit()
        self.build(LINUX)

    def test_linux_files_a_receipt_for_exactly_the_checked_bytes(self) -> None:
        code, said, wrong = self.start(LINUX)
        self.assertEqual((code, wrong), (0, ""))
        seen = (self.work / "evidence/seen.txt").read_text(encoding="utf-8")
        self.assertEqual(seen, f"{LINUX} nvidia x64 cuda 0 {RUN_ID}\n")
        [filed] = self.github.filed
        self.assertEqual((filed["run-id"], filed["variant"], json.loads(filed["results"])), (RUN_ID, LINUX, {"camera": "gpu"}))
        receipt = json.loads(filed["receipt"])
        producer = json.loads((self.folder / LINUX / "producer-receipt.json").read_text(encoding="utf-8"))
        self.assertEqual(receipt, {**producer, "identity": {**producer["identity"], "check": "gpu-model-inference"}})
        self.assertIn("Filed", said)

    def test_a_release_stages_the_bytes_that_the_hand_run_checked(self) -> None:
        self.assertEqual(self.start(LINUX)[0], 0)
        filed = self.folder / "filed.json"
        filed.write_text(self.github.filed[0]["receipt"], encoding="utf-8")
        data = json.loads(filed.read_text(encoding="utf-8"))
        given = Namespace(
            **{key: value for key, value in data["identity"].items() if key != "check"},
            file=list(data["files"]),
            archive=str(self.github.uploads[f"unverified-app-{LINUX}-attempt-2"]["archive"]),
            clean_receipt=str(self.folder / LINUX / "clean-host-receipt.json"),
            gpu_receipt=str(filed),
            output=str(self.folder / "staged"),
            max_uncompressed_bytes=1048576,
            max_compression_ratio=1000,
        )
        staging.stage(given)
        built = {path.name: path.read_bytes() for path in (self.folder / f"made-{LINUX}").iterdir()}
        self.assertEqual({path.name: path.read_bytes() for path in (self.folder / "staged").iterdir()}, built)

    def test_a_receipt_can_stay_at_home(self) -> None:
        code, said, _ = self.start(LINUX, "--no-submit")
        self.assertEqual((code, self.github.filed), (0, []))
        self.assertTrue((self.work / "receipt.json").is_file())
        self.assertIn("Not filed", said)

    def test_the_repositorys_check_decides(self) -> None:
        for check, message in (
            ("exit 3\n", "returned non-zero exit status 3"),
            ("exit 0\n", "no evidence files"),
            ('echo x > "$GPU_EVIDENCE_DIR/seen.txt"; echo x >> "$1/app.deb"\n', "names or hashes do not match"),
            ('echo "{}" > "$GPU_EVIDENCE_DIR/results.json"\n', "refused the results"),
        ):
            with self.subTest(check):
                self.repository.write("check.sh", check)
                self.rebuild()
                code, _, wrong = self.start(LINUX)
                self.assertEqual((code, self.github.filed), (1, []))
                self.assertIn(message, wrong)

    def shown(self, names: tuple[str, ...], set_here: dict[str, str], *words: str) -> str:
        """What the check sees of some variables."""
        values = " ".join(f"${{{name}:-none}}" for name in names)
        self.repository.write("check.sh", f'echo "{values}" > "$GPU_EVIDENCE_DIR/seen.txt"\n')
        self.rebuild()
        with mock.patch.dict(os.environ, set_here):
            self.assertIn("needs the results of the hand run", self.start(LINUX, *words)[2])
        return (self.work / "evidence/seen.txt").read_text(encoding="utf-8").strip()

    def test_settings_of_another_checkout_never_reach_the_check(self) -> None:
        names = ("LD_PRELOAD", "ANTFRASTRUCTURE_DIR", "KATAGLYPHIS_REPO_ROOT")
        self.assertEqual(self.shown(names, dict.fromkeys(names, "/elsewhere")), "none none none")

    def test_the_check_sees_only_the_chosen_gpu(self) -> None:
        names = ("GPU_DEVICE_INDEX", "CUDA_VISIBLE_DEVICES")
        self.assertEqual(self.shown(names, {"CUDA_VISIBLE_DEVICES": "3"}, "--device-index", "1"), "0 1")
        self.assertEqual(self.shown(names, {"CUDA_VISIBLE_DEVICES": "3"}), "0 3")
        self.assertEqual(hand_run.chosen_gpu("migraphx", 2), {"GPU_DEVICE_INDEX": "0", "HIP_VISIBLE_DEVICES": "2"})

    def test_windows_hands_the_same_facts_to_the_repositorys_script(self) -> None:
        self.build(WINDOWS)
        seen: dict[str, Any] = {}

        def powershell(command: list[str], *, timeout: float, env: dict[str, str]) -> None:
            seen.update(script=command[-1], timeout=timeout, folder=Path.cwd(), **env)
            (Path(env["GPU_EVIDENCE_DIR"]) / "results.json").write_text('{"camera": "gpu"}', encoding="utf-8")

        with (
            mock.patch.object(hand_run.driver.process, "run_process", powershell),
            mock.patch.dict(os.environ, {"ANTFRASTRUCTURE_DIR": "/elsewhere"}),
        ):
            code, _, wrong = self.start(WINDOWS, "--device-index", "1")
        self.assertEqual((code, wrong), (0, ""))
        self.assertEqual((Path(seen["script"]), seen["folder"]), (self.repository.root / "Check-Gpu.ps1", self.repository.root))
        facts = ("GPU_VARIANT", "GPU_VENDOR", "GPU_ARCH", "GPU_PROVIDER", "GPU_DEVICE_INDEX")
        self.assertEqual([seen[fact] for fact in facts], [WINDOWS, "amd", "x64", "directml", "1"])
        self.assertNotIn("ANTFRASTRUCTURE_DIR", seen)
        self.assertEqual([filed["variant"] for filed in self.github.filed], [WINDOWS])
        self.assertEqual(list((self.work / "scratch").iterdir()), [])

    def test_a_machine_that_cannot_prove_the_package_is_refused_first(self) -> None:
        with mock.patch.object(hand_run.platform, "machine", return_value="aarch64"):
            self.refused("needs a linux x64 machine")
        with mock.patch.object(hand_run.shutil, "which", lambda tool: None if tool in {"gh", "bash"} else tool):
            self.refused("missing: gh, bash")
        self.refused("ships no linux-nvidia-arm64", "linux-nvidia-arm64")
        self.wsl.touch()
        with (
            mock.patch.object(hand_run.platform, "system", return_value="Linux"),
            self.assertRaisesRegex(ValueError, "hangs under WSL"),
        ):
            hand_run.check_host(hand_run.config.table.variant("linux-amd-x64"))
        self.assertFalse(self.work.exists())

    def test_the_checkout_is_the_runs_clean_commit(self) -> None:
        self.refused("invalid run id", run_id="12a")
        self.repository.write("note.txt", "not committed")
        self.refused("check out the run's commit first")
        self.repository.commit()
        self.refused(f"git checkout --detach {self.repository.revision}")
        self.assertFalse(self.work.exists())

    def test_only_the_runs_own_upload_is_taken(self) -> None:
        name = f"unverified-app-{LINUX}-attempt-2"
        good = self.github.uploads[name]
        for change, message in (
            ({"expired": True}, "has 0 uploads named"),
            ({"digest": None}, "no digest or size"),
            ({"size_in_bytes": 0}, "no digest or size"),
            ({"workflow_run": {**good["workflow_run"], "id": 4712}}, "another run or commit"),
            ({"workflow_run": {**good["workflow_run"], "head_sha": "b" * 40}}, "another run or commit"),
        ):
            self.github.uploads[name] = good | change
            self.refused(message)
        self.github.uploads[name] = good
        self.github.uploads["again"] = good
        self.refused("has 2 uploads named")
        self.refused(f"has 0 uploads named {name}-scope-nightly", LINUX, "--scope", "nightly")
        self.assertFalse(self.work.exists())

    def test_the_clean_host_must_have_checked_the_same_bytes(self) -> None:
        path = self.folder / LINUX / "clean-host-receipt.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        data["files"]["app.deb"] = "0" * 64
        path.write_text(json.dumps(data), encoding="utf-8")
        self.github.upload(f"clean-host-receipt-unverified-app-{LINUX}-attempt-2", path)
        self.refused("the clean host checked other packages")

    def test_a_changed_archive_is_never_opened(self) -> None:
        archive = self.github.uploads[f"unverified-app-{LINUX}-attempt-2"]["archive"]
        archive.write_bytes(archive.read_bytes() + b"x")
        self.refused("digest")
        self.assertFalse((self.work / "packages").exists())

    def test_an_existing_folder_or_a_full_disk_stops_the_run(self) -> None:
        self.work.mkdir()
        self.refused("exists; name a new folder with --work")
        self.work = self.folder / "other"
        with mock.patch.object(hand_run, "FLOOR", 1 << 60):
            self.refused("GiB of free space")

    def test_the_folder_is_named_after_the_run_the_attempt_and_the_variant(self) -> None:
        run = hand_run.Run(SLUG, RUN_ID, "a" * 40, "2")
        with mock.patch.dict(os.environ, {"XDG_CACHE_HOME": str(self.folder), "LOCALAPPDATA": ""}):
            self.assertEqual(hand_run.new_folder(run, LINUX, None), self.folder / f"gpu-receipts/App-{RUN_ID}-2-{LINUX}")

    def test_under_wsl_the_check_runs_in_the_familys_image(self) -> None:
        self.wsl.touch()
        self.refused("GPU_CUDA_LIBS must name a folder")
        libraries = self.folder / "cuda"
        libraries.mkdir()
        os.environ["GPU_CUDA_LIBS"] = str(libraries)
        root, work = Path("/checkout"), Path("/work")
        command = hand_run.in_image(root, work, ["bash", "-c", "check"], ["GPU_VENDOR"])
        self.assertEqual(command[0], "/usr/bin/nerdctl")
        self.assertRegex(command[-4], r"^ghcr\.io/.+:latest$")
        self.assertEqual(command[-3:], ["bash", "-c", "check"])
        mounts = [word for flag, word in zip(command, command[1:], strict=False) if flag == "-v"]
        self.assertEqual(mounts, ["/usr/lib/wsl:/usr/lib/wsl:ro", f"{libraries}:/cuda:ro", f"{root}:{root}:ro", f"{work}:{work}"])
        self.assertIn("GPU_VENDOR", command)
        self.work = self.folder / "in-image"
        with mock.patch.object(hand_run, "in_image", side_effect=lambda _root, _work, words, _names: words) as inside:
            self.assertEqual(self.start(LINUX, "--device-index", "1")[0], 0)
        wanted = {"GPU_PACKAGE_DIR", "GPU_EVIDENCE_DIR", "GITHUB_RUN_ID", "CUDA_VISIBLE_DEVICES"}
        self.assertLessEqual(wanted, set(inside.call_args.args[3]))


if __name__ == "__main__":
    unittest.main()
