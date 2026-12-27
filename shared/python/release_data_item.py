#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Verify or explicitly finalize one immutable ModelANT or AssetANT data-item release."""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import lzma
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import attach_release_assets as helpers

NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*\Z")
TAG = re.compile(r"(?P<name>[A-Za-z0-9][A-Za-z0-9._-]*)-v(?P<version>[1-9][0-9]*)\Z")
SHA256 = re.compile(r"[0-9a-f]{64}\Z")
CHECKSUM_ROW = re.compile(r"(?P<shaft>[0-9a-f]{64})  (?P<name>[A-Za-z0-9][A-Za-z0-9._+-]*)\Z")
MAX_NOTES_CHARACTERS = 125000
MAX_ATTRIBUTION_BYTES = 16 * 1024 * 1024
CHUNK_BYTES = 1024 * 1024


class ReleaseError(ValueError):
    """A release candidate or published release violates the data-item contract."""


class ReleaseNotFound(ReleaseError):
    """A successful GitHub listing contained no release with the requested tag."""


class GitHubError(ReleaseError):
    """GitHub failed; this is distinct from a successful listing with no match."""


@dataclass(frozen=True)
class Item:
    """The tag, checkout and metadata that identify one data item."""

    kind: str
    variant: str
    root: Path
    name: str
    version: int
    tag: str
    revision: str
    spec_path: Path
    spec: dict[str, Any]


@dataclass(frozen=True)
class Prepared:
    """A fully checked local payload and its deterministic release notes."""

    item: Item
    files: tuple[Path, ...]
    checksums: str
    notes: str


def _object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise ReleaseError(f"duplicate JSON key: {key}")
        result[key] = value
    return result


def _constant(value: str) -> None:
    raise ReleaseError(f"invalid JSON number: {value}")


def read_json(path: Path) -> dict[str, Any]:
    """Read strict UTF-8 JSON, rejecting duplicate keys and non-finite numbers."""
    if path.is_symlink() or not path.is_file():
        raise ReleaseError(f"metadata is not a regular file: {path}")
    try:
        value = json.loads(
            path.read_text(encoding="utf-8"),
            object_pairs_hook=_object,
            parse_constant=_constant,
        )
    except (json.JSONDecodeError, UnicodeError) as error:
        raise ReleaseError(f"invalid JSON in {path}: {error}") from error
    if not isinstance(value, dict):
        raise ReleaseError(f"metadata must be a JSON object: {path}")
    return value


def _text(spec: dict[str, Any], key: str, *, empty: bool = False) -> str:
    value = spec.get(key)
    if not isinstance(value, str) or (not empty and not value.strip()) or "\n" in value or "\r" in value:
        raise ReleaseError(f"metadata {key} must be one {'possibly empty' if empty else 'non-empty'} line")
    return value


def _safe_name(value: Any, field: str) -> str:
    if not isinstance(value, str) or not helpers.ASSET.fullmatch(value):
        raise ReleaseError(f"metadata {field} is not a safe flat file name")
    return value


def _integer(value: Any, field: str) -> int:
    if type(value) is not int or value < 1:
        raise ReleaseError(f"metadata {field} must be a positive integer, not a boolean")
    return value


def parse_tag(tag: str) -> tuple[str, int]:
    """Derive the item name and numeric version only from a strict data-item tag."""
    match = TAG.fullmatch(tag)
    if match is None or not NAME.fullmatch(match["name"]):
        raise ReleaseError("tag must be <name>-v<N>, with N positive and no leading zero")
    try:
        version = int(match["version"])
    except ValueError as error:
        raise ReleaseError("tag version is too large") from error
    return match["name"], version


def checked_head(root: Path, revision: str) -> None:
    """Require the checkout itself to be at the full revision named by the caller."""
    if not helpers.SHA.fullmatch(revision):
        raise ReleaseError("revision must be exactly 40 lowercase hexadecimal characters")
    result = subprocess.run(
        ["git", "-C", str(root), "rev-parse", "--verify", "HEAD^{commit}"],
        check=True,
        capture_output=True,
        text=True,
    )
    head = result.stdout.strip()
    if not helpers.SHA.fullmatch(head) or head != revision:
        raise ReleaseError(f"checked-out HEAD {head!r} does not equal revision {revision}")


