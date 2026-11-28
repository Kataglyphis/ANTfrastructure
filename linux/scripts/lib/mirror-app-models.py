#!/usr/bin/env python3
"""Mirror the models an app needs from data locks under models/<sha256>/, GenAI directories file by file, with a web manifest. See docs/docs-sites.md#mirroring-an-apps-models"""

from __future__ import annotations

import argparse
import json
import re
import runpy
import shutil
import sys
import tempfile
from pathlib import Path
from typing import Any

# The hub's one downloader: its cache, its hash check and its atomic writes.
FETCHER: dict[str, Any] = runpy.run_path(str(Path(__file__).with_name("fetch-data-lock.py")))
FetchError: type[Exception] = FETCHER["FetchError"]
# ModelANT releases every model with both texts, and the site must ship them beside it.
LICENSE_SUFFIXES = (".LICENSE", ".NOTICE")
# A GenAI directory's files, each fetched by its name beside the graph: no subdirectory, nothing a URL must escape.
GENAI_FILE = re.compile(r"[A-Za-z0-9._-]+")
RELEASE_URL = re.compile(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/[^/]+")


class MirrorError(Exception):
    """A requested model, its license texts, its lock or the target tree do not hold."""


def lock_rows(lock: Path, root: Path) -> tuple[str, dict[str, tuple[str, str, int]]]:
    """The lock's path below root and its rows by file: (sha256, url, line)."""
    try:
        relative = lock.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        raise MirrorError(f"{lock} is outside {root}: the manifest names each lock by its path in the repository") from None
    lines = {fields[1]: number for number, line in enumerate(lock.read_text(encoding="utf-8").splitlines(), 1)
             if len(fields := line.split()) == 3 and not fields[0].startswith("#")}
    return relative, {name: (sha, url, lines[name]) for sha, name, url in FETCHER["read_lock"](lock)}


def license_texts(lock: Path, model: str, name: str, rows: dict[str, tuple[str, str, int]]) -> list[str]:
    """<name>.LICENSE and <name>.NOTICE, refused when the lock lacks one."""
    texts = [name + suffix for suffix in LICENSE_SUFFIXES]
    missing = [text for text in texts if text not in rows]
    if missing:
        raise MirrorError(f"{model}: {lock} has no {', '.join(missing)}; a model never ships without its license texts")
    return texts


def wanted_files(lock: Path, model: str, rows: dict[str, tuple[str, str, int]]) -> list[str]:
    """The model and its license texts, refused when the lock lacks one or the model is an archive."""
    if model not in rows:
        raise MirrorError(f"{model} is not in {lock}")
    if model.endswith(FETCHER["ARCHIVE_SUFFIXES"]):
        raise MirrorError(f"{model} is an archive; the mirror serves single files the browser fetches whole: give it with --genai")
    return [model, *license_texts(lock, model, Path(model).stem, rows)]


def mirror_file(lock: Path, name: str, row: tuple[str, str, int], relative: str, work: Path, cache: Path) -> dict[str, Any]:
    """One locked file fetched to <work>/<sha256>/<name>, and its manifest entry."""
    sha, url, line = row
    FETCHER["fetch"](lock, work / sha, cache, False, [name])
    return {"file": name, "path": f"models/{sha}/{name}", "sha256": sha, "size": (work / sha / name).stat().st_size,
            "lock": {"path": relative, "line": line, "url": url}}


def mirror_model(lock: Path, model: str, root: Path, work: Path, cache: Path) -> dict[str, Any]:
    """One model and its license texts in the work tree, and the model's manifest entry."""
    relative, rows = lock_rows(lock, root)
    model_file, *texts = (mirror_file(lock, name, rows[name], relative, work, cache)
                          for name in wanted_files(lock, model, rows))
    return {"name": Path(model).stem, "kind": "file", **model_file, "licenses": texts, "release": release_of(model_file["lock"]["url"])}


def release_of(url: str) -> dict[str, str] | None:
    """The GitHub release a lock URL names, or None for any other URL."""
    release = RELEASE_URL.fullmatch(url)
    return {"repository": release[1], "tag": release[2]} if release else None


def unpacked_files(directory: Path, archive: str) -> list[Path]:
    """The GenAI directory's files, refused unless flat, link-free and holding genai_config.json."""
    odd = [p.name for p in directory.iterdir() if p.is_symlink() or not p.is_file() or not GENAI_FILE.fullmatch(p.name)]
    if odd:
        raise MirrorError(f"{archive} holds {sorted(odd)[0]} in {directory.name}/: the browser fetches plain files by their name only")
    files = sorted(directory.iterdir())
    if not any(p.name == "genai_config.json" for p in files):
        raise MirrorError(f"{archive} unpacks to no GenAI model directory: {directory.name}/ has no genai_config.json")
    return files


def mirror_genai(lock: Path, archive: str, name: str, root: Path, work: Path, cache: Path) -> dict[str, Any]:
    """A GenAI directory archive unpacked under models/<archive sha256>/<directory>/, file by file, with its license texts."""
    relative, rows = lock_rows(lock, root)
    if archive not in rows:
        raise MirrorError(f"{archive} is not in {lock}")
    directory = FETCHER["archive_name"](archive)
    texts = [mirror_file(lock, text, rows[text], relative, work, cache) for text in license_texts(lock, archive, name, rows)]
    sha, url, line = rows[archive]
    cache.mkdir(parents=True, exist_ok=True)
    with FETCHER["cache_lock"](cache):
        cached = FETCHER["cached_copy"](sha, archive, url, cache)
    target = work / sha / directory
    target.parent.mkdir(parents=True, exist_ok=True)
    # The fetcher's extraction refuses members outside <directory>/ and links leaving it; its stamp is no model file.
    FETCHER["extract"](cached, sha, target)
    (target / FETCHER["STAMP"]).unlink()
    files = [{"file": p.name, "path": f"models/{sha}/{directory}/{p.name}", "sha256": FETCHER["sha256_of"](p), "size": p.stat().st_size}
             for p in unpacked_files(target, archive)]
    return {"name": name, "kind": "genai", "file": archive, "directory": directory, "sha256": sha, "size": cached.stat().st_size,
            "lock": {"path": relative, "line": line, "url": url}, "release": release_of(url), "licenses": texts, "files": files}


def mirror(out: Path, models: list[tuple[Path, str] | tuple[Path, str, str]], root: Path, cache: Path) -> dict[str, Any]:
    """Every model into <out>/models/ by one rename, with models/manifest.json; nothing is written on a refusal."""
    if not out.is_dir():
        raise MirrorError(f"{out} is not a directory: the app's build wrote nothing there")
    target = out / "models"
    if target.exists():
        raise MirrorError(f"{target} exists; the mirror never mixes with older files")
    names = [model for _, model, *_ in models]
    if len(set(names)) != len(names):
        raise MirrorError("a model is named twice")
    work = Path(tempfile.mkdtemp(prefix=".models-mirror-", dir=out))
    try:
        entries = [mirror_genai(lock, model, rest[0], root, work, cache) if rest else mirror_model(lock, model, root, work, cache)
                   for lock, model, *rest in models]
        manifest = {"schema_version": 1, "models": entries}
        (work / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        work.chmod(0o755)
        work.rename(target)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return manifest


def arguments(argv: list[str]) -> argparse.Namespace:
    """The command line."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="the app's directory; models/ is written below it")
    # One list for both, so the manifest keeps the order the options came in.
    parser.add_argument("--model", nargs=2, action="append", dest="models", default=[], metavar=("LOCK", "FILE"),
                        help="a model file of a data lock, with its <name>.LICENSE and <name>.NOTICE; repeatable")
    parser.add_argument("--genai", nargs=3, action="append", dest="models", metavar=("LOCK", "ARCHIVE", "NAME"),
                        help="a GenAI model directory archive of a data lock, unpacked, with NAME.LICENSE and NAME.NOTICE; repeatable")
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="the repository; the manifest names locks below it")
    parser.add_argument("--cache", type=Path, help="default: the fetcher's model cache")
    args = parser.parse_args(argv)
    if not args.models:
        parser.error("give at least one --model or --genai")
    return args


def main(argv: list[str]) -> int:
    """Command line entry point; 1 on a refusal, 2 on bad arguments."""
    args = arguments(argv)
    models = [(Path(lock), *names) for lock, *names in args.models]
    try:
        manifest = mirror(args.out, models, args.root, args.cache or FETCHER["default_cache"](False))
    except (MirrorError, FetchError, OSError, ValueError) as error:
        print(f"MODEL-MIRROR FAIL: {error}", file=sys.stderr)
        return 1
    for model in manifest["models"]:
        where = model["path"] if model["kind"] == "file" else f"models/{model['sha256']}/{model['directory']}/ as {len(model['files'])} files"
        print(f"MODEL-MIRROR OK: {model['file']} -> {where} with {len(model['licenses'])} license texts")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
