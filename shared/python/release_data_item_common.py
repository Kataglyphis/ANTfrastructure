#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Isolated-loading, safe-name and Git-revision primitives for data-item releases."""

from __future__ import annotations

import importlib.util
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
from contextlib import suppress
from dataclasses import dataclass
from pathlib import Path
from types import ModuleType
from typing import Any

FLAT_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]*\Z")
SHA = re.compile(r"[0-9a-f]{40}\Z")
REGULAR_MODES = frozenset({"100644", "100755"})
RESERVED_DEVICES = frozenset(
    {"CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$", "CLOCK$"}
    | {f"COM{number}" for number in range(1, 10)}
    | {f"LPT{number}" for number in range(1, 10)}
)


class ReleaseError(ValueError):
    """A release candidate or published release violates the data-item contract."""


class ReleaseNotFound(ReleaseError):
    """A successful GitHub listing contained no release with the requested tag."""


class GitHubError(ReleaseError):
    """GitHub failed; this is distinct from a successful listing with no match."""


@dataclass(frozen=True)
class RevisionEntry:
    """One path and its object identity in the requested Git revision."""

    path: Path
    mode: str
    oid: str


class SnapshotDirectory:
    """Own a private flat snapshot without TemporaryDirectory finalizer warnings."""

    def __init__(self, prefix: str) -> None:
        self.path = Path(tempfile.mkdtemp(prefix=prefix))
        self.closed = False

    def cleanup(self) -> None:
        """Restore owner write permission and remove the snapshot once."""
        if self.closed:
            return
        if self.path.exists():
            self.path.chmod(0o700)
            for path in self.path.rglob("*"):
                if path.is_file() and not path.is_symlink():
                    path.chmod(0o644)
            shutil.rmtree(self.path)
        self.closed = True

    def __del__(self) -> None:
        with suppress(OSError):
            self.cleanup()


def load_module(path: Path, name: str) -> ModuleType:
    """Load one explicit file without relying on sys.path or the import environment."""
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise ReleaseError(f"cannot load shared module: {path}")
    module = importlib.util.module_from_spec(spec)
    # dataclasses looks its own module up in sys.modules.
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def load_sibling(name: str) -> ModuleType:
    """Load a sibling by path, including under Python's isolated mode."""
    if not re.fullmatch(r"[A-Za-z0-9_]+", name):
        raise ReleaseError(f"invalid sibling module name: {name!r}")
    return load_module(Path(__file__).resolve().with_name(f"{name}.py"), f"_data_item_{name}")


helpers = load_sibling("attach_release_assets")


def normalized_form(value: str) -> str:
    """Return the NFKC form used for every safety-relevant comparison."""
    return unicodedata.normalize("NFKC", value)


def name_key(name: str) -> str:
    """Return the compatibility-normalized, case-insensitive collision key."""
    return normalized_form(name).casefold()


def _validate_component_form(component: str) -> None:
    if not component or component in (".", "..") or "/" in component or "\\" in component:
        raise ReleaseError(f"unsafe path component: {component!r}")
    if component != component.rstrip(" ."):
        raise ReleaseError(f"path component ends in a dot or space: {component!r}")
    if ":" in component:
        raise ReleaseError(f"alternate-data-stream syntax is forbidden: {component!r}")
    if any(ord(character) < 32 or ord(character) == 127 for character in component):
        raise ReleaseError(f"control character in path component: {component!r}")
    device = component.split(".", 1)[0].rstrip(" .").upper()
    if device in RESERVED_DEVICES:
        raise ReleaseError(f"Win32 reserved device name: {component!r}")


def validate_component(component: str) -> None:
    """Reject unsafe raw and NFKC forms without banning stable Unicode names."""
    normalized = normalized_form(component)
    _validate_component_form(component)
    if normalized != component:
        _validate_component_form(normalized)


def validate_flat_name(name: Any) -> None:
    """Apply the flat ASCII payload alphabet and the shared component rules."""
    if not isinstance(name, str) or not FLAT_NAME.fullmatch(name):
        raise ReleaseError(f"unsafe flat file name: {name!r}")
    validate_component(name)


def validate_names(names: list[str]) -> None:
    """Require safe names with no normalized or casefold collisions."""
    seen: set[str] = set()
    for name in names:
        validate_flat_name(name)
        key = name_key(name)
        if key in seen:
            raise ReleaseError(f"duplicate or normalized file-name collision: {name!r}")
        seen.add(key)


def _archive_form(raw: str, directory: bool) -> str:
    if not raw or raw.startswith("/") or "\\" in raw:
        raise ReleaseError(f"unsafe archive member: {raw!r}")
    trailing = raw.endswith("/")
    if trailing and not directory:
        raise ReleaseError(f"regular archive member has a trailing slash: {raw!r}")
    name = raw[:-1] if trailing else raw
    parts = name.split("/")
    if not name or any(part in ("", ".", "..") for part in parts):
        raise ReleaseError(f"unsafe archive member: {raw!r}")
    for part in parts:
        validate_component(part)
    return name


def archive_names(raw: str, directory: bool) -> tuple[str, str]:
    """Validate raw and NFKC tar paths and return both without extraction."""
    normalized = normalized_form(raw)
    raw_name = _archive_form(raw, directory)
    normalized_name = _archive_form(normalized, directory)
    return raw_name, normalized_name


def archive_name(raw: str, directory: bool) -> str:
    """Return the raw member name after dual-form validation."""
    return archive_names(raw, directory)[0]


def _source_relative(relative: Path) -> str:
    text = relative.as_posix()
    if relative.is_absolute() or not text or text == ".":
        raise ReleaseError(f"invalid revision-relative source path: {relative}")
    for part in text.split("/"):
        validate_component(part)
    return text