def _model_variant(spec: dict[str, Any], version: int) -> str:
    if "version" in spec:
        raise ReleaseError("model.json uses no version field; GenAI models use release")
    kind = spec.get("kind", "detection")
    if kind not in ("detection", "text-generation"):
        raise ReleaseError(f"unsupported model kind: {kind!r}")
    if "release" in spec and _integer(spec["release"], "release") != version:
        raise ReleaseError("model release does not equal the tag version")
    if kind == "text-generation":
        if "release" not in spec:
            raise ReleaseError("a GenAI model needs an integer release equal to the tag version")
        package = spec.get("package")
        if not isinstance(package, dict):
            raise ReleaseError("a GenAI model needs package metadata")
        _safe_name(package.get("name"), "package.name")
        return "genai"
    checkpoint = spec.get("upstream", {}).get("checkpoint", {}) if isinstance(spec.get("upstream"), dict) else {}
    if not isinstance(checkpoint, dict):
        raise ReleaseError("a detector needs upstream.checkpoint metadata")
    _safe_name(checkpoint.get("file"), "upstream.checkpoint.file")
    if not isinstance(checkpoint.get("sha256"), str) or not SHA256.fullmatch(checkpoint["sha256"]):
        raise ReleaseError("upstream.checkpoint.sha256 must be 64 lowercase hexadecimal characters")
    return "detector"


def _metadata_variant(kind: str, spec: dict[str, Any], name: str, version: int) -> str:
    """Validate the kind-specific identity fields and return the payload variant."""
    if kind == "model":
        variant = _model_variant(spec, version)
        obligations = spec.get("license_obligations", [])
        if not isinstance(obligations, list) or any(
            not isinstance(value, str) or not value.strip() or "\n" in value or "\r" in value
            for value in obligations
        ):
            raise ReleaseError("license_obligations must be a list of non-empty single-line strings")
        return variant
    if _integer(spec.get("version"), "version") != version:
        raise ReleaseError("asset version does not equal the tag version")
    if spec["file"] != f"{name}.tar.xz":
        raise ReleaseError(f"asset file must be {name}.tar.xz")
    if not isinstance(spec.get("sha256"), str) or not SHA256.fullmatch(spec["sha256"]):
        raise ReleaseError("asset sha256 must be 64 lowercase hexadecimal characters")
    _text(spec, "attribution")
    _text(spec, "notes", empty=True)
    return "asset"


def load_item(kind: str, root: Path, tag: str, revision: str) -> Item:
    """Load and validate local identity without reading a payload or contacting GitHub."""
    if kind not in ("model", "asset"):
        raise ReleaseError("kind must be model or asset")
    if not helpers.SHA.fullmatch(revision):
        raise ReleaseError("revision must be exactly 40 lowercase hexadecimal characters")
    name, version = parse_tag(tag)
    root = root.resolve()
    checked_head(root, revision)
    relative = Path("models" if kind == "model" else "assets") / name / ("model.json" if kind == "model" else "asset.json")
    spec_path = root / relative
    spec = read_json(spec_path)
    if spec.get("name") != name:
        raise ReleaseError(f"metadata name {spec.get('name')!r} does not match tag item {name!r}")
    _safe_name(spec.get("file"), "file")
    _text(spec, "summary")
    _text(spec, "license")
    variant = _metadata_variant(kind, spec, name, version)
    return Item(kind, variant, root, name, version, tag, revision, spec_path, spec)


