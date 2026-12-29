#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Check a run's GPU packages on this machine's GPU and file the receipt that lets a release take them.

Start it in a clean checkout at the run's commit, on Linux or Windows. It downloads the candidate, compares its bytes
with the receipts of the build and of the clean host, runs the repository's own check on the GPU, and files a receipt
for exactly those bytes. After a stop, the same command goes on: it keeps the download, and files a receipt that is
already there. See docs/gpu-hand-receipts.md#run-the-check-on-your-machine
"""

from __future__ import annotations

import argparse
import contextlib
import importlib
import itertools
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from argparse import Namespace
from collections.abc import Generator
from pathlib import Path
from typing import Any, NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
config = importlib.import_module("gpu_packages")
driver = importlib.import_module("windows_clean_gpu_receipt")
hand = importlib.import_module("gpu_hand_receipt")
prepare = importlib.import_module("prepare_gpu_artifact")
receipt = importlib.import_module("gpu_artifact_receipt")
resolver = importlib.import_module("resolve_gpu_producer_receipt")
scopes = importlib.import_module("gpu_invocation_scope")

HUB = Path(__file__).resolve().parents[2]
MACHINES = {"x64": {"x86_64", "amd64"}, "arm64": {"aarch64", "arm64"}}
# The device that WSL offers instead of a driver, and the folder with the libraries that reach the card through it.
WSL = Path("/dev/dxg")
WSL_DRIVER = "/usr/lib/wsl"
# The run's own scripts and its own ANTfrastructure judge its packages, whatever this shell was used for before.
FOREIGN = ("LD_PRELOAD", "LD_AUDIT", "GITHUB_OUTPUT", "ANTFRASTRUCTURE_DIR", "KATAGLYPHIS_REPO_ROOT")
# The receipts' readers and the repository's scripts take a job's identity from these, in the order of Run.
JOB = ("GITHUB_REPOSITORY", "GITHUB_RUN_ID", "GITHUB_SHA", "GITHUB_RUN_ATTEMPT")
# gh needs these, and a package under test must not get them.
TOKENS = ("GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN")
# These two hide all other GPUs, so the chosen one is a program's first; DirectML has only the adapter's number.
VISIBLE = {"cuda": "CUDA_VISIBLE_DEVICES", "migraphx": "HIP_VISIBLE_DEVICES"}
# What the check in an image gets beside the GPU_ variables.
HANDED = (*JOB, *VISIBLE.values(), "ROCR_VISIBLE_DEVICES", "PROFILE_GPU_TIMEOUT")
FLOOR = 2 * 1024**3
# The whole check. MIGraphX compiles a model for minutes at its first start, and an AppImage makes it do so again.
TIMEOUT = 3600
TIMEOUTS = {"migraphx": 4 * 3600}
# One start of a packaged program, for the profile script's own timeout: nine minutes on an idle machine, and far more on a busy one.
STEP_TIMEOUT = 2700
CARD_TIMEOUT = 120
# timeout's own status, and the one after its second signal, which a program that hangs in the driver may need.
ENDED = (124, 137)
# The toolkit has a link without a version for each library too, which only a compiler needs.
COPY_CUDA = "shopt -s failglob; cp -a /usr/local/cuda/lib64/lib*.so.* /usr/lib/*-linux-gnu/libcudnn*.so.* /copy/"
# timeout ends what the check started as well. As a container's first process it also takes the signals that bash would ignore there.
LIMITED = 'exec timeout --kill-after=30 "$0" bash -c "$1"'
AGAIN = "start the same command again"
SETTLED = f"when that is settled, {AGAIN}"


class Run(NamedTuple):
    """The workflow run whose candidate is checked."""

    repository: str
    run_id: str
    revision: str
    attempt: str


class Card(NamedTuple):
    """An AMD GPU as rocminfo describes it."""

    index: int
    name: str
    chip: int
    address: str
    processor: bool


def ask(command: list[str], hint: str, **options: Any) -> str:
    """Run a tool that says itself what went wrong, and add what to do next; a receipt in the command would fill the screen."""
    options.setdefault("stdout", subprocess.PIPE)
    done = subprocess.run(command, check=False, text=True, encoding="utf-8", **options)
    if done.returncode:
        raise ValueError(f"{' '.join(command)[:160]} failed, for the reason above; {hint}")
    return (done.stdout or "").strip()


def gh(*args: str, root: Path | None = None) -> str:
    """Ask GitHub as the owner, who has signed gh in."""
    return ask(["gh", *args], SETTLED, cwd=root)


def save(address: str, path: Path) -> None:
    """Write what the API answers to a file."""
    with path.open("wb") as stream:
        ask(["gh", "api", address], SETTLED, stdout=stream)


def git(root: Path, *args: str) -> str:
    """Ask the checkout."""
    return ask(["git", "-C", str(root), *args], "start this command in the repository's checkout, or name it with --root")


def check_host(variant: Any) -> None:
    """Refuse a machine that cannot run the variant, before anything is downloaded."""
    if platform.system().lower() != variant.platform or platform.machine().lower() not in MACHINES[variant.arch]:
        raise ValueError(f"{variant.name} needs a {variant.platform} {variant.arch} machine")
    missing = [tool for tool in ("gh", "git", "pwsh" if variant.platform == "windows" else "bash") if not shutil.which(tool)]
    if missing:
        raise ValueError(f"missing: {', '.join(missing)}; install it first")


def read_run(root: Path, repository: str, run_id: str) -> Run:
    """Read the run, and require its commit here: its own scripts judge its packages."""
    if not hand.RUN_ID.fullmatch(run_id):
        raise ValueError(f"{run_id} is no run id: take the number in the run's address")
    data = json.loads(gh("api", f"repos/{repository}/actions/runs/{run_id}"))
    run = Run(repository, run_id, str(data["head_sha"]), str(data["run_attempt"]))
    if git(root, "rev-parse", "HEAD") != run.revision:
        raise ValueError(f"check out the run's commit first: git checkout --detach {run.revision} && git submodule update --init")
    if changed := [line.split(maxsplit=1)[-1] for line in git(root, "status", "--porcelain").splitlines()]:
        raise ValueError(
            f"the checkout is at the run's commit, but has changes: {', '.join(changed[:5])}. Move new files out of it, "
            "run git submodule update --init for a submodule, or use a fresh clone"
        )
    os.environ.update(zip(JOB, run, strict=True))
    return run


def find_upload(run: Run, name: str) -> dict[str, Any]:
    """The one unexpired upload of that name, as GitHub lists it for this run and commit."""
    listed = json.loads(gh("api", f"repos/{run.repository}/actions/runs/{run.run_id}/artifacts?per_page=100&name={name}"))
    found = [item for item in listed["artifacts"] if item["name"] == name and item["expired"] is False]
    if len(found) != 1:
        raise ValueError(
            f"run {run.run_id} has {len(found)} uploads named {name}, not one; wait for its build, or start a new run when they have expired"
        )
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
        raise ValueError(
            f"{work} needs {(size + 2 * FLOOR) >> 30} GiB of free space and has {free >> 30}; "
            "name a folder on another drive with --work"
        )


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
        raise ValueError("the clean host checked other packages than the build made; start a new run")
    identity = {key: value for key, value in built["identity"].items() if key != "check"}
    return {**identity, "file": found["files"]}


def download(run: Run, upload: dict[str, Any], work: Path) -> Path:
    """Fetch the raw archive, if an earlier start did not; whoever unpacks it compares its digest first."""
    archive, part = work / "candidate.zip", work / "candidate.zip.part"
    if archive.is_file():
        with archive.open("rb") as stream:
            if "sha256:" + prepare.staging.stream_digest(stream) == upload["digest"]:
                return archive
    reserve(work, 2 * upload["size_in_bytes"])
    print(f"Downloading {upload['size_in_bytes'] >> 20} MiB to {archive}")
    save(f"repos/{run.repository}/actions/artifacts/{upload['id']}/zip", part)
    part.replace(archive)
    return archive


def limit_of(provider: str) -> int:
    """The seconds that a whole check with this provider may take."""
    return TIMEOUTS.get(provider, TIMEOUT)


def chosen_gpu(provider: str, index: int) -> dict[str, str]:
    """The settings that make every program of the check use one GPU, whatever the shell says."""
    if provider not in VISIBLE:
        return {"GPU_DEVICE_INDEX": str(index)}
    return {"GPU_DEVICE_INDEX": "0", VISIBLE[provider]: str(index)}


@contextlib.contextmanager
def without(names: tuple[str, ...]) -> Generator[None]:
    """Hide these variables from everything that starts meanwhile."""
    hidden = {name: os.environ.pop(name) for name in names if name in os.environ}
    try:
        yield
    finally:
        os.environ.update(hidden)


def find_engine() -> str:
    """The program that starts containers here."""
    engine = shutil.which("nerdctl") or shutil.which("docker")
    if not engine:
        raise ValueError("missing: nerdctl or docker; install one first")
    return engine


def image_reference(*option: str) -> str:
    """What the hub calls the family's image, or with an option its repository."""
    return ask(["bash", str(HUB / "linux/scripts/ci-image-ref.sh"), *option], SETTLED)


