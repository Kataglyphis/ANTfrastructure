#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Every CI lane runs in the images versions.env composes; a spelled-out copy of the ref is a finding.

Usage: verify_ci_image_refs.py [<consumer root>]  (versions.env always comes from this repo)
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
HUB_ROOT = HERE.parent.parent
VERSIONS_ENV = HERE / "01-core" / "versions.env"
# The add-ons build-addon-image.sh builds; a Linux lane asks for one through its action's `addon:` input.
ADDON_LIST = HERE / "01-core" / "addon-images.txt"
ADDON_NAME_RE = re.compile(r"^[a-z][a-z0-9]*$")

import gate_scope

# Action (under <root>/.github/actions/) -> image input -> canonical ref; `target-arch: arm64` selects `image-arm64`.
CONTAINER_ACTIONS = {
    "prepare-linux-ci-host": {"image": "linux"},
    "run-in-linux-container": {"image": "linux"},
    "prepare-windows-container-host": {"image": "windows", "image-arm64": "windows-arm64"},
    "run-in-windows-container": {"image": "windows", "image-arm64": "windows-arm64"},
}
ADDON_ACTIONS = ("prepare-linux-ci-host", "run-in-linux-container")

# "<path>::<tag>" -> reason for a deliberate non-canonical tag; a row whose tag is gone is STALE and fails.
EXCUSED: dict[str, str] = {}

# .psm1 included: a module is exactly where a "shared" copy would be parked.
SCRIPT_PATTERNS = ("*.sh", "*.ps1", "*.psm1")

REF_RE = re.compile(r"kataglyphis_beschleuniger:([A-Za-z0-9][A-Za-z0-9._-]*)")
USES_RE = re.compile(r"^(\s*)(?:-\s+)?uses:\s*(\S+)")
# A mapping line whose whole value is the ref; refs inside `run:` or expressions are B's and C's.
YAML_ENTRY_RE = re.compile(r"^\s*(?:-\s+)?([A-Za-z_][A-Za-z0-9_.-]*):\s*(.*?)\s*$")
IMAGE_RE = re.compile(r"^\s*(image|image-arm64):\s*(.*?)\s*$")
ADDON_RE = re.compile(r"^\s*addon:\s*(.*?)\s*$")
LIST_ITEM_RE = re.compile(r"^(\s*)-\s")
DEFAULT_RE = re.compile(r"^    default:\s*(.*?)\s*$")


def fail(msg: str) -> None:
    sys.stderr.write(f"FAIL: {msg}\n")


def load_versions(path: Path) -> dict[str, str]:
    """versions.env is inert KEY=value data -- parsed, never sourced."""
    out: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        if key.strip() == key and key[:1].isupper():
            out[key] = value.strip().strip("'\"")
    return out


# Each canonical ref's name and the versions.env key holding its tag.
TAG_KEYS = {
    "linux": "CI_IMAGE_LINUX_TAG",
    "windows": "CI_IMAGE_WINDOWS_TAG",
    "windows-arm64": "CI_IMAGE_WINDOWS_ARM64_TAG",
}


def canonical_refs() -> dict[str, str]:
    versions = load_versions(VERSIONS_ENV)
    missing = [k for k in ("IMAGE_REGISTRY_PREFIX", *TAG_KEYS.values()) if not versions.get(k)]
    if missing:
        raise SystemExit(f"FAIL: {VERSIONS_ENV}: missing {', '.join(missing)}")
    prefix = versions["IMAGE_REGISTRY_PREFIX"]
    return {name: f"{prefix}:{versions[key]}" for name, key in TAG_KEYS.items()}


