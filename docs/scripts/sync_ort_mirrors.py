#!/usr/bin/env python3
"""Our mirrors of the ONNX Runtime sources hold what source-pins.txt pins: --check reports, --write adds what is missing."""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

from source_pins import ROWS, SOURCE_PINS

REPO_ROOT = Path(__file__).resolve().parents[2]
UPSTREAM = "https://github.com/microsoft/{name}.git"
MAIN = "refs/heads/main"


@dataclass(frozen=True)
class Pin:
    """A pinned source: the first fallback is our mirror, the others are forks that may hold the commit too."""

    name: str
    tag: str
    commit: str
    mirror: str
    forks: list[str]

    @property
    def ref(self) -> str:
        """What brings the commit into the mirror: its tag, or upstream's main for a source that has none."""
        return MAIN if self.tag == "-" else f"refs/tags/{self.tag}"


def read_pins(text: str) -> list[Pin]:
    pins = []
    for line in text.splitlines():
        fields = line.split("|")
        if fields[0] in ROWS and ROWS[fields[0]][2]:
            mirror, *forks = fields[3].split()
            pins.append(Pin(fields[0], fields[1], fields[2], mirror, forks))
    return pins


def git(repo: Path, *args: str) -> tuple[int, str]:
    """(exit code, output) of git with the caller's own GitHub login, never a prompt."""
    login = ["-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential"] if shutil.which("gh") else []
    ran = subprocess.run(
        ["git", "-c", "core.askPass=", *login, "-C", str(repo), *args],
        capture_output=True, text=True, encoding="utf-8", errors="replace", check=False, stdin=subprocess.DEVNULL,
    )
    return ran.returncode, (ran.stdout + ran.stderr).strip()


def tagged_commit(repo: Path, url: str, ref: str) -> str:
    """The commit `ref` names at `url`, through an annotated tag; "" when it is not there."""
    rc, out = git(repo, "ls-remote", url, ref, f"{ref}^{{}}")
    if rc != 0:
        raise RuntimeError(f"{url} does not answer: {out.splitlines()[-1] if out else rc}")
    rows = (line.split("\t", 1) for line in out.splitlines() if "\t" in line)
    found = {name: commit for commit, name in rows}
    return found.get(f"{ref}^{{}}", found.get(ref, ""))


def missing(repo: Path, pin: Pin) -> str:
    """Why a build could not take `pin` from the mirror; "" when it can."""
    if pin.tag != "-":
        there = tagged_commit(repo, pin.mirror, pin.ref)
        if there and there != pin.commit:
            raise RuntimeError(f"{pin.mirror} has {pin.tag} at {there}, not at {pin.commit}; a tag is never moved here")
        if not there:
            return f"no tag {pin.tag}"
    rc, _ = git(repo, "fetch", "-q", "--depth", "1", "--filter=tree:0", pin.mirror, pin.commit)
    return "" if rc == 0 else f"no commit {pin.commit}"


def bring(pin: Pin, source: str) -> str:
    """Fetch the pin's ref from `source` and push it on, only forward; "" or what stopped it."""
    with tempfile.TemporaryDirectory(prefix="ort-mirror-") as folder:
        repo = Path(folder)
        git(repo, "init", "-q", "--bare")
        # What the mirror has already need not come from upstream.
        rc, out = git(repo, "fetch", "-q", pin.mirror, "+refs/tags/*:refs/mirror/tags/*", f"+{MAIN}:refs/mirror/main")
        if rc != 0:
            return f"the mirror does not answer: {out}"
        rc, out = git(repo, "fetch", "-q", "--no-tags", source, f"{pin.ref}:{pin.ref}")
        if rc != 0:
            return f"{source} has no {pin.ref}: {out}"
        held = git(repo, "merge-base", "--is-ancestor", pin.commit, pin.ref)[0] == 0
        if pin.tag != "-":
            held = git(repo, "rev-parse", f"{pin.ref}^{{commit}}")[1] == pin.commit
        if not held:
            return f"{source}'s {pin.ref} does not hold {pin.commit}"
        rc, out = git(repo, "push", "-q", pin.mirror, f"{pin.ref}:{pin.ref}")
        return "" if rc == 0 else f"the push was refused: {out}"


def sync(pin: Pin, write: bool, upstream: str) -> bool:
    """Whether the mirror holds the pin, after adding it with `write`."""
    with tempfile.TemporaryDirectory(prefix="ort-mirror-") as folder:
        repo = Path(folder)
        git(repo, "init", "-q", "--bare")
        gap = missing(repo, pin)
        if gap and write:
            for source in [upstream.format(name=pin.name), *pin.forks]:
                stopped = bring(pin, source)
                if not stopped:
                    print(f"{pin.name}: pushed {pin.ref} to {pin.mirror}")
                    break
                print(f"{pin.name}: {stopped}", file=sys.stderr)
            gap = missing(repo, pin)
    if gap:
        print(f"{pin.name}: {pin.mirror} has {gap}", file=sys.stderr)
        return False
    print(f"{pin.name}: {pin.mirror} holds {pin.commit[:12]}")
    return True


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check", action="store_true", help="report only (default)")
    ap.add_argument("--write", action="store_true", help="push the missing tag, or main forward; never force, move or delete")
    ap.add_argument("--pins", type=Path, default=REPO_ROOT / SOURCE_PINS, help=argparse.SUPPRESS)
    ap.add_argument("--upstream", default=UPSTREAM, help=argparse.SUPPRESS)
    args = ap.parse_args()
    held = True
    for pin in read_pins(args.pins.read_text(encoding="utf-8")):
        try:
            held &= sync(pin, args.write, args.upstream)
        except RuntimeError as error:
            print(f"{pin.name}: {error}", file=sys.stderr)
            held = False
    if not held and not args.write:
        print("Run: python3 docs/scripts/sync_ort_mirrors.py --write", file=sys.stderr)
    return 0 if held else 1


if __name__ == "__main__":
    sys.exit(main())