def vendor_image(variant: Any) -> str:
    """The family's image with the vendor's own libraries."""
    return f"{image_reference('--repository')}:{variant.image_tag}"


def cuda_pins() -> dict[str, str]:
    """The versions of CUDA and cuDNN that the images build with."""
    return dict(re.findall(r"(?m)^(CUDA|CUDNN)_VERSION=(\S+)$", (HUB / "linux/scripts/01-core/versions.env").read_text(encoding="utf-8")))


def cuda_folder() -> Path:
    """Where the libraries of CUDA and cuDNN are: the named folder, or the one that --copy-cuda fills for these versions."""
    if named := os.environ.get("GPU_CUDA_LIBS"):
        return Path(named).resolve()
    pins = cuda_pins()
    return cache_folder() / f"cuda-{pins['CUDA']}-cudnn-{pins['CUDNN']}"


def copy_cuda(variant: Any) -> None:
    """Copy the libraries of CUDA and cuDNN out of NVIDIA's image, unless they are there; half a copy never counts."""
    folder = cuda_folder()
    if folder.is_dir():
        return
    folder.parent.mkdir(parents=True, exist_ok=True)
    image = vendor_image(variant)
    print(f"Copying the libraries of CUDA and cuDNN from {image} to {folder}")
    with tempfile.TemporaryDirectory(prefix="cuda-part-", dir=folder.parent, ignore_cleanup_errors=True) as part:
        copied = Path(part) / "libraries"
        copied.mkdir()
        ask([find_engine(), "run", "--rm", "--user", "0", "-v", f"{copied}:/copy", image, "bash", "-c", COPY_CUDA], SETTLED)
        copied.rename(folder)


