"""Shell `${KEY:-<version>}` fallbacks for a versions.env key; sync_versions.py writes and checks them."""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

from pin_rewrite import assert_write_within_root

# The trees a build or gate script lives in; third_party and generated logs are not ours to rewrite.
ROOTS = ("linux", "windows", "shared", ".github", "cmake", "scripts")
SKIP_DIRS = {".git", "third_party", "node_modules", "logs", "__pycache__"}
_FALLBACK = re.compile(r"\$\{([A-Z][A-Z0-9_]*):-([^}$]*)\}")
# Only a version, commit or hash literal is a pin; a switch such as `false` or `unset` is a behavior default.
_VERSIONISH = re.compile(r"v?\d+(?:\.\d+)+(?:[-+.][0-9A-Za-z.]+)?|[0-9a-f]{40}|[0-9a-f]{64}")


def _is_script(name: str) -> bool:
    return name.endswith((".sh", ".bash", ".yml", ".yaml")) or name.startswith("Dockerfile")


def target_files(root: Path) -> list[Path]:
    """Every script under ROOTS."""
    found = []
    for top in ROOTS:
        for dirpath, dirnames, filenames in os.walk(root / top):
            dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
            found.extend(Path(dirpath) / f for f in sorted(filenames) if _is_script(f))
    return found


def _wanted(literal: str, pin: str) -> str:
    """The pin spelled the way the fallback spells it: a fallback without the tag's `v` keeps going without it."""
    if literal.startswith("v") == pin.startswith("v"):
        return pin
    return pin[1:] if pin.startswith("v") else "v" + pin


def _rewrite(text: str, versions: dict[str, str]) -> tuple[str, list[str]]:
    stale: list[str] = []

    def fix(m: re.Match) -> str:
        key, literal = m.group(1), m.group(2)
        pin = versions.get(key, "")
        if not pin or not _VERSIONISH.fullmatch(literal):
            return m.group(0)
        want = _wanted(literal, pin)
        if literal == want:
            return m.group(0)
        stale.append(f"{key}:-{literal} (pin {pin})")
        return "${" + key + ":-" + want + "}"

    return _FALLBACK.sub(fix, text), stale


def _sync(root: Path, versions: dict[str, str], write: bool) -> list[str]:
    report = []
    for path in target_files(root):
        try:
            with open(path, encoding="utf-8", newline="") as fh:
                text = fh.read()
        except (OSError, UnicodeDecodeError):
            continue
        new, stale = _rewrite(text, versions)
        if not stale:
            continue
        rel = path.relative_to(root).as_posix()
        report.extend(f"{rel}: {s}" for s in stale)
        if write:
            assert_write_within_root(root, path)
            with open(path, "w", encoding="utf-8", newline="") as fh:
                fh.write(new)
    return report


def check_shell_fallbacks(root: Path, versions: dict[str, str]) -> int:
    stale = _sync(root, versions, write=False)
    if stale:
        print("Shell version fallbacks differ from versions.env:", file=sys.stderr)
        for s in stale:
            print(f"- {s}", file=sys.stderr)
        print("Run: python3 docs/scripts/sync_versions.py --write", file=sys.stderr)
        return 1
    print("Shell version fallbacks match versions.env.")
    return 0


def write_shell_fallbacks(root: Path, versions: dict[str, str]) -> int:
    changed = _sync(root, versions, write=True)
    if changed:
        print("Synced shell version fallbacks:")
        for s in changed:
            print(f"- {s}")
    else:
        print("Shell version fallbacks already match versions.env.")
    return 0
