"""uv.lock is the single source of its pins: no committed export, no reader of a path that is gone.

docs/dependency-pins-and-lockfiles.md#uv-exports-are-made-not-committed

  check <root>      fail on a committed export of a tracked uv.lock, a retired export's name, or a dangling reader path
  projects <root>   the repository-relative uv projects that readers export through uv-lock-export.sh
"""

from __future__ import annotations

import re
import subprocess
import sys
import tomllib
from pathlib import Path

# The exports this repository once committed; naming one again revives a reader of a file that is gone.
RETIRED = ("cmake-format.requirements.txt", "dartdoc-guides.requirements.txt")
# History may name them: it records what was, not what is read.
HISTORY = re.compile(r"^(CHANGELOG\.md|docs/changelog-archive-[^/]+\.md)$")
SELF = ("linux/scripts/uv_lock_single_source.py", "linux/scripts/tests/test-uv-lock-single-source.sh")
READER_SUFFIXES = (".sh", ".bash", ".ps1", ".psm1", ".yml", ".yaml", ".py")
HASH_LINE = re.compile(r"--hash=(sha256:[0-9a-f]{64})")
PIN = re.compile(r"^([A-Za-z0-9][A-Za-z0-9._-]*)(?:\[[^\]]*\])?==([^\s;\\]+)")
REQUIREMENT_ARG = re.compile(r"""(?:^|\s)(?:-r|--requirement|-c|--constraint)[ =]["']?([A-Za-z0-9_][A-Za-z0-9_.-]*/[A-Za-z0-9_./-]*\.txt)\b""")
EXPORT_ARG = re.compile(
    r"""(?:\bbash\s+["']?[^\s"']*uv-lock-export\.sh["']?|(?:^|[;&|(])\s*uv_lock_export)\s+(?:--locked\s+|--python\s+\S+\s+)*["']?([^\s"';|&)]+)"""
)
PROJECT_COPY = re.compile(r"(?:^|\s)([A-Za-z0-9_][A-Za-z0-9_./-]*)/(?:uv\.lock|pyproject\.toml)(?=\s)")


def _norm(name: str) -> str:
    return re.sub(r"[-_.]+", "-", name).lower()


def _tracked(root: Path) -> list[str]:
    out = subprocess.run(["git", "-C", str(root), "ls-files", "-z"], check=True, capture_output=True, text=True).stdout
    return [f for f in out.split("\0") if f and not f.startswith("third_party/") and (root / f).is_file()]


def _text(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        return None


def _lock_hashes(lock: Path) -> dict[tuple[str, str], set[str]]:
    data = tomllib.loads(lock.read_text(encoding="utf-8"))
    table: dict[tuple[str, str], set[str]] = {}
    for package in data.get("package", []):
        artifacts = [package.get("sdist") or {}, *package.get("wheels", [])]
        hashes = {a["hash"] for a in artifacts if isinstance(a, dict) and "hash" in a}
        table[(_norm(package["name"]), str(package.get("version", "")))] = hashes
    return table


def _hashed_pins(text: str) -> list[tuple[str, str, set[str]]]:
    pins = []
    for logical in re.sub(r"\\\n", " ", text).splitlines():
        match = PIN.match(logical.strip())
        hashes = set(HASH_LINE.findall(logical))
        if match and hashes:
            pins.append((_norm(match.group(1)), match.group(2), hashes))
    return pins


def committed_exports(root: Path, files: list[str]) -> list[str]:
    """A tracked file whose every hashed pin a single tracked uv.lock carries is that lock's export."""
    locks = {f: _lock_hashes(root / f) for f in files if f == "uv.lock" or f.endswith("/uv.lock")}
    found = []
    for f in files:
        if f in locks or f.endswith(".lock"):
            continue
        text = _text(root / f)
        if not text or "--hash=sha256:" not in text:
            continue
        pins = _hashed_pins(text)
        for lock, table in locks.items():
            if pins and all(hashes <= table.get((name, version), set()) for name, version, hashes in pins):
                found.append(f"{f}: a committed export of {lock}; export it where it is read (uv-lock-export.sh)")
                break
    return found


def _project_ok(root: Path, project: str) -> bool:
    return (root / project / "pyproject.toml").is_file() and (root / project / "uv.lock").is_file()


class _Scan:
    """One pass over the live files: what is wrong, and which projects the readers export."""

    def __init__(self, root: Path, files: list[str]) -> None:
        self.root = root
        self.tracked = set(files)
        self.problems: list[str] = []
        self.projects: set[str] = set()

    def _flag(self, where: str, problem: str) -> None:
        self.problems.append(f"{where}: {problem}")

    def _exports(self, where: str, line: str, in_tests: bool) -> None:
        for match in EXPORT_ARG.finditer(line):
            project = match.group(1).rstrip("/")
            if "$" in project or project.startswith(("/", "<")):
                continue
            if _project_ok(self.root, project):
                self.projects.add(project)
            elif not in_tests:
                self._flag(where, f"exports {project}, which holds no pyproject.toml and uv.lock")

    def _requirements(self, where: str, line: str) -> None:
        for match in REQUIREMENT_ARG.finditer(line):
            if "$" not in match.group(1) and match.group(1) not in self.tracked:
                self._flag(where, f"reads {match.group(1)}, which is not tracked")

    def _copies(self, where: str, line: str) -> None:
        if not line.startswith("COPY ") or "--from" in line:
            return
        for match in PROJECT_COPY.finditer(line):
            if not _project_ok(self.root, match.group(1)):
                self._flag(where, f"copies {match.group(1)}, which holds no pyproject.toml and uv.lock")
            else:
                self.projects.add(match.group(1))

    def file(self, f: str) -> None:
        if HISTORY.match(f) or f in SELF:
            return
        text = _text(self.root / f)
        if text is None:
            return
        is_reader = f.endswith(READER_SUFFIXES) or f.rsplit("/", 1)[-1].startswith("Dockerfile")
        in_tests = "/tests/" in f
        for number, line in enumerate(text.splitlines(), 1):
            where = f"{f}:{number}"
            for retired in RETIRED:
                if retired in line:
                    self._flag(where, f"names the retired export {retired}; read its uv.lock instead")
            if not is_reader:
                continue
            self._exports(where, line, in_tests)
            if not in_tests:
                self._requirements(where, line)
            if f.startswith("linux/Dockerfile"):
                self._copies(where, line)


def readers(root: Path, files: list[str]) -> tuple[list[str], set[str]]:
    """Retired names, dangling requirement paths and export projects; also the projects the readers name."""
    scan = _Scan(root, files)
    for f in files:
        scan.file(f)
    return scan.problems, scan.projects


def main(argv: list[str]) -> int:
    if len(argv) != 2 or argv[0] not in ("check", "projects"):
        print(__doc__, file=sys.stderr)
        return 2
    root = Path(argv[1]).resolve()
    files = _tracked(root)
    problems, projects = readers(root, files)
    if argv[0] == "projects":
        print("\n".join(sorted(projects)))
        return 0
    problems = committed_exports(root, files) + problems
    for problem in problems:
        print(f"uv-lock-single-source: {problem}", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