def amd_host(variant: Any) -> list[str]:
    """What ROCm needs in its image to reach an AMD card through WSL."""
    # ROCm 10.2 takes a model compile after an idle half minute for a hang.
    words = ["-e", f"LD_LIBRARY_PATH={WSL_DRIVER}/lib", "-e", "ROCR_DISABLE_WAIT_TIMEOUT=1"]
    if named := os.environ.get("GPU_ROCDXG_LIB"):
        library = Path(named).resolve()
        if not library.is_file():
            raise ValueError(f"GPU_ROCDXG_LIB is no file: {named}")
        # ROCm finds the library by its run path, so only a mount over the image's file replaces it.
        words += ["-v", f"{library}:/opt/rocm/lib/librocdxg.so.1:ro"]
    # The image names its own ONNX Runtime, which must not stand in for the package's.
    return [*words, vendor_image(variant), "env", "-u", "ORT_DYLIB_PATH"]


def host_of(variant: Any) -> list[str]:
    """The engine's options for the variant's vendor under WSL, then the image that stands in for the host and what starts the check."""
    if variant.vendor == "amd":
        return amd_host(variant)
    libraries = cuda_folder()
    if not libraries.is_dir():
        raise ValueError(
            f"under WSL the check needs the libraries of CUDA and cuDNN, and {libraries} is not there; "
            "add --copy-cuda once, which copies them out of a large image, or name a folder with them in GPU_CUDA_LIBS"
        )
    return ["-v", f"{libraries}:/cuda:ro", "-e", f"LD_LIBRARY_PATH=/cuda:{WSL_DRIVER}/lib", image_reference()]


