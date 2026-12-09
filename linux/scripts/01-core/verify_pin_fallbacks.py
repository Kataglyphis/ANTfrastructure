#!/usr/bin/env python3
"""Fatal checks that a versions.env pin reaches the scripts that read it, for verify-arg-consistency.sh.

Fallback scan: a pin key (name ending _VERSION, _SHA256, _COMMIT, _REF, ...) may carry no literal shell or
os.environ.get/os.getenv fallback at all; any other versions.env key's literal must equal its value.
Reachability: a script a Dockerfile RUN names, and that reads a pin as a :? expansion, needs the stage's
ARG or ENV, or a versions.env the RUN mounts or the file COPYs.
Not covered: colon-less fallbacks, extensionless scripts, Dockerfile RUN text, PowerShell, Python defaults
outside environ.get/getenv, ENV inherited from another Dockerfile's image, and pins a script reads through a
file it sources or a child it runs. GCC_VERSION literals belong to the GCC literal gate.
docs/code-quality-tooling.md#version-arg-consistency-arg-consistency
"""
import re
import sys
from pathlib import Path

PIN_NAME = re.compile(r"_(VERSION|SHA256|COMMIT|REF|RELEASE|TOOLCHAIN|TOOLS|INDEX|TAG|DIGEST|REV)"
                      r"(_(AMD64|ARM64|RISCV64|X86_64|AARCH64|SBSA))?$")
# The GCC literal gate requires these inline literals and pins them to versions.env itself.
DELEGATED = {"GCC_VERSION"}
# Switches a standalone script leaves off on purpose; this set may only shrink.
SCRIPT_DEFAULT_DRIFT_ALLOW = {"FFMPEG_ENABLE_X265", "ORT_ENABLE_WEBGPU", "ORT_WEBGPU_ALLOW_CROSS", "GENAI_ALLOW_RISCV64"}
SHELL_FALLBACK = re.compile(r"\$\{([A-Z][A-Z0-9_]*):[-=]([^}$]*)\}")
PY_FALLBACK = re.compile(r"""(?:os\.)?(?:environ\.get|getenv)\(\s*["']([A-Z][A-Z0-9_]*)["']\s*,\s*["']([^"']*)["']""")
REQUIRED = re.compile(r"\$\{([A-Z][A-Z0-9_]*):\?")
SKIP_DIRS = {"tests", "node_modules", "__pycache__", ".venv"}
VERSIONS_SOURCES = ("linux/scripts/01-core", "linux/scripts/01-core/", "linux/scripts/01-core/versions.env")
SCRIPT_PATH = re.compile(r"(/(?:opt|tmp)/[\w./-]+\.sh)\b")
MOUNT = re.compile(r"--mount=type=bind,([^\s\\]+)")


def load_versions(root: Path) -> dict[str, str]:
    """Non-empty versions.env values, one pair of quotes stripped."""
    pins = {}
    for line in (root / "linux/scripts/01-core/versions.env").read_text().splitlines():
        m = re.match(r"([A-Z][A-Z0-9_]*)=(.*)", line)
        if m and m.group(2).strip().strip("\"'"):
            pins[m.group(1)] = m.group(2).strip().strip("\"'")
    return pins


def _files(top: Path, suffixes: tuple[str, ...]) -> list[Path]:
    if not top.is_dir():
        return []
    return sorted(p for p in top.rglob("*") if p.suffix in suffixes and p.is_file()
                  and not SKIP_DIRS.intersection(p.relative_to(top).parts))


def classify(key: str, literal: str, pins: dict[str, str]) -> str | None:
    """Why a fallback literal on a versions.env key fails, or None."""
    if key not in pins or key in DELEGATED or not literal:
        return None
    if PIN_NAME.search(key):
        return f"literal fallback on pin {key} (versions.env {pins[key]}): require it, and make the pin reach it"
    # 'unset' is a log sentinel, never a value a setting could take.
    if key in SCRIPT_DEFAULT_DRIFT_ALLOW or literal in (pins[key], "unset"):
        return None
    return f"fallback {literal} for {key} differs from versions.env {pins[key]}"


def scan_fallbacks(root: Path, pins: dict[str, str]) -> tuple[list[str], int]:
    """Every failing fallback under linux/scripts and docs/scripts, and the number of files read."""
    targets = [(p, SHELL_FALLBACK) for p in _files(root / "linux/scripts", (".sh", ".env"))]
    targets += [(p, PY_FALLBACK) for top in ("linux/scripts", "docs/scripts") for p in _files(root / top, (".py",))]
    errors = []
    for path, pattern in targets:
        for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            for m in pattern.finditer(line):
                why = classify(m.group(1), m.group(2), pins)
                if why:
                    errors.append(f"{path.relative_to(root)}:{number}: {m.group(0)}  {why}")
    return errors, len(targets)


def instructions(text: str) -> list[tuple[int, str, str]]:
    """(line, KEYWORD, body) per Dockerfile instruction, continuations joined and comments dropped."""
    out: list[tuple[int, str, str]] = []
    start, parts = 0, []
    for number, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not parts and (not line or line.startswith("#")):
            continue
        if parts and line.startswith("#"):
            continue
        start = start if parts else number
        parts.append(line.rstrip("\\").strip())
        if not line.endswith("\\"):
            keyword, _, body = " ".join(parts).partition(" ")
            out.append((start, keyword.upper(), body))
            parts = []
    return out