def addon_refs() -> dict[str, str]:
    """Add-on name -> its :latest-<name> index, as addon_image_tag in tag-naming.sh composes it."""
    if not ADDON_LIST.is_file():
        raise SystemExit(f"FAIL: {ADDON_LIST}: missing")
    names = []
    for line in ADDON_LIST.read_text(encoding="utf-8").splitlines():
        name = line.split("#", 1)[0].strip()
        if not name:
            continue
        if not ADDON_NAME_RE.match(name):
            raise SystemExit(f"FAIL: {ADDON_LIST}: {name!r} is not an add-on name")
        names.append(name)
    if not names:
        raise SystemExit(f"FAIL: {ADDON_LIST}: names no add-on")
    prefix = load_versions(VERSIONS_ENV)["IMAGE_REGISTRY_PREFIX"]
    return {name: f"{prefix}:latest-{name}" for name in names}


def yaml_files(root: Path) -> list[Path]:
    gh = root / ".github"
    found = sorted(gh.glob("workflows/*.yml")) + sorted(gh.glob("workflows/*.yaml"))
    return found + sorted(gh.glob("actions/*/action.yml")) + sorted(gh.glob("actions/*/action.yaml"))


def script_files(root: Path) -> list[Path]:
    """Tracked shell and PowerShell under the root. gate_scope owns the rules."""
    return [root / rel for rel in gate_scope.tracked(str(root), SCRIPT_PATTERNS)]


def addon_of(ref: str, addons: dict[str, str]) -> str | None:
    """The add-on whose ref this is, or None."""
    return next((name for name, addon in addons.items() if addon == ref), None)


def frozen_ref_re(refs: dict[str, str]) -> re.Pattern:
    """A canonical ref as a whole tag; `.` is not a continuation, so a ref ending a sentence still counts."""
    return re.compile(
        f"(?:{'|'.join(re.escape(ref) for ref in sorted(set(refs.values())))})"
        r"(?![A-Za-z0-9_-])"
    )


def ask_instead(path: Path, addon: str | None = None) -> str:
    """The ref owner for this file's language, by lower-cased suffix since pathspecs may ignore case."""
    if addon:
        return f"bash <ANTfrastructure>/linux/scripts/ci-image-ref.sh --addon {addon}"
    if path.suffix.lower() == ".sh":
        return "bash <ANTfrastructure>/linux/scripts/ci-image-ref.sh [--windows|--windows-arm64]"
    return "Get-CiImageReference [-Windows [-TargetArch arm64]] (WindowsContainerImage.Common.psm1)"


def check_script_copies(root: Path, files: list[Path], frozen: re.Pattern, addons: dict[str, str]) -> int:
    """D, script half: a script must ASK for the ref, never spell it out."""
    bad = 0
    for path in files:
        rel = path.relative_to(root).as_posix()
        # Strict decoding: errors="replace" would turn an unreadable file into a silent green.
        text = path.read_text(encoding="utf-8")
        for n, line in enumerate(text.replace("\r\n", "\n").split("\n"), 1):
            found = frozen.search(line)
            if not found:
                continue
            fail(
                f"{rel}:{n}: a spelled-out copy of the family CI image ref, frozen at today's tag. "
                f"Ask the owner instead: {ask_instead(path, addon_of(found.group(0), addons))}\n      {line.strip()}"
            )
            bad += 1
    return bad


def check_yaml_copies(root: Path, files: list[Path], frozen: re.Pattern, addons: dict[str, str]) -> int:
    """D, YAML half: `KEY: <the family ref>` is a copy; `default:` is the owner."""
    bad = 0
    for path in files:
        rel = path.relative_to(root).as_posix()
        text = path.read_text(encoding="utf-8")
        for n, line in enumerate(text.replace("\r\n", "\n").split("\n"), 1):
            entry = YAML_ENTRY_RE.match(line)
            if not entry:
                continue
            key, value = entry.group(1), entry.group(2).strip().strip("'\"")
            if key == "default" or not frozen.fullmatch(value):
                continue
            addon = addon_of(value, addons)
            if addon:
                fail(
                    f"{rel}:{n}: `{key}:` is a copy of the `{addon}` add-on's ref. "
                    f"Pass `addon: {addon}` to {' or '.join(ADDON_ACTIONS)} instead.\n      {line.strip()}"
                )
                bad += 1
                continue
            fail(
                f"{rel}:{n}: `{key}:` is a copy of the family CI image ref. The four "
                "container actions carry it as their `image:` input default -- "
                f"omit the input rather than hoisting the ref into YAML.\n      {line.strip()}"
            )
            bad += 1
    return bad


