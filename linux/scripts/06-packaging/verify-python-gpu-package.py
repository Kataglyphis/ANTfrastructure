#!/usr/bin/env python3
"""Prove a finished Python GPU package preserves its bundle's ORT engine set: one wheel's providers, or the image's plugin MIGraphX EP."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path, PurePosixPath
from typing import IO

PROVIDER = re.compile(r"libonnxruntime_providers_[A-Za-z0-9_]+\.so(?:\.[0-9]+)*\Z")
KINDS = {"CUDAExecutionProvider": "cuda", "MIGraphX": "migraphx"}
PLUGIN_MODULE = "libmigraphx-ep.so"
# The module's DT_NEEDED core, the chain prefix's file beside it; no wheel holds it, so the chain proves it.
PLUGIN_CORE = "libonnxruntime.so.1"
REQUIRED = {"cuda": {"libonnxruntime_providers_shared.so", "libonnxruntime_providers_cuda.so"}, "migraphx": {PLUGIN_MODULE}}
# Where stage_plugin_ep_notices put the plugin root's licence texts and provenance: docs/third-party-licenses.md#a-plugin-eps-own-texts
PLUGIN_NOTICES = "licenses/onnxruntime-ep-amdgpu/image"


def is_engine(name: str) -> bool:
    """An ORT provider file or the plugin MIGraphX EP beside the core."""
    return name.startswith("libonnxruntime_providers_") or name == PLUGIN_MODULE


def image_plugin_root() -> Path:
    return Path(os.environ.get("ORT_AMDGPU_EP_ROOT") or "/usr/local/lib/onnxruntime-ep-amdgpu")


def image_plugin_module() -> Path:
    return image_plugin_root() / "lib" / PLUGIN_MODULE


def chain_core() -> Path:
    return Path(os.environ.get("ONNXRUNTIME_OUTPUT_DIR") or "/usr/local/lib/onnxruntime-cpu") / "lib" / PLUGIN_CORE


def wheel_cores(capi: Path, plugin: bool) -> list[Path]:
    return sorted(p for p in capi.glob("libonnxruntime.so.*") if not (plugin and p.name == PLUGIN_CORE))


def sha(stream: IO[bytes]) -> tuple[str, int]:
    value = hashlib.sha256()
    size = 0
    while chunk := stream.read(1024 * 1024):
        size += len(chunk)
        value.update(chunk)
    return value.hexdigest(), size


def regular(path: Path, root: Path) -> None:
    if not path.is_file() or not path.resolve().is_relative_to(root):
        raise ValueError(f"missing, linked or escaping package file: {path}")
    current = root
    for part in path.relative_to(root).parts:
        current /= part
        if current.is_symlink():
            raise ValueError(f"linked package path: {current}")
    if path.stat().st_size == 0:
        raise ValueError(f"empty package file: {path}")


def source_libraries(root: Path, kind: str) -> tuple[Path, list[Path], set[str]]:
    capis = list((root / "runtime").glob("lib*/python*/site-packages/onnxruntime/capi"))
    if len(capis) != 1 or not capis[0].is_dir() or not capis[0].resolve().is_relative_to(root):
        raise ValueError("GPU bundle must contain exactly one in-bundle ORT capi directory")
    capi = capis[0]
    candidates = [p for p in capi.iterdir() if is_engine(p.name)]
    if any(p.name != PLUGIN_MODULE and not PROVIDER.fullmatch(p.name) for p in candidates):
        raise ValueError("invalid ORT provider filename")
    providers = {p.name for p in candidates}
    if not REQUIRED[kind] <= providers:
        raise ValueError("required ORT GPU EP module or shared bridge is missing")
    cores = wheel_cores(capi, kind == "migraphx")
    if len(cores) != 1:
        raise ValueError("GPU bundle must contain exactly one ORT core")
    if kind == "migraphx":
        cores.append(capi / PLUGIN_CORE)
    return capi, cores + candidates, providers


def notice_files(base: Path) -> dict[str, Path]:
    """{relative name: path} of the plugin's provenance.txt and each licence text, with nothing else beside them."""
    if not base.is_dir() or base.is_symlink() or not (base / "licenses").is_dir() or (base / "licenses").is_symlink():
        raise ValueError(f"missing or linked plugin notice directory: {base}")
    extra = sorted(p.name for p in base.iterdir() if p.name not in ("licenses", "provenance.txt"))
    if extra:
        raise ValueError(f"unexpected entry beside the plugin notices in {base}: {', '.join(extra)}")
    files = [base / "provenance.txt", *(p for p in (base / "licenses").rglob("*") if p.is_symlink() or not p.is_dir())]
    if len(files) < 2:
        raise ValueError(f"no plugin licence text in {base / 'licenses'}")
    return {p.relative_to(base).as_posix(): p for p in files}


