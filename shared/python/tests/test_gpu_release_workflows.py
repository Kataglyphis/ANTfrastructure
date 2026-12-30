#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The workflows and the action around a GPU package: the names they share and the shell they run, without GitHub."""

import importlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
import zipfile
from pathlib import Path
from typing import Any
from unittest import mock

from gpu_release_fixture import FILES, PYTHON, ROOT, RUN_ID, SLUG, GitHub, Repository, outputs, packages, without_job

sys.path.insert(0, str(ROOT / "linux/scripts"))
conventions = importlib.import_module("verify_workflow_conventions")
# Windows searches System32 first, whose bash.exe is WSL's launcher.
BASH = shutil.which("bash") or "bash"
WORKFLOWS = ROOT / ".github/workflows"
ACTIONS = ROOT / ".github/actions"
LINUX, WINDOWS = "linux-nvidia-x64", "windows-amd-x64"
HUB_ACTION = re.compile(r"Kataglyphis/ANTfrastructure/\.github/actions/([a-z-]+)@develop")


def plain(node: Any) -> Any:
    """The reader's nodes without their line numbers."""
    if isinstance(node, dict):
        return {key: plain(value) for key, (value, _) in node.items()}
    return [plain(item) for item in node] if isinstance(node, list) else node


class File:
    """One workflow or composite action, with its steps by name."""

    def __init__(self, path: Path, job: str = "") -> None:
        self.lines = path.read_text(encoding="utf-8").splitlines()
        self.document = conventions.load_yaml(path)
        self.data = plain(self.document)
        self.job = self.data["jobs"][job] if job else self.data["runs"]
        nodes = conventions.value(self.document, "jobs") if job else self.document
        self.nodes: Any = conventions.value(conventions.value(nodes, job or "runs"), "steps")
        self.steps = {step["name"]: step for step in self.job["steps"]}

    def script(self, name: str) -> str:
        """The shell block of a step."""
        node = next(node for node in self.nodes if conventions.value(node, "name") == name)
        start = conventions.line_of(node, "run")
        indent = len(self.lines[start]) - len(self.lines[start].lstrip())
        rows = []
        for line in self.lines[start:]:
            if line.strip() and len(line) - len(line.lstrip()) < indent:
                break
            rows.append(line)
        return textwrap.dedent("\n".join(rows))


def evaluate(word: str, known: dict[str, str]) -> str:
    """GitHub's expressions, as far as these files use them; an unknown name is an error of the workflow."""
    first, both, second = word.partition(" && ")
    if both:
        return evaluate(second, known) if evaluate(first, known) else ""
    if word.startswith("'"):
        return word.strip("'")
    if match := re.fullmatch(r"format\('(.*)', (.*)\)", word):
        return match[1].replace("{0}", evaluate(match[2], known))
    return known[word]


def text(template: str, known: dict[str, str]) -> str:
    """A value of a file with its expressions filled in."""
    return re.sub(r"\$\{\{ (.*?) \}\}", lambda match: evaluate(match[1], known), template)


UNTESTED = "fromJSON(needs.select.outputs.untested)"


