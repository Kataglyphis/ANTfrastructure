#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Run a repository's clean-host commands for its Linux GPU packages with stand-ins, and prove that each start counts.

The clean host's own script runs the commands here. A command that starts nothing, hides a failure or lost a text of
clean-host in .github/gpu-packages.json would pass on the clean host, and fails here. Nothing is installed, and no model
runs. See docs/gpu-hand-receipts.md#prove-the-commands
"""

from __future__ import annotations

import argparse
import importlib
import os
import re
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
from collections.abc import Iterator
from pathlib import Path
from typing import NamedTuple

HERE = Path(__file__).resolve().parent
HUB = HERE.parents[1]
sys.path[:0] = [str(HERE), str(HUB / "shared/python")]
conventions = importlib.import_module("verify_workflow_conventions")
lint = importlib.import_module("workflow_gpu_checks")
config = importlib.import_module("gpu_packages")

ACTION = HUB / ".github/actions/clean-host-package-check/clean-host-package-check.sh"
# Windows searches System32 first, whose bash.exe is WSL's launcher.
BASH = shutil.which("bash") or "bash"
FORMATS = {"deb": "candidate.deb", "tarball": "candidate.tar.gz", "appimage": "candidate.AppImage"}
SCRIPT = re.compile(r"\$\{?(ANTFRASTRUCTURE_DIR|GITHUB_WORKSPACE)\}?/([\w./-]+\.(?:sh|py))")
SETTING = re.compile(r"(?<![\w$-])([A-Z][A-Z0-9_]*)=")
# What stays real: the shell, and the tools of the clean host's own script.
REAL = {"awk", "basename", "bash", "cat", "chmod", "env", "find", "grep", "head", "ldd", "ls", "mktemp", "realpath", "sed", "tar", "tr", "wc"}
# timeout's status when it had to end the program, so the program was still up.
STILL_UP = "124"

# It writes down how it ends when all is well, what the command set for it and how it was started, and fails when it is its turn.
PROGRAM = """#!/usr/bin/env bash
line="${STAND_IN_GOOD:-0}|"
for name in $STAND_IN_SETTINGS; do [ -z "${!name+x}" ] || line+="$name=${!name} "; done
printf '%s\\n' "$line${0##*/} $*" >> "$STAND_IN_LOG"
mapfile -t starts < "$STAND_IN_LOG"
[ "${#starts[@]}" -ne "$STAND_IN_FAILS" ] || exit "$STAND_IN_STATUS"
exit "${STAND_IN_GOOD:-0}"
"""
SKIP_OPTIONS = '#!/usr/bin/env bash\nwhile [[ "$1" == -* ]]; do shift; done\n'
TOOLS = {
    "sudo": "#!/usr/bin/env bash\n",
    "dpkg": "#!/usr/bin/env bash\n",
    "dpkg-deb": "#!/usr/bin/env bash\necho package\n",
    "xvfb-run": SKIP_OPTIONS + 'exec "$@"\n',
    "timeout": SKIP_OPTIONS + 'shift\nexport STAND_IN_GOOD="$STAND_IN_UP"\nexec "$@"\n',
}


class Command(NamedTuple):
    """One package's command, as the clean host gets it for one variant."""

    where: str
    package: str
    text: str
    wanted: tuple[str, ...]


def fill(text: str, facts: dict[str, str]) -> str:
    """The text with the matrix's columns; any other expression is unknown here."""
    for key, fact in facts.items():
        text = text.replace(f"${{{{ matrix.{key} }}}}", fact)
    if "${{" in text:
        raise ValueError(f"only the matrix's columns can be filled in here: {text}")
    return text


def commands(root: Path) -> Iterator[Command]:
    """Every command of every Linux GPU package that the repository's workflows give to the clean host."""
    packages = config.load(root)
    if not packages.clean_host:
        raise ValueError(f"{config.CONFIG.as_posix()} does not say under clean-host what the commands must start")
    rows = {name: package.row() for name, package in packages.packages.items() if package.variant.platform == "linux"}
    checked = set()
    for path in conventions.yaml_files(root):
        rel = path.relative_to(root).as_posix()
        document = conventions.load_yaml(path)
        for call in lint.calls(rel, document):
            if call.hub != "clean-host.yml" or "gpu-vendor" not in call.given:
                continue
            given = conventions.value(conventions.value(conventions.value(document, "jobs"), call.job), "with")
            for name, facts in rows.items():
                device = [fill(call.given.get(key, default), facts) for key, default in (("gpu-vendor", ""), ("gpu-arch", "x64"))]
                if device != [facts["vendor"], facts["arch"]]:
                    continue
                checked.add(name)
                if call.given.get("scan-elves") != "false":
                    raise ValueError(f"{rel}: scan-elves must be false, because GPU libraries leave their vendor's runtime to the host")
                for package in FORMATS:
                    key = f"{package}-command"
                    text = call.given.get(key, "")
                    if not text or "\n" in lint.entry(path, conventions.line_of(given, key)):
                        raise ValueError(f"{rel}: job '{call.job}' needs a {key}, in one line")
                    yield Command(f"{rel}, {name}, {key}", package, fill(text, facts), tuple(named(text, facts) for text in packages.clean_host))
    if missing := sorted(set(rows) - checked):
        raise ValueError(f"no call of clean-host.yml checks {', '.join(missing)}")


def named(text: str, facts: dict[str, str]) -> str:
    """A wanted text, where {provider} stands for the variant's provider."""
    return re.sub(r"\{([a-z-]+)\}", lambda match: facts[match[1]], text)