def in_image(root: Path, work: Path, variant: Any, command: list[str], names: list[str]) -> list[str]:
    """Under WSL the check runs in the family's image, which has what the packages expect of their host."""
    # The checkout and the work folder keep their paths, so the evidence reads the same as on a native host.
    mounts = [f"{WSL_DRIVER}:{WSL_DRIVER}:ro", f"{root}:{root}:ro", f"{work}:{work}"]
    if (work / "pci").is_dir():
        mounts.append(f"{work / 'pci'}:/sys/bus/pci/devices:ro")
    return [
        find_engine(), "run", "--rm", "--user", "0", "--device", str(WSL), "-w", str(root),
        *(word for mount in mounts for word in ("-v", mount)),
        *(word for name in names for word in ("-e", name)),
        *host_of(variant), *command,
    ]  # fmt: skip


def run_limited(command: list[str], root: Path, env: dict[str, str], limit: int) -> None:
    """Run a command that timeout ends after the limit, and hand Ctrl+C on to it: it stands in a process group of its own."""
    started = time.monotonic()
    process = subprocess.Popen(command, cwd=root, env=env, stdin=subprocess.DEVNULL)
    try:
        status = process.wait()
    except KeyboardInterrupt:
        process.terminate()
        process.wait()
        raise
    # A step of the check may use timeout too, and end with its status long before.
    if status in ENDED and time.monotonic() - started >= limit:
        raise subprocess.TimeoutExpired(command, limit)
    if status:
        raise subprocess.CalledProcessError(status, command)


def list_cards(text: str) -> list[Card]:
    """The GPUs that rocminfo shows, in the order that ROCR_VISIBLE_DEVICES counts."""
    cards = []
    for agent in re.split(r"(?m)^Agent \d+", text)[1:]:
        facts = dict(re.findall(r"(?m)^  (\w[\w ]*?): +(.*?) *$", agent))
        if facts.get("Device Type") != "GPU":
            continue
        # Its Chip ID reads 30032(0x7550), and its BDFID is the PCI bus, device and function in one number.
        chip, place = int(facts["Chip ID"].split("(")[0]), int(facts["BDFID"])
        address = f"0000:{place >> 8:02x}:{place >> 3 & 31:02x}.{place & 7}"
        cards.append(Card(len(cards), facts.get("Marketing Name", "unnamed"), chip, address, "APU" in facts.get("Memory Properties", "")))
    return cards


def choose_card(cards: list[Card], wanted: int | None) -> Card:
    """The card with this number, or the first one that is no processor graphics."""
    found = [card for card in cards if (not card.processor if wanted is None else card.index == wanted)]
    if found:
        return found[0]
    shown = ", ".join(f"{card.index} is {card.name}" for card in cards) or "none"
    raise ValueError(f"ROCm shows no such graphics card under WSL. Its GPUs: {shown}. Choose one with --device-index")


def show_card(folder: Path, card: Card) -> None:
    """WSL hides an AMD card's PCI entry, where ONNX Runtime looks for devices; this one repeats what ROCm reads from the card."""
    entry = folder / card.address
    entry.mkdir(parents=True)
    for name, text in (("class", "0x030000"), ("vendor", "0x1002"), ("device", f"0x{card.chip:04x}")):
        (entry / name).write_text(f"{text}\n", encoding="utf-8")