class ReleaseWorkflowTest(unittest.TestCase):
    """One run builds two candidates; every file must name them alike."""

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        self.repository = Repository(self.folder / "checkout")
        self.github = GitHub(self.folder, self.repository)
        self.promote = File(WORKFLOWS / "gpu-promote.yml", "promote")

    def build(self, variant: str) -> str:
        """Let the run build one candidate and check it on a clean host."""
        with mock.patch.dict(os.environ, self.github.job()):
            return self.github.build(variant)

    def promotion(self, variant: str) -> dict[str, str]:
        """What GitHub knows when a promotion job starts."""
        row = packages.load(self.repository.root).packages[variant].row()
        known = {f"matrix.{key}": value for key, value in row.items()}
        known |= {"github.run_attempt": "2", "github.run_id": RUN_ID, "needs.select.outputs.suffix": "", f"contains({UNTESTED}, matrix.variant)": "false", "runner.temp": "/temp"}
        return known | {"env.CANDIDATE": text(self.promote.job["env"]["CANDIDATE"], known)}

    def shell(self, script: str, env: dict[str, str]) -> tuple[int, dict[str, str], str]:
        """Run a step's block as its job does, in the checkout with the hub's files beside it."""
        tools = self.repository.root / "antfrastructure-tools/shared"
        if not tools.exists():
            shutil.copytree(PYTHON, tools / "python", ignore=shutil.ignore_patterns("tests", "__pycache__"))
            shutil.copytree(ROOT / "shared/contracts", tools / "contracts")
        output = self.folder / "output"
        output.write_text("", encoding="utf-8")
        job = {**without_job(), **self.github.job(), "GITHUB_OUTPUT": str(output), "RUNNER_TEMP": str(self.folder)}
        # Git Bash has no python3, and this test needs the Python that runs it.
        block = f'python3() {{ {shlex.quote(sys.executable)} "$@"; }}\n{script}'
        done = subprocess.run(
            [BASH, "-e", "-o", "pipefail", "-c", block], cwd=self.repository.root, env={**job, **env}, capture_output=True, text=True, check=False
        )
        return done.returncode, outputs(output), done.stdout + done.stderr

    def test_the_promotion_asks_for_what_the_build_and_the_clean_host_upload(self) -> None:
        action = File(ACTIONS / "upload-gpu-candidate/action.yml")
        for variant, workflow, job in ((LINUX, "clean-host.yml", "check"), (WINDOWS, "windows-clean-host.yml", "check")):
            name = self.build(variant)
            known = self.promotion(variant)
            self.assertEqual(known["env.CANDIDATE"], name)
            named = {"inputs.name": name}
            self.assertEqual(text(action.steps["Upload the candidate"]["with"]["name"], named), name)
            clean = File(WORKFLOWS / workflow, job).steps["Upload the clean host's receipt"]["with"]
            files = {
                text(action.steps["Upload the receipt"]["with"]["name"], named): action.steps["Upload the receipt"]["with"]["path"],
                text(clean["name"], {"inputs.artifact": name}): clean["path"],
            }
            for step in ("Download the build's receipt", "Download the clean host's receipt"):
                asked = text(self.promote.steps[step]["with"]["name"], known)
                with zipfile.ZipFile(self.github.uploads[asked]["archive"]) as archive:
                    self.assertEqual(archive.namelist(), [files.pop(asked).rpartition("/")[2]])
            self.assertEqual(files, {})

    def test_the_scope_ends_every_name(self) -> None:
        known = self.promotion(LINUX) | {"needs.select.outputs.suffix": "-scope-nightly"}
        name = packages.load(self.repository.root).packages[LINUX].upload("2", "nightly")
        self.assertEqual(text(self.promote.job["env"]["CANDIDATE"], known), name)
        self.assertEqual(text(self.promote.steps["Upload the promoted packages"]["with"]["name"], known), "app-gpu-linux-nvidia-x64-scope-nightly")

    def test_a_promotion_starts_for_every_package_that_ships(self) -> None:
        select = File(WORKFLOWS / "gpu-promote.yml", "select")
        written = self.shell(select.steps["Read the packages"]["run"], {})[1]
        rows = json.loads(written["matrix"])["include"]
        self.assertEqual([row["variant"] for row in rows], [LINUX, WINDOWS])
        scope = select.steps["Read the scope's suffix"]
        given = {name: text(value, {"inputs.invocation-scope": "nightly"}) for name, value in scope["env"].items()}
        self.assertEqual(self.shell(scope["run"], given)[:2], (0, {"suffix": "-scope-nightly"}))
        self.assertEqual(self.promote.job["strategy"]["matrix"], "${{ fromJSON(needs.select.outputs.matrix) }}")

    def test_a_filed_receipt_has_the_name_the_promotion_looks_for(self) -> None:
        filed = File(WORKFLOWS / "gpu-receipt.yml", "file").steps["Keep the receipt for the release"]["with"]["name"]
        wanted = self.promote.steps["List the filed hand receipts"]["env"]["HAND_RECEIPT"]
        names = set()
        # Two scopes of one run have the same variant and attempt, but each has an upload of its own.
        for upload in ("31", "32"):
            known = {"inputs.run-id": RUN_ID, "inputs.variant": LINUX}
            known |= {"steps.receipt.outputs.run-attempt": "2", "steps.receipt.outputs.artifact-id": upload}
            names.add(text(filed, known))
            self.assertEqual(text(filed, known), text(wanted, self.promotion(LINUX) | {"steps.producer.outputs.artifact-id": upload}))
        self.assertEqual(len(names), 2)

    def test_the_promotion_stages_what_the_clean_host_and_the_owner_checked(self) -> None:
        for variant, layout in ((LINUX, ""), (WINDOWS, "installers")):
            row = packages.load(self.repository.root).packages[variant].row()
            producer = {name: f"the producer's {name}" for name in ("artifact-id", "artifact-digest", "artifact-files")}
            known = self.promotion(variant) | {f"steps.producer.outputs.{name}": value for name, value in producer.items()}
            known |= {"steps.archive.outputs.path": "/temp/archive/one.zip", "steps.hand.outputs.artifact-id": "90", "steps.hand.outputs.run-id": "9", "github.token": "token"}
            given = {name: {key: text(value, known) for key, value in step.get("with", {}).items()} for name, step in self.promote.steps.items()}
            facts = {"gpu-platform": row["platform"], "gpu-vendor": row["vendor"], "gpu-arch": row["arch"]}
            self.assertEqual(
                given["Compare the receipt with the upload"],
                {**facts, "artifact-name": known["env.CANDIDATE"], "receipt": "/temp/producer/producer-receipt.json", "package-layout": layout},
            )
            self.assertEqual(
                given["Stage only the bytes that both receipts name"],
                {
                    **facts,
                    **producer,
                    "archive": "/temp/archive/one.zip",
                    "clean-receipt": "/temp/clean-host/clean-host-receipt.json",
                    "gpu-receipt": "/temp/hand/receipt.json",
                    "untested": "false",
                    "output": "/temp/staged",
                    "max-uncompressed-bytes": row["max-uncompressed-bytes"],
                    "max-compression-ratio": row["max-compression-ratio"],
                },
            )
            always = {"digest-mismatch": "error"}
            for step, wanted in (
                ("Download the build's receipt", {"path": "/temp/producer", "name": f"producer-receipt-{known['env.CANDIDATE']}"}),
                ("Download the candidate's archive by ID", {"path": "/temp/archive", "artifact-ids": producer["artifact-id"], "skip-decompress": "true"}),
                ("Download the clean host's receipt", {"path": "/temp/clean-host", "name": f"clean-host-receipt-{known['env.CANDIDATE']}"}),
                ("Download the hand receipt", {"path": "/temp/hand", "artifact-ids": "90", "run-id": "9", "github-token": "token"}),
            ):
                self.assertEqual(given[step], {**always, **wanted}, step)
            self.assertEqual(
                given["Upload the promoted packages"],
                {"name": row["release"], "path": "/temp/staged/*", "compression-level": "0", "overwrite": "false", "if-no-files-found": "error"},
            )

    def test_only_a_receipt_of_this_run_and_package_is_filed(self) -> None:
        upload = self.github.uploads[self.build(LINUX)]
        receipt = self.github.receipt(LINUX, "gpu-model-inference", self.folder / "hand.json").read_text(encoding="utf-8")
        script = File(WORKFLOWS / "gpu-receipt.yml", "file").script("Check that the receipt names this run and package")
        given = {"RUN_ID": RUN_ID, "VARIANT": LINUX, "RECEIPT": receipt, "RESULTS": '{"camera": "gpu"}'}
        for case, change, expected in (
            ("another run", {"RUN_ID": "4712"}, "does not match run_id"),
            ("refused results", {"RESULTS": "{}"}, "refused the results"),
            ("no results", {"RESULTS": ""}, "needs the results"),
            ("text that would be shell", {"RECEIPT": '$(exit 0)"; exit 0; "'}, "GPU hand receipt:"),
        ):
            code, written, said = self.shell(script, given | change)
            self.assertEqual((code, written), (1, {}), case)
            self.assertIn(expected, said, case)
            shutil.move(self.folder / "receipt", self.folder / case)
        self.assertEqual(self.shell(script, given)[:2], (0, {"run-attempt": "2", "artifact-id": str(upload["id"])}))
        self.assertEqual(sorted(path.name for path in (self.folder / "receipt").iterdir()), ["receipt.json", "results.json"])

    def test_the_promotion_says_who_must_file_a_receipt(self) -> None:
        script = self.promote.script("Pick the newest receipt that the repository's owner filed")
        runs = self.folder / "hand-runs.json"
        row = {"run_id": 9, "artifact_id": 90, "actor": "Owner", "triggering_actor": "Owner"}
        given = {"OWNER": "Owner", "VARIANT": LINUX}
        runs.write_text(json.dumps([row]), encoding="utf-8")
        self.assertEqual(self.shell(script, given)[:2], (0, {"run-id": "9", "artifact-id": "90"}))
        runs.write_text(json.dumps([row | {"actor": "someone"}]), encoding="utf-8")
        code, written, said = self.shell(script, given)
        self.assertEqual((code, written), (1, {}))
        self.assertIn(f"::error::Owner filed no receipt for {LINUX} of run {RUN_ID}, attempt 2", said)

    def test_only_the_named_version_ships_without_a_check_on_a_card(self) -> None:
        select = File(WORKFLOWS / "gpu-promote.yml", "select")
        script = select.script("Read the owner's exception for this version")
        self.assertEqual(select.job["outputs"]["untested"], "${{ steps.untested.outputs.untested }}")
        (self.repository.root / "pubspec.yaml").write_text("name: app\nversion: 2.5.1+9\n", encoding="utf-8")
        tools = self.repository.root / "antfrastructure-tools/linux/scripts"
        shutil.copytree(ROOT / "linux/scripts/02-toolchain/rust", tools / "02-toolchain/rust")
        shutil.copytree(ROOT / "linux/scripts/01-core", tools / "01-core")
        given = {"UNTESTED_PACKAGES": "shipped", "VERSION_FILE": "pubspec.yaml"}
        shipped = [row.variant.name for row in packages.load(self.repository.root).select("shipped")]
        for named, untested in (("", []), ("2.5.0", []), ("2.5", []), ("2.5.1", shipped)):
            code, written, said = self.shell(script, {**given, "UNTESTED_VERSION": named})
            self.assertEqual((code, json.loads(written["untested"])), (0, untested), f"{named}: {said}")
            self.assertEqual("::warning::" in said, bool(untested), named)
        self.assertEqual(self.shell(script, {**given, "UNTESTED_VERSION": "2.5.1", "VERSION_FILE": "gone.yaml"})[1], {})
        given["UNTESTED_VERSION"] = "2.5.1"
        _, written, _ = self.shell(script, {**given, "UNTESTED_PACKAGES": LINUX})
        self.assertEqual(json.loads(written["untested"]), [LINUX], "the others still need their receipts")
        self.assertEqual(self.shell(script, {**given, "UNTESTED_PACKAGES": "nvidea"})[:2], (1, {}), "a typing error excuses nothing")
        skipped = [name for name, step in self.promote.steps.items() if "if" in step]
        self.assertEqual(
            skipped, ["List the filed hand receipts", "Pick the newest receipt that the repository's owner filed", "Download the hand receipt"]
        )
        self.assertEqual({self.promote.steps[name]["if"] for name in skipped}, {f"${{{{ !contains({UNTESTED}, matrix.variant) }}}}"})

    def test_the_promotion_opens_one_raw_archive_only(self) -> None:
        script = self.promote.script("Name the raw archive")
        folder = self.folder / "archive"
        folder.mkdir()
        self.assertEqual(self.shell(script, {})[0], 1)
        (folder / "one.zip").touch()
        code, written, _ = self.shell(script, {})
        self.assertEqual((code, Path(written["path"]).name), (0, "one.zip"))
        (folder / ".two").touch()
        self.assertEqual(self.shell(script, {})[0], 1)

    def test_only_staged_bytes_get_a_name_that_a_release_collects(self) -> None:
        steps = list(self.promote.steps)
        stage = self.promote.steps["Stage only the bytes that both receipts name"]
        upload = self.promote.steps["Upload the promoted packages"]
        self.assertEqual(steps[-2:], [stage["name"], upload["name"]])
        self.assertEqual(upload["with"]["path"], f"{stage['with']['output']}/*")
        self.assertNotIn("if", upload)
        self.assertEqual(self.promote.job["environment"], "${{ inputs.environment }}")
        for workflow in ("gpu-promote.yml", "gpu-receipt.yml", "clean-host.yml", "windows-clean-host.yml"):
            data = plain(conventions.load_yaml(WORKFLOWS / workflow))
            self.assertLessEqual(data["permissions"].items(), {"contents": "read", "actions": "read"}.items(), workflow)
            self.assertFalse([name for name, job in data["jobs"].items() if "permissions" in job], workflow)

    def test_every_action_call_gives_the_inputs_that_the_action_has(self) -> None:
        calls = 0
        for path in ("gpu-promote.yml", "gpu-receipt.yml", "clean-host.yml", "windows-clean-host.yml"):
            for job in plain(conventions.load_yaml(WORKFLOWS / path))["jobs"].values():
                for step in job["steps"]:
                    match = HUB_ACTION.fullmatch(step.get("uses", ""))
                    if not match:
                        continue
                    calls += 1
                    known = plain(conventions.load_yaml(ACTIONS / match[1] / "action.yml"))["inputs"]
                    required = {name for name, row in known.items() if row.get("required") == "true"}
                    given = set(step.get("with", {}))
                    self.assertLessEqual(required, given, f"{path}: {step['name']}")
                    self.assertLessEqual(given, set(known), f"{path}: {step['name']}")
        self.assertEqual(calls, 7)

    def test_the_linux_check_writes_a_receipt_only_for_a_gpu_candidate(self) -> None:
        clean = File(WORKFLOWS / "clean-host.yml", "check")
        given = clean.steps["Install and start the packages"]["with"]
        receipt = ("artifact-id", "artifact-digest", "artifact-files", "gpu-vendor", "gpu-arch", "gpu-receipt", "max-uncompressed-bytes", "max-compression-ratio")
        none = {f"steps.producer.outputs.{name}": "" for name in receipt[:3]} | {"runner.temp": "/temp", "inputs.gpu-arch": "x64", "inputs.gpu-vendor": ""}
        self.assertEqual({text(given[name], none) for name in receipt}, {""})
        full = none | {f"steps.producer.outputs.{name}": name for name in receipt[:3]} | {"inputs.gpu-vendor": "nvidia"}
        row = packages.load(self.repository.root).packages[LINUX].row()
        self.assertEqual(
            [text(given[name], full) for name in receipt],
            [*receipt[:3], "nvidia", "x64", "/temp/clean-host-receipt.json", row["max-uncompressed-bytes"], row["max-compression-ratio"]],
        )
        for step in ("Download the build's receipt", "Compare the receipt with the upload", "Upload the clean host's receipt"):
            self.assertEqual(clean.steps[step]["if"], "${{ inputs.gpu-vendor != '' }}")

    def test_windows_takes_its_limits_from_the_hub(self) -> None:
        clean = File(WORKFLOWS / "windows-clean-host.yml", "check")
        row = packages.load(self.repository.root).packages[WINDOWS].row()
        given = clean.steps["Run the check on exactly those packages"]["with"]
        self.assertEqual([given[key] for key in ("max-uncompressed-bytes", "max-compression-ratio")], [row["max-uncompressed-bytes"], row["max-compression-ratio"]])

    def test_the_action_brings_the_python_that_a_windows_build_took_away(self) -> None:
        steps = File(ACTIONS / "upload-gpu-candidate/action.yml").steps
        python = steps["Python for a Windows runner"]
        self.assertLess(list(steps).index("Python for a Windows runner"), list(steps).index("Collect the packages"))
        self.assertEqual(python["if"], "${{ inputs.gpu-platform == 'windows' }}")
        self.assertEqual(HUB_ACTION.findall(python["uses"]), ["setup-pinned-python"])

    def test_the_action_uploads_and_records_the_same_folder(self) -> None:
        action = File(ACTIONS / "upload-gpu-candidate/action.yml")
        built = self.folder / "built"
        built.mkdir()
        for name in FILES[LINUX]:
            (built / name).write_text(name, encoding="utf-8")
        facts = {"GPU_PLATFORM": "linux", "GPU_VENDOR": "nvidia", "GPU_ARCH": "x64", "GITHUB_ACTION_PATH": str(ACTIONS / "upload-gpu-candidate")}
        collect = action.script("Collect the packages")
        code, staged, said = self.shell(collect, {**facts, "PACKAGES": f"{built}/*\n", "PACKAGE_LAYOUT": ""})
        self.assertEqual(code, 0, said)
        known = {"steps.stage.outputs.folder": staged["folder"]}
        uploaded = Path(text(action.steps["Upload the candidate"]["with"]["path"], known))
        self.assertEqual(sorted(path.name for path in uploaded.parent.glob(uploaded.name)), sorted(FILES[LINUX]))
        given = {**facts, "FOLDER": staged["folder"], "PYTHON": staged["python"], "ARTIFACT_ID": "31", "ARTIFACT_DIGEST": "sha256:" + "b" * 64}
        code, _, said = self.shell(action.script("Record its bytes"), given)
        self.assertEqual(code, 0, said)
        recorded = json.loads(Path(text(action.steps["Upload the receipt"]["with"]["path"], known)).read_text(encoding="utf-8"))
        self.assertEqual((sorted(recorded["files"]), recorded["identity"]["repository"]), (sorted(FILES[LINUX]), SLUG))
        code, _, said = self.shell(collect, {**facts, "PACKAGES": f"{built}/*.msi", "PACKAGE_LAYOUT": ""})
        self.assertEqual(code, 1)
        self.assertIn("no package matches", said)


if __name__ == "__main__":
    unittest.main()
