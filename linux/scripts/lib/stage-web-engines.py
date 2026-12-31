#!/usr/bin/env python3
"""Stage the image's browser engines beside ONNX Runtime Web under <engine>/<hash>/ with a manifest. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
import tempfile
from pathlib import Path
from typing import Any

HASH_LENGTH = 16
WASM_MAGIC = b"\0asm\x01\0\0\0"
LITERT_WASM = ("litert_wasm_internal", "litert_wasm_compat_internal", "litert_wasm_jspi_internal", "litert_wasm_threaded_internal")
# A worker reads no import map, so the one bare import becomes the staged file beside it.
LITERT_IMPORT = (b'from "@litertjs/wasm-utils"', b'from "./wasm-utils.js"')
# The threaded glue starts its threads from the running script, which in an app's worker is the app's own.
LITERT_THREADS = (b"_scriptName = self.location.href", b"_scriptName = self.Module?.mainScriptUrlOrBlob ?? self.location.href")

# staged name: the bytes it gets
Files = dict[str, bytes]


class StageError(Exception):
    """The image lacks an engine's file, or a file is not what the app's loader expects."""


def read(path: Path) -> bytes:
    if path.is_symlink() or not path.is_file():
        raise StageError(f"{path} is not a regular file")
    data = path.read_bytes()
    if path.suffix == ".wasm" and not data.startswith(WASM_MAGIC):
        raise StageError(f"{path} is not a WebAssembly v1 module")
    return data


def patched(path: Path, change: tuple[bytes, bytes]) -> bytes:
    """The file with its one <old> replaced; a release that moved the text fails here and not at a visitor."""
    data = read(path)
    if data.count(change[0]) != 1:
        raise StageError(f"{path} no longer has one {change[0].decode()}")
    return data.replace(*change)


def notices(root: Path) -> Files:
    """The licence texts of what is linked into the engine; none at all means the image's build lost them."""
    texts = {path.name: read(path) for path in sorted((root / "licenses").iterdir())}
    if not texts:
        raise StageError(f"{root}/licenses holds no text")
    return texts


def opencv(source: Path) -> tuple[str | None, dict[str, Files]]:
    """Both builds, each with the licence texts of what is linked in."""
    root = source / "opencv-web"
    texts = notices(root)
    return read(root / "VERSION").decode().strip(), {
        build: {"opencv.js": read(root / build / "opencv.js"), "opencv_js.wasm": read(root / build / "opencv_js.wasm"),
                "LICENSE": read(root / "LICENSE"), **texts}
        for build in ("simd", "threads")}


def litert(source: Path) -> tuple[str | None, dict[str, Files]]:
    root = source / "litert-web"
    files = {"core.js": patched(root / "core/dist/index.js", LITERT_IMPORT), "wasm-utils.js": read(root / "wasm-utils/dist/index.js")}
    for name in LITERT_WASM:
        for suffix in (".js", ".wasm"):
            files[name + suffix] = read(root / "core/wasm" / (name + suffix))
    files["litert_wasm_threaded_internal.js"] = patched(root / "core/wasm/litert_wasm_threaded_internal.js", LITERT_THREADS)
    return json.loads(read(root / "core/package.json"))["version"], {"core": files}


def iree(source: Path) -> tuple[str | None, dict[str, Files]]:
    """Each build with the shared interface beside it, so a build's folder is all a page loads."""
    root = source / "iree-web"
    shared = {name: read(root / name) for name in ("iree-web.mjs", "webgpu_imports.mjs", "LICENSE")} | notices(root)
    return read(root / "VERSION").decode().strip(), {
        build: {**shared, "iree-web.js": read(root / build / "iree-web.js"), "iree-web.wasm": read(root / build / "iree-web.wasm")}
        for build in ("simd", "threads")}


def executorch(source: Path) -> tuple[str | None, dict[str, Files]]:
    root = source / "executorch-web"
    texts = {"LICENSE": read(root / "LICENSE"), **notices(root)}
    return read(root / "VERSION").decode().strip(), {
        build: {**texts, **{name: read(root / build / name) for name in ("executorch-web.js", "executorch-web.wasm")}}
        for build in ("simd", "threads", "simd-relaxed", "threads-relaxed", "webgpu")}


def tvm(source: Path) -> tuple[str | None, dict[str, Files]]:
    """Only the script: a model that compile-tvm-web.py wrote brings the runtime along."""
    root = source / "tvm-web"
    return read(root / "VERSION").decode().strip(), {"runtime": {"tvmjs.js": read(root / "tvmjs.js"), "LICENSE": read(root / "LICENSE"), **notices(root)}}


ENGINES = {"opencv": opencv, "litert": litert, "iree": iree, "executorch": executorch, "tvm": tvm}


def describe(engine: str, build: str, files: Files) -> dict[str, Any]:
    # The role is how an app's licence inventory finds the texts, as in stage-ort-web.py's manifest.
    entries = [{"file": name, "role": "runtime" if name.endswith((".js", ".mjs", ".wasm")) else "license", "sha256": hashlib.sha256(data).hexdigest(), "size": len(data)} for name, data in sorted(files.items())]
    listing = "".join([f"{build}\n", *(f"{e['sha256']}  {e['file']}\n" for e in entries)])
    digest = hashlib.sha256(listing.encode()).hexdigest()[:HASH_LENGTH]
    return {"build": build, "path": f"{engine}/{digest}/", "files": entries}


def stage(engine: str, source: Path, out: Path) -> dict[str, Any]:
    target = out / engine
    if target.exists():
        raise StageError(f"{target} exists; remove it before staging")
    version, builds = ENGINES[engine](source)
    manifest = {"schema_version": 1, "engine": engine, "version": version,
                "builds": [describe(engine, build, files) for build, files in builds.items()]}
    out.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=f".{engine}-stage-", dir=out))
    try:
        for entry, files in zip(manifest["builds"], builds.values(), strict=True):
            directory = work / Path(entry["path"]).name
            directory.mkdir()
            for name, data in files.items():
                (directory / name).write_bytes(data)
                (directory / name).chmod(0o644)
        (work / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        work.chmod(0o755)
        work.rename(target)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return manifest


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path("/usr/local/lib"), help="where the image keeps its web runtimes (default: %(default)s)")
    parser.add_argument("--out", type=Path, required=True, help="the site directory; <engine>/ is written below it")
    parser.add_argument("--engine", choices=sorted(ENGINES), action="append", help="an engine to stage; repeat it, default all")
    args = parser.parse_args(argv)
    for engine in args.engine or list(ENGINES):
        try:
            manifest = stage(engine, args.source, args.out)
        except (StageError, OSError, ValueError, KeyError) as error:
            print(f"WEB-ENGINE-STAGE FAIL: {engine}: {error}", file=sys.stderr)
            return 1
        for build in manifest["builds"]:
            print(f"WEB-ENGINE-STAGE OK: {engine} {build['build']} -> {build['path']} ({len(build['files'])} files)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
