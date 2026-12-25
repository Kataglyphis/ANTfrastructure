#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Check a run's GPU packages on this machine's GPU and file the receipt that lets a release take them.

Start it in a clean checkout at the run's commit, on Linux or Windows. It downloads the candidate, compares its bytes
with the receipts of the build and of the clean host, runs the repository's own check on the GPU, and files a receipt
for exactly those bytes. See docs/gpu-hand-receipts.md#run-the-check-on-your-machine
"""

from __future__ import annotations

import argparse
import contextlib
import importlib
import json
import os
import platform
import shutil
import subprocess
import sys
import zipfile
from argparse import Namespace
from pathlib import Path
from typing import Any, NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
config = importlib.import_module("gpu_packages")
driver = importlib.import_module("windows_clean_gpu_receipt")
hand = importlib.import_module("gpu_hand_receipt")
prepare = importlib.import_module("prepare_gpu_artifact")
receipt = importlib.import_module("gpu_artifact_receipt")
resolver = importlib.import_module("resolve_gpu_producer_receipt")

HUB = Path(__file__).resolve().parents[2]
MACHINES = {"x64": {"x86_64", "amd64"}, "arm64": {"aarch64", "arm64"}}
# The device that WSL offers instead of a driver.
WSL = Path("/dev/dxg")
# The run's own scripts and its own ANTfrastructure judge its packages, whatever this shell was used for before.
FOREIGN = ("LD_PRELOAD", "LD_AUDIT", "GITHUB_OUTPUT", "ANTFRASTRUCTURE_DIR", "KATAGLYPHIS_REPO_ROOT")
# These two hide all other GPUs, so the chosen one is a program's first; DirectML has only the adapter's number.
VISIBLE = {"cuda": "CUDA_VISIBLE_DEVICES", "migraphx": "HIP_VISIBLE_DEVICES"}
FLOOR = 2 * 1024**3
TIMEOUT = 3600


class Run(NamedTuple):
    """The workflow run whose candidate is checked."""

    repository: str
    run_id: str
    revision: str
    attempt: str


def gh(*args: str) -> str:
    """Ask GitHub as the owner, who has signed gh in."""
    return subprocess.run(["gh", *args], check=True, stdout=subprocess.PIPE, text=True, encoding="utf-8").stdout.strip()


def save(address: str, path: Path) -> None:
    """Write what the API answers to a new file."""
    with path.open("xb") as stream:
        subprocess.run(["gh", "api", address], check=True, stdout=stream)


def git(root: Path, *args: str) -> str:
    """Ask the checkout."""
    return subprocess.run(["git", "-C", str(root), *args], check=True, stdout=subprocess.PIPE, text=True, encoding="utf-8").stdout.strip()


def check_host(variant: Any) -> None:
    """Refuse a machine that cannot run the variant, before anything is downloaded."""
    if platform.system().lower() != variant.platform or platform.machine().lower() not in MACHINES[variant.arch]:
        raise ValueError(f"{variant.name} needs a {variant.platform} {variant.arch} machine")
    # An RX 9070 XT hangs at its first copy to the card there, and the run would never end.
    if variant.vendor == "amd" and WSL.exists():
        raise ValueError("an AMD card needs native Linux: it hangs under WSL")
    missing = [tool for tool in ("gh", "git", "pwsh" if variant.platform == "windows" else "bash") if not shutil.which(tool)]
    if missing:
        raise ValueError(f"missing: {', '.join(missing)}")


def read_run(root: Path, repository: str, run_id: str) -> Run:
    """Read the run, and require its commit here: its own scripts judge its packages."""
    if not hand.RUN_ID.fullmatch(run_id):
        raise ValueError("invalid run id")
    data = json.loads(gh("api", f"repos/{repository}/actions/runs/{run_id}"))
    run = Run(repository, run_id, str(data["head_sha"]), str(data["run_attempt"]))
    if git(root, "rev-parse", "HEAD") != run.revision or git(root, "status", "--porcelain"):
        raise ValueError(f"check out the run's commit first: git checkout --detach {run.revision} && git submodule update --init")
    # The receipts' readers and the repository's scripts take a job's identity from these.
    os.environ.update(
        GITHUB_REPOSITORY=run.repository, GITHUB_RUN_ID=run.run_id, GITHUB_SHA=run.revision, GITHUB_RUN_ATTEMPT=run.attempt
    )
    return run


def find_upload(run: Run, name: str) -> dict[str, Any]:
    """The one unexpired upload of that name, as GitHub lists it for this run and commit."""
    listed = json.loads(gh("api", f"repos/{run.repository}/actions/runs/{run.run_id}/artifacts?per_page=100&name={name}"))
    found = [item for item in listed["artifacts"] if item["name"] == name and item["expired"] is False]
    if len(found) != 1:
        raise ValueError(f"run {run.run_id} has {len(found)} uploads named {name}, not one")
    upload = found[0]
    if str(upload["workflow_run"]["id"]) != run.run_id or upload["workflow_run"]["head_sha"] != run.revision:
        raise ValueError(f"{name} belongs to another run or commit")
    if not isinstance(upload["digest"], str) or upload["size_in_bytes"] <= 0:
        raise ValueError(f"GitHub lists no digest or size for {name}")
    return upload


def reserve(work: Path, size: int) -> None:
    """Refuse to fill the disk."""
    free = shutil.disk_usage(work).free
    if free < size + 2 * FLOOR:
        raise ValueError(f"{work} needs {(size + 2 * FLOOR) >> 30} GiB of free space and has {free >> 30}")


def read_receipts(run: Run, package: Any, name: str, upload: dict[str, Any], work: Path) -> dict[str, Any]:
    """Fetch what the build and the clean host recorded, and return the identity and the names they agree on."""
    for kind in ("producer", "clean-host"):
        gh("run", "download", run.run_id, "-R", run.repository, "-n", f"{kind}-receipt-{name}", "-D", str(work / kind))
    producer = work / "producer/producer-receipt.json"
    variant = package.variant
    found = resolver.resolve(
        producer, variant.platform, variant.vendor, variant.arch, str(upload["id"]), upload["digest"], package.layout
    )
    built = receipt.read_receipt(producer)
    checked = receipt.read_receipt(work / "clean-host/clean-host-receipt.json")
    if checked != {**built, "identity": {**built["identity"], "check": "clean-host-inference"}}:
        raise ValueError("the clean host checked other packages than the build made")
    identity = {key: value for key, value in built["identity"].items() if key != "check"}
    return {**identity, "file": found["files"]}


def download(run: Run, upload: dict[str, Any], work: Path) -> Path:
    """Fetch the raw archive; whoever unpacks it compares its digest first."""
    reserve(work, 2 * upload["size_in_bytes"])
    archive = work / "candidate.zip"
    save(f"repos/{run.repository}/actions/artifacts/{upload['id']}/zip", archive)
    return archive


def chosen_gpu(provider: str, index: int) -> dict[str, str]:
    """The settings that make every program of the check use one GPU."""
    if provider not in VISIBLE:
        return {"GPU_DEVICE_INDEX": str(index)}
    return {"GPU_DEVICE_INDEX": "0"} | ({VISIBLE[provider]: str(index)} if index else {})


def in_image(root: Path, work: Path, command: list[str], names: list[str]) -> list[str]:
    """Under WSL the check runs in the family's image, which has what the packages expect of their host."""
    libraries = Path(os.environ.get("GPU_CUDA_LIBS") or "/nonexistent")
    if not libraries.is_dir():
        raise ValueError("under WSL, GPU_CUDA_LIBS must name a folder with the libraries of CUDA and cuDNN")
    engine = shutil.which("nerdctl") or shutil.which("docker")
    if not engine:
        raise ValueError("missing: nerdctl or docker")
    image = subprocess.run(
        ["bash", str(HUB / "linux/scripts/ci-image-ref.sh")], check=True, stdout=subprocess.PIPE, text=True
    ).stdout.strip()
    # The checkout and the work folder keep their paths, so the evidence reads the same as on a native host.
    mounts = ("/usr/lib/wsl:/usr/lib/wsl:ro", f"{libraries.resolve()}:/cuda:ro", f"{root}:{root}:ro", f"{work}:{work}")
    return [
        engine, "run", "--rm", "--user", "0", "--device", str(WSL), "-w", str(root),
        *(word for mount in mounts for word in ("-v", mount)),
        "-e", "LD_LIBRARY_PATH=/cuda:/usr/lib/wsl/lib",
        *(word for name in names for word in ("-e", name)),
        image, *command,
    ]  # fmt: skip


