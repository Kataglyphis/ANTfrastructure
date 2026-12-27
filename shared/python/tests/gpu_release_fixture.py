# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""A repository with GPU packages and the GitHub that builds them, with fake packages and no network."""

from __future__ import annotations

import hashlib
import importlib
import itertools
import json
import os
import subprocess
import sys
import zipfile
from argparse import Namespace
from pathlib import Path
from typing import Any

PYTHON = Path(__file__).resolve().parents[1]
ROOT = PYTHON.parents[1]
sys.path.insert(0, str(PYTHON))
candidate = importlib.import_module("gpu_candidate")
packages = importlib.import_module("gpu_packages")
receipt = importlib.import_module("gpu_artifact_receipt")

SLUG = "Owner/App"
RUN_ID = "4711"
FILES = {
    "linux-nvidia-x64": ("app.deb", "app.tar.gz", "app.AppImage"),
    "linux-amd-x64": ("app.deb", "app.tar.gz", "app.AppImage"),
    "windows-amd-x64": ("app.msi", "app.msix", "app-testcert.cer"),
    "windows-nvidia-x64": ("app.msi", "app.msix", "app-testcert.cer"),
}
CONFIG: dict[str, Any] = {
    "schema_version": 1,
    "results": "check_results.py",
    "clean-host": ["self-check"],
    "variants": {
        "linux-nvidia-x64": {
            "candidate": "unverified-app-linux-nvidia-x64",
            "release": "app-gpu-linux-nvidia-x64",
            "profile": 'bash check.sh "$GPU_PACKAGE_DIR"',
        },
        "linux-nvidia-arm64": {"candidate": "unverified-app-linux-nvidia-arm64"},
        "windows-amd-x64": {
            "candidate": "unverified-app-windows-amd-x64",
            "release": "app-gpu-windows-amd-x64",
            "layout": "installers",
            "profile": "Check-Gpu.ps1",
        },
    },
}
# What a repository's own check leaves behind: a proof of what it saw, and the results it wants judged.
CHECK = """set -eu
cat "$1"/app.deb > /dev/null
echo "$GPU_VARIANT $GPU_VENDOR $GPU_ARCH $GPU_PROVIDER $GPU_DEVICE_INDEX $GITHUB_RUN_ID" > "$GPU_EVIDENCE_DIR/seen.txt"
echo '{"camera": "gpu"}' > "$GPU_EVIDENCE_DIR/results.json"
"""
RESULTS = """import json, os, sys
sys.path.insert(0, os.environ["ANTFRASTRUCTURE_DIR"] + "/shared/python")
from gpu_artifact_receipt import unique_object
mode, path, option, variant = sys.argv[1:]
data = json.load(open(path), object_pairs_hook=unique_object)
sys.exit(0 if (mode, option, data) == ("check", "--variant", {"camera": "gpu"}) else 1)
"""


class Repository:
    """A checkout with its GPU packages' names, at the commit that the run built."""

    def __init__(self, root: Path, config: dict[str, Any] | None = None) -> None:
        self.root = root
        (root / ".github").mkdir(parents=True)
        self.write(".github/gpu-packages.json", json.dumps(config or CONFIG))
        self.write("check.sh", CHECK)
        self.write("Check-Gpu.ps1", "exit 0\n")
        self.write("check_results.py", RESULTS)
        self.git("init", "-q")
        self.revision = self.commit()

    def write(self, name: str, text: str) -> None:
        """One file of the checkout, with the line ends Bash needs."""
        (self.root / name).write_bytes(text.encode())

    def git(self, *args: str) -> str:
        """Run git without the machine's own configuration of names and hooks."""
        name = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "core.hooksPath=", "-c", "core.autocrlf=false"]
        return subprocess.run(["git", "-C", str(self.root), *name, *args], check=True, stdout=subprocess.PIPE, text=True).stdout.strip()

    def commit(self) -> str:
        """Record the checkout and return its commit."""
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "state")
        return self.git("rev-parse", "HEAD")


