#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The hand command from the download to the filed receipt, with a fake GitHub and fake packages."""

import contextlib
import importlib
import io
import itertools
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from argparse import Namespace
from pathlib import Path
from typing import Any
from unittest import mock

from gpu_release_fixture import CONFIG, RUN_ID, SLUG, GitHub, Repository, without_job

hand_run = importlib.import_module("gpu_hand_run")
staging = importlib.import_module("stage_gpu_artifact")
LINUX, WINDOWS, AMD = "linux-nvidia-x64", "windows-amd-x64", "linux-amd-x64"
CANDIDATE = f"unverified-app-{LINUX}-attempt-2"
# rocminfo's text for a processor, its own graphics and a card, as far as the command reads it.
AGENT = """*******
Agent {}
*******
  Name:                    {}
  Marketing Name:          {}
  Device Type:             {}
  Chip ID:                 {}
  BDFID:                   {}
  Memory Properties:       {}
  ISA Info:
    ISA 1
      Name:                    amdgcn-amd-amdhsa--{}
"""
CPU, GRAPHICS, CARD = (
    ("a processor", "A Processor", "CPU", "0(0x0)", 0, "", "none"),
    ("gfx1036", "AMD Radeon(TM) Graphics", "GPU", "5056(0x13c0)", 4096, "APU", "gfx1036"),
    ("gfx1201", "AMD Radeon RX 9070 XT", "GPU", "30032(0x7550)", 768, "", "gfx1201"),
)
TOKENS = {"GH_TOKEN": "secret", "GITHUB_TOKEN": "secret"}
# A child in the background that shows for half a minute that it lives; mv, since a stop between open and write leaves an empty file.
BEAT = 'for beat in {{1..150}}; do echo "$beat" > "{0}.new"; mv "{0}.new" "{0}"; sleep 0.2; done & wait\n'