def image_input_default(text: str, name: str = "image") -> str | None:
    """The `default:` of top-level input `name`, or None; hand-parsed because the gate runs on the stdlib alone."""
    # The input NAME inside an action's `inputs:` block, not a value.
    input_key = re.compile(rf"^  {re.escape(name)}:\s*$")
    lines = text.replace("\r\n", "\n").split("\n")
    for i, line in enumerate(lines):
        if not input_key.match(line):
            continue
        for follow in lines[i + 1:]:
            if follow.strip() and not follow.startswith("    "):
                return None  # next input reached, no default
            m = DEFAULT_RE.match(follow)
            if m:
                return m.group(1).strip().strip("'\"")
    return None


def check_action_defaults(root: Path, refs: dict[str, str]) -> tuple[int, int]:
    """A: every image input default is present and equals its composed ref."""
    bad = seen = 0
    for name, inputs in sorted(CONTAINER_ACTIONS.items()):
        path = root / ".github" / "actions" / name / "action.yml"
        if not path.is_file():
            continue
        rel = path.relative_to(root).as_posix()
        text = path.read_text(encoding="utf-8")
        for input_name, platform in sorted(inputs.items()):
            seen += 1
            value = image_input_default(text, input_name)
            if value is None:
                fail(
                    f"{rel}: the `{input_name}` input has no `default:` -- callers would have to "
                    "re-type the tag, which is the drift this gate exists to stop."
                )
                bad += 1
            elif value != refs[platform]:
                fail(f"{rel}: `{input_name}` default is {value}, versions.env composes {refs[platform]}")
                bad += 1
    return bad, seen


def literal_refs(text: str) -> list[tuple[int, str, str]]:
    """(line number, tag, line) for every kataglyphis_beschleuniger:<tag> literal."""
    out = []
    for n, line in enumerate(text.replace("\r\n", "\n").split("\n"), 1):
        for m in REF_RE.finditer(line):
            out.append((n, m.group(1), line.strip()))
    return out


def check_literals(root: Path, files: list[Path], refs: dict[str, str], addons: dict[str, str]) -> tuple[int, set]:
    """B: every literal tag under .github/ is one of the canonical ones or an add-on's."""
    canonical_tags = {ref.rsplit(":", 1)[1] for ref in refs.values()}
    addon_tags = {ref.rsplit(":", 1)[1] for ref in addons.values()}
    bad = 0
    used_excuses = set()
    for path in files:
        rel = path.relative_to(root).as_posix()
        for lineno, tag, line in literal_refs(path.read_text(encoding="utf-8")):
            if tag in canonical_tags or tag in addon_tags:
                continue
            key = f"{rel}::{tag}"
            if key in EXCUSED:
                used_excuses.add(key)
                continue
            fail(
                f"{rel}:{lineno}: non-canonical image tag ':{tag}' "
                f"(canonical: {' / '.join(sorted(canonical_tags))}; add-ons: {' / '.join(sorted(addon_tags))})\n      {line}"
            )
            bad += 1
    return bad, used_excuses


def container_action(uses: str) -> str | None:
    """The name of the container action a `uses:` reference calls, or None."""
    ref = uses.strip().strip("'\"").split("@", 1)[0].rstrip("/")
    return next((name for name in CONTAINER_ACTIONS if ref.endswith(".github/actions/" + name)), None)


def check_addon_input(rel: str, lineno: int, action: str, value: str, addons: dict[str, str]) -> int:
    """C, add-on half: a literal `addon:` names a listed add-on; an expression is the action's to refuse at run time."""
    if action not in ADDON_ACTIONS or not value or "${{" in value or value in addons:
        return 0
    fail(f"{rel}:{lineno}: `addon: {value}` names no add-on (01-core/addon-images.txt: {', '.join(addons)})")
    return 1