def try_card(root: Path, work: Path, package: Any, wanted: int | None) -> dict[str, str]:
    """Choose the AMD card under WSL and copy four bytes to it, because without a fixed librocdxg it hangs at that, and a whole check with it."""
    limited = ["timeout", "--kill-after=10", str(CARD_TIMEOUT)]
    listed = ask(in_image(root, work, package.variant, [*limited, "rocminfo"], []), SETTLED)
    card = choose_card(list_cards(listed), wanted)
    print(f"Graphics card {card.index}: {card.name}, PCI 1002:{card.chip:04x} at {card.address}")
    show_card(work / "pci", card)
    # ROCm hides the other GPUs itself, so HIP and every other program count this one as their first.
    chosen = {**chosen_gpu(package.provider, 0), "ROCR_VISIBLE_DEVICES": str(card.index)}
    copy = (HUB / "shared/python/hip_copy.py").read_text(encoding="utf-8")
    command = in_image(root, work, package.variant, [*limited, "python3", "-I", "-c", copy], sorted(chosen))
    cure = (
        "The image's librocdxg may be older than the hub's fix. Pull the image again, or build the library with "
        f"bash {HUB / 'linux/scripts/build-rocdxg.sh'} NEW_DIR and give the command GPU_ROCDXG_LIB=NEW_DIR/librocdxg.so.1; "
        "see docs/linux-amd-wsl.md#an-image-without-the-fix"
    )
    try:
        run_limited(command, root, {**os.environ, **chosen}, CARD_TIMEOUT)
    except subprocess.TimeoutExpired as error:
        raise ValueError(f"{card.name} hangs: one HIP copy took over {CARD_TIMEOUT} seconds. {cure}") from error
    except subprocess.CalledProcessError as error:
        raise ValueError(f"{card.name} took no HIP copy, for the reason above. {cure}") from error
    return chosen


def prepare_windows(package: Any, args: Namespace) -> dict[str, str]:
    """Choose the GPU, and find CUDA before the download: a package for Windows leaves it to its host."""
    chosen = chosen_gpu(package.provider, args.device_index or 0)
    if package.provider != "cuda":
        return chosen
    named = os.environ.get("GPU_CUDA_LIBS")
    path = os.pathsep.join(filter(None, (named and str(Path(named).resolve()), os.environ.get("PATH"))))
    library = f"cublas64_{cuda_pins()['CUDA'].split('.')[0]}.dll"
    if not any((Path(folder) / library).is_file() for folder in path.split(os.pathsep) if folder):
        raise ValueError(f"no folder of PATH has CUDA's {library}; install CUDA, or name a folder with its and cuDNN's libraries in GPU_CUDA_LIBS")
    return {**chosen, "PATH": path}


def prepare_wsl(root: Path, work: Path, package: Any, args: Namespace) -> dict[str, str]:
    """Choose the GPU, and find out before the download what would stop a check under WSL."""
    if package.variant.vendor == "amd":
        return try_card(root, work, package, args.device_index)
    if args.copy_cuda:
        copy_cuda(package.variant)
    host_of(package.variant)
    return chosen_gpu(package.provider, args.device_index or 0)


def check_on_linux(root: Path, package: Any, identity: dict[str, Any], archive: Path, place: Path, env: dict[str, str]) -> None:
    """Unpack the candidate, run the repository's command, and draft the receipt when the bytes stayed the same."""
    bounds, before = package.row(), place / "before.json"
    with zipfile.ZipFile(archive) as contents:
        reserve(place, sum(item.file_size for item in contents.infolist()))
    # The packages are large, so they stay only for the time of the check.
    with tempfile.TemporaryDirectory(prefix="unpacked-", dir=place, ignore_cleanup_errors=True) as unpacked:
        packages = Path(unpacked) / "packages"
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
        receipt.execute(Namespace(**vars(same), check="producer-verified", receipt=str(place / "producer/producer-receipt.json")))
        env = {"PROFILE_GPU_TIMEOUT": str(STEP_TIMEOUT), **env, "GPU_PACKAGE_DIR": str(packages)}
        limit = limit_of(package.provider)
        command = ["bash", "-c", LIMITED, str(limit), package.profile]
        if WSL.exists():
            names = sorted(name for name in env if name in HANDED or name.startswith("GPU_"))
            command = in_image(root, place, package.variant, command, names)
        run_limited(command, root, env, limit)
        driver.validate_evidence(place / "evidence", empty=False)
        receipt.execute(Namespace(**vars(same), check="before-check", receipt=str(before)))
        receipt.execute(Namespace(**{**vars(same), "operation": "create"}, check=hand.CHECK, receipt=str(place / "draft.json")))