def rocminfo(*agents: tuple[object, ...]) -> str:
    """What rocminfo prints for these agents."""
    return "ROCk module\n" + "".join(AGENT.format(number, *agent) for number, agent in enumerate(agents, 1)) + "*** Done ***\n"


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

    @property
    def tries(self) -> list[str]:
        """The folders of the checks so far, with a plus behind each one that has a receipt."""
        return [path.name + "+" * (path / "receipt.json").is_file() for path in sorted(self.work.glob("try-*"))]

    @property
    def evidence(self) -> Path:
        """What the first check left."""
        return self.work / "try-1/evidence"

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
        self.assertNotIn("+", "".join(self.tries))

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
        self.assertEqual((self.evidence / "seen.txt").read_text(encoding="utf-8"), f"{LINUX} nvidia x64 cuda 0 {RUN_ID}\n")
        [filed] = self.github.filed
        self.assertEqual((filed["run-id"], filed["variant"], json.loads(filed["results"])), (RUN_ID, LINUX, {"camera": "gpu"}))
        receipt = json.loads(filed["receipt"])
        producer = json.loads((self.folder / LINUX / "producer-receipt.json").read_text(encoding="utf-8"))
        self.assertEqual(receipt, {**producer, "identity": {**producer["identity"], "check": "gpu-model-inference"}})
        self.assertRegex(said, f"Filed .*receipt.json for run {RUN_ID}.* promotion: https://github.com/{SLUG}/actions/runs/{RUN_ID}")
        self.assertEqual(sorted(path.name for path in self.evidence.parent.iterdir()), ["before.json", "clean-host", "evidence", "producer", "receipt.json"])

    def test_a_release_stages_the_bytes_that_the_hand_run_checked(self) -> None:
        self.assertEqual(self.start(LINUX)[0], 0)
        filed = self.folder / "filed.json"
        filed.write_text(self.github.filed[0]["receipt"], encoding="utf-8")
        data = json.loads(filed.read_text(encoding="utf-8"))
        given = Namespace(
            **{key: value for key, value in data["identity"].items() if key != "check"},
            file=list(data["files"]),
            archive=str(self.github.uploads[CANDIDATE]["archive"]),
            clean_receipt=str(self.folder / LINUX / "clean-host-receipt.json"),
            gpu_receipt=str(filed),
            untested_on_gpu=False,
            output=str(self.folder / "staged"),
            max_uncompressed_bytes=1048576,
            max_compression_ratio=1000,
        )
        staging.stage(given)
        built = {path.name: path.read_bytes() for path in (self.folder / f"made-{LINUX}").iterdir()}
        self.assertEqual({path.name: path.read_bytes() for path in (self.folder / "staged").iterdir()}, built)

    def test_a_receipt_can_stay_at_home_until_the_same_command_files_it(self) -> None:
        code, said, _ = self.start(LINUX, "--no-submit")
        self.assertEqual((code, self.github.filed, self.tries), (0, [], ["try-1+"]))
        self.assertIn("The same command without --no-submit files it", said)
        code, said, _ = self.start(LINUX)
        self.assertEqual((code, len(self.github.filed), self.tries), (0, 1, ["try-1+"]))
        self.assertIn("The check has passed before", said)

    def test_a_receipt_that_github_refused_is_filed_by_the_same_command(self) -> None:
        def refuse(*args: str, root: Path | None = None) -> str:
            if args[0] == "workflow":
                raise ValueError("refused")
            return self.github.gh(*args, root=root)

        with mock.patch.object(hand_run, "gh", refuse):
            self.assertEqual(self.start(LINUX)[::2], (1, "GPU hand run: refused\n"))
        self.assertEqual((self.tries, self.start(LINUX)[0], self.tries, len(self.github.filed)), (["try-1+"], 0, ["try-1+"], 1))
        self.github.uploads[CANDIDATE] |= {"id": 999}
        self.assertIn("holds the receipt of another upload; name another folder with --work", self.start(LINUX)[2])

    def test_after_a_stop_the_same_command_goes_on(self) -> None:
        saved = []

        def save(address: str, path: Path) -> None:
            saved.append(path.name)
            if len(saved) == 3:
                self.github.save(address, path)
                return
            path.write_bytes(b"half")
            raise ValueError("broken off") if len(saved) == 1 else KeyboardInterrupt

        self.repository.write("check.sh", '[ -n "${CAMERA:-}" ] || exit 3\necho "{\\"camera\\": \\"$CAMERA\\"}" > "$GPU_EVIDENCE_DIR/results.json"\n')
        self.rebuild()
        with mock.patch.object(hand_run, "save", save):
            self.assertEqual(self.start(LINUX)[::2], (1, "GPU hand run: broken off\n"))
            self.assertEqual(self.start(LINUX)[::2], (130, "GPU hand run: stopped. To go on, start the same command again\n"))
            code, _, wrong = self.start(LINUX)
            self.assertEqual((code, saved), (1, ["candidate.zip.part"] * 3))
            self.assertRegex(wrong, "failed with exit status 3; see its output above and .*evidence. If this machine was at fault, start the same")
            os.environ["CAMERA"] = "cpu"
            self.assertRegex(self.start(LINUX)[2], "refused the results; see its output above and .*try-4")
            os.environ["CAMERA"] = "gpu"
            self.assertEqual(self.start(LINUX)[0], 0)
        self.assertEqual((len(saved), self.tries), (3, ["try-1", "try-2", "try-3", "try-4", "try-5+"]))

    def test_a_check_without_an_end_is_stopped_with_everything_that_it_started(self) -> None:
        self.repository.write("check.sh", BEAT.format("$GPU_EVIDENCE_DIR/alive"))
        self.rebuild()
        # Long enough for a busy machine to start the check at all.
        with mock.patch.object(hand_run, "TIMEOUT", 10):
            self.refused("the check did not end within")
        self.assertGone(self.evidence / "alive")

    def test_ctrl_c_ends_everything_that_the_check_started(self) -> None:
        if os.name != "posix":
            print("\nSKIP [ctrl-c] Windows ends one process and not what it started")
            self.skipTest("needs a POSIX host")
        alive = self.folder / "alive"

        class Interrupted(subprocess.Popen):
            """Ctrl+C comes while the command waits for the check."""

            waits = 0

            def wait(self, timeout: float | None = None) -> int:
                Interrupted.waits += 1
                if Interrupted.waits > 1:
                    return super().wait(timeout)
                while not alive.exists():
                    time.sleep(0.05)
                raise KeyboardInterrupt

        with mock.patch.object(subprocess, "Popen", Interrupted), self.assertRaises(KeyboardInterrupt):
            hand_run.run_limited(["bash", "-c", hand_run.LIMITED, "60", BEAT.format(alive)], self.folder, dict(os.environ), 60)
        self.assertGone(alive)

    def assertGone(self, alive: Path) -> None:
        """Nothing writes to the file any more, long before its last beat."""
        before = alive.read_text(encoding="utf-8")
        self.assertLess(int(before), 150)
        time.sleep(1)
        self.assertEqual(alive.read_text(encoding="utf-8"), before)

    def test_what_a_tool_says_stays_readable(self) -> None:
        with self.assertRaisesRegex(ValueError, "failed, for the reason above; when that is settled, start the same") as caught:
            hand_run.ask([sys.executable, "-c", "import sys; sys.exit(1)", "a receipt " * 999], hand_run.SETTLED)
        self.assertLess(len(str(caught.exception)), 300)

    def test_the_repositorys_check_decides(self) -> None:
        for check, message in (
            ("exit 3\n", "failed with exit status 3"),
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
        return (self.evidence / "seen.txt").read_text(encoding="utf-8").strip()

    def test_settings_of_another_checkout_never_reach_the_check(self) -> None:
        names = ("LD_PRELOAD", "GITHUB_OUTPUT", "ANTFRASTRUCTURE_DIR", "KATAGLYPHIS_REPO_ROOT")
        self.assertEqual(self.shown(names, dict.fromkeys(names, "/elsewhere")), "none none none none")

    def test_a_package_never_gets_the_token_that_gh_uses(self) -> None:
        self.assertEqual(self.shown(tuple(TOKENS), TOKENS), "none none")
        self.repository.write("check.sh", 'echo x > "$GPU_EVIDENCE_DIR/x"\necho \'{"camera": "gpu"}\' > "$GPU_EVIDENCE_DIR/results.json"\n')
        self.rebuild()
        seen = {}

        def gh(*args: str, root: Path | None = None) -> str:
            seen[args[0]] = os.environ.get("GH_TOKEN")
            return self.github.gh(*args, root=root)

        with mock.patch.dict(os.environ, TOKENS), mock.patch.object(hand_run, "gh", gh):
            self.assertEqual(self.start(LINUX)[0], 0)
        self.assertEqual(seen, dict.fromkeys(("repo", "api", "run", "workflow"), "secret"))

    def test_the_check_sees_only_the_chosen_gpu(self) -> None:
        names = ("GPU_DEVICE_INDEX", "CUDA_VISIBLE_DEVICES")
        self.assertEqual(self.shown(names, {"CUDA_VISIBLE_DEVICES": "3"}, "--device-index", "1"), "0 1")
        self.assertEqual(self.shown(names, {"CUDA_VISIBLE_DEVICES": "3"}), "0 0")
        self.assertEqual(hand_run.chosen_gpu("migraphx", 2), {"GPU_DEVICE_INDEX": "0", "HIP_VISIBLE_DEVICES": "2"})

    def test_windows_hands_the_same_facts_to_the_repositorys_script(self) -> None:
        self.build(WINDOWS)
        seen: dict[str, Any] = {}

        def powershell(command: list[str], *, timeout: float, env: dict[str, str]) -> None:
            seen.update(script=command[-1], timeout=timeout, folder=Path.cwd(), **env)
            (Path(env["GPU_EVIDENCE_DIR"]) / "results.json").write_text('{"camera": "gpu"}', encoding="utf-8")

        with (
            mock.patch.object(hand_run.driver.process, "run_process", powershell),
            mock.patch.dict(os.environ, {"ANTFRASTRUCTURE_DIR": "/elsewhere", **TOKENS}),
        ):
            code, _, wrong = self.start(WINDOWS, "--device-index", "1")
        self.assertEqual((code, wrong), (0, ""))
        self.assertEqual((Path(seen["script"]), seen["folder"]), (self.repository.root / "Check-Gpu.ps1", self.repository.root))
        facts = ("GPU_VARIANT", "GPU_VENDOR", "GPU_ARCH", "GPU_PROVIDER", "GPU_DEVICE_INDEX")
        self.assertEqual([seen[fact] for fact in facts], [WINDOWS, "amd", "x64", "directml", "1"])
        self.assertEqual({"ANTFRASTRUCTURE_DIR", *TOKENS} & set(seen), set())
        self.assertEqual([filed["variant"] for filed in self.github.filed], [WINDOWS])
        self.assertEqual(list((self.work / "try-1/scratch").iterdir()), [])

    def test_a_windows_check_on_nvidia_finds_cuda_before_the_download(self) -> None:
        variant = "windows-nvidia-x64"
        config = json.loads(json.dumps(CONFIG).replace(WINDOWS, variant))
        self.repository.write(".github/gpu-packages.json", json.dumps(config))
        self.rebuild()
        self.build(variant)
        paths: list[str] = []

        def powershell(_command: list[str], *, timeout: float, env: dict[str, str]) -> None:
            self.assertGreater(timeout, 0)
            paths.append(env["PATH"])
            (Path(env["GPU_EVIDENCE_DIR"]) / "results.json").write_text('{"camera": "gpu"}', encoding="utf-8")

        libraries = self.folder / "cuda"
        libraries.mkdir()
        os.environ["GPU_CUDA_LIBS"] = str(libraries)
        with mock.patch.object(hand_run.driver.process, "run_process", powershell):
            self.refused(r"no folder of PATH has CUDA's cublas64_\d+\.dll; .* in GPU_CUDA_LIBS", variant)
            self.assertFalse((self.work / "candidate.zip").exists())
            major = hand_run.cuda_pins()["CUDA"].split(".")[0]
            (libraries / f"cublas64_{major}.dll").touch()
            self.assertEqual(self.start(variant)[::2], (0, ""))
        self.assertEqual(paths[0].split(os.pathsep)[0], str(libraries))

    def test_a_machine_that_cannot_prove_the_package_is_refused_first(self) -> None:
        with mock.patch.object(hand_run.platform, "machine", return_value="aarch64"):
            self.refused("needs a linux x64 machine")
        with mock.patch.object(hand_run.shutil, "which", lambda tool: None if tool in {"gh", "bash"} else tool):
            self.refused("missing: gh, bash")
        self.refused("ships no linux-nvidia-arm64", "linux-nvidia-arm64")
        self.assertFalse(self.work.exists())

    def test_the_checkout_is_the_runs_clean_commit(self) -> None:
        self.refused("12a is no run id", run_id="12a")
        self.repository.write("note.txt", "not committed")
        self.refused("at the run's commit, but has changes: note.txt. Move new files out of it")
        self.repository.commit()
        self.refused(f"git checkout --detach {self.repository.revision}")
        self.assertFalse(self.work.exists())

    def test_only_the_runs_own_upload_is_taken(self) -> None:
        good = self.github.uploads[CANDIDATE]
        for change, message in (
            ({"expired": True}, "has 0 uploads named"),
            ({"digest": None}, "no digest or size"),
            ({"size_in_bytes": 0}, "no digest or size"),
            ({"workflow_run": {**good["workflow_run"], "id": 4712}}, "another run or commit"),
            ({"workflow_run": {**good["workflow_run"], "head_sha": "b" * 40}}, "another run or commit"),
        ):
            self.github.uploads[CANDIDATE] = good | change
            self.refused(message)
        self.github.uploads[CANDIDATE] = good
        self.github.uploads["again"] = good
        self.refused("has 2 uploads named")
        self.refused(f"has 0 uploads named {CANDIDATE}-scope-nightly", LINUX, "--scope", "nightly")
        self.assertFalse(self.work.exists())

    def test_the_clean_host_must_have_checked_the_same_bytes(self) -> None:
        path = self.folder / LINUX / "clean-host-receipt.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        data["files"]["app.deb"] = "0" * 64
        path.write_text(json.dumps(data), encoding="utf-8")
        self.github.upload(f"clean-host-receipt-{CANDIDATE}", path)
        self.refused("the clean host checked other packages")
        self.github.upload(f"producer-receipt-{CANDIDATE}", *self.copied(path, "producer-verified"))
        self.refused("names or hashes do not match")

    def copied(self, path: Path, check: str) -> list[Path]:
        """The receipt of one step as the one of another."""
        data = json.loads(path.read_text(encoding="utf-8"))
        data["identity"]["check"] = check
        copy = self.folder / "producer-receipt.json"
        copy.write_text(json.dumps(data), encoding="utf-8")
        return [copy]

    def test_a_receipt_is_judged_before_it_counts(self) -> None:
        def elsewhere(_root: Path, _package: Any, _identity: Any, _archive: Path, place: Path, _env: Any) -> None:
            self.github.receipt(LINUX, "clean-host-inference", place / "draft.json")

        with mock.patch.object(hand_run, "check_on_linux", elsewhere):
            self.refused("the receipt does not match check")

    def test_a_changed_archive_is_never_opened(self) -> None:
        archive = self.github.uploads[CANDIDATE]["archive"]
        good = archive.read_bytes()
        archive.write_bytes(good + b"x")
        self.refused("digest")
        self.assertFalse((self.work / "try-1/before.json").exists())
        archive.write_bytes(good)
        self.assertEqual((self.start(LINUX)[0], self.tries), (0, ["try-1", "try-2+"]))

    def test_a_full_disk_or_a_folder_in_the_checkout_stops_the_run(self) -> None:
        with mock.patch.object(hand_run, "FLOOR", 1 << 60):
            self.refused("GiB of free space .* name a folder on another drive with --work")
        self.work = self.repository.root / "work"
        self.refused("is in the checkout, which must not change; name another folder")

    def test_the_folder_is_named_after_the_run_the_attempt_the_variant_and_the_scope(self) -> None:
        run, root = hand_run.Run(SLUG, RUN_ID, "a" * 40, "2"), self.repository.root
        with mock.patch.dict(os.environ, {"XDG_CACHE_HOME": str(self.folder), "LOCALAPPDATA": ""}):
            for scope, suffix in (("default", ""), ("nightly", "-scope-nightly")):
                wanted = self.folder / f"gpu-receipts/App-{RUN_ID}-2-{LINUX}{suffix}"
                self.assertEqual(hand_run.open_folder(run, LINUX, scope, None, root), wanted)

    def test_under_wsl_the_check_runs_in_the_familys_image(self) -> None:
        self.wsl.touch()
        os.environ.update(XDG_CACHE_HOME=str(self.folder / "cache"), LOCALAPPDATA="")
        self.refused("the libraries of CUDA and cuDNN, and .*cuda-[0-9.]+-cudnn-[0-9.]+ is not there; add --copy-cuda once")
        self.assertFalse((self.work / "candidate.zip").exists())
        libraries = self.folder / "cuda"
        libraries.mkdir()
        os.environ["GPU_CUDA_LIBS"] = str(libraries)
        root, work = Path("/checkout"), Path("/work")
        variant = hand_run.config.table.variant
        command = hand_run.in_image(root, work, variant(LINUX), ["bash", "-c", "check"], ["GPU_VENDOR"])
        self.assertEqual(command[0], "/usr/bin/nerdctl")
        self.assertRegex(command[-4], r"^ghcr\.io/.+:latest$")
        self.assertEqual(command[-3:], ["bash", "-c", "check"])
        mounts = [word for flag, word in itertools.pairwise(command) if flag == "-v"]
        self.assertEqual(mounts, ["/usr/lib/wsl:/usr/lib/wsl:ro", f"{root}:{root}:ro", f"{work}:{work}", f"{libraries}:/cuda:ro"])
        self.assertLessEqual({"GPU_VENDOR", "LD_LIBRARY_PATH=/cuda:/usr/lib/wsl/lib"}, set(command))
        del os.environ["GPU_CUDA_LIBS"]
        os.environ["GPU_CUDA_LIBS"] = str(libraries)
        self.work = self.folder / "in-image"
        with (
            mock.patch.object(hand_run, "in_image", side_effect=lambda _root, _work, _variant, words, _names: words) as inside,
            mock.patch.dict(os.environ, {**TOKENS, "GITHUB_PAT": "secret"}),
        ):
            self.assertEqual(self.start(LINUX, "--device-index", "1")[0], 0)
        *_, words, names = inside.call_args.args
        self.assertEqual(words[:4], ["bash", "-c", hand_run.LIMITED, "3600"])
        self.assertLessEqual({"GPU_PACKAGE_DIR", "GPU_EVIDENCE_DIR", "CUDA_VISIBLE_DEVICES", *hand_run.JOB}, set(names))
        self.assertEqual({name for name in names if name.startswith("GITHUB_")}, set(hand_run.JOB))

    def test_under_wsl_an_amd_check_gets_the_rocm_image_and_what_it_lacks(self) -> None:
        self.wsl.touch()
        root, variant = Path("/checkout"), hand_run.config.table.variant(AMD)
        command = hand_run.in_image(root, self.folder, variant, ["bash"], [])
        self.assertRegex(command[-5], r"^ghcr\.io/.+:latest-rocm$")
        self.assertEqual(command[-4:], ["env", "-u", "ORT_DYLIB_PATH", "bash"])
        given = {word for flag, word in itertools.pairwise(command) if flag == "-e"}
        self.assertEqual(given, {"LD_LIBRARY_PATH=/usr/lib/wsl/lib", "ROCR_DISABLE_WAIT_TIMEOUT=1"})
        always = ["/usr/lib/wsl:/usr/lib/wsl:ro", f"{root}:{root}:ro", f"{self.folder}:{self.folder}"]
        self.assertEqual([word for flag, word in itertools.pairwise(command) if flag == "-v"], always)
        (self.folder / "pci").mkdir()
        library = self.folder / "librocdxg.so.1"
        os.environ["GPU_ROCDXG_LIB"] = str(library)
        with self.assertRaisesRegex(ValueError, "GPU_ROCDXG_LIB is no file: "):
            hand_run.host_of(variant)
        library.touch()
        command = hand_run.in_image(root, self.folder, variant, ["bash"], [])
        extra = [f"{self.folder / 'pci'}:/sys/bus/pci/devices:ro", f"{library}:/opt/rocm/lib/librocdxg.so.1:ro"]
        self.assertEqual([word for flag, word in itertools.pairwise(command) if flag == "-v"], always + extra)

    def test_under_wsl_the_first_card_is_no_processor_graphics(self) -> None:
        for agents, wanted, index, address in (
            ((CPU, GRAPHICS, CARD), None, 1, "0000:03:00.0"),
            ((CPU, CARD, GRAPHICS), None, 0, "0000:03:00.0"),
            ((CPU, GRAPHICS, CARD), 0, 0, "0000:10:00.0"),
        ):
            card = hand_run.choose_card(hand_run.list_cards(rocminfo(*agents)), wanted)
            self.assertEqual((card.index, card.address), (index, address))
        for agents, wanted, shown in (((CPU, GRAPHICS), None, "0 is AMD Radeon"), ((CPU, CARD), 1, "0 is AMD Radeon RX"), ((CPU,), None, "none")):
            with self.assertRaisesRegex(ValueError, f"no such graphics card under WSL. Its GPUs: {shown}.* --device-index"):
                hand_run.choose_card(hand_run.list_cards(rocminfo(*agents)), wanted)

    def test_the_libraries_of_cuda_are_copied_once_and_only_whole(self) -> None:
        self.wsl.touch()
        os.environ.update(XDG_CACHE_HOME=str(self.folder / "cache"), LOCALAPPDATA="")
        ask, copies = hand_run.ask, []

        def engine(command: list[str], hint: str, **options: Any) -> str:
            if command[1] != "run":
                return ask(command, hint, **options)
            copies.append(command)
            Path(command[command.index("-v") + 1].removesuffix(":/copy"), "libcudart.so.13").touch()
            if len(copies) == 1:
                raise ValueError("no space left")
            return ""

        def in_image(_root: Path, _work: Path, variant: Any, words: list[str], _names: list[str]) -> list[str]:
            mount = hand_run.host_of(variant)[1]
            self.assertTrue(Path(mount.removesuffix(":/cuda:ro"), "libcudart.so.13").is_file())
            return words

        with mock.patch.object(hand_run, "ask", engine), mock.patch.object(hand_run, "in_image", in_image):
            self.refused("no space left", LINUX, "--copy-cuda")
            self.assertEqual(list((self.folder / "cache/gpu-receipts").iterdir()), [])
            for words in (("--copy-cuda",), ("--copy-cuda",), ()):
                self.work = Path(tempfile.mkdtemp(dir=self.folder))
                self.assertEqual(self.start(LINUX, *words)[::2], (0, ""))
        self.assertEqual(len(copies), 2)
        self.assertRegex(copies[1][-4], r"^ghcr\.io/.+:latest-nvidia$")
        self.assertIn("/usr/local/cuda/lib64/lib*.so.* /usr/lib/*-linux-gnu/libcudnn*.so.* /copy/", copies[1][-1])

    def amd_under_wsl(self, copy: str, *words: str) -> tuple[int, str, list[str]]:
        """Check an AMD candidate under WSL with a command in place of the copy, and list what ran in the image."""
        if AMD not in hand_run.config.load(self.repository.root).packages:
            shipped = {"candidate": f"unverified-app-{AMD}", "release": f"app-gpu-{AMD}", "profile": 'bash check.sh "$GPU_PACKAGE_DIR"'}
            config = {**CONFIG, "variants": {**CONFIG["variants"], AMD: shipped}}
            self.repository.write(".github/gpu-packages.json", json.dumps(config))
            self.rebuild()
            self.build(AMD)
            self.wsl.touch()
        (self.folder / "rocminfo.txt").write_text(rocminfo(CPU, GRAPHICS, CARD), encoding="utf-8")
        ran, build, show = [], hand_run.in_image, hand_run.show_card

        def in_image(root: Path, work: Path, variant: Any, inside: list[str], names: list[str]) -> list[str]:
            command = build(root, work, variant, inside, names)
            handed = [word for flag, word in itertools.pairwise(command) if flag == "-e"]
            if "rocminfo" in inside:
                ran.append("rocminfo")
                return ["bash", "-c", 'cat "$0"', (self.folder / "rocminfo.txt").as_posix()]
            self.assertIn(f"{work / 'pci'}:/sys/bus/pci/devices:ro", command)
            ran.append("copy" if "python3" in inside else "check")
            started = [*inside[:3], "bash", "-c", copy] if "python3" in inside else inside
            # A container knows only what it is handed.
            kept = " ".join(f'{name}="${{{name}:-}}"' for name in handed if "=" not in name)
            return ["bash", "-c", f'exec env -i PATH="$PATH" {kept} "$@"', "_", *(word for word in handed if "=" in word), *started]

        def show_card(folder: Path, card: Any) -> None:
            # Windows takes no colon in a name.
            show(folder, card if os.name == "posix" else card._replace(address=card.address.replace(":", "-")))

        with mock.patch.object(hand_run, "in_image", in_image), mock.patch.object(hand_run, "show_card", show_card):
            code, _, wrong = self.start(AMD, *words)
        return code, wrong, ran

    def test_under_wsl_an_amd_card_that_hangs_ends_the_run_before_the_download(self) -> None:
        with mock.patch.object(hand_run, "CARD_TIMEOUT", 2):
            code, wrong, ran = self.amd_under_wsl("sleep 60")
        self.assertEqual((code, ran, self.github.filed), (1, ["rocminfo", "copy"], []))
        self.assertFalse((self.work / "candidate.zip").exists())
        self.assertRegex(wrong, "RX 9070 XT hangs: .* over 2 seconds.* Pull the image again.*build-rocdxg.sh NEW_DIR.*GPU_ROCDXG_LIB=NEW_DIR/")

    def test_under_wsl_an_amd_card_that_answers_still_needs_the_whole_check(self) -> None:
        code, wrong, ran = self.amd_under_wsl("exit 1")
        self.assertEqual((code, ran, self.github.filed), (1, ["rocminfo", "copy"], []))
        self.assertRegex(wrong, "RX 9070 XT took no HIP copy.*build-rocdxg.sh")
        answers = '[ "$ROCR_VISIBLE_DEVICES $HIP_VISIBLE_DEVICES $ROCR_DISABLE_WAIT_TIMEOUT" = "1 0 1" ]'
        self.assertEqual(self.amd_under_wsl(answers), (0, "", ["rocminfo", "copy", "check"]))
        self.assertEqual([filed["variant"] for filed in self.github.filed], [AMD])
        self.repository.write("check.sh", "exit 3\n")
        self.rebuild()
        self.build(AMD)
        code, wrong, ran = self.amd_under_wsl(answers)
        self.assertEqual((code, ran, len(self.github.filed)), (1, ["rocminfo", "copy", "check"], 1))
        self.assertIn("failed with exit status 3", wrong)

    def test_under_wsl_the_check_sees_the_card_that_the_copy_reached(self) -> None:
        names = ("ROCR_VISIBLE_DEVICES", "HIP_VISIBLE_DEVICES", "GPU_DEVICE_INDEX", "PROFILE_GPU_TIMEOUT")
        self.assertEqual(self.amd_under_wsl("exit 0")[0], 0)
        values = " ".join(f"${{{name}:-none}}" for name in names)
        self.repository.write("check.sh", f'echo "{values}" > "$GPU_EVIDENCE_DIR/seen.txt"\n')
        for words, seen in (((), "1 0 0 2700"), (("--device-index", "0"), "0 0 0 2700")):
            self.rebuild()
            self.build(AMD)
            with mock.patch.dict(os.environ, {"ROCR_VISIBLE_DEVICES": "7", "HIP_VISIBLE_DEVICES": "7"}):
                self.assertIn("needs the results of the hand run", self.amd_under_wsl("exit 0", *words)[1])
            self.assertEqual((self.evidence / "seen.txt").read_text(encoding="utf-8").strip(), seen)
        [entry] = (self.work / "try-1/pci").iterdir()
        facts = {path.name: path.read_text(encoding="utf-8") for path in entry.iterdir()}
        self.assertEqual(facts, {"class": "0x030000\n", "vendor": "0x1002\n", "device": "0x13c0\n"})

    def test_a_check_that_compiles_for_the_card_gets_more_time(self) -> None:
        names = ("PROFILE_GPU_TIMEOUT",)
        self.assertEqual((self.shown(names, {}), self.shown(names, {names[0]: "9000"})), ("2700", "9000"))
        self.assertEqual([hand_run.limit_of(provider) for provider in ("cuda", "directml", "migraphx")], [3600, 3600, 14400])


if __name__ == "__main__":
    unittest.main()