def expected_names(item: Item) -> list[str]:
    """Name the exact payload from metadata, never from files supplied by a caller."""
    spec = item.spec
    names = [spec["file"]]
    if item.kind == "asset":
        names.append(f"{item.name}.asset.json")
    else:
        names.extend(
            [f"{item.name}.LICENSE", f"{item.name}.NOTICE", f"{item.name}.model.json", f"{item.name}.contract.tar.gz"]
        )
        if item.variant == "detector":
            names.append(spec["upstream"]["checkpoint"]["file"])
        else:
            package = spec["package"]["name"]
            release = spec["release"]
            names.extend(
                [f"{package}_{release}_all.deb"]
                + [f"{package}-{release}-{arch}.flatpak" for arch in ("x86_64", "aarch64")]
            )
    folded = {name.casefold() for name in names}
    if len(names) != len(set(names)) or len(folded) != len(names) or "sha256sums" in folded:
        raise ReleaseError("metadata-derived payload names are duplicated, collide or reserve SHA256SUMS")
    return names


def hash_file(path: Path) -> str:
    """Hash a file in bounded chunks."""
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        while chunk := stream.read(CHUNK_BYTES):
            digest.update(chunk)
    return digest.hexdigest()


def same_bytes(left: Path, right: Path) -> bool:
    """Compare complete file contents without loading a large data item into memory."""
    if left.stat().st_size != right.stat().st_size:
        return False
    with left.open("rb") as one, right.open("rb") as two:
        while True:
            first, second = one.read(CHUNK_BYTES), two.read(CHUNK_BYTES)
            if first != second:
                return False
            if not first:
                return True


def parse_checksums(path: Path, files: tuple[Path, ...]) -> str:
    """Require one strict row per other payload file and independently verify every hash."""
    raw = path.read_bytes()
    if not raw.endswith(b"\n") or b"\r" in raw:
        raise ReleaseError("SHA256SUMS must use LF line endings and end with a newline")
    try:
        text = raw.decode("ascii")
    except UnicodeDecodeError as error:
        raise ReleaseError("SHA256SUMS must be ASCII") from error
    rows: dict[str, str] = {}
    for line in text.splitlines():
        match = CHECKSUM_ROW.fullmatch(line)
        if match is None:
            raise ReleaseError(f"malformed SHA256SUMS row: {line!r}")
        name, shaft = match["name"], match["shaft"]
        if name in rows or name.casefold() in {key.casefold() for key in rows}:
            raise ReleaseError(f"duplicate SHA256SUMS row: {name}")
        rows[name] = shaft
    expected = {file.name for file in files if file.name != "SHA256SUMS"}
    if set(rows) != expected or len(rows) != len(expected):
        missing, extra = sorted(expected - set(rows)), sorted(set(rows) - expected)
        raise ReleaseError(f"SHA256SUMS entries differ from payload; missing={missing}, extra={extra}")
    for file in files:
        if file.name != "SHA256SUMS" and hash_file(file) != rows[file.name]:
            raise ReleaseError(f"SHA256SUMS hash mismatch: {file.name}")
    return text


def _source(root: Path, relative: Path) -> Path:
    path = root / relative
    if path.is_symlink() or not path.is_file():
        raise ReleaseError(f"checkout source is not a regular file: {path}")
    return path


def _verify_copies(item: Item, payload: Path) -> None:
    if item.kind == "asset":
        copies = {f"{item.name}.asset.json": item.spec_path}
    else:
        directory = item.spec_path.parent
        copies = {
            f"{item.name}.model.json": item.spec_path,
            f"{item.name}.LICENSE": directory / "LICENSE",
            f"{item.name}.NOTICE": directory / "NOTICE",
        }
    for name, source in copies.items():
        if not same_bytes(payload / name, _source(item.root, source.relative_to(item.root))):
            raise ReleaseError(f"payload metadata copy differs from checkout: {name}")