def check_on_windows(root: Path, package: Any, identity: dict[str, Any], archive: Path, place: Path, env: dict[str, str]) -> None:
    """Let the Windows driver do the same; it also ends every process that the repository's script started."""
    scratch = place / "scratch"
    scratch.mkdir()
    bounds = package.row()
    os.environ.update(env)
    given = Namespace(
        **identity,
        archive=str(archive),
        receipt=str(place / "draft.json"),
        producer_receipt=str(place / "producer/producer-receipt.json"),
        script=str(root / package.profile),
        pwsh=shutil.which("pwsh"),
        work=str(scratch),
        check=hand.CHECK,
        evidence_dir=str(place / "evidence"),
        max_uncompressed_bytes=int(bounds["max-uncompressed-bytes"]),
        max_compression_ratio=int(bounds["max-compression-ratio"]),
        floor=FLOOR,
        cushion=FLOOR,
        timeout=TIMEOUT,
    )
    with contextlib.chdir(root):
        driver.check(given)


def cache_folder() -> Path:
    """Where this command keeps what the next start can use again."""
    return Path(os.environ.get("LOCALAPPDATA") or os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "gpu-receipts"


def open_folder(run: Run, name: str, scope: str, wanted: Path | None, root: Path) -> Path:
    """The candidate's folder; the next start finds there what this one leaves."""
    title = f"{run.repository.split('/')[1]}-{run.run_id}-{run.attempt}-{name}{scopes.invocation_suffix(scope)}"
    work = (wanted or cache_folder() / title).resolve()
    if work.is_relative_to(root):
        raise ValueError(f"{work} is in the checkout, which must not change; name another folder with --work")
    work.mkdir(parents=True, exist_ok=True)
    return work


def new_try(work: Path) -> Path:
    """A folder of its own for each check, because no evidence and no receipt is ever overwritten."""
    places = (work / f"try-{number}" for number in itertools.count(1))
    place = next(path for path in places if not path.exists())
    (place / "evidence").mkdir(parents=True)
    return place


def passed(work: Path, upload: dict[str, Any]) -> Path | None:
    """The check of this upload that has passed, if there is one; only then a try has a receipt.json."""
    found = next(work.glob("try-*/receipt.json"), None)
    if found is None:
        return None
    identity = receipt.read_receipt(found)["identity"]
    if (identity["artifact_id"], "sha256:" + identity["artifact_digest"]) != (str(upload["id"]), upload["digest"]):
        raise ValueError(f"{work} holds the receipt of another upload; name another folder with --work")
    return found.parent


def results_of(place: Path, repository: Any) -> Path | None:
    """What the repository's own script judges, if it has one."""
    return place / "evidence/results.json" if repository.results else None


def check(root: Path, repository: Any, run: Run, name: str, upload: dict[str, Any], work: Path, args: Namespace) -> Path:
    """Check the candidate on this machine, and return the folder with its receipt and its evidence."""
    package, place = repository.package(args.variant), new_try(work)
    identity = read_receipts(run, package, name, upload, place)
    if package.variant.platform == "windows":
        chosen = prepare_windows(package, args)
    else:
        chosen = prepare_wsl(root, place, package, args) if WSL.exists() else chosen_gpu(package.provider, args.device_index or 0)
    archive = download(run, upload, work)
    print(f"Checking {name}; the evidence goes to {place / 'evidence'}")
    on_this_host = check_on_windows if package.variant.platform == "windows" else check_on_linux
    with without((*FOREIGN, *TOKENS)):
        facts = {
            "GPU_EVIDENCE_DIR": str(place / "evidence"),
            "GPU_VARIANT": args.variant,
            "GPU_VENDOR": package.variant.vendor,
            "GPU_ARCH": package.variant.arch,
            "GPU_PROVIDER": package.provider,
        }
        after = f"see its output above and {place / 'evidence'}. If this machine was at fault, {AGAIN}; a repaired package needs a new run"
        try:
            on_this_host(root, package, identity, archive, place, {**os.environ, **chosen, **facts})
            hand.check(place / "draft.json", args.variant, run.run_id, run.repository)
            hand.check_results(root, results_of(place, repository), args.variant)
        except subprocess.TimeoutExpired as error:
            raise ValueError(f"the check did not end within {limit_of(package.provider) / 60:g} minutes; {after}") from error
        except subprocess.CalledProcessError as error:
            raise ValueError(f"the check failed with exit status {error.returncode}; {after}") from error
        except (OSError, TypeError, ValueError, RuntimeError, zipfile.BadZipFile) as error:
            raise ValueError(f"{error}; {after}") from error
    (place / "draft.json").replace(place / "receipt.json")
    return place


def file_receipt(run: Run, name: str, place: Path, results: Path | None) -> None:
    """Hand the receipt to the repository's gpu-receipt.yml, where the promotion finds it."""
    fields = {"run-id": run.run_id, "variant": name, "receipt": (place / "receipt.json").read_text(encoding="utf-8")}
    if results:
        fields["results"] = results.read_text(encoding="utf-8")
    words = [word for key, value in fields.items() for word in ("-f", f"{key}={value}")]
    gh("workflow", "run", "gpu-receipt.yml", "-R", run.repository, "--ref", "develop", *words)


def execute(args: Namespace) -> None:
    """File the receipt for one variant of one run, after the check that it needs."""
    root = Path(git(args.root, "rev-parse", "--show-toplevel")).resolve()
    repository = config.load(root)
    package = repository.package(args.variant)
    check_host(package.variant)
    slug = args.repository or gh("repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner", root=root)
    run = read_run(root, slug, args.run_id)
    name = package.upload(run.attempt, args.scope)
    upload = find_upload(run, name)
    work = open_folder(run, args.variant, args.scope, args.work, root)
    place = passed(work, upload)
    if place:
        print(f"The check has passed before, in {place}. For a new check, name another folder with --work")
    else:
        place = check(root, repository, run, name, upload, work, args)
    print(f"The evidence is in {place / 'evidence'}")
    if args.no_submit:
        print(f"Not filed: {place / 'receipt.json'}. The same command without --no-submit files it")
        return
    file_receipt(run, args.variant, place, results_of(place, repository))
    print(
        f"Filed {place / 'receipt.json'} for run {run.run_id}. When every variant of a release is filed, approve its "
        f"promotion: https://github.com/{run.repository}/actions/runs/{run.run_id}"
    )


def main() -> int:
    """Take the run and the variant; everything else has a default."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("run_id", metavar="RUN_ID", help="the workflow run that built the packages")
    parser.add_argument("variant", metavar="VARIANT", help="PLATFORM-VENDOR-ARCH, such as linux-nvidia-x64")
    parser.add_argument("--scope", default="default", help="the invocation scope of the candidate's upload")
    parser.add_argument("--device-index", type=int, help="another GPU than the first: CUDA's or HIP's number, rocminfo's under WSL, or the DXGI adapter")
    parser.add_argument("--work", type=Path, help="another folder for the packages and the evidence")
    parser.add_argument("--copy-cuda", action="store_true", help="under WSL: first copy CUDA's and cuDNN's libraries out of the NVIDIA image, once")
    parser.add_argument("--no-submit", action="store_true", help="write the receipt but do not file it; the next start without this option does")
    parser.add_argument("--repository", default="", help="OWNER/NAME; the checkout's own by default")
    parser.add_argument("--root", type=Path, default=Path(), help="the checkout; the current folder by default")
    try:
        execute(parser.parse_args())
    except (OSError, KeyError, TypeError, ValueError, RuntimeError, subprocess.SubprocessError, zipfile.BadZipFile) as error:
        print(f"GPU hand run: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print(f"GPU hand run: stopped. To go on, {AGAIN}", file=sys.stderr)
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