class Stage:
    """What one Dockerfile stage can hand its RUNs: ARGs, ENV, COPYed paths, a COPYed versions.env."""

    def __init__(self, parent: "Stage | None") -> None:
        self.parent = parent
        self.args: set[str] = set()
        self.env: set[str] = set(parent.env) if parent else set()
        self.copies: dict[str, str] = dict(parent.copies) if parent else {}
        self.versions = parent.versions if parent else False

    def add_copy(self, body: str) -> None:
        words = [w for w in body.split() if not w.startswith("--")]
        if "--from=" in body or len(words) < 2:
            return
        *sources, dest = words
        self.versions = self.versions or any(s in VERSIONS_SOURCES for s in sources)
        for src in sources:
            name = src.rstrip("/").rsplit("/", 1)[-1]
            into_dir = dest.endswith("/") and (len(sources) > 1 or "." in name)
            self.copies[(dest + name if into_dir else dest).rstrip("/")] = src.rstrip("/")


def resolve(path: str, mapping: dict[str, str]) -> str | None:
    """The repo path behind an in-image path, by the longest mapped prefix."""
    for target in sorted(mapping, key=len, reverse=True):
        if path == target or path.startswith(target + "/"):
            return mapping[target] + path[len(target):]
    return None


def _run_mounts(body: str) -> dict[str, str]:
    mounts = {}
    for spec in MOUNT.findall(body):
        fields = dict(f.split("=", 1) for f in spec.split(",") if "=" in f)
        if "from" not in fields and "source" in fields and "target" in fields:
            mounts[fields["target"].rstrip("/")] = fields["source"].rstrip("/")
    return mounts


def grade_run(root: Path, where: str, stage: Stage, body: str, pins: dict[str, str]) -> tuple[list[str], int]:
    """Unreachable pins of the scripts one RUN names, and how many pin reads it graded."""
    mounts = _run_mounts(body)
    fresh = stage.versions or any(src in VERSIONS_SOURCES for src in mounts.values())
    errors, graded = [], 0
    for script in sorted(set(SCRIPT_PATH.findall(body))):
        repo = resolve(script, mounts) or resolve(script, stage.copies)
        if not repo or not (root / repo).is_file():
            continue
        for key in sorted(set(REQUIRED.findall((root / repo).read_text(errors="replace"))) & pins.keys()):
            graded += 1
            if not (fresh or key in stage.args or key in stage.env):
                errors.append(f"{where}: RUN runs {repo}, which needs {key}, but the stage declares no ARG/ENV "
                              f"{key} and no versions.env is mounted or copied")
    return errors, graded


def _apply(stage: Stage, keyword: str, body: str) -> None:
    if keyword == "ARG":
        stage.args.update(w.split("=", 1)[0] for w in body.split())
    elif keyword == "ENV":
        stage.env.update(re.findall(r"(?:^|\s)([A-Z_][A-Z0-9_]*)=", body) or body.split()[:1])
    elif keyword == "COPY":
        stage.add_copy(body)


def check_reachability(root: Path, pins: dict[str, str]) -> tuple[list[str], int]:
    """Every RUN-named script's :? pin read that no ARG, ENV or versions.env reaches."""
    errors, graded = [], 0
    for dockerfile in sorted((root / "linux").glob("Dockerfile*")):
        stages: dict[str, Stage] = {}
        stage = None
        rel = dockerfile.relative_to(root)
        for number, keyword, body in instructions(dockerfile.read_text()):
            if keyword == "FROM":
                words = [w for w in body.split() if not w.startswith("--")]
                stage = Stage(stages.get(words[0]))
                if len(words) >= 3 and words[1].upper() == "AS":
                    stages[words[2]] = stage
            elif stage is not None and keyword == "RUN":
                found, count = grade_run(root, f"{rel}:{number}", stage, body, pins)
                errors += found
                graded += count
            elif stage is not None:
                _apply(stage, keyword, body)
    return errors, graded


def main(argv: list[str]) -> int:
    root = Path(argv[1]) if len(argv) > 1 else Path(__file__).resolve().parents[3]
    pins = load_versions(root)
    fallback_errors, scanned = scan_fallbacks(root, pins)
    if scanned == 0:
        fallback_errors.append("scanned no script under linux/scripts: the file walk no longer matches the tree")
    for line in fallback_errors:
        print(f"  ERROR: {line}")
    print(f"Scanned {scanned} script file(s) for literal fallbacks on versions.env keys")
    reach_errors, graded = check_reachability(root, pins)
    for line in reach_errors:
        print(f"  ERROR: {line}")
    print(f"Graded {graded} :? pin read(s) of RUN-named scripts for reachability")
    if fallback_errors or reach_errors:
        print(f"ERROR: {len(fallback_errors)} fallback literal(s) and {len(reach_errors)} unreachable pin read(s)")
        return 1
    print("No literal pin fallbacks, and every RUN-named script's pins reach it")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
