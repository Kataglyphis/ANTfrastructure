"""The torch-rocm RUN gets its driver's static source closure file by file; no build, and no proof of a lazily named path."""

import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPTS = ROOT / "linux/scripts"
sys.path.insert(0, str(SCRIPTS))
from verify_dockerfile_env_order import instructions

STAGE = "torch-rocm-wheelhouse"
CORE_STAGE = "torch-rocm-core"
DRIVER = "05-frameworks/torch/build-torch-rocm-wheels.sh"
NAME = re.compile(r"[A-Za-z0-9_.-]+\.(?:sh|env)\b")
BIND = re.compile(r"--mount=type=bind,([^\s\\]+)")


def stage_instructions(dockerfile: Path, name: str, keyword: str) -> list[str]:
    """The stage's instructions of one keyword, continuations joined."""
    stage, out = "", []
    for _, text in instructions(dockerfile):
        if text.startswith("FROM "):
            stage = text.split()[-1]
        elif text.startswith(keyword + " ") and stage == name:
            out.append(text)
    return out


def stage_run(dockerfile: Path) -> str:
    """The one RUN of the stage."""
    runs = stage_instructions(dockerfile, STAGE, "RUN")
    if len(runs) != 1:
        raise AssertionError(f"{STAGE} has {len(runs)} RUNs, expected 1")
    return runs[0]


def core_copies(dockerfile: Path) -> list[str]:
    """Sources the core stage COPYs into /opt/scripts/core/."""
    srcs = []
    for text in stage_instructions(dockerfile, CORE_STAGE, "COPY"):
        words = [w for w in text.split()[1:] if w != "\\" and not w.startswith("--")]
        if words[-1] != "/opt/scripts/core/":
            raise AssertionError(f"{CORE_STAGE} COPYs to {words[-1]}")
        srcs += words[:-1]
    return srcs


def binds(run: str) -> dict[str, str]:
    """source -> target of every context bind (no from=)."""
    out = {}
    for spec in BIND.findall(run):
        fields = dict(f.split("=", 1) for f in spec.split(",") if "=" in f)
        if "from" not in fields:
            out[fields["source"]] = fields["target"]
    return out


def named(path: Path, pool: dict[str, Path]) -> set[str]:
    """Pool file names a script's code lines mention, comments skipped."""
    found = set()
    for line in path.read_text(errors="replace").splitlines():
        if not line.lstrip().startswith("#"):
            found.update(n for n in NAME.findall(line) if n in pool)
    return found


def closure(root: Path, run: str) -> tuple[set[str], set[str]]:
    """The 01-core and torch-directory files reachable from the driver and the RUN's own commands."""
    core = {p.name: p for p in (root / "linux/scripts/01-core").iterdir() if p.is_file()}
    torch = {p.name: p for p in (root / "linux/scripts/05-frameworks/torch").iterdir() if p.is_file()}
    media = [root / "linux/scripts/03-media" / n for n in ("free-threaded-wheels.sh", "runtime/verify-media-artifacts.sh")]
    want_core = {n for n in NAME.findall(run) if n in core}
    want_torch, todo = {Path(DRIVER).name}, [root / "linux/scripts" / DRIVER, *media]
    todo += [core[n] for n in want_core]
    while todo:
        path = todo.pop()
        for pool, want in ((core, want_core), (torch, want_torch)):
            for n in named(path, pool) - want:
                want.add(n)
                todo.append(pool[n])
    return want_core, want_torch


class TorchRocmMountTests(unittest.TestCase):
    def setUp(self: "TorchRocmMountTests") -> None:
        self.run_text = stage_run(ROOT / "linux/Dockerfile.media")
        self.binds = binds(self.run_text)
        self.copies = core_copies(ROOT / "linux/Dockerfile.media")

    def test_every_bind_is_one_file(self: "TorchRocmMountTests") -> None:
        dirs = [src for src in self.binds if not (ROOT / src).is_file()]
        self.assertEqual([], dirs, "a directory bind re-keys the multi-hour build on any edit inside it")
        self.assertEqual([], [src for src in self.copies if not (ROOT / src).is_file()], "the core stage copies files only")

    def test_core_files_are_the_closure(self: "TorchRocmMountTests") -> None:
        want_core, _ = closure(ROOT, self.run_text)
        copied = {Path(s).name for s in self.copies}
        mounted = {Path(s).name for s in self.binds if s.startswith("linux/scripts/01-core/")}
        self.assertTrue(all(s.startswith("linux/scripts/01-core/") for s in self.copies), self.copies)
        self.assertEqual(sorted(want_core - copied), [], "closure files the core stage does not copy")
        self.assertEqual(sorted(copied - want_core), [], "copied files outside the closure")
        self.assertEqual(["sccache-s3-level.sh", "versions.env"], sorted(mounted), "the pin and drain gates read context binds only")
        self.assertEqual("/opt/scripts/core/versions.env", self.binds["linux/scripts/01-core/versions.env"])
        self.assertIn(f"--mount=type=bind,from={CORE_STAGE},source=/opt/scripts/core,target=/opt/scripts/core,readonly --mount", self.run_text)

    def test_torch_binds_are_the_closure(self: "TorchRocmMountTests") -> None:
        _, want_torch = closure(ROOT, self.run_text)
        mounted = {Path(s).name for s in self.binds if s.startswith("linux/scripts/05-frameworks/torch/")}
        self.assertEqual(sorted(want_torch), sorted(mounted), "torch directory files")
        self.assertIn("bash /opt/scripts/frameworks/torch/build-torch-rocm-wheels.sh", self.run_text)


if __name__ == "__main__":
    unittest.main()