class GitHub:
    """One run's uploads, and the answers of gh about them."""

    def __init__(self, root: Path, repository: Repository, attempt: str = "2") -> None:
        self.root = root
        self.repository = repository
        self.attempt = attempt
        self.uploads: dict[str, dict[str, Any]] = {}
        self.numbers = itertools.count(100)
        self.filed: list[dict[str, str]] = []

    def job(self) -> dict[str, str]:
        """The environment that every job of the run has."""
        return {
            "GITHUB_REPOSITORY": SLUG,
            "GITHUB_SHA": self.repository.revision,
            "GITHUB_RUN_ID": RUN_ID,
            "GITHUB_RUN_ATTEMPT": self.attempt,
        }

    def upload(self, name: str, *files: Path) -> dict[str, Any]:
        """Keep files as one flat artifact, as upload-artifact does."""
        number = next(self.numbers)
        archive = self.root / f"upload-{number}.zip"
        with zipfile.ZipFile(archive, "w") as stream:
            for file in files:
                stream.write(file, file.name)
        self.uploads[name] = {
            "id": number,
            "name": name,
            "expired": False,
            "digest": "sha256:" + hashlib.sha256(archive.read_bytes()).hexdigest(),
            "size_in_bytes": archive.stat().st_size,
            "workflow_run": {"id": int(RUN_ID), "head_sha": self.repository.revision},
            "archive": archive,
        }
        return self.uploads[name]

    def extract(self, name: str, folder: Path) -> Path:
        """Download one artifact by its name."""
        with zipfile.ZipFile(self.uploads[name]["archive"]) as stream:
            stream.extractall(folder)
        return folder

    def build(self, variant: str) -> str:
        """Do what the build and the clean host do for one variant, and return the candidate's name."""
        package = packages.load(self.repository.root).packages[variant]
        name = package.upload(self.attempt)
        made = self.root / f"made-{variant}"
        made.mkdir()
        for file in FILES[variant]:
            (made / file).write_bytes(f"{file} of {variant}".encode())
        facts = {"platform": package.variant.platform, "vendor": package.variant.vendor, "arch": package.variant.arch}
        staged = self.root / f"staged-{variant}"
        candidate.stage(Namespace(**facts, directory=staged, layout=package.layout, packages=f"{made}/*\n"))
        upload = self.upload(name, *sorted(staged.iterdir()))
        producer = self.root / f"{variant}/producer-receipt.json"
        producer.parent.mkdir()
        same = {**facts, "artifact_id": str(upload["id"]), "artifact_digest": upload["digest"]}
        candidate.record(Namespace(**same, directory=staged, receipt=producer))
        self.upload(f"producer-receipt-{name}", producer)
        self.upload(f"clean-host-receipt-{name}", self.receipt(variant, "clean-host-inference", producer.parent / "clean-host-receipt.json"))
        return name

    def receipt(self, variant: str, check: str, path: Path) -> Path:
        """A receipt of another check for the same bytes and the same upload."""
        data = receipt.read_receipt(self.root / f"{variant}/producer-receipt.json")
        receipt.write_receipt(path, {**data["identity"], "check": check}, data["files"])
        return path

    def gh(self, *args: str, root: Path | None = None) -> str:
        """Answer like gh; an unknown question is an error of the test."""
        if args[:2] == ("repo", "view"):
            assert root == self.repository.root, f"gh must look at the checkout, not at {root}"
            return SLUG
        if args[:2] == ("api", f"repos/{SLUG}/actions/runs/{RUN_ID}"):
            return json.dumps({"head_sha": self.repository.revision, "run_attempt": int(self.attempt)})
        if args[0] == "api" and "/artifacts?" in args[1]:
            wanted = args[1].partition("&name=")[2]
            listed = [{key: value for key, value in row.items() if key != "archive"} for row in self.uploads.values() if row["name"] == wanted]
            return json.dumps({"artifacts": listed})
        if args[:3] == ("run", "download", RUN_ID):
            self.extract(args[args.index("-n") + 1], Path(args[args.index("-D") + 1]))
            return ""
        if args[:3] == ("workflow", "run", "gpu-receipt.yml"):
            assert args[args.index("--ref") + 1] == "develop"
            self.filed.append(dict(word.split("=", 1) for flag, word in itertools.pairwise(args) if flag == "-f"))
            return ""
        raise AssertionError(f"unexpected question to gh: {args}")

    def save(self, address: str, path: Path) -> None:
        """Give out an upload's raw archive."""
        found = [row for row in self.uploads.values() if address == f"repos/{SLUG}/actions/artifacts/{row['id']}/zip"]
        path.write_bytes(found[0]["archive"].read_bytes())


def outputs(path: Path) -> dict[str, str]:
    """The one-line outputs that a step wrote."""
    return dict(line.split("=", 1) for line in path.read_text(encoding="utf-8").splitlines() if "=" in line)


def without_job() -> dict[str, str]:
    """This process's environment without what a real job would add to it."""
    return {key: value for key, value in os.environ.items() if not key.startswith(("GITHUB_", "GPU_"))}