def _load_license_verifier() -> Any:
    path = Path(__file__).resolve().parents[2] / "linux/scripts/verify_package_license.py"
    spec = importlib.util.spec_from_file_location("data_item_license_verifier", path)
    if spec is None or spec.loader is None:
        raise ReleaseError(f"cannot load the shared license verifier: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_contract(item: Item, archive_path: Path) -> None:
    """Apply ModelANT's declared project and fixture text checks to the contract archive."""
    with tarfile.open(archive_path, mode="r:gz") as archive:
        safe_tar_members(archive)
    verifier = _load_license_verifier()
    root = item.root
    declarations = (
        ("LICENSE", root / "LICENSE"),
        ("NOTICE", root / "NOTICE"),
        ("contracts/fixtures/LICENSE", root / "contracts/fixtures/LICENSE"),
        ("contracts/fixtures/NOTICE", root / "contracts/fixtures/NOTICE"),
    )
    rules: list[tuple[str, bytes]] = []
    for member, source in declarations:
        source = _source(root, source.relative_to(root))
        with source.open("rb") as stream:
            expected = verifier.normalized(verifier.limited_read(stream))
        if not expected:
            raise ReleaseError(f"empty declared license text: {source}")
        rules.append((member, expected))
    missing = verifier.check_package(archive_path, rules)
    if missing:
        raise ReleaseError(f"contract archive has missing or incorrect declared texts: {missing}")


def _archive_name(raw: str, directory: bool) -> str:
    if not raw or raw.startswith("/") or "\\" in raw or any(ord(char) < 32 for char in raw):
        raise ReleaseError(f"unsafe archive member: {raw!r}")
    trailing = raw.endswith("/")
    if trailing and not directory:
        raise ReleaseError(f"regular archive member has a trailing slash: {raw!r}")
    name = raw[:-1] if trailing else raw
    parts = name.split("/")
    if not name or any(part in ("", ".", "..") for part in parts) or ":" in parts[0]:
        raise ReleaseError(f"unsafe archive member: {raw!r}")
    return name


def safe_tar_members(archive: tarfile.TarFile, top_level: str | None = None) -> dict[str, tarfile.TarInfo]:
    """Read tar metadata only; reject traversal, links, special entries and ambiguous names."""
    members: dict[str, tarfile.TarInfo] = {}
    folded: set[str] = set()
    for entry in archive:
        if entry.type not in (tarfile.REGTYPE, tarfile.AREGTYPE, tarfile.DIRTYPE):
            raise ReleaseError(f"archive link or special entry is forbidden: {entry.name}")
        name = _archive_name(entry.name, entry.isdir())
        if top_level is not None and (name.split("/")[0] != top_level or (name == top_level and not entry.isdir())):
            raise ReleaseError(f"archive must have exactly one {top_level}/ top level")
        if name in members or name.casefold() in folded:
            raise ReleaseError(f"duplicate or case-colliding archive member: {name}")
        members[name], folded = entry, folded | {name.casefold()}
    if not members:
        raise ReleaseError("archive is empty")
    return members


def _member_bytes(archive: tarfile.TarFile, entry: tarfile.TarInfo, limit: int) -> bytes:
    stream = archive.extractfile(entry)
    if stream is None:
        raise ReleaseError(f"cannot read archive member: {entry.name}")
    with stream:
        content = stream.read(limit + 1)
        if len(content) > limit or stream.read(1):
            raise ReleaseError(f"archive text is too large: {entry.name}")
        return content


def _license_sources(item: Item) -> dict[str, Path]:
    base = item.root / "assets" / item.name / "licenses"
    if base.is_symlink():
        raise ReleaseError("asset licenses must be a real directory")
    if not base.exists():
        return {}
    if not base.is_dir():
        raise ReleaseError("asset licenses must be a real directory")
    result: dict[str, Path] = {}
    for path in base.rglob("*"):
        if path.is_symlink():
            raise ReleaseError(f"asset license link is forbidden: {path}")
        if path.is_dir():
            continue
        if not path.is_file():
            raise ReleaseError(f"asset license is not a regular file: {path}")
        relative = path.relative_to(base).as_posix()
        result[f"{item.name}/LICENSES/{relative}"] = path
    return result


def verify_asset_archive(item: Item, archive_path: Path) -> None:
    """Inspect an asset tar in place and compare its credit and optional license bytes."""
    if hash_file(archive_path) != item.spec["sha256"]:
        raise ReleaseError("asset archive hash does not equal asset.json sha256")
    with tarfile.open(archive_path, mode="r:xz") as archive:
        members = safe_tar_members(archive, item.name)
        attribution_name = f"{item.name}/ATTRIBUTION.txt"
        if attribution_name not in members or not members[attribution_name].isreg():
            raise ReleaseError(f"asset archive lacks {attribution_name}")
        try:
            attribution = _member_bytes(archive, members[attribution_name], MAX_ATTRIBUTION_BYTES).decode("utf-8")
        except UnicodeDecodeError as error:
            raise ReleaseError("ATTRIBUTION.txt must be UTF-8") from error
        lines = attribution.splitlines()
        for field in ("license", "attribution"):
            prefix = field.capitalize() + ":"
            values = [line.partition(":")[2].strip() for line in lines if line.startswith(prefix)]
            if values != [item.spec[field]]:
                raise ReleaseError(f"ATTRIBUTION.txt has incorrect {field} credit")
        for name, source in _license_sources(item).items():
            if name not in members or not members[name].isreg():
                raise ReleaseError(f"asset archive lacks preserved license: {name}")
            content = _member_bytes(archive, members[name], MAX_ATTRIBUTION_BYTES)
            if content != source.read_bytes():
                raise ReleaseError(f"asset archive changed preserved license: {name}")


def render_notes(item: Item, checksums: str) -> str:
    """Render the established ModelANT or AssetANT notes and their exact checksum block."""
    spec = item.spec
    if item.kind == "model":
        lines = [
            spec["summary"],
            "",
            f"License: {spec['license']} (see {item.name}.LICENSE and {item.name}.NOTICE).",
            "",
        ]
        obligations = spec.get("license_obligations", [])
        if obligations:
            lines.extend(["Obligations when redistributing:", *[f"- {value}" for value in obligations], ""])
    else:
        lines = [spec["summary"], "", f"License: {spec['license']}. Attribution: {spec['attribution']}."]
        if spec["notes"]:
            lines.extend(["", spec["notes"]])
        lines.extend(
            ["", f"`tar -xJf {spec['file']}` gives `{item.name}/`, with its credit in `{item.name}/ATTRIBUTION.txt`.", ""]
        )
    notes = "\n".join(lines) + "\nSHA-256:\n```\n" + checksums + "```\n"
    if len(notes) > MAX_NOTES_CHARACTERS:
        raise ReleaseError(f"release notes exceed GitHub's {MAX_NOTES_CHARACTERS}-character limit")
    return notes


def prepare_payload(item: Item, directory: Path) -> Prepared:
    """Validate the complete local payload before any online finalization work."""
    try:
        files = tuple(helpers.assets(directory))
    except ValueError as error:
        raise ReleaseError(str(error)) from error
    expected = set(expected_names(item)) | {"SHA256SUMS"}
    actual = {path.name for path in files}
    if actual != expected or len(files) != len(expected):
        raise ReleaseError(f"payload files differ from contract; missing={sorted(expected - actual)}, extra={sorted(actual - expected)}")
    by_name = {path.name: path for path in files}
    checksums = parse_checksums(by_name["SHA256SUMS"], files)
    _verify_copies(item, directory)
    if item.kind == "model":
        if item.variant == "detector":
            checkpoint = item.spec["upstream"]["checkpoint"]
            if hash_file(by_name[checkpoint["file"]]) != checkpoint["sha256"]:
                raise ReleaseError("detector checkpoint bytes do not match upstream.checkpoint.sha256")
        verify_contract(item, by_name[f"{item.name}.contract.tar.gz"])
    else:
        verify_asset_archive(item, by_name[item.spec["file"]])
    return Prepared(item, files, checksums, render_notes(item, checksums))


def _github_failure(action: str, error: subprocess.CalledProcessError) -> GitHubError:
    detail = (error.stderr or "").strip()
    return GitHubError(f"{action} failed{': ' + detail if detail else ''}; no repair was attempted")


def list_releases(repo: str) -> list[dict[str, Any]]:
    """Read every release page; an error is never treated as an absent release."""
    command = ["gh", "api", "--paginate", "--slurp", f"repos/{repo}/releases?per_page=100"]
    try:
        result = subprocess.run(command, check=True, capture_output=True, text=True)
    except subprocess.CalledProcessError as error:
        raise _github_failure("GitHub release listing", error) from error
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


def _remote_tag(repo: str, tag: str, revision: str) -> None:
    try:
        actual = helpers.tag_commit(repo, tag)
    except subprocess.CalledProcessError as error:
        raise _github_failure("GitHub tag resolution", error) from error
    except (KeyError, TypeError, ValueError) as error:
        raise GitHubError(f"GitHub returned an invalid tag object: {error}") from error
    if actual != revision:
        raise ReleaseError(f"remote tag {tag} peels to {actual}, not {revision}")


def _remote_assets(repo: str, release_id: int) -> list[dict[str, Any]]:
    try:
        assets = helpers.release_assets(repo, release_id)
    except subprocess.CalledProcessError as error:
        raise _github_failure("GitHub asset listing", error) from error
    except (KeyError, TypeError, ValueError) as error:
        raise GitHubError(f"GitHub returned invalid asset pages: {error}") from error
    if any(not isinstance(asset, dict) or not isinstance(asset.get("name"), str) for asset in assets):
        raise GitHubError("GitHub returned an invalid asset object")
    return assets


def _download_release(repo: str, tag: str, directory: Path) -> None:
    command = ["gh", "release", "download", tag, "--repo", repo, "--dir", str(directory)]
    try:
        subprocess.run(command, check=True, capture_output=True, text=True)
    except subprocess.CalledProcessError as error:
        raise _github_failure("GitHub release download", error) from error


def _normalized_notes(value: str) -> str:
    return value.replace("\r\n", "\n").replace("\r", "\n").rstrip("\n")


def _verify_asset_names(prepared: Prepared, assets: list[dict[str, Any]]) -> None:
    """Require the exact safe asset-name set before downloading anything."""
    names = [asset["name"] for asset in assets]
    expected = [path.name for path in prepared.files]
    if any(not helpers.ASSET.fullmatch(name) for name in names) or len({name.casefold() for name in names}) != len(names):
        raise ReleaseError("published asset names are unsafe or collide")
    if set(names) != set(expected) or len(names) != len(expected):
        raise ReleaseError(f"published assets differ; missing={sorted(set(expected) - set(names))}, extra={sorted(set(names) - set(expected))}")


def _verify_downloaded_bytes(repo: str, prepared: Prepared) -> None:
    """Download into an empty temporary directory and compare every byte."""
    item = prepared.item
    expected = [path.name for path in prepared.files]
    with tempfile.TemporaryDirectory(prefix="data-item-published-") as temporary:
        downloaded = Path(temporary)
        _download_release(repo, item.tag, downloaded)
        try:
            remote_files = tuple(helpers.assets(downloaded))
        except ValueError as error:
            raise ReleaseError(f"downloaded release assets are invalid: {error}") from error
        if {path.name for path in remote_files} != set(expected) or len(remote_files) != len(expected):
            raise ReleaseError("downloaded release asset names differ from the API listing")
        remote = {path.name: path for path in remote_files}
        for local in prepared.files:
            if not same_bytes(local, remote[local.name]):
                raise ReleaseError(f"published asset bytes differ: {local.name}")


def verify_release(repo: str, prepared: Prepared, release: dict[str, Any]) -> None:
    """Verify an existing release read-only, including every published byte."""
    item = prepared.item
    if release.get("tag_name") != item.tag or release.get("draft") is not False:
        raise ReleaseError("existing release must have the exact tag and be non-draft")
    if release.get("title") != item.tag:
        raise ReleaseError("existing release title does not equal its tag")
    release_id = release.get("id")
    if type(release_id) is not int or release_id <= 0:
        raise GitHubError("existing release has no valid ID")
    _remote_tag(repo, item.tag, item.revision)
    assets = _remote_assets(repo, release_id)
    _verify_asset_names(prepared, assets)
    if not isinstance(release.get("body"), str) or _normalized_notes(release["body"]) != _normalized_notes(prepared.notes):
        raise ReleaseError("published release notes differ from deterministic notes")
    _verify_downloaded_bytes(repo, prepared)


def verify_existing(repo: str, prepared: Prepared) -> None:
    """Require an existing published release; absence is not a GitHub transport error."""
    release = find_release(repo, prepared.item.tag)
    if release is None:
        raise ReleaseNotFound(f"release not found: {prepared.item.tag}")
    verify_release(repo, prepared, release)


def _create_release(repo: str, prepared: Prepared, directory: Path) -> None:
    item = prepared.item
    notes = directory / "notes.md"
    notes.write_text(prepared.notes, encoding="utf-8", newline="\n")
    command = [
        "gh", "release", "create", item.tag,
        *[str(path) for path in sorted(prepared.files, key=lambda path: path.name)],
        "--repo", repo, "--verify-tag", "--target", item.revision,
        "--title", item.tag, "--notes-file", str(notes),
    ]
    try:
        subprocess.run(command, check=True, capture_output=True, text=True)
    except subprocess.CalledProcessError as error:
        raise _github_failure("GitHub release creation", error) from error


def finalize(repo: str, prepared: Prepared, publish: bool) -> bool:
    """Verify an existing release, or explicitly create an absent one and verify it afterward."""
    if not helpers.REPO.fullmatch(repo):
        raise ReleaseError("repository must be OWNER/REPO")
    item = prepared.item
    release = find_release(repo, item.tag)
    if release is not None:
        verify_release(repo, prepared, release)
        return False
    if not publish:
        raise ReleaseNotFound(f"release not found: {item.tag}")
    _remote_tag(repo, item.tag, item.revision)
    raced = find_release(repo, item.tag)
    if raced is not None:
        verify_release(repo, prepared, raced)
        return False
    with tempfile.TemporaryDirectory(prefix="data-item-create-") as temporary:
        _create_release(repo, prepared, Path(temporary))
    verify_existing(repo, prepared)
    return True


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    """Parse explicit local, verification and publishing modes; no mode publishes by default."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kind", choices=("model", "asset"), required=True)
    parser.add_argument("--root", type=Path, default=Path.cwd())
    parser.add_argument("--tag", default=os.environ.get("DATA_ITEM_TAG") or os.environ.get("GITHUB_REF_NAME"))
    parser.add_argument("--revision", required=True)
    parser.add_argument("--payload", type=Path)
    parser.add_argument("--repo", default=os.environ.get("GH_REPO"))
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--identity-only", dest="mode", action="store_const", const="identity")
    modes.add_argument("--local", dest="mode", action="store_const", const="local")
    modes.add_argument("--notes-only", dest="mode", action="store_const", const="notes")
    modes.add_argument("--verify-existing", dest="mode", action="store_const", const="verify")
    modes.add_argument("--publish", "--finalize", dest="mode", action="store_const", const="publish")
    args = parser.parse_args(argv)
    if not args.tag:
        parser.error("--tag or DATA_ITEM_TAG/GITHUB_REF_NAME is required")
    if args.mode == "identity":
        if args.payload is not None:
            parser.error("--identity-only does not accept --payload")
    elif args.payload is None:
        parser.error(f"--{args.mode} requires --payload")
    if args.mode in ("verify", "publish") and not args.repo:
        parser.error("online modes require --repo or GH_REPO")
    return args


def main(argv: list[str] | None = None) -> int:
    """Run one explicit mode and return a nonzero status on every validation failure."""
    args = parse_args(argv)
    try:
        item = load_item(args.kind, args.root, args.tag, args.revision)
        if args.mode == "identity":
            print(f"{item.tag} {item.revision} {item.spec_path.relative_to(item.root)}")
            return 0
        prepared = prepare_payload(item, args.payload)
        if args.mode == "notes":
            sys.stdout.write(prepared.notes)
        elif args.mode == "local":
            print(f"OK {item.tag}: {len(prepared.files)} payload files")
        else:
            created = finalize(args.repo, prepared, args.mode == "publish")
            print(f"{'Published and verified' if created else 'Verified'} {args.repo} {item.tag}")
    except (
        OSError, KeyError, TypeError, ValueError, tarfile.TarError, lzma.LZMAError,
        subprocess.CalledProcessError, EOFError, zlib.error,
    ) as error:
        print(f"Release data item: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