def split(command: str) -> list[str]:
    """The words and operators of a shell command, without its quotes."""
    reader = shlex.shlex(command, posix=True, punctuation_chars=True)
    reader.whitespace_split, reader.commenters = True, ""
    return list(reader)


class Host:
    """A clean host for one command, on which every program is a stand-in."""

    def __init__(self, folder: Path, root: Path, command: Command) -> None:
        self.command = command
        self.folder, self.log = folder, folder / "log"
        packages, tools, temp = folder / "packages", folder / "bin", folder / "tmp"
        temp.mkdir()
        trees = {"ANTFRASTRUCTURE_DIR": (HUB, folder / "hub"), "GITHUB_WORKSPACE": (root, folder / "workspace")}
        for tree, name in SCRIPT.findall(command.text):
            real, fake = trees[tree]
            if not (real / name).is_file():
                raise ValueError(f"{command.where}: {name} is not there")
            self.write(fake / name)
        # Every plain word gets one, because any of them may be a program, and none may start what this machine has.
        words = split(command.text)
        for word in {word for word in words if re.fullmatch(r"[A-Za-z][\w.+-]*", word)} - REAL:
            self.write(tools / word)
        for name, text in TOOLS.items():
            self.write(tools / name, text)
        self.write(packages / FORMATS[command.package])
        if command.package == "tarball":
            for word in words:
                if word.startswith("./"):
                    self.write(folder / "bundle" / word)
            (folder / "bundle").mkdir(exist_ok=True)
            with tarfile.open(packages / FORMATS["tarball"], "w:gz") as tar:
                tar.add(folder / "bundle", "bundle", filter=self.executable)
        self.env = {
            **os.environ,
            **{name: fake.as_posix() for name, (_real, fake) in trees.items()},
            "PATH": os.pathsep.join([str(tools), os.environ["PATH"]]),
            # Relative, because GNU tar takes the colon of a Windows path for a remote host.
            "PACKAGES_DIR": packages.name,
            # The job's host goes away with what the script unpacks; this folder does the same.
            "TMPDIR": temp.as_posix(),
            "SCAN_ELVES": "false",
            f"{command.package.upper()}_GLOB": FORMATS[command.package],
            f"{command.package.upper()}_COMMAND": command.text,
            "STAND_IN_LOG": self.log.as_posix(),
            "STAND_IN_SETTINGS": " ".join(sorted(set(SETTING.findall(command.text)))),
            "STAND_IN_UP": STILL_UP if STILL_UP in command.text else "0",
        }

    @staticmethod
    def write(path: Path, text: str = PROGRAM) -> None:
        """An executable file."""
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8", newline="\n")
        path.chmod(0o755)

    @staticmethod
    def executable(entry: tarfile.TarInfo) -> tarfile.TarInfo:
        """Windows knows no such bit."""
        entry.mode = 0o755
        return entry

    def run(self, fails: int = 0, status: str = "1") -> tuple[bool, str]:
        """Let the clean host's script check the package, and say whether the job goes on; one start may fail."""
        self.log.write_text("", encoding="utf-8")
        env = {**self.env, "STAND_IN_FAILS": str(fails), "STAND_IN_STATUS": status}
        done = subprocess.run([BASH, str(ACTION)], cwd=self.folder, env=env, capture_output=True, encoding="utf-8", errors="replace", check=False)
        return done.returncode == 0, done.stdout + done.stderr

    def starts(self) -> list[tuple[str, str]]:
        """What the last run started: how it should end, and its words."""
        lines = [line.partition("|") for line in self.log.read_text(encoding="utf-8").splitlines()]
        return [(good, words) for good, _bar, words in lines]


def faults(root: Path, command: Command) -> tuple[int, list[str]]:
    """How many programs the command starts, and why it proves too little."""
    with tempfile.TemporaryDirectory(prefix="clean-host-") as folder:
        host = Host(Path(folder), root, command)
        passes, said = host.run()
        if not passes:
            return 0, [f"it fails although every program succeeds: {said.strip()[-600:]}"]
        starts = host.starts()
        if not starts:
            return 0, ["it starts nothing"]
        shown = "; ".join(words for _good, words in starts)
        found = [f"it never starts {text!r}, only: {shown}" for text in command.wanted if not any(text in words for _good, words in starts)]
        for number, (good, words) in enumerate(starts, 1):
            # A program that should still be up fails too when it ends early without an error.
            for status in ("1", "0") if good == STILL_UP else ("1",):
                if host.run(number, status)[0]:
                    found.append(f"the job goes on although this ended with {status}: {words}")
        return len(starts), found


def main() -> int:
    """Judge every command once, also when several variants share it."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=Path(), help="the repository's checkout; the current folder by default")
    args = parser.parse_args()
    root, starts, wrong = args.root.resolve(), 0, []
    try:
        different = {(command.package, command.text, command.wanted): command for command in commands(root)}
        for command in different.values():
            number, found = faults(root, command)
            starts += number
            wrong += [f"{command.where}: {why}" for why in found]
    except (OSError, KeyError, TypeError, ValueError, conventions.ParseError) as error:
        wrong.append(str(error))
    for why in wrong:
        print(f"FAIL: {why}")
    if wrong:
        return 1
    print(f"CLEAN-HOST COMMANDS OK: each of the {starts} starts in {len(different)} commands can stop the job")
    return 0


if __name__ == "__main__":
    sys.exit(main())
