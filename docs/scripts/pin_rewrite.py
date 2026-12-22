"""Pin rewriting shared by sync_versions.py: value transforms, ARG aliases and the Windows script fallbacks."""

from __future__ import annotations

import re
import sys
from collections.abc import Callable
from pathlib import Path


# See docs/mutation-gate.md#the-mutation-gate-mutations.
def assert_write_within_root(root: Path, file_path: Path) -> None:
    """Refuse a write through a symlink that resolves outside root."""
    if not file_path.resolve(strict=False).is_relative_to(root.resolve(strict=True)):
        raise SystemExit(f"refusing to write outside {root} through symlink: {file_path}")


def transform_value(value: str, transform: str) -> str:
    if transform == "raw":
        return value
    if transform == "no_v":
        return value.lstrip("v")
    if transform == "major":
        return value.split(".")[0]
    if transform == "major_minor":
        parts = value.split(".")
        return ".".join(parts[:2]) if len(parts) >= 2 else value
    return value


# ARGs carrying a versions.env value under another name (inline-marker transforms); unaliased, they drift silently.
_ARG_NAME_ALIASES: dict[str, tuple[str, str]] = {
    "OPENCV_SOURCE_VERSION": ("OPENCV_VERSION", "raw"),
}
# Windows only: linux/Dockerfile.nvidia derives these names by shell expansion, which a literal would clobber.
_ARG_NAME_ALIASES_WINDOWS: dict[str, tuple[str, str]] = {
    "CUDA_VERSION_MAJOR_MINOR": ("CUDA_VERSION", "major_minor"),
}


def _unquote(value: str) -> str:
    """Strip one surrounding quote pair, or a quoted versions.env value is re-quoted on every run."""
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def _rewrite_lines(
    root: Path, file_path: Path, dry_run: bool, rewrite: Callable[[str], str | None]
) -> bool:
    """Rewrite lines for which rewrite(line) returns one, keeping each file's frozen EOL (newline=''); True if anything changed."""
    with open(file_path, encoding="utf-8", newline="") as fh:
        lines = fh.read().splitlines(keepends=True)
    changed = False
    for i, line in enumerate(lines):
        new_line = rewrite(line)
        if new_line is None:
            continue
        changed = True
        if not dry_run:
            lines[i] = new_line
    if not dry_run and changed:
        assert_write_within_root(root, file_path)
        with open(file_path, "w", encoding="utf-8", newline="") as fh:
            fh.write("".join(lines))
    return changed


# Windows build-script -DefaultValue syncing: a fallback the container env normally shadows, so it drifts silently.

_SCRIPT_DEFAULT_RE = re.compile(r"-DefaultValue '([^']*)'")
_SCRIPT_ENVVARS_RE = re.compile(r"-EnvironmentVariables @\(([^)]*)\)")
_RESOLVE_VALUE_RE = re.compile(r"Resolve-ContainerImageValue\b[^\n]*?-EnvironmentVariable '([A-Z0-9_]+)'[^\n]*?-DefaultValue '([^']*)'")
# A commit override listed first while -DefaultValue is the tag; PinParity carries the same exception, keep them in step.
_SCRIPT_DEFAULT_KEY_OVERRIDES = {"Build-TvmFromSource.ps1|TVM_COMMIT": "TVM_REF"}


def script_default_target_files(root: Path) -> list[Path]:
    # A glob that matches nothing silently drops every script from the gate.
    builds = set(root.glob("windows/scripts/**/Build-*FromSource.ps1"))
    # Any script may fall back through Resolve-ContainerImageValue; a test file's fixtures are not pins.
    resolvers = {f for ext in ("ps1", "psm1") for f in root.glob(f"windows/scripts/**/*.{ext}")
                 if "tests" not in f.relative_to(root).parts}
    return sorted(builds | resolvers)


def _resolve_value_default(line: str, versions: dict[str, str]) -> str | None:
    """The line with its Resolve-ContainerImageValue fallback set to the pin (Windows aliases included), or None."""
    m = _RESOLVE_VALUE_RE.search(line)
    if not m:
        return None
    pins = {**versions, **{alias: transform_value(versions[key], tf)
                           for alias, (key, tf) in _ARG_NAME_ALIASES_WINDOWS.items() if key in versions}}
    # An empty fallback means the environment must supply the value; filling it would weaken that.
    if not m.group(2) or m.group(1) not in pins:
        return None
    expected = _unquote(pins[m.group(1)])
    if "-TrimVPrefix" in line and expected.startswith("v"):
        expected = expected[1:]
    if m.group(2) == expected:
        return None
    return line[: m.start(2)] + expected + line[m.end(2):]


def _update_script_defaults_inner(
    root: Path, file_path: Path, versions: dict[str, str], dry_run: bool
) -> bool:
    """Return True if file needs updating (or was updated when not dry_run)."""
    def rewrite(line: str) -> str | None:
        if "Get-SourceBuildVersion" not in line:
            return _resolve_value_default(line, versions)
        m_def = _SCRIPT_DEFAULT_RE.search(line)
        m_env = _SCRIPT_ENVVARS_RE.search(line)
        if not m_def or not m_env:
            return None
        env_names = re.findall(r"'([^']+)'", m_env.group(1))
        # The first listed env var that versions.env defines is the canonical pin.
        key = next((n for n in env_names if n in versions), None)
        if key is None:
            return None
        key = _SCRIPT_DEFAULT_KEY_OVERRIDES.get(f"{file_path.name}|{key}", key)
        expected = _unquote(versions[key])
        # Mirror Get-SourceBuildVersion's -StripVPrefix (-replace '^v', '').
        if "-StripVPrefix" in line and expected.startswith("v"):
            expected = expected[1:]
        if m_def.group(1) == expected:
            return None
        return line[: m_def.start(1)] + expected + line[m_def.end(1):]

    return _rewrite_lines(root, file_path, dry_run, rewrite)


def check_script_defaults(root: Path, versions: dict[str, str]) -> int:
    stale = []
    for path in script_default_target_files(root):
        if _update_script_defaults_inner(root, path, versions, dry_run=True):
            stale.append(str(path.relative_to(root)))
    if stale:
        print("Windows build-script -DefaultValue pins are stale:", file=sys.stderr)
        for p in stale:
            print(f"- {p}", file=sys.stderr)
        print("Run: python3 docs/scripts/sync_versions.py --write", file=sys.stderr)
        return 1
    print("Windows build-script -DefaultValue pins match versions.env.")
    return 0


def write_script_defaults(root: Path, versions: dict[str, str]) -> int:
    changed = []
    for path in script_default_target_files(root):
        if _update_script_defaults_inner(root, path, versions, dry_run=False):
            changed.append(str(path.relative_to(root)))
    if changed:
        print("Synced Windows build-script -DefaultValue pins in:")
        for p in changed:
            print(f"- {p}")
    else:
        print("Windows build-script -DefaultValue pins already match versions.env.")
    return 0
