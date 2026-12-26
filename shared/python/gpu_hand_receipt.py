#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Check a receipt from a run on the owner's machine, and pick the newest one the owner filed.

check RECEIPT accepts a receipt only for the run and the variant it is filed under, with the results the repository
asks for. pick RUNS names the run whose receipt a promotion uses. See docs/gpu-hand-receipts.md#file-the-receipt
"""

from __future__ import annotations

import argparse
import importlib
import json
import os
import re
import subprocess
import sys
from collections.abc import Mapping
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
receipt = importlib.import_module("gpu_artifact_receipt")
config = importlib.import_module("gpu_packages")

HUB = Path(__file__).resolve().parents[2]
CHECK = "gpu-model-inference"
RUN_ID = re.compile(r"[1-9][0-9]{0,19}")
MAX_RECEIPT = 65536
MAX_RUNS = 1048576


def check(path: Path, name: str, run_id: str, repository: str) -> dict[str, str]:
    """Return the run attempt and the upload the receipt is about, or raise when it is filed under another run, variant or repository."""
    variant = config.table.variant(name)
    if not RUN_ID.fullmatch(run_id):
        raise ValueError("invalid run id")
    if path.stat().st_size > MAX_RECEIPT:
        raise ValueError("the receipt is too large")
    data = receipt.read_receipt(path)
    identity = data["identity"]
    receipt.validate_identity(identity)
    receipt.validate_files(list(data["files"]))
    expected = {
        "repository": repository,
        "run_id": run_id,
        "platform": variant.platform,
        "vendor": variant.vendor,
        "arch": variant.arch,
        "check": CHECK,
    }
    wrong = sorted(key for key, value in expected.items() if identity[key] != value)
    if wrong:
        raise ValueError("the receipt does not match " + ", ".join(wrong))
    return {"run-attempt": identity["run_attempt"], "artifact-id": identity["artifact_id"]}


def check_results(root: Path, results: Path | None, name: str) -> None:
    """Let the repository's own script judge what else its hand run found; without a script there is nothing to file."""
    script = config.load(root).results
    if not script:
        if results is not None:
            raise ValueError(f"{config.CONFIG} names no script that checks results")
        return
    if results is None or not results.is_file():
        raise ValueError(f"{script} needs the results of the hand run, which its check writes to results.json")
    command = [sys.executable, "-I", str(root / script), "check", str(results), "--variant", name]
    # The job that files a receipt has no submodule, so the script reads this ANTfrastructure.
    if subprocess.run(command, check=False, env={**os.environ, "ANTFRASTRUCTURE_DIR": str(HUB)}).returncode:
        raise ValueError(f"{script} refused the results")


def validate(runs: Any) -> None:
    """Raise unless every run has positive ids, two logins and an id of its own."""
    if not isinstance(runs, list) or not all(isinstance(run, dict) for run in runs):
        raise TypeError("the run list is not a list of objects")
    for run in runs:
        for key in ("run_id", "artifact_id"):
            if type(run.get(key)) is not int or run[key] <= 0:
                raise ValueError(f"invalid {key}")
        for key in ("actor", "triggering_actor"):
            if not isinstance(run.get(key), str):
                raise TypeError(f"invalid {key}")
    if len({run["run_id"] for run in runs}) != len(runs):
        raise ValueError("a run is listed twice")


def is_owner(run: dict[str, Any], owner: str) -> bool:
    """A rerun by the owner keeps the first dispatcher's inputs, so both logins must be the owner's."""
    return {run["actor"].casefold(), run["triggering_actor"].casefold()} == {owner.casefold()}


def pick(runs: Any, owner: str) -> tuple[dict[str, Any], list[str]]:
    """Return the owner's newest run and one line for each run it ignores, or raise when the owner filed none."""
    if not owner:
        raise ValueError("no repository owner given")
    validate(runs)
    owned = [run for run in runs if is_owner(run, owner)]
    chosen = max(owned, key=lambda run: run["run_id"], default=None)
    ignored = [
        f"run {run['run_id']}: "
        + ("an older receipt of the owner" if is_owner(run, owner) else f"dispatched by {run['actor']}, triggered by {run['triggering_actor']}, not {owner}")
        for run in sorted(runs, key=lambda run: run["run_id"], reverse=True)
        if run is not chosen
    ]
    if chosen is None:
        raise ValueError(f"no receipt filed by {owner}" + "".join(f"; ignored {line}" for line in ignored))
    return chosen, ignored


def output(values: Mapping[str, object]) -> None:
    """Write a job step's outputs; by hand there is no such file."""
    if "GITHUB_OUTPUT" in os.environ:
        with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8", newline="\n") as stream:
            stream.writelines(f"{key}={value}\n" for key, value in values.items())


def run_check(args: argparse.Namespace) -> None:
    """Judge one receipt and its results, and name the upload it is about."""
    config.load(args.root).package(args.variant)
    about = check(args.path, args.variant, args.run_id, args.repository)
    check_results(args.root, args.results, args.variant)
    print(f"The receipt is about artifact {about['artifact-id']} of attempt {about['run-attempt']}")
    output(about)


def run_pick(args: argparse.Namespace) -> None:
    """Choose one run, and say why the others do not count."""
    if args.path.stat().st_size > MAX_RUNS:
        raise ValueError("the run list is too large")
    chosen, ignored = pick(json.loads(args.path.read_text(encoding="utf-8")), args.owner)
    for line in ignored:
        print(f"Ignored {line}")
    print(f"Using run {chosen['run_id']}, artifact {chosen['artifact_id']}, filed by {chosen['actor']}")
    output({"run-id": chosen["run_id"], "artifact-id": chosen["artifact_id"]})


def main() -> int:
    """Expose both steps to the workflows and to gpu_hand_run.py."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    modes = parser.add_subparsers(dest="mode", required=True)
    checking = modes.add_parser("check")
    checking.add_argument("path", type=Path, metavar="RECEIPT")
    checking.add_argument("--variant", required=True, help="PLATFORM-VENDOR-ARCH, such as linux-nvidia-x64")
    checking.add_argument("--run-id", required=True, help="the run whose candidate the receipt is about")
    checking.add_argument("--repository", required=True)
    checking.add_argument("--results", type=Path, help="what else the hand run found, for a repository that checks it")
    checking.add_argument("--root", type=Path, default=Path(), help="the repository's checkout")
    checking.set_defaults(step=run_check)
    picking = modes.add_parser("pick")
    picking.add_argument("path", type=Path, metavar="RUNS", help="a JSON list of {run_id, artifact_id, actor, triggering_actor}")
    picking.add_argument("--owner", required=True)
    picking.set_defaults(step=run_pick)
    args = parser.parse_args()
    try:
        args.step(args)
    except (OSError, KeyError, TypeError, ValueError) as error:
        print(f"GPU hand receipt: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