def source_inventory(bundle: Path) -> tuple[Path, dict[str, tuple[str, int]], set[str]]:
    root = bundle.resolve(strict=True)
    manifest_path = root / "bundle.json"
    regular(manifest_path, root)
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if not isinstance(manifest, dict):
        raise TypeError("GPU bundle manifest must be an object")
    provider = manifest.get("required_provider")
    kind = KINDS.get(provider) if isinstance(provider, str) else None
    if kind is None:
        raise ValueError("GPU bundle must name the CUDA or MIGraphX provider")
    capi, source, providers = source_libraries(root, kind)
    requirements = root / "REQUIRES-GPU-RUNTIME.txt"
    if manifest.get("host_gpu_sonames") and not requirements.is_file():
        raise ValueError("host GPU bundle is missing its runtime requirements")
    if requirements.exists() or requirements.is_symlink():
        source.append(requirements)
    if kind == "migraphx":
        source.extend(notice_files(root / PLUGIN_NOTICES).values())
    source.append(manifest_path)
    for path in source:
        regular(path, root)
    hashes = {}
    for path in source:
        with path.open("rb") as stream:
            hashes[path.relative_to(root).as_posix()] = sha(stream)
    return capi, hashes, providers


def prove_plugin_notices(bundle: Path) -> None:
    """The bundle's plugin notices are the image root's licenses/ and provenance.txt, entry for entry and byte for byte."""
    staged = notice_files(bundle / PLUGIN_NOTICES)
    image = image_plugin_root()
    wanted = {"provenance.txt": image / "provenance.txt",
              **{p.relative_to(image).as_posix(): p for p in (image / "licenses").rglob("*") if not p.is_dir()}}
    if staged.keys() != wanted.keys():
        raise ValueError(f"{bundle / PLUGIN_NOTICES} holds other files than the image's plugin root {image}")
    for name, path in staged.items():
        with path.open("rb") as stream, wanted[name].open("rb") as source:
            if sha(stream) != sha(source):
                raise ValueError(f"{path} is not the image plugin root's {name}")


def prove_plugin(bundle: Path, capi: Path) -> None:
    """The bundled plugin MIGraphX EP is byte for byte the image's module and its core the chain's; no wheel carries either."""
    bundled = capi / PLUGIN_MODULE
    if not bundled.exists():
        return
    prove_plugin_notices(bundle)
    with bundled.open("rb") as stream, image_plugin_module().open("rb") as image:
        if sha(stream) != sha(image):
            raise ValueError(f"{bundled} is not the image's plugin MIGraphX EP")
    with (capi / PLUGIN_CORE).open("rb") as stream, chain_core().open("rb") as image:
        if sha(stream) != sha(image):
            raise ValueError(f"{capi / PLUGIN_CORE} is not the chain's {chain_core()}")


def prove_wheel(capi: Path, plugin: bool, wheels: Path, scratch: Path) -> None:
    libraries = wheel_cores(capi, plugin) + sorted(capi.glob("libonnxruntime_providers_*.so*"))
    command = [sys.executable, str(Path(__file__).with_name("stage-ort-wheel-licenses.py")),
               "--wheel-dir", str(wheels), "--destination", str(scratch), "--strip", "strip", "--require-unstripped"]
    for library in libraries:
        command.extend(("--library", str(library)))
    subprocess.run(command, check=True)


def safe_name(name: str) -> str:
    while name.startswith("./"):
        name = name[2:]
    if (not name or name.startswith("/") or "\\" in name or any(ord(c) < 32 for c in name) or
            any(part in ("", ".", "..") for part in name.rstrip("/").split("/"))):
        raise ValueError(f"unsafe archive member: {name!r}")
    return name.rstrip("/")


def check_tar_member(archive: tarfile.TarFile, entry: tarfile.TarInfo, targets: dict[str, tuple[str, int]],
                     provider_dir: str, parents: set[str], seen: set[str], actual_providers: set[str]) -> None:
    if entry.name in ("", ".", "./") and entry.isdir():
        return
    name = safe_name(entry.name)
    if name in parents and not entry.isdir():
        raise ValueError(f"linked or non-directory package parent: {name}")
    if name.startswith(provider_dir) and "/" not in name[len(provider_dir):]:
        base = name[len(provider_dir):]
        if is_engine(base):
            if base in actual_providers:
                raise ValueError(f"duplicate provider: {name}")
            actual_providers.add(base)
    if name not in targets:
        return
    if name in seen or not entry.isfile() or entry.size != targets[name][1]:
        raise ValueError(f"duplicate or non-regular package member: {name}")
    seen.add(name)
    content = archive.extractfile(entry)
    if content is None or sha(content) != targets[name]:
        raise ValueError(f"package member differs from proven bundle: {name}")