def check_on_linux(root: Path, package: Any, identity: dict[str, Any], archive: Path, work: Path, env: dict[str, str]) -> None:
    """Unpack the candidate, run the repository's command, and write the receipt when the bytes stayed the same."""
    packages, before = work / "packages", work / "before.json"
    bounds = package.row()
    with zipfile.ZipFile(archive) as contents:
        reserve(work, sum(item.file_size for item in contents.infolist()))
    prepare.prepare(
        Namespace(
            **identity,
            archive=str(archive),
            output=str(packages),
            before_receipt=str(before),
            max_uncompressed_bytes=int(bounds["max-uncompressed-bytes"]),
            max_compression_ratio=int(bounds["max-compression-ratio"]),
        )
    )
    same = Namespace(**identity, directory=str(packages), operation="verify")
    receipt.execute(Namespace(**vars(same), check="producer-verified", receipt=str(work / "producer/producer-receipt.json")))
    env = {**env, "GPU_PACKAGE_DIR": str(packages)}
    command = ["bash", "-c", package.profile]
    if WSL.exists():
        command = in_image(root, work, command, sorted(name for name in env if name.startswith(("GPU_", "GITHUB_", "CUDA_VISIBLE_"))))
    subprocess.run(command, check=True, cwd=root, env=env)
    driver.validate_evidence(work / "evidence", empty=False)
    receipt.execute(Namespace(**vars(same), check="before-check", receipt=str(before)))
    receipt.execute(Namespace(**{**vars(same), "operation": "create"}, check=hand.CHECK, receipt=str(work / "receipt.json")))