def _git(root: Path, arguments: list[str], input_bytes: bytes | None = None) -> bytes:
    command = ["git", "--no-replace-objects", "-C", str(root), *arguments]
    try:
        result = subprocess.run(command, input=input_bytes, check=True, capture_output=True)
    except subprocess.CalledProcessError as error:
        detail = (error.stderr or b"").decode("utf-8", "replace").strip()
        raise ReleaseError(f"git source query failed: {detail or error}") from error
    return result.stdout


def revision_entries(root: Path, revision: str, relative: Path, recursive: bool = False) -> list[RevisionEntry]:
    """Read safe source entries and reject symlink, gitlink and special blobs."""
    if not SHA.fullmatch(revision):
        raise ReleaseError("revision must be exactly 40 lowercase hexadecimal characters")
    path = _source_relative(relative)
    arguments = ["ls-tree", "-z"]
    if recursive:
        arguments.append("-r")
    arguments.extend([revision, "--", path])
    raw = _git(root, arguments)
    entries: list[RevisionEntry] = []
    seen: set[str] = set()
    for record in raw.split(b"\0"):
        if not record:
            continue
        try:
            metadata, raw_path = record.split(b"\t", 1)
            mode_raw, kind_raw, oid_raw = metadata.split(b" ", 2)
            mode, kind, oid = mode_raw.decode("ascii"), kind_raw.decode("ascii"), oid_raw.decode("ascii")
            source_path = raw_path.decode("utf-8")
        except (ValueError, UnicodeError) as error:
            raise ReleaseError("invalid Git tree entry") from error
        if not SHA.fullmatch(oid):
            raise ReleaseError(f"invalid Git object ID for {source_path}")
        if kind != "blob" or mode not in REGULAR_MODES:
            raise ReleaseError(f"source is not a regular non-symlink blob at {revision}: {source_path}")
        _source_relative(Path(source_path))
        key = name_key(source_path)
        if key in seen:
            raise ReleaseError(f"normalized source-path collision: {source_path}")
        seen.add(key)
        entries.append(RevisionEntry(Path(source_path), mode, oid))
    if not recursive and (len(entries) != 1 or entries[0].path.as_posix() != path):
        raise ReleaseError(f"source is absent at revision {revision}: {path}")
    return entries


def read_revision_bytes(root: Path, revision: str, relative: Path) -> bytes:
    """Read bytes only from a regular blob in the requested commit, never the worktree."""
    entries = revision_entries(root, revision, relative)
    entry = entries[0]
    return _git(root, ["cat-file", "blob", entry.oid])


def github_failure(action: str, error: subprocess.CalledProcessError) -> GitHubError:
    """Describe a failed GitHub operation without attempting any repair."""
    detail = (error.stderr or "").strip()
    return GitHubError(f"{action} failed{': ' + detail if detail else ''}; no repair was attempted")


def list_releases(repo: str) -> list[dict[str, Any]]:
    """Read every release page; an error is never treated as an absent release."""
    command = ["gh", "api", "--paginate", "--slurp", f"repos/{repo}/releases?per_page=100"]
    try:
        result = subprocess.run(command, check=True, capture_output=True, text=True)
    except subprocess.CalledProcessError as error:
        raise github_failure("GitHub release listing", error) from error
    try:
        pages = json.loads(result.stdout)
    except json.JSONDecodeError as error:
        raise GitHubError("GitHub returned invalid release pages") from error
    if not isinstance(pages, list) or any(not isinstance(page, list) for page in pages):
        raise GitHubError("GitHub returned invalid release pages")
    releases = [release for page in pages for release in page]
    if any(not isinstance(release, dict) for release in releases):
        raise GitHubError("GitHub returned an invalid release object")
    return releases


def find_release(repo: str, tag: str) -> dict[str, Any] | None:
    """Find one exact tag in a successful, fully paginated release listing."""
    matches = [release for release in list_releases(repo) if release.get("tag_name") == tag]
    if len(matches) > 1:
        raise GitHubError(f"GitHub returned duplicate releases for {tag}")
    return matches[0] if matches else None


def remote_tag(repo: str, tag: str, revision: str) -> None:
    """Peel an annotated or lightweight remote tag to its commit."""
    try:
        actual = helpers.tag_commit(repo, tag)
    except subprocess.CalledProcessError as error:
        raise github_failure("GitHub tag resolution", error) from error
    except (KeyError, TypeError, ValueError) as error:
        raise GitHubError(f"GitHub returned an invalid tag object: {error}") from error
    if actual != revision:
        raise ReleaseError(f"remote tag {tag} peels to {actual}, not {revision}")


def remote_assets(repo: str, release_id: int) -> list[dict[str, Any]]:
    """Read every published asset page and validate the response shape."""
    try:
        assets = helpers.release_assets(repo, release_id)
    except subprocess.CalledProcessError as error:
        raise github_failure("GitHub asset listing", error) from error
    except (KeyError, TypeError, ValueError) as error:
        raise GitHubError(f"GitHub returned invalid asset pages: {error}") from error
    if any(not isinstance(asset, dict) or not isinstance(asset.get("name"), str) for asset in assets):
        raise GitHubError("GitHub returned an invalid asset object")
    return assets


def download_release(repo: str, tag: str, directory: Path) -> None:
    """Download published bytes without changing the release."""
    command = ["gh", "release", "download", tag, "--repo", repo, "--dir", str(directory)]
    try:
        subprocess.run(command, check=True, capture_output=True, text=True)
    except subprocess.CalledProcessError as error:
        raise github_failure("GitHub release download", error) from error