def check_tar(stream: IO[bytes], prefix: str, expected: dict[str, tuple[str, int]], providers: set[str], capi: str) -> None:
    targets = {f"{prefix}/{name}": value for name, value in expected.items()}
    provider_dir = f"{prefix}/{capi}/"
    parents = {str(parent) for name in targets for parent in PurePosixPath(name).parents if str(parent) != "."}
    seen: set[str] = set()
    actual_providers: set[str] = set()
    with tarfile.open(fileobj=stream, mode="r|*") as archive:
        for entry in archive:
            check_tar_member(archive, entry, targets, provider_dir, parents, seen, actual_providers)
    if seen != targets.keys() or actual_providers != providers:
        raise ValueError("finished package has missing members or a different ORT provider set")


def check_directory(root: Path, prefix: str, expected: dict[str, tuple[str, int]], providers: set[str], capi: str) -> None:
    root = root.resolve(strict=True)
    base = root / prefix
    provider_dir = base / capi
    if not provider_dir.is_dir() or not provider_dir.resolve().is_relative_to(root):
        raise ValueError("AppImage ORT directory is missing or escapes its root")
    actual = {p.name for p in provider_dir.iterdir() if is_engine(p.name)}
    if actual != providers:
        raise ValueError("AppImage has a different ORT provider set")
    for relative, wanted in expected.items():
        path = base / relative
        regular(path, root)
        with path.open("rb") as stream:
            if sha(stream) != wanted:
                raise ValueError(f"AppImage member differs from proven bundle: {relative}")


def check_artifact(artifact: Path, prefix: str, expected: dict[str, tuple[str, int]], providers: set[str], capi: str) -> None:
    if artifact.name.endswith(".tar.gz"):
        with artifact.open("rb") as stream:
            check_tar(stream, prefix, expected, providers, capi)
    elif artifact.suffix == ".deb":
        with tempfile.TemporaryFile() as errors:
            process = subprocess.Popen(["dpkg-deb", "--fsys-tarfile", str(artifact)], stdout=subprocess.PIPE, stderr=errors)
            assert process.stdout is not None
            try:
                check_tar(process.stdout, prefix, expected, providers, capi)
                while process.stdout.read(1024 * 1024):
                    pass
            except BaseException:
                process.kill()
                process.wait()
                raise
            finally:
                process.stdout.close()
            if process.wait() != 0:
                raise ValueError("dpkg-deb could not read the finished package")
    elif artifact.suffix == ".AppImage":
        with tempfile.TemporaryDirectory(prefix="python-gpu-appimage-") as temporary:
            subprocess.run([str(artifact.resolve()), "--appimage-extract"], cwd=temporary, check=True, stdout=subprocess.DEVNULL)
            check_directory(Path(temporary) / "squashfs-root", prefix, expected, providers, capi)
    else:
        raise ValueError("unsupported GPU package format")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, required=True)
    parser.add_argument("--wheel-dir", type=Path, required=True)
    parser.add_argument("--artifact", type=Path, required=True)
    parser.add_argument("--prefix", required=True)
    args = parser.parse_args()
    try:
        prefix = safe_name(args.prefix)
        if prefix != args.prefix:
            raise ValueError("package prefix must be canonical")
        capi, hashes, providers = source_inventory(args.bundle)
        with tempfile.TemporaryDirectory(prefix="python-gpu-wheel-") as temporary:
            prove_wheel(capi, PLUGIN_MODULE in providers, args.wheel_dir, Path(temporary))
        prove_plugin(args.bundle.resolve(), capi)
        capi_relative = capi.relative_to(args.bundle.resolve()).as_posix()
        check_artifact(args.artifact, prefix, hashes, providers, capi_relative)
        _, after, after_providers = source_inventory(args.bundle)
        if after != hashes or after_providers != providers:
            raise ValueError("GPU bundle changed during finished-package verification")
    except (OSError, TypeError, ValueError, tarfile.TarError, json.JSONDecodeError, subprocess.CalledProcessError) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1
    print(f"PASS: {args.artifact}: wheel-proven ORT provider set and metadata match")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