def check_on_windows(root: Path, package: Any, identity: dict[str, Any], archive: Path, work: Path, env: dict[str, str]) -> None:
    """Let the Windows driver do the same; it also ends every process that the repository's script started."""
    scratch = work / "scratch"
    scratch.mkdir()
    bounds = package.row()
    os.environ.update(env)
    given = Namespace(
        **identity,
        archive=str(archive),
        receipt=str(work / "receipt.json"),
        producer_receipt=str(work / "producer/producer-receipt.json"),
        script=str(root / package.profile),
        pwsh=shutil.which("pwsh"),
        work=str(scratch),
        check=hand.CHECK,
        evidence_dir=str(work / "evidence"),
        max_uncompressed_bytes=int(bounds["max-uncompressed-bytes"]),
        max_compression_ratio=int(bounds["max-compression-ratio"]),
        floor=FLOOR,
        cushion=FLOOR,
        timeout=TIMEOUT,
    )
    with contextlib.chdir(root):
        driver.check(given)


def new_folder(run: Run, name: str, wanted: Path | None) -> Path:
    """A folder of its own for each check, because no receipt is ever overwritten."""
    cache = os.environ.get("LOCALAPPDATA") or os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache"
    work = wanted or Path(cache) / "gpu-receipts" / f"{run.repository.split('/')[1]}-{run.run_id}-{run.attempt}-{name}"
    if work.exists():
        raise ValueError(f"{work} exists; name a new folder with --work")
    (work / "evidence").mkdir(parents=True)
    return work.resolve()


def file_receipt(run: Run, name: str, work: Path, results: Path | None) -> None:
    """Hand the receipt to the repository's gpu-receipt.yml, where the promotion finds it."""
    fields = {"run-id": run.run_id, "variant": name, "receipt": (work / "receipt.json").read_text(encoding="utf-8")}
    if results:
        fields["results"] = results.read_text(encoding="utf-8")
    words = [word for key, value in fields.items() for word in ("-f", f"{key}={value}")]
    gh("workflow", "run", "gpu-receipt.yml", "-R", run.repository, "--ref", "develop", *words)


def execute(args: Namespace) -> None:
    """Run the whole check for one variant of one run."""
    root = Path(git(args.root, "rev-parse", "--show-toplevel")).resolve()
    repository = config.load(root)
    package = repository.package(args.variant)
    check_host(package.variant)
    slug = args.repository or gh("repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner")
    run = read_run(root, slug, args.run_id)
    name = package.upload(run.attempt, args.scope)
    upload = find_upload(run, name)
    work = new_folder(run, args.variant, args.work)
    identity = read_receipts(run, package, name, upload, work)
    archive = download(run, upload, work)
    for name in FOREIGN:
        os.environ.pop(name, None)
    env = {
        **os.environ,
        **chosen_gpu(package.provider, args.device_index),
        "GPU_EVIDENCE_DIR": str(work / "evidence"),
        "GPU_VARIANT": args.variant,
        "GPU_VENDOR": package.variant.vendor,
        "GPU_ARCH": package.variant.arch,
        "GPU_PROVIDER": package.provider,
    }
    on_this_host = check_on_windows if package.variant.platform == "windows" else check_on_linux
    on_this_host(root, package, identity, archive, work, env)
    results = work / "evidence/results.json" if repository.results else None
    hand.check(work / "receipt.json", args.variant, run.run_id, run.repository)
    hand.check_results(root, results, args.variant)
    if args.no_submit:
        print(f"Not filed: {work / 'receipt.json'}")
    else:
        file_receipt(run, args.variant, work, results)
        print(f"Filed {work / 'receipt.json'} for run {run.run_id}")
    print(f"The evidence stays in {work / 'evidence'}")


def main() -> int:
    """Take the run and the variant; everything else has a default."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("run_id", metavar="RUN_ID", help="the workflow run that built the packages")
    parser.add_argument("variant", metavar="VARIANT", help="PLATFORM-VENDOR-ARCH, such as linux-nvidia-x64")
    parser.add_argument("--scope", default="default", help="the invocation scope of the candidate's upload")
    parser.add_argument("--device-index", type=int, default=0, help="another GPU than the first: CUDA's or HIP's number, or the DXGI adapter")
    parser.add_argument("--work", type=Path, help="a new folder for the packages and the evidence")
    parser.add_argument("--no-submit", action="store_true", help="write the receipt but do not file it")
    parser.add_argument("--repository", default="", help="OWNER/NAME; the checkout's own by default")
    parser.add_argument("--root", type=Path, default=Path(), help="the checkout; the current folder by default")
    try:
        execute(parser.parse_args())
    except (OSError, KeyError, TypeError, ValueError, RuntimeError, subprocess.SubprocessError, zipfile.BadZipFile) as error:
        print(f"GPU hand run: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