def check_call_sites(root: Path, files: list[Path], refs: dict[str, str], addons: dict[str, str]) -> int:
    """C: a literal handed to one of the four actions matches that input's ref, a canonical-but-wrong tag B cannot see."""
    bad = 0
    addon_tags = {ref.rsplit(":", 1)[1] for ref in addons.values()}
    for path in files:
        rel = path.relative_to(root).as_posix()
        pending = None  # (the action's name, indent of the `uses:` line)
        for lineno, line in enumerate(
                path.read_text(encoding="utf-8").replace("\r\n", "\n").split("\n"), 1):
            uses = USES_RE.match(line)
            if uses:
                action = container_action(uses.group(2))
                pending = (action, len(uses.group(1))) if action else None
                continue
            if pending is None:
                continue
            item = LIST_ITEM_RE.match(line)
            if item and len(item.group(1)) <= pending[1]:
                pending = None  # next step; this one passed no image literal
                continue
            addon = ADDON_RE.match(line)
            if addon:
                bad += check_addon_input(rel, lineno, pending[0], addon.group(1).strip("'\""), addons)
                continue
            image = IMAGE_RE.match(line)
            if image:
                bad += check_image_input(f"{rel}:{lineno}", CONTAINER_ACTIONS[pending[0]], image, refs, addon_tags)
    return bad


def check_image_input(where: str, inputs: dict[str, str], image: re.Match, refs: dict[str, str],
                      addon_tags: set[str]) -> int:
    """C, image half: a literal handed to an image input is that input's ref."""
    # An image input this action does not have is actionlint's to report.
    if image.group(1) not in inputs:
        return 0
    platform = inputs[image.group(1)]
    found = REF_RE.search(image.group(2))
    # No literal resolves through the action default; literals in expressions were check_literals'.
    if not found or found.group(1) == refs[platform].rsplit(":", 1)[1]:
        return 0
    # An add-on ref on a Linux action is check D's copy, which names the `addon:` input.
    if platform == "linux" and found.group(1) in addon_tags:
        return 0
    fail(
        f"{where}: `{image.group(1)}:` of a {platform.split('-')[0]} action "
        f"is handed ':{found.group(1)}'; it must run {refs[platform]}"
    )
    return 1


def main() -> int:
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else HUB_ROOT
    refs = canonical_refs()
    addons = addon_refs()
    print(f"== CI image refs under {root} ==")
    for name, ref in refs.items():
        print(f"   {name:<13} {ref}")
    for name, ref in addons.items():
        print(f"   {'addon ' + name:<13} {ref}")

    files = yaml_files(root)
    if not files:
        # A gate that checks nothing must not report green.
        fail(f"no workflow or action YAML under {root}/.github -- wrong root?")
        return 1

    # After the wrong-root refusal, whose message is more useful than gate_scope's.
    try:
        scripts = script_files(root)
    except gate_scope.ScopeError as exc:
        return gate_scope.die(exc)
    # A repo may legitimately have no scripts at all, so an empty set is allowed but reported.
    gate_scope.assert_non_empty(scripts, root, SCRIPT_PATTERNS, "allow", "ci-image-refs")

    bad, checked = check_action_defaults(root, refs)
    lit_bad, used_excuses = check_literals(root, files, refs, addons)
    bad += lit_bad
    bad += check_call_sites(root, files, refs, addons)
    frozen = frozen_ref_re({**refs, **addons})
    bad += check_yaml_copies(root, files, frozen, addons)
    bad += check_script_copies(root, scripts, frozen, addons)

    for stale in sorted(set(EXCUSED) - used_excuses):
        fail(f"EXCUSED row is stale (that tag no longer appears): {stale} -- delete it")
        bad += 1

    if bad:
        sys.stderr.write(f"CI IMAGE REF GATE FAILED ({bad} finding(s))\n")
        return 1
    print(
        f"CI IMAGE REFS OK ({len(files)} YAML file(s), {len(scripts)} script(s), "
        f"{checked} container action default(s))"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
